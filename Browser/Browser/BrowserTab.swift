//
//  BrowserTab.swift
//  Browser
//

import BrowserCore
import Observation
import UIKit

protocol BrowserTabDelegate: AnyObject {
    /// The page opened a window. `inBackground`: it came without a click (This Site > Pop-ups >
    /// Allow), so the new tab is not shown. `scripted`: by `window.open`, not a link or a form.
    func tab(_ tab: BrowserTab, requestsNewTabWith url: URL, inBackground: Bool, scripted: Bool)
    /// The page's `window.open` or form opens a window (`PageWindow.Opening.window`): a new tab shown at
    /// once, after `tab`, whose web view is made from `configuration` (`BrowserTab.makeWindow`).
    /// `url` is nil for a blank window. Nil when the view could not be made.
    func tab(_ tab: BrowserTab, opensWindowWith configuration: WebKitWebViewConfiguration, url: URL?)
        -> BrowserWebView?
    /// The page in `tab`'s window called `window.close()` (`PageWindow.close`).
    func tabClosesWindow(_ tab: BrowserTab)
    /// The page asked for a window without a click from the user, and got none.
    func tabDidBlockPopup(_ tab: BrowserTab)
    func tabDidUpdate(_ tab: BrowserTab)
    /// The page on screen changed by itself (its DOM, or a scroll), in a burst that has ended.
    func tabPageDidChange(_ tab: BrowserTab)
    /// Whether `tab` is the one on screen.
    func tabIsShown(_ tab: BrowserTab) -> Bool
    /// Seconds since the app came to the front, for the tab on screen; nil for another tab, and while the
    /// app is away.
    func tabShownFor(_ tab: BrowserTab) -> TimeInterval?
    /// The advanced-rule guard has a question for the tab's page (`BrowserTab.ruleQuestion`).
    func tabHasRuleQuestion(_ tab: BrowserTab)
    /// A frame of the page called `alert`, `confirm` or `prompt`. Reply to `answer`, or let it go.
    func tab(
        _ tab: BrowserTab, runs dialog: JavaScriptDialog, fromHost host: String?,
        answer: OnceReply<JavaScriptDialog.Answer>)
    /// The page's full-screen button asked to play `video`, which sits in `frame`.
    func tab(
        _ tab: BrowserTab, requestsNativePlaybackOf video: PageVideo, in frame: WebKitFrameInfo,
        trigger: NativePlaybackTrigger)
    /// Subtitles reached `video` while the native player shows it (`LateSubtitles`).
    func tab(_ tab: BrowserTab, hasLateSubtitlesFor video: PageVideo)
    /// The address the user typed as `text` could not be reached; offer a search for it instead.
    func tab(_ tab: BrowserTab, offersSearchFor text: String)
    /// Something the user should know about the tab's page, for a toast.
    func tab(_ tab: BrowserTab, showsNotice message: String)
    /// Block Automatic Redirects stopped the page's navigation to `target` (`RedirectGuard`).
    func tab(_ tab: BrowserTab, stoppedRedirectTo target: URL)
    /// A page's own Open App button asked for the YouTube app (`YouTubeLink`).
    func tab(_ tab: BrowserTab, opensApp url: URL)
    /// The page's audio or video started, stopped or moved (`media`).
    func tabMediaDidChange(_ tab: BrowserTab)
    /// The page's media session got `command`: tvOS sent a Play/Pause press to WebKit's player
    /// (`MediaDoublePress`), and the media has played or paused already. `pageHandler`: the page's
    /// own handler took it.
    func tab(_ tab: BrowserTab, mediaSessionGot command: MediaDoublePress.Command, pageHandler: Bool)
    /// Siri or Control Center moved the page's media to `time`; `state` is where it stood before
    /// (`MediaSeek.RemoteSeek`, C18).
    func tab(_ tab: BrowserTab, remoteSought time: Double, in state: MediaSeek.State)
    /// Skip Sponsored Segments skipped `segment` in the page's own player (`PageSponsorSkips`).
    func tab(_ tab: BrowserTab, skippedInPage segment: SponsorSegment)
    /// The toolbar, or a menu that hangs from it, is up over the tab's page.
    func tabIsUnderToolbar(_ tab: BrowserTab) -> Bool
    /// The tab was about to open a userscript (`.user.js`) or an extension (`.crx`, `.xpi`); the
    /// install sheet shows instead.
    func tab(_ tab: BrowserTab, requestsInstallOf url: URL)
    /// A userscript on the tab's page opened `url` (`GM_openInTab`); returns the new tab.
    func tab(_ tab: BrowserTab, opensScriptTab url: URL, active: Bool, insert: Bool) -> BrowserTab?
    /// A userscript closed a tab it opened.
    func tab(_ tab: BrowserTab, closesScriptTab other: BrowserTab)
    /// A userscript wants to reach `host`, which it does not name. Reply true or false to keep
    /// the answer, nil when nobody could be asked.
    func tab(_ tab: BrowserTab, asksToReach host: String, script: String, answer: OnceReply<Bool?>)
    /// A new document in the tab: it starts in its site's Pointer Mode, or smart focus
    /// (`pagePointer` is forgotten).
    func tabDidOpenPage(_ tab: BrowserTab)
    /// The JSON and text viewer drew the page anew after its load (`showTextViewer`): smart focus
    /// puts its first highlight on it, as on a page that has just loaded.
    func tabDidRedrawPage(_ tab: BrowserTab)
    /// The page entered or left element full screen, or is on its way.
    func tabFullscreenDidChange(_ tab: BrowserTab)
    /// HTTPS-Only: `url` has no https; offer to open it over http once
    /// (`BrowserTab.openOverHTTPOnce`).
    func tab(_ tab: BrowserTab, refusesInsecure url: URL)
    /// The page's host asks for a user name and password (HTTP Basic or Digest). Reply with the
    /// credential, or nil to go on without one.
    func tab(_ tab: BrowserTab, asksSignIn prompt: HTTPSignIn.Prompt, answer: OnceReply<URLCredential?>)
    /// `url` failed its certificate check, so it did not open; the tab shows what it had before.
    /// `certificate` is the one the server showed, when WebKit's error names it.
    func tab(
        _ tab: BrowserTab, failedCertificateCheckOf url: URL?, problem: CertificateProblem,
        certificate: ServerCertificate?)
}

@Observable
final class BrowserTab: NSObject, Identifiable, BrowserWebViewDelegate {

    let id: UUID
    /// A private tab keeps cookies and storage in memory only (see WebsiteData), writes no
    /// history or site icon, keeps its per-site choices (zoom included) in memory only
    /// (`PrivateSession`), and is left out of the saved session.
    let isPrivate: Bool
    /// The tab's place in the order tabs were opened, higher for newer; kept across relaunches.
    /// When the saved session runs out of room, the lowest go first (`DefaultsBudget.trimmedSession`).
    let opened: Int
    /// The favourite whose app this tab holds (C32, `WebApp`): its bookmark's id. The browser
    /// leaves the page alone on screen while the tab shows a page of that favourite's site.
    /// Kept across relaunches with the session.
    var webApp: UUID?
    /// The page's title, "" for a page without one and before the page has said it (`TabTitle`).
    var title: String { pageTitle.text }
    private var pageTitle = TabTitle()
    /// Changes the title, and tells its readers only when it became another: WebKit's state arrives
    /// many times a second during a load.
    private func retitle(_ change: (inout TabTitle) -> Void) {
        var new = pageTitle
        change(&new)
        if new != pageTitle { pageTitle = new }
    }
    /// What the tab is on. Set only from what WebKit has on screen or for the browser's own load
    /// (`ShownAddress`), never from an address a page asked for.
    private(set) var address = TabAddress.startPage {
        didSet { if address != oldValue { retitle { $0.addressChanged(isOnScreen: isAddressOnScreen) } } }
    }
    /// The page `address` names is on screen, not on its way. The page before it is, until the new
    /// one commits: its title, its colour and its blocked loads are not the new one's.
    private var isAddressOnScreen: Bool { address.names(committed: webView?.committedURL) }
    /// The web address the tab may be named by, looked up, kept and shared under; nil on the start
    /// page and on a page with no site (`TabAddress.unnamed`).
    var url: URL? { address.url }
    private(set) var isLoading = false
    private(set) var progress: Double = 0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    /// How many loads the lists blocked on the page the tab names, 0 while it is on its way.
    var blockedCount: Int { isAddressOnScreen ? blockedOnPage : 0 }
    private var blockedOnPage = 0
    /// Counts each blocked load once, however many lists blocked it.
    @ObservationIgnored private var blockedLoads = BlockedLoadCounter()
    /// Which compiled lists blocked the last few loads, so a blocked page can say which list
    /// stopped it (`PageBlocker`, C25). Memory only.
    @ObservationIgnored private var blockReports = BlockReports()
    /// What the page's third-party list blocked (C26), for This Site's host list; memory only.
    @ObservationIgnored private(set) var thirdPartyBlocked = ThirdPartyBlockedLoads()
    /// Reader shows the page's article over the page, which stays underneath where it was
    /// (`showReader`, `ReaderScript`). Per tab and per document: a new document ends it.
    private(set) var isReaderActive = false
    /// Reader shows the site's feed (`showFeed`), not the page's article.
    private(set) var readerShowsFeed = false
    /// Readability's `isProbablyReaderable` said yes for the document on screen, so the page menu
    /// offers Show Reader (`ReaderOffer`).
    private(set) var isReaderable = false
    private(set) var lastError: String?
    /// Why the page is not on screen: a load that failed, or a web content process that ended
    /// more often than its reload budget allows (`CrashRecovery`), after which the tab waits for
    /// the user to reload it. The browser covers the page with the error screen while it is set
    /// (`BrowserViewController.syncContent`).
    private(set) var failure: PageFailure?
    /// The main frame's error answer for the load in progress (`HTTPErrorPage`), from WebKit's
    /// response to the load's end, when the tab looks whether the page shows anything.
    private var errorAnswer: HTTPErrorPage?
    /// What the JSON and text viewer does with the load in progress (`TextViewer`), from the main
    /// frame's answer; nil for any other page.
    private var textViewerKind: TextViewer.Kind?
    /// Whether the answer in progress is a DASH manifest (`PlaylistSniff.isDASHDocument`); nil for a
    /// page without an answer of its own (from the back-forward cache), whose address says it.
    private var answersDASH: Bool?
    /// The looks at an error answer's page after its load (`checkErrorPage`), cancelled when the
    /// next load starts.
    private var errorPageCheck: Task<Void, Never>?
    /// The page's own colour for the status capsule (`SiteColor.tint`), nil
    /// for none, one too light or too dark, and the start page. Set for private tabs too; the
    /// chrome leaves a private tab purple.
    private(set) var siteColor: SiteColor?
    /// The PDF the native reader shows over the page, nil for none (`PDFReaderViewController`).
    /// The page the link was on stays underneath, and Back closes the reader onto it.
    private(set) var document: OpenDocument?
    /// The PDF on its way, fetched by WebKit as a download, and how far it has come (0 to 1)
    /// while it does; its progress is the toolbar's bar.
    @ObservationIgnored private var documentDownload: PDFDownload?
    private var documentProgress: Double?
    /// The tab's latest picture, for All Tabs and the sidebar. A normal tab's is also kept in the
    /// profile's Caches (`PageSnapshots.storePreview`) and read back at launch
    /// (`TabManager.showSavedPreviews`); a private tab's lives here only.
    var snapshot: UIImage?
    /// Set as the tab closes, so a picture WebKit or the encoder finishes afterwards writes no file
    /// the close already removed.
    @ObservationIgnored private(set) var isClosed = false

    /// The page's zoom: WebKit's view scale from the web view's creation and each commit on, where
    /// it has one (the page reflows), else CSS zoom on the root after every load (`ZoomStyle`).
    var zoom: Double
    /// How many zooms the owner chose in this tab (`applyZoom`): the automatic fit leaves a load
    /// alone once this moved, even when Default put the level back to the one the page loaded at.
    @ObservationIgnored private var ownerZooms = 0

    @ObservationIgnored weak var delegate: BrowserTabDelegate?

    @ObservationIgnored private(set) var webView: BrowserWebView?
    private var pendingURL: URL?
    /// The address a page's window was opened for, until a page of its own commits. Not what is on
    /// screen (`address`): only for opening the page again (`addressToReopen`).
    @ObservationIgnored private var askedURL: URL?
    /// The last web page the main frame committed, for the same.
    @ObservationIgnored private var lastWebPage: URL?
    /// The viewer left Reader on this document (Hide Reader, Back): Use Reader Automatically leaves
    /// it alone until another document comes (`ReaderOffer.opensAutomatically`).
    @ObservationIgnored private var readerClosedOnPage = false
    /// The reading choices the page on screen runs with (`ReadingScript`).
    @ObservationIgnored private var pageReading = ReadingOptions.standard
    /// When the browser last clicked into the page. A page may open the native player only
    /// shortly after (see `NativePlayback.acceptsPageRequest`).
    @ObservationIgnored private var lastPageClick: Date?
    /// When the user last clicked into the page or sent its media a command: media that starts
    /// soon after is theirs (This Site > Autoplay > Block, `AutoplayGuard`).
    @ObservationIgnored private var lastMediaGesture: Date?
    /// What a held Select switched this page to (smart focus or a pointer), over its site's
    /// Pointer Mode; nil follows the site. A new document forgets it (DESIGN.md, "Hold Select for
    /// the pointer": a new page starts in smart focus again, unless the site says otherwise).
    @ObservationIgnored var pagePointer: PointerMode?
    /// Keyboard mode: the last stroke sent (`sendKey`), and how many still wait for the page.
    @ObservationIgnored private var keyStrokes: Task<Void, Never>?
    @ObservationIgnored private var keyStrokesInFlight = 0
    /// Where smart focus's highlight was on this tab's page when another tab was shown: it comes
    /// back there when this tab does, if the page is the same (`BrowserViewController`,
    /// `displaySelectedTab`). In memory only.
    @ObservationIgnored var leftLinkFocus: (url: URL?, candidate: LinkCandidate)?
    /// The same click, for the window the page may open right after it, and the tab-under guard
    /// after a window (`PopupGuard`).
    @ObservationIgnored private var popupGuard = PopupGuard()
    /// What the user started, for Block Automatic Redirects (`RedirectGuard`): their clicks and
    /// the browser's own loads, the load in progress and the sites they came through.
    @ObservationIgnored private var redirectGuard = RedirectGuard()

    /// The clicked links opened without their tracking parameters lately, so a page that clicks by
    /// itself cannot go round in a loop.
    @ObservationIgnored private var cleanedClicks = CleanedClicks()
    /// The page the main frame last committed. WebKit's own `url` already names a load in
    /// progress, so a redirect is judged from this one.
    @ObservationIgnored private var committedPage: URL?
    /// The page on screen and the load waiting to replace it, for a choice that a page's own
    /// request reaches: a window, media that starts by itself, the guard's question, the native
    /// player's cookies (`ShownPage`).
    var shownPage: ShownPage { ShownPage(committed: committedPage, loading: webView?.url) }
    /// Who started the main-frame load waiting to commit, and so whether the toolbar may name it
    /// yet (`ShownAddress`): only the browser's own load is named before it commits.
    @ObservationIgnored private var addressRule = ShownAddress()
    /// The address Block Automatic Redirects last stopped on this page, for the page menu's Open
    /// and Allow Redirects on This Site; nil once a new page commits.
    @ObservationIgnored private(set) var stoppedRedirect: URL?
    /// The media addresses the current page loaded, the native player's fallback for a video
    /// without an address of its own. In memory only, cleared on every new document.
    @ObservationIgnored private(set) var streams = StreamCapture()
    /// The current page's subframes by their path in the frame tree, as each last reported it
    /// (`PageScripts.frameRegistry`): where a click into a frame from another origin runs.
    @ObservationIgnored private var frameTargets: [String: WebKitFrameInfo] = [:]
    /// How many frame probe lines this page may still write (`-WBFrameProbe`).
    @ObservationIgnored private var probeBudget = FrameProbe.Budget()
    /// The page's process endings and the reloads they got (`CrashRecovery.Budget`).
    @ObservationIgnored private var crashBudget = CrashRecovery.Budget()
    /// Draws the site whose page ran out of memory with fewer pixels from then on (`PagePixels`).
    @ObservationIgnored private var pagePixels = PagePixels()
    /// The page the viewer chose and WebKit still loads (`ChosenLoad`).
    @ObservationIgnored private var chosenLoad = ChosenLoad()
    /// HTTPS first: the http address to try when the https load of a host typed without a scheme
    /// cannot connect (`URLResolver.resolve`). Kept until that load commits or the user goes on.
    @ObservationIgnored private var httpFallback: URL?
    /// The host the user chose to open over http once; WebKit's https upgrade leaves it alone
    /// until the tab commits a page of another host (`HTTPSFirst`).
    @ObservationIgnored private var httpAllowedHost: String?
    /// The http address of the main-frame load WebKit tries over https with an error on failure
    /// (HTTPS-Only), until it commits or fails.
    @ObservationIgnored private var httpsOnlyLoad: URL?
    /// What the user typed for the load in progress, to offer a search when its host cannot be
    /// found (`URLResolver.searchOffer`). Kept until a page commits or another load starts.
    @ObservationIgnored private var typedInput: String?
    /// What the page's audio and video are doing, from the media state script, in memory only.
    @ObservationIgnored private(set) var media = PageMediaSession()
    /// Skip Sponsored Segments in YouTube's player in the page and in its embeds.
    @ObservationIgnored private(set) lazy var sponsorSkips = PageSponsorSkips(
        isPrivate: isPrivate,
        categories: { [settings] in settings.sponsorBlock ? settings.sponsorBlockCategories : [] },
        onSkip: { [weak self] segment in
            guard let self else { return }
            self.delegate?.tab(self, skippedInPage: segment)
        },
        mayPlayOn: { [weak self] in
            guard let self else { return true }
            return self.mediaSuspensions.isEmpty && self.delegate?.tabIsUnderToolbar(self) != true
        },
        // Autoplay > Block takes a play without a gesture for the page's own.
        willPlay: { [weak self] in self?.lastMediaGesture = Date() })
    /// The frame each media report came from, by its document token, to send commands back.
    @ObservationIgnored private var mediaFrames: [String: WebKitFrameInfo] = [:]
    /// The frame (`mediaFrames`' key) whose media session last got a Play/Pause command.
    @ObservationIgnored private var lastSessionFrame: String?
    /// Whether the page's game polls `getGamepads()` (C46, `GamepadOwner`), from the reads its
    /// frames tell; the page's own, so it ends with the page.
    @ObservationIgnored private(set) var gamepadOwner = GamepadOwner()
    /// The frames that read the pad, by `PrerollHold.frameKey`, and when they last did: each gets
    /// the controller's state while it reads (`sendGamepad`).
    @ObservationIgnored private var gamepadFrames: [String: (frame: WebKitFrameInfo, read: CFTimeInterval)] = [:]
    /// The state last sent, so a still controller sends nothing.
    @ObservationIgnored private var lastGamepadJSON: String?
    /// The page's main frame was told to ready the bridge (`hookGamepads`).
    @ObservationIgnored private var gamepadsHooked = false
    /// Where the page was scrolled when its engine was dropped or it was reloaded, put back once
    /// the same page has loaded again (`ScrollRestore`).
    @ObservationIgnored private var scrollRestore: ScrollRestore?
    /// Back and Forward as WebKit last had them (`TabHistory`), given to the next web view this
    /// tab makes: after a relaunch, a dropped engine or a crash. A private tab's is kept in memory
    /// only, from a dropped engine to the next, and never saved (`historyForSaving`).
    @ObservationIgnored private var history: TabHistory?
    /// The session storage last read from the live web view, saved with `history`.
    @ObservationIgnored private var sessionStorage: Data?
    /// Clear History ran while this tab's engine was live: its back list is not saved until the
    /// engine is replaced (the list itself stays in memory, as before).
    @ObservationIgnored private var keepsNoHistory = false
    /// Putting back `history` on a new web view: session storage first, then the list.
    @ObservationIgnored private var historyRestore: Task<Void, Never>?
    /// Tab History: the pages this tab opened as a tree (`NavigationTree`). A private tab's lives
    /// in memory only and goes with the tab.
    @ObservationIgnored private(set) var navigationTree = NavigationTree()
    /// What the tree last followed, so it reads WebKit's list only when something changed.
    @ObservationIgnored private var treeKey = ""

