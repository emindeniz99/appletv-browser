//
//  ExtensionPageController.swift
//  Browser
//
//  An extension's popup (`action.default_popup`) or options page (`options_ui.page`) in a panel
//  over Settings: a web view on `wbext://<id>/<page>` with the extension's files, the `chrome.*`
//  shim the background gets (tabs, alarms, declarativeNetRequest, ports) and a handler only its
//  main frame may post to. The Siri Remote drives it with a pointer as pages are driven: swipes
//  and arrows move it, Select clicks (a text field asks for text, a menu shows its choices),
//  pushing past the top or bottom scrolls, Menu closes. A link to a website closes the panel and
//  opens in a tab. Rules in docs/engine.md (Extensions).
//

import BrowserCore
import Foundation
import UIKit

/// The panel's focusable surface: Siri Remote touches and presses arrive here.
private final class PagePanelSurface: UIView {
    override var canBecomeFocused: Bool { true }
}

@MainActor
final class ExtensionPageController: UIViewController, WebKitScriptMessageHandler, WebKitNavigationDelegate {
    enum Kind: Equatable {
        case popup
        case options
        /// Another page of the extension, which it opened with `tabs.create`; sized as the options
        /// page.
        case page(String)

        var title: String {
            switch self {
            case .popup: String(localized: "Popup")
            case .options: String(localized: "Options")
            case .page: String(localized: "Page")
            }
        }
    }

    static let handlerName = "__wbExtPage"

    /// The panels on screen, by number (`ExtensionEndpoint.page`).
    private(set) static var open: [Int: ExtensionPageController] = [:]
    private static var nextNumber = 1

    let extensionID: String
    let number: Int
    let kind: Kind
    /// The page's path in the extension.
    let path: String
    private let name: String
    private var engine: WebKitWebView?
    private var engineView: UIView?
    private var schemeHandler: ExtensionSchemeHandler?
    private let answers = ExtensionAnswers()
    private var isReady = false
    private var queue: [String] = []

    private let surface = PagePanelSurface()
    private let card = UIView()
    private let titleLabel = UILabel()
    private let cursor = CursorView()
    private var touchPointer = TouchPointer()
    private var lastTouchPoint: CGPoint?
    private var lastTouchTimestamp: TimeInterval = 0
    private var hoverTask: Task<Void, Never>?

    /// The extension's `kind` page, presented over whatever is on screen. False when the extension
    /// has no such page, does not run, or this WebKit cannot host it.
    @discardableResult
    static func present(extensionID: String, kind: Kind) -> Bool {
        // Not while the last profile's GPU process is still ending (`WebKitProcesses`): a few
        // seconds after a switch, the page would share its shader cache.
        guard WebKitRuntime.canHostExtensions, !WebKitProcesses.isEnding,
            let loaded = ExtensionLibrary.shared.load(extensionID),
            loaded.record.isEnabled,
            let path = Self.path(of: kind, in: loaded),
            let top = topViewController
        else { return false }
        let controller = ExtensionPageController(loaded: loaded, kind: kind, path: path)
        guard controller.engine != nil else { return false }
        top.present(controller, animated: true)
        return true
    }

    private static func path(of kind: Kind, in loaded: ExtensionLibrary.Loaded) -> String? {
        switch kind {
        case .popup: loaded.manifest.popupPage
        case .options: loaded.manifest.optionsPage
        case .page(let path):
            // Only a page that is in its files; the query and fragment stay on the address.
            loaded.files[String(path.prefix { $0 != "?" && $0 != "#" })] != nil ? path : nil
        }
    }

    private static var topViewController: UIViewController? {
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?
            .rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }

