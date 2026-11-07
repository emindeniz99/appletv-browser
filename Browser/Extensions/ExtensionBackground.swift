//
//  ExtensionBackground.swift
//  Browser
//
//  An extension's background page: a hidden 1-point web view that loads the extension's own
//  page (or one made for its background scripts, or its MV3 service worker run as a page) from
//  `wbext://<id>/`, with the `chrome.*` shim at document start and a handler only it can post
//  to. It starts when a content script first sends a message and stops after five minutes
//  without one; persistent pages are treated the same, so state kept only in memory is lost.
//  It has a non-persistent data store: its own localStorage does not survive it.
//

import BrowserCore
import Foundation
import UIKit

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

    /// The answer to one `runtime.sendMessage`.
    enum SendResult {
        case answered(String?)
        case failed
    }

    private var pendingSends: [Int: CheckedContinuation<SendResult, Never>] = [:]
    private var nextSend = 1
    /// How long a background page may sit without a message before it stops.
    static let idleLimit: TimeInterval = 300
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
            let webViewClass = WebKitRuntime.webView, let userScriptClass = WebKitRuntime.userScript
        else { return }
        let configuration = configurationClass.init()
        if let setStore = configuration.setWebsiteDataStore,
            let store = WebKitRuntime.websiteDataStore?.nonPersistentDataStore?()
        {
            setStore(store)
        }
        let schemeHandler = ExtensionSchemeHandler(background: id)
        self.schemeHandler = schemeHandler
        ((configuration as AnyObject) as? WebKitURLSchemeHandlers)?.setURLSchemeHandler(
            schemeHandler, forURLScheme: ExtensionRuntime.scheme)
        let library = ExtensionLibrary.shared
        let context = ExtensionRuntime.Context(
            id: id, manifestJSON: loaded.manifestJSON, messages: loaded.messages,
            uiLanguage: Locale.preferredLanguages.first ?? "en", handlerName: Self.handlerName,
            replyName: library.replyName(id), isBackground: true, isFirefoxBuild: loaded.manifest.isFirefoxBuild,
            isPrivateTab: false)
        let controller = configuration.userContentController
        controller.addUserScript(
            userScriptClass.init(source: ExtensionRuntime.shim(context), injectionTime: 0, forMainFrameOnly: true))
        controller.add(self, name: Self.handlerName)
        let engine = webViewClass.init(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        engine.navigationDelegate = self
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
        guard Date().timeIntervalSince(lastActivity) > Self.idleLimit, pendingSends.isEmpty else { return }
        Diagnostics.log(.engine, "Extension \(name): background page stopped after \(Int(Self.idleLimit)) s idle")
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
        for continuation in pendingSends.values { continuation.resume(returning: .failed) }
        pendingSends = [:]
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

    func didBecomeReady(installed: Bool) {
        guard !isReady else { return }
        isReady = true
        let reply = ExtensionLibrary.shared.replyName(id)
        if installed {
            engine?.evaluateJavaScript(
                ExtensionRuntime.deliver(
                    reply, kind: "event", id: 0, payload: ["name": "installed", "details": ["reason": "install"]]),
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
    func send(text: String, sender: [String: Any]) async -> SendResult {
        guard engine != nil else { return .failed }
        touch()
        let number = nextSend
        nextSend += 1
        let script = ExtensionRuntime.deliver(
            ExtensionLibrary.shared.replyName(id), kind: "message", id: number,
            payload: ["text": text, "sender": sender])
        return await withCheckedContinuation { continuation in
            pendingSends[number] = continuation
            evaluate(script)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                self?.pendingSends.removeValue(forKey: number)?.resume(returning: .failed)
            }
        }
    }

    /// A listener answered `send` number `reply`.
    func answer(_ reply: Int, text: String?) {
        pendingSends.removeValue(forKey: reply)?.resume(returning: .answered(text))
    }

    // MARK: WebKit

    func userContentController(
        _ userContentController: WebKitUserContentController, didReceive message: WebKitScriptMessage
    ) {
        guard message.frameInfo.isMainFrame else { return }
        ExtensionHost.handleBackground(message.body, from: self)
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