    @ObservationIgnored private let settings = BrowserSettings.shared
    @ObservationIgnored private let library = LibraryStore.shared

    init(
        id: UUID = UUID(), opened: Int, url: URL? = nil, title: String = "", isPrivate: Bool = false,
        history: TabHistory? = nil, tree: Data? = nil
    ) {
        self.id = id
        self.opened = opened
        self.isPrivate = isPrivate
        self.zoom = BrowserSettings.shared.defaultZoom
        self.history = isPrivate ? nil : history
        self.sessionStorage = isPrivate ? nil : history?.sessionStorage
        if !isPrivate, let tree, let saved = NavigationTree(data: tree) { navigationTree = saved }
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(websiteDataDidClear), name: .websiteDataDidClear, object: nil)
        // A new tab's page (a link opened in a new tab, a deep link) loads without its tracking
        // parameters, as `load(_:)` does.
        let url = url.map { TrackingParameterRemoval.cleaned($0, isPrivate: isPrivate) }
        if let url { address = .page(at: url) }
        pageTitle = TabTitle(saved: title)
        self.pendingURL = url
    }

    /// A page's window is not the start page, though it has no site to name yet: the opener writes
    /// into it or sends it somewhere.
    var isStartPage: Bool { address == .startPage && pendingURL == nil && !isLoading }

    /// What the browser's chrome (progress bar, status capsule, error toast) shows for this tab.
    /// Observing it tracks exactly the properties the chrome reads.
    nonisolated struct ChromeState: Equatable, Sendable {
        var address: TabAddress
        var isStartPage: Bool
        var isLoading: Bool
        var progress: Double
        var blockedCount: Int
        var lastError: String?
        var failure: PageFailure?
        var siteColor: SiteColor?
        var document: UUID?
    }

    var chromeState: ChromeState {
        ChromeState(
            address: address, isStartPage: isStartPage, isLoading: isLoading, progress: progress,
            blockedCount: blockedCount, lastError: lastError, failure: failure, siteColor: siteColor,
            document: document?.id)
    }

    /// The address the toolbar shows: the reader's document while it is open, else the page's, or
    /// what stands for it when it has no site (`TabAddress.shown`).
    var shownAddress: URL? { document?.address ?? address.shown }

    /// The address that opens the tab's page again in another engine (`TabAddress.reopening`).
    var addressToReopen: URL? { address.reopening(asked: askedURL, lastPage: lastWebPage) }

    /// The title to save with `addressToReopen`: none for a page with no site, whose title is its
    /// opener's or its own and not that address's.
    var titleToSave: String { url == nil ? "" : title }

    var displayTitle: String {
        if !title.isEmpty { return title }
        if let shown = address.shown { return URLResolver.displayHost(shown) }
        return String(localized: "Start Page")
    }

    // MARK: Web view lifecycle

    /// Creates the engine view on demand so background tabs cost nothing until shown.
    /// Returns nil when the engine cannot be created.
    @discardableResult
    func makeWebViewIfNeeded() -> BrowserWebView? {
        if let webView { return webView }
        // A closed tab stays without one: after a switch it would be the next profile's, on its store.
        guard !isClosed, let view = makeView(window: nil) else { return nil }
        if let pendingURL {
            self.pendingURL = nil
            addressRule.browserStarts(.address(pendingURL))
            if !restoreHistory(in: view, page: pendingURL) { view.load(URLRequest(url: pendingURL)) }
        }
        return view
    }

    /// A page's window (`PageWindow.Opening.window`): the tab's web view is made from the
    /// configuration WebKit passed, before the tab is shown, and loads nothing: WebKit loads the
    /// window's page into it and links it to its opener. Nil when it could not be made.
    ///
    /// The tab is on a blank page from here, not on the address the window is for: the opener can
    /// write into it until a page of its own commits
    /// (docs/bugs/2026-12-22-window-names-uncommitted-address.md).
    func makeWindow(configuration: WebKitWebViewConfiguration) -> BrowserWebView? {
        guard webView == nil, let view = makeView(window: configuration) else { return nil }
        addressRule = ShownAddress(isWindow: true)
        address = .blank
        askedURL = pendingURL
        pendingURL = nil
        return view
    }

    /// The tab's web view, set up for it; `window` as in `makeWindow`.
    private func makeView(window: WebKitWebViewConfiguration?) -> BrowserWebView? {
        let frameProbe = TestMode.frameProbe && (!isPrivate || TestMode.privateTabs)
        guard
            let view = BrowserWebView(
                userAgent: userAgent(for: pendingURL ?? url),
                baseScripts: { Self.baseScripts(channel: $0, frameProbe: frameProbe) }, isPrivate: isPrivate,
                window: window)
        else {
            let message =
                isPrivate
                ? String(localized: "Private tabs aren't available on this version of tvOS.")
                : String(localized: "The web engine couldn't start.")
            if lastError != message {
                lastError = message
                Diagnostics.log(
                    .engine, isPrivate ? "No non-persistent store for a private tab" : "Web view not created")
            }
            return nil
        }
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.delegate = self
        view.fillsScreen = settings.pageMargins == .fullScreen
        // The zoom goes on before the first load, so the first document is parsed and laid out at
        // it. Set at the first commit, as for later documents, it came too late: the page's
        // scripts read a 1,920-pixel viewport at 175%
        // (docs/bugs/2026-12-18-first-page-parsed-at-100.md).
        if view.zoomStyle == .reflow {
            zoom = ZoomSteps.clamped(settings.zoom(for: pendingURL ?? url, isPrivate: isPrivate))
            view.viewScale = zoom
        }
        view.pixelsPerPoint = pagePixels.perPoint(of: pendingURL ?? url)
        webView = view
        keepsNoHistory = false
        if !mediaSuspensions.isEmpty { view.setMediaSuspended(true) }
        return view
    }

    /// Gives a new web view the tab's saved Back and Forward list, and its session storage before
    /// that, so WebKit loads `page` with its history. False when there is nothing to give, or
    /// the list comes from another WebKit build: the caller then loads `page` itself. A list
    /// whose current page is not `page` is kept below it: `page` loads on top.
    private func restoreHistory(in view: BrowserWebView, page: URL) -> Bool {
        guard let state = history?.interactionState(currentWebKit: WebKitRuntime.version) else {
            return false
        }
        let storage = sessionStorage
        historyRestore?.cancel()
        historyRestore = Task { [weak self, weak view] in
            if let storage, let view, await !view.restoreSessionStorage(storage) {
                Diagnostics.log(.storage, "A tab's session storage could not be restored")
            }
            guard let self, let view, view === self.webView, !Task.isCancelled else { return }
            self.historyRestore = nil
            let restored = view.restore(interactionState: state)
            guard restored,
                view.url?.normalizedForComparison == page.normalizedForComparison
            else {
                Diagnostics.log(.storage, "A tab's saved history did not match its page; loaded the page")
                self.addressRule.browserStarts(.address(page))
                view.load(URLRequest(url: page))
                return
            }
        }
        return true
    }

    /// What `TabManager` saves for this tab: the live engine's list, read now, else the one kept
    /// from the last engine. Nil for a private tab, the start page, after Clear History, and when
    /// this WebKit has no `interactionState`.
    func historyForSaving() -> TabHistory? {
        guard !isPrivate, !keepsNoHistory, addressToReopen != nil else { return nil }
        if let webView, historyRestore == nil, webView.url != nil {
            history = TabHistory(
                interactionState: webView.interactionState, webKit: WebKitRuntime.version,
                sessionStorage: sessionStorage)
        }
        return history
    }

    /// A private tab's Back and Forward list, for its next web view (an idle or surplus engine
    /// dropped): in memory only, without session storage, gone with the tab. Nothing saves it:
    /// `historyForSaving` answers nil for a private tab, and the saved session leaves private tabs
    /// out (`PrivateTabs`).
    private func keepPrivateHistory() {
        guard isPrivate, let webView, historyRestore == nil, webView.url != nil else { return }
        history = TabHistory(interactionState: webView.interactionState, webKit: WebKitRuntime.version)
    }

    /// Reads the live engine's session storage, for the next save.
    func refreshSessionStorage() async {
        guard !isPrivate, let webView, historyRestore == nil, webView.url != nil else { return }
        let storage = await webView.sessionStorage()
        guard webView === self.webView else { return }
        sessionStorage = storage
    }

    /// Clear History: the saved list goes, and the live engine's is not saved again. Tab History
    /// starts again from what WebKit's list still holds in memory.
    func forgetHistory() {
        history = nil
        keepsNoHistory = webView != nil
        navigationTree = NavigationTree()
        treeKey = ""
        ProfileStorage.current.pageSnapshots.remove(tab: id)
    }

    /// What `TabManager` saves of Tab History: nothing for a private tab or after Clear History.
    func treeForSaving() -> Data? {
        guard !keepsNoHistory else { return nil }
        return navigationTree.stored(isPrivate: isPrivate)
    }

    /// Follows WebKit's back and forward list into Tab History's tree, when the page, its title
    /// or Back and Forward changed.
    private func syncTree(_ webView: BrowserWebView) {
        let key =
            "\(webView.url?.absoluteString ?? "")|\(webView.title ?? "")|\(webView.canGoBack)|\(webView.canGoForward)"
        guard key != treeKey, historyRestore == nil, let list = webView.backForwardEntries() else { return }
        treeKey = key
        navigationTree.sync(list: list.entries, current: list.current, at: Date())
    }

    /// Tab History: goes to the page `id` stands for. On WebKit's list it steps there as Back and
    /// Forward do; on another branch it loads the page again.
    func openFromHistory(_ id: Int) {
        closeDocument(showingPage: false)
        captureSnapshot()
        go(toNode: id)
    }

    /// Goes to node `id` of the tree: along WebKit's list when the list holds it there (the page
    /// comes from WebKit's cache), else by loading its address, which comes back as that node.
    /// False when the tree does not know it.
    @discardableResult
    private func go(toNode id: Int) -> Bool {
        guard let choice = navigationTree.choose(id) else { return false }
        switch choice {
        case .backForward(let offset, let url):
            guard offset != 0 else { return true }
            addressRule.browserStarts(.history)
            if webView?.goToBackForward(offset: offset, expecting: url) != true {
                navigationTree.expectLoad(of: id)
                load(url)
            }
        case .load(let url):
            load(url)
        }
        return true
    }

    /// Website data was cleared: session storage is website data.
    @objc private func websiteDataDidClear() {
        sessionStorage = nil
        history?.sessionStorage = nil
    }

    /// Drops the engine; the current page loads again in a new one when the tab is next shown,
    /// with its Back and Forward list.
    func rebuildWebView() {
        rememberScroll()
        _ = historyForSaving()
        keepPrivateHistory()
        historyRestore?.cancel()
        historyRestore = nil
        let current = addressToReopen
        dropWebView()
        pendingURL = current
        // A page with no site goes with its engine, its title too, and the next engine opens the
        // site's own page. It is the browser's load, in a view no opener can write into.
        if let current, url == nil { address = .page(at: current) }
        resetProgress()
        media.clear()
        mediaFrames = [:]
        sponsorSkips.clear()
        mediaPlayedWhenLeft = false
    }

    /// The tab ends: a close, Close All, or its profile left for another. Its media stops for good
    /// at once and its page full screen ends (`silence`), then its web view goes and WebKit closes
    /// the page. Before, a close only took the view off the screen, and a page playing sound played
    /// on until the last reference to the view went (docs/bugs/2026-12-01-profile-switch-old-audio.md).
    func close() {
        isClosed = true
        silence()
        discardDocument()
        resetProgress()
        historyRestore?.cancel()
        historyRestore = nil
        dropWebView()
        media.clear()
        mediaFrames = [:]
        sponsorSkips.clear()
    }

    /// Stops the page's media for good and ends its full screen: the tab is closing, or its
    /// profile is being left and the saves come first. Nothing lifts `.closing`, so a screen that
    /// closes meanwhile, or the native player handing its video back, cannot wake the page.
    func silence() {
        if !suspendMedia(true, for: .closing) { pauseMedia() }
        webView?.exitFullscreen()
    }

    /// Lets go of the web view for good: nothing of it reaches the tab any more, and WebKit closes
    /// its page now rather than when the last reference goes (`BrowserWebView.close`). A close and
    /// a dropped engine (an idle tab, a memory warning, cleared website data) both end here.
    private func dropWebView() {
        guard let webView else { return }
        webView.removeFromSuperview()
        webView.close()
        self.webView = nil
        addressRule = ShownAddress()
        askedURL = nil
    }

    /// Releases the engine to free memory (tab stays restorable). The thumbnail taken when the
    /// tab was last left stays. Returns false while a page loads or the tab plays behind the shown
    /// one, when the engine stays for now.
    @discardableResult
    func suspend() -> Bool {
        guard let webView else { return true }
        guard !webView.isLoading, !playsBehind else { return false }
        rebuildWebView()
        return true
    }

    /// The scripts every page gets in WebKit's client world but the media state, which takes the
    /// navigation's channel (`baseScripts`): the page-change notifier, the stream capture and the
    /// frame registry. The advanced-rule guard's check comes with a page's advanced rules
    /// (`AdvancedBlocker`), Let Clicks Through's sweep and the cookie banner script with the pages
    /// that get them (`PageAddOns`); only their handlers are set up here, as a web view's handlers
    /// are added once, when it is made.
    private static let clientScripts: [BrowserWebView.ClientScript] = [
        BrowserWebView.ClientScript(source: PageScripts.pageChanges, messageName: PageScripts.changesBridgeName),
        BrowserWebView.ClientScript(source: PageScripts.streamCapture, messageName: PageScripts.streamBridgeName),
        BrowserWebView.ClientScript(source: PageScripts.frameRegistry, messageName: PageScripts.frameBridgeName),
        BrowserWebView.ClientScript(
            source: "// The advanced-rule guard's handler.", messageName: AdvancedRuleGuard.messageName),
        BrowserWebView.ClientScript(source: "// Let Clicks Through's handler.", messageName: ClickCatchers.messageName),
        BrowserWebView.ClientScript(
            source: "// Answer Cookie Banners' handler.", messageName: CookieBanners.messageName),
    ]

    /// What every page of a web view gets, for the channel of one main-frame navigation
    /// (`PageWorldNames`): the video shim in the page's world, the video bridge and the media state
    /// beside it in the bridge's world (where it hears the videos in the shadow roots the bridge
    /// finds), the client scripts above, and the frame probe when testing asked for it
    /// (`-WBFrameProbe`, never in a private tab unless `-WBTestPrivate` says so). The media session
    /// chain goes into the shim only where a content world runs the media state, which keeps
    /// WebKit's handlers.
    private static func baseScripts(channel: String, frameProbe: Bool) -> BrowserWebView.BaseScripts {
        BrowserWebView.BaseScripts(
            page: PageScripts.videoShim(channel: channel, sessionChain: WebKitRuntime.clientWorldScripts != nil),
            video: BrowserWebView.ClientScript(
                source: PageScripts.videoBridge(channel: channel), messageName: PageScripts.videoBridgeName),
            videoClient: [
                BrowserWebView.ClientScript(
                    source: PageScripts.mediaState(channel: channel), messageName: PageScripts.mediaBridgeName)
            ],
            client: clientScripts
                + (frameProbe
                    ? [BrowserWebView.ClientScript(source: FrameProbe.script, messageName: FrameProbe.messageName)]
                    : []))
    }

    /// The agent to send to `url`: This Site's choice, else the one chosen in Settings, or a
    /// mobile one on sites whose desktop page cannot play video here
    /// (`SitePreferences.userAgent(settings:for:)`).
    private func userAgent(for url: URL?) -> String? {
        settings.userAgent(for: url, isPrivate: isPrivate).userAgent
    }

    /// Sends the agent Settings and This Site now want for this page and reloads the page when
    /// it changed. Returns whether it reloaded.
    @discardableResult
    func refreshUserAgent() -> Bool {
        guard let webView else { return false }
        let wanted = userAgent(for: url ?? webView.url)
        guard webView.customUserAgent != wanted else { return false }
        webView.customUserAgent = wanted
        guard url != nil else { return false }
        addressRule.browserStarts(.history)
        webView.reload()
        return true
    }

    /// This Site changed: the agent (reloading if it changed) and Dark Pages follow at once.
    /// Returns whether the page reloaded.
    @discardableResult
    func applySiteSettings() -> Bool {
        if refreshUserAgent() { return true }
        if url != nil { applyDarkPages(settings.isDarkPages(for: url, isPrivate: isPrivate)) }
        applyReading()
        applyClickThrough()
        // Dark Pages may have changed Reader's Automatic; Use Reader Automatically, turned on, opens
        // the article on screen now, as the next load would.
        restyleReader()
        if webView != nil,
            ReaderOffer.opensAutomatically(
                siteAsks: settings.usesReaderAutomatically(for: url, isPrivate: isPrivate), isReaderable: isReaderable,
                isActive: isReaderActive, closedOnThisPage: readerClosedOnPage)
        {
            Task { _ = await showReader() }
        }
        return false
    }

    /// Let Clicks Through as the page has it: what `PageAddOns` gave the document, then what
    /// `applyClickThrough` changed.
    @ObservationIgnored private var pageClicksThrough = false

    /// Let Clicks Through changed in Settings or This Site: the page on screen follows at once.
    /// Turned on, the sweep starts; turned off, it stops and the layers get their clicks back
    /// (`ClickCatchers.stopScript`).
    func applyClickThrough() {
        guard let webView, let url else { return }
        let wanted = settings.clicksThrough(for: url, isPrivate: isPrivate)
        guard wanted != pageClicksThrough else { return }
        pageClicksThrough = wanted
        let start = ClickCatchers.script(
            every: ReducedResourceUse.clickSweepInterval(reduced: SystemResources.prefersReduced))
        Task { _ = await webView.evaluateIsolated(wanted ? start : ClickCatchers.stopScript) }
    }

    /// Reading changed in Settings or This Site: the page on screen follows at once, without a
    /// reload. The script undoes what the new choices no longer ask for (`ReadingScript`).
    func applyReading() {
        guard let webView, let url else { return }
        var wanted = settings.reading(for: url, isPrivate: isPrivate)
        webView.minimumFontSize = wanted.engineMinimumFontSize
        if webView.drawsMinimumFontSize { wanted.minimumFontSize = 0 }
        guard wanted != pageReading else { return }
        pageReading = wanted
        let host = url.host() ?? ""
        let isPrivate = isPrivate
        Task {
            let result = await webView.evaluateIsolated(ReadingScript.source(for: wanted))
            if !isPrivate { Diagnostics.log(.navigation, "Reading on \(host): \(result ?? "no answer")") }
        }
    }

    // MARK: Navigation

    /// A phone sent the page this tab is opening (`PhoneRemote`): once it has loaded, the start page's
    /// From Your Phone lists it. Any other load of the browser's ends it, and so does a clicked link.
    var isSentFromPhone = false

    /// Loads `url` without its tracking parameters (`TrackingParameterRemoval`).
    func load(_ url: URL) {
        load(url, byBrowser: true)
    }

    /// `byBrowser` false: the load stands in for a navigation the page started (a clicked link
    /// loaded again without its tracking parameters), so the toolbar keeps naming the page on
    /// screen until it commits (`ShownAddress`).
    private func load(_ url: URL, byBrowser: Bool) {
        closeDocument(showingPage: false)
        let url = TrackingParameterRemoval.cleaned(url, isPrivate: isPrivate)
        // The user went somewhere else before the saved list was put back.
        historyRestore?.cancel()
        historyRestore = nil
        // The browser's own load is the user's: its redirects go through (`RedirectGuard`), and
        // the tab-under guard lets it pass (`PopupGuard`).
        redirectGuard.userActed(at: Date(), on: committedPage)
        popupGuard.browserLoads(url)
        if scrollRestore?.belongs(to: url) != true { scrollRestore = nil }
        httpFallback = nil
        typedInput = nil
        lastError = nil
        failure = nil
        isSentFromPhone = false
        if byBrowser {
            address = addressRule.asked(for: url, committed: webView?.committedURL)
            if address == .blank { askedURL = url }
        }
        if let webView {
            webView.customUserAgent = userAgent(for: url)
            if byBrowser { addressRule.browserStarts(.address(url)) }
            webView.load(URLRequest(url: url))
        } else {
            pendingURL = url
        }
        delegate?.tabDidUpdate(self)
    }

    /// Loads what the user typed. A host typed without a scheme opens over https first, and over
    /// http when https cannot connect.
    func load(input: String) {
        // `<keyword> <words>` searches that keyword's engine (`SearchEngines.keywordSearch`).
        let resolution = URLResolver.resolve(input, engines: settings.searchEngines)
        load(resolution.url)
        httpFallback = resolution.httpFallback
        typedInput = input
    }

    /// HTTPS-Only's escape: loads `url` over http, and pages of its host while the tab stays
    /// there.
    func openOverHTTPOnce(_ url: URL) {
        httpAllowedHost = url.host()?.lowercased()
        Diagnostics.log(.navigation, "Opened over http once: \(DiagnosticsLog.page(url, isPrivate: isPrivate))")
        load(url)
    }

    /// Back follows the tree (owner, 2026-11-09): to the current page's parent, as `HEAD~1` does,
    /// through WebKit's list when the list holds it (`NavigationTree.backTarget`, `route`). The
    /// remote's Back, the menu's and the phone's all come here. WebKit's own Back is left for a
    /// page the tree has no parent for.
    func goBack() {
        // Back from the PDF reader is the page its link was on, which is still underneath.
        if document != nil || documentDownload != nil {
            closeDocument(showingPage: true)
            return
        }
        // Back from Reader is the page under it, where it was.
        if isReaderActive {
            Task { await hideReader(byViewer: true) }
            return
        }
        captureSnapshot()
        if let parent = navigationTree.backTarget, go(toNode: parent) { return }
        addressRule.browserStarts(.history)
        webView?.goBack()
    }

    /// Forward follows the tree: to the current page's child visited most recently
    /// (`NavigationTree.forwardTarget`), else WebKit's own Forward.
    func goForward() {
        closeDocument(showingPage: true)
        captureSnapshot()
        if let child = navigationTree.forwardTarget, go(toNode: child) { return }
        addressRule.browserStarts(.history)
        webView?.goForward()
    }

    /// Pauses the page's audio and video (the native player takes over a video it cannot pause
    /// itself, and a WebKit that cannot suspend media).
    func pauseMedia() {
        webView?.pauseAllMedia()
    }

    /// Why the page's media is suspended: its tab is in the background, the menu or a panel
    /// covers it, or the native player shows one of its videos (a page's watchdog would play the
    /// paused video again under the player). The media plays on when no reason remains.
    enum MediaSuspension: Hashable {
        case background, covered, nativePlayer
        /// Reader shows over the page, which is hidden under it.
        case reader
        /// The start page from Home covers the page, which stays under it for Back
        /// (`showStartPage`). Lifted when the page comes back or a new document commits.
        case startPage
        /// The profile locked again: whoever listened may have gone, so the tabs playing behind
        /// stop too. The right PIN lifts it (`BrowserViewController.profileDidUnlock`).
        case locked
        /// The tab is closing or its profile is being left (`silence`). Never lifted.
        case closing
    }

    @ObservationIgnored private var mediaSuspensions = Set<MediaSuspension>()

    /// The tab's sound goes on while another tab is shown (`TabManager.playingBehind`); its engine
    /// is then kept, never dropped as a surplus one.
    @ObservationIgnored var playsBehind = false

    /// When the tab was last on screen, or opened if it never was (`IdleTabs`). `TabManager` sets
    /// it as the tab is left.
    @ObservationIgnored var lastShown = Date()

    /// The page's reports say watched or audible media plays.
    var isPlayingMedia: Bool { media.keepsScreenAwake || media.isPlayingAudio }

    /// Media played when the tab was last left (`TabManager.select`): suspended with the tab, it
    /// plays on from there when the tab is shown again (`IdleTabs`). Read before the suspension,
    /// which pauses the elements (in the simulator the page's `pause` event came, 2026-11-15). A
    /// new engine forgets it.
    @ObservationIgnored var mediaPlayedWhenLeft = false

    /// The document the user last typed into through the app's text prompt (`documentCount`).
    @ObservationIgnored private var typedDocument: Int?

    /// The app's prompt wrote what the user typed into a field of this page.
    func noteTypedText() {
        typedDocument = documentCount
    }

    /// The page on screen holds text the user typed: a reload would empty the field (`IdleTabs`).
    /// A new document, or a new engine, forgets it.
    var hasTypedText: Bool { webView != nil && typedDocument == documentCount }

    /// The page plays sound, by its reports (with their few seconds of grace).
    var playsAudio: Bool { media.verdict(webKit: nil, at: Date()).playsAudio }

    /// Suspends the page's media for `reason`, or takes the reason back. Suspended media stays
    /// where it is, and the page cannot start it; resumed, what was playing plays on from there.
    /// Returns false when this WebKit cannot suspend media (or the script pause is being
    /// tested); the caller then pauses instead, as before.
    @discardableResult
    func suspendMedia(_ suspended: Bool, for reason: MediaSuspension) -> Bool {
        guard WebKitRuntime.canSuspendMedia, !TestMode.scriptMediaPause else {
            return false
        }
        if suspended { mediaSuspensions.insert(reason) } else { mediaSuspensions.remove(reason) }
        webView?.setMediaSuspended(!mediaSuspensions.isEmpty)
        return true
    }

    /// The advanced-rule guard's question for the document on screen (`AdvancedRuleGuard`), until
    /// it is answered or another document opens; the browser asks it once nothing else is on
    /// screen (`BrowserViewController.askRuleQuestionIfDue`). Meanwhile the rules keep applying.
    @ObservationIgnored private(set) var ruleQuestion: AdvancedRuleGuard.Question?

    /// The advanced-rule guard's report: the rules it finds over-broad stay on, and the TV asks
    /// whether to turn them off on the page's site. The page can arrange the report, so only the
    /// user's answer turns a rule off (owner, 2026-11-21).
    private func askAboutOverBroadRules(_ report: AdvancedRuleGuard.Report, on page: URL?) {
        let verdicts = AdvancedRuleGuard.verdicts(report)
        guard !verdicts.isEmpty else { return }
        for verdict in verdicts {
            Diagnostics.log(
                .engine,
                "Advanced rule may break this site: \(verdict.reason)"
                    + (isPrivate ? "" : " (\(DiagnosticsLog.page(page, isPrivate: false)))"))
        }
        guard ruleQuestion == nil else { return }
        guard
            let question = AdvancedRuleGuard.question(
                for: verdicts, on: page, declined: AdvancedBlocker.declines(isPrivate: isPrivate))
        else {
            Diagnostics.log(.engine, "Advanced rule guard: not asked, Keep Blocking was answered for this site")
            return
        }
        ruleQuestion = question
        delegate?.tabHasRuleQuestion(self)
    }

    /// The question, taken to be asked: it is asked once, so a dismissal that comes before the
    /// alert's answer cannot ask it again. Nil when an answer since covers it (`stillToAsk`).
    func takeRuleQuestion() -> AdvancedRuleGuard.Question? {
        guard let question = ruleQuestion else { return nil }
        ruleQuestion = nil
        // Checked again when its turn comes: the page may have started a load of another site
        // since, and stay on screen while it waits.
        guard shownPage.shows(question.page) else {
            Diagnostics.log(.engine, "Advanced rule guard: not asked, the page is leaving for another site")
            return nil
        }
        return AdvancedRuleGuard.stillToAsk(
            question, declined: AdvancedBlocker.declines(isPrivate: isPrivate),
            off: AdvancedBlocker.disabledRules(for: question.page, isPrivate: isPrivate))
    }

    /// The user's answer to `question`. Turn Off on This Site stops its rules on the site, kept as
    /// the site's other choices are, and reloads the page if it is still on that site; Keep
    /// Blocking keeps them, and the site is not asked again in this run.
    func answer(_ question: AdvancedRuleGuard.Question, turnOff: Bool) {
        if turnOff {
            AdvancedBlocker.disable(question.keys, for: question.page, isPrivate: isPrivate)
        } else {
            AdvancedBlocker.decline(for: question.page, isPrivate: isPrivate)
        }
        Diagnostics.log(
            .engine,
            "Advanced rule guard: \(turnOff ? "turned off" : "kept") \(question.keys.count) "
                + "rule\(question.keys.count == 1 ? "" : "s") on this site, by the user")
        if turnOff, BlockingOffSites.site(of: url) == question.site { reload() }
    }

    func reload() {
        failure = nil
        // The reader's document is fetched again, and opens where the reader was.
        if let document {
            closeDocument(showingPage: true)
            if let webView {
                addressRule.browserStarts(.address(document.address))
                webView.load(URLRequest(url: document.address))
            } else {
                load(document.address)
            }
            return
        }
        // The page under Reader reloads from where it was, not from the reader's place.
        if isReaderActive {
            Task {
                await hideReader(byViewer: false)
                reload()
            }
            return
        }
        rememberScroll()
        if webView?.url == nil, let address = addressToReopen {
            load(address)
        } else {
            addressRule.browserStarts(.history)
            webView?.reload()
        }
    }

    /// Keeps where the page is scrolled, to put it back after a reload or a new engine.
    private func rememberScroll() {
        guard let webView, let page = webView.url, page.scheme == "http" || page.scheme == "https" else { return }
        scrollRestore = ScrollRestore(url: page, offset: webView.scrollView.contentOffset)
    }

    /// Puts the page back where `scrollRestore` says, once it has loaded and taken its zoom. A
    /// page that comes back shorter stops at its end and gets one more try a second later, when
    /// more of it may have loaded, unless the user has scrolled since.
    private func restoreScroll(in webView: BrowserWebView) {
        guard let restore = scrollRestore else { return }
        scrollRestore = nil
        guard restore.belongs(to: webView.url) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self, weak webView] in
            guard let self, let webView, webView === self.webView,
                let applied = Self.scroll(webView, to: restore, from: nil)
            else { return }
            guard restore.isShort(of: applied) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak webView] in
                guard let self, let webView, webView === self.webView, restore.belongs(to: webView.url) else { return }
                _ = Self.scroll(webView, to: restore, from: applied)
            }
        }
    }

    /// Scrolls to `restore`'s offset within the page's range and returns where it went. `from`
    /// is where an earlier try left the page; the page must still be there (not scrolled by the
    /// user since), and counts as its top.
    private static func scroll(_ webView: BrowserWebView, to restore: ScrollRestore, from: CGPoint?) -> CGPoint? {
        let scrollView = webView.scrollView
        let inset = scrollView.adjustedContentInset
        let range = PageGeometry.scrollRange(
            contentSize: scrollView.contentSize, boundsSize: scrollView.bounds.size,
            inset: (inset.top, inset.left, inset.bottom, inset.right))
        var current = scrollView.contentOffset
        if let from {
            guard abs(current.x - from.x) <= 1, abs(current.y - from.y) <= 1 else { return nil }
            current = range.min
        }
        guard let target = restore.target(current: current, range: range) else { return nil }
        scrollView.setContentOffset(target, animated: false)
        return target
    }

    func stop() {
        webView?.stopLoading()
        if documentDownload != nil { closeDocument(showingPage: true) }
        resetProgress()
    }

    /// Shows the native start page. The engine keeps its page underneath so Menu can return to it.
    /// The page stays quiet and where it is meanwhile: its media is suspended, and a load it
    /// starts is refused (`webView(_:shouldStartLoad:…)`;
    /// docs/bugs/2026-12-07-start-page-over-live-page.md).
    func showStartPage() {
        closeDocument(showingPage: false)
        captureSnapshot()
        if webView != nil, !suspendMedia(true, for: .startPage) { pauseMedia() }
        webView?.stopLoading()
        resetProgress()
        failure = nil
        errorPageCheck?.cancel()
        errorPageCheck = nil
        address = .startPage
        pendingURL = nil
        if isReaderActive { Task { await hideReader(byViewer: false) } }
        delegate?.tabDidUpdate(self)
    }

    /// Back on the error screen: the page the tab showed before the address that failed, or the
    /// start page when it had none (the same step as an intercepted load, `showPageAfterIntercept`).
    /// A page that stopped working goes back to its own address, so it is not left blank.
    func dismissLoadFailure() {
        guard let failed = failure else { return }
        failure = nil
        if failed.isStopped {
            delegate?.tabDidUpdate(self)
            return
        }
        showPageAfterIntercept()
    }

    /// Reload on the error screen: the address that failed, which is not always the page the
    /// engine holds (a failed load leaves the page before it there), or the page that stopped.
    func retryAfterFailure() {
        guard let failed = failure else { return reload() }
        if failed.isStopped { return reload() }
        // Still the page the phone sent, when it was.
        let isSent = isSentFromPhone
        if let address = failed.address { load(address) } else { reload() }
        isSentFromPhone = isSent
    }

    /// Whether the engine still holds a page the error screen covers, so Back can show it again.
    var hasPageBehindFailure: Bool {
        guard let current = webView?.url, let scheme = current.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && current != failure?.address
    }

    /// The page the engine holds, for a tab that shows something else over it: what `ShownAddress`
    /// names, but not a window whose own page never came, which has nothing to go back to.
    private var pageInEngine: TabAddress? {
        guard let webView, let page = addressRule.named(committed: webView.committedURL, loading: webView.url) else {
            return nil
        }
        if case .unnamed = page, askedURL != nil { return nil }
        return page
    }

    /// Takes what the tab is on from WebKit: the page on screen while a load it started waits, the
    /// browser's own load at once (`ShownAddress`). A page with no site takes the name of the site
    /// before it away.
    private func takeAddress(from webView: BrowserWebView) {
        guard let page = addressRule.named(committed: webView.committedURL, loading: webView.url),
            page != address
        else { return }
        address = page
    }

    /// Returns from the start page to whatever the engine was last showing.
    func resumeFromStartPage() -> Bool {
        guard address == .startPage, let page = pageInEngine else { return false }
        address = page
        suspendMedia(false, for: .startPage)
        syncFromEngine()
        return true
    }

    /// Runs `script` in the page and returns its result as a string, or nil when there is no page.
    func evaluate(_ script: String) async -> String? {
        await webView?.evaluate(script)
    }

    /// Runs `script` in the page without waiting for its result.
    func run(_ script: String) {
        Task { await evaluate(script) }
    }

    // MARK: Game controllers (C46)

    /// A frame's `getGamepads()` was called (told at most every 0.2 s, `PageFunctions.gamepadBridge`).
    private func gamepadRead(in frame: WebKitFrameInfo) {
        let now = CACurrentMediaTime()
        let wasOwned = gamepadOwner.pageOwns(at: now)
        gamepadOwner.read(at: now)
        let key = PrerollHold.frameKey(isMainFrame: frame.isMainFrame, documentURL: frame.documentURL)
        if gamepadFrames[key] == nil { lastGamepadJSON = nil }
        gamepadFrames[key] = (frame, now)
        if !wasOwned, gamepadOwner.pageOwns(at: now) {
            Diagnostics.log(.input, "The page reads the game controller: it goes to the page")
        }
    }

    /// Sends the controller's state to each frame that read the pad in the last second, when it
    /// changed (`GamepadState.pageJSON`).
    func sendGamepad(_ state: GamepadState) {
        let json = state.pageJSON
        guard json != lastGamepadJSON, let webView else { return }
        lastGamepadJSON = json
        let now = CACurrentMediaTime()
        let script = PageScripts.gamepadState(channel: webView.pageChannel, json: json)
        for (key, entry) in gamepadFrames {
            guard now - entry.read <= GamepadOwner.window else {
                gamepadFrames[key] = nil
                continue
            }
            Task { _ = await webView.evaluateVideo(script, in: entry.frame) }
        }
    }

    /// The controller went away: the frames that read it hear so.
    func sendGamepadGone() {
        guard let webView else { return }
        let script = PageScripts.gamepadState(channel: webView.pageChannel, json: GamepadState.disconnectedJSON)
        for entry in gamepadFrames.values { Task { _ = await webView.evaluateVideo(script, in: entry.frame) } }
        lastGamepadJSON = nil
    }

    /// The controller was first used after the page started: its main frame's bridge gets ready
    /// now, once per page; its other frames get it with their next load
    /// (`PageWorldScripts.videoShim`). A page that started after has it already, and the hook
    /// finds it installed.
    func hookGamepads() {
        guard !gamepadsHooked, let webView, !isLoading else { return }
        gamepadsHooked = true
        runVideo(PageScripts.gamepadHook(channel: webView.pageChannel))
    }

    /// Runs one of the video bridge's scripts in the main frame, in the bridge's world
    /// (`BrowserWebView.evaluateVideo`).
    func evaluateVideo(_ script: String) async -> String? {
        await webView?.evaluateVideo(script)
    }

    /// Runs one of the video bridge's scripts without waiting for its result.
    func runVideo(_ script: String) {
        Task { await evaluateVideo(script) }
    }

    /// Runs `script` in the client world, out of the page's reach (`BrowserWebView.evaluateIsolated`).
    /// The click, fill, select and Send Enter scripts run here, since they share state on `window`.
    func evaluateIsolated(_ script: String) async -> String? {
        await webView?.evaluateIsolated(script)
    }

    /// Runs `script` in the client world without waiting for its result.
    func runIsolated(_ script: String) {
        Task { await evaluateIsolated(script) }
    }

    /// Runs `script` in the main frame's client world and nowhere else: nil on a WebKit without
    /// content worlds, where `evaluateIsolated(_:)` would fall back to the page's world. For a
    /// script that carries what the user typed (Find on Page, the search screen's count), which
    /// the page must not read by replacing what the script calls
    /// (docs/bugs/2026-11-16-page-reads-typed-address.md).
    func evaluateClientWorld(_ script: String) async -> String? {
        await webView?.evaluateIsolated(script, in: nil)
    }

    /// Runs one of Hide an Element's scripts (`ElementPicker`) in the main frame's client world and
    /// nowhere else. `evaluateIsolated(_:)` falls back to the page's own world in a WebKit without
    /// content worlds; there the page could write the picker's answer, so the picker gets nil
    /// (docs/bugs/2026-11-16-picker-selector-from-page.md).
    func evaluatePicker(_ script: String) async -> String? {
        await webView?.evaluateIsolated(script, in: nil)
    }

    /// Runs a pointer script (`BrowserWebView.evaluatePointer`): where closed shadow roots are
    /// reachable, else where `fallback` says.
    func evaluatePointer(_ script: String, fallback: BrowserWebView.PointerFallback) async -> String? {
        await webView?.evaluatePointer(script, fallback: fallback)
    }

    /// Runs a pointer script that used the client world, without waiting for its result.
    func runPointer(_ script: String) {
        Task { await evaluatePointer(script, fallback: .client) }
    }

    /// Keyboard mode (`PageKey`, C7): sends one stroke of `key` to the page by `delivery`, after the
    /// strokes before it, so a keyup never overtakes its keydown. A WebKit press that fails goes
    /// by script instead. A repeat that comes while an earlier stroke still waits for the page is
    /// dropped, so a busy page does not run on after the arrow is let go. False when it was dropped.
    @discardableResult
    func sendKey(_ key: PageKey, _ stroke: KeyStroke, delivery: KeyDelivery) -> Bool {
        if stroke == .repeatDown, keyStrokesInFlight > 0 { return false }
        let events = delivery.events(for: stroke, of: key)
        guard !events.isEmpty else { return true }
        let before = keyStrokes
        keyStrokesInFlight += 1
        keyStrokes = Task { [weak self] in
            await before?.value
            guard let self else { return }
            defer { self.keyStrokesInFlight -= 1 }
            guard let webView = self.webView else { return }
            for event in events {
                if event == .webKitPress, await webView.pressKeyAsUser(key) { continue }
                let scripted = event == .webKitPress ? KeyDelivery.script.events(for: .tap, of: key) : [event]
                for each in scripted {
                    if let script = PageScripts.key(key, event: each) {
                        _ = await webView.evaluatePointer(script, fallback: .client)
                    }
                }
            }
        }
        return true
    }

    /// Runs the click at the point under the pointer and, while it lands on a frame from another
    /// origin, runs it again in that frame (`PageScripts.frameClick`), up to
    /// `FrameClickTarget.maxDepth` frames deep. Returns the last click script's answer.
    ///
    /// With `asUserAt` (Trusted Clicks, a point in the web view's coordinates) the script finds
    /// what is under the pointer without dispatching, and WebKit clicks there itself when
    /// `TrustedClick` says so; if WebKit cannot, the script clicks as before.
    ///
    /// Every click runs the script first without dispatching, to learn what it lands on before
    /// the page can act on it: the link a window the page asks for is judged against
    /// (`PopupGuard`). Then it clicks.
    func click(x: Double, y: Double, detail: Int, asUserAt viewPoint: CGPoint? = nil) async -> String? {
        // The script only dispatches for `click` and `toggle`, so for any other answer the run
        // without dispatching already did all the script would have done.
        let found = await evaluatePointer(
            PageScripts.click(x: x, y: y, detail: detail, dispatch: false), fallback: .client)
        let kind = TrustedClick.kind(ofClickResult: found)
        if let viewPoint, let webView, TrustedClick.dispatchesNatively(kind: kind, detail: detail) {
            // WebKit clicks as the user. On a link, the click script watches for the click event
            // and reads afterwards whether the page cancelled it.
            let link = ClickedLink.address(inClickResult: found)
            popupGuard.clickFound(link: link)
            if await webView.clickAsUser(at: viewPoint) {
                var watched: String?
                if link != nil { watched = await evaluatePointer(PageScripts.clickCancelled, fallback: .client) }
                landClick(cancelled: ClickedLink.cancelled(inWatchAnswer: watched))
                return kind == "frame" ? #"{"kind":"click"}"# : found
            }
        }
        var result = found
        if kind == "click" || kind == "toggle" {
            popupGuard.clickFound(link: ClickedLink.address(inClickResult: found))
            result = await evaluatePointer(PageScripts.click(x: x, y: y, detail: detail), fallback: .client)
            landClick(cancelled: ClickedLink.cancelled(inClickResult: result))
        }
        var depth = 0
        while let target = FrameClickTarget(clickResult: result), depth < FrameClickTarget.maxDepth {
            depth += 1
            guard let answer = await clickInFrame(target, detail: detail) else {
                Diagnostics.log(.input, "A click on a frame from another origin found no frame at \(target.path)")
                return nil
            }
            result = answer
        }
        return result
    }

    /// The click's events went out: the browser opens the clicked link itself when the page
    /// cancelled it after a window elsewhere was refused (`PopupGuard.clickLanded`).
    private func landClick(cancelled: Bool?) {
        if let link = popupGuard.clickLanded(cancelled: cancelled) { openClickedLink(link) }
    }

    /// Runs `PageScripts.frameClick` in the frame at `target.path` (`runInFrame`), first without
    /// dispatching to learn the link it lands on, as `click` does. Nil when no frame took it.
    private func clickInFrame(_ target: FrameClickTarget, detail: Int) async -> String? {
        let lookup = PageScripts.frameClick(target, detail: detail, dispatch: false)
        guard let (frame, found) = await runInFrame(path: target.path, lookup) else { return nil }
        let kind = TrustedClick.kind(ofClickResult: found)
        guard kind == "click" || kind == "toggle", let webView else { return found }
        popupGuard.clickFound(link: ClickedLink.address(inClickResult: found))
        // The frame that answered clicks; if another took its path meanwhile, it answers
        // `wrongFrame` and nothing is clicked.
        let answer = await webView.evaluateIsolated(PageScripts.frameClick(target, detail: detail), in: frame)
        landClick(cancelled: ClickedLink.cancelled(inClickResult: answer))
        return answer
    }

    /// Runs `script` in the client world of the frame at `path`: the frame that last reported that
    /// path first, then the others, since a frame added or removed beside it shifts the indexes;
    /// the script checks its own path first and answers `wrongFrame` in another. Returns the frame
    /// that took it, with its answer.
    private func runInFrame(path: String, _ script: String) async -> (frame: WebKitFrameInfo, answer: String)? {
        guard let webView else { return nil }
        var candidates = frameTargets.filter { $0.key != path }.map(\.value)
        if let reported = frameTargets[path] { candidates.insert(reported, at: 0) }
        for frame in candidates.prefix(16) {
            if let answer = await webView.evaluateIsolated(script, in: frame), !FrameClickTarget.isWrongFrame(answer) {
                return (frame, answer)
            }
        }
        return nil
    }

    // MARK: Scrolling under the anchor

    /// Where the scrollable elements under a scroll anchor live, and so where each scroll step
    /// runs (`PageScroll.swift` in BrowserCore).
    enum ScrollHolder {
        /// Nothing scrollable: the page's scroll view takes the scroll.
        case page
        /// The main frame or one of its same-origin frames, in the pointer world.
        case main
        /// A frame from another origin, in its client world.
        case frame(WebKitFrameInfo)
    }

    /// Looks up the scrollable elements under page point (x, y), in CSS pixels, and keeps them in
    /// the page for the steps that follow. Follows frames from another origin as a click does, up
    /// to `FrameClickTarget.maxDepth` deep.
    func lookUpScrollAnchor(x: Double, y: Double) async -> ScrollHolder {
        var answer = ScrollAnchorTarget(
            answer: await evaluatePointer(PageScripts.scrollAnchor(x: x, y: y), fallback: .client))
        if case .elements = answer { return .main }
        for _ in 0..<FrameClickTarget.maxDepth {
            guard case .frame(let target, let scale) = answer,
                let (frame, reply) = await runInFrame(
                    path: target.path, PageScripts.frameScrollAnchor(target, scale: scale))
            else { return .page }
            answer = ScrollAnchorTarget(answer: reply)
            if case .elements = answer { return .frame(frame) }
        }
        return .page
    }

    /// Runs a scroll step or jump script (`PageScripts.scrollStep`, `scrollJump`) where `holder`
    /// keeps its elements. Nil for the page, or when the frame has gone.
    func runScroll(_ script: String, in holder: ScrollHolder) async -> String? {
        switch holder {
        case .page: nil
        case .main: await evaluatePointer(script, fallback: .client)
        case .frame(let frame): await webView?.evaluateIsolated(script, in: frame)
        }
    }

    // MARK: Smart focus

    /// Where an element the link ring can reach lives, and so where its scripts run.
    enum LinkOwner {
        /// The main frame or one of its same-origin frames, in the pointer world.
        case main
        /// A frame from another origin, in its client world.
        case frame(WebKitFrameInfo, path: String)
    }

    /// One element the ring can reach (`PageFunctions.linkTargets`).
    struct LinkCandidate {
        var owner: LinkOwner
        /// Its index in its frame's last list.
        var index: Int
        /// Its box in the main frame's viewport, in CSS pixels.
        var rect: CGRect
        /// Off screen or under a bar: a scroll brings it out.
        var isHidden: Bool
        /// Whether its frame says the ring is on it.
        var isCurrent: Bool
        /// Select's hover marks in its frame (`PageFunctions.linkHoverMarks`): it was the hover's
        /// trigger, or it was not there before the hover.
        var isTrigger = false
        var appeared = false
        /// A player (`LinkTargets.Item.isPlayer`), and whether the page asked to focus it first.
        var isPlayer = false
        var isAutofocus = false
        /// It has the page's focus now (`LinkTargets.Item.isFocused`).
        var isFocused = false
        /// A frame's content box in page coordinates (CSS pixels from the page's top left) and
        /// the frame's own viewport width, to map the frame's answers into the page.
        var frameBox: CGRect?
        var frameWidth: CGFloat
    }

    /// Frames from other origins asked for their links on each move, at most.
    static let linkFramesAsked = 6

    /// What `scanLinks` answers: the candidates, the main viewport's size and scroll position, and
    /// the drawn surfaces on screen (`LinkTargets.pictures`) in the main viewport's CSS pixels.
    typealias LinkScan = (candidates: [LinkCandidate], viewport: CGSize, scroll: CGPoint, pictures: [CGRect])

    /// Every element the link ring can reach in the main frame and, through `runInFrame`, in up to
    /// `linkFramesAsked` frames from other origins that are near the screen, nested ones
    /// included. Boxes come back in the main viewport's CSS pixels; also the main viewport's size
    /// and scroll position. Nil when the page did not answer. `hoverBase` is the scan just before
    /// Select's hover: each frame asked keeps what it lists as what was there before
    /// (`PageFunctions.linkHoverMarks`).
    func scanLinks(hoverBase: Bool = false) async -> LinkScan? {
        guard
            let top = LinkTargets(
                json: await evaluatePointer(PageScripts.linkTargets(hoverBase: hoverBase), fallback: .client))
        else { return nil }
        let viewport = CGRect(origin: .zero, size: top.viewport)
        var candidates = top.items.enumerated().map { index, item in
            LinkCandidate(
                owner: .main, index: index, rect: item.rect, isHidden: item.isHidden, isCurrent: index == top.current,
                isTrigger: index == top.trigger, appeared: item.appeared, isPlayer: item.isPlayer,
                isAutofocus: item.isAutofocus, isFocused: item.isFocused, frameBox: nil, frameWidth: 0)
        }
        var pictures = top.pictures
        var queue = top.frames.map { (path: $0.path, box: $0.box) }
        var asked = 0
        while !queue.isEmpty, asked < Self.linkFramesAsked {
            let (path, box) = queue.removeFirst()
            asked += 1
            guard
                let (frame, answer) = await runInFrame(
                    path: path, PageScripts.frameLinkTargets(path: path, hoverBase: hoverBase)),
                let targets = LinkTargets(json: answer)
            else { continue }
            let width = targets.viewport.width
            let pageBox = box.offsetBy(dx: top.scroll.x, dy: top.scroll.y)
            for (index, item) in targets.items.enumerated() {
                let rect = LinkTargets.map(item.rect, fromFrameOf: width, into: box)
                candidates.append(
                    LinkCandidate(
                        owner: .frame(frame, path: path), index: index, rect: rect,
                        isHidden: item.isHidden || !viewport.intersects(rect), isCurrent: index == targets.current,
                        isTrigger: index == targets.trigger, appeared: item.appeared, isPlayer: item.isPlayer,
                        isAutofocus: item.isAutofocus, isFocused: item.isFocused, frameBox: pageBox,
                        frameWidth: width))
            }
            pictures += targets.pictures.map { LinkTargets.map($0, fromFrameOf: width, into: box) }
            queue += targets.frames.map { (path: $0.path, box: LinkTargets.map($0.box, fromFrameOf: width, into: box)) }
        }
        return (candidates, top.viewport, top.scroll, pictures)
    }

    /// The site's own Skip Intro, Skip Recap, Skip Ad and Next Episode controls on screen (C23),
    /// in page coordinates, each kind once: from the main frame and its same-origin frames, and
    /// from up to `linkFramesAsked` frames from other origins, nested ones included
    /// (`PageControl.access`): every kind from a frame of the page's own site; from another site's
    /// frame only when it holds the page's player (a film site's player embedded from another
    /// site), and then not Skip Ad. Any other frame from another site is an ad's creative, whose
    /// own "Skip" opens the ad, so its controls are never taken.
    func pageControls() async -> [PageControl] {
        guard
            let top = PageControlScan(
                json: await evaluatePointer(PageScripts.pageControls(path: nil), fallback: .client))
        else { return [] }
        let pageHost = (committedPage ?? url)?.host(percentEncoded: false)
        var controls = top.controls(pageHost: pageHost, mainScroll: top.scroll)
        var queue = top.frames.map { (path: $0.path, box: $0.box) }
        var asked = 0
        while !queue.isEmpty, asked < Self.linkFramesAsked {
            let (path, box) = queue.removeFirst()
            asked += 1
            guard let (info, answer) = await runInFrame(path: path, PageScripts.pageControls(path: path)),
                let scan = PageControlScan(json: answer)
            else { continue }
            queue += scan.frames.map {
                (path: $0.path, box: LinkTargets.map($0.box, fromFrameOf: scan.viewportWidth, into: box))
            }
            let frameHost = info.securityOrigin.host
            switch PageControl.access(
                frameHost: frameHost, pageHost: pageHost, holdsPlayer: scan.holdsPlayer, frameSize: box.size)
            {
            case .none: continue
            case .all: controls += scan.controls(pageHost: pageHost, box: box, mainScroll: top.scroll).filter(top.shows)
            case .player:
                controls += scan.controls(
                    pageHost: pageHost, box: box, mainScroll: top.scroll, playerFrameHost: frameHost
                ).filter(top.shows)
            }
        }
        var kinds = Set<PageControl.Kind>()
        return controls.filter { kinds.insert($0.kind).inserted }
    }

    /// Puts the ring on `candidate`: its frame keeps it as the ring's element and scrolls its own
    /// scrolling boxes to show it. Answers its box in page coordinates and its name, or nil when
    /// it has gone.
    func revealLink(_ candidate: LinkCandidate) async -> LinkSpot? {
        switch candidate.owner {
        case .main:
            let answer = await evaluatePointer(
                PageScripts.linkReveal(index: candidate.index, path: nil), fallback: .client)
            return Self.pageRect(LinkReveal(json: answer), in: candidate)
        case .frame(let frame, let path):
            let answer = await webView?.evaluateIsolated(
                PageScripts.linkReveal(index: candidate.index, path: path), in: frame)
            return Self.pageRect(LinkReveal(json: answer), in: candidate)
        }
    }

    /// The ring's element's box now, in page coordinates, or nil when it has gone.
    func linkRect(of candidate: LinkCandidate) async -> LinkSpot? {
        switch candidate.owner {
        case .main:
            return Self.pageRect(
                LinkReveal(json: await evaluatePointer(PageScripts.linkRect(path: nil), fallback: .client)),
                in: candidate)
        case .frame(let frame, let path):
            let answer = await webView?.evaluateIsolated(PageScripts.linkRect(path: path), in: frame)
            return Self.pageRect(LinkReveal(json: answer), in: candidate)
        }
    }

    // MARK: The link menu

    /// The http or https link around the element at page point (x, y), in CSS pixels
    /// (`LinkActions`), following frames from other origins as a click does, up to
    /// `FrameClickTarget.maxDepth` deep. Nil for none.
    func link(atX x: Double, y: Double) async -> LinkActions.Link? {
        var answer = await evaluatePointer(PageScripts.linkAt(x: x, y: y), fallback: .client)
        var depth = 0
        while let target = FrameClickTarget(clickResult: answer), depth < FrameClickTarget.maxDepth {
            depth += 1
            guard let reply = await runInFrame(path: target.path, PageScripts.frameLinkAt(target)) else { return nil }
            answer = reply.answer
        }
        return LinkActions.Link(json: answer)
    }

    /// The http or https link around the ring's element, asked where the element lives: the main
    /// world keeps its own last ring element after the ring went into a frame from another origin,
    /// so asking there would answer the wrong link.
    func link(of candidate: LinkCandidate) async -> LinkActions.Link? {
        switch candidate.owner {
        case .main:
            return LinkActions.Link(json: await evaluatePointer(PageScripts.ringLink(path: nil), fallback: .client))
        case .frame(let frame, let path):
            return LinkActions.Link(json: await webView?.evaluateIsolated(PageScripts.ringLink(path: path), in: frame))
        }
    }

    /// A frame's answer in page coordinates: the main frame adds its scroll position; a frame
    /// from another origin is mapped through its box (`LinkTargets.map`).
    private static func pageRect(_ reveal: LinkReveal?, in candidate: LinkCandidate) -> LinkSpot? {
        guard let reveal else { return nil }
        // A player with no name of its own, nor its frame's or its video's, reads as one.
        let name =
            reveal.name.isEmpty && reveal.isPlayer
            ? String(localized: "Video", comment: "The name of a video player the highlight is on") : reveal.name
        let rect =
            candidate.frameBox.map { LinkTargets.map(reveal.rect, fromFrameOf: candidate.frameWidth, into: $0) }
            ?? reveal.rect.offsetBy(dx: reveal.scroll.x, dy: reveal.scroll.y)
        return LinkSpot(pageRect: rect, name: name, corner: reveal.cornerShare, isOutsideModal: reveal.isOutsideModal)
    }

    /// Where the ring's element is (in page coordinates), its name and corner, and whether a modal
    /// now covers it (`LinkReveal`).
    struct LinkSpot {
        var pageRect: CGRect
        var name: String
        var corner: CGFloat?
        var isOutsideModal: Bool
    }

    /// The tab's picture for the menu's TABS row, and Tab History's for the page on screen
    /// (`PageSnapshots`): a private tab's stays in memory. None while the system prefers reduced
    /// resource usage (`ReducedResourceUse`): the last ones stay.
    func captureSnapshot() {
        guard ReducedResourceUse.takesTabSnapshots(reduced: SystemResources.prefersReduced), let webView, url != nil
        else { return }
        let node = isReaderActive ? nil : navigationTree.current?.id
        let page = webView.url
        // The profile's, taken now: a switch while WebKit draws leaves this tab's files in its own.
        let snapshots = ProfileStorage.current.pageSnapshots
        Task {
            guard let image = await webView.snapshot(maxWidth: 640), webView === self.webView, !isClosed else { return }
            snapshot = image
            if !isPrivate { savePreview(image, in: snapshots) }
            // The page may have changed while WebKit drew it (Back pressed right after).
            guard let node, webView.url == page, navigationTree.current?.id == node,
                let data = PageThumbnail.jpeg(from: image)
            else { return }
            snapshots.store(data, tab: id, node: node, isPrivate: isPrivate)
            snapshots.retain(nodes: Set(navigationTree.nodes.map(\.id)), of: id)
            PageThumbnail.shared.didStore()
        }
    }

    /// Writes a normal tab's latest picture to the profile's Caches, so All Tabs and the sidebar
    /// show it after a relaunch. Encoded away from the main actor: at 1,280 pixels on a 4K TV it
    /// is the largest picture the app makes.
    private func savePreview(_ image: UIImage, in snapshots: PageSnapshots) {
        Task {
            guard let data = await Self.previewJPEG(image), !isClosed, snapshot === image else { return }
            snapshots.storePreview(data, tab: id, isPrivate: isPrivate)
        }
    }

    /// The picture as it is, as JPEG at Tab History's quality (`PageThumbnail.jpeg`).
    @concurrent nonisolated private static func previewJPEG(_ image: UIImage) async -> Data? {
        image.jpegData(compressionQuality: 0.6)
    }

    /// The picture a relaunch found for this tab in the profile's Caches, unless one was taken
    /// since. Decoded only when a card or the sidebar draws it.
    func showSavedPreview(_ data: Data) {
        guard snapshot == nil, url != nil, let image = UIImage(data: data) else { return }
        snapshot = image
    }

    // MARK: Features

    /// Zooms the page and keeps the zoom for the site; nil is Default, which forgets the site's
    /// zoom and shows Default Page Zoom.
    func applyZoom(_ value: Double?) {
        ownerZooms += 1
        zoom = ZoomSteps.clamped(value ?? settings.defaultZoom)
        showZoom(cssEvenAt100: true)
        settings.setZoom(value == nil ? nil : zoom, for: url, isPrivate: isPrivate)
    }

    /// Puts `zoom` on the page the way this web view draws zoom (`ZoomStyle`): WebKit's view
    /// scale, or CSS zoom on the root. A new document has no CSS zoom, so at 100% the script is
    /// skipped unless `cssEvenAt100` (the page on screen may carry an older one).
    private func showZoom(cssEvenAt100: Bool) {
        guard let webView else { return }
        let parts = webView.zoomStyle.parts(of: zoom)
        webView.viewScale = parts.viewScale
        if webView.zoomStyle == .scale, cssEvenAt100 || abs(parts.cssZoom - 1) > 0.01 {
            run(PageScripts.setZoom(parts.cssZoom))
        }
        // Reader's sizes are in points whatever the zoom (`ReaderStyle.css`).
        restyleReader()
    }

    /// The page's layout for Fit to Width (`PageScripts.layoutBoxes`), measured in the client
    /// world, and the zoom it was measured at: 1 under CSS zoom (the script sets the root's zoom
    /// to 1 for it), the page's zoom under reflow zoom (`FitToWidth.zoom(for:measuredAt:)`).
    func measureLayout() async -> (layout: FitToWidth.Layout, measuredAt: Double)? {
        guard let json = await evaluateIsolated(PageScripts.layoutBoxes), let data = json.data(using: .utf8),
            let layout = try? JSONDecoder().decode(FitToWidth.Layout.self, from: data)
        else { return nil }
        return (layout, webView?.zoomStyle == .reflow ? zoom : 1)
    }

    /// The automatic fit (`FitToWidth.afterLoad`), once the page has settled, for a site with no
    /// zoom of its own. A page too wide for its zoom is fitted to the width, never below 100%;
    /// with Settings' Fit Narrow Pages on, a narrow page grows. Either is for this load only: not
    /// kept for the site, in UserDefaults or in `PrivateSession`, so every load is measured again.
    /// A zoom the owner set since the load wins.
    private func fitAfterLoad(in webView: BrowserWebView) {
        let loaded = webView.url
        let loadedZoom = zoom
        let zoomsAtLoad = ownerZooms
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak webView] in
            Task { @MainActor in
                // Under Reader the page is hidden, and measures nothing.
                guard let self, let webView, webView === self.webView, webView.url == loaded, !self.isReaderActive,
                    let measured = await self.measureLayout(),
                    let fit = FitToWidth.afterLoad(
                        measured.layout, measuredAt: measured.measuredAt, loadedAt: loadedZoom,
                        current: self.zoom,
                        siteHasZoom: self.settings.hasSiteZoom(for: self.url, isPrivate: self.isPrivate),
                        ownerZoomed: self.ownerZooms != zoomsAtLoad, fitNarrowPages: self.settings.fitNarrowPages)
                else { return }
                self.zoom = fit
                self.showZoom(cssEvenAt100: false)
            }
        }
    }

    /// Turns Dark Pages on or off for the page on screen, at once, in the browser's isolated world
    /// (`DarkPagesStyle`); a page dark by itself is left alone. The engine's own background (seen
    /// around the page, e.g. in the overscan area) follows, so a darkened page has no white edges.
    func applyDarkPages(_ on: Bool) {
        guard let webView, !isReaderActive else { return }
        Task {
            let state = await webView.evaluateIsolated(
                DarkPagesStyle.script(on: on, fallback: !BrowserWebView.filtersColors, atDocumentStart: false))
            webView.pageBackgroundColor = state == "on" ? .black : .white
        }
    }

    // MARK: Reader

    /// Asks Readability whether the document on screen has an article (`isProbablyReaderable`) and
    /// keeps the answer for the page menu. A document that changed meanwhile keeps what it had.
    @discardableResult
    func checkReaderable() async -> Bool {
        guard let webView, url != nil, failure == nil, let library = PageScripts.readerable else { return false }
        let document = documentCount
        let answer = await webView.evaluateIsolated(ReaderScript.readerable(library: library)) == "1"
        guard webView === self.webView, document == documentCount else { return isReaderable }
        if answer != isReaderable { isReaderable = answer }
        return answer
    }

    /// The reader's style sheets in its look and text size now: Automatic is Dark where Dark Pages
    /// would darken the page or the app is drawn Dark (`ReaderTheme.resolved`).
    private func readerStyle() -> (css: String, pageCSS: String, palette: ReaderPalette) {
        let look = settings.readerAppearance(isPrivate: isPrivate)
        let theme = look.theme.resolved(
            pageIsDark: settings.isDarkPages(for: url, isPrivate: isPrivate), appearance: BrowserSettings.appearance)
        let palette = theme.palette
        let accent = settings.accentTheme.color(in: theme.isDark ? .dark : .light)
        let largerText = UIFont.preferredFont(forTextStyle: .body).pointSize / TextStyleToken.body.size
        let css = ReaderStyle.css(
            palette: palette, accent: accent, textSize: look.textSize, largerText: largerText, font: look.font)
        return (css, ReaderStyle.pageCSS(palette: palette), palette)
    }

    /// Shows the page's article in Reader, over the page, which is hidden where it was. False when
    /// Readability finds no article. The page's media rests while Reader shows.
    func showReader() async -> Bool {
        guard let webView, !isReaderActive, let library = PageScripts.readability else { return isReaderActive }
        let style = readerStyle()
        let document = documentCount
        let script = ReaderScript.show(
            library: library, css: style.css, pageCSS: style.pageCSS, viewWidth: webView.bounds.width)
        guard let json = await webView.evaluateIsolated(script),
            let shown = try? JSONDecoder().decode(ReaderScript.Shown.self, from: Data(json.utf8)), shown.ok,
            webView === self.webView, document == documentCount
        else { return false }
        isReaderActive = true
        readerShowsFeed = false
        isReaderable = true
        if !suspendMedia(true, for: .reader) { pauseMedia() }
        webView.pageBackgroundColor = style.palette.background.uiColor
        if !isPrivate { Diagnostics.log(.navigation, "Reader on \(url?.host() ?? "")") }
        // Back now closes Reader, even on a tab's first page (`BackPress`).
        syncFromEngine()
        return true
    }

    // MARK: The site's feed

    /// The feed the page on screen advertises and may be fetched (`FeedDiscovery.pick`), or nil.
    func advertisedFeed() async -> FeedLink? {
        guard let webView, failure == nil, let json = await webView.evaluateIsolated(FeedDiscovery.script),
            let found = try? JSONDecoder().decode([FeedDiscovery.Found].self, from: Data(json.utf8))
        else { return nil }
        return FeedDiscovery.pick(found, page: url, httpsOnly: settings.httpsOnly)
    }

    /// Feeds come from an ephemeral session: no cookie jar, cache or credentials, so nothing of a
    /// private tab's is kept and no site's sign-in goes with it.
    private static let feedSession = URLSession(configuration: .browserEphemeral(resourceTimeout: 15))

    /// Shows `link`'s items in Reader (`FeedPage`), over the page as an article is shown. False
    /// when the feed could not be fetched or read, or the page changed meanwhile. Every address,
    /// redirects included, stays on the page's site (`FeedDiscovery.mayFetch`).
    func showFeed(_ link: FeedLink) async -> Bool {
        guard let webView, !isReaderActive else { return false }
        let document = documentCount
        let page = url
        let httpsOnly = settings.httpsOnly
        guard
            let (data, response) = try? await CappedFetch.data(
                for: URLRequest(url: link.url), session: Self.feedSession, maxBytes: FeedParser.maxBytes,
                onlyTo: { FeedDiscovery.mayFetch($0, page: page, httpsOnly: httpsOnly) }),
            (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
            let feed = FeedParser.parse(data, base: response.url ?? link.url),
            webView === self.webView, document == documentCount, !isReaderActive
        else { return false }
        let site = URLResolver.displayHost(page)
        let article = FeedPage.article(feed, site: site) {
            $0.formatted(date: .abbreviated, time: .omitted)
        }
        let style = readerStyle()
        let script = ReaderScript.showFeed(
            article, css: style.css, pageCSS: style.pageCSS, viewWidth: webView.bounds.width)
        guard let json = await webView.evaluateIsolated(script),
            let shown = try? JSONDecoder().decode(ReaderScript.Shown.self, from: Data(json.utf8)), shown.ok,
            webView === self.webView, document == documentCount
        else { return false }
        isReaderActive = true
        readerShowsFeed = true
        if !suspendMedia(true, for: .reader) { pauseMedia() }
        webView.pageBackgroundColor = style.palette.background.uiColor
        if !isPrivate {
            Diagnostics.log(.navigation, "Feed in Reader on \(url?.host() ?? ""): \(feed.items.count) items")
        }
        syncFromEngine()
        return true
    }

    /// Takes Reader away: the page shows again where it was, with its Dark Pages and its media as
    /// they were. `byViewer`: the viewer left Reader (Hide Reader, Back), so Use Reader
    /// Automatically leaves this document alone.
    func hideReader(byViewer: Bool) async {
        guard isReaderActive else { return }
        isReaderActive = false
        if byViewer { readerClosedOnPage = true }
        _ = await webView?.evaluateIsolated(ReaderScript.hide)
        suspendMedia(false, for: .reader)
        applyDarkPages(settings.isDarkPages(for: url, isPrivate: isPrivate))
        syncFromEngine()
    }

    /// Reader's look or text size changed, or the app's appearance: the reader on screen follows.
    func restyleReader() {
        guard isReaderActive, let webView else { return }
        let style = readerStyle()
        webView.pageBackgroundColor = style.palette.background.uiColor
        let script = ReaderScript.restyle(css: style.css, pageCSS: style.pageCSS, viewWidth: webView.bounds.width)
        Task { _ = await webView.evaluateIsolated(script) }
    }

    /// The page just loaded: whether it has an article, and, where the site asks (Use Reader
    /// Automatically), Reader opens by itself. Pages that build their article after the load get
    /// a second look a moment later.
    private func offerReaderAfterLoad(in webView: BrowserWebView) {
        let document = documentCount
        Task {
            var readerable = await checkReaderable()
            if !readerable {
                try? await Task.sleep(for: .seconds(1.5))
                guard webView === self.webView, document == documentCount else { return }
                readerable = await checkReaderable()
            }
            guard webView === self.webView, document == documentCount,
                ReaderOffer.opensAutomatically(
                    // The page on screen's choice: after the waits above, the tab's address may be a
                    // load this page started (docs/bugs/2026-12-04-pending-load-reaches-old-page.md).
                    siteAsks: settings.usesReaderAutomatically(for: committedPage, isPrivate: isPrivate),
                    isReaderable: readerable, isActive: isReaderActive, closedOnThisPage: readerClosedOnPage)
            else { return }
            _ = await showReader()
        }
    }

    /// The blocks Read Aloud reads, and the language the page declares, or nil when Reader does
    /// not show.
    func readerParagraphs() async -> ReaderScript.Paragraphs? {
        guard isReaderActive, let json = await webView?.evaluateIsolated(ReaderScript.paragraphs), !json.isEmpty
        else { return nil }
        return try? JSONDecoder().decode(ReaderScript.Paragraphs.self, from: Data(json.utf8))
    }

    /// Marks the block Read Aloud reads (an index into `readerParagraphs`), or none for -1.
    func markReaderParagraph(_ index: Int) {
        guard isReaderActive, let webView else { return }
        Task { _ = await webView.evaluateIsolated(ReaderScript.mark(index)) }
    }

    /// Reads the icons the page declares and lets FaviconStore fetch the site's icon if it has
    /// none yet; on a site with a favourite, also its manifest, for the favourite's large icon
    /// (`FavoriteIconStore`). Never called for a private web view.
    private func fetchSiteIcon(for url: URL) {
        Task {
            let json = await evaluate(PageScripts.declaredIcons)
            let icons = json.flatMap { try? JSONDecoder().decode([DeclaredIcon].self, from: Data($0.utf8)) } ?? []
            FaviconStore.shared.pageDidLoad(url, declaredIcon: FaviconSource.bestDeclaredIcon(icons, pageURL: url))
            if FavoriteIconStore.shared.wants(url) { await refreshFavoriteIcon(for: url, declared: icons) }
        }
    }

    /// The page was just made a favourite: read its large icon now rather than at the next visit.
    func pageBecameFavorite() {
        guard !isPrivate, let url, webView != nil, !isReaderActive, FavoriteIconStore.shared.wants(url, force: true)
        else { return }
        Task {
            let json = await evaluate(PageScripts.declaredIcons)
            let icons = json.flatMap { try? JSONDecoder().decode([DeclaredIcon].self, from: Data($0.utf8)) } ?? []
            await refreshFavoriteIcon(for: url, declared: icons)
        }
    }

    private func refreshFavoriteIcon(for url: URL, declared: [DeclaredIcon]) async {
        guard !isPrivate else { return }
        let manifest = await evaluate(PageScripts.manifestLink)
        await FavoriteIconStore.shared.refresh(
            page: url, manifest: manifest?.isEmpty == false ? manifest : nil, declared: declared)
    }

    // MARK: Video

    /// Records that the user clicked into the page.
    func noteUserClick() {
        let now = Date()
        lastPageClick = now
        popupGuard.clicked(at: now)
        lastMediaGesture = lastPageClick
        redirectGuard.userActed(at: now, on: committedPage)
    }

    /// The user sent the page Enter (Send Enter): a form it submits, and where that goes, is
    /// theirs (`RedirectGuard`).
    func noteUserNavigation() {
        redirectGuard.userActed(at: Date(), on: committedPage)
    }

    /// The main frame's video at `point` (page coordinates), or its main video without one.
    func pickVideo(at point: CGPoint?) async -> PageVideo? {
        let script = PageScripts.pickVideo(x: point.map { Double($0.x) }, y: point.map { Double($0.y) })
        guard let json = await evaluateVideo(script), !json.isEmpty else { return nil }
        do {
            return try JSONDecoder().decode(PageVideo.self, from: Data(json.utf8))
        } catch {
            Diagnostics.log(.video, "Play Video could not read the page's answer: \(error)")
            return nil
        }
    }

    /// For Play Video when the main frame has no video: the main video of a frame from another
    /// origin, asked in each frame that reported media, a playing one first. A film site's player
    /// lives in such a frame, and only its own frame can read its text tracks or hear the
    /// full-screen events.
    func pickFramedVideo() async -> (video: PageVideo, frame: WebKitFrameInfo)? {
        await pickVideo(among: mediaFrames.values.filter { !$0.isMainFrame })
    }

    /// For a page's full-screen request on a wrapper around another site's player frame
    /// (`FullScreenRequest.framePaths`): the main video of the frames at `paths` and of the frames
    /// inside them, as each reported its path (`frameTargets`), a playing one first, else the
    /// first in the order of `paths` (the largest frame first).
    func pickFramedVideo(inside paths: [String]) async -> (video: PageVideo, frame: WebKitFrameInfo)? {
        func rank(_ path: String) -> Int { paths.firstIndex { path == $0 || path.hasPrefix($0 + ".") } ?? paths.count }
        let frames = frameTargets.filter { FullScreenRequest.frame($0.key, isIn: paths) }
            .sorted { (rank($0.key), $0.key.count, $0.key) < (rank($1.key), $1.key.count, $1.key) }.map(\.value)
        return await pickVideo(among: frames)
    }

    private func pickVideo(among frames: [WebKitFrameInfo]) async -> (video: PageVideo, frame: WebKitFrameInfo)? {
        guard let webView else { return nil }
        var found: (video: PageVideo, frame: WebKitFrameInfo)?
        for frame in frames {
            guard let json = await webView.evaluateVideo(PageScripts.pickVideo(x: nil, y: nil), in: frame),
                !json.isEmpty, let video = try? JSONDecoder().decode(PageVideo.self, from: Data(json.utf8))
            else { continue }
            if !video.paused { return (video, frame) }
            if found == nil { found = (video, frame) }
        }
        return found
    }

    /// The video `id` as the page reports it now, or nil once it is gone.
    func describeVideo(id: String) async -> PageVideo? {
        guard let json = await evaluateVideo(PageScripts.describeVideo(id: id)), !json.isEmpty else { return nil }
        return try? JSONDecoder().decode(PageVideo.self, from: Data(json.utf8))
    }

    /// Pauses the page's copy of a video the native player now shows. With `like` (Full Screen Like
    /// an iPhone) the page is told its video went full screen; answers whether each of the video's
    /// text tracks shows after that, nil when the page did not say.
    func pauseVideo(_ video: PageVideo, like: Bool, in frame: WebKitFrameInfo?) async -> [Bool]? {
        let json = await webView?.evaluateVideo(PageScripts.pauseVideo(id: video.id, like: like), in: frame)
        return json.flatMap { try? JSONDecoder().decode([Bool].self, from: Data($0.utf8)) }
    }

    /// Moves the page's video to where the native player stopped, at the speed it was left at
    /// (nil leaves the page's own), and tells the page's bridge how long the player found it
    /// (`length`, `PageVideo.lengths`). With `like` the page is told its video left full screen;
    /// answers how (`PageFunctions.fullscreenEvent`).
    @discardableResult
    func restoreVideo(
        _ video: PageVideo, time: Double?, rate: Double?, length: Double?, like: Bool, in frame: WebKitFrameInfo?
    ) async -> String? {
        lastMediaGesture = Date()
        return await webView?.evaluateVideo(
            PageScripts.restoreVideo(id: video.id, time: time, rate: rate, length: length, like: like), in: frame)
    }

    /// The hand-back ladder running for this tab (`HandbackReattach`); a new hand-back or a new
    /// document ends it.
    @ObservationIgnored private var reattachTask: Task<Void, Never>?

    /// After the native player closed: checks that the page's video came back, and while it has
    /// not, loads it again a few times (`HandbackReattach`: a live stream goes to its live edge and
    /// plays when `play`; any other video shows its picture at `time`, paused). Each step waits
    /// for its time. The ladder never acts while the page's media is suspended (the menu, a panel,
    /// another tab, the player again) or once `stillWanted` says no: it stops there.
    func reattachVideo(
        _ video: PageVideo, time: Double?, live: Bool, play: Bool, in frame: WebKitFrameInfo?,
        stillWanted: @escaping () -> Bool
    ) {
        reattachTask?.cancel()
        reattachTask = Task { [weak self] in
            let start = Date()
            for (step, at) in HandbackReattach.schedule.enumerated() {
                let wait = at - Date().timeIntervalSince(start)
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled, let self, let webView = self.webView else { return }
                guard self.mediaSuspensions.isEmpty, stillWanted() else {
                    Diagnostics.log(.video, "Hand-back: stopped at step \(step); the page's media is suspended")
                    return
                }
                let script = PageScripts.reattachVideo(id: video.id, step: step, time: time, live: live, play: play)
                let report = HandbackReattach.Report(json: await webView.evaluateVideo(script, in: frame))
                guard !Task.isCancelled else { return }
                let outcome = HandbackReattach.outcome(of: report, step: step)
                if let line = HandbackReattach.logLine(for: outcome, live: report?.live ?? live) {
                    Diagnostics.log(.video, line)
                }
                guard outcome == .next else { return }
            }
        }
    }

    /// Sends a Now Playing command to the element `item` stands for, in its frame
    /// (`AppNowPlaying`). Counts as the user's media gesture, so Autoplay > Block lets it play.
    func send(_ command: PageMediaCommand, to item: PageMediaSession.Item) {
        guard let webView, let frame = mediaFrames[item.report.frame] else { return }
        lastMediaGesture = Date()
        Task { _ = await webView.evaluateVideo(command.script(id: item.report.id), in: frame) }
    }

    /// The video on screen for Left and Right to skip (C19): in page full screen (`fullScreen`) the
    /// full-screen element's video, else the in-page enlarged one. Asked in the main frame and in
    /// each frame that reported media, since a player in another origin's frame goes full screen in
    /// its own document; the largest that answers wins. Nil when no frame shows one.
    func screenVideo(fullScreen: Bool) async -> (state: MediaSeek.State, frame: WebKitFrameInfo?)? {
        guard let webView else { return nil }
        let frames: [WebKitFrameInfo?] = [nil] + mediaFrames.values.filter { !$0.isMainFrame }
        var best: (state: MediaSeek.State, frame: WebKitFrameInfo?)?
        for frame in frames {
            let json = await webView.evaluateIsolated(PageScripts.screenVideo(fullScreen: fullScreen), in: frame)
            guard let state = MediaSeek.State(json: json) else { continue }
            if best == nil || state.area > best?.state.area ?? 0 { best = (state, frame) }
        }
        return best
    }

    /// Moves the video `screenVideo` found in `frame` to `time`; false when it has gone.
    func seekScreenVideo(to time: Double, in frame: WebKitFrameInfo?) async -> Bool {
        await webView?.evaluateIsolated(PageScripts.seekScreenVideo(to: time), in: frame) == "1"
    }

    /// Plays or pauses the page's media as its media session's handler does, in the frame whose
    /// session last got a command: puts back a Play/Pause press the app saw second
    /// (`MediaDoublePress.pressReachedApp`).
    func undoMediaSessionCommand(_ command: MediaDoublePress.Command) {
        guard let webView, let token = lastSessionFrame, let frame = mediaFrames[token] else { return }
        lastMediaGesture = Date()
        let script =
            "(function(){ return window.__wbMediaUndo ? window.__wbMediaUndo('\(command.undo.rawValue)') : '0'; })();"
        Task { _ = await webView.evaluateVideo(script, in: frame) }
    }

    /// Siri or Control Center skipped or sought the page's media (C18): the media session handler
    /// `PageScripts.mediaState` sets sent where the element stands, and the element goes where a
    /// skip on the remote would take it (`MediaSeek.target`).
    private func remoteSeek(_ message: [String: Any], in frame: WebKitFrameInfo) {
        let action = message["action"] as? String ?? ""
        guard let webView, let id = message["id"] as? String,
            let command = MediaSeek.RemoteSeek(
                action: action, offset: (message["offset"] as? NSNumber)?.doubleValue,
                time: (message["time"] as? NSNumber)?.doubleValue),
            let state = MediaSeek.State(json: message["state"] as? String)
        else { return }
        guard let target = MediaSeek.target(state, for: command) else {
            Diagnostics.log(.video, "Media command \(action): the media cannot go further that way")
            return
        }
        Task { [weak self] in
            guard await webView.evaluateVideo(PageMediaCommand.seek(target).script(id: id), in: frame) == "1",
                let self
            else { return }
            Diagnostics.log(.video, "Media command \(action): now at \(MediaSeek.clock(target))")
            self.delegate?.tab(self, remoteSought: target, in: state)
        }
    }

    /// The page's share image address (`og:image`), or nil.
    func shareImageURL() async -> URL? {
        guard let text = await evaluate(PageScripts.shareImage), let url = URL(string: text),
            let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
        else { return nil }
        return url
    }

    /// The cookies this tab's data store holds, for the native player's requests.
    func storedCookies() async -> [HTTPCookie] {
        await webView?.cookies() ?? []
    }

    // MARK: Engine state

    private func resetProgress() {
        isLoading = false
        progress = 0
    }

    /// Copies the engine's state into the published properties.
    private func syncFromEngine() {
        guard let webView else { return }
        // On the start page the engine keeps its old page underneath; ignore it until the user
        // goes back to it.
        guard address != .startPage else {
            resetProgress()
            if siteColor != nil { siteColor = nil }
            return
        }
        syncTree(webView)
        takeAddress(from: webView)
        // The colour is the site's on screen: a load of another one, named already, does not borrow it.
        let isOnSite = address.url?.host() == webView.committedURL?.host()
        let color = isReaderActive || !isOnSite ? nil : webView.siteColor
        if color != siteColor { siteColor = color }
        canGoBack = webView.canGoBack || isReaderActive || navigationTree.backTarget != nil
        canGoForward = webView.canGoForward || navigationTree.forwardTarget != nil
        isLoading = webView.isLoading || documentProgress != nil
        progress =
            webView.isLoading ? max(0.08, webView.estimatedProgress) : documentProgress.map { max(0.08, $0) } ?? 0
        let before = title
        retitle { $0.said(webView.title, isOnScreen: isAddressOnScreen) }
        // The history entry was written when the load finished; a title the page sets later reaches
        // it here.
        if title != before,
            let update = HistoryTitle.update(
                oldTitle: before, newTitle: title, url: url, isPrivate: isPrivate || webView.isPrivate,
                isReaderActive: isReaderActive)
        {
            library.updateTitle(update.title, for: update.url)
        }
        delegate?.tabDidUpdate(self)
    }

    // MARK: BrowserWebViewDelegate

    func webView(
        _ webView: BrowserWebView, shouldStartLoad request: URLRequest, kind: NavigationKind,
        destination: NavigationTarget, isRedirect: Bool
    ) -> Bool {
        guard let target = request.url else { return true }
        let byBrowser =
            destination == .mainFrame && addressRule.isBrowsers(target, kind: kind, isRedirect: isRedirect)
        // Allowed Websites Only (C36): a page outside the profile's list never starts, whoever
        // asked for it (a link, a redirect, a typed address, a search, the phone's Open). First,
        // so no rule below opens it some other way. A new window's page is judged in its own tab.
        if destination == .mainFrame, case .notAllowed = settings.navigationRules.admission(of: target) {
            refuseNotAllowed(target)
            return false
        }
        // The start page covers the page, which stays under it for Back: a load the page starts
        // (a meta refresh, a redirect, the next item of a player) would take the start page away.
        // Refused; the page is where it was when the user goes back to it. A page's window has a page,
        // its opener's, before it has an address.
        if destination == .mainFrame, address == .startPage, webView.url != nil || webView.isWindow, !byBrowser {
            Diagnostics.log(.navigation, "Start page: refused a load the page under it started (\(kind))")
            return false
        }
        // YouTube's own Open App buttons (`youtube:`, `vnd.youtube:`, a YouTube `intent:`) open the
        // YouTube app, when the user pressed them; any other address of an app is cancelled below.
        if destination != .subframe, let app = YouTubeLink.appAddress(forNavigationTo: target) {
            if redirectGuard.isUserActivated(at: Date()) {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.delegate?.tab(self, opensApp: app)
                }
            } else {
                Diagnostics.log(
                    .navigation,
                    "A page asked for \(isPrivate ? "another" : "the YouTube") app without a click; nothing opened")
            }
            return false
        }
        guard NavigationPolicy.allows(target) else { return false }
        // A tab-under: right after the page opened a window, it sends this tab to another site
        // the user did not choose (`PopupGuard`). Refused like the window rule's refusals.
        if destination == .mainFrame,
            !popupGuard.allowsNavigation(to: target, from: committedPage, kind: kind, at: Date())
        {
            Diagnostics.log(
                .navigation,
                "Pop-up guard: stopped a tab-under (\(kind)) from \(DiagnosticsLog.page(committedPage, isPrivate: isPrivate)) to \(DiagnosticsLog.page(target, isPrivate: isPrivate))"
            )
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.delegate?.tabDidBlockPopup(self)
            }
            return false
        }
        // Block Automatic Redirects: a main-frame navigation to another site that the user did
        // not start stops here, on the sites where it is on (`RedirectGuard`). First, so nothing
        // below loads it some other way.
        if destination == .mainFrame {
            let verdict = redirectGuard.decide(
                to: target, from: committedPage, kind: kind, method: request.httpMethod,
                blocking: settings.blocksRedirects(for: committedPage, isPrivate: isPrivate), now: Date())
            // What WebKit called the navigation and why it went ahead, for a navigation to
            // another site; no address.
            if case .allow(let reason) = verdict, reason != .sameSite, reason != .notWeb {
                Diagnostics.log(.navigation, "Redirect check: \(kind) to another site, allowed (\(reason.rawValue))")
            }
            if case .block(let stopped) = verdict {
                stoppedRedirect = stopped
                Diagnostics.log(
                    .navigation,
                    "Stopped an automatic redirect (\(kind)) from \(DiagnosticsLog.page(committedPage, isPrivate: isPrivate)) to \(DiagnosticsLog.page(stopped, isPrivate: isPrivate))"
                )
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.delegate?.tab(self, stoppedRedirectTo: stopped)
                }
                return false
            }
        }
        // A userscript or an extension (.crx, .xpi) opens the install sheet, whether typed, sent
        // from the phone or clicked.
        // Nothing is fetched or run until the user confirms there.
        if destination != .subframe, request.httpMethod ?? "GET" == "GET",
            UserscriptAddress.isInstallable(target) || ExtensionAddress.opensInstallSheet(target)
        {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.showPageAfterIntercept()
                self.delegate?.tab(self, requestsInstallOf: target)
            }
            return false
        }
        // A link clicked before the sent page had loaded: the page that loads now is not the one sent.
        if destination == .mainFrame, kind == .linkActivated { isSentFromPhone = false }
        // A link the user clicked opens without its tracking parameters. Only clicks: a redirect
        // or a script that put them back would otherwise go round in a loop. A script can click
        // too, and WebKit calls that a click, so `cleanedClicks` ends that loop.
        if destination == .mainFrame, kind == .linkActivated, request.httpMethod ?? "GET" == "GET" {
            let cleaned = TrackingParameterRemoval.cleaned(target, isPrivate: isPrivate)
            if cleaned != target, cleanedClicks.mayClean(to: cleaned, at: Date()) {
                DispatchQueue.main.async { [weak self] in self?.load(cleaned, byBrowser: byBrowser) }
                return false
            }
        }
        // A new window: WebKit asks for a web view next, and that request becomes a tab (or is
        // blocked). This tab's address and user agent stay as they are.
        if destination == .newWindow { return true }
        let isMainFrame = destination == .mainFrame
        if isMainFrame, let scheme = target.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            // Another site's page is sharp from its first picture on. WebKit gives it a process of its
            // own as soon as this is allowed, drawn as the view says now: set with the page's answer,
            // as the zoom is, it came too late (`PagePixelsUITests`).
            if pagePixels.perPoint(of: target) == nil { webView.pixelsPerPoint = nil }
            let wanted = userAgent(for: target)
            switch SiteUserAgent.decide(
                current: webView.customUserAgent, wanted: wanted, kind: kind, httpMethod: request.httpMethod)
            {
            case .keep:
                break
            case .change:
                webView.customUserAgent = wanted
            case .changeAndRestart:
                // A link from another site into YouTube, say: send the request again with the
                // mobile agent, so the server answers with the page that plays.
                webView.customUserAgent = wanted
                DispatchQueue.main.async { [weak self, weak webView] in
                    if byBrowser { self?.addressRule.browserStarts(.address(target)) }
                    webView?.load(request)
                }
                return false
            }
        }
        if isMainFrame {
            addressRule.started(byBrowser: byBrowser, isRedirect: isRedirect)
            chosenLoad.started(
                target, byViewer: byBrowser || redirectGuard.isUserActivated(at: Date()), method: request.httpMethod,
                isRedirect: isRedirect)
        }
        if isMainFrame, let scheme = target.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            if kind.isUserNavigation { httpFallback = nil }
            // Only the browser's own load is named before it commits (`ShownAddress`): a page that
            // sends itself to a host that never answers stays named as itself.
            if byBrowser { address = addressRule.asked(for: target, committed: webView.committedURL) }
        }
        return true
    }

    func webViewDidStartLoad(_ webView: BrowserWebView) {
        lastError = nil
        failure = nil
        errorAnswer = nil
        textViewerKind = nil
        answersDASH = nil
        errorPageCheck?.cancel()
        errorPageCheck = nil
        syncFromEngine()
    }

    func webView(_ webView: BrowserWebView, willShowMainFrameAnswer response: URLResponse) {
        let status = (response as? HTTPURLResponse)?.statusCode
        errorAnswer = HTTPErrorPage(
            status: status, expectedLength: response.expectedContentLength, isMainFrame: true)
        // The next document's zoom goes on with its answer, before WebKit starts on it. Set at the
        // commit, it reached the web process after the document had begun, so a page of a site
        // zoomed otherwise than the page before it read the old width as it was parsed
        // (docs/bugs/2026-12-18-cross-site-navigation-parsed-at-old-zoom.md). Earlier, at the
        // navigation's start, the page on screen would reflow while the next one downloads. 204 and
        // 205 leave the page where it is; a load that ends before its commit puts the zoom back
        // (`didFailLoad`).
        if webView.zoomStyle == .reflow, status != 204, status != 205 {
            webView.viewScale = ZoomSteps.clamped(settings.zoom(for: response.url, isPrivate: isPrivate))
        }
        textViewerKind = TextViewer.kind(
            mimeType: response.mimeType, url: response.url, isMainFrame: true, isOn: settings.textViewer)
        answersDASH = response.url.map {
            PlaylistSniff.isDASHDocument($0, mimeType: response.mimeType, status: status)
        }
    }

    /// A JSON or plain text answer gets the viewer (`TextViewer`, docs/engine.md, JSON and text):
    /// its look as a user style sheet for this document, which a page's Content-Security-Policy
    /// cannot refuse, then its script in WebKit's client world, which shares the DOM but none of the
    /// page's JavaScript. A WebKit without the client world shows the raw text as before, since
    /// the script would otherwise run in the page's world.
    private func showTextViewer(in webView: BrowserWebView) {
        guard let kind = textViewerKind else { return }
        textViewerKind = nil
        guard WebKitRuntime.contentWorld?.defaultClientWorld != nil, let source = PageScripts.textViewer else {
            return
        }
        if let style = PageScripts.textViewerStyle {
            _ = webView.insertDocumentStyleSheet(
                PageStyleSheet(source: style, level: .user, patterns: []), baseURL: nil)
        }
        let labels = TextViewer.Labels(
            tree: String(localized: "Tree", comment: "JSON viewer: shows the answer as a folded tree"),
            pretty: String(localized: "Pretty", comment: "JSON viewer: shows the answer indented, one value a line"),
            raw: String(localized: "Raw", comment: "JSON viewer: shows the answer as the server sent it"),
            more: String(localized: "Show More", comment: "JSON viewer: draws the next 100 rows of a long list"),
            collapse: String(localized: "Collapse All", comment: "JSON viewer: folds every open row of the tree"),
            tooLarge: String(localized: "This JSON is too large to fold, so it shows as text."),
            notJSON: String(localized: "This answer says it is JSON but is not valid JSON, so it shows as text."))
        let address = webView.url
        let isPrivate = isPrivate
        Task { [weak self, weak webView] in
            guard let webView, webView.url == address else { return }
            let mode = await webView.evaluateIsolated(
                TextViewer.call(source: source, kind: kind, url: address, labels: labels))
            Diagnostics.log(
                .navigation,
                "Text viewer on \(DiagnosticsLog.page(address, isPrivate: isPrivate)): \(mode ?? "no answer")")
            // The first highlight was placed, or found nothing, before the buttons and rows existed.
            if mode == "tree", let self { self.delegate?.tabDidRedrawPage(self) }
        }
    }

    /// An error answer's page that shows nothing gets the error screen with the status
    /// (`HTTPErrorPage`); a site's own error page stays. The looks run in WebKit's client world, so
    /// the page can neither see them nor change what they read; a WebKit without it gives no
    /// answer, and the page stays as it is.
    private func checkErrorPage(in webView: BrowserWebView) {
        guard let answer = errorAnswer else { return }
        errorAnswer = nil
        guard failure == nil, !isReaderActive, let address = webView.url else { return }
        errorPageCheck = Task { [weak self, weak webView] in
            var looks = 0
            var last: HTTPErrorPage.Look?
            while true {
                switch answer.next(looksDone: looks, last: last) {
                case .leave:
                    return
                case .look(let wait):
                    try? await Task.sleep(for: wait)
                    guard !Task.isCancelled, let webView, webView.url == address else { return }
                    let found = await webView.evaluateIsolated(HTTPErrorPage.contentCheck, in: nil)
                    last = HTTPErrorPage.Look(answer: found)
                    looks += 1
                case .showScreen:
                    // The start page shown meanwhile keeps the engine's page underneath.
                    guard !Task.isCancelled, let self, self.failure == nil, self.url == address,
                        webView?.url == address
                    else { return }
                    self.failure = PageFailure(httpStatus: answer.status, address: address)
                    Diagnostics.log(
                        .navigation,
                        "Error status \(answer.status) with nothing to show on "
                            + DiagnosticsLog.page(address, isPrivate: self.isPrivate))
                    self.delegate?.tabDidUpdate(self)
                    return
                }
            }
        }
    }

    func webViewDidFinishLoad(_ webView: BrowserWebView) {
        syncFromEngine()
        retitle { $0.finished(webView.title) }
        checkErrorPage(in: webView)
        if !isReaderActive { showTextViewer(in: webView) }
        zoom = ZoomSteps.clamped(settings.zoom(for: url, isPrivate: isPrivate))
        showZoom(cssEvenAt100: false)
        if settings.isDarkPages(for: url, isPrivate: isPrivate) { applyDarkPages(true) }
        applyReading()
        if !isReaderActive, !settings.hasSiteZoom(for: url, isPrivate: isPrivate) { fitAfterLoad(in: webView) }
        restoreScroll(in: webView)
        if !isReaderActive { offerReaderAfterLoad(in: webView) }
        if !isPrivate, !webView.isPrivate, !isReaderActive, let url {
            library.recordVisit(title: title, url: url)
            if isSentFromPhone { library.recordSent(title: title, url: url) }
            isSentFromPhone = false
            fetchSiteIcon(for: url)
            // The page may have signed the user in; keep the Keychain copy current.
            CookieVault.scheduleBackup()
        }
        // Testing: `-WBPageProbe '<expression>'` logs the expression's value, evaluated in the
        // page's world `-WBPageProbeDelay` seconds after a normal tab (or, with `-WBTestPrivate`,
        // a private one) finishes loading a page (docs/testing.md).
        if !isReaderActive, let url, !isPrivate || TestMode.privateTabs, let probe = TestMode.pageProbe {
            let delay = TestMode.pageProbeDelay
            Task { [weak webView] in
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                guard let webView else { return }
                let value = await webView.evaluate(probe)
                Diagnostics.log(.navigation, "Probe on \(url.host() ?? ""): \(value ?? "no value")")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.captureSnapshot() }
    }

    func webView(_ webView: BrowserWebView, didFailLoad error: any Error) {
        // A load that took the next page's zoom with its answer and never committed: the page on
        // screen gets its own back. After a commit `zoom` is already the page's.
        if webView.zoomStyle == .reflow { webView.viewScale = zoom }
        webView.pixelsPerPoint = pagePixels.perPoint(of: webView.committedURL)
        redirectGuard.loadEnded()
        popupGuard.loadEnded()
        chosenLoad.failed()
        syncFromEngine()
        let nsError = error as NSError
        // Cancellations happen constantly (redirects, blocked trackers, user stops).
        guard !LoadError.isSilent(domain: nsError.domain, code: nsError.code) else { return }
        let failedSecurely = URLResolver.fallsBackToHTTP(errorDomain: nsError.domain, code: nsError.code)
        // HTTPS-Only: WebKit tried https for an http address and failed; nothing falls back.
        if let plain = httpsOnlyLoad ?? (settings.httpsOnly ? httpFallback : nil), failedSecurely {
            httpsOnlyLoad = nil
            httpFallback = nil
            typedInput = nil
            Diagnostics.log(
                .navigation,
                "HTTPS-Only: no https on \(DiagnosticsLog.page(plain, isPrivate: isPrivate)) (\(nsError.code))")
            delegate?.tab(self, refusesInsecure: plain)
            return
        }
        if let plain = httpFallback, failedSecurely {
            // WebKit's own upgrade must not try https again for the http address.
            httpAllowedHost = plain.host()?.lowercased()
            Diagnostics.log(
                .navigation,
                "HTTPS failed on \(DiagnosticsLog.page(plain, isPrivate: isPrivate)) (\(nsError.code)); opened over http"
            )
            let typed = typedInput
            load(plain)
            typedInput = typed
            delegate?.tab(
                self,
                showsNotice: String(
                    localized: "\(URLResolver.displayHost(plain)) has no secure connection. Opened over HTTP."))
            return
        }
        // A certificate WebKit refused: the page did not open. Before, a toast showed the system's
        // text for a few seconds over a blank tab (docs/bugs/2026-11-08-http-sign-in-errors.md).
        if let problem = CertificateProblem(errorDomain: nsError.domain, code: nsError.code) {
            let failed = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? pendingURL ?? url
            Diagnostics.log(
                .navigation,
                "Certificate check failed on \(DiagnosticsLog.page(failed, isPrivate: isPrivate)): \(nsError.code)")
            typedInput = nil
            showPageAfterIntercept()
            delegate?.tab(
                self, failedCertificateCheckOf: failed, problem: problem,
                certificate: CertificateSession.certificate(in: nsError))
            return
        }
        Diagnostics.log(
            .navigation,
            "Load failed on \(DiagnosticsLog.page(webView.url ?? url, isPrivate: isPrivate)): \(nsError.domain) \(nsError.code)"
        )
        if let typed = typedInput,
            let text = URLResolver.searchOffer(
                for: typed, engine: settings.searchEngine, errorDomain: nsError.domain, code: nsError.code),
            delegate?.tabIsShown(self) == true
        {
            typedInput = nil
            delegate?.tab(self, offersSearchFor: text)
            return
        }
        typedInput = nil
        let address = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? pendingURL ?? url
        guard PageFailure.reason(domain: nsError.domain, code: nsError.code) == .blocked else {
            failure = PageFailure(domain: nsError.domain, code: nsError.code, address: address)
            delegate?.tabDidUpdate(self)
            return
        }
        showBlockedPage(at: address)
    }

    /// A block list or My Filters stopped the main document: the error screen says which, from
    /// the lists WebKit reported for the address just before the failure, and offers Allow This
    /// Website (C25). My Filters' own line is looked up after the screen shows.
    private func showBlockedPage(at address: URL?) {
        let blocker = PageBlocker.named(
            reported: blockReports.lists(for: address), compiled: ContentBlocker.compiledLists,
            lists: BlocklistLibrary.shared.lists, extensionName: ExtensionRules.extensionName(forRuleList:))
        let blocked = PageFailure(reason: .blocked, address: address, blocker: blocker)
        failure = blocked
        // Group names only: a list's title is public, but My Filters' rule may name a site.
        let names = blocker.groups.map(\.name) + (blocker.extensions.isEmpty ? [] : ["an extension"])
        Diagnostics.log(
            .navigation,
            "Blocked the page \(DiagnosticsLog.page(address, isPrivate: isPrivate)) by "
                + (names.isEmpty ? "a list WebKit did not name" : names.joined(separator: ", ")))
        delegate?.tabDidUpdate(self)
        guard blocker.byMyFilters, let address else { return }
        Task { [weak self] in
            guard let rule = await BlocklistLibrary.shared.myFiltersRule(blocking: address) else { return }
            guard let self, self.failure == blocked else { return }
            var named = blocker
            named.myFiltersRule = rule
            self.failure = PageFailure(reason: .blocked, address: address, blocker: named)
            self.delegate?.tabDidUpdate(self)
        }
    }

    /// The hosts the video sites preset allows for this page (C26): its player's streams and the
    /// frames they came from, its large frames (a player is usually one), and blocked stream files.
    func videoHosts() async -> [String] {
        guard let page = url else { return [] }
        let script = """
            JSON.stringify([...document.querySelectorAll('iframe')].filter((frame) => {
              const box = frame.getBoundingClientRect();
              return box.width * box.height >= innerWidth * innerHeight * 0.2;
            }).map((frame) => frame.src).filter(Boolean))
            """
        let frames =
            await evaluate(script).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) }?
            .compactMap(URL.init(string:)) ?? []
        return VideoHostInference.hosts(
            page: page, streams: streams.entries, frames: frames, blocked: thirdPartyBlocked.addresses)
    }

    /// The error screen for a page Allowed Websites Only kept out. After the decision, as a
    /// refused redirect's cancellation reaches the tab first.
    private func refuseNotAllowed(_ target: URL) {
        Diagnostics.log(
            .navigation, "Allowed Websites Only: refused \(DiagnosticsLog.page(target, isPrivate: isPrivate))")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.typedInput = nil
            if self.address == .startPage { self.address = .page(at: target) }
            self.pendingURL = nil
            self.failure = PageFailure(reason: .notAllowed, address: target)
            self.delegate?.tabDidUpdate(self)
        }
    }

    /// Allow This Website on the blocked page: blocking goes off for the blocked address's site
    /// (the switch of Block Ads on This Site; in a private tab, for private tabs only), and the
    /// address loads again. Returns the site, for the browser's toast.
    func allowBlockedSite() -> String? {
        guard let failed = failure, let site = failed.siteToAllow, let address = failed.address else { return nil }
        ContentBlocker.setBlocking(false, for: address, isPrivate: isPrivate)
        resetBlockedCount()
        load(address)
        return site
    }

    // MARK: PDF documents

    func webView(_ webView: BrowserWebView, takesDocument response: URLResponse) -> Bool {
        documentDownload?.cancel()
        documentDownload = nil
        // Not for a private tab: a file's exact length finds it again.
        let size =
            isPrivate
            ? "length not kept"
            : response.expectedContentLength < 0 ? "no length" : "\(response.expectedContentLength) bytes"
        Diagnostics.log(
            .navigation,
            "PDF from \(DiagnosticsLog.page(response.url, isPrivate: isPrivate)) (\(response.mimeType ?? "no type"), "
                + "\(size)): downloading for the reader")
        return true
    }

    func webView(_ webView: BrowserWebView, downloadsDocument download: WebKitDownload, response: URLResponse) {
        guard let address = response.url else {
            download.cancel(nil)
            return
        }
        documentProgress = 0
        documentDownload = PDFDownload(
            download: download, address: address, suggestedFilename: response.suggestedFilename,
            isPrivate: isPrivate,
            onProgress: { [weak self] fraction in
                self?.documentProgress = fraction
                self?.syncFromEngine()
            },
            onFinish: { [weak self] result in self?.documentDownloaded(result) })
    }

    private func documentDownloaded(_ result: Result<DocumentFile, PDFDownload.Failure>) {
        guard let download = documentDownload else { return }
        documentDownload = nil
        documentProgress = nil
        switch result {
        case .success(let file):
            // Opens at once: PDF.js parses it in the reader's sandboxed web content process.
            document = OpenDocument(
                address: download.address, file: file, suggestedFilename: download.suggestedFilename)
        case .failure(let failure):
            Diagnostics.log(.navigation, "PDF not opened: \(failure)")
            let message =
                switch failure {
                case .tooLarge: String(localized: "This PDF is larger than 30 MB, too large to open on the TV.")
                case .notPDF: String(localized: "This file is not a PDF, and the TV cannot show it.")
                case .failed: String(localized: "The PDF could not be downloaded.")
                }
            delegate?.tab(self, showsNotice: message)
            // The navigation became a download and failed quietly: the tab shows the page the link
            // was on again, or the start page for an address typed into an empty tab. Not sooner:
            // until WebKit drops the navigation its address is still the document's.
            showPageAfterIntercept()
        }
        syncFromEngine()
        delegate?.tabDidUpdate(self)
    }

    /// The reader could not open the downloaded file (PDF.js found it damaged or locked with a
    /// password, it has too many pages, or the reader's web content process ended): the tab goes
    /// back to its page and says so. `detail` is PDF.js's own error, for the diagnostics log.
    func documentFailedToOpen(_ failure: PDFReaderViewController.Failure, detail: String) {
        Diagnostics.log(.navigation, "PDF not opened: \(failure) (\(detail))")
        closeDocument(showingPage: true)
        let message =
            switch failure {
            case .locked: String(localized: "This PDF is locked with a password, which the TV cannot open.")
            case .unreadable: String(localized: "Can't Open This PDF")
            case .tooManyPages: String(localized: "This PDF has more than 1,000 pages, too many to open on the TV.")
            }
        delegate?.tab(self, showsNotice: message)
    }

    /// Where the reader stood in each document this session: memory only, a private tab's with
    /// the private session.
    var documentPlaces: PDFPlaces {
        get { isPrivate ? PrivateSession.pdfPlaces : PDFReaderSession.places }
        set {
            if isPrivate { PrivateSession.pdfPlaces = newValue } else { PDFReaderSession.places = newValue }
        }
    }

    /// Closes the reader, or stops the download on its way; `showingPage` puts the page the link
    /// was on back in the chrome (a load that follows does that itself). The file goes once the
    /// reader on screen lets go of it too.
    func closeDocument(showingPage: Bool) {
        guard document != nil || documentDownload != nil else { return }
        discardDocument()
        if showingPage {
            showPageAfterIntercept()
            syncFromEngine()
        }
        delegate?.tabDidUpdate(self)
    }

    /// The same without telling anyone: the tab is closing.
    func discardDocument() {
        documentDownload?.cancel()
        documentDownload = nil
        documentProgress = nil
        document = nil
    }

    /// A load that did not happen (a userscript's address, which opens the install sheet): the
    /// tab shows the page it had, or the start page when it had none.
    private func showPageAfterIntercept() {
        if let page = pageInEngine {
            address = page
            suspendMedia(false, for: .startPage)
            syncFromEngine()
        } else {
            address = .startPage
            pendingURL = nil
            resetProgress()
            delegate?.tabDidUpdate(self)
        }
    }

    /// Starts the count again, as when blocking is turned off or on for the site.
    func resetBlockedCount() {
        blockedLoads.reset()
        blockedOnPage = 0
    }

    func webViewDidBlockLoad(_ webView: BrowserWebView, url: URL, list: String) {
        blockReports.record(url: url, list: list)
        if list.hasPrefix(ThirdPartyRules.identifierPrefix) { thirdPartyBlocked.record(url) }
        blockedLoads.record(url: url.absoluteString, list: list)
        blockedOnPage = blockedLoads.count
    }

    func webViewDidChangeState(_ webView: BrowserWebView) {
        syncFromEngine()
    }

    func webView(
        _ webView: BrowserWebView, runs dialog: JavaScriptDialog, fromHost host: String?,
        answer: OnceReply<JavaScriptDialog.Answer>
    ) {
        guard let delegate else {
            answer.reply(.dismissed)
            return
        }
        delegate.tab(self, runs: dialog, fromHost: host, answer: answer)
    }

    func webView(_ webView: BrowserWebView, asksSignIn prompt: HTTPSignIn.Prompt, answer: OnceReply<URLCredential?>) {
        // The host only, and not for a private tab; never the user name or password.
        Diagnostics.log(
            .navigation,
            "HTTP sign-in asked\(isPrivate ? "" : " by \(prompt.host)")\(prompt.isRetry ? " again" : "")")
        guard let delegate else { return answer.reply(nil) }
        delegate.tab(self, asksSignIn: prompt, answer: answer)
    }

    /// Visit This Website Anyway: only the certificate the user accepted for this host and port,
    /// never in a private tab or under HTTPS-Only (`CertificateExceptions.allows`).
    func webView(_ webView: BrowserWebView, acceptsServerTrust trust: SecTrust, host: String, port: Int) -> Bool {
        guard !isPrivate, !CertificateSession.exceptions.isEmpty,
            let place = CertificateExceptions.Place(scheme: "https", host: host, port: port == 0 ? nil : port),
            let fingerprint = CertificateSession.fingerprint(of: trust)
        else { return false }
        return CertificateSession.exceptions.allows(
            fingerprint, at: place, isPrivate: isPrivate, httpsOnly: settings.httpsOnly)
    }

    /// The page's process ended. The tab on screen reloads twice in a burst of endings, and at
    /// most five times in ten minutes; past that the page stays stopped until the user reloads
    /// (`CrashRecovery.Budget`). A background tab drops its web view and loads the page again
    /// when it is next shown. A page the viewer chose meanwhile goes on loading in place of the one
    /// that ended, which WebKit would bring back (`ChosenLoad`).
    func webViewContentProcessDidTerminate(_ webView: BrowserWebView, reason: Int?) {
        let isShown = delegate?.tabIsShown(self) ?? false
        // The process was the page's on screen, whatever loads.
        let ended = committedPage ?? webView.url ?? url
        let page =
            DiagnosticsLog.page(ended, isPrivate: isPrivate)
            + (reason.map { " (\(CrashRecovery.Reason.describe($0)))" } ?? "")
        // Before the reload, which draws with it from its first picture on.
        pagePixels.ended(on: committedPage, reason: reason, shownFor: delegate?.tabShownFor(self))
        webView.pixelsPerPoint = pagePixels.perPoint(of: committedPage)
        let chosen = chosenLoad.resumes(
            loading: webView.url, committed: webView.committedURL, isLoading: webView.isLoading)
        if isShown, let chosen {
            Diagnostics.log(.engine, "Web content process ended on \(page); going on to the page chosen meanwhile")
            loadAgain(chosen)
            return
        }
        let action = crashBudget.ending(isVisible: isShown, page: ended, at: Date())
        switch action {
        case .reload:
            Diagnostics.log(
                .engine,
                "Web content process ended on \(page); reloading"
                    + (webView.pixelsPerPoint == nil ? "" : ", drawn with fewer pixels"))
            rememberScroll()
            addressRule.browserStarts(.history)
            webView.reload()
        case .showStopped:
            Diagnostics.log(.engine, "Web content process ended again on \(page); stopped until the user reloads")
            webView.stopLoading()
            resetProgress()
            failure = .stopped(address: webView.url ?? url)
            delegate?.tabDidUpdate(self)
        case .suspend:
            Diagnostics.log(.engine, "Web content process ended on \(page) in a background tab; suspended")
            // Not from inside WebKit's callback: the web view goes away with it.
            DispatchQueue.main.async { [weak self, weak webView] in
                guard let self, let webView, webView === self.webView else { return }
                self.rebuildWebView()
                if let chosen { self.loadAgain(chosen) }
            }
        }
    }

    /// Starts the viewer's own load again, with what a failure of it may still try.
    private func loadAgain(_ url: URL) {
        let (fallback, typed) = (httpFallback, typedInput)
        load(url)
        httpFallback = fallback
        typedInput = typed
    }

    func webViewFullscreenDidChange(_ webView: BrowserWebView) {
        Diagnostics.log(
            .video,
            "Page full screen state \(webView.fullscreenState) on \(DiagnosticsLog.page(webView.url, isPrivate: isPrivate))"
        )
        delegate?.tabFullscreenDidChange(self)
    }

    // MARK: Userscripts

    /// The user ran a script's menu command (This Site): one tab it opens is let through, as
    /// after a click into the page.
    func noteScriptCommand() {
        popupGuard.clicked(at: Date())
    }

    /// `GM_openInTab`, under the same rule as a page's windows: one tab right after a click into
    /// the page or a script command, none from a timer or a load, and none where This Site >
    /// Pop-ups is Block. A page in the script's world can call it too (`PopupPolicy.allowsScriptTab`).
    func userscriptOpensTab(_ url: URL, active: Bool, insert: Bool, script: String) -> BrowserTab? {
        let now = Date()
        // The page on screen's choice, and the one of any site it started loading (`ShownPage`).
        guard popupGuard.scriptTab(at: now, site: popupChoice) else {
            delegate?.tab(self, showsNotice: String(localized: "Blocked a tab \(script) tried to open"))
            return nil
        }
        return delegate?.tab(self, opensScriptTab: url, active: active, insert: insert)
    }

    func userscriptClosesTab(_ other: BrowserTab) {
        delegate?.tab(self, closesScriptTab: other)
    }

    /// `GM_notification` and the like: a toast while the tab is on screen.
    func userscriptNotice(_ text: String) {
        delegate?.tab(self, showsNotice: text)
    }

    /// Asks the user whether a script may reach `host`; nil when nobody could be asked.
    func userscriptAsksToReach(_ host: String, script: String) async -> Bool? {
        guard let delegate else { return nil }
        return await withCheckedContinuation { continuation in
            delegate.tab(
                self, asksToReach: host, script: script,
                answer: OnceReply<Bool?>(fallback: nil) { continuation.resume(returning: $0) })
        }
    }

    /// This Site > Pop-ups for the page on screen, and for the load waiting to replace it: a page
    /// that started a load of a site whose Pop-ups is Allow does not borrow it while it waits
    /// (`ShownPage`, `PopupGuard.strictest`).
    private var popupChoice: SitePopups? {
        let page = shownPage
        let pages = [page.committed] + (page.loading.map { [$0] } ?? [])
        return PopupGuard.strictest(pages.map { settings.sitePreferences(for: $0, isPrivate: isPrivate).popups })
    }

    /// A page's window, honoured only right after the browser clicked into the page, and only
    /// once per click: a page cannot open windows from a timer, a load or a loop. After a click
    /// on a link, only a window to that link's own address (`PopupGuard`): a pop-under riding on
    /// a thumbnail press is refused and the link opens. This Site > Pop-ups changes that for one
    /// site: Block refuses every window, Allow takes windows without a click too, in tabs that
    /// stay in the background, so they load only when shown and a page that opens itself again
    /// cannot multiply. What the rules let through opens as `PageWindow.opening` says: a
    /// `window.open` or a form after a click gets a real window, which has `window.opener` (a
    /// form's as its `rel` says) and gets a form's POST with its body.
    func webView(
        _ webView: BrowserWebView, requestsWindowWith url: URL?, source: PageWindow.Source,
        configuration: WebKitWebViewConfiguration
    ) -> BrowserWebView? {
        let scripted = source == .script
        switch popupGuard.window(to: PageWindow.ruleAddress(url), at: Date(), site: popupChoice) {
        case .refuse(let notice, let openLink):
            if notice { delegate?.tabDidBlockPopup(self) }
            if let openLink { openClickedLink(openLink) }
        case .open(let inBackground):
            switch PageWindow.opening(
                url, source: source, inBackground: inBackground, inNewTab: settings.openPopupsInNewTab)
            {
            case .window:
                if let window = delegate?.tab(self, opensWindowWith: configuration, url: url) { return window }
                // No view could be made: a web address in a tab of its own, as before 2026-12-17.
                guard let url, !PageWindow.isBlank(url) else { return nil }
                delegate?.tab(self, requestsNewTabWith: url, inBackground: false, scripted: scripted)
            case .tab(let address, let inBackground):
                delegate?.tab(self, requestsNewTabWith: address, inBackground: inBackground, scripted: scripted)
            case .sameTab(let address):
                load(address)
            case .nothing:
                break
            }
        }
        return nil
    }

    /// The window's page called `window.close()` (`PageWindow.close` decides).
    func webViewDidClose(_ webView: BrowserWebView) {
        guard webView === self.webView else { return }
        delegate?.tabClosesWindow(self)
    }

    /// The page cancelled the clicked link's own navigation and asked for a window elsewhere,
    /// which was refused: the browser opens the link in this tab, as the user asked, unless the
    /// page already shows it (a page's own router moved there).
    private func openClickedLink(_ link: URL) {
        guard !PopupGuard.sameAddress(webView?.url, link) else { return }
        Diagnostics.log(
            .navigation, "Pop-up guard: opened the clicked link \(DiagnosticsLog.page(link, isPrivate: isPrivate))")
        load(link)
    }

    /// A client-world script's message: a media address the page loaded, kept in memory for this
    /// page only (`StreamCapture`), or the cookie banner script's (`CookieBanners`).
    func webView(
        _ webView: BrowserWebView, didReceiveClientMessage body: Any, named name: String, from frame: WebKitFrameInfo
    ) {
        switch name {
        case PageScripts.changesBridgeName:
            guard frame.isMainFrame else { return }
            delegate?.tabPageDidChange(self)
        case PageScripts.streamBridgeName:
            streams.record(
                message: body, frameHost: frame.securityOrigin.host,
                frameURL: frame.isMainFrame ? nil : frame.documentURL, at: Date())
        case CookieBanners.messageName:
            CookieBanners.handle(body, from: frame, in: webView, page: webView.url ?? url)
        case AdvancedRuleGuard.messageName:
            guard frame.isMainFrame, let report = AdvancedRuleGuard.Report(body: body) else { return }
            // The report names its document; WebKit's url may be a load the page started, with
            // the page still on screen (docs/bugs/2026-12-03-rule-guard-names-pending-site.md).
            guard shownPage.shows(report.page) else {
                Diagnostics.log(
                    .engine, "Advanced rule guard: a report from a page that is not the one on screen, dropped")
                return
            }
            askAboutOverBroadRules(report, on: report.page)
        case ClickCatchers.messageName:
            guard frame.isMainFrame, let count = ClickCatchers.defusedCount(message: body) else { return }
            Diagnostics.log(
                .engine,
                "Let Clicks Through: \(count) invisible layer\(count == 1 ? "" : "s") over the page let clicks through")
        case PageScripts.frameBridgeName:
            guard !frame.isMainFrame, let body = body as? [String: Any], let path = body["path"] as? String,
                FrameClickTarget.isPath(path)
            else { return }
            frameTargets[path] = frame
        case FrameProbe.messageName:
            guard
                let line = FrameProbe.line(
                    message: body, frameHost: frame.securityOrigin.host, isMainFrame: frame.isMainFrame)
            else { return }
            switch probeBudget.admit() {
            case .write: Diagnostics.log(.navigation, line)
            case .notice(let notice): Diagnostics.log(.navigation, notice)
            case .drop: break
            }
        case PageScripts.mediaBridgeName:
            if let message = body as? [String: Any], message["event"] as? String == "seek" {
                remoteSeek(message, in: frame)
                return
            }
            if let message = body as? [String: Any], message["event"] as? String == "session" {
                guard let frameToken = message["frame"] as? String,
                    let command = (message["action"] as? String).flatMap(MediaDoublePress.Command.init(rawValue:))
                else { return }
                // The press played the media: Autoplay > Block must let it.
                lastMediaGesture = Date()
                mediaFrames[frameToken] = frame
                lastSessionFrame = frameToken
                delegate?.tab(self, mediaSessionGot: command, pageHandler: message["pageHandler"] as? Bool ?? false)
                return
            }
            if let message = body as? [String: Any], message["event"] as? String == PageVideoSample.event {
                if let frameToken = message["frame"] as? String { sponsorSkips.take(body, frame: frameToken) }
                return
            }
            guard let report = PageMediaReport(body: body) else { return }
            sponsorSkips.follow(report, from: frame, in: webView)
            if report.event == "unload" {
                mediaFrames[report.frame] = nil
            } else {
                mediaFrames[report.frame] = frame
            }
            // This Site > Autoplay > Block: media the page started by itself is paused at once.
            if AutoplayGuard.shouldPause(
                event: report.event, isPlaying: report.isPlaying,
                allowsAutoplay: shownPage.allows {
                    settings.sitePreferences(for: $0, isPrivate: isPrivate).allowsAutoplay
                },
                lastGesture: lastMediaGesture, now: Date())
            {
                Task { _ = await webView.evaluateVideo(PageMediaCommand.pause.script(id: report.id), in: frame) }
                Diagnostics.log(
                    .video,
                    "Paused media that started by itself on \(DiagnosticsLog.page(webView.url, isPrivate: isPrivate))")
            }
            media.record(report, at: Date())
            delegate?.tabMediaDidChange(self)
        default:
            break
        }
    }

    /// This Site > JavaScript: the page's own scripts run unless its site turned them off.
    func webView(_ webView: BrowserWebView, allowsJavaScriptOn page: URL?) -> Bool {
        settings.sitePreferences(for: page, isPrivate: isPrivate).allowsJavaScript
    }

    var sendsGlobalPrivacyControl: Bool { settings.globalPrivacyControl }

    /// HTTPS first for every main-frame navigation (`HTTPSFirst`); remembers an HTTPS-Only load
    /// so its failure can offer http once.
    func webView(_ webView: BrowserWebView, httpsPolicyFor url: URL?) -> HTTPSFirst.Policy {
        let policy = HTTPSFirst.policy(for: url, httpsOnly: settings.httpsOnly, httpAllowedHost: httpAllowedHost)
        httpsOnlyLoad = policy == .errorOnFailure ? url : nil
        return policy
    }

    func webView(_ webView: BrowserWebView, sitePreferencesFor page: URL?) -> SitePreferences {
        settings.sitePreferences(for: page, isPrivate: isPrivate)
    }

    /// Counts the documents the tab has committed, so a video's owner can tell that its page has
    /// gone (`NativePlayerSession.Event.ownerNavigated`).
    @ObservationIgnored private(set) var documentCount = 0

    /// A new document: what the old one loaded no longer belongs to the tab.
    func webViewDidCommitLoad(_ webView: BrowserWebView) {
        documentCount += 1
        // The guard's question was about the document that has gone; the next one is measured anew.
        ruleQuestion = nil
        // The title was the page's that has gone, or what an opener wrote into its window. A restored
        // tab's saved title stays until its page has loaded.
        retitle { $0.committed(from: committedPage, to: webView.url, isWindow: webView.isWindow) }
        committedPage = webView.url
        addressRule.committed()
        chosenLoad.committed()
        // The new document is on screen: the tab names it from here (the page's own load was not
        // named while it waited), and the start page's suspension ends with the page it covered.
        if address != .startPage { takeAddress(from: webView) }
        askedURL = nil
        if let url { lastWebPage = url }
        suspendMedia(false, for: .startPage)
        redirectGuard.committed(webView.url)
        popupGuard.committed()
        stoppedRedirect = nil
        resetBlockedCount()
        blockReports.reset()
        thirdPartyBlocked = ThirdPartyBlockedLoads()
        // Reflow zoom went on with the document's answer (`willShowMainFrameAnswer`); a page with
        // no answer of its own (from the back-forward cache, a data: address) gets it here. CSS
        // zoom waits for the load as before. Reader belonged to the old document.
        if isReaderActive {
            isReaderActive = false
            suspendMedia(false, for: .reader)
        }
        isReaderable = false
        readerClosedOnPage = false
        if webView.zoomStyle == .reflow {
            zoom = ZoomSteps.clamped(settings.zoom(for: url, isPrivate: isPrivate))
            webView.viewScale = zoom
        }
        pagePixels.opened(webView.url)
        webView.pixelsPerPoint = pagePixels.perPoint(of: webView.url)
        pagePointer = nil
        gamepadOwner.reset()
        gamepadFrames = [:]
        lastGamepadJSON = nil
        gamepadsHooked = false
        delegate?.tabDidOpenPage(self)
        httpFallback = nil
        httpsOnlyLoad = nil
        if let allowed = httpAllowedHost, webView.url?.host()?.lowercased() != allowed { httpAllowedHost = nil }
        typedInput = nil
        // The new document got the reading script at its start (`PageAddOns`), where the WebKit
        // can give each page its own scripts; otherwise `applyReading` runs it once it has loaded.
        var injected = settings.reading(for: webView.url, isPrivate: isPrivate)
        if webView.drawsMinimumFontSize { injected.minimumFontSize = 0 }
        pageReading =
            WebKitRuntime.canReplaceUserScripts && WebKitRuntime.clientWorldScripts != nil ? injected : .standard
        pageClicksThrough =
            WebKitRuntime.canReplaceUserScripts && WebKitRuntime.clientWorldScripts != nil
            && settings.clicksThrough(for: webView.url, isPrivate: isPrivate)
        media.clear()
        mediaFrames = [:]
        sponsorSkips.clear()
        reattachTask?.cancel()
        reattachTask = nil
        prerollHold = nil
        awaitedStart = nil
        delegate?.tabMediaDidChange(self)
        streams.clear()
        // A DASH manifest opened by its address is a film with no player on its page: Play Video is
        // offered, as on the page WebKit gives an HLS address
        // (docs/bugs/2026-12-24-typed-dash-address-shows-file-names.md).
        if let page = webView.url,
            answersDASH ?? PlaylistSniff.isDASHDocument(page, mimeType: nil, status: nil)
        {
            streams.record(CapturedStream(url: page, kind: .dash, date: Date()))
        }
        answersDASH = nil
        probeBudget.reset()
        frameTargets = [:]
    }

    /// The video script's full-screen request, honoured only right after the user clicked
    /// into the page, so a script cannot take over the screen by itself. With Site's Player the
    /// page's element request is left to the page (it is full screen already, with its own
    /// controls); a video's own request opens the native player either way (`FullScreenPlayer`).
    func webView(_ webView: BrowserWebView, didReceiveVideoMessage body: Any, from frame: WebKitFrameInfo) {
        guard let json = body as? String else { return }
        if json == PageScripts.gamepadReadMessage {
            gamepadRead(in: frame)
            return
        }
        if let started = StartedVideo.of(message: json) {
            videoStarted(started, in: webView, frame: frame)
            return
        }
        // Only a video the native player shows posts these (the bridge's `native` set).
        if let video = LateSubtitles.video(message: json) {
            delegate?.tab(self, hasLateSubtitlesFor: video)
            return
        }
        // The page on screen's choice: its video asks, not a site it started loading.
        let player = settings.fullScreenPlayer(for: committedPage, isPrivate: isPrivate)
        guard player.opensNativePlayer(for: .of(message: json)) else {
            Diagnostics.log(.video, "Page full screen left to the site's player")
            return
        }
        guard NativePlayback.acceptsPageRequest(at: Date(), lastClick: lastPageClick) else { return }
        // A wrapper around another site's player frame went full screen: its video is one of
        // those frames', asked in each as Play Video asks (`pickFramedVideo`). TV Bro's e0a6bcc
        // has the same case (docs/SOURCES.md).
        if let paths = FullScreenRequest.framePaths(message: json) {
            lastPageClick = nil
            Task {
                guard let found = await pickFramedVideo(inside: paths) else {
                    Diagnostics.log(.video, "Page full screen on a frame's wrapper: no frame inside has a video")
                    return
                }
                Diagnostics.log(.video, "Page full screen on a frame's wrapper: took the video of a frame inside")
                delegate?.tab(self, requestsNativePlaybackOf: found.video, in: found.frame, trigger: .pageFullScreen)
            }
            return
        }
        guard let video = try? JSONDecoder().decode(PageVideo.self, from: Data(json.utf8)) else { return }
        lastPageClick = nil
        delegate?.tab(self, requestsNativePlaybackOf: video, in: frame, trigger: .pageFullScreen)
    }

    /// When You Start a Video: a video the viewer started (right after the browser's click, or
    /// after an ad that followed it in the same player) opens in the native player on a site that
    /// asks for it; previews, ads and a page's own starts stay in the page (`NativeOnPlay`). An ad
    /// or a short clip holds the click's window open in its frame for the film after it
    /// (`PrerollHold`). The click is used up only once the video has a source the player can
    /// open, so a `blob:` player's `play` can wait for its `playing`, by when the stream it loaded
    /// may have been captured. A video the player cannot open stays in the page, with one line
    /// saying why when the page is full screen (`VideoReason`, C22).
    private func videoStarted(_ started: StartedVideo, in webView: BrowserWebView, frame: WebKitFrameInfo) {
        let choice = settings.videoStart(for: committedPage, isPrivate: isPrivate)
        let now = Date()
        let key = PrerollHold.frameKey(isMainFrame: frame.isMainFrame, documentURL: frame.documentURL)
        let held = prerollHold?.admits(frame: key, at: now) ?? false
        // The `playing` of a video whose `play` came in time but before its length (`AwaitedStart`).
        let awaited = awaitedStart?.admits(started, frame: key, at: now, lastClick: lastPageClick) ?? false
        if let skip = NativeOnPlay.skip(
            started, choice: choice, at: now, lastClick: lastPageClick, held: held || awaited)
        {
            // The setting and the page's own starts are every play on every page: not logged.
            if skip != .setting, skip != .noClick {
                Diagnostics.log(.video, "A video that started stays in the page: \(skip.rawValue)")
            }
            if webView.fullscreenState != 0, let reason = VideoReason.staying(skip) {
                delegate?.tab(self, showsNotice: reason.text)
            }
            if skip == .waiting, let click = lastPageClick {
                awaitedStart = AwaitedStart(frame: key, id: started.id, click: click)
            }
            if skip.holdsForTheFilm {
                prerollHold = PrerollHold.after(ad: now, in: key, current: prerollHold, click: lastPageClick)
                if prerollHold != nil {
                    Diagnostics.log(.video, "Waiting for the film after it in the same player")
                }
            }
            return
        }
        let click = lastPageClick
        let serial = nativeOpenSerial
        Task {
            guard let json = await webView.evaluateVideo(PageScripts.describeVideo(id: started.id), in: frame),
                !json.isEmpty, let video = try? JSONDecoder().decode(PageVideo.self, from: Data(json.utf8))
            else { return }
            // Another start (`play`, then `playing`) or a request opened the player meanwhile.
            guard serial == nativeOpenSerial, held || (click != nil && lastPageClick == click) else { return }
            let source = StreamCapture.source(for: video, captured: streams.preferred)
            guard NativeOnPlay.opens(source) else {
                Diagnostics.log(
                    .video,
                    "A video that started stays in the page: no source the player can open. "
                        + DiagnosticsLog.streams(streams, isPrivate: isPrivate))
                // In the page's full screen the viewer sees the site's player and is told why.
                if webView.fullscreenState != 0, let reason = VideoReason.staying(source, video: video) {
                    delegate?.tab(self, showsNotice: reason.text)
                }
                return
            }
            forgetPageClick()
            let since = click.map { ", \(Int(Date().timeIntervalSince($0) * 1000)) ms after the click" } ?? ""
            Diagnostics.log(
                .video,
                "A video that started opens in the native player (\(started.event)\(held ? ", after an ad" : "")\(since))"
            )
            delegate?.tab(self, requestsNativePlaybackOf: video, in: frame, trigger: .pagePlay)
        }
    }

    /// The ad's hold on the click's window, while one waits for its film (`PrerollHold`).
    @ObservationIgnored private var prerollHold: PrerollHold?
    /// The video whose `play` waits for its `playing` past the click's window (`AwaitedStart`).
    @ObservationIgnored private var awaitedStart: AwaitedStart?
    /// Counts the times the page's click or an ad's hold opened the native player, so a start
    /// that was looking up its video meanwhile does not open a second one.
    @ObservationIgnored private var nativeOpenSerial = 0

    /// The viewer asked for the native player, or a start or a Select opened it: the click
    /// before it no longer lets the page open the player, and no ad holds the window open, so a
    /// video that starts while the browser looks for a source (`VideoActivation` plays a
    /// `preload=none` one) or after the hand-back does not open another one.
    func forgetPageClick() {
        lastPageClick = nil
        prerollHold = nil
        awaitedStart = nil
        nativeOpenSerial += 1
    }

    /// What a Select at `point` (page coordinates) lands on, when it is a video or its play
    /// control (`SelectedVideo`); nil otherwise.
    func selectedVideo(at point: CGPoint) async -> SelectedVideo? {
        guard let json = await evaluateVideo(PageScripts.selectedVideo(x: Double(point.x), y: Double(point.y))),
            !json.isEmpty
        else { return nil }
        return try? JSONDecoder().decode(SelectedVideo.self, from: Data(json.utf8))
    }

    /// Whether this page's site opens a video the viewer starts in the native player: the page on
    /// screen's, not a site it started loading.
    var opensStartedVideosNatively: Bool {
        settings.videoStart(for: committedPage, isPrivate: isPrivate) == .native
    }
}