    private init(loaded: ExtensionLibrary.Loaded, kind: Kind, path: String) {
        extensionID = loaded.record.id
        name = loaded.record.name
        self.kind = kind
        self.path = path
        number = Self.nextNumber
        Self.nextNumber += 1
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
        makeEngine(loaded)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func makeEngine(_ loaded: ExtensionLibrary.Loaded) {
        guard let configurationClass = WebKitRuntime.configuration, WebKitRuntime.canMakeWebViews,
            let userScriptClass = WebKitRuntime.userScript
        else { return }
        let configuration = configurationClass.init()
        // A store of its own in memory, never WebKit's default one, which a configuration without
        // a store would use.
        guard let setStore = configuration.setWebsiteDataStore,
            let store = WebKitRuntime.websiteDataStore?.nonPersistentDataStore?()
        else { return }
        setStore(store)
        let schemeHandler = ExtensionSchemeHandler(background: extensionID)
        self.schemeHandler = schemeHandler
        ((configuration as AnyObject) as? WebKitURLSchemeHandlers)?.setURLSchemeHandler(
            schemeHandler, forURLScheme: ExtensionRuntime.scheme)
        let context = ExtensionRuntime.Context(
            id: extensionID, manifestJSON: loaded.manifestJSON, messages: loaded.messages,
            uiLanguage: Locale.preferredLanguages.first ?? "en", handlerName: Self.handlerName,
            replyName: ExtensionLibrary.shared.replyName(extensionID), isBackground: false,
            isFirefoxBuild: loaded.manifest.isFirefoxBuild, isPrivateTab: false, isExtensionPage: true,
            acceptLanguages: LanguageSettings.shared.acceptLanguages)
        let controller = configuration.userContentController
        controller.addUserScript(
            userScriptClass.init(source: ExtensionRuntime.shim(context), injectionTime: 0, forMainFrameOnly: true))
        controller.add(self, name: Self.handlerName)
        configuration.allowsInlineMediaPlayback = true
        guard
            let engine = WebKitRuntime.makeWebView(
                frame: .zero, configuration: configuration, for: "an extension's page")
        else { return }
        engine.navigationDelegate = self
        // The browser's agent, as an extension in Safari sees Safari's (docs/engine.md, User agent).
        engine.customUserAgent = BrowserSettings.shared.userAgentMode.userAgent
        if TestMode.inspectable { engine.setInspectable?(true) }
        self.engine = engine
        engineView = engine as? UIView
    }

    // MARK: View

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.uiColor(.scrimModal)
        surface.frame = view.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(surface)

        card.backgroundColor = Theme.uiColor(.surfaceRaised)
        card.layer.cornerRadius = RadiusToken.lg.radius
        card.clipsToBounds = true
        view.addSubview(card)
        titleLabel.text = "\(name): \(kind.title)"
        titleLabel.font = .preferredFont(forTextStyle: .callout)
        titleLabel.textColor = Theme.uiColor(.primary)
        card.addSubview(titleLabel)
        if let engineView {
            engineView.isUserInteractionEnabled = false
            engineView.backgroundColor = .white
            card.addSubview(engineView)
        }
        view.addSubview(cursor)
        let hint = UILabel()
        hint.text = String(
            localized: "Back closes", comment: "The hint on an extension's own page: the remote's Back button closes it"
        )
        hint.font = .preferredFont(forTextStyle: .caption2)
        hint.textColor = Theme.uiColor(.secondary)
        hint.tag = 1
        card.addSubview(hint)

        if let url = URL(string: ExtensionRuntime.url(id: extensionID, path: path)) {
            engine?.load(URLRequest(url: url))
        }
        Self.open[number] = self
        Diagnostics.log(.engine, "Extension \(name): \(kind == .popup ? "popup" : "options page") opened")
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        // A popup is small in Chrome (at most 800 by 600); on a TV it gets a readable panel.
        let size =
            kind == .popup
            ? CGSize(width: min(1100, bounds.width - 160), height: min(860, bounds.height - 120))
            : CGSize(width: bounds.width - 240, height: bounds.height - 120)
        card.frame = CGRect(
            x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width,
            height: size.height)
        titleLabel.frame = CGRect(x: 32, y: 16, width: size.width - 260, height: 48)
        card.viewWithTag(1)?.frame = CGRect(x: size.width - 220, y: 20, width: 200, height: 40)
        engineView?.frame = CGRect(x: 0, y: 76, width: size.width, height: size.height - 76)
        if cursor.hotspot == .zero || !pageRect.contains(cursor.hotspot) {
            cursor.hotspot = CGPoint(x: pageRect.midX, y: pageRect.midY)
        }
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [surface] }

    /// The web view's frame in the panel's coordinates: where the pointer may go.
    private var pageRect: CGRect {
        guard let engineView else { return view.bounds }
        return card.convert(engineView.frame, to: view).insetBy(dx: 4, dy: 4)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        close()
    }

