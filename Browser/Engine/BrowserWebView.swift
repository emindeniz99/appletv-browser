//
//  BrowserWebView.swift
//  Browser
//
//  The page view a tab shows: a system WKWebView, loaded at run time through the protocols in
//  WebKitBridge.swift, wrapped in a plain UIView with a small Swift API for the rest of the app.
//

import BrowserCore
import UIKit

protocol BrowserWebViewDelegate: AnyObject {
    /// Asked before every navigation: in the main frame, in subframes, and for a new window.
    /// `isRedirect`: a server redirect of a load already under way (false where WebKit cannot
    /// say).
    func webView(
        _ webView: BrowserWebView, shouldStartLoad request: URLRequest, kind: NavigationKind,
        destination: NavigationTarget, isRedirect: Bool
    ) -> Bool
    func webViewDidStartLoad(_ webView: BrowserWebView)
    func webViewDidFinishLoad(_ webView: BrowserWebView)
    func webView(_ webView: BrowserWebView, didFailLoad error: any Error)
    /// The title, URL, progress, loading state or history changed.
    func webViewDidChangeState(_ webView: BrowserWebView)
    /// A frame of the page asked for a new window at an http(s) address or a blank one (nil, or
    /// `about:blank`): `window.open`, or a `target=_blank` link or form. WebKit asks for every one,
    /// a user gesture or not. `source`: the page's `window.open`, a form or a link, from the
    /// navigation type. Returns the view made from `configuration` for the window
    /// (`init(window:…)`), which WebKit then loads (a form's POST with its body) and links to its
    /// opener; nil opens nothing in WebKit's eyes (`window.open` returns null, a form's request
    /// goes nowhere), whatever the browser opened itself.
    func webView(
        _ webView: BrowserWebView, requestsWindowWith url: URL?, source: PageWindow.Source,
        configuration: WebKitWebViewConfiguration
    ) -> BrowserWebView?
    /// The page of a view made for a window (`isWindow`) called `window.close()`.
    func webViewDidClose(_ webView: BrowserWebView)
    /// A frame, the main frame or any subframe, posted `body` to the video message handler.
    func webView(_ webView: BrowserWebView, didReceiveVideoMessage body: Any, from frame: WebKitFrameInfo)
    /// The compiled list `list` stopped the load of `url` for this page. A load two lists block
    /// is reported once per list.
    func webViewDidBlockLoad(_ webView: BrowserWebView, url: URL, list: String)
    /// A script in WebKit's client world, or beside the video bridge in its world (`ClientScript`),
    /// posted `body` to its handler `name`, from the main frame or a subframe. Only that world has
    /// these handlers, so the page's own scripts cannot post to them.
    func webView(
        _ webView: BrowserWebView, didReceiveClientMessage body: Any, named name: String, from frame: WebKitFrameInfo)
    /// The main frame committed a navigation: a new document replaced the old one.
    func webViewDidCommitLoad(_ webView: BrowserWebView)
    /// Whether the page's own JavaScript may run on `page` (This Site > JavaScript), asked for
    /// each navigation the browser allows.
    func webView(_ webView: BrowserWebView, allowsJavaScriptOn page: URL?) -> Bool
    /// Whether pages ask sites not to sell or share the user's data (Settings > Privacy > Global
    /// Privacy Control).
    var sendsGlobalPrivacyControl: Bool { get }
    /// The https upgrade for a main-frame navigation to `url` the browser allows (`HTTPSFirst`).
    func webView(_ webView: BrowserWebView, httpsPolicyFor url: URL?) -> HTTPSFirst.Policy
    /// This Site's choices for `page` that WebKit applies per navigation: Strict Security and
    /// the referrer. Asked for each navigation the browser allows.
    func webView(_ webView: BrowserWebView, sitePreferencesFor page: URL?) -> SitePreferences
    /// The page's web content process ended (often memory on Apple TV); the view shows nothing.
    /// `reason` is WebKit's `_WKProcessTerminationReason`, nil from a WebKit without that call.
    func webViewContentProcessDidTerminate(_ webView: BrowserWebView, reason: Int?)
    /// The page entered, left or is moving in or out of element full screen (`fullscreenState`).
    func webViewFullscreenDidChange(_ webView: BrowserWebView)
    /// A frame called `alert`, `confirm` or `prompt`. `answer` must get a reply; one released
    /// unanswered replies `.dismissed` by itself.
    func webView(
        _ webView: BrowserWebView, runs dialog: JavaScriptDialog, fromHost host: String?,
        answer: OnceReply<JavaScriptDialog.Answer>)
    /// The page's own host asks for a user name and password (HTTP Basic or Digest,
    /// `HTTPSignIn`). `answer` takes the credential, or nil to go on without one, so the
    /// server's 401 page shows; one released unanswered replies nil.
    func webView(_ webView: BrowserWebView, asksSignIn prompt: HTTPSignIn.Prompt, answer: OnceReply<URLCredential?>)
    /// A server shows `trust` for `host` and `port` (0 when WebKit names none): true accepts it
    /// without WebKit's check, because the user chose Visit This Website Anyway for that
    /// certificate there (`CertificateExceptions.allows`).
    func webView(_ webView: BrowserWebView, acceptsServerTrust trust: SecTrust, host: String, port: Int) -> Bool
    /// A main-frame response is a PDF, or a file WebKit cannot show whose bytes may be one
    /// (`PDFResponse`). True turns it into a download for the reader; false leaves it to WebKit.
    func webView(_ webView: BrowserWebView, takesDocument response: URLResponse) -> Bool
    /// The download WebKit made of a response the tab took.
    func webView(_ webView: BrowserWebView, downloadsDocument download: WebKitDownload, response: URLResponse)
    /// The main frame's answer for the load in progress, which WebKit is about to show (not a
    /// document the tab took). Its HTTP status decides the error screen (`HTTPErrorPage`).
    func webView(_ webView: BrowserWebView, willShowMainFrameAnswer response: URLResponse)
}

final class BrowserWebView: UIView {

    /// True when this OS has a WebKit the browser can load.
    static var isEngineAvailable: Bool { WebKitRuntime.isAvailable }

    weak var delegate: BrowserWebViewDelegate?

    /// Private web views keep cookies and storage in memory only (see WebsiteData).
    let isPrivate: Bool
    /// Made from the configuration WebKit passed for a page's window (`init(window:…)`): WebKit
    /// links it to its opener, and its page may close it with `window.close()`.
    let isWindow: Bool

    private let engine: WebKitWebView
    private let engineView: UIView
    private let userContentController: WebKitUserContentController
    private let videoMessageName: String
    /// The world the video bridge and its handler live in (`PageScripts.videoBridge`), nil when
    /// they run in the page's world on a WebKit without content worlds.
    private let videoWorld: WebKitContentWorld?
    /// The client-world scripts' handlers and the world they listen in, nil when this WebKit
    /// cannot run a script in the client world.
    private let clientMessageNames: [String]
    /// The handlers of the scripts beside the bridge (`BaseScripts.videoClient`), in `videoWorld`;
    /// none without content worlds.
    private let videoClientMessageNames: [String]
    private let clientWorld: WebKitContentWorld?
    private let coordinator = Coordinator()
    /// The content rule lists attached to this view.
    private var attachedRuleLists: [WebKitContentRuleList] = []
    /// The page a main-frame navigation is loading, set as it is allowed, before its first request:
    /// the add-on scripts and sheets for the next document follow it. The page on screen keeps its
    /// own choices until the new one commits: the block lists per page (`ruleListsFor`), and a
    /// frame's JavaScript and per-load choices from `committedURL`
    /// (docs/bugs/2026-12-04-pending-load-reaches-old-page.md).
    private var blockingPage: URL?
    /// The address at the last main-frame commit, for a WebKit without `_committedURL`.
    private var committedAtLast: URL?
    /// The controller's content rule list methods, nil when this WebKit lacks them.
    private let ruleLists: WebKitUserContentRuleLists?
    /// The user scripts every page gets, put back whenever the page's advanced rules change, and
    /// made again with new names at each main-frame navigation that leaves the document.
    private var baseUserScripts: [WebKitUserScript]
    /// The scripts beyond the base ones injected for the page now loading (`PageAddOns`).
    private var pageScripts: [PageScript] = []
    /// The style sheets WebKit applies to this view's pages (`PageAddOns.styleSheets`).
    private var styleSheets: [PageStyleSheet] = []
    /// WebKit's objects for them, to remove one by one (`WebKitUserStyleSheets`).
    private var addedStyleSheets: [WebKitUserStyleSheet] = []
    /// The block lists' CSS for the hosts of this view's last pages, as user style sheets.
    private var advancedStyleSheets = AdvancedStyleSheets()
    /// What Answer Cookie Banners hides in the page shown now (`CookieBannerSheets`).
    private var cookieBannerSheets = CookieBannerSheets<WebKitUserStyleSheet>()
    /// The web view's preferences, nil when this WebKit cannot set a minimum font size.
    private let preferences: WebKitPreferences?
    /// The Media Session API switch of the same preferences (Hide What's Playing), nil when this
    /// WebKit has none.
    private let mediaSession: WebKitMediaSessionPreference?
    /// WebKit's own text autosizing setting, put back while no minimum is set.
    private let autosizesText: Bool
    /// Message handlers added for add-on scripts, as "world|name" ("|name" in the page world):
    /// WebKit refuses a second handler with the same name in a world.
    private var registeredHandlers: Set<String> = []
    /// The handlers added in named worlds, to remove when the view goes.
    private var namedHandlers: [(world: String, name: String)] = []
    /// The tab's number for extensions (`ExtensionHost.tabID`), to close its ports when it goes.
    private var extensionTab = 0

    /// Key paths of `WKWebView` whose changes the tab shows.
    private static let observedKeyPaths = ["title", "URL", "loading", "estimatedProgress", "canGoBack", "canGoForward"]
    /// The page's colours, observed too where this WebKit has them (`WebKitWebViewPageColors`).
    private static let pageColorKeyPaths = ["themeColor", "underPageBackgroundColor"]
    /// `WKWebView.fullscreenState`, observed when this WebKit has element full screen.
    fileprivate static let fullscreenKeyPath = "fullscreenState"
    /// What this view observes: `observedKeyPaths`, the page colours where WebKit has them, and
    /// `fullscreenState` where it has element full screen.
    private let keyPaths: [String]

    /// A script that runs at document start in every frame, in WebKit's default client world, and
    /// posts to `window.webkit.messageHandlers[messageName]`, a handler only that world has.
    struct ClientScript {
        var source: String
        var messageName: String
    }

