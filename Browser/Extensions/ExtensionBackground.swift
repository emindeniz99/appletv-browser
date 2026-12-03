//
//  ExtensionBackground.swift
//  Browser
//
//  An extension's background page: a hidden 1-point web view that loads the extension's own
//  page (or one made for its background scripts, or its MV3 service worker run as a page) from
//  `wbext://<id>/`, with the `chrome.*` shim at document start and a handler only it can post
//  to. It starts when a content script first sends a message and stops after five minutes
//  without one (half a minute while the system prefers reduced resource usage); persistent
//  pages are treated the same, so state kept only in memory is lost. It has a non-persistent
//  data store: its own localStorage does not survive it.
//

import BrowserCore
import Foundation
import UIKit

/// `runtime.sendMessage` calls waiting for a page's listeners (the background's, or an extension
/// page's): each gets a number, the page's `respond` names it, and one never answered fails after
/// 30 s.
@MainActor
final class ExtensionAnswers {
    /// The answer to one `runtime.sendMessage`.
    enum Result {
        case answered(String?)
        case failed
    }

    private var pending: [Int: CheckedContinuation<Result, Never>] = [:]
    private var next = 1

    var isEmpty: Bool { pending.isEmpty }

    /// Delivers `text` to the listeners through `evaluate` and waits for their answer.
    func send(text: String, sender: [String: Any], extensionID: String, evaluate: (String) -> Void) async -> Result {
        let number = next
        next += 1
        let script = ExtensionRuntime.deliver(
            ExtensionLibrary.shared.replyName(extensionID), kind: "message", id: number,
            payload: ["text": text, "sender": sender])
        return await withCheckedContinuation { continuation in
            pending[number] = continuation
            evaluate(script)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                self?.pending.removeValue(forKey: number)?.resume(returning: .failed)
            }
        }
    }

    /// A listener answered call `reply`.
    func answer(_ reply: Int, text: String?) {
        pending.removeValue(forKey: reply)?.resume(returning: .answered(text))
    }

    /// The page went away: every waiting call fails.
    func failAll() {
        let waiting = pending
        pending = [:]
        for continuation in waiting.values { continuation.resume(returning: .failed) }
    }
}

@MainActor
final class ExtensionBackground: NSObject, WebKitScriptMessageHandler, WebKitNavigationDelegate {
    let id: String
    private let name: String
    private var engine: WebKitWebView?
    private var engineView: UIView?
    private var schemeHandler: ExtensionSchemeHandler?
    private var isReady = false
    private var queue: [String] = []
    private var lastActivity = Date()
    private var idleTimer: Timer?

    private let answers = ExtensionAnswers()
    /// How long a background page may sit without a message before it stops: five minutes, half a
    /// minute while the system prefers reduced resource usage.
    static var idleLimit: TimeInterval {
        ReducedResourceUse.extensionIdleLimit(reduced: SystemResources.prefersReduced)
    }
    static let handlerName = "__wbExtBg"
    /// Extensions whose background started in this launch, for `runtime.onStartup`.
    private static var startedThisLaunch: Set<String> = []

    init(loaded: ExtensionLibrary.Loaded) {
        id = loaded.record.id
        name = loaded.record.name
        super.init()
        start(loaded)
    }