    /// The panel has gone: its ports close and its waiting calls fail.
    private func close() {
        guard Self.open[number] === self else { return }
        Self.open[number] = nil
        hoverTask?.cancel()
        engine?.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
        engine?.navigationDelegate = nil
        engine?.stopLoading()
        answers.failAll()
        ExtensionHost.pageDidClose(self)
    }

    // MARK: Messages

    /// Runs `script` in the page, or once it has loaded.
    func evaluate(_ script: String) {
        guard let engine, Self.open[number] === self else { return }
        if isReady {
            engine.evaluateJavaScript(script, completionHandler: nil)
        } else {
            queue.append(script)
        }
    }

    func didBecomeReady() {
        guard !isReady, let engine else { return }
        isReady = true
        let waiting = queue
        queue = []
        for script in waiting { engine.evaluateJavaScript(script, completionHandler: nil) }
    }

    /// `runtime.sendMessage` from elsewhere in the extension: this page's listeners and their answer.
    func send(text: String, sender: [String: Any]) async -> ExtensionAnswers.Result {
        guard engine != nil, Self.open[number] === self else { return .failed }
        return await answers.send(text: text, sender: sender, extensionID: extensionID) { evaluate($0) }
    }

    func answer(_ reply: Int, text: String?) {
        answers.answer(reply, text: text)
    }

    func userContentController(
        _ userContentController: WebKitUserContentController, didReceive message: WebKitScriptMessage
    ) {
        // Only the extension's own page may post: a frame from anywhere else gets nothing here.
        let origin = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, origin.scheme == ExtensionRuntime.scheme,
            origin.host.lowercased() == extensionID
        else { return }
        ExtensionHost.handlePage(message.body, from: self)
    }

    func webView(
        _ webView: WebKitWebView, decidePolicyFor action: WebKitNavigationAction,
        decisionHandler: @escaping (Int) -> Void
    ) {
        decisionHandler(allows(action) ? 1 : 0)
    }