    /// The scripts every page gets, made for one main-frame navigation's channel. `page` runs at
    /// document start in every frame, in the page's own world, and has no handler there. `video`
    /// runs in every frame in the video bridge's world (`videoWorld`) and posts to its handler,
    /// which only that world has; without content worlds it runs in the page's world with its
    /// handler there, as before 2026-12-01. `videoClient` run after it in the same world, each with
    /// its handler there, and share that world's `window` with the bridge (its `__wbVideo`); without
    /// content worlds they do not run. `client` run in every frame in the default client world;
    /// without content worlds they do not run. Each script's handler name stays the same from one
    /// navigation to the next.
    struct BaseScripts {
        var page: String
        var video: ClientScript
        var videoClient: [ClientScript]
        var client: [ClientScript]
    }

    /// The names the page-world scripts of the page now loading carry (`PageWorldNames`), new for
    /// each main-frame navigation that leaves the document (`willLoadPage`): the base scripts and
    /// the userscripts take them from here. A page reads them in a frame it prepared before the
    /// frame's first document, so they must name no more than that page load
    /// (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
    private var pageWorldNames: PageWorldNames
    /// The names the user scripts WebKit holds were made with.
    private var appliedNames: PageWorldNames

    /// The channel of the page-world scripts WebKit holds (`PageWorldNames.channel`), for the events
    /// the bridge's world sends them (`PageScripts.gamepadState`).
    var pageChannel: String { appliedNames.channel }
    /// Makes the base scripts for a channel (`BaseScripts`).
    private let makeBaseScripts: (String) -> BaseScripts

