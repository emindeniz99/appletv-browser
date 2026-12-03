//
//  PDFReaderViewController.swift
//  Browser
//
//  The PDF reader: a PDF link's document, one page at a time, over the page the link was on
//  (docs/engine.md, PDFs). Mozilla's PDF.js draws each page in a web view of the reader's own
//  (`PDFViewerEngine.swift`), so the file is parsed in WebKit's sandboxed web content process: a
//  damaged or hostile file is an error the page reports, or at worst that process ending, never
//  the app's own. CoreGraphics, which read the file in the app's process and stopped the app on
//  malformed files (docs/bugs/2026-11-15-pdf-parsed-in-app-process.md), is gone.
//
//  The remote stays native (docs/remote-controls.md): Right and Down the next page, Left and Up
//  the previous one; Up at the first page raises the toolbar and Left there opens the sidebar
//  (`PDFPageTurn`). Select zooms the page to twice its fitted size and back; while zoomed, a swipe
//  moves around the page. Back closes the reader onto the page and Play/Pause raises the toolbar,
//  both through the browser, as on any page. Find on Page searches the document's text.
//

import BrowserCore
import UIKit

/// Where the reader stood in normal tabs' documents (`PDFPlaces`): memory only, for the app's run,
/// emptied when another profile opens. Private tabs keep theirs in `PrivateSession`.
enum PDFReaderSession {
    static var places = PDFPlaces()
}

final class PDFReaderViewController: UIViewController, WebKitNavigationDelegate {
    /// What the reader asks of the browser.
    struct Actions {
        /// The page shown, from 0, to keep as the document's place.
        var pageChanged: (Int) -> Void
        var raiseToolbar: () -> Void
        var openSidebar: () -> Void
        /// The reader cannot show the file; `detail` is for the diagnostics log.
        var failed: (_ failure: Failure, _ detail: String) -> Void
    }

    enum Failure {
        /// Locked with a password.
        case locked
        /// PDF.js made no document of it, the reader's web content process ended, or the page
        /// stayed silent.
        case unreadable
        /// More than `PDFResponse.maximumPages`.
        case tooManyPages
    }