    /// The page may move between its extension's own pages; a website opens in a tab instead.
    private func allows(_ action: WebKitNavigationAction) -> Bool {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return false }
        if scheme == ExtensionRuntime.scheme { return url.host()?.lowercased() == extensionID }
        guard action.targetFrame?.isMainFrame != false else {
            return scheme == "http" || scheme == "https" || scheme == "about"
        }
        if scheme == "http" || scheme == "https" {
            let browser = view.window?.rootViewController as? BrowserViewController
            dismiss(animated: true) {
                // The extension is the old profile's: its link does not follow a switch into the next one.
                if let browser, !ProfileSwitch.isLeaving(browser) { browser.open(url) }
            }
        }
        return false
    }

    func webViewWebContentProcessDidTerminate(_ webView: WebKitWebView) {
        Diagnostics.log(.engine, "Extension \(name): its \(kind == .popup ? "popup" : "options page")'s process ended")
        dismiss(animated: true)
    }

    // MARK: Remote

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            switch press.type {
            case .menu: dismiss(animated: true)
            case .select: click()
            // A step per press, as on pages (`PointerKeys.tapStep`); swipes cover distance.
            case .upArrow: step(dx: 0, dy: -PointerKeys.tapStep)
            case .downArrow: step(dx: 0, dy: PointerKeys.tapStep)
            case .leftArrow: step(dx: -PointerKeys.tapStep, dy: 0)
            case .rightArrow: step(dx: PointerKeys.tapStep, dy: 0)
            default: unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let handled: Set<UIPress.PressType> = [.menu, .select, .upArrow, .downArrow, .leftArrow, .rightArrow]
        let unhandled = presses.filter { !handled.contains($0.type) }
        if !unhandled.isEmpty { super.pressesEnded(unhandled, with: event) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        touchPointer.begin()
        lastTouchPoint = touch.location(in: view)
        lastTouchTimestamp = touch.timestamp
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let last = lastTouchPoint else { return }
        let point = touch.location(in: view)
        let dt = max(touch.timestamp - lastTouchTimestamp, 1.0 / 240.0)
        lastTouchPoint = point
        lastTouchTimestamp = touch.timestamp
        let move = touchPointer.move(
            dx: Double(point.x - last.x), dy: Double(point.y - last.y), dt: dt,
            multiplier: BrowserSettings.shared.cursorSpeed)
        step(dx: move.dx, dy: move.dy)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lastTouchPoint = nil }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lastTouchPoint = nil }

    /// Moves the pointer; what would take it past the page's top or bottom scrolls the page.
    private func step(dx: Double, dy: Double) {
        let rect = pageRect
        var point = cursor.hotspot
        point.x = max(rect.minX, min(rect.maxX, point.x + dx))
        let wanted = point.y + dy
        point.y = max(rect.minY, min(rect.maxY, wanted))
        cursor.hotspot = point
        let overflow = wanted - point.y
        if overflow != 0, let scrollView = engine?.scrollView {
            let maxY = max(
                0, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
            let minY = -scrollView.adjustedContentInset.top
            var offset = scrollView.contentOffset
            offset.y = max(minY, min(maxY, offset.y + overflow * 2))
            scrollView.setContentOffset(offset, animated: false)
        }
        updateHover()
    }

    /// The pointer's point on the page, in CSS pixels.
    private var pagePoint: CGPoint? {
        guard let scrollView = engine?.scrollView else { return nil }
        let content = view.convert(cursor.hotspot, to: scrollView)
        return PageGeometry.pagePoint(contentPoint: content, zoomScale: scrollView.zoomScale)
    }

    private func updateHover() {
        guard hoverTask == nil, let point = pagePoint else { return }
        hoverTask = Task { [weak self] in
            let result = await self?.run(PageScripts.hoverTest(x: Double(point.x), y: Double(point.y)))
            guard let self else { return }
            self.hoverTask = nil
            self.cursor.isHoveringInteractive = result == "1"
        }
    }

    private func click() {
        guard let point = pagePoint else { return }
        cursor.pulse()
        Task {
            let json = await run(PageScripts.click(x: Double(point.x), y: Double(point.y)))
            handleClickResult(json)
        }
    }

    /// A text field asks for its text, a menu for its choice, as on pages (`BrowserViewController`).
    private func handleClickResult(_ json: String?) {
        guard presentedViewController == nil, let json, let data = json.data(using: .utf8),
            let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let kind = result["kind"] as? String
        else { return }
        let origin = result["origin"] as? String ?? ""
        switch kind {
        case "text":
            let label = (result["label"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let inputType = result["inputType"] as? String ?? "text"
            let field = PageEntryViewController.Field(
                text: result["value"] as? String ?? "",
                placeholder: label.isEmpty ? String(localized: "Enter Text") : label,
                isSecure: inputType == "password", isLiteral: ["email", "url", "password"].contains(inputType))
            let entry = PageEntryViewController(
                title: label.isEmpty ? String(localized: "Enter Text") : label, site: nil, fields: [field],
                primaryTitle: String(localized: "Done")
            ) { [weak self] values, submit in
                Task { _ = await self?.run(PageFill.focusedValue(values.first ?? "", submit: submit, origin: origin)) }
            }
            present(entry, animated: true)
        case "select":
            let options = result["options"] as? [String] ?? []
            guard !options.isEmpty else { return }
            let selected = result["selected"] as? Int ?? -1
            let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
            for (index, option) in options.enumerated() {
                sheet.addAction(
                    UIAlertAction(title: index == selected ? "✓  \(option)" : option, style: .default) {
                        [weak self] _ in
                        Task { _ = await self?.run(PageScripts.selectOption(index)) }
                    })
            }
            sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
            // The options are the page's words: no identifiers, so a private tab's phone list hides them.
            SystemAlertPress.markPageWords(sheet)
            present(sheet, animated: true)
        default:
            break
        }
    }

    /// Runs `script` in the page's main frame; a string or number answer as text.
    private func run(_ script: String) async -> String? {
        guard let engine else { return nil }
        return await withCheckedContinuation { continuation in
            engine.evaluateJavaScript(script, completionHandler: Self.textReply(continuation))
        }
    }

    /// WebKit calls this on the main thread; made outside the actor all the same
    /// (docs/crash-audit.md).
    nonisolated private static func textReply(_ continuation: CheckedContinuation<String?, Never>)
        -> (Any?, (any Error)?) -> Void
    {
        { result, _ in
            let text: String? =
                switch result {
                case let string as String: string
                case let number as NSNumber: number.stringValue
                default: nil
                }
            continuation.resume(returning: text)
        }
    }
}