    /// `baseScripts` makes the scripts every page gets for a channel (`BaseScripts`); it is asked
    /// again at each main-frame navigation that leaves the document. Returns nil when WebKit
    /// cannot be loaded; for a private view, when it cannot get a non-persistent data store (a
    /// private page never falls back to the persistent one); and for a normal view, when the
    /// profile has no store of its own (Guest, or a WebKit that cannot keep profiles apart).
    ///
    /// `window`: the configuration WebKit passed to `createWebViewWith` for a page's window. WebKit
    /// requires the view to be made from it, with the opener's process pool and data store, and
    /// raises otherwise; it already carries the opener's store and URL scheme handlers, which
    /// cannot be set twice. It shares the opener's user content controller, so the view gets one
    /// of its own: the opener's scripts and message handlers stay the opener's. The preferences
    /// object stays shared; everything the browser sets on it is app-wide. Nil when the store is
    /// not the one `isPrivate` asks for. The caller never loads it: WebKit loads the window's page.
    init?(
        userAgent: String?, baseScripts: @escaping (String) -> BaseScripts, isPrivate: Bool,
        window: WebKitWebViewConfiguration? = nil
    ) {
        guard let configurationClass = WebKitRuntime.configuration, WebKitRuntime.canMakeWebViews,
            let userScriptClass = WebKitRuntime.userScript
        else { return nil }
        let configuration = window ?? configurationClass.init()
        if let window {
            guard let controllerClass = WebKitRuntime.userContentController,
                window.websiteDataStore.isPersistent == !isPrivate
            else { return nil }
            window.userContentController = controllerClass.init()
        } else if isPrivate {
            // The store must be on the configuration before the web view exists.
            guard let setStore = configuration.setWebsiteDataStore, let store = WebsiteData.currentPrivateStore()
            else { return nil }
            setStore(store)
            guard !configuration.websiteDataStore.isPersistent else { return nil }
        } else {
            // Only the profile's own store: a configuration left without one would load the page
            // through WebKit's default store, which no profile owns.
            guard let setStore = configuration.setWebsiteDataStore, let store = WebsiteData.persistentStore
            else { return nil }
            setStore(store)
        }
        // Extensions' web-accessible resources (`wbext:`); the handler serves nothing else to a tab.
        // A window's configuration has its opener's already, and WebKit raises on a second one.
        if window == nil, WebKitRuntime.canHostExtensions {
            ((configuration as AnyObject) as? WebKitURLSchemeHandlers)?.setURLSchemeHandler(
                ExtensionSchemeHandler.pages, forURLScheme: ExtensionRuntime.scheme)
        }
        let userContentController = configuration.userContentController
        let names = PageWorldNames.random()
        let base = baseScripts(names.channel)
        // The video bridge: in a world of the browser's, which reads closed shadow roots where this
        // WebKit can make one, so a video in one is still found; else the default client world. Its
        // handler is there alone: a page's world with no handler has no `window.webkit`
        // (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md).
        var videoWorld: WebKitContentWorld?
        if let (clientWorld, _) = WebKitRuntime.clientWorldScripts,
            let worlds = (userContentController as AnyObject) as? WebKitUserContentWorlds
        {
            let world = WebKitRuntime.pointerWorld ?? clientWorld
            worlds.add(coordinator, contentWorld: world, name: base.video.messageName)
            videoWorld = world
        }
        if videoWorld == nil { userContentController.add(coordinator, name: base.video.messageName) }
        var videoClientMessageNames: [String] = []
        if let videoWorld, let worlds = (userContentController as AnyObject) as? WebKitUserContentWorlds {
            for script in base.videoClient {
                worlds.add(coordinator, contentWorld: videoWorld, name: script.messageName)
                videoClientMessageNames.append(script.messageName)
            }
        }
        var clientWorld: WebKitContentWorld?
        var clientMessageNames: [String] = []
        if let (world, _) = WebKitRuntime.clientWorldScripts,
            let worlds = (userContentController as AnyObject) as? WebKitUserContentWorlds
        {
            for client in base.client {
                worlds.add(coordinator, contentWorld: world, name: client.messageName)
                clientMessageNames.append(client.messageName)
            }
            clientWorld = world
        }
        let baseUserScripts = Self.userScripts(
            base, page: userScriptClass, videoWorld: videoWorld, clientWorld: clientWorld)
        for script in baseUserScripts { userContentController.addUserScript(script) }
        // Reading > Minimum Font Size: the web view keeps this object, so later changes reach it.
        let preferences =
            WebKitRuntime.canSetMinimumFontSize
            ? ((configuration as AnyObject) as? WebKitConfigurationPreferences)?.preferences : nil
        configuration.allowsInlineMediaPlayback = true
        // No Picture in Picture of WebKit's own: it would be a second AVKit player the browser knows
        // nothing of (docs/engine.md, Picture in Picture). WebKit's own answer, so the page's
        // `webkitSupportsPresentationMode` stays WebKit's and gives nothing away.
        configuration.setAllowsPictureInPictureMediaPlayback?(false)
        // Hide What's Playing from Other Devices: no Media Session API, so a page's title, artist
        // and artwork never reach Now Playing (`NowPlayingPrivacy`). Kept by the web view, so a
        // change of the setting reaches it (`setHidesNowPlaying`).
        let mediaSession =
            WebKitRuntime.canTurnOffMediaSession
            ? (((configuration as AnyObject) as? WebKitConfigurationPreferences)?.preferences as AnyObject?)
                as? WebKitMediaSessionPreference : nil
        mediaSession?.setMediaSessionEnabled(!BrowserSettings.shared.hidesNowPlaying)
        // A page's `requestFullscreen` shows the element in WebKit's own full-screen window; the
        // browser keeps its pointer and the remote over it (BrowserViewController).
        let hasElementFullscreen = WebKitRuntime.canShowElementFullscreen
        if hasElementFullscreen, let access = (configuration as AnyObject) as? WebKitConfigurationPreferences,
            let fullscreen = (access.preferences as AnyObject) as? WebKitElementFullscreen
        {
            fullscreen.setElementFullscreenEnabled(true)
        }
        // `-WBWebGPU YES` (C53, a probe): WebKit's WebGPU feature, off on tvOS, on for this launch.
        if TestMode.webGPU, let access = (configuration as AnyObject) as? WebKitConfigurationPreferences {
            Self.enableWebGPU(in: access.preferences as AnyObject)
        }
        // Dark Pages' colour filter: WebKit parses `-apple-color-filter` only in a web view made with
        // the switch on. On for every view, as Dark Pages can change while a page is open; the rule
        // that uses it applies only to a darkened page (`DarkPagesStyle`).
        if Self.filtersColors {
            ((configuration as AnyObject) as? WebKitColorFilterSwitch)?.setColorFilterEnabled(true)
        }
        // A page's windows (`window.open`, `target=_blank` links and forms) are WebKit's own, and
        // WebKit asks the UI delegate for every one, a user gesture or not, so `PopupPolicy` decides
        // and This Site > Pop-ups can allow one without a click. Nothing of the browser's in the
        // page's world has to catch them (docs/bugs/2026-11-21-bootstrap-names-identify-browser.md).
        if WebKitRuntime.asksForEveryWindow,
            let access = (configuration as AnyObject) as? WebKitConfigurationPreferences,
            let popups = (access.preferences as AnyObject) as? WebKitPopupPreference
        {
            popups.javaScriptCanOpenWindowsAutomatically = true
        }
        // Clicks are synthesised in the page, so they carry no user gesture; without this a
        // page's own play button could not start its video.
        configuration.mediaTypesRequiringUserActionForPlayback = 0

        guard
            let engine = WebKitRuntime.makeWebView(
                frame: .zero, configuration: configuration, for: isPrivate ? "a private tab" : "a tab"),
            let engineView = engine as? UIView, !isPrivate || !engine.configuration.websiteDataStore.isPersistent
        else { return nil }
        self.isPrivate = isPrivate
        isWindow = window != nil
        self.engine = engine
        self.engineView = engineView
        self.userContentController = userContentController
        ruleLists =
            WebKitRuntime.canAttachRuleLists ? (userContentController as AnyObject) as? WebKitUserContentRuleLists : nil
        self.videoMessageName = base.video.messageName
        self.videoWorld = videoWorld
        self.clientMessageNames = clientMessageNames
        self.videoClientMessageNames = videoClientMessageNames
        self.clientWorld = clientWorld
        self.baseUserScripts = baseUserScripts
        pageWorldNames = names
        appliedNames = names
        makeBaseScripts = baseScripts
        self.preferences = preferences
        self.mediaSession = mediaSession
        autosizesText = preferences?.textAutosizingEnabled ?? true
        keyPaths =
            Self.observedKeyPaths + (WebKitRuntime.hasPageColors ? Self.pageColorKeyPaths : [])
            + (hasElementFullscreen ? [Self.fullscreenKeyPath] : [])
        super.init(frame: .zero)

        backgroundColor = .black
        clipsToBounds = true
        engineView.frame = bounds
        engineView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        engineView.backgroundColor = .white
        // The browser drives the page from the Siri Remote itself, so the engine never takes
        // input or focus directly.
        engineView.isUserInteractionEnabled = false
        let scrollView = engine.scrollView
        scrollView.bounces = true
        scrollView.showsVerticalScrollIndicator = true
        addSubview(engineView)

        engine.customUserAgent = userAgent
        if TestMode.inspectable { engine.setInspectable?(true) }
        applyContentBlocker()
        NotificationCenter.default.addObserver(
            self, selector: #selector(applyContentBlocker), name: .contentBlockerDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(applyContentBlocker), name: .addOnsDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(applyContentBlocker), name: .extensionRulesDidChange, object: nil)
        coordinator.owner = self
        // A tab number for extensions' `tabs.query`, given now so every tab is listed.
        extensionTab = ExtensionHost.tabID(for: self)
        UserscriptHost.register(self)
        engine.navigationDelegate = coordinator
        engine.uiDelegate = coordinator
        if let object = engine as? NSObject {
            for keyPath in keyPaths {
                object.addObserver(coordinator, forKeyPath: keyPath, options: [], context: nil)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    isolated deinit {
        if let object = engine as? NSObject {
            for keyPath in keyPaths {
                object.removeObserver(coordinator, forKeyPath: keyPath)
            }
        }
        engine.navigationDelegate = nil
        engine.uiDelegate = nil
        // The controller keeps its handler alive; remove it so the coordinator can go.
        if let videoWorld, let worlds = (userContentController as AnyObject) as? WebKitUserContentWorlds {
            worlds.removeScriptMessageHandler(forName: videoMessageName, contentWorld: videoWorld)
            for name in videoClientMessageNames {
                worlds.removeScriptMessageHandler(forName: name, contentWorld: videoWorld)
            }
        } else {
            userContentController.removeScriptMessageHandler(forName: videoMessageName)
        }
        if let clientWorld, let worlds = (userContentController as AnyObject) as? WebKitUserContentWorlds {
            for name in clientMessageNames {
                worlds.removeScriptMessageHandler(forName: name, contentWorld: clientWorld)
            }
        }
        for name in registeredHandlers where name.hasPrefix("|") {
            userContentController.removeScriptMessageHandler(forName: String(name.dropFirst()))
        }
        if let worlds = (userContentController as AnyObject) as? WebKitUserContentWorlds {
            for (worldName, name) in namedHandlers {
                guard let (world, _) = WebKitRuntime.namedWorldScripts(worldName) else { continue }
                worlds.removeScriptMessageHandler(forName: name, contentWorld: world)
            }
        }
        engine.stopLoading()
        ExtensionHost.tabClosed(extensionTab)
    }

    // MARK: State

    var scrollView: UIScrollView { engine.scrollView }

    /// Page Margins: true (Full Screen) lets the page reach the screen's edges; false (Safe Area)
    /// keeps it inside the TV's safe area, for a TV that overscans. Only the page: the browser's
    /// own chrome stays inside the safe area either way.
    var fillsScreen = false {
        didSet {
            guard fillsScreen != oldValue else { return }
            let behavior: UIScrollView.ContentInsetAdjustmentBehavior = fillsScreen ? .never : .automatic
            // While a video fills the page, the setting applies when it ends.
            if reachesScreenEdges {
                insetBehaviorBeforeEdges = behavior
            } else {
                scrollView.contentInsetAdjustmentBehavior = behavior
            }
        }
    }

    /// While a page video fills the screen, the page's viewport reaches the screen's edges
    /// whatever Page Margins says, so the video has no white frame.
    var reachesScreenEdges = false {
        didSet {
            guard reachesScreenEdges != oldValue else { return }
            if reachesScreenEdges {
                insetBehaviorBeforeEdges = scrollView.contentInsetAdjustmentBehavior
                offsetBeforeEdges = scrollView.contentOffset
                scrollView.contentInsetAdjustmentBehavior = .never
            } else {
                scrollView.contentInsetAdjustmentBehavior = insetBehaviorBeforeEdges
                // The page goes back to where it was scrolled, under the restored insets.
                scrollView.contentOffset = offsetBeforeEdges
            }
        }
    }
    private var insetBehaviorBeforeEdges: UIScrollView.ContentInsetAdjustmentBehavior = .automatic
    private var offsetBeforeEdges: CGPoint = .zero
    var url: URL? { engine.url }
    /// The page the main frame last committed, moved by a same-document navigation too. `url`
    /// names the next page while a load waits, with this one still on screen.
    var committedURL: URL? {
        (engine as AnyObject as? WebKitWebViewCommittedURL)?.committedURL ?? committedAtLast
    }
    var title: String? { engine.title }
    var isLoading: Bool { engine.isLoading }
    var estimatedProgress: Double { engine.estimatedProgress }
    var canGoBack: Bool { engine.canGoBack }
    var canGoForward: Bool { engine.canGoForward }

    /// The engine's own view, which WebKit moves into its full-screen window while an element of
    /// the page is full screen.
    var pageView: UIView { engineView }

    /// Whether a page in this view can make an element full screen (`requestFullscreen`).
    var hasElementFullscreen: Bool { keyPaths.contains(Self.fullscreenKeyPath) }

    /// `WKFullscreenState`: 0 not in full screen, 1 entering, 2 in full screen, 3 exiting.
    var fullscreenState: Int {
        guard hasElementFullscreen, let fullscreen = (engine as AnyObject) as? WebKitWebViewFullscreen else { return 0 }
        return fullscreen.fullscreenState
    }

    /// Ends the page's element full screen (and any Picture in Picture of it): WebKit tells the
    /// page, which gets its `fullscreenchange`.
    func exitFullscreen() {
        guard fullscreenState != 0, let fullscreen = (engine as AnyObject) as? WebKitWebViewFullscreen,
            (engine as AnyObject).responds(
                to: #selector(WebKitWebViewFullscreen.closeAllMediaPresentations(completionHandler:)))
        else { return }
        fullscreen.closeAllMediaPresentations(completionHandler: nil)
    }

    /// The tab let go of this view for good (`BrowserTab.dropWebView`): nothing reaches the tab
    /// any more, and WebKit closes the page now (`WebKitWebViewClose`) instead of when the last
    /// reference to the view goes, which WebKit's full-screen window or a callback in flight can
    /// put off (docs/bugs/2026-12-01-profile-switch-old-audio.md). Without WebKit's call the page
    /// ends with the view; its media is suspended by then.
    func close() {
        delegate = nil
        engine.stopLoading()
        guard WebKitRuntime.canClosePages, let page = (engine as AnyObject) as? WebKitWebViewClose else { return }
        // On the next turn, never inside one of WebKit's own callbacks (a script closing its tab):
        // the task keeps the engine until then.
        Task { page.close() }
    }

    /// The page's own colour for the browser's chrome: its theme colour, else the colour WebKit
    /// draws behind it, when that is neither near-white nor near-black (`SiteColor.tint`). Nil
    /// on a WebKit that cannot tell.
    var siteColor: SiteColor? {
        guard WebKitRuntime.hasPageColors, let colors = (engine as AnyObject) as? WebKitWebViewPageColors else {
            return nil
        }
        return SiteColor.tint(SiteColor(colors.themeColor), SiteColor(colors.underPageBackgroundColor))
    }

    /// The user agent sent with every request; nil uses WebKit's own. WebKit answers "" rather
    /// than nil for its own, which read as another agent restarted every load in Apple TV mode
    /// (docs/bugs/2026-11-15-apple-tv-agent-load-loop.md); it is nil here.
    var customUserAgent: String? {
        get { engine.customUserAgent.flatMap { $0.isEmpty ? nil : $0 } }
        set { engine.customUserAgent = newValue }
    }

    /// The user agent the page's requests carry, for requests the app makes for the page (the
    /// native player, subtitles, `GM_xmlhttpRequest`): the custom one, else what the page reads
    /// as `navigator.userAgent`, else WebKit's `_userAgent`; nil when none says. WebKit's own
    /// agent is the page's, not `_userAgent`: on tvOS 27.2 that answers an iPad string
    /// ("iPad; CPU iPhone OS 18_6 ... Mobile/15E148") while every request of the page carries
    /// the Mac one, since WebKit picks the desktop content mode per navigation (measured
    /// 2026-11-15).
    func userAgentInUse() async -> String? {
        if let customUserAgent { return customUserAgent }
        if let read = await evaluate("navigator.userAgent"), !read.isEmpty { return read }
        return engine.userAgentInUse.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Whether WebKit itself draws Reading's Minimum Font Size (`minimumFontSize`); without it
    /// the reading script does.
    var drawsMinimumFontSize: Bool { preferences != nil }

    /// Whether the WebGPU probe has written its log line this launch.
    private static var loggedWebGPU = false

    /// Turns on WebKit's `WebGPUEnabled` feature in `preferences` (`-WBWebGPU`), and logs once a
    /// launch what this WebKit has: whether the feature exists, its state before and after, and
    /// the other features whose key names the GPU.
    private static func enableWebGPU(in preferences: AnyObject) {
        func log(_ line: String) {
            guard !loggedWebGPU else { return }
            loggedWebGPU = true
            Diagnostics.log(.engine, "WebGPU probe: " + line)
        }
        guard let list = WebKitRuntime.preferenceFeatures, let switches = preferences as? WebKitPreferenceFeatures
        else { return log("this WebKit has no feature switch") }
        let features = list.features().compactMap { $0 as? WebKitFeature }
        let others = features.filter { $0.key != "WebGPUEnabled" && $0.key.localizedCaseInsensitiveContains("gpu") }
            .map { "\($0.key) \(switches.isEnabled(forFeature: $0) ? "on" : "off")" }.joined(separator: ", ")
        guard let webGPU = features.first(where: { $0.key == "WebGPUEnabled" }) else {
            return log("no WebGPUEnabled among \(features.count) features; GPU features: \(others)")
        }
        let before = switches.isEnabled(forFeature: webGPU)
        switches.setEnabled(true, forFeature: webGPU)
        let after = switches.isEnabled(forFeature: webGPU)
        log(
            "WebGPUEnabled \(before ? "on" : "off") by default, \(after ? "on" : "off") now; other GPU features: \(others)"
        )
    }

    /// Hide What's Playing changed: the page's Media Session API goes or comes back. The neutral
    /// title on its media elements comes with the next page load (`PageAddOns`).
    func setHidesNowPlaying(_ hides: Bool) {
        mediaSession?.setMediaSessionEnabled(!hides)
    }

    /// Reading > Minimum Font Size in CSS pixels (`ReadingOptions.engineMinimumFontSize`), 0
    /// for Off, for the page on screen (at once) and the next ones. On tvOS 27.2 WebKit ignores the minimum while its text autosizing is on (its
    /// default there), so autosizing goes off only while a minimum is set: pages without one
    /// stay exactly as WebKit draws them.
    var minimumFontSize: Double = 0 {
        didSet {
            guard minimumFontSize != oldValue, let preferences else { return }
            preferences.setTextAutosizingEnabled(minimumFontSize > 0 ? false : autosizesText)
            preferences.minimumFontSize = CGFloat(minimumFontSize)
        }
    }

    /// How this view draws a page zoom (`ZoomStyle`): reflow where WebKit has its view scale,
    /// else CSS zoom. `-WBScaleZoom YES` forces CSS zoom, for testing the fallback.
    let zoomStyle = ZoomStyle.style(
        hasViewScale: WebKitRuntime.hasViewScale, forceScale: TestMode.scaleZoom)

    /// WebKit's view scale (`ZoomStyle.reflow`): the page lays out for the viewport over it and is
    /// drawn at it. Stays on the view across loads. 1 and unchanged under `ZoomStyle.scale`.
    var viewScale: Double {
        get {
            guard zoomStyle == .reflow, let scaling = (engine as AnyObject) as? WebKitWebViewViewScale else { return 1 }
            return Double(scaling.viewScale)
        }
        set {
            // WebKit throws for a scale that is not a positive finite number.
            guard zoomStyle == .reflow, newValue.isFinite, newValue > 0,
                let scaling = (engine as AnyObject) as? WebKitWebViewViewScale,
                abs(Double(scaling.viewScale) - newValue) > 0.0001
            else { return }
            scaling.setViewScale(CGFloat(newValue))
        }
    }

    /// How many pixels WebKit draws a point of the page with, in place of the screen's own (nil). Stays
    /// on the view across loads and its process's end.
    var pixelsPerPoint: Double? {
        get { WebKitRuntime.pixelsPerPoint(of: engine) }
        set {
            guard newValue != pixelsPerPoint else { return }
            WebKitRuntime.setPixelsPerPoint(newValue, of: engine)
        }
    }

    /// The colour shown around and behind the page, e.g. white or, for Dark Pages, black.
    var pageBackgroundColor: UIColor? {
        get { scrollView.backgroundColor }
        set {
            scrollView.backgroundColor = newValue
            engineView.backgroundColor = newValue
        }
    }

    // MARK: Find on Page

    /// WebKit's find overlay over every match of `query` (`WebKitWebViewFind`): it dims the page
    /// and leaves the matches clear, in a layer over the page and in nothing the page can read; nil
    /// takes it off. Nothing on a WebKit without it: Find on Page then shows only the ring on the
    /// current match. Marking again needs no `hideFindUI` first, and must not have one: it fades the
    /// overlay out, and a count during the fade keeps the overlay that is about to go
    /// (docs/bugs/2026-12-23-find-again-loses-the-overlay.md).
    func markFindMatches(_ query: String?) {
        guard WebKitRuntime.canMarkFindMatches, let find = (engine as AnyObject) as? WebKitWebViewFind else { return }
        guard let query, !query.isEmpty else {
            find.hideFindUI()
            return
        }
        find.countStringMatches(query, options: PageFind.overlayOptions, maxCount: UInt(PageFind.maxMatches))
    }

    // MARK: History

    /// WebKit's back and forward list for this view (`interactionState`), or nil.
    var interactionState: Any? {
        guard WebKitRuntime.canKeepTabHistory, let engine = (engine as AnyObject) as? WebKitWebViewInteractionState,
            (engine as AnyObject).responds(to: #selector(getter: WebKitWebViewInteractionState.interactionState))
        else { return nil }
        return engine.interactionState
    }

    /// Gives a new view a saved back and forward list; WebKit then loads its current page.
    /// Returns false when this WebKit cannot take one.
    func restore(interactionState state: Any) -> Bool {
        guard WebKitRuntime.canKeepTabHistory, let engine = (engine as AnyObject) as? WebKitWebViewInteractionState,
            (engine as AnyObject).responds(to: #selector(setter: WebKitWebViewInteractionState.interactionState))
        else { return false }
        engine.interactionState = state
        return true
    }

    /// The view's session storage as WebKit serialises it, or nil (none, an error, or a WebKit
    /// without the call). A private view never hands it out.
    func sessionStorage() async -> Data? {
        guard !isPrivate, WebKitRuntime.canKeepSessionStorage,
            let data = (engine as AnyObject) as? WebKitWebViewData,
            (engine as AnyObject).responds(to: #selector(WebKitWebViewData.fetchData(ofTypes:completionHandler:)))
        else { return nil }
        return await withCheckedContinuation { continuation in
            data.fetchData(ofTypes: 1, completionHandler: Self.dataReply(continuation))
        }
    }

    /// Puts saved session storage back, before the view loads a page. Returns whether WebKit took it.
    func restoreSessionStorage(_ blob: Data) async -> Bool {
        guard !isPrivate, WebKitRuntime.canKeepSessionStorage,
            let data = (engine as AnyObject) as? WebKitWebViewData,
            (engine as AnyObject).responds(to: #selector(WebKitWebViewData.restoreData(_:completionHandler:)))
        else { return false }
        return await withCheckedContinuation { continuation in
            data.restoreData(blob, completionHandler: Self.errorReply(continuation))
        }
    }

    /// WebKit's completion for `fetchData`, made outside the main actor (docs/crash-audit.md): it
    /// resumes the continuation wherever WebKit calls it.
    nonisolated private static func dataReply(
        _ continuation: CheckedContinuation<Data?, Never>
    ) -> @Sendable (Data?, (any Error)?) -> Void {
        { data, _ in continuation.resume(returning: data) }
    }

    /// WebKit's completion for `restoreData`, made outside the main actor; true without an error.
    nonisolated private static func errorReply(
        _ continuation: CheckedContinuation<Bool, Never>
    ) -> @Sendable ((any Error)?) -> Void {
        { error in continuation.resume(returning: error == nil) }
    }

    // MARK: Navigation

    func load(_ request: URLRequest) { engine.load(request) }
    func loadHTML(_ html: String, baseURL: URL?) { engine.loadHTMLString(html, baseURL: baseURL) }
    func reload() { engine.reload() }
    func stopLoading() { engine.stopLoading() }
    func goBack() { engine.goBack() }
    func goForward() { engine.goForward() }

    /// Pauses the page's audio and video, in every frame. Without WebKit's call for it, a script
    /// in the client world pauses the media of the page and its same-origin frames and sends
    /// YouTube and Vimeo embeds their own pause command (`PageFunctions.pauseEverything`); other
    /// players in frames from another origin keep playing. The `WBScriptMediaPause` launch
    /// argument takes the script path on a WebKit that has the call, for testing.
    func pauseAllMedia() {
        if let pause = engine.pauseAllMediaPlayback, !TestMode.scriptMediaPause {
            pause(nil)
        } else {
            Task {
                let reached = await evaluateIsolated(PageScripts.pauseEverything)
                Diagnostics.log(.video, "Paused the page's media from script (media,embeds: \(reached ?? "none"))")
            }
        }
    }

    /// Whether this view's media is suspended (`setMediaSuspended`).
    private(set) var isMediaSuspended = false

    /// Suspends every audio and video element of the page, so it stays where it is and the page
    /// cannot start it, or resumes it, so what was playing plays on from there. Returns false on
    /// a WebKit without the call (the caller pauses instead). Calls come in pairs: a second
    /// suspend or resume in a row does nothing.
    @discardableResult
    func setMediaSuspended(_ suspended: Bool) -> Bool {
        guard WebKitRuntime.canSuspendMedia, let media = (engine as AnyObject) as? WebKitWebViewMediaPlayback,
            (engine as AnyObject).responds(
                to: #selector(WebKitWebViewMediaPlayback.setAllMediaPlaybackSuspended(_:completionHandler:)))
        else { return false }
        guard suspended != isMediaSuspended else { return true }
        isMediaSuspended = suspended
        media.setAllMediaPlaybackSuspended(suspended, completionHandler: nil)
        return true
    }

    /// WebKit's back and forward list as Tab History reads it, oldest first, with the current
    /// entry's place; nil on a WebKit that cannot tell.
    func backForwardEntries() -> (entries: [NavigationTree.Entry], current: Int)? {
        guard WebKitRuntime.canReadBackForward, let view = (engine as AnyObject) as? WebKitWebViewBackForward,
            let list = view.backForwardList as? WebKitBackForwardList,
            let current = list.currentItem as? WebKitBackForwardListItem
        else { return nil }
        func entry(_ item: AnyObject) -> NavigationTree.Entry? {
            (item as? WebKitBackForwardListItem).map { NavigationTree.Entry(url: $0.url, title: $0.title ?? "") }
        }
        let back = list.backList.compactMap(entry)
        let forward = list.forwardList.compactMap(entry)
        return (back + [NavigationTree.Entry(url: current.url, title: current.title ?? "")] + forward, back.count)
    }

    /// Goes to the entry `offset` steps from the current one (negative is back), as Back and
    /// Forward do, when that entry is the page at `url`. False when WebKit has no such entry, or
    /// it holds another page (the tab's tree then loads `url` instead).
    func goToBackForward(offset: Int, expecting url: URL) -> Bool {
        guard WebKitRuntime.canReadBackForward, let view = (engine as AnyObject) as? WebKitWebViewBackForward,
            let list = view.backForwardList as? WebKitBackForwardList,
            let raw = list.item(at: offset), (raw as? WebKitBackForwardListItem)?.url == url
        else { return false }
        if offset == -1 {
            engine.goBack()
        } else if offset == 1 {
            engine.goForward()
        } else {
            view.go(to: raw)
        }
        return true
    }

    /// What WebKit says the page's media is doing, or nil on a WebKit that cannot tell.
    func mediaPlaybackState() async -> MediaPlaybackState? {
        guard WebKitRuntime.canSuspendMedia, let media = (engine as AnyObject) as? WebKitWebViewMediaPlayback,
            (engine as AnyObject).responds(
                to: #selector(WebKitWebViewMediaPlayback.requestMediaPlaybackState(completionHandler:)))
        else { return nil }
        let raw = await withCheckedContinuation { continuation in
            media.requestMediaPlaybackState(completionHandler: Self.stateReply(continuation))
        }
        return MediaPlaybackState(rawValue: raw)
    }

    /// WebKit's completion for the playback state, made outside the main actor
    /// (docs/crash-audit.md).
    nonisolated private static func stateReply(_ continuation: CheckedContinuation<Int, Never>)
        -> @Sendable (Int) -> Void
    {
        { continuation.resume(returning: $0) }
    }

    /// Attaches the compiled block lists and the page's advanced rules, or removes them, to match
    /// the setting and the page's site, and the extensions' network rules (`ExtensionRules`),
    /// which follow the extensions' own switches instead. Applies to loads from now on. New lists
    /// go on before old ones come off, so a refreshed list never leaves a gap.
    @objc private func applyContentBlocker() {
        attachRuleLists()
        applyPageScripts(log: false)
        advancedStyleSheets.refresh { PageAddOns.advancedCSS(for: $0, isPrivate: isPrivate) }
        applyStyleSheets()
    }

    /// Whether Dark Pages darkens with WebKit's colour filter, in a user style sheet; false on a
    /// WebKit without it (or `-WBTestNoColorFilter`), where it inverts the page instead.
    static var filtersColors: Bool { WebKitRuntime.canFilterColors && !TestMode.noColorFilter }

    /// Gives WebKit the sites' hidden elements and CSS as user style sheets (`PageStyleSheet`):
    /// every site's at once, each gated by WebKit to its own site's documents, so they do not
    /// follow navigations; and the block lists' CSS for the hosts of this view's last pages
    /// (`AdvancedStyleSheets`). A change reaches the pages open in this view at once: the old set
    /// goes and the new one comes in, in one turn of the run loop (no page draws in between). Each
    /// goes by itself where WebKit can remove one sheet, so the extensions' inserted sheets stay
    /// (`insertDocumentStyleSheet`); `_removeAllUserStyleSheets` would leave those in the page where
    /// nothing could remove them, and is the way only on a WebKit that inserts none. Without the
    /// private API the rules do not apply: in the page's DOM the page would read and remove them.
    private func applyStyleSheets() {
        let wanted =
            PageAddOns.styleSheets(isPrivate: isPrivate) + (Self.filtersColors ? DarkPagesStyle.styleSheets : [])
            + advancedStyleSheets.sheets
        guard wanted != styleSheets, let sheetClass = WebKitRuntime.userStyleSheet,
            let controller = (userContentController as AnyObject) as? WebKitUserStyleSheets
        else { return }
        if WebKitRuntime.canRemoveUserStyleSheet, let removal = controller as? WebKitUserStyleSheetRemoval {
            for sheet in addedStyleSheets { removal.removeUserStyleSheet(sheet) }
        } else {
            controller.removeAllUserStyleSheets()
        }
        addedStyleSheets = wanted.map { sheet in
            let made = sheetClass.init(
                source: sheet.source, webView: nil, forMainFrameOnly: sheet.mainFrameOnly,
                includeMatchPatternStrings: sheet.patterns,
                excludeMatchPatternStrings: sheet.excludePatterns.isEmpty ? nil : sheet.excludePatterns, baseURL: nil,
                level: sheet.level.rawValue, contentWorld: nil)
            controller.addUserStyleSheet(made)
            return made
        }
        styleSheets = wanted
    }

    /// Gives WebKit `sheet` for the documents this view shows now and for no later one (a sheet
    /// made for this web view): an extension's `insertCSS` (`ExtensionStyles`). Its top frame, or
    /// every frame when `sheet.mainFrameOnly` is false; WebKit ignores patterns on such a sheet.
    /// `baseURL` must be the sheet's own: WebKit takes a sheet out of a document by its address.
    /// Nil on a WebKit that cannot remove one user style sheet: nothing could take this one out.
    func insertDocumentStyleSheet(_ sheet: PageStyleSheet, baseURL: URL?) -> WebKitUserStyleSheet? {
        guard WebKitRuntime.canRemoveUserStyleSheet, let sheetClass = WebKitRuntime.userStyleSheet,
            let controller = (userContentController as AnyObject) as? WebKitUserStyleSheets
        else { return nil }
        let made = sheetClass.init(
            source: sheet.source, webView: engine as AnyObject, forMainFrameOnly: sheet.mainFrameOnly,
            includeMatchPatternStrings: nil, excludeMatchPatternStrings: nil, baseURL: baseURL,
            level: sheet.level.rawValue, contentWorld: nil)
        controller.addUserStyleSheet(made)
        return made
    }

    /// Takes a sheet `insertDocumentStyleSheet` gave out of WebKit and out of the documents that hold it.
    func removeDocumentStyleSheet(_ sheet: WebKitUserStyleSheet) {
        ((userContentController as AnyObject) as? WebKitUserStyleSheetRemoval)?.removeUserStyleSheet(sheet)
    }

    /// Autoconsent's prehide (`CookieBanners`): `css` hides the pop-up in the top document open now,
    /// at the user level, until `endCookiePrehide`. Nothing on a WebKit that cannot take the sheet
    /// out again; never a style element the page could see.
    func addCookiePrehide(_ css: String) {
        guard cookieBannerSheets.acceptsPrehide, let sheet = insertCookieBannerSheet(css, level: .user) else { return }
        cookieBannerSheets.addPrehide(sheet)
    }

    func endCookiePrehide() {
        for sheet in cookieBannerSheets.endPrehide() { removeDocumentStyleSheet(sheet) }
    }

    /// A cosmetic rule's `hide` or `stylesheet` step (`CookieBanners`): `css` in the top document
    /// open now, for that document's life, once per `key`. `hide` rules are all `!important`, at the
    /// user level the page cannot beat; a `stylesheet` rule sits at the author level, as autoconsent's
    /// own element did.
    func addCookieBannerHiding(_ css: String, key: String, level: PageStyleSheet.Level) {
        guard cookieBannerSheets.takesHiding(key: key), let sheet = insertCookieBannerSheet(css, level: level)
        else { return }
        cookieBannerSheets.addHiding(sheet)
    }

    func endCookieBannerHiding() {
        for sheet in cookieBannerSheets.endHiding() { removeDocumentStyleSheet(sheet) }
    }

    private func insertCookieBannerSheet(_ css: String, level: PageStyleSheet.Level) -> WebKitUserStyleSheet? {
        insertDocumentStyleSheet(
            PageStyleSheet(source: css, level: level, patterns: []), baseURL: cookieBannerSheets.nextBaseURL())
    }

    /// The lists stay on the web view; each main-frame navigation says whether they apply to the
    /// page it loads (`ruleListsFor`), and WebKit judges every load by the document that makes it.
    /// A WebKit that cannot do that gets the lists only while the page being loaded has blocking
    /// on, as before 2026-12-04, when the page on screen took that page's choice for its own loads.
    /// Third-Party Requests' lists (`ThirdPartyBlocker`) work the same way: all of them stay on,
    /// and a page turns on only its own; without per-page lists only the loading page's is on.
    private func attachRuleLists() {
        guard let ruleLists else { return }
        let perPage = WebKitRuntime.canChooseRuleListsPerPage
        let thirdParty =
            perPage
            ? ThirdPartyBlocker.ruleLists()
            : ThirdPartyBlocker.identifier(for: blockingPage, isPrivate: isPrivate).map { own in
                ThirdPartyBlocker.ruleLists().filter { $0.identifier == own }
            } ?? []
        let wanted =
            (perPage || !ContentBlocker.isBlockingOff(for: blockingPage, isPrivate: isPrivate)
                ? ContentBlocker.activeRuleLists : [])
            + ExtensionRules.ruleLists(isPrivate: isPrivate) + thirdParty
        for list in wanted where !attachedRuleLists.contains(where: { $0 === list }) { ruleLists.add(list) }
        for list in attachedRuleLists where !wanted.contains(where: { $0 === list }) { ruleLists.remove(list) }
        attachedRuleLists = wanted
    }

    /// The lists again, after a third-party list a navigation waited for has compiled.
    fileprivate func attachRuleListsNow() { attachRuleLists() }

    /// Whether the block lists apply to the page at `url`, for the navigation that loads it: not
    /// where blocking is off for its site, and the extensions' network rules apply either way, as
    /// exceptions to that choice. Of the third-party lists only the page's own applies, whatever
    /// blocking does (`ThirdPartyRules.pageLists`).
    fileprivate func ruleListsFor(_ url: URL?) -> (enabled: Bool, exceptions: Set<String>) {
        ThirdPartyRules.pageLists(
            blocking: !ContentBlocker.isBlockingOff(for: url, isPrivate: isPrivate),
            thirdParty: ThirdPartyBlocker.identifier(for: url, isPrivate: isPrivate),
            thirdPartyLists: attachedRuleLists.map(\.identifier).filter {
                $0.hasPrefix(ThirdPartyRules.identifierPrefix)
            },
            extensionLists: ExtensionRules.ruleLists(isPrivate: isPrivate).map(\.identifier))
    }

    /// Gives the page loading now its scripts beyond the base ones (`PageAddOns`): the block
    /// lists' advanced rules (none while blocking is off for it), the user's site CSS, userscripts
    /// and extensions' content scripts. WebKit has no way to remove one user script, so all go
    /// and the base ones come back first, made again when the navigation's names are new
    /// (`pageWorldNames`). Private tabs get the advanced rules (blocking keeps nothing) but
    /// userscripts and extensions only where the user turned them on. A WebKit that cannot
    /// replace user scripts keeps the names the view was made with.
    private func applyPageScripts(log: Bool) {
        guard WebKitRuntime.canReplaceUserScripts,
            let removal = (userContentController as AnyObject) as? WebKitUserScriptRemoval
        else { return }
        let names = pageWorldNames
        let wanted =
            blockingPage.map { PageAddOns.scripts(for: $0, isPrivate: isPrivate, log: log, names: names) } ?? []
        guard wanted != pageScripts || names != appliedNames else { return }
        if names != appliedNames, let userScriptClass = WebKitRuntime.userScript {
            baseUserScripts = Self.userScripts(
                makeBaseScripts(names.channel), page: userScriptClass, videoWorld: videoWorld,
                clientWorld: clientWorld)
            appliedNames = names
        }
        removal.removeAllUserScripts()
        for script in baseUserScripts { userContentController.addUserScript(script) }
        for script in wanted { add(script) }
        pageScripts = wanted
    }

    /// WebKit's user scripts for `base`, each at document start in every frame: the page script
    /// in the page's world, the video script in `videoWorld` (the page's world without one) and the
    /// scripts beside it there (none without one), the client scripts in `clientWorld` (none
    /// without one). Their handlers are the view's already.
    private static func userScripts(
        _ base: BaseScripts, page: WebKitUserScript.Type, videoWorld: WebKitContentWorld?,
        clientWorld: WebKitContentWorld?
    ) -> [WebKitUserScript] {
        // Injection time 0 is WKUserScriptInjectionTimeAtDocumentStart.
        var scripts = [page.init(source: base.page, injectionTime: 0, forMainFrameOnly: false)]
        let inWorld = WebKitRuntime.clientWorldScripts?.script
        if let videoWorld {
            for source in [base.video.source] + base.videoClient.map(\.source) {
                if let script = inWorld?.init(
                    source: source, injectionTime: 0, forMainFrameOnly: false, in: videoWorld)
                    as? WebKitUserScript
                {
                    scripts.append(script)
                }
            }
        } else {
            scripts.append(page.init(source: base.video.source, injectionTime: 0, forMainFrameOnly: false))
        }
        guard let clientWorld, let inWorld else { return scripts }
        for client in base.client {
            if let script = inWorld.init(
                source: client.source, injectionTime: 0, forMainFrameOnly: false, in: clientWorld)
                as? WebKitUserScript
            {
                scripts.append(script)
            }
        }
        return scripts
    }

    /// Adds one add-on script in its world, with its message handler. A script whose world this
    /// WebKit cannot make is left out, never moved to another world.
    private func add(_ script: PageScript) {
        switch script.world {
        case .page:
            guard let userScriptClass = WebKitRuntime.userScript else { return }
            userContentController.addUserScript(
                userScriptClass.init(
                    source: script.source, injectionTime: script.injectionTime, forMainFrameOnly: script.mainFrameOnly))
            if let name = script.handlerName, registeredHandlers.insert("|" + name).inserted {
                userContentController.add(coordinator, name: name)
            }
        case .client, .named:
            let pair: (world: WebKitContentWorld, script: WebKitUserScriptInWorld.Type)?
            if case .named(let worldName) = script.world {
                pair = WebKitRuntime.namedWorldScripts(worldName)
            } else {
                pair = WebKitRuntime.clientWorldScripts
            }
            guard let (world, scriptClass) = pair,
                let userScript = scriptClass.init(
                    source: script.source, injectionTime: script.injectionTime, forMainFrameOnly: script.mainFrameOnly,
                    in: world) as? WebKitUserScript
            else { return }
            userContentController.addUserScript(userScript)
            if let name = script.handlerName, case .named(let worldName) = script.world,
                let worlds = (userContentController as AnyObject) as? WebKitUserContentWorlds,
                registeredHandlers.insert(worldName + "|" + name).inserted
            {
                worlds.add(coordinator, contentWorld: world, name: name)
                namedHandlers.append((worldName, name))
            }
        }
    }

    /// Lets scripts in the content world `worldName` post to handler `name`: an extension that injects
    /// into a page its content scripts do not cover (`scripting.executeScript`) talks back through it.
    func addExtensionHandler(_ name: String, world worldName: String) {
        guard let (world, _) = WebKitRuntime.namedWorldScripts(worldName),
            let worlds = (userContentController as AnyObject) as? WebKitUserContentWorlds,
            registeredHandlers.insert(worldName + "|" + name).inserted
        else { return }
        worlds.add(coordinator, contentWorld: world, name: name)
        namedHandlers.append((worldName, name))
    }

    /// The main frame is about to load `url`: blocking follows its site from the first request,
    /// and the page-world scripts get new names unless the load stays in the document
    /// (`PageWorldNames.staysInDocument`).
    fileprivate func willLoadPage(_ url: URL?, kind: NavigationKind) {
        for sheet in cookieBannerSheets.willLoad(url, from: engine.url) { removeDocumentStyleSheet(sheet) }
        guard let url, url.scheme == "http" || url.scheme == "https" else { return }
        if !PageWorldNames.staysInDocument(from: engine.url, to: url, kind: kind) { pageWorldNames = .random() }
        blockingPage = url
        attachRuleLists()
        applyPageScripts(log: true)
        advancedStyleSheets.willLoad(url, css: PageAddOns.advancedCSS(for: url, isPrivate: isPrivate))
        applyStyleSheets()
        minimumFontSize = PageAddOns.reading(for: url, isPrivate: isPrivate).engineMinimumFontSize
    }

    /// The main frame committed: the block lists' CSS of its host is the new page's alone.
    fileprivate func didCommitPage() {
        committedAtLast = engine.url
        for sheet in cookieBannerSheets.didCommit() { removeDocumentStyleSheet(sheet) }
        advancedStyleSheets.didCommit(engine.url)
        applyStyleSheets()
    }

    // MARK: Page scripts and snapshots

    /// Runs `script` in the main frame. Strings come back as they are and numbers or booleans as
    /// their string form; anything else, or an error, gives nil.
    func evaluate(_ script: String) async -> String? {
        await withCheckedContinuation { continuation in
            engine.evaluateJavaScript(script) { result, _ in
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

    /// Runs `script` in `frame` (nil for the main frame), as `evaluate(_:)` does. A frame that
    /// has gone away, or a WebKit without per-frame evaluation, gives nil.
    func evaluate(_ script: String, in frame: WebKitFrameInfo?) async -> String? {
        guard let frame, !frame.isMainFrame else { return await evaluate(script) }
        guard let evaluateInFrame = engine.evaluateJavaScript(_:in:in:completionHandler:),
            let world = WebKitRuntime.contentWorld?.pageWorld
        else { return nil }
        return await withCheckedContinuation { continuation in
            evaluateInFrame(script, frame, world) { result, _ in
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

    /// Runs `script` in the main frame in WebKit's default client world, as `evaluate(_:)` does.
    /// The script sees the page's DOM, but not its JavaScript: the page cannot replace what the
    /// script calls (`JSON.stringify`, say) or plant what it keeps on `window`. A WebKit without
    /// content worlds runs it in the page world instead.
    func evaluateIsolated(_ script: String) async -> String? {
        guard let evaluateInFrame = engine.evaluateJavaScript(_:in:in:completionHandler:),
            let world = WebKitRuntime.contentWorld?.defaultClientWorld
        else { return await evaluate(script) }
        return await withCheckedContinuation { continuation in
            evaluateInFrame(script, nil, world) { result, _ in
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

    /// Where a pointer script runs on a WebKit without `WebKitRuntime.pointerWorld`.
    enum PointerFallback {
        /// The page's world (the hover test and Snap to Links ran there).
        case page
        /// WebKit's default client world (the click and what acts on the clicked field).
        case client
    }

    /// Runs a pointer script in the main frame in `WebKitRuntime.pointerWorld`, which reaches
    /// closed shadow roots and, like the client world, shares only the page's DOM. Without it the
    /// script runs where `fallback` says, as before.
    func evaluatePointer(_ script: String, fallback: PointerFallback) async -> String? {
        guard let world = WebKitRuntime.pointerWorld,
            let evaluateInFrame = engine.evaluateJavaScript(_:in:in:completionHandler:)
        else { return fallback == .page ? await evaluate(script) : await evaluateIsolated(script) }
        return await withCheckedContinuation { continuation in
            evaluateInFrame(script, nil, world) { result, _ in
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

    /// Trusted Clicks (`TrustedClick` in BrowserCore): WebKit clicks at `point`, in this view's
    /// coordinates, as the user would, through `_performInteraction:` (private API). True when
    /// WebKit ran the click; false when this WebKit cannot or it reported an error, and the
    /// caller then clicks with the script.
    func clickAsUser(at point: CGPoint) async -> Bool {
        guard let interactionClass = WebKitRuntime.clickInteraction,
            let performer = (engine as AnyObject) as? WebKitWebViewInteraction
        else { return false }
        let interaction = interactionClass.init(action: PointerHover.clickAction)
        interaction.setLocation(engineView.convert(point, from: self))
        return await withCheckedContinuation { continuation in
            performer.performInteraction(interaction) { result in
                let error = (result as? WebKitTextExtractionInteractionResult)?.error
                if let error { Diagnostics.log(.input, "Trusted click failed: \(String(describing: error))") }
                continuation.resume(returning: result != nil && error == nil)
            }
        }
    }

    /// Hover (`PointerHover` in BrowserCore): WebKit moves its mouse to `report`'s point, in
    /// this view's coordinates, through `_performInteraction:` with the hover action (private
    /// API, tvOS 27). The page gets the mouse's own over, enter, move, out and leave events, and
    /// `:hover` follows. A point is kept inside the web view; a leave moves the mouse outside it
    /// (`PointerHover.outside`), where nothing is hovered. True when WebKit ran the move.
    @discardableResult
    func hoverAsUser(_ report: HoverReport) async -> Bool {
        guard let interactionClass = WebKitRuntime.hoverInteraction,
            let performer = (engine as AnyObject) as? WebKitWebViewInteraction
        else { return false }
        let bounds = engineView.bounds
        guard bounds.width > 2, bounds.height > 2 else { return false }
        let location: CGPoint
        switch report {
        case .move(let point):
            let local = engineView.convert(point, from: self)
            location = CGPoint(
                x: min(max(local.x, bounds.minX), bounds.maxX - 1), y: min(max(local.y, bounds.minY), bounds.maxY - 1))
        case .leave:
            location = PointerHover.outside
        }
        let interaction = interactionClass.init(action: PointerHover.hoverAction)
        interaction.setLocation(location)
        return await withCheckedContinuation { continuation in
            performer.performInteraction(interaction) { result in
                let error = (result as? WebKitTextExtractionInteractionResult)?.error
                if let error, !Self.hoverFailureLogged {
                    // Once per launch: a failing hover would otherwise log 20 times a second.
                    Self.hoverFailureLogged = true
                    Diagnostics.log(.input, "Hover failed: \(String(describing: error))")
                }
                continuation.resume(returning: result != nil && error == nil)
            }
        }
    }

    private static var hoverFailureLogged = false

    /// Keyboard mode (`KeyDelivery.webKit` in BrowserCore): WebKit presses `key` itself, through
    /// `_performInteraction:` with the key press action (private API). The page gets a trusted
    /// keydown and keyup at its focused element, and WebKit's default action follows. True when
    /// WebKit pressed it; false when this WebKit cannot or reported an error, and the caller
    /// then sends it by script.
    func pressKeyAsUser(_ key: PageKey) async -> Bool {
        guard let interactionClass = WebKitRuntime.keyInteraction,
            let performer = (engine as AnyObject) as? WebKitWebViewInteraction
        else { return false }
        let interaction = interactionClass.init(action: PageKey.keyPressAction)
        interaction.setText?(key.webKitName)
        return await withCheckedContinuation { continuation in
            performer.performInteraction(interaction) { result in
                let error = (result as? WebKitTextExtractionInteractionResult)?.error
                if let error, !Self.keyFailureLogged {
                    // Once per launch: a held arrow would log ten times a second.
                    Self.keyFailureLogged = true
                    Diagnostics.log(.input, "Key press failed: \(String(describing: error))")
                }
                continuation.resume(returning: result != nil && error == nil)
            }
        }
    }

    private static var keyFailureLogged = false

    /// Runs `script` in `frame` (nil for the main frame) in WebKit's default client world, as
    /// `evaluateIsolated(_:)` does: the world the client scripts live in. A frame that has gone
    /// away, or a WebKit without content worlds, gives nil.
    func evaluateIsolated(_ script: String, in frame: WebKitFrameInfo?) async -> String? {
        guard let evaluateInFrame = engine.evaluateJavaScript(_:in:in:completionHandler:),
            let world = WebKitRuntime.contentWorld?.defaultClientWorld
        else { return nil }
        return await withCheckedContinuation { continuation in
            evaluateInFrame(script, frame, world) { result, _ in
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

    /// Runs one of the video bridge's scripts (`PageScripts.pickVideo` and the rest) in `frame` (nil
    /// for the main frame), in the bridge's world (`videoWorld`), as `evaluate(_:)` does; in the
    /// page's world where the bridge runs there. A frame that has gone away gives nil.
    func evaluateVideo(_ script: String, in frame: WebKitFrameInfo? = nil) async -> String? {
        guard let videoWorld else { return await evaluate(script, in: frame) }
        guard let evaluateInFrame = engine.evaluateJavaScript(_:in:in:completionHandler:) else { return nil }
        return await withCheckedContinuation { continuation in
            evaluateInFrame(script, frame, videoWorld) { result, _ in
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

    /// Runs `script` in `frame` (nil for the main frame) in the content world named `worldNamed`,
    /// or the page's world for nil: where an add-on script lives, to answer its requests. A frame
    /// that has gone away, or a WebKit without the world, gives nil.
    func evaluate(_ script: String, in frame: WebKitFrameInfo?, worldNamed: String?) async -> String? {
        guard let worldNamed else { return await evaluate(script, in: frame) }
        guard let evaluateInFrame = engine.evaluateJavaScript(_:in:in:completionHandler:),
            let (world, _) = WebKitRuntime.namedWorldScripts(worldNamed)
        else { return nil }
        return await withCheckedContinuation { continuation in
            evaluateInFrame(script, frame, world) { result, _ in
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

    /// Runs `script` as `evaluate(_:in:worldNamed:)` does and gives its value as JSON (null for
    /// undefined or what JSON cannot carry), with whether it failed: a thrown error, a value WebKit
    /// cannot convert, a frame that has gone or a world this WebKit lacks.
    func evaluateJSON(_ script: String, in frame: WebKitFrameInfo?, worldNamed: String?) async -> (
        json: String, failed: Bool
    ) {
        guard let evaluateInFrame = engine.evaluateJavaScript(_:in:in:completionHandler:) else { return ("null", true) }
        let world: WebKitContentWorld?
        if let worldNamed {
            world = WebKitRuntime.namedWorldScripts(worldNamed)?.world
        } else {
            world = WebKitRuntime.contentWorld?.pageWorld
        }
        guard let world else { return ("null", true) }
        return await withCheckedContinuation { continuation in
            evaluateInFrame(script, frame, world) { result, error in
                continuation.resume(returning: (ExtensionScripting.resultJSON(result), error != nil))
            }
        }
    }

    /// Every cookie in this view's data store: the persistent one for a normal tab, the
    /// in-memory one for a private tab.
    func cookies() async -> [HTTPCookie] {
        guard WebKitRuntime.hasCookieStore else { return [] }
        let store = engine.configuration.websiteDataStore.httpCookieStore
        return await withCheckedContinuation { continuation in
            store.getAllCookies { continuation.resume(returning: $0) }
        }
    }

    /// An image of the visible page, at most `maxWidth` points wide (used for tab thumbnails).
    func snapshot(maxWidth: CGFloat) async -> UIImage? {
        guard bounds.width > 0, bounds.height > 0, let configurationClass = WebKitRuntime.snapshotConfiguration
        else { return nil }
        let configuration = configurationClass.init()
        configuration.snapshotWidth = NSNumber(value: Double(min(maxWidth, bounds.width)))
        return await withCheckedContinuation { continuation in
            engine.takeSnapshot(with: configuration) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    // MARK: Engine callbacks

    /// Receives WebKit's delegate calls and key-value notifications. A separate object, so the
    /// view's own UIKit API never mixes with WebKit's delegate selectors.
    private final class Coordinator: NSObject, WebKitNavigationDelegate, WebKitUIDelegate,
        WebKitScriptMessageHandler
    {
        weak var owner: BrowserWebView?

        nonisolated override func observeValue(
            forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
            context: UnsafeMutableRawPointer?
        ) {
            // WKWebView posts these on the main thread (its page colours too).
            MainActor.assumeIsolated {
                guard let owner else { return }
                if keyPath == BrowserWebView.fullscreenKeyPath {
                    owner.delegate?.webViewFullscreenDidChange(owner)
                } else {
                    owner.delegate?.webViewDidChangeState(owner)
                }
            }
        }

        func webView(
            _ webView: WebKitWebView, decidePolicyFor action: WebKitNavigationAction,
            decisionHandler: @escaping (Int) -> Void
        ) {
            decisionHandler(decide(action) ? 1 : 0)
        }

        /// The one WebKit calls when it has this selector: the same decision, and the page's
        /// JavaScript switched for the site. A subframe follows the page it is in.
        func webView(
            _ webView: WebKitWebView, decidePolicyFor action: WebKitNavigationAction, preferences: AnyObject,
            decisionHandler: @escaping (Int, AnyObject) -> Void
        ) {
            let allow = decide(action)
            let isMain = action.targetFrame?.isMainFrame == true
            // A page whose site blocks third-party loads waits for its list, a few milliseconds
            // the first time, so its first loads are judged too (`ThirdPartyBlocker`). WebKit
            // compiles one list at a time, so behind a block list group's compile (seconds, on a
            // first launch) the wait ends after `ThirdPartyBlocker.navigationWait` and the page
            // loads; the list attaches when it is ready.
            if allow, isMain, let owner,
                ThirdPartyBlocker.needsCompile(for: action.request.url, isPrivate: owner.isPrivate)
            {
                let url = action.request.url
                let isPrivate = owner.isPrivate
                Task { await ThirdPartyBlocker.prepare(for: url, isPrivate: isPrivate) }
                Task {
                    let deadline = ContinuousClock.now + ThirdPartyBlocker.navigationWait
                    while ThirdPartyBlocker.needsCompile(for: url, isPrivate: isPrivate), ContinuousClock.now < deadline
                    {
                        try? await Task.sleep(for: .milliseconds(10))
                    }
                    if ThirdPartyBlocker.needsCompile(for: url, isPrivate: isPrivate) {
                        Diagnostics.log(.engine, "Third-party list not ready: the page loads without it")
                    }
                    owner.attachRuleListsNow()
                    self.finish(action, allow: true, preferences: preferences, decisionHandler: decisionHandler)
                }
                return
            }
            finish(action, allow: allow, preferences: preferences, decisionHandler: decisionHandler)
        }

        /// The rest of the decision: the page's JavaScript, rule lists, HTTPS, GPC, site privacy and
        /// platform, then WebKit's answer.
        private func finish(
            _ action: WebKitNavigationAction, allow: Bool, preferences: AnyObject,
            decisionHandler: @escaping (Int, AnyObject) -> Void
        ) {
            let isMain = action.targetFrame?.isMainFrame == true
            // A subframe belongs to the page on screen, never to a page still loading.
            if allow, WebKitRuntime.canTurnOffJavaScript, let owner, let delegate = owner.delegate,
                let page = preferences as? WebKitWebpagePreferences
            {
                page.allowsContentJavaScript = delegate.webView(
                    owner, allowsJavaScriptOn: isMain ? action.request.url : owner.committedURL)
            }
            if allow, isMain, let owner, WebKitRuntime.canChooseRuleListsPerPage,
                let lists = preferences as? WebKitWebpageContentRuleLists
            {
                let choice = owner.ruleListsFor(action.request.url)
                lists.setContentRuleListsEnabled(choice.enabled, exceptions: NSSet(set: choice.exceptions))
            }
            // HTTPS first for every main-frame navigation: links and redirects as well as typed
            // addresses. WebKit ignores the policy in subframes.
            if allow, isMain, WebKitRuntime.canPreferHTTPS, let owner, let delegate = owner.delegate,
                let https = preferences as? WebKitWebpagePreferencesHTTPS,
                preferences.responds(
                    to: #selector(setter: WebKitWebpagePreferencesHTTPS.preferredHTTPSNavigationPolicy))
            {
                https.preferredHTTPSNavigationPolicy =
                    delegate.webView(owner, httpsPolicyFor: action.request.url)
                    .rawValue
            }
            if allow, WebKitRuntime.canSendGlobalPrivacyControl, let delegate = owner?.delegate,
                let privacy = preferences as? WebKitWebpagePreferencesPrivacy,
                preferences.responds(
                    to: #selector(setter: WebKitWebpagePreferencesPrivacy.globalPrivacyControlEnabled))
            {
                privacy.globalPrivacyControlEnabled = delegate.sendsGlobalPrivacyControl
            }
            if allow { applySitePrivacy(to: preferences, for: action) }
            // navigator.platform as the Safari the agent names says it ("iPhone" with the iPhone
            // agent); `decide` has already set the agent this navigation sends. Main frame only: for a
            // subframe navigation that carried it, WebKit raised an NSException in the decision
            // handler and the app ended (UserAgentTests, 2026-11-15). Frames take the page's.
            if allow, isMain, WebKitRuntime.canSetNavigatorPlatform, let owner,
                let platform = SafariAgent.navigatorPlatform(for: owner.customUserAgent),
                let page = preferences as? WebKitWebpageNavigatorPlatform
            {
                page.setCustomNavigatorPlatform(platform)
            }
            decisionHandler(allow ? 1 : 0, preferences)
        }

        /// Strict Security (main frame only: WebKit ignores it for subframes, which inherit the
        /// page's) and the referrer, from the choices of the page's site. The referrer value is
        /// the origin of what this navigation loads, so a subframe sends its own origin.
        private func applySitePrivacy(to preferences: AnyObject, for action: WebKitNavigationAction) {
            guard let owner, let delegate = owner.delegate else { return }
            let isMain = action.targetFrame?.isMainFrame == true
            let site = delegate.webView(owner, sitePreferencesFor: isMain ? action.request.url : owner.committedURL)
            if isMain, site.isStrict, WebKitRuntime.canRestrictSecurity,
                let restriction = preferences as? WebKitWebpageSecurityRestriction
            {
                // WKSecurityRestrictionModeLockdown.
                restriction.securityRestrictionMode = 2
            }
            if let referrer = site.referrer, WebKitRuntime.canOverrideReferrer,
                let page = preferences as? WebKitWebpageReferrer, let value = referrer.header(for: action.request.url)
            {
                page.overrideReferrer = value
            }
        }

        private func decide(_ action: WebKitNavigationAction) -> Bool {
            guard TestMode.allows(action.request.url) else { return false }
            guard let owner, let delegate = owner.delegate else { return true }
            let allow = delegate.webView(
                owner, shouldStartLoad: action.request, kind: NavigationKind(webKitValue: action.navigationType),
                destination: NavigationTarget(targetFrameIsMain: action.targetFrame?.isMainFrame),
                isRedirect: (action as? WebKitNavigationActionRedirect)?.isRedirect ?? false)
            if allow, action.targetFrame?.isMainFrame == true {
                owner.willLoadPage(action.request.url, kind: NavigationKind(webKitValue: action.navigationType))
            }
            return allow
        }

        /// PDF links: WebKit on tvOS shows a PDF as a blank page, so the tab may take the response
        /// as a download for the native reader (`PDFResponse`). Everything else is WebKit's; the
        /// main frame's answer goes to the tab first, for its HTTP status (`HTTPErrorPage`).
        func webView(
            _ webView: WebKitWebView, decidePolicyForNavigationResponse response: AnyObject,
            decisionHandler: @escaping (Int) -> Void
        ) {
            guard WebKitRuntime.canReadResponses, let navigation = response as? WebKitNavigationResponse, let owner,
                let delegate = owner.delegate
            else { return decisionHandler(1) }
            let answer = navigation.response
            if WebKitRuntime.canOpenPDFs {
                let verdict = PDFResponse.verdict(
                    mimeType: answer.mimeType, url: answer.url, suggestedFilename: answer.suggestedFilename,
                    isMainFrame: navigation.isForMainFrame, canShowMIMEType: navigation.canShowMIMEType)
                // WKNavigationResponsePolicyDownload.
                if verdict != .leave, delegate.webView(owner, takesDocument: answer) { return decisionHandler(2) }
            }
            if navigation.isForMainFrame { delegate.webView(owner, willShowMainFrameAnswer: answer) }
            decisionHandler(1)
        }

        func webView(
            _ webView: WebKitWebView, navigationResponse response: AnyObject, didBecomeDownload download: AnyObject
        ) {
            guard let owner, let download = download as? WebKitDownload,
                let navigation = response as? WebKitNavigationResponse
            else { return }
            owner.delegate?.webView(owner, downloadsDocument: download, response: navigation.response)
        }

        func webView(_ webView: WebKitWebView, didStartProvisionalNavigation navigation: AnyObject?) {
            guard let owner else { return }
            owner.delegate?.webViewDidStartLoad(owner)
        }

        func webView(_ webView: WebKitWebView, didCommitNavigation navigation: AnyObject?) {
            guard let owner else { return }
            owner.didCommitPage()
            ExtensionHost.pageCommitted(owner)
            UserscriptHost.pageCommitted(owner)
            owner.delegate?.webViewDidCommitLoad(owner)
        }

        func webView(_ webView: WebKitWebView, didFinishNavigation navigation: AnyObject?) {
            guard let owner else { return }
            ExtensionHost.pageFinished(owner)
            owner.delegate?.webViewDidFinishLoad(owner)
        }

        func webView(
            _ webView: WebKitWebView, didFailProvisionalNavigation navigation: AnyObject?, withError error: any Error
        ) {
            guard let owner else { return }
            owner.delegate?.webView(owner, didFailLoad: error)
        }

        func webView(_ webView: WebKitWebView, didFailNavigation navigation: AnyObject?, withError error: any Error) {
            guard let owner else { return }
            owner.delegate?.webView(owner, didFailLoad: error)
        }

        func webView(
            _ webView: WebKitWebView, contentRuleListWithIdentifier identifier: String,
            performedAction action: WebKitContentRuleListAction, forURL url: URL
        ) {
            guard WebKitRuntime.canReadRuleListActions, let owner, action.blockedLoad else { return }
            owner.delegate?.webViewDidBlockLoad(owner, url: url, list: identifier)
        }

        /// The page's process died (often memory on Apple TV). The tab decides what follows.
        /// WebKit calls only this, not the public call below, when both are implemented (seen in
        /// the simulator, 2026-11-08); the public one stays for a WebKit without it.
        func webView(_ webView: WebKitWebView, webContentProcessDidTerminateWithReason reason: Int) {
            guard let owner else { return }
            owner.delegate?.webViewContentProcessDidTerminate(owner, reason: reason)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WebKitWebView) {
            guard let owner else { return }
            owner.delegate?.webViewContentProcessDidTerminate(owner, reason: nil)
        }

        /// HTTP sign-in: the tab asks for a user name and password when the page's own host
        /// sends a Basic or Digest challenge (`HTTPSignIn.decision`). A certificate the user
        /// accepted with Visit This Website Anyway passes for its host and port. Everything
        /// else, the certificate check first, gets WebKit's own handling, which refuses a
        /// certificate it does not trust; the tab then explains the failure (`CertificateProblem`). The
        /// credential lasts for the data store's session: the app's for a normal tab, the
        /// private store's (memory only) for a private one. Nothing is written or logged.
        func webView(
            _ webView: WebKitWebView, didReceive challenge: URLAuthenticationChallenge,
            completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
        ) {
            let space = challenge.protectionSpace
            // Visit This Website Anyway: the certificate the user accepted for this host and port.
            // Every other certificate, and this one in a private tab or under HTTPS-Only, gets
            // WebKit's own check below.
            if space.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = space.serverTrust,
                let owner, let delegate = owner.delegate,
                delegate.webView(owner, acceptsServerTrust: trust, host: space.host, port: space.port)
            {
                return completionHandler(.useCredential, URLCredential(trust: trust))
            }
            // The page being loaded, not the one on screen: the challenge may be its own document's
            // request, which must be able to ask. The prompt names the host that asks, and the
            // answer goes only there (docs/bugs/2026-12-04-pending-load-reaches-old-page.md).
            let decision = HTTPSignIn.decision(
                method: space.authenticationMethod, previousFailures: challenge.previousFailureCount,
                challengeHost: space.host, pageHost: owner?.blockingPage?.host())
            switch decision {
            case .performDefault:
                completionHandler(.performDefaultHandling, nil)
            case .continueWithout:
                completionHandler(.useCredential, nil)
            case .ask(let retry):
                guard let owner, let delegate = owner.delegate else {
                    return completionHandler(.useCredential, nil)
                }
                let prompt = HTTPSignIn.Prompt(
                    host: space.host, realm: HTTPSignIn.realm(space.realm),
                    isSecure: space.receivesCredentialSecurely, isRetry: retry,
                    user: challenge.proposedCredential?.user)
                let answer = OnceReply<URLCredential?>(fallback: nil) { completionHandler(.useCredential, $0) }
                delegate.webView(owner, asksSignIn: prompt, answer: answer)
            }
        }

        func webView(
            _ webView: WebKitWebView, createWebViewWith configuration: WebKitWebViewConfiguration,
            for action: WebKitNavigationAction, windowFeatures: AnyObject
        ) -> WebKitWebView? {
            guard let owner, let delegate = owner.delegate, PageWindow.isOpenable(action.request.url) else {
                return nil
            }
            // WebKit loads the window's page into the view itself; returned now, as WebKit asks.
            return delegate.webView(
                owner, requestsWindowWith: action.request.url,
                source: PageWindow.Source(NavigationKind(webKitValue: action.navigationType)),
                configuration: configuration)?.engine
        }

        /// The window's page called `window.close()`. On the next turn, never inside WebKit's
        /// own call: closing the tab lets go of this view.
        func webViewDidClose(_ webView: WebKitWebView) {
            DispatchQueue.main.async { [weak self] in
                guard let owner = self?.owner, owner.isWindow else { return }
                owner.delegate?.webViewDidClose(owner)
            }
        }

        func webView(
            _ webView: WebKitWebView, runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WebKitFrameInfo, completionHandler: @escaping () -> Void
        ) {
            let answer = OnceReply<JavaScriptDialog.Answer>(fallback: .dismissed) { _ in completionHandler() }
            run(.alert(message: message), from: frame, answer: answer)
        }

        func webView(
            _ webView: WebKitWebView, runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WebKitFrameInfo, completionHandler: @escaping (Bool) -> Void
        ) {
            let answer = OnceReply<JavaScriptDialog.Answer>(fallback: .dismissed) {
                completionHandler(JavaScriptDialog.confirmed($0))
            }
            run(.confirm(message: message), from: frame, answer: answer)
        }

        func webView(
            _ webView: WebKitWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
            initiatedByFrame frame: WebKitFrameInfo, completionHandler: @escaping (String?) -> Void
        ) {
            let answer = OnceReply<JavaScriptDialog.Answer>(fallback: .dismissed) {
                completionHandler(JavaScriptDialog.promptResult($0))
            }
            run(.prompt(message: prompt, defaultText: defaultText), from: frame, answer: answer)
        }

        /// Hands a dialog to the tab, or dismisses it at once when there is none.
        private func run(
            _ dialog: JavaScriptDialog, from frame: WebKitFrameInfo, answer: OnceReply<JavaScriptDialog.Answer>
        ) {
            guard let owner, let delegate = owner.delegate else {
                answer.reply(.dismissed)
                return
            }
            delegate.webView(
                owner, runs: dialog, fromHost: JavaScriptDialog.title(originHost: frame.securityOrigin.host),
                answer: answer)
        }

        /// The video script runs in every frame, since players often sit in one; so do the client
        /// scripts, whose handlers exist only in the client world.
        func userContentController(
            _ userContentController: WebKitUserContentController, didReceive message: WebKitScriptMessage
        ) {
            guard let owner else { return }
            // Add-on scripts' handlers: each one belongs to one userscript or extension, and its
            // host checks what it may do. Their names never collide with the browser's own.
            if message.name.hasPrefix(UserscriptHost.handlerPrefix) {
                UserscriptHost.handle(message.body, handler: message.name, from: message.frameInfo, in: owner)
                return
            }
            if message.name.hasPrefix(ExtensionHost.handlerPrefix) {
                ExtensionHost.handle(message.body, handler: message.name, from: message.frameInfo, in: owner)
                return
            }
            if owner.clientMessageNames.contains(message.name) || owner.videoClientMessageNames.contains(message.name) {
                owner.delegate?.webView(
                    owner, didReceiveClientMessage: message.body, named: message.name, from: message.frameInfo)
            } else if message.name == owner.videoMessageName {
                owner.delegate?.webView(owner, didReceiveVideoMessage: message.body, from: message.frameInfo)
            }
        }
    }
}

extension SiteColor {
    /// The colour as sRGB, or nil for none or one mostly transparent. `getRed` converts from any
    /// colour space UIKit can (a page may declare a Display P3 colour); a pattern colour fails.
    init?(_ color: UIColor?) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard let color, color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        self.init(red: Double(red), green: Double(green), blue: Double(blue), alpha: Double(alpha))
    }
}