    private func start(_ loaded: ExtensionLibrary.Loaded) {
        let page: String
        switch loaded.manifest.background {
        case .none:
            return
        case .scripts, .serviceWorker:
            page = ExtensionSchemeHandler.generatedPage
        case .page(let path):
            page = path
        }
        guard WebKitRuntime.canHostExtensions, let configurationClass = WebKitRuntime.configuration,
            WebKitRuntime.canMakeWebViews, let userScriptClass = WebKitRuntime.userScript
        else { return }
        let configuration = configurationClass.init()
        // A store of its own in memory, never WebKit's default one, which a configuration without
        // a store would use.
        guard let setStore = configuration.setWebsiteDataStore,
            let store = WebKitRuntime.websiteDataStore?.nonPersistentDataStore?()
        else { return }
        setStore(store)
        let schemeHandler = ExtensionSchemeHandler(background: id)
        self.schemeHandler = schemeHandler
        ((configuration as AnyObject) as? WebKitURLSchemeHandlers)?.setURLSchemeHandler(
            schemeHandler, forURLScheme: ExtensionRuntime.scheme)
        let library = ExtensionLibrary.shared
        let context = ExtensionRuntime.Context(
            id: id, manifestJSON: loaded.manifestJSON, messages: loaded.messages,
            uiLanguage: Locale.preferredLanguages.first ?? "en", handlerName: Self.handlerName,
            replyName: library.replyName(id), isBackground: true, isFirefoxBuild: loaded.manifest.isFirefoxBuild,
            isPrivateTab: false, acceptLanguages: LanguageSettings.shared.acceptLanguages)
        let controller = configuration.userContentController
        controller.addUserScript(
            userScriptClass.init(source: ExtensionRuntime.shim(context), injectionTime: 0, forMainFrameOnly: true))
        controller.add(self, name: Self.handlerName)
        guard
            let engine = WebKitRuntime.makeWebView(
                frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration,
                for: "an extension's background page")
        else { return }
        engine.navigationDelegate = self
        // The browser's agent, as an extension in Safari sees Safari's (docs/engine.md, User agent).
        engine.customUserAgent = BrowserSettings.shared.userAgentMode.userAgent
        self.engine = engine
        // WebKit throttles a web view that is in no window; one point, transparent, in the window.
        if let view = engine as? UIView {
            view.alpha = 0
            view.isUserInteractionEnabled = false
            engineView = view
            Self.window?.insertSubview(view, at: 0)
        }
        guard let url = URL(string: ExtensionRuntime.url(id: id, path: page)) else { return }
        engine.load(URLRequest(url: url))
        Diagnostics.log(.engine, "Extension \(name): background page started")
        idleTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIdle() }
        }
    }

    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }

    /// Something used the background: it stays up for another `idleLimit`.
    func touch() {
        lastActivity = Date()
    }

    private func checkIdle() {
        let limit = Self.idleLimit
        guard Date().timeIntervalSince(lastActivity) > limit, answers.isEmpty else { return }
        Diagnostics.log(.engine, "Extension \(name): background page stopped after \(Int(limit)) s idle")
        stop()
        ExtensionHost.backgroundDidStop(self)
    }

    func stop() {
        idleTimer?.invalidate()
        idleTimer = nil
        engine?.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
        engine?.navigationDelegate = nil
        engine?.stopLoading()
        engineView?.removeFromSuperview()
        engine = nil
        engineView = nil
        isReady = false
        queue = []
        answers.failAll()
    }

    /// Runs `script` in the page, or once it is ready.
    func evaluate(_ script: String) {
        guard let engine else { return }
        if isReady {
            engine.evaluateJavaScript(script, completionHandler: nil)
        } else {
            queue.append(script)
        }
    }

    /// `installed`: `runtime.onInstalled`'s details when the extension was installed or updated in
    /// this launch and has not heard it yet.
    func didBecomeReady(installed: [String: String]?) {
        guard !isReady else { return }
        isReady = true
        let reply = ExtensionLibrary.shared.replyName(id)
        if let installed {
            engine?.evaluateJavaScript(
                ExtensionRuntime.deliver(
                    reply, kind: "event", id: 0, payload: ["name": "installed", "details": installed]),
                completionHandler: nil)
        } else if Self.startedThisLaunch.insert(id).inserted {
            engine?.evaluateJavaScript(
                ExtensionRuntime.deliver(reply, kind: "event", id: 0, payload: ["name": "startup"]),
                completionHandler: nil)
        }
        Self.startedThisLaunch.insert(id)
        let waiting = queue
        queue = []
        for script in waiting { engine?.evaluateJavaScript(script, completionHandler: nil) }
    }

    /// `runtime.sendMessage` from a content script: the background's listeners and their answer.
    func send(text: String, sender: [String: Any]) async -> ExtensionAnswers.Result {
        guard engine != nil else { return .failed }
        touch()
        return await answers.send(text: text, sender: sender, extensionID: id) { evaluate($0) }
    }

    /// A listener answered `send` number `reply`.
    func answer(_ reply: Int, text: String?) {
        answers.answer(reply, text: text)
    }

    /// Whether the page is loaded or loading.
    var isRunning: Bool { engine != nil }

    // MARK: WebKit

    func userContentController(
        _ userContentController: WebKitUserContentController, didReceive message: WebKitScriptMessage
    ) {
        // Only the extension's own page: a website its main frame was moved to gets nothing here
        // (docs/bugs/2026-11-15-extension-background-navigation.md).
        let origin = message.frameInfo.securityOrigin
        guard
            ExtensionBackgroundPolicy.accepts(
                scheme: origin.scheme, host: origin.host, isMainFrame: message.frameInfo.isMainFrame, extensionID: id)
        else { return }
        ExtensionHost.handleBackground(message.body, from: self)
    }

    /// The main frame stays on the extension's own pages; frames may load websites.
    func webView(
        _ webView: WebKitWebView, decidePolicyFor action: WebKitNavigationAction,
        decisionHandler: @escaping (Int) -> Void
    ) {
        let isMainFrame = action.targetFrame?.isMainFrame ?? true
        let allowed = ExtensionBackgroundPolicy.allows(action.request.url, isMainFrame: isMainFrame, extensionID: id)
        if !allowed {
            Diagnostics.log(.engine, "Extension \(name): its background page may not go to that address; refused")
        }
        decisionHandler(allowed ? 1 : 0)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WebKitWebView) {
        Diagnostics.log(.engine, "Extension \(name): background page's process ended")
        stop()
        ExtensionHost.backgroundDidStop(self)
    }

    func webView(
        _ webView: WebKitWebView, didFailProvisionalNavigation navigation: AnyObject?, withError error: any Error
    ) {
        Diagnostics.log(.engine, "Extension \(name): background page did not load: \(error.localizedDescription)")
    }
}