    private let document: OpenDocument
    private let isPrivate: Bool
    private let startPage: (Int) -> Int
    private let actions: Actions
    private let surface = ReaderSurface()
    private let badge = ChromeBackdropView()
    private let badgeLabel = UILabel()
    private var hideBadge: DispatchWorkItem?
    private var engine: WebKitWebView?
    private var engineView: UIView?
    private var schemeHandler: PDFViewerSchemeHandler?
    private let messages = PDFViewerMessages()
    private var openTimeout: Task<Void, Never>?
    /// Set once the reader has given up or closed: nothing more is reported.
    private var isFinished = false
    private var documentTitle = ""
    private var pageCount = 0
    private var page = 0
    private var isZoomed = false
    /// The page's answers to `find` and `findStep`, by the number each call carried.
    private var replies: [Int: CheckedContinuation<String?, Never>] = [:]
    private var nextReply = 1
    private lazy var pan: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        pan.isEnabled = false
        return pan
    }()

    /// `startPage` gets the page count and answers the page to open at, from 0.
    init(document: OpenDocument, isPrivate: Bool, startPage: @escaping (Int) -> Int, actions: Actions) {
        self.document = document
        self.isPrivate = isPrivate
        self.startPage = startPage
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
        messages.reader = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        view = surface
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // A view of its own, not the surface's background: the browser clears every cover's
        // background (`setCover`), which let the web page show around the sheet.
        let backdrop = UIView(frame: surface.bounds)
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backdrop.backgroundColor = Theme.uiColor(.neutral)
        surface.addSubview(backdrop)
        surface.clipsToBounds = true
        surface.isAccessibilityElement = true
        surface.accessibilityIdentifier = "pdf.reader"
        surface.addGestureRecognizer(pan)

        badge.isPrivate = isPrivate
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.alpha = 0
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.font = .preferredFont(forTextStyle: .callout)
        badgeLabel.adjustsFontForContentSizeCategory = true
        badgeLabel.textColor = Theme.uiColor(.primary)
        badgeLabel.textAlignment = .center
        badgeLabel.lineBreakMode = .byTruncatingMiddle
        badge.addSubview(badgeLabel)
        surface.addSubview(badge)
        let side = CGFloat(SpacingToken.gutter.value)
        // The capsule is as tall as a toast (`ToastView`: 22 pt above and below its Callout line), and
        // its bottom is on the safe area's edge: at 40 pt it sat 20 pt outside it (design review,
        // 2026-11-16).
        let edge: CGFloat = 22
        NSLayoutConstraint.activate([
            badge.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
            badge.bottomAnchor.constraint(
                equalTo: surface.bottomAnchor, constant: -CGFloat(SpacingToken.safeTop.value)),
            badge.widthAnchor.constraint(lessThanOrEqualTo: surface.widthAnchor, multiplier: 0.7),
            badgeLabel.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: side),
            badgeLabel.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -side),
            badgeLabel.topAnchor.constraint(equalTo: badge.topAnchor, constant: edge),
            badgeLabel.bottomAnchor.constraint(equalTo: badge.bottomAnchor, constant: -edge),
        ])

        openTimeout = Task { [weak self] in
            try? await Task.sleep(for: PDFViewer.openTimeout)
            guard !Task.isCancelled, let self, self.pageCount == 0 else { return }
            self.fail(.unreadable, detail: "no answer from PDF.js in \(PDFViewer.openTimeout)")
        }
        Task { [weak self] in
            let rules = await PDFViewerRules.list()
            // A web view made before the last profile's GPU process ended would share its cache.
            await WebKitProcesses.ended()
            self?.makeEngine(rules: rules)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let engineView, engineView.frame != surface.bounds else { return }
        engineView.frame = surface.bounds
        // A new size draws the page again for it.
        if pageCount > 0 { run(PDFViewer.show(page: page, zoomed: isZoomed)) }
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent == nil { close() }
    }

    // MARK: Engine

    /// The reader's web view: a store of its own in memory, the `wbpdf:` scheme for its page,
    /// PDF.js and the document, the rule list that blocks the network, and a handler only the
    /// reader's page may post to. Without a store in memory there is no reader: WebKit's default
    /// store would keep what the page did on disk.
    private func makeEngine(rules: WebKitContentRuleList?) {
        guard !isFinished else { return }
        guard WebKitRuntime.canServeSchemes, let configurationClass = WebKitRuntime.configuration,
            WebKitRuntime.canMakeWebViews,
            let store = WebKitRuntime.websiteDataStore?.nonPersistentDataStore?()
        else { return fail(.unreadable, detail: "this WebKit cannot host the reader's page") }
        let configuration = configurationClass.init()
        guard let setStore = configuration.setWebsiteDataStore,
            let schemes = (configuration as AnyObject) as? WebKitURLSchemeHandlers
        else { return fail(.unreadable, detail: "this WebKit cannot host the reader's page") }
        setStore(store)
        let handler = PDFViewerSchemeHandler(file: document.file)
        schemeHandler = handler
        schemes.setURLSchemeHandler(handler, forURLScheme: PDFViewer.scheme)
        let controller = configuration.userContentController
        if let rules, let lists = (controller as AnyObject) as? WebKitUserContentRuleLists { lists.add(rules) }
        controller.add(messages, name: PDFViewer.handlerName)
        guard
            let engine = WebKitRuntime.makeWebView(
                frame: surface.bounds, configuration: configuration, for: "the PDF reader")
        else { return fail(.unreadable, detail: "no web view") }
        engine.navigationDelegate = self
        if TestMode.inspectable { engine.setInspectable?(true) }
        guard let engineView = engine as? UIView else { return fail(.unreadable, detail: "no web view") }
        self.engine = engine
        self.engineView = engineView
        // The surface keeps focus and the remote; the page only draws.
        engineView.isUserInteractionEnabled = false
        engineView.accessibilityElementsHidden = true
        engineView.isOpaque = false
        engineView.backgroundColor = .clear
        engine.scrollView.backgroundColor = .clear
        engine.scrollView.showsVerticalScrollIndicator = false
        engine.scrollView.showsHorizontalScrollIndicator = false
        engine.scrollView.contentInsetAdjustmentBehavior = .never
        engineView.frame = surface.bounds
        surface.insertSubview(engineView, belowSubview: badge)
        engine.load(URLRequest(url: PDFViewer.pageURL))
    }

    /// The page's messages (`PDFViewerMessages` checks where they came from).
    func received(_ message: PDFViewer.Message) {
        guard !isFinished else { return }
        switch message {
        case .opened(let count, let title):
            guard pageCount == 0 else { return }
            openTimeout?.cancel()
            // PDF.js counts the pages from the file's page tree as it opens it, before any is drawn.
            guard count <= PDFResponse.maximumPages else {
                return fail(.tooManyPages, detail: "\(count) pages")
            }
            pageCount = count
            documentTitle = PDFTitle.display(
                documentTitle: title, suggestedFilename: document.suggestedFilename, url: document.address)
            show(page: startPage(count), announce: false)
        case .failed(let locked, let detail):
            fail(locked ? .locked : .unreadable, detail: detail)
        case .shown(let shown, let failure):
            if let failure { Diagnostics.log(.navigation, "PDF page \(shown + 1) not drawn: \(failure)") }
        case .moved(let target):
            guard target < pageCount, target != page else { return }
            page = target
            pageMoved(announce: true)
        case .reply(let id, let value):
            replies.removeValue(forKey: id)?.resume(returning: value)
        }
    }

    private func fail(_ failure: Failure, detail: String) {
        guard !isFinished else { return }
        isFinished = true
        openTimeout?.cancel()
        // After this pass: the browser takes the reader away in answer.
        DispatchQueue.main.async { [actions] in actions.failed(failure, detail) }
    }

    /// The reader is off screen for good: the page stops, the document is let go of, and waiting
    /// calls get no answer.
    private func close() {
        isFinished = true
        openTimeout?.cancel()
        for reply in replies.values { reply.resume(returning: nil) }
        replies = [:]
        engine?.configuration.userContentController.removeScriptMessageHandler(forName: PDFViewer.handlerName)
        engine?.navigationDelegate = nil
        engine?.stopLoading()
        engineView?.removeFromSuperview()
        schemeHandler?.file = nil
        engine = nil
        engineView = nil
    }

    /// Runs `script` in the reader's page.
    private func run(_ script: String) {
        engine?.evaluateJavaScript(script, completionHandler: nil)
    }

    /// Runs a call that answers through the handler (`PDFViewer.find`, `findStep`).
    private func ask(_ make: (Int) -> String) async -> String? {
        guard let engine, !isFinished, pageCount > 0 else { return nil }
        let id = nextReply
        nextReply += 1
        return await withCheckedContinuation { continuation in
            replies[id] = continuation
            engine.evaluateJavaScript(make(id), completionHandler: nil)
        }
    }

    // MARK: Navigation

    /// The page stays the reader's own: nothing navigates it elsewhere.
    func webView(
        _ webView: WebKitWebView, decidePolicyFor action: WebKitNavigationAction,
        decisionHandler: @escaping (Int) -> Void
    ) {
        let isPage = action.request.url == PDFViewer.pageURL && action.targetFrame?.isMainFrame == true
        decisionHandler(isPage ? 1 : 0)
    }

    func webView(
        _ webView: WebKitWebView, didFailProvisionalNavigation navigation: AnyObject?, withError error: any Error
    ) {
        fail(.unreadable, detail: "the reader's page did not load: \((error as NSError).code)")
    }

    /// A file that took PDF.js's process down ends here, with the app still running.
    func webViewWebContentProcessDidTerminate(_ webView: WebKitWebView) {
        fail(.unreadable, detail: "the reader's web content process ended")
    }

    // MARK: Pages

    private func show(page target: Int, announce: Bool, keepZoom: Bool = false) {
        guard pageCount > 0, target >= 0, target < pageCount else { return }
        page = target
        if !keepZoom { isZoomed = false }
        pan.isEnabled = isZoomed
        run(PDFViewer.show(page: target, zoomed: isZoomed))
        pageMoved(announce: announce)
    }

    /// The place, the capsule and VoiceOver follow the page.
    private func pageMoved(announce: Bool) {
        actions.pageChanged(page)
        let position = String(localized: "Page \(page + 1) of \(pageCount)")
        badgeLabel.text = "\(documentTitle) · \(position)"
        surface.accessibilityLabel = "\(documentTitle), \(position)"
        if announce, UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: position)
        }
        showBadge()
    }

    /// The title and page show on opening and after each turn, then fade, so the page is the hero.
    private func showBadge() {
        hideBadge?.cancel()
        UIView.animate(withDuration: 0.2) { self.badge.alpha = 1 }
        let item = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.4) { self?.badge.alpha = 0 }
        }
        hideBadge = item
        DispatchQueue.main.asyncAfter(deadline: .now() + MotionToken.hintVisible.value, execute: item)
    }

    // MARK: Find on Page

    /// How many times `query` appears in the document's text; the next `findStep(1)` goes to the
    /// first match at or after the page on screen.
    func find(_ query: String) async -> Int {
        Int(await ask { PDFViewer.find(id: $0, query: query) } ?? "") ?? 0
    }

    /// Goes to the next (1) or previous (-1) match, on its page, and answers "current/total".
    func findStep(_ delta: Int) async -> String {
        await ask { PDFViewer.findStep(id: $0, delta: delta) } ?? "0/0"
    }

    /// Takes the marks off: the find bar closed.
    func endFind() {
        Task { _ = await find("") }
    }

    // MARK: Remote

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses where !handle(press) { unhandled.insert(press) }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    private func handle(_ press: UIPress) -> Bool {
        guard pageCount > 0, !isFinished else { return false }
        let arrow: PDFPageTurn.Arrow
        switch press.type {
        case .upArrow: arrow = .up
        case .downArrow: arrow = .down
        case .leftArrow, .pageUp: arrow = .left
        case .rightArrow, .pageDown: arrow = .right
        case .select:
            isZoomed.toggle()
            show(page: page, announce: false, keepZoom: true)
            return true
        default: return false
        }
        switch PDFPageTurn.action(for: arrow, page: page, pageCount: pageCount) {
        case .page(let target): show(page: target, announce: true)
        case .raiseToolbar: actions.raiseToolbar()
        case .openSidebar: actions.openSidebar()
        case .nothing: break
        }
        return true
    }

    /// The touch surface moves the zoomed page as a finger moves paper: the page follows the swipe.
    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard isZoomed else { return }
        let moved = gesture.translation(in: surface)
        gesture.setTranslation(.zero, in: surface)
        run(PDFViewer.scroll(byX: Double(moved.x), y: Double(moved.y)))
    }
}

/// The reader's own focusable view, so the remote's presses reach the reader.
private final class ReaderSurface: UIView {
    override var canBecomeFocused: Bool { true }
}
