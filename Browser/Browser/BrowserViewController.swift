//
//  BrowserViewController.swift
//  Browser
//
//  The heart of the browser: hosts the active tab's engine, turns Siri Remote touches
//  into smart focus or a pointer, and presents the SwiftUI chrome.
//
//  Remote controls
//    • Swipe            smart focus (the default): move the highlight to the next link, button,
//                       field or player that way, or scroll where there is none; with the
//                       pointer, move it
//    • Click            click what the highlight or the pointer is on
//    • Click & hold     over a link: the link menu (`LinkActions`). Elsewhere, smart focus:
//                       switch this page to the pointer. The pointer: on a slider, map, canvas or
//                       other draggable thing grab it (Drag mode; moves drag it, a click or Menu
//                       drops it), elsewhere back to smart focus (`HeldSelect`)
//    • Play/Pause       raise the toolbar; again, the sidebar beside it; again, back to the page
//                       (`ToolbarMachine`)
//    • Hold Play/Pause  play the video under the pointer in the native player; over playing media,
//                       raise the toolbar (`PlayPauseHold`)
//    • Menu / Back      go back; on a tab's first page see `BackPress` (the opener, the toolbar)
//    • D-pad edges      move the pointer: a step per tap, gliding faster while held (Settings >
//                       Arrow Buttons > Scroll Page jumps the page instead); a keyboard's
//                       Page Up / Page Down jump a page
//

import AVKit
import BrowserCore
import BrowserStore
import Observation
import SwiftUI
import UIKit

enum InputMode {
    /// Nothing is held: the pointer, or smart focus's ring, moves and clicks.
    case normal
    /// The pointer holds what it grabbed: moves drag it, a click drops it.
    case drag
}

/// Invisible, focusable layer that receives Siri Remote touches and presses while a page is shown.
final class RemoteSurfaceView: UIView {
    /// True while the start page covers it. A covered surface that can take focus keeps it, or
    /// gets it back when a presented screen closes (UIKit restores the item focused before), and
    /// then every press goes to a view nobody can see: Home from the menu, and closing the
    /// search screen of a new tab, both left the start page with nothing highlighted that way.
    var isCovered = false
    /// True while the expanded toolbar holds focus over the page: Down, not the focus engine, takes
    /// focus back (`ToolbarMachine`), and the full-screen surface must not catch a move meant for
    /// the toolbar's next control.
    var isUnderToolbar = false

    override var canBecomeFocused: Bool { !isCovered && !isUnderToolbar }
}

/// A strip under the raised toolbar that only a downward focus move can reach: a swipe down on the
/// touch surface goes to the focus engine, which found nothing below the toolbar over a page, so
/// only the Down press, which the browser takes itself, closed it (owner, on the TV, 2026-11-15).
/// Reaching the strip closes the toolbar as Down does (`BrowserViewController.didUpdateFocus`).
final class ToolbarDownCatcher: UIView {
    var isActive = false
    override var canBecomeFocused: Bool { isActive }
}

/// A strip along the screen's leading edge, under the toolbar, while focus is in the start page's
/// shelves: Left from a shelf's first item, a press or a swipe, finds nothing else that way and
/// comes here, and the sidebar opens, as Left at a page's leading edge opens it (owner,
/// 2026-11-15; `BrowserViewController.didUpdateFocus`). A tile being carried never reaches it: its
/// host turns that Left into a step (`TileCarryHost`).
final class StartPageLeftCatcher: UIView {
    var isActive = false
    override var canBecomeFocused: Bool { isActive }
}

/// A strip just before the toolbar's leading control, on its line, while focus is in the expanded
/// toolbar and the sidebar is closed: Left again from that control, a press or a swipe, finds
/// nothing else that way and comes here, and the sidebar opens beside the toolbar, as Left at a
/// page's leading edge and from the start page's first tile open it (owner, 2026-11-15;
/// `BrowserViewController.didUpdateFocus`).
final class ToolbarLeftCatcher: UIView {
    var isActive = false
    override var canBecomeFocused: Bool { isActive }
}

final class BrowserViewController: UIViewController {
    /// Hide an Element is picking: the pointer outlines elements, Up and Down widen and narrow,
    /// a click hides, Menu stops (`ElementPicker`).
    private var isPicking = false

    /// The install sheet's controller while it is presented (`presentInstallSheet`). Anything
    /// that dismisses it (a deep link, the menu) ends it, so a stale flag cannot block the next.
    private weak var installSheet: UIViewController?
    /// The Remote Controls Guide while it is presented (`presentControlsGuide`).
    private weak var controlsGuide: UIViewController?
    /// The first launch's guide to the remote while it is presented (`showFirstLaunchGuideIfDue`).
    private weak var firstLaunchGuide: UIViewController?
    private var isShowingInstallSheet: Bool { installSheet?.presentingViewController != nil }
    /// The last install sheet's address and when it closed.
    private var lastInstallRequest: (url: URL, closed: Date)?

    let tabManager = TabManager()
    private let settings = BrowserSettings.shared
    private let library = LibraryStore.shared

    private let webContainer = UIView()
    private let surface = RemoteSurfaceView()
    private let cursor = CursorView()
    /// The reading pill: while a page loads and for 4 s after a site change (`ToolbarMachine`).
    private let pill = ReadingPillView()
    /// Tell UIKit that the toolbar and the pill float over the shown page's top edge, for the
    /// scroll edge effect (`applyScrollEdgeEffect`).
    private let toolbarEdge = UIScrollEdgeElementContainerInteraction()
    private let pillEdge = UIScrollEdgeElementContainerInteraction()
    let toast = ToastView()
    /// The toolbar, in a hosting controller over the page and not presented, so the page's media
    /// plays on under it (DESIGN.md, The toolbar). When it shows is `toolbar`.
    let toolbarModel = ToolbarModel()
    private(set) var toolbarHost: UIHostingController<ToolbarView>!
    private(set) var toolbar = ToolbarMachine(hasSidebar: true)
    /// The sidebar beside the toolbar while it is open (`BrowserViewController+Sidebar`).
    var sidebarHost: UIHostingController<SidebarView>?
    /// For one focus update: the sidebar, as it opens.
    var prefersSidebarFocus = false
    /// While a Left press opens the sidebar: the middle, on screen, of the control it came from
    /// (the toolbar's leading control, a start page tile, the PDF reader) or the height of the
    /// page's highlight or pointer. Focus lands on the row nearest to it (`SidebarEntry`); nil
    /// opens on the current tab's row.
    var sidebarEntryHeight: CGFloat?
    /// For one focus update: the row that height chose.
    weak var sidebarEntryRow: UIFocusItem?
    /// The start page tile a Left opened the sidebar from, and its tab: Back and Right from the
    /// sidebar return there, not to the first tile (focus audit, 2026-11-16).
    private weak var sidebarShelfItem: UIFocusItem?
    private weak var sidebarShelfTab: BrowserTab?
    /// For one focus update: that tile.
    private weak var shelfFocusTarget: UIFocusItem?
    /// Along the open sidebar's trailing edge, below its top row: Right from a lower row lands here
    /// and closes the sidebar (`SidebarRightCatcher`).
    let sidebarRightCatcher = SidebarRightCatcher()
    /// Along the leading edge while focus is in the start page's shelves: Left from a shelf's first
    /// item lands here and opens the sidebar (`StartPageLeftCatcher`).
    private let startPageLeftCatcher = StartPageLeftCatcher()
    /// Up from the start page's first shelf goes to the address, not to whichever control is
    /// straight above it: a strip between the toolbar and the shelves that hands focus to the
    /// toolbar, whose own default is the address. On only while focus is in the shelves, so Down
    /// from the toolbar still reaches them.
    private let shelvesToAddress = UIFocusGuide()
    /// Under the raised toolbar over a page: a swipe down lands here and closes it (`ToolbarDownCatcher`).
    private let toolbarDownCatcher = ToolbarDownCatcher()
    /// Before the toolbar's leading control: Left from it lands here and opens the sidebar
    /// (`ToolbarLeftCatcher`).
    private let toolbarLeftCatcher = ToolbarLeftCatcher()
    private var pillTimer: DispatchWorkItem?
    /// For one focus update: the start page's toolbar before its shelves (Play/Pause there).
    private var prefersToolbarFocus = false
    /// Another tab came up, maybe under a screen (All Tabs' Close All, say): once nothing is over
    /// it, a new tab's start page gets focus on its first shelf (DESIGN.md, Focus), not the
    /// toolbar control the screen was opened from, which UIKit puts focus back on
    /// (`focusShownTabIfLeftInToolbar`).
    private var focusShownTabAfterScreen = false
    private var isCheckingLeftFocus = false
    /// What the pill last saw of the shown tab, to tell a new site and a load's start and end.
    private var pillSite: String?
    private var pillSawLoading = false
    /// The shown tab's load, for the pill's "Still loading" note (`StalledLoad`), the tab it is
    /// about, and the look again when the note comes due.
    private var stalledLoad = StalledLoad()
    private var stalledLoadTab: UUID?
    private var stalledLoadCheck: DispatchWorkItem?
    /// Smart focus: the arrow press or the swipe began with the page at its top, so an Up that
    /// finds nothing above raises the toolbar; one that scrolled first does not (fresh Up only).
    private var linkUpMayRaiseToolbar = false
    /// The same for Left: the press or swipe began with the page at its leading edge, so a Left that
    /// finds nothing that way opens the sidebar (DESIGN.md, The sidebar).
    private var linkLeftMayOpenSidebar = false
    /// What covers the page: the start page of a tab with no page, or the error screen of a page
    /// that could not load or stopped working (`syncContent`).
    private enum Cover: Equatable {
        case startPage
        case loadFailure(PageFailure, isPrivate: Bool)
        /// The PDF reader over the page its link was on (`BrowserTab.document`).
        case document(UUID)
    }
    private var coverHost: UIViewController?
    private var cover: Cover?

    private(set) var mode: InputMode = .normal
    /// Watches the selected tab's chrome state; replaced whenever another tab is shown.
    private var tabObservation: Task<Void, Never>?
    private weak var observedTab: BrowserTab?
    private var lastShownError: String?
    /// The native video session, kept while it plays full screen or in Picture in Picture.
    private(set) var nativePlayer: NativeVideoPlayer?
    /// Whether the native player's tab is private. Kept apart from the tab: the tab may close
    /// while Picture in Picture plays on.
    private var isNativePlayerPrivate = false
    /// The tab whose page the native player's video came from, and the document it showed then
    /// (`BrowserTab.documentCount`): closing it, or another document in it, may end the session or
    /// its hand-back (`NativePlayerSession`).
    private weak var nativePlayerTab: BrowserTab?
    /// Adds the page's subtitles that reach the shown video after the player opened
    /// (`LateSubtitles`); set while a player is open.
    private var nativePlayerLateSubtitles: ((PageVideo) -> Void)?
    private var nativePlayerDocument = 0
    /// The native player asked its page for a fresh address and the page reloads for it
    /// (`freshStream`): the new document is the player's own, its media stays paused under it.
    private var nativePlayerRefreshesPage = false
    /// Looks for tabs nobody has looked at for a while and frees their engines (`IdleTabs`).
    private var idleTabTimer: Timer?
    /// The tab whose page shows a video enlarged to fill the screen (a `blob:` source the native
    /// player cannot open). Back puts it back.
    private weak var inPageVideoTab: BrowserTab?
    /// The shown tab's audio and video, as the system sees them (screen saver, Now Playing).
    private let mediaCenter = PageMediaCenter()
    /// A Continue Watching video whose page is loading: once it has loaded, its video plays.
    private weak var resumeTab: BrowserTab?
    /// Whether that page has started loading yet.
    private var resumeTabStartedLoading = false
    /// A black window over every window of the scene while the app is inactive with private
    /// content on screen (`PrivacyCover`).
    private var privacyCover: UIWindow?
    /// False until the launch has put back the backed-up cookies; no page loads before that,
    /// so the first request of a restored tab already carries its login.
    private var isEngineReady = false
    /// The panel or menu last presented over the page (`presentPanel`, `presentSearch`): while it
    /// is on screen the page's media is suspended, and it plays on when it closes.
    private weak var coveringScreen: UIViewController?
    /// A Select on a DASH video waits for the page (`openDASHThePageCannotPlay`).
    private var isWaitingForDASH = false
    /// "Who's browsing?", over the page or over the locked profile.
    private weak var profilePicker: UIViewController?
    /// The picker is up, or a profile's PIN pad: whoever is at the TV is choosing whose pages come
    /// next. What a phone or a link asks for meanwhile neither closes that screen nor opens in the
    /// profile being left (docs/bugs/2026-12-24-phone-open-closes-the-profile-picker.md).
    var isChoosingProfile: Bool {
        profilePicker?.presentingViewController != nil || PinPadModel.active?.purpose == .unlock
    }
    /// Whether the covering screen is on screen, as last seen.
    private var isCoveringScreenShown = false
    /// The tab whose media the covering screen suspended.
    private weak var coveredTab: BrowserTab?
    /// The newest Now Playing update, so an older answer from WebKit is dropped.
    private var mediaUpdate = 0
    /// Set as the profile is being left (`silenceForLeave`): page full screen is no longer followed.
    private(set) var isLeavingProfile = false
    /// True while an element of the page is full screen in WebKit's own window and the browser's
    /// window sits over it, clear, so the pointer, the remote and the toolbar keep working.
    private var isOverPageFullscreen = false
    /// The tab whose page's full-screen element shows a video, so Left and Right skip it (C19).
    /// Asked of the page when full screen changes and when its media reports a video during it.
    private weak var fullScreenVideoTab: BrowserTab?
    private var fullScreenVideoCheck: Task<Void, Never>?
    /// Seconds Left and Right asked to skip that are not applied yet: clicks quicker than the page
    /// answers add up, and each is applied from where the one before left the video.
    private var pendingVideoSkip: Double = 0
    private var isSkippingVideo = false
    /// A held Left or Right over the full-screen video, which skips again every half second until
    /// it is released or the video cannot go further (`MediaSeek.HeldSkip`, owner 2026-11-16).
    private var heldVideoSkip: (press: UIPress, rule: MediaSeek.HeldSkip)?

    // Touch & motion state
    private var lastTouchPoint: CGPoint?
    private var lastTouchTimestamp: TimeInterval = 0
    private var isTouching = false
    /// The touch surface's pointer curve: precision zone, soft boost, dead zone at touch-down.
    private var touchPointer = TouchPointer()
    private var displayLink: CADisplayLink?
    /// The phone's pushes against a screen edge (Scroll at Screen Edges).
    private var phoneEdgePush = EdgePush()
    /// When the page rests after a scroll (`settleFixedElements`).
    private var scrollSettle = ScrollSettle()
    /// When the app came to the front, nil while it is away (`tabShownFor`).
    private var inFrontSince: CFTimeInterval? =
        UIApplication.shared.applicationState == .active ? CACurrentMediaTime() : nil
    /// Every `observe` running, cancelled when the browser leaves its profile.
    private var observations: [Task<Void, Never>] = []
    /// The app's notifications this browser follows, removed when it leaves its profile: an old
    /// browser that something still holds after a switch must not save its emptied tab list over
    /// its profile's when the app goes to the background.
    private var notificationObservers: [NotificationObservation] = []
    private var hoverNeedsCheck = false
    private var lastHoverCheck: CFTimeInterval = 0
    /// The focus guard in `tick`: when it last looked, and how long focus has been lost.
    private var lastFocusCheck: CFTimeInterval = 0
    private var focusGuard = FocusGuard()
    /// The hover query waiting for the page; a new one starts only after it answers.
    private var hoverTask: Task<Void, Never>?
    /// Hover: when WebKit is told where the pointer is (`HoverPacer`), and the tab it was told.
    private var hoverPacer = HoverPacer()
    private weak var hoverTab: BrowserTab?
    /// When the user last moved the pointer, and whether Snap to Links has looked since.
    private var lastPointerMove: CFTimeInterval = 0
    private var lastPointerHeading = CGVector.zero
    private var hasLookedForSnap = true
    private var snapTask: Task<Void, Never>?
    private var consumedPresses = Set<UIPress.PressType>()
    /// Tells the second click of a double click, for `detail` and `dblclick`.
    private var clickCounter = ClickCounter()
    /// Holds the pointer still from a Select press until its click is sent (`PointerFreeze`).
    private var pointerFreeze = PointerFreeze()
    /// Keyboard mode (C7): the arrow held down while it sends its key, and its repeat.
    private var heldKey: (press: UIPress, rule: KeyRepeat)?
    /// Hide Pointer When Idle (C3): when the pointer fades, and whether it has.
    private var pointerIdle = PointerIdle(
        now: CACurrentMediaTime(), wait: TestMode.pointerIdleSeconds ?? PointerIdle.delay)
    /// The page menu's Magnifier (C6): the lens beside the pointer, and the tab it was turned on
    /// in, nil while it is off. It shows only over that tab's page with the pointer.
    private let magnifier = MagnifierView()
    private weak var magnifierTab: BrowserTab?
    /// The lens is taken again when the pointer moves, and at least every `magnifierRefresh`
    /// seconds for what moves on the page under a still pointer.
    private var magnifierNeedsRefresh = false
    private var lastMagnifierRefresh: CFTimeInterval = 0
    private static let magnifierRefresh: CFTimeInterval = 0.1
    private var isClickInFlight = false
    /// Arrow buttons held down while they move the pointer, when the hold began, and how far
    /// the pointer has gone since (`PointerKeys`).
    /// One entry per press, so a lost release can be found (`HeldPresses`, `releaseLostArrows`).
    private var heldArrows = HeldPresses<UIPress, UIPress.PressType>()
    /// A paired game controller (C2, C46): its input, what it does on a page, and the presses tvOS
    /// makes of it that the browser drops.
    private let gamepad = GamepadInput(script: TestMode.gamepadScript)
    private var gamepadDriver = GamepadDriver()
    private var gamepadPresses = GamepadPresses()
    /// When the left stick last moved the pointer: it pushes against an edge as a held arrow does.
    private var lastStickMove: CFTimeInterval = 0
    private var arrowHoldStart: CFTimeInterval = 0
    private var arrowTravelled: Double = 0
    /// Takes back and holds off the touch moves of a thumb that brushes the surface while it
    /// presses the clickpad's edges (`ArrowTouchGuard`).
    private var arrowTouchGuard = ArrowTouchGuard()
    /// Play/Pause pressed twice while page media plays (`MediaDoublePress`), and the tab whose media
    /// session got the last press.
    private var mediaDoublePress = MediaDoublePress()
    private weak var mediaSessionTab: BrowserTab?
    /// Read Aloud in Reader (`ReadAloudPlayer`), and what Play/Pause does while it is on
    /// (`ReadAloudPress`).
    private let readAloud = ReadAloudPlayer()
    private var readAloudPress = ReadAloudPress()

    /// Select's tap; it waits only for the hold (`selectHold`) to be ruled out.
    private lazy var selectTap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleSelectTap))
        tap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        tap.allowedTouchTypes = []
        tap.require(toFail: selectHold)
        return tap
    }()

    /// The tab that holds the grab in Drag mode, and its address when the grab began.
    private weak var grabTab: BrowserTab?
    private var grabURL: URL?
    /// A drag move waits for the one before it; the newest position goes next.
    private var isDragStepInFlight = false
    private var hasPendingDragStep = false

    /// Scrolling what is under the anchor (`PageScroll.swift` in BrowserCore): the last lookup of
    /// what scrolls there (for which tab, page and point); and the scroll waiting for the page,
    /// which goes in one step at a time like a drag.
    private var scrollLookup: (tab: BrowserTab, url: URL?, point: CGPoint, holder: BrowserTab.ScrollHolder)?
    private var scrollLookupStarted: CFTimeInterval?
    private var isScrollLookupStale = false
    private var pendingAnchoredScroll = CGPoint.zero
    /// An arrow's jump waiting for the lookup of what scrolls under the anchor.
    private var pendingJump: (share: CGPoint, page: CGSize)?
    private var pendingAnchoredAnimated = false
    private var scrollStepStarted: CFTimeInterval?

    /// Smart focus (Pointer Mode: Smart Focus, `LinkNavigation`): the ring around the element the arrows
    /// moved to, which element that is (with its tab and page), and a number that changes with
    /// each move, so a late answer about an older ring is dropped.
    private let linkRing = LinkRingView()
    /// Find on Page's ring on the current match, drawn over the page like smart focus's, and the
    /// find bar that is open over a page, nil while none is. The page sees neither
    /// (docs/bugs/2026-11-16-find-on-page-shows-query.md).
    private let findRing = LinkRingView()
    private var openFind: PageFindBar?
    private var linkFocus: (tab: BrowserTab, url: URL?, candidate: BrowserTab.LinkCandidate)?
    private var linkFocusSerial = 0
    /// Text in Pictures (`VisionText`): the last reading of the page's drawn labels, in memory
    /// only, and the label the ring is on when no element holds it (`linkFocus` is nil then).
    private var visionReading: VisionText.Reading?
    private var visionFocus: (tab: BrowserTab, url: URL?, line: VisionText.Line)?
    /// A move is reading the screen (about a second): Select waits for the highlight it brings
    /// rather than clicking the one the arrow is leaving.
    private var isReadingPictures = false
    /// One move asks the page at a time; presses that come meanwhile wait here, two at most.
    private var isLinkMoveInFlight = false
    private var pendingLinkMoves: [LinkDirection?] = []
    /// Where WebKit's mouse is in smart focus (`LinkHover`): the ring does not hover its element as
    /// it moves; Select puts the mouse on it (`selectStopsAtHover`).
    private enum LinkHoverState {
        case none
        /// On the ring's element, which opened nothing, until the ring moves (`linkFocusSerial`).
        case element(serial: Int)
        /// Select's hover opened targets in `owner`'s frame: the mouse follows the ring on the
        /// trigger and among them (`followLinkHover`).
        case menu(tab: BrowserTab, url: URL?, owner: BrowserTab.LinkOwner)
    }
    private var linkHover = LinkHoverState.none
    /// The ring the page moved after a click (`followSelect`), by its serial, and when: Select
    /// waits `LinkNavigation.movedRingSettle` before it acts on it.
    private var ringMovedByPage: (serial: Int, at: CFTimeInterval)?
    /// The targets the ring's element held when the ring moved onto it (`LinkNavigation.contained`),
    /// in page coordinates: after Select, new ones are controls it showed (`followSelect`).
    private var linkFocusHeld: [CGRect] = []
    /// A page opened or another tab came up: once it has loaded, smart focus puts the highlight
    /// on its first element on screen (`syncContent`).
    private var needsFirstHighlight = false
    /// Swipes on the touch surface in smart focus, counted into moves.
    private var linkSwipe = LinkSwipe()
    /// The arrow held in smart focus: past `linkRepeatDelay` it moves the ring again every
    /// `linkRepeatInterval`, so a long list does not need a press per row.
    private var heldLinkArrow: (press: UIPress, direction: LinkDirection, since: CFTimeInterval, last: CFTimeInterval)?
    private let linkRepeatDelay: CFTimeInterval = 0.45
    private let linkRepeatInterval: CFTimeInterval = 0.16

    /// Select is down in a hold that looks for a link; the link menu waits for its release
    /// (`handleSelectHold`).
    private var isSelectHeldDown = false
    private var linkMenuAfterRelease: (() -> Void)?
    /// With the pointer, a held Select over a link: where the pointer was when the hold began, and
    /// the menu it opens. A move past `LinkActions.grabDistance` before Select is let go grabs
    /// instead (`grabIfHeldLinkMoved`).
    private var heldLink: (start: CGPoint, hold: HeldSelect, open: () -> Void)?

    private lazy var selectHold: UILongPressGestureRecognizer = {
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handleSelectHold(_:)))
        hold.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        hold.allowedTouchTypes = []
        hold.minimumPressDuration = 0.55
        return hold
    }()

    /// Play/Pause's tap; it waits for the hold (`playPauseHold`) to fail, and measures its press
    /// (`handlePlayPauseTap`).
    private lazy var playPauseTap: TimedPressTap = {
        let tap = TimedPressTap(target: self, action: #selector(handlePlayPauseTap))
        tap.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
        tap.allowedTouchTypes = []
        return tap
    }()

    private lazy var playPauseHold: UILongPressGestureRecognizer = {
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handlePlayPauseHold(_:)))
        hold.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
        hold.allowedTouchTypes = []
        hold.minimumPressDuration = PlayPauseHold.minimumPressDuration
        return hold
    }()

    var currentTab: BrowserTab? { tabManager.selectedTab }
    /// A native screen covers the page, so the pointer, the page's presses and the page commands rest.
    var isPageCovered: Bool { cover != nil }
    /// The start page is the one that covers it.
    var isStartPageVisible: Bool { cover == .startPage }
    /// The pointer's tip in window points while it shows (agent access, `AgentInspector`).
    var pointerTip: CGPoint? { cursor.isHidden ? nil : view.convert(cursor.hotspot, to: nil) }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        // The backdrop under the page until it paints: `neutral`, near black in Dark as before, and in
        // Light a pale grey rather than a black flash before a white page.
        view.backgroundColor = Theme.uiColor(.neutral)

        webContainer.frame = view.bounds
        webContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webContainer.backgroundColor = Theme.uiColor(.neutral)
        view.addSubview(webContainer)

        surface.frame = view.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surface.backgroundColor = .clear
        // The surface holds focus while a page shows, so VoiceOver reads it: the page and mode
        // from the status capsule, and how the remote drives the pointer.
        surface.isAccessibilityElement = true
        surface.accessibilityIdentifier = "browser.surface"
        view.addSubview(surface)
        // Over the page, under the status capsule, the toasts and the start page.
        view.addSubview(linkRing)
        findRing.accessibilityIdentifier = "find.match"
        view.addSubview(findRing)
        view.addSubview(magnifier)

        pill.translatesAutoresizingMaskIntoConstraints = false
        pill.alpha = 0
        view.addSubview(pill)

        // Over the page, the start page and the pill; under the toasts and the pointer.
        let host = UIHostingController(
            rootView: ToolbarView(
                model: toolbarModel,
                onPress: { [weak self] control in self?.toolbarPressed(control) },
                onAction: { [weak self] action in self?.run(action) },
                onCloseOtherTabs: { [weak self] in self?.closeOtherTabs() }))
        host.view.backgroundColor = .clear
        host.view.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: ToolbarGeometry.hostHeight)
        host.view.autoresizingMask = [.flexibleWidth]
        host.view.isHidden = true
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        toolbarHost = host
        if TestMode.scrollEdgeEffect {
            toolbarEdge.edge = .top
            pillEdge.edge = .top
            host.view.addInteraction(toolbarEdge)
            pill.addInteraction(pillEdge)
        }

        // Under the toolbar, as wide as the capsule (placed in `placeToolbarDownCatcher`): whatever
        // control a swipe down starts from, the strip lies straight below it.
        toolbarDownCatcher.isAccessibilityElement = false
        view.addSubview(toolbarDownCatcher)
        // Before the capsule, on its line (placed with the strip under it).
        toolbarLeftCatcher.isAccessibilityElement = false
        view.addSubview(toolbarLeftCatcher)
        sidebarRightCatcher.isAccessibilityElement = false
        view.addSubview(sidebarRightCatcher)
        // Left of the shelves' 80 pt safe area, from the toolbar's foot to the screen's.
        startPageLeftCatcher.isAccessibilityElement = false
        startPageLeftCatcher.frame = CGRect(
            x: 0, y: self.toolbarFoot, width: 2, height: view.bounds.height - self.toolbarFoot)
        startPageLeftCatcher.autoresizingMask = [.flexibleHeight]
        view.addSubview(startPageLeftCatcher)

        view.addLayoutGuide(shelvesToAddress)
        let toolbarFoot = ToolbarGeometry.top + ToolbarGeometry.height
        NSLayoutConstraint.activate([
            shelvesToAddress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            shelvesToAddress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            shelvesToAddress.topAnchor.constraint(equalTo: view.topAnchor, constant: toolbarFoot),
            shelvesToAddress.heightAnchor.constraint(equalToConstant: SpacingToken.md.value),
        ])
        shelvesToAddress.preferredFocusEnvironments = [host.view]
        shelvesToAddress.isEnabled = false

        toast.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toast)

        cursor.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        view.addSubview(cursor)

        NSLayoutConstraint.activate([
            // Inside the safe area's 60 points at the top (DESIGN.md, Layout).
            pill.topAnchor.constraint(equalTo: view.topAnchor, constant: CGFloat(SpacingToken.safeTop.value)),
            pill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pill.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.7),
            toast.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -110),
        ])

        surface.addGestureRecognizer(selectTap)
        surface.addGestureRecognizer(selectHold)
        // Hide What's Playing from Other Devices, the profile's own choice or its PIN's default:
        // every live page loses or gets back its Media Session API at once.
        observe(
            { [settings] in settings.hidesNowPlaying }, skipFirst: true,
            onChange: { [weak self] hides in
                for tab in self?.tabManager.tabs ?? [] where !tab.isPrivate { tab.webView?.setHidesNowPlaying(hides) }
            })
        selectHold.isEnabled = !isPageCovered
        applySmartFocus()
        playPauseTap.require(toFail: playPauseHold)
        view.addGestureRecognizer(playPauseTap)
        view.addGestureRecognizer(playPauseHold)

        tabManager.tabDelegate = self
        tabManager.onClose = { [weak self] tab in
            guard let self else { return }
            if tab === self.readAloud.tab { self.readAloud.stop() }
            guard tab === self.nativePlayerTab else { return }
            self.nativePlayer?.handle(.ownerTabClosed)
        }
        tabManager.nativePlayerTab = { [weak self] in
            guard let self, self.nativePlayer != nil else { return nil }
            return self.nativePlayerTab
        }
        readAloud.onChange = { [weak self] in self?.refreshMenu() }
        observe(
            { [tabManager] in tabManager.selectedID },
            onChange: { [weak self] _ in self?.displaySelectedTab() })
        observe(
            { [settings] in settings.userAgentMode }, skipFirst: true,
            onChange: { [weak self] mode in
                guard let self else { return }
                for tab in self.tabManager.tabs { tab.refreshUserAgent() }
                self.toast.show(String(localized: "Requesting \(mode.localizedShortName) sites"))
            })
        observe(
            { [settings] in settings.accentTheme },
            onChange: { [weak self] theme in
                self?.pill.accentColor = theme.uiColor
                self?.cursor.grabIconColor = theme.labelUIColor
                self?.cursor.accentColor = theme.uiColor
                self?.linkRing.accentColor = theme.uiColor
                self?.findRing.accentColor = theme.uiColor
                self?.magnifier.accentColor = theme.uiColor
                // The paragraph Read Aloud marks is washed in the accent.
                for tab in self?.tabManager.tabs ?? [] { tab.restyleReader() }
            })
        observe(
            { [settings] in settings.pointerMode }, skipFirst: true,
            onChange: { [weak self] _ in self?.applySmartFocus() })
        observe(
            { [settings] in settings.pageMargins }, skipFirst: true,
            onChange: { [weak self] margins in
                for tab in self?.tabManager.tabs ?? [] { tab.webView?.fillsScreen = margins == .fullScreen }
            })
        observe(
            { [settings] in settings.darkPages }, skipFirst: true,
            onChange: { [weak self] _ in
                guard let self else { return }
                // A site with Dark Pages of its own in This Site keeps it.
                for tab in self.tabManager.tabs {
                    tab.applyDarkPages(self.settings.isDarkPages(for: tab.url, isPrivate: tab.isPrivate))
                }
            })
        // Dark Pages' Automatic follows the app's appearance, at once and without a reload.
        BrowserSettings.appearance = traitCollection.designAppearance
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: BrowserViewController, _) in
            controller.appearanceChanged()
        }
        notificationObservers += [
            NotificationObservation(UIApplication.didEnterBackgroundNotification) { [weak self] _ in
                MainActor.assumeIsolated { self?.applicationDidEnterBackground() }
            },
            NotificationObservation(UIApplication.willTerminateNotification) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.clearHistoryIfLeaving()
                    BrowserStore.shared.flush()
                }
            },
            NotificationObservation(UIApplication.didBecomeActiveNotification) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.inFrontSince = CACurrentMediaTime()
                    self?.restoreFocusIfLost()
                    self?.updateMedia()
                }
            },
            NotificationObservation(UserDefaults.sizeLimitExceededNotification) { [weak self] _ in
                MainActor.assumeIsolated { self?.defaultsPassedSizeLimit() }
            },
            // A keep suite refused a write (docs/storage.md, The keep suite): what changed was undone
            // where it changed; the TV says so.
            NotificationObservation(KeepDefaults.writeRefused) { [weak self] note in
                let key = note.userInfo?["key"] as? String ?? ""
                let reason = note.userInfo?["reason"] as? String ?? ""
                MainActor.assumeIsolated { self?.keepWriteRefused(key: key, reason: reason) }
            },
            // The pointer means nothing to someone who cannot see it: VoiceOver gets smart focus.
            NotificationObservation(UIAccessibility.voiceOverStatusDidChangeNotification) { [weak self] _ in
                MainActor.assumeIsolated { self?.applySmartFocus() }
            },
        ]

        tabManager.restoreSession()
        idleTabTimer = Timer.scheduledTimer(
            withTimeInterval: IdleTabs.checkInterval(limit: TabManager.idleLimit), repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.freeIdleTabs() }
        }
        Task {
            await CookieVault.restoreMissingCookies()
            // After a switch, the last profile's GPU process ends and its shader cache goes first
            // (`WebKitProcesses`): a page made sooner could time what that profile compiled. The
            // wait began with the leave, so it runs beside the cookie restore; at most 5 s.
            await WebKitProcesses.ended()
            isEngineReady = true
            syncContent()
        }

        PhoneRemote.shared.attach(to: self)

        gamepad.inUseChanged = { [weak self] inUse in if !inUse { self?.currentTab?.sendGamepadGone() } }

        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !BrowserWebView.isEngineAvailable {
            presentEngineUnavailableAlert()
        } else if !TVQuestions.shared.ask(in: self) {
            // Code waiting for the TV's yes comes first (restored add-ons, trusted rules); the
            // guide to the remote, if due, waits for the next launch.
            showFirstLaunchGuideIfDue()
        }
    }

    /// The first launch's guide to the remote (C58), once per install: the device's
    /// `remoteGuide.shown` (`FirstLaunchGuide`). Marked when it shows, so closing it any way, or
    /// leaving the app with it open, is the one time. Not under the profile lock, and never in a
    /// test launch (`TestMode.noRemoteGuide`).
    private func showFirstLaunchGuideIfDue() {
        let device = ProfileStorage.device
        guard
            FirstLaunchGuide.isDue(
                shown: device.bool(forKey: FirstLaunchGuide.shownKey), skippedForTests: TestMode.noRemoteGuide,
                isCovered: presentedViewController != nil, isLocked: ProfileLockState.isLocked)
        else { return }
        device.set(true, forKey: FirstLaunchGuide.shownKey)
        PressLog.note("First launch: the guide to the remote")
        firstLaunchGuide = presentPanel(
            FirstLaunchGuideView(
                dismiss: { [weak self] in self?.dismiss(animated: true) },
                onPlayPause: { [weak self] in self?.handlePlayPause() }))
    }

    /// Every dismissal that takes the native player off screen ends its session, whoever asked:
    /// AVKit reports only its own (`NativeVideoPlayer.finishIfClosed`). A question from the rule
    /// guard that waited behind the screen is asked once it has gone (`askRuleQuestionIfDue`).
    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        guard let player = nativePlayer else {
            super.dismiss(animated: flag) { [weak self] in
                completion?()
                self?.scheduleRuleQuestion()
            }
            return
        }
        super.dismiss(animated: flag) { [weak self] in
            player.finishIfClosed()
            completion?()
            self?.scheduleRuleQuestion()
        }
    }

    /// Frees idle tabs' engines; the native player's tab keeps its own while the player is open,
    /// full screen or in Picture in Picture (`TabManager.nativePlayerTab`).
    private func freeIdleTabs() {
        tabManager.freeIdleTabs()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        Diagnostics.log(
            .memory,
            "Memory warning with \(tabManager.tabs.count) tabs at \(ContentBlocker.memoryFootprint()) MB; "
                + "background tabs suspended, thumbnails dropped")
        // Tabs have no limit, and each thumbnail is a bitmap of 1 to 4 MB (640 points wide), so
        // with many tabs they add up. The tab overview shows the site icon until the tab is left again.
        for tab in tabManager.tabs where tab !== currentTab {
            tab.suspend()
            tab.snapshot = nil
        }
        URLCache.shared.removeAllCachedResponses()
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        // The strip to the address only while focus is on the start page's shelves.
        let inShelves =
            isStartPageVisible
            && (context.nextFocusedItem.map { item in
                coverHost.map { Self.environment(item, isInside: $0.view) } ?? false
            }
                ?? false)
        if shelvesToAddress.isEnabled != inShelves { shelvesToAddress.isEnabled = inShelves }
        // While the page scrolls back to its top, the first shelf's tile can be beside the strip, and Up
        // takes the control straight above it: on to the address from there too.
        if isStartPageVisible, context.focusHeading.contains(.up), let from = context.previouslyFocusedItem,
            let to = context.nextFocusedItem, let shelves = coverHost?.view,
            Self.environment(from, isInside: shelves), Self.environment(to, isInside: toolbarHost.view)
        {
            toolbarModel.focusRequest += 1
        }
        startPageLeftCatcher.isActive = inShelves && toolbar.state == .expanded && presentedViewController == nil
        // Left from a shelf's first item reached the strip at the leading edge: the sidebar, focus
        // on the row at that item's height (`SidebarEntry`).
        if context.nextFocusedItem === startPageLeftCatcher {
            let tile = context.previouslyFocusedItem
            let entryHeight = tile.flatMap { frame(of: $0) }?.midY
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isStartPageVisible, self.toolbar.state == .expanded else { return }
                PressLog.note("Left at the start page's leading edge: the sidebar")
                self.sidebarShelfItem = tile
                self.sidebarShelfTab = self.currentTab
                self.sidebarEntryHeight = entryHeight
                self.applyToolbar(self.toolbar.handle(.leftAtEdge, now: CACurrentMediaTime()))
                self.sidebarEntryHeight = nil
            }
        }
        // The strip before the toolbar only while focus is in it and the sidebar is closed.
        toolbarLeftCatcher.isActive =
            toolbar.state == .expanded && presentedViewController == nil
            && (context.nextFocusedItem.map { Self.environment($0, isInside: toolbarHost.view) } ?? false)
        // Left from the toolbar's leading control reached the strip before it: the sidebar, focus
        // on its top row, level with the control.
        if context.nextFocusedItem === toolbarLeftCatcher {
            let entryHeight = context.previouslyFocusedItem.flatMap { frame(of: $0) }?.midY
            DispatchQueue.main.async { [weak self] in
                guard let self, self.toolbar.state == .expanded else { return }
                PressLog.note("Left at the toolbar's leading control: the sidebar")
                self.sidebarEntryHeight = entryHeight
                self.handleToolbar(.leftAtToolbarStart)
                self.sidebarEntryHeight = nil
            }
        }
        // A swipe down from the toolbar over a page reached the strip under it: the same as Down.
        if context.nextFocusedItem === toolbarDownCatcher {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isToolbarRaisedOverPage else { return }
                PressLog.note("Swipe down from the toolbar: the page")
                self.applyToolbar(self.toolbar.handle(.down, now: CACurrentMediaTime()))
            }
        }
        // The strip past the sidebar's rows answers only rows below the toolbar's foot. The top row
        // sits on the toolbar's line and its Right belongs to the toolbar; the strip starts 12 pt
        // under that row's corner, so this does not leave it to the focus engine's choice of the
        // nearer of the two.
        if let item = context.nextFocusedItem, let host = sidebarHost, Self.environment(item, isInside: host.view),
            let rowFrame = frame(of: item)
        {
            sidebarRightCatcher.isFocusBelowToolbar = rowFrame.midY > toolbarFoot
        } else {
            sidebarRightCatcher.isFocusBelowToolbar = false
        }
        // Right from a sidebar row below the top one reached the strip past it: the page.
        if context.nextFocusedItem === sidebarRightCatcher {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.toolbar.state == .expandedWithSidebar else { return }
                PressLog.note("Right from the sidebar: the page")
                self.handleToolbar(.rightFromSidebar)
            }
        }
    }

    /// Where focus goes in the browser itself: the expanded toolbar over a page; the start page,
    /// then the toolbar when it has no shelf (DESIGN.md: a new tab starts on the first item of the
    /// first shelf, with none on the address); the error screen; else the page's surface.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if prefersSidebarFocus, let sidebar = sidebarHost { return [sidebarEntryRow ?? sidebar.view] }
        if let tile = shelfFocusTarget { return [tile] }
        if toolbar.state == .expandedWithSidebar, let sidebar = sidebarHost {
            return [sidebar.view, toolbarHost.view]
        }
        if isToolbarRaisedOverPage || prefersToolbarFocus { return [toolbarHost.view] }
        if let host = coverHost { return isStartPageVisible ? [host.view, toolbarHost.view] : [host.view] }
        return [surface]
    }

    /// The controller whose screen is on top: the newest one presented, or the browser itself.
    private var topController: UIViewController {
        var top: UIViewController = self
        while let next = top.presentedViewController { top = next }
        return top
    }

    /// Focus guard. Focus was lost on more than one path (the app coming back, a root view
    /// swapped, Home from the menu), and each fix covered only its own path. On the Home path
    /// nothing was unfocused: focus stayed on `surface`, which the start page had just covered
    /// while it faded in (the focus engine skips a transparent view), so every press went to a
    /// view nobody could see, and the old check for "nothing focused" never fired (measured in
    /// the simulator with UIFocusDebugger, 2026-11-07). The surface now refuses focus while
    /// covered; this guard asks where focus is for every other path: it belongs inside the
    /// screen on top (a presented screen, else the start page or the surface). When it has been
    /// elsewhere for `FocusGuard.grace`, focus is handed back to that screen.
    private func restoreFocusIfLost() {
        let top = topController
        let covering: FocusCover? = cover.map { $0 == .startPage ? .startPage : .errorScreen }
        let layers = FocusGuard.layers(isPresenting: top !== self, toolbar: toolbar.state, cover: covering)
        let homes: [(view: UIView, controller: UIViewController)] = layers.compactMap { layer in
            switch layer {
            case .presented: (top.view, top)
            case .toolbar: (toolbarHost.view, toolbarHost)
            case .sidebar: sidebarHost.map { ($0.view, $0) }
            case .cover: coverHost.map { ($0.view, $0) }
            case .surface: (surface, self)
            }
        }
        // The native player, presented full screen, takes the browser's view out of the window.
        let focusSystem = UIFocusSystem.focusSystem(for: view.window == nil ? top.view : view)
        let holder: FocusGuard.Holder
        if let item = focusSystem?.focusedItem {
            holder = homes.contains { Self.environment(item, isInside: $0.view) } ? .onTop : .covered
        } else {
            holder = .none
        }
        let isSettled =
            UIApplication.shared.applicationState == .active && !top.isBeingPresented && !top.isBeingDismissed
        guard case .recover(let log) = focusGuard.check(holder: holder, isSettled: isSettled, now: CACurrentMediaTime())
        else { return }
        if log {
            Diagnostics.log(
                .input,
                "Focus was \(holder == .none ? "on nothing" : "on a covered view"); handed back to \(type(of: top))")
        }
        releaseFocusFromSurface()
        Self.requestFocus(into: homes.first?.controller ?? top)
    }

    /// Asks the focus system to move focus into `controller`; nothing while its view is outside
    /// every window. UIKit aborts the app for a focus request whose environment has no window
    /// (`_screenBasedFocusUnsupported`), and a screen being presented or dismissed is briefly in
    /// that state: the TV crashed so when page full screen changed
    /// (docs/bugs/2026-11-08-full-screen-video-crash.md). Every `requestFocusUpdate(to:)` in the
    /// app goes through here.
    static func requestFocus(into controller: UIViewController) {
        guard let window = controller.view.window else { return }
        UIFocusSystem.focusSystem(for: window)?.requestFocusUpdate(to: controller)
    }

    /// A focus item's frame in the browser's view; SwiftUI's items are not views.
    func frame(of item: UIFocusItem) -> CGRect? {
        if let itemView = item as? UIView { return itemView.convert(itemView.bounds, to: view) }
        return item.parentFocusEnvironment?.focusItemContainer?.coordinateSpace.convert(item.frame, to: view)
    }

    /// Whether `environment` is `container` or lies inside it, following the focus environment
    /// chain (SwiftUI's focus items are not views, but their chain leads to their hosting view).
    private static func environment(_ environment: UIFocusEnvironment, isInside container: UIView) -> Bool {
        var current: UIFocusEnvironment? = environment
        while let item = current {
            if item === container { return true }
            current = item.parentFocusEnvironment
        }
        return false
    }

    /// tvOS warned that the app's defaults passed 512 KB (it ends the app at 1 MB). Log what takes
    /// the room, and drop the least valuable data there: the fallback tabs, a copy of what the store
    /// holds, go down to the selected tab.
    private func keepWriteRefused(key: String, reason: String) {
        Diagnostics.log(.storage, "Couldn't save \(key): \(reason)")
        let message =
            switch key {
            case BackupKeys.bookmarks: String(localized: "Couldn't save the bookmarks")
            case BackupKeys.savedPages: String(localized: "Couldn't save Save for Later")
            default: String(localized: "Couldn't save the setting")
            }
        toast.show(message)
    }

    private func defaultsPassedSizeLimit() {
        // The probe's own warnings are its measurement, not a reason to cut the owner's tabs.
        guard !StorageProbe.isRunning else { return }
        Diagnostics.log(.storage, "UserDefaults passed 512 KB: \(DefaultsSize.summary()); fallback tabs cut to one")
        tabManager.shrinkFallback()
    }

    /// Calls `onChange` on the main actor each time `value` changes, once the change is complete
    /// (Observation coalesces a burst of writes into one call). With `skipFirst` the current value
    /// is not reported. They end when the browser leaves its profile (`leaveProfile`).
    @discardableResult
    private func observe<Value: Equatable & Sendable>(
        _ value: @escaping @MainActor @Sendable () -> Value, skipFirst: Bool = false,
        onChange: @escaping (Value) -> Void
    ) -> Task<Void, Never> {
        let task = observation(value, skipFirst: skipFirst, onChange: onChange)
        observations.append(task)
        return task
    }

    private func observation<Value: Equatable & Sendable>(
        _ value: @escaping @MainActor @Sendable () -> Value, skipFirst: Bool,
        onChange: @escaping (Value) -> Void
    ) -> Task<Void, Never> {
        Task {
            var last: Value?
            var isFirst = true
            for await current in Observations(value) {
                defer { isFirst = false }
                guard current != last else { continue }
                last = current
                if isFirst && skipFirst { continue }
                onChange(current)
            }
        }
    }

    private func applicationDidEnterBackground() {
        inFrontSince = nil
        cancelGrab()
        updateMedia()
        clearHistoryIfLeaving()
        tabManager.saveSession()
        tabManager.notePrivateTabs(again: true)
        library.saveNow()
        // The store's blobs wait 1.5 s for quiet, the add-on copy 1 s; the app may not come back.
        BrowserStore.shared.flush()
        AddOnCopy.syncNow(ProfileStorage.current)
        // tvOS may empty WebKit's files while the app is away; the Keychain copy is what stays.
        let task = UIApplication.shared.beginBackgroundTask(withName: "Cookie backup")
        Task {
            await CookieVault.backUpNow()
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    // MARK: Profiles

    /// The picker over the page (the sidebar's profile row), or over a profile that locked again. The
    /// page goes on under it until a card is chosen, so Menu can still back out.
    func presentProfilePicker(_ mode: ProfilePickerMode, animated: Bool = true) {
        profilePicker = presentPanel(
            ProfilePickerView(
                mode: mode,
                onChoose: { id in ProfileActions.open(id) },
                onCancel: { [weak self] in self?.dismiss(animated: true) }),
            animated: animated)
    }

    /// Leaving the profile for another (`ProfileSwitch`), steps 2 to 5 of the switch in
    /// docs/design/profiles.md, in `ProfileLeave`'s order: everything of this profile goes silent
    /// before anything waits (`silenceForLeave`); then the screens close, and the session (with
    /// each live tab's session storage), the bookmarks and the cookie copy are written; then every
    /// tab closes, private ones included, WebKit closes their pages, and nothing of this browser
    /// keeps running. Last, WebKit's processes are told to end; the shader cache every profile
    /// shares goes once they have, and the next browser makes no web view before that
    /// (`WebKitProcesses`). The caller replaces the root view controller afterwards.
    ///
    /// Each step that waits gets at most `ProfileLeave.Step.limit`; past it the switch goes on
    /// without that answer (`leaveStepTimedOut`), so a dismissal or a WebKit call that never
    /// answers cannot hold the switch (docs/bugs/2026-12-01-profile-switch-old-audio.md).
    func leaveProfile() async {
        await ProfileLeave.run { [self] step in
            await performLeave(step)
        } timedOut: { [self] step in
            leaveStepTimedOut(step)
        }
    }

    private func performLeave(_ step: ProfileLeave.Step) async {
        switch step {
        case .silence:
            silenceForLeave()
        case .dismissScreens:
            // A screen already on its way out (the native player, which its end dismissed)
            // would never call back on a second dismissal.
            if let presented = presentedViewController, !presented.isBeingDismissed {
                await withCheckedContinuation { continuation in
                    dismiss(animated: false) { continuation.resume() }
                }
            }
        case .readSessionStorage:
            if let hold = TestMode.slowSwitch {
                if let link = TestMode.switchLink { open(link) }
                try? await Task.sleep(for: .seconds(hold))
            }
            // All at once, so a page that never answers costs only its own tab's newest copy.
            let reads = tabManager.tabs.filter { $0.webView != nil && !$0.isPrivate }.map { tab in
                Task { await tab.refreshSessionStorage() }
            }
            for read in reads { await read.value }
        case .save:
            tabManager.saveSession()
            library.saveNow()
            BrowserStore.shared.flush()
        case .backUpCookies:
            await CookieVault.backUpNow()
        case .closeTabs:
            for task in observations { task.cancel() }
            observations = []
            notificationObservers = []
            tabObservation?.cancel()
            idleTabTimer?.invalidate()
            tabManager.closeForProfileSwitch()
            mediaUpdate += 1
            _ = mediaCenter.update(tab: nil, webKitState: nil, isAppActive: true, isNativePlayerShown: false)
            removePrivacyCover()
        case .endProcesses:
            WebKitProcesses.beginEnding()
        }
    }

    /// A step of the leave did not answer within its limit; the switch goes on without it. What it
    /// still waits for runs on and may answer later, after the next profile is active, so each
    /// late answer is made harmless here or where it lands.
    private func leaveStepTimedOut(_ step: ProfileLeave.Step) {
        let limit = step.limit.map { "\($0.components.seconds) s" } ?? "its limit"
        switch step {
        case .dismissScreens:
            Diagnostics.log(
                .storage, "Profile leave: the screens over the page did not close within \(limit); left anyway")
        case .readSessionStorage:
            // A late answer finds its tab closed (`refreshSessionStorage` checks the web view) and
            // is dropped; the save kept the copy read before.
            Diagnostics.log(
                .storage, "Profile leave: no session storage from WebKit within \(limit); saved the last copy")
        case .backUpCookies:
            // The read still waiting never writes: by then the profile may be deleted, and a late
            // write would bring its copy back.
            CookieVault.abandonBackup()
            Diagnostics.log(
                .storage, "Profile leave: WebKit's cookies not read within \(limit); the Keychain copy stays as it was")
        case .silence, .save, .closeTabs, .endProcesses:
            break
        }
    }

    /// The first step of a leave, and nothing in it waits. The display link stops: once a screen
    /// over the page closes it lifts that screen's suspension, and while the leave waited for its
    /// saves the old page played again (docs/bugs/2026-12-01-profile-switch-old-audio.md). Every
    /// tab's media is suspended for good and its page full screen ends (`BrowserTab.silence`),
    /// Read Aloud stops, and the native player ends, its position saved, without handing its video
    /// back. A media update already asked of WebKit is dropped; the last one clears Now Playing as
    /// the tabs close.
    private func silenceForLeave() {
        isLeavingProfile = true
        cancelGrab()
        displayLink?.invalidate()
        displayLink = nil
        fullScreenVideoCheck?.cancel()
        mediaUpdate += 1
        for tab in tabManager.tabs { tab.silence() }
        readAloud.stop()
        // After the tabs: the player's end lifts its own suspension of its page, which `.closing`
        // keeps suspended. Full screen it dismisses itself.
        nativePlayer?.end()
        // The window goes back below WebKit's full-screen window, which is closing; the next
        // browser shares the window (`tabFullscreenDidChange` no longer raises it).
        if isOverPageFullscreen {
            isOverPageFullscreen = false
            (view.window ?? topController.view.window)?.windowLevel = .normal
        }
    }

    /// The profile locked again (`SceneDelegate.lockIfAwayLong`), before its picker comes up:
    /// whoever listened may have gone. Every tab's media is suspended until the right PIN, the
    /// tabs playing behind included, which the picker does not cover, and Read Aloud stops.
    func profileDidLock() {
        for tab in tabManager.tabs {
            if !tab.suspendMedia(true, for: .locked) { tab.pauseMedia() }
        }
        readAloud.stop()
    }

    /// The right PIN (`ProfileActions.unlock`): what played plays on, the shown tab once the
    /// picker over it has closed.
    func profileDidUnlock() {
        for tab in tabManager.tabs { tab.suspendMedia(false, for: .locked) }
    }

    /// Covers the whole scene with a black window when private content is on screen
    /// (`PrivacyCover`), so the app switcher's card never shows it (`SceneCover`).
    func coverIfPrivate(in scene: UIWindowScene) {
        let screen = PrivacyCover.Screen(
            shownTabIsPrivate: currentTab?.isPrivate == true,
            playerTabIsPrivate: nativePlayer != nil && isNativePlayerPrivate,
            hasScreenOverPage: presentedViewController.map { $0 !== nativePlayer?.controller } ?? false,
            hasPrivateTabs: tabManager.tabs.contains(where: \.isPrivate),
            profileIsLocked: Profiles.shared.active?.hasPIN == true)
        guard privacyCover == nil, PrivacyCover.isNeeded(screen) else { return }
        let windows = scene.windows.count
        privacyCover = SceneCover.show(in: scene, identifier: "privacy.cover")
        Diagnostics.log(
            .launch,
            "Privacy cover over \(windows) windows (browser's view in a window: \(view.window != nil ? "yes" : "no"))"
        )
    }

    func removePrivacyCover() {
        privacyCover?.isHidden = true
        privacyCover = nil
    }

    // MARK: Tab display

    private func displaySelectedTab() {
        guard let tab = currentTab else { return }
        if observedTab !== tab {
            if isPicking { stopElementPicker(in: observedTab) }
            // Read Aloud reads the article on screen; another tab shown ends it.
            if readAloud.tab != nil, readAloud.tab !== tab { readAloud.stop() }
            // A page left full screen goes back into its tab.
            observedTab?.webView?.exitFullscreen()
            // The tab left keeps where its highlight was, and the tab shown gets its own back
            // (`restoreLinkFocus`): Open in New Tab or New Tab, then Back, put the highlight on the
            // page's first link before (focus audit, 2026-11-16).
            if let left = observedTab {
                left.leftLinkFocus = linkFocus.flatMap {
                    $0.tab === left ? (url: $0.url, candidate: $0.candidate) : nil
                }
            }
            let kept = tab.leftLinkFocus.flatMap { Self.samePage($0.url, tab.url) ? $0 : nil }
            tab.leftLinkFocus = nil
            // The shown tab was closed from the open sidebar (Close Tab on the current tab's row): the
            // tab after it is shown, but nothing was chosen, and the sidebar stays open with focus on
            // the next row (DESIGN.md, The sidebar). It closed with the toolbar, focus to the page
            // (focus audit, 2026-11-16).
            let closedFromSidebar =
                toolbar.state == .expandedWithSidebar
                && observedTab.map { old in !tabManager.tabs.contains { $0 === old } } ?? false
            observedTab = tab
            cancelGrab()
            clearLinkFocus()
            needsFirstHighlight = kept == nil
            refreshSitePointer()
            // Each tab keeps what a held Select did on its page (`BrowserTab.pagePointer`).
            applySmartFocus(placeRing: kept == nil)
            if let kept { restoreLinkFocus(kept.candidate, url: kept.url, in: tab) }
            inPageVideoTab?.webView?.reachesScreenEdges = false
            inPageVideoTab = nil
            tabObservation?.cancel()
            tabObservation = observe(
                { [weak tab] in tab?.chromeState }, onChange: { [weak self] _ in self?.syncContent() })
            for subview in webContainer.subviews where subview !== tab.webView {
                subview.removeFromSuperview()
            }
            focusShownTabAfterScreen = true
            // Another tab shown is a page chosen: the toolbar goes, and the pill says where you are.
            pillSite = nil
            pillSawLoading = false
            toolbarModel.context.offer = nil
            if !closedFromSidebar { applyToolbar(toolbar.handle(.pageChosen, now: CACurrentMediaTime())) }
            // Another page is under the pointer now.
            hoverNeedsCheck = true
            // Moving between two start pages keeps the host; give it the new tab's look.
            (coverHost as? UIHostingController<StartPageView>)?.rootView = makeStartPage(for: tab)
            // A new root view can drop the focused button with it; check once SwiftUI is done.
            DispatchQueue.main.async { [weak self] in self?.restoreFocusIfLost() }
            updateMedia()
            followPageFullscreen()
        }
        syncContent()
    }

    /// tvOS 26's scroll edge effect: the page fades softly under the toolbar and the pill.
    private func applyScrollEdgeEffect(to scrollView: UIScrollView) {
        guard TestMode.scrollEdgeEffect else { return }
        scrollView.topEdgeEffect.style = .soft
        toolbarEdge.scrollView = scrollView
        pillEdge.scrollView = scrollView
    }

    /// Reconciles what's on screen (engine vs. start page, chrome) with the current tab's state.
    private func syncContent() {
        guard let tab = currentTab else { return }

        if tab.isStartPage, tab.document == nil {
            setCover(.startPage)
        } else if isEngineReady, let webView = tab.makeWebViewIfNeeded() {
            if webView.superview !== webContainer {
                for subview in webContainer.subviews { subview.removeFromSuperview() }
                webView.frame = webContainer.bounds
                webContainer.addSubview(webView)
                applyScrollEdgeEffect(to: webView.scrollView)
            }
            if let document = tab.document {
                setCover(.document(document.id))
            } else {
                setCover(tab.failure.map { .loadFailure($0, isPrivate: tab.isPrivate) })
            }
        }

        updateToolbar(for: tab)
        surface.accessibilityLabel = pill.accessibilityLabel
        switch mode {
        case .normal where isSmartFocus:
            surface.accessibilityHint = String(
                localized:
                    "Press the arrows or swipe to move between links and buttons, click to open the highlighted one. Play/Pause shows the toolbar."
            )
        case .normal:
            surface.accessibilityHint = String(
                localized: "Swipe to move the pointer, click to open what it points at. Play/Pause shows the toolbar.")
        case .drag:
            surface.accessibilityHint = String(localized: "Swipe to drag what the pointer holds. Click to drop it.")
        }
        // A page that finished opening in smart focus gets its highlight (DESIGN.md: focus goes
        // to the page, on smart focus's highlight).
        if needsFirstHighlight, !tab.isLoading, !isPageCovered, presentedViewController == nil {
            needsFirstHighlight = false
            if isSmartFocus, !linkRing.isShown { moveLinkFocus(nil, first: true) }
        }

        if let error = tab.lastError, error != lastShownError {
            lastShownError = error
            toast.show(error)
        } else if tab.lastError == nil {
            lastShownError = nil
        }
        // The guard's question waits for the page to be on screen with nothing over it.
        scheduleRuleQuestion()
    }

    private func makeStartPage(for tab: BrowserTab?) -> StartPageView {
        let isPrivate = tab?.isPrivate ?? false
        return StartPageView(
            library: library,
            settings: settings,
            isPrivate: isPrivate,
            isGuest: ProfileContext.current.isGuest,
            recentlyClosed: isPrivate ? [] : tabManager.recentlyClosed,
            onOpen: { [weak self] url in self?.currentTab?.load(url) },
            onOpenApp: { [weak self] app in self?.openApp(app) },
            onResume: { [weak self] url in
                guard let self, let tab = self.currentTab else { return }
                self.resumeTab = tab
                self.resumeTabStartedLoading = false
                tab.load(url)
            },
            onReopen: { [weak self] closed in
                guard let self else { return }
                self.tabManager.forgetClosed(closed)
                self.currentTab?.load(closed.url)
            },
            pageImage: { [weak self] page in self?.pageSnapshot(for: page) },
            onNotice: { [weak self] text in self?.toast.show(text) }
        )
    }

    /// The picture an open tab holds of `page`, for a Continue Watching card (as the Top Shelf's).
    private func pageSnapshot(for page: URL) -> UIImage? {
        let tabs = tabManager.tabs.map {
            ShelfSnapshot.Tab(id: $0.id, isPrivate: $0.isPrivate, nodes: $0.navigationTree.nodes)
        }
        guard let key = ShelfSnapshot.key(for: page, in: tabs),
            let data = ProfileStorage.current.pageSnapshots.snapshot(tab: key.tab, node: key.node)
        else { return nil }
        return UIImage(data: data)
    }

    private func makeLoadFailureScreen(_ failure: PageFailure, isPrivate: Bool) -> UIHostingController<LoadFailureView>
    {
        UIHostingController(
            rootView: LoadFailureView(
                failure: failure, isPrivate: isPrivate,
                onReload: { [weak self] in self?.currentTab?.retryAfterFailure() },
                onEditAddress: { [weak self] in
                    self?.presentSearch(editing: self?.currentTab?.failure?.address)
                },
                onGoBack: { [weak self] in
                    guard let self, let tab = self.currentTab, !self.back(in: tab) else { return }
                    _ = self.backOnFirstPage(of: tab)
                },
                onAllow: { [weak self] in
                    guard let self, let tab = self.currentTab else { return }
                    self.allowBlockedSite(in: tab)
                },
                onUp: { [weak self] in
                    guard let self, self.presentedViewController == nil, !self.toolbar.state.isExpanded else { return }
                    PressLog.note("Up on the error screen: the toolbar")
                    self.applyToolbar(self.toolbar.handle(.upAtTop, now: CACurrentMediaTime()))
                }))
    }

    /// The PDF reader for the tab's document. It keeps the document's place as it turns pages,
    /// and hands the edges to the toolbar and the sidebar as a page's top and leading edge do.
    private func makeReader(for tab: BrowserTab?) -> UIViewController {
        guard let tab, let document = tab.document else { return UIViewController() }
        return PDFReaderViewController(
            document: document, isPrivate: tab.isPrivate,
            startPage: { [weak tab] count in tab?.documentPlaces.page(for: document.address, pageCount: count) ?? 0 },
            actions: .init(
                pageChanged: { [weak tab] page in tab?.documentPlaces.set(page: page, for: document.address) },
                raiseToolbar: { [weak self] in
                    guard let self, self.presentedViewController == nil, !self.toolbar.state.isExpanded else { return }
                    PressLog.note("Up at the PDF's first page: the toolbar")
                    self.applyToolbar(self.toolbar.handle(.upAtTop, now: CACurrentMediaTime()))
                },
                openSidebar: { [weak self] in
                    guard let self, self.presentedViewController == nil else { return }
                    PressLog.note("Left at the PDF's first page: the sidebar")
                    // The reader is the control the press came from: the row level with its middle.
                    let reader = UIFocusSystem.focusSystem(for: self.view)?.focusedItem
                    self.sidebarEntryHeight = reader.flatMap { self.frame(of: $0) }?.midY
                    self.applyToolbar(self.toolbar.handle(.leftAtEdge, now: CACurrentMediaTime()))
                    self.sidebarEntryHeight = nil
                },
                failed: { [weak tab] failure, detail in tab?.documentFailedToOpen(failure, detail: detail) }))
    }

    /// Allow This Website, from the blocked page or its row in the page menu (C25): blocking goes
    /// off for the blocked address's site, as Block Ads on This Site turns it off, and the address
    /// loads. The toast says so in the same words.
    private func allowBlockedSite(in tab: BrowserTab) {
        guard let site = tab.allowBlockedSite() else { return }
        toast.show(
            tab.isPrivate
                ? String(localized: "Blocking off for \(site) in private tabs")
                : String(localized: "Blocking off for \(site)"))
    }

    /// Puts `new` over the page, or takes the cover off for nil. The screen fades in from alpha 0,
    /// and the focus engine skips a transparent view, so focus is asked for again once it shows.
    private func setCover(_ new: Cover?) {
        guard new != cover else { return }
        let previous = coverHost
        let leavesDocument = if case .document = cover { true } else { false }
        coverHost = nil
        cover = new
        switch new {
        case .some(let kind):
            let host: UIViewController
            switch kind {
            case .startPage: host = TileCarryHost(rootView: makeStartPage(for: currentTab))
            case .loadFailure(let failure, let isPrivate): host = makeLoadFailureScreen(failure, isPrivate: isPrivate)
            case .document: host = makeReader(for: currentTab)
            }
            host.view.backgroundColor = .clear
            host.view.frame = view.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addChild(host)
            view.insertSubview(host.view, aboveSubview: surface)
            host.didMove(toParent: self)
            host.view.alpha = 0
            // The focus engine skips a fully transparent view, so the update at the end of this
            // method finds nothing to focus while the screen is fading in (seen on the TV after
            // Home in the menu: nothing focused, no press moved). Ask again once it is visible.
            UIView.animate(
                withDuration: 0.25, animations: { host.view.alpha = 1 },
                completion: { [weak self] _ in
                    self?.setNeedsFocusUpdate()
                    self?.updateFocusIfNeeded()
                })
            coverHost = host
            surface.isCovered = true
            cursor.isHidden = true
            linkRing.hide()
        case .none:
            surface.isCovered = false
            cursor.isHidden = isToolbarRaisedOverPage
            // Back from the PDF reader: the highlight comes back on the link that opened it, so
            // Select opens the document again rather than first showing the highlight.
            if leavesDocument { refreshLinkRing() }
        }
        if let previous {
            previous.willMove(toParent: nil)
            UIView.animate(
                withDuration: 0.2, animations: { previous.view.alpha = 0 },
                completion: { _ in
                    previous.view.removeFromSuperview()
                    previous.removeFromParent()
                })
        }
        let covered = new != nil
        selectTap.isEnabled = !covered
        selectHold.isEnabled = !covered
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    // MARK: Modes

    func setMode(_ newMode: InputMode, announce: Bool = true) {
        guard newMode != mode else { return }
        mode = newMode
        if !heldArrows.isEmpty { arrowTouchGuard.arrowsReleased(at: CACurrentMediaTime()) }
        heldArrows.removeAll()
        cursor.isHidden = isPageCovered || isToolbarRaisedOverPage
        cursor.isGrabbing = newMode == .drag
        applySmartFocus()
        if announce {
            switch newMode {
            // No toast for smart focus, the default (DESIGN.md): the highlight shows it.
            case .normal where isSmartFocus: break
            case .normal: toast.show(pageMode.localizedName)
            case .drag: toast.show(String(localized: "Dragging — click to drop"))
            }
        }
        if newMode == .normal { hoverNeedsCheck = true }
        syncContent()
    }

    // MARK: Drag mode

    /// Grabs what is under the pointer (or under `start`, a screen point the pointer has moved on
    /// from) and enters Drag mode: only something that is dragged (`PageFunctions.grabKind`);
    /// anywhere else it calls `otherwise`.
    private func beginGrab(at start: CGPoint? = nil, otherwise: @escaping () -> Void) {
        guard let tab = currentTab, let webView = tab.webView, !isPageCovered else { return }
        let point = pagePoint(for: start ?? cursor.hotspot, in: webView)
        Task {
            let kind = await tab.evaluatePointer(
                PageScripts.grabStart(x: Double(point.x), y: Double(point.y)), fallback: .client)
            guard let kind, !kind.isEmpty else {
                if tab === currentTab, presentedViewController == nil { otherwise() }
                return
            }
            guard tab === currentTab, presentedViewController == nil, mode != .drag else {
                // Too late: let go of it again.
                tab.runPointer(PageScripts.dragStep(x: Double(point.x), y: Double(point.y), phase: "up"))
                return
            }
            grabTab = tab
            grabURL = tab.url
            setMode(.drag)
            // Grabbed where the hold began: the grab catches up with the pointer.
            if start != nil { stepGrab() }
        }
    }

    /// Sends the pointer's position to the grab; a move waits for the one before it.
    private func stepGrab() {
        guard mode == .drag, let tab = grabTab, let webView = tab.webView else { return }
        guard !isDragStepInFlight else {
            hasPendingDragStep = true
            return
        }
        isDragStepInFlight = true
        let point = pagePoint(for: cursor.hotspot, in: webView)
        Task {
            let held = await tab.evaluatePointer(
                PageScripts.dragStep(x: Double(point.x), y: Double(point.y), phase: "move"), fallback: .client)
            isDragStepInFlight = false
            // The page let go (it navigated, or the element went away).
            if held != "1", mode == .drag, tab === grabTab {
                grabTab = nil
                setMode(.normal, announce: false)
                return
            }
            if hasPendingDragStep {
                hasPendingDragStep = false
                stepGrab()
            }
        }
    }

    /// Drops the grab where the pointer is (pointerup, mouseup) and goes back to the normal mode.
    private func endGrab() {
        guard mode == .drag else { return }
        if let tab = grabTab, let webView = tab.webView {
            let point = pagePoint(for: cursor.hotspot, in: webView)
            tab.runPointer(PageScripts.dragStep(x: Double(point.x), y: Double(point.y), phase: "up"))
        }
        grabTab = nil
        grabURL = nil
        hasPendingDragStep = false
        setMode(.normal, announce: false)
    }

    /// Navigation, a tab switch, a screen or the app going away ends a drag cleanly.
    private func cancelGrab() {
        endGrab()
    }

    // MARK: Remote input — presses

    /// Also the phone's Select over a page (`PhoneRemote`).
    @objc func handleSelectTap() {
        guard !isPageCovered, !dropsGamepadCopy(.select) else { return }
        switch mode {
        case .drag:
            pointerFreeze.release()
            endGrab()
            return
        case .normal:
            break
        }
        if isKeyMode {
            sendKey(.enter, .tap)
            return
        }
        if isSmartFocus {
            activateLink()
            return
        }
        if revealRestingPointer() { return }
        performClick()
    }

    /// Hide Pointer When Idle (C3): a Select while the pointer has faded only brings it back, since
    /// nobody can see where its click would land. True when it did.
    private func revealRestingPointer() -> Bool {
        guard pointerIdle.select(at: CACurrentMediaTime()) else { return false }
        cursor.isResting = false
        pointerFreeze.release()
        Diagnostics.log(.input, "Select brought the faded pointer back, no click")
        return true
    }

    /// Held Select on a page: over an http or https link, the link menu (`LinkActions`, C5), with
    /// the switch below as its last row. Elsewhere (`HeldSelect`): smart focus switches this page to
    /// the pointer; the pointer grabs what can be dragged under it, or switches the page back to
    /// smart focus. The link comes first, so a link inside something draggable opens the menu.
    ///
    /// The menu opens once Select is let go: an action sheet shown while it is still down takes
    /// the release as a press of its focused row, and Open in New Tab ran by itself (simulator,
    /// tvOS 27.2, `SmartFocusTests.testHeldSelectOnALinkOpensItInANewTab`).
    @objc private func handleSelectHold(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began: break
        case .ended, .cancelled, .failed:
            if linkMenuAfterRelease != nil { PressLog.note("Select hold released: the link menu opens") }
            isSelectHeldDown = false
            heldLink = nil
            if let menu = linkMenuAfterRelease {
                linkMenuAfterRelease = nil
                menu()
            }
            return
        default: return
        }
        guard !isPageCovered, let tab = currentTab, !dropsGamepadCopy(.select) else { return }
        // A held Select on a faded pointer only brings it back too: no link menu, no grab.
        if mode == .normal, !isSmartFocus, revealRestingPointer() { return }
        pointerFreeze.release()
        let hold = HeldSelect.action(
            mode: pageMode, isDragging: mode == .drag, site: sitePointer,
            profile: settings.pointerMode, voiceOver: UIAccessibility.isVoiceOverRunning)
        guard LinkActions.looksForLink(hold), let target = sendToPhoneTarget else { return performHold(hold, in: tab) }
        let url = tab.url
        let start = cursor.hotspot
        isSelectHeldDown = true
        linkMenuAfterRelease = nil
        heldLink = nil
        Task {
            let link: LinkActions.Link? =
                switch target {
                case .point(let point): await tab.link(atX: Double(point.x), y: Double(point.y))
                case .ring(let candidate): await tab.link(of: candidate)
                }
            PressLog.note("Select hold: \(link == nil ? "no link, the hold's own action" : "a link")")
            guard let link else { return performHold(hold, in: tab) }
            let open = { [weak self, weak tab] in
                // The page or the screen changed since the hold: it is stale.
                guard let self, let tab, tab === self.currentTab, tab.url == url, !self.isPageCovered,
                    self.presentedViewController == nil
                else {
                    PressLog.note("Select hold: the page or the screen changed, no link menu")
                    return
                }
                self.presentLinkMenu(link, hold: hold, in: tab)
            }
            guard isSelectHeldDown else { return open() }
            linkMenuAfterRelease = open
            if hold == .grabElseSmartFocus {
                heldLink = (start, hold, open)
                grabIfHeldLinkMoved()
            }
        }
    }

    /// With the pointer, a move of `LinkActions.grabDistance` or more while Select still holds a
    /// link turns the hold into a grab of what is under the point where it began, as the hold did
    /// before the link menu: a carousel of linked cards is dragged (owner, 2026-11-16). With
    /// nothing draggable there, the menu still opens when Select is let go.
    private func grabIfHeldLinkMoved() {
        guard let held = heldLink, isSelectHeldDown else { return }
        let point = cursor.hotspot
        guard
            LinkActions.holdBecomesGrab(
                held.hold, dx: Double(point.x - held.start.x), dy: Double(point.y - held.start.y))
        else { return }
        heldLink = nil
        linkMenuAfterRelease = nil
        PressLog.note("Select hold moved: a grab, not the link menu")
        beginGrab(at: held.start) { [weak self] in
            guard let self else { return }
            PressLog.note("Select hold moved: nothing to grab, the link menu on release")
            if self.isSelectHeldDown { self.linkMenuAfterRelease = held.open } else { held.open() }
        }
    }

    /// What a held Select does away from a link (`HeldSelect`).
    private func performHold(_ hold: HeldSelect, in tab: BrowserTab) {
        switch hold {
        case .drop: endGrab()
        case .nothing: break
        case .showPointer(let pointer): switchPage(tab, to: pointer)
        case .grabElseSmartFocus:
            beginGrab { [weak self] in self?.switchPage(tab, to: .smartFocus) }
        }
    }

    /// The link menu (`LinkActions.rows`): tvOS's own action sheet, titled with the link's name and
    /// showing its address, so the viewer sees where it goes before choosing. Back or Menu closes it.
    private func presentLinkMenu(_ link: LinkActions.Link, hold: HeldSelect, in tab: BrowserTab) {
        let rows = LinkActions.rows(
            isPrivate: tab.isPrivate, isGuest: ProfileContext.current.isGuest,
            isBookmarked: library.isBookmarked(link.url), isSaved: library.isSaved(link.url), hold: hold)
        let sheet = UIAlertController(
            title: link.name.isEmpty ? URLResolver.displayHost(link.url) : link.name,
            message: link.url.absoluteString, preferredStyle: .actionSheet)
        for row in rows {
            let action = UIAlertAction(title: Self.title(of: row), style: .default) { [weak self, weak tab] _ in
                guard let self, let tab, tab === self.currentTab else { return }
                self.runLinkAction(row, link: link, in: tab)
            }
            sheet.addAction(action)
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        Diagnostics.log(.input, "Held Select: the link menu, \(rows.count) rows")
        present(sheet, animated: true)
    }

    private static func title(of row: LinkActions.Row) -> String {
        switch row {
        case .openInNewTab: String(localized: "Open in New Tab")
        case .openInNewPrivateTab: String(localized: "Open in New Private Tab")
        case .addBookmark: String(localized: "Add Bookmark")
        case .saveForLater: String(localized: "Save for Later")
        case .removeFromSaveForLater: String(localized: "Remove from Save for Later")
        case .share:
            String(localized: "Share…", comment: "The link menu's row that opens the Share menu for the link")
        case .usePointerMode(.smartFocus):
            String(
                localized: "Use Smart Focus", comment: "The link menu's row that switches this page back to smart focus"
            )
        case .usePointerMode(.pointer):
            String(localized: "Use Pointer", comment: "The link menu's row that switches this page to the pointer")
        case .usePointerMode(.clicksOnly):
            String(
                localized: "Use Click Only",
                comment: "The link menu's row that switches this page to the pointer that only clicks")
        // The hold never switches a page to Keyboard mode (`LinkActions.switchTarget`).
        case .usePointerMode(.keys): PointerMode.keys.localizedName
        }
    }

    private func runLinkAction(_ row: LinkActions.Row, link: LinkActions.Link, in tab: BrowserTab) {
        switch row {
        case .openInNewTab, .openInNewPrivateTab:
            // After this tab and switched to, as a link the page opens in a new tab: Back on its
            // first page closes it and returns here (`TabOpeners`).
            tabManager.newTab(
                url: link.url, select: true, after: tab,
                isPrivate: tabManager.opensPrivate(row == .openInNewPrivateTab ? .picked(.private) : .link, from: tab),
                openedBy: (tab, .link))
        case .addBookmark:
            switch library.addBookmark(title: link.name, url: link.url) {
            case .added?: toast.show(String(localized: "Added to Bookmarks"))
            case .full?: toast.show(String(localized: "Bookmarks are full. Remove one to add another."))
            case .removed?, .notSaved?, nil: break
            }
        case .saveForLater:
            saveForLater(title: link.name, url: link.url)
        case .removeFromSaveForLater:
            library.removeFromSaved(link.url)
            toast.show(String(localized: "Removed from Save for Later"))
        case .share:
            presentShareMenu(for: link)
        case .usePointerMode(let target):
            switchPage(tab, to: target)
        }
    }

    /// `url` as a QR code on screen: Share's QR Code, for the page or for a link from the link menu.
    /// Allowed in a private tab too: the code holds only an address already on screen, drawn on the
    /// TV, nothing sent or kept.
    func presentQRCode(for url: URL?, in tab: BrowserTab) {
        guard let address = PageQRCode.payload(for: url), let code = PageQRCode.image(for: address) else {
            return toast.show(String(localized: "This page has no address to share"))
        }
        presentPanel(
            PageQRCodeView(
                address: address, code: code, isPrivate: tab.isPrivate,
                dismiss: { [weak self] in self?.dismiss(animated: true) }))
    }

    /// Also what agent access's `key playpause` and the phone's Menu call (`AgentInspector`,
    /// `PhoneRemote`): the next step of the Play/Pause cycle (`ToolbarMachine`), the toolbar with
    /// focus on the address, the sidebar beside it, then the page again. Over the Remote Controls
    /// Guide it closes the guide, as if the guide were not there (owner, 2026-11-12: before this
    /// Play/Pause did nothing until the guide was closed); Settings, under it, takes no Play/Pause.
    @objc func handlePlayPause() {
        if let guide = firstLaunchGuide, isShowingControlsGuide {
            // Over the browser: the guide goes and the press takes its step (the guide's first row).
            PressLog.note("Play/Pause tap: closes the first launch's guide, then the toolbar")
            cancelGrab()
            // The start page came up under the guide, so its close would send focus from the
            // toolbar back to the shelves (`focusShownTabIfLeftInToolbar`) and undo the step.
            focusShownTabAfterScreen = false
            guide.presentingViewController?.dismiss(animated: true) { [weak self] in self?.stepPlayPauseCycle() }
            return
        }
        if isShowingControlsGuide {
            PressLog.note("Play/Pause tap: closes the controls guide, back to Settings")
            cancelGrab()
            closeControlsGuide()
            return
        }
        PressLog.note("Play/Pause tap: \(presentedViewController == nil ? "toolbar" : "screen open, nothing")")
        cancelGrab()
        if presentedViewController == nil { stepPlayPauseCycle() }
    }

    /// The remote's Play/Pause press, once the hold has failed. A press that lasted the hold's
    /// minimum is a hold all the same, as if the hold had fired: the hold's timer runs on the main
    /// thread, and on a busy launch it fired after the press ended (`PlayPauseHold.isHold`,
    /// docs/bugs/2026-11-15-held-play-pause-read-as-tap.md). Right after a press that went to the
    /// page's media (a media session command), a tap is the second of a double press: the toolbar
    /// comes up as for any press, and the first press's pause or play is put back
    /// (`MediaDoublePress`).
    @objc private func handlePlayPauseTap() {
        guard !dropsGamepadCopy(.playPause) else { return }
        let lasted = playPauseTap.pressDuration
        if PlayPauseHold.isHold(pressLasted: lasted) {
            PressLog.note("Play/Pause tap lasted " + String(format: "%.2f", lasted ?? 0) + " s: a hold")
            performPlayPauseHold()
            return
        }
        if handleReadAloudPlayPause() { return }
        if let first = mediaDoublePress.pressReachedApp(at: CACurrentMediaTime()) {
            Diagnostics.log(.input, "Play/Pause twice over page media, the second to the app: the toolbar")
            mediaSessionTab?.undoMediaSessionCommand(first)
        }
        handlePlayPause()
    }

    /// Play/Pause while Read Aloud is on in the tab on screen, with nothing over the page but the
    /// toolbar: it pauses or resumes the reading, as it does a video playing in the page; the second
    /// of two presses within half a second puts the reading back as it was and takes the Play/Pause
    /// cycle's next step, as two presses over page media do (`ReadAloudPress`). True when it handled
    /// the press.
    private func handleReadAloudPlayPause() -> Bool {
        guard readAloud.state != .off, let tab = currentTab, readAloud.tab === tab, presentedViewController == nil
        else { return false }
        cancelGrab()
        switch readAloudPress.press(at: CACurrentMediaTime()) {
        case .toggle:
            PressLog.note("Play/Pause tap: Read Aloud \(readAloud.state == .reading ? "pauses" : "resumes")")
            readAloud.toggle()
        case .undoAndToolbar:
            PressLog.note("Play/Pause twice over Read Aloud: the toolbar, the reading as it was")
            readAloud.toggle()
            stepPlayPauseCycle()
        }
        return true
    }

    private func stepPlayPauseCycle() {
        let now = CACurrentMediaTime()
        applyToolbar(toolbar.handle(.playPause(focusInToolbar: isToolbarFocused), now: now))
    }

    /// The Remote Controls Guide, or the first launch's guide, is the topmost screen, with nothing
    /// over it. The phone's Menu then presses Play/Pause, as the Siri Remote's does (`PhoneRemote`).
    var isShowingControlsGuide: Bool {
        var top: UIViewController = self
        while let next = top.presentedViewController { top = next }
        return (controlsGuide != nil && top === controlsGuide) || (firstLaunchGuide != nil && top === firstLaunchGuide)
    }

    /// The Remote Controls Guide, from Settings > Siri Remote, over Settings: Done and Back come back
    /// to the row that opened it, as Back in Settings goes back one page and never closes Settings
    /// (DESIGN.md). Its own Play/Pause comes back here (`ControlsGuideView.onPlayPause`).
    private func presentControlsGuide(over settingsScreen: UIViewController) {
        let host = UIHostingController(
            rootView: ControlsGuideView(
                dismiss: { [weak self] in self?.closeControlsGuide() },
                onPlayPause: { [weak self] in self?.handlePlayPause() }))
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        host.view.backgroundColor = .clear
        settingsScreen.present(host, animated: true)
        controlsGuide = host
    }

    /// Closes the guide back onto the screen it was opened over.
    private func closeControlsGuide() {
        controlsGuide?.presentingViewController?.dismiss(animated: true)
    }

    /// "Press Play/Pause for the toolbar", once per profile, when the first web page has loaded with
    /// nothing over it (`FirstPageHint`, `TeachingHint.playPauseForToolbar`).
    private func showFirstPageHintIfDue(for tab: BrowserTab) {
        guard
            FirstPageHint.mayShow(
                isWebPage: tab === currentTab && !tab.isStartPage && tab.url != nil && tab.failure == nil,
                isCovered: presentedViewController != nil || isPageCovered, hintsOn: settings.showHints,
                isGuest: ProfileContext.current.isGuest, isLocked: ProfileLockState.isLocked),
            TeachingHintStore.takeFirstTime(.playPauseForToolbar)
        else { return }
        toast.show(String(localized: "Press Play/Pause for the toolbar"), for: MotionToken.hintVisible.value)
    }

    /// "Version 0.3.0 is out", a 6 s toast, the first time a newer release is seen and then at most
    /// once a day for it (`UpdateChecker`, docs/engine.md, Updates). Only over a page or the start
    /// page: not over the native player, a question, Settings or the profile picker. Otherwise it
    /// waits for the next page load or return to the front.
    func showUpdateNoticeIfDue() {
        guard presentedViewController == nil, !ProfileLockState.isLocked, cover == nil || cover == .startPage,
            let release = UpdateChecker.shared.dueNotice(), let version = release.version
        else { return }
        UpdateChecker.shared.noticeShown(release)
        toast.show(
            String(
                localized: "Version \(version.description) is out. Settings > About shows how to update.",
                comment: "The update notice: a newer release of the app exists"),
            for: MotionToken.hintVisible.value)
    }

    /// Held Select's switch: this page only, in its tab (`BrowserTab.pagePointer`); the site's
    /// Pointer Mode and the profile's setting stay as they are, and the tab's next page forgets
    /// it. The pointer starts where the highlight was. Smart focus, the default, has no toast.
    private func switchPage(_ tab: BrowserTab, to target: PointerMode) {
        guard tab === currentTab, !isPageCovered else { return }
        tab.pagePointer = target
        if mode == .normal { applySmartFocus() } else { setMode(.normal, announce: false) }
        if target != .smartFocus { toast.show(target.localizedName) }
    }

    /// Holding Play/Pause plays the video under the pointer, or the page's main video. While page
    /// media plays it raises the toolbar instead, and the media plays on under it (owner,
    /// 2026-11-08): tvOS gives a Play/Pause tap to the playing media, so the hold is the way to the
    /// toolbar then. The toolbar's address field still offers Play Video.
    @objc private func handlePlayPauseHold(_ gesture: UILongPressGestureRecognizer) {
        PressLog.note(
            "Play/Pause hold \(RemotePressLog.gestureStateName(gesture.state.rawValue)), media playing: "
                + (isMediaPlaying ? "yes" : "no"))
        guard gesture.state == .began, !dropsGamepadCopy(.playPause) else { return }
        performPlayPauseHold()
    }

    /// What a held Play/Pause does, from the hold or from a press the tap took that lasted as long
    /// (`handlePlayPausePress`).
    private func performPlayPauseHold() {
        guard presentedViewController == nil else { return }
        // The Remote Controls Guide says both cases from the same rule (`ControlsGuide`). The
        // toolbar is not presented, so the media plays on under it.
        if PlayPauseHold.action(isMediaPlaying: isMediaPlaying) == .toolbarOverMedia {
            cancelGrab()
            if !toolbar.state.isExpanded { stepPlayPauseCycle() }
            return
        }
        guard !isPageCovered, let tab = currentTab, let webView = tab.webView else { return }
        cancelGrab()
        let point = mode == .normal ? pagePoint(for: cursor.hotspot, in: webView) : nil
        playPageVideo(in: tab, at: point)
    }

    /// The phone's held Play/Pause (`RemoteCommand.Button.menuHold`): the toolbar, with page media
    /// playing on under it, as the remote's held Play/Pause over playing media. Unlike the remote's
    /// hold it starts no video, since the phone has Now Playing for that.
    func raiseToolbarKeepingMedia() {
        guard presentedViewController == nil else { return }
        cancelGrab()
        if !toolbar.state.isExpanded { stepPlayPauseCycle() }
    }

    /// Media plays in the page on screen or a tab behind it (Keep Playing), or a video plays in
    /// Picture in Picture.
    private var isMediaPlaying: Bool {
        if nativePlayer?.isPlayingInPictureInPicture == true { return true }
        guard let playing = mediaTab else { return false }
        return playing.playsAudio || playing.media.keepsScreenAwake
    }

    // Every press in a set is handled, not only the first: quick taps on the clickpad can arrive
    // together, and a press that was looked past kept its arrow held
    // (docs/bugs/2026-11-07-pointer-glide.md).
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presentedViewController == nil else {
            super.pressesBegan(presses, with: event)
            return
        }
        var unhandled = Set<UIPress>()
        for press in presses {
            // A thumb that slides while it presses the clickpad must not move the click off target.
            if press.type == .select, !isPageCovered, !isToolbarRaisedOverPage {
                pointerFreeze.freeze(at: CACurrentMediaTime())
                // A press on a shown pointer keeps it shown until its click; on a faded one the
                // press only brings it back (`revealRestingPointer`).
                if !pointerIdle.isHidden { pointerIdle.moved(at: CACurrentMediaTime()) }
            }
            if handlePress(press) {
                consumedPresses.insert(press.type)
            } else {
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        releaseArrows(presses)
        if presses.contains(where: { $0.type == .select }) { releaseFreezeUnlessClicking() }
        let unhandled = presses.filter { consumedPresses.remove($0.type) == nil }
        if !unhandled.isEmpty { super.pressesEnded(unhandled, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        releaseArrows(presses)
        if presses.contains(where: { $0.type == .select }) { releaseFreezeUnlessClicking() }
        let unhandled = presses.filter { consumedPresses.remove($0.type) == nil }
        if !unhandled.isEmpty { super.pressesCancelled(unhandled, with: event) }
    }

    /// Returns true when the browser handled the press (so Menu doesn't exit the app).
    private func handlePress(_ press: UIPress) -> Bool {
        let type = press.type
        guard let tab = currentTab else { return false }
        if isPicking {
            switch type {
            case .menu:
                stopElementPicker()
                toast.show(String(localized: "Hide an Element stopped"))
                return true
            case .upArrow, .downArrow:
                Task { _ = await tab.evaluatePicker(type == .upArrow ? ElementPicker.parent : ElementPicker.child) }
                return true
            default:
                break
            }
        }
        // The toolbar has focus: the focus engine moves along it, and Down takes focus back to the
        // page (on the start page the focus engine takes it into the shelves).
        if isToolbarFocused, type != .menu {
            guard type == .downArrow, !isStartPageVisible, !TestMode.downAsSwipe else { return false }
            applyToolbar(toolbar.handle(.down, now: CACurrentMediaTime()))
            return true
        }
        // The sidebar has focus: the focus engine moves along it. Its arrows reached the page here
        // as well and walked the highlight under the sidebar (simulator, 2026-11-15).
        if toolbar.state == .expandedWithSidebar,
            Self.linkDirection(of: type) != nil || type == .pageUp || type == .pageDown
        {
            return false
        }
        // tvOS's copies of a game controller's input that the browser takes itself, or that a
        // page's game owns (`GamepadPresses`).
        if type == .menu, dropsGamepadCopy(.back) { return true }
        if Self.linkDirection(of: type) != nil, gamepadOnPage, dropsGamepadCopy(.arrow) { return true }
        switch type {
        case .menu:
            if back(in: tab) { return true }
            return backOnFirstPage(of: tab)
        case .upArrow, .downArrow, .leftArrow, .rightArrow, .pageUp, .pageDown:
            guard !isPageCovered, let scrollView = tab.webView?.scrollView else { return false }
            // Arrow buttons move the pointer only where nothing else can (Clicks Only) and the
            // grab in Drag mode; with the thumb moving the pointer they scroll what is under it
            // (`ArrowPress`, owner 2026-11-08). Page Up and Page Down always jump.
            let arrow = ArrowPress.action(
                isDragging: mode == .drag,
                arrowsMovePointer: settings.arrowButtons == .movePointer, touchMovesPointer: touchMovesPointer,
                smartFocus: isSmartFocus, keyMode: isKeyMode)
            // Over a video in full screen, Left and Right skip it 10 s, as in the TV app (C19).
            if let seconds = MediaSeek.arrowSkip(
                Self.linkDirection(of: type), arrow: arrow, videoFullScreen: isVideoFullScreen(tab))
            {
                heldVideoSkip = (press, MediaSeek.HeldSkip(seconds: seconds, at: CACurrentMediaTime()))
                skipScreenVideo(in: tab, by: seconds)
                return true
            }
            if arrow == .movePointer, type != .pageUp, type != .pageDown {
                beginArrowMove(press)
                return true
            }
            if arrow == .moveRing, let direction = Self.linkDirection(of: type) {
                beginLinkArrow(press, direction: direction)
                return true
            }
            // Keyboard mode: the arrow is the page's; Page Up and Page Down still jump.
            if arrow == .sendKey, let direction = Self.linkDirection(of: type) {
                beginKey(press, key: PageKey(direction))
                return true
            }
            // Up, with the page already at its top, raises the toolbar instead of jumping
            // (DESIGN.md, When the toolbar shows); a jump that reaches the top raises nothing.
            if type == .upArrow, isPageViewAtTop {
                let page = scrollView.bounds.size
                Task {
                    if await isScrollerAtTop() {
                        raiseToolbarFromUp()
                    } else {
                        jumpScroll(share: CGPoint(x: 0, y: -0.6), page: page)
                    }
                }
                return true
            }
            // Left with the page at its leading edge opens the sidebar, as in the TV app.
            if type == .leftArrow, isPageViewAtLeft, toolbar.state == .hidden || toolbar.state == .pill {
                openSidebarFromLeftEdge()
                return true
            }
            // The jump is a share of what scrolls: the screen for the page, the element's box for a
            // scrolling element under the anchor.
            let page = scrollView.bounds.size
            let share: CGPoint
            switch type {
            case .upArrow: share = CGPoint(x: 0, y: -0.6)
            case .downArrow: share = CGPoint(x: 0, y: 0.6)
            case .pageUp: share = CGPoint(x: 0, y: -0.9)
            case .pageDown: share = CGPoint(x: 0, y: 0.9)
            case .leftArrow: share = CGPoint(x: -0.5, y: 0)
            default: share = CGPoint(x: 0.5, y: 0)
            }
            jumpScroll(share: share, page: page)
            return true
        default:
            return false
        }
    }

    /// Back over a page, up to the tab's first page: what Back on the Siri Remote does before
    /// `backOnFirstPage`. The expanded toolbar collapses first, unless Back itself raised it. The
    /// phone's Back stops here, so it never closes a tab or leaves the app (owner, 2026-11-07).
    /// False when there was nothing to do.
    @discardableResult
    func back(in tab: BrowserTab) -> Bool {
        if isToolbarRaisedOverPage, toolbar.raisedBy != .back {
            applyToolbar(toolbar.handle(.back, now: CACurrentMediaTime()))
            return true
        }
        if isPicking {
            stopElementPicker()
            toast.show(String(localized: "Hide an Element stopped"))
            return true
        }
        // The lens is the last thing turned on over the page: Back ends it before going anywhere.
        if magnifierTab === tab, !magnifier.isHidden {
            endMagnifier("Back")
            return true
        }
        if let webView = tab.webView, webView.fullscreenState != 0 {
            webView.exitFullscreen()
            return true
        }
        if inPageVideoTab === tab {
            inPageVideoTab = nil
            tab.webView?.reachesScreenEdges = false
            tab.runVideo(PageScripts.unfillVideo)
            return true
        }
        // The PDF reader closes onto the page its link was on.
        if tab.document != nil {
            tab.closeDocument(showingPage: true)
            return true
        }
        if let failure = tab.failure, !failure.isStopped, tab.hasPageBehindFailure {
            // The error screen is over the page the tab showed before the address that failed.
            tab.dismissLoadFailure()
            return true
        }
        if isStartPageVisible {
            return tab.resumeFromStartPage()
        }
        if mode == .drag {
            endGrab()
            return true
        }
        if tab.canGoBack || tab.webView?.canGoBack == true {
            let backsToLeave = tab.navigationTree.siteExit?.backs
            tab.goBack()
            showLeaveSiteHintIfDue(backsToLeave: backsToLeave)
            return true
        }
        return false
    }

    /// "To leave this site at once…", once per profile, on a Back that walks a site's own pages
    /// with more of them behind it (`LeaveSiteHint`, `TeachingHint.leaveSiteFromTabHistory`).
    private func showLeaveSiteHintIfDue(backsToLeave: Int?) {
        guard
            LeaveSiteHint.mayShow(
                backsToLeave: backsToLeave, isGuest: ProfileContext.current.isGuest,
                isLocked: ProfileLockState.isLocked),
            TeachingHintStore.takeFirstTime(.leaveSiteFromTabHistory)
        else { return }
        let text = String(
            localized: "To leave this site at once, hold Select on Back in the toolbar, then Leave This Site")
        toast.show(text, for: MotionToken.hintVisible.value)
    }

    /// The phone's Back over the page: the raised toolbar goes whatever raised it, since the phone's
    /// Back never leaves the app; then as `back(in:)`.
    @discardableResult
    func phoneBack(in tab: BrowserTab) -> Bool {
        if isToolbarRaisedOverPage {
            applyToolbar(toolbar.handle(.down, now: CACurrentMediaTime()))
            return true
        }
        return back(in: tab)
    }

    /// The Siri Remote's Back once nothing in the page took it (`BackPress`): the tab that opened
    /// this one, the toolbar, the previous tab for an empty one, or tvOS, which leaves the app.
    private func backOnFirstPage(of tab: BrowserTab) -> Bool {
        let opener = tabManager.opener(of: tab)
        let press = BackPress.action(
            toolbar: toolbar.state, raisedBy: toolbar.raisedBy, isEmptyTab: tab.isStartPage,
            canGoBack: tab.canGoBack || tab.webView?.canGoBack == true, hasOpener: opener != nil,
            hasOtherTabs: tabManager.tabs.count > 1)
        PressLog.note("Back on a first page: \(press)")
        let now = CACurrentMediaTime()
        switch press {
        case .closeSidebar, .collapseToolbar:
            applyToolbar(toolbar.handle(.back, now: now))
        case .goBack:
            tab.goBack()
        case .returnToOpener:
            guard let opener else { return false }
            tabManager.close(tab, returningTo: opener)
        case .raiseToolbar:
            applyToolbar(toolbar.handle(.backOnFirstPage, now: now))
        case .closeTab:
            tabManager.closeReturningToPrevious(tab)
        case .leaveApp:
            return false
        }
        return true
    }

    /// Select came up. Its tap fires around now; if no click has started a moment later (a hold,
    /// or a press the tap did not take), the pointer is free again. A click releases it itself.
    private func releaseFreezeUnlessClicking() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, !self.isClickInFlight else { return }
            self.pointerFreeze.release()
        }
    }

    /// An arrow press moves the pointer one step at once; held, `tick` glides it on. Every new
    /// press starts over from a step, even while another arrow is still held (a keyboard's
    /// diagonal, or a release that arrives late): on the TV, taps that followed a held arrow
    /// otherwise went on at the held arrow's full speed.
    private func beginArrowMove(_ press: UIPress) {
        // The thumb that pushed the edge may have slid on the surface on the way down: put the
        // pointer back where it was before the arrow moves it.
        let undo = arrowTouchGuard.arrowBegan(at: CACurrentMediaTime())
        if undo != .zero { moveCursor(by: CGPoint(x: undo.dx, y: undo.dy)) }
        heldArrows.began(press, kind: press.type)
        arrowHoldStart = CACurrentMediaTime()
        arrowTravelled = PointerKeys.distance(heldFor: 0, scale: arrowScale)
        moveCursor(along: arrowDirection, by: arrowTravelled)
    }

    private func releaseArrows(_ presses: Set<UIPress>) {
        if let held = heldLinkArrow, presses.contains(held.press) { heldLinkArrow = nil }
        if let held = heldKey, presses.contains(held.press) { endKey() }
        if let held = heldVideoSkip, presses.contains(held.press) { heldVideoSkip = nil }
        var released = false
        for press in presses where heldArrows.ended(press) { released = true }
        if released { arrowTouchGuard.arrowsReleased(at: CACurrentMediaTime()) }
    }

    /// Lets go of every held arrow whose release never reached the browser: UIKit says the press
    /// has ended (or the press object now stands for another button), or a screen came up over
    /// the page, which then gets the release. Without this the pointer glided on for good
    /// after quick taps on the clickpad's edge (docs/bugs/2026-11-07-pointer-glide.md).
    private func releaseLostArrows(all: Bool = false) {
        guard !heldArrows.isEmpty else { return }
        let dropped: Int
        if all {
            dropped = heldArrows.kinds.count
            heldArrows.removeAll()
        } else {
            dropped = heldArrows.reconcile { press, kind in
                press.type == kind && press.phase != .ended && press.phase != .cancelled
            }
        }
        guard dropped > 0 else { return }
        if heldArrows.isEmpty { arrowTouchGuard.arrowsReleased(at: CACurrentMediaTime()) }
        Diagnostics.log(.input, "An arrow's release never arrived\(all ? " (a screen came up)" : ""); let go of it")
    }

    /// Whether a swipe moves the pointer (the page's mode is Pointer). Never under VoiceOver,
    /// which gets smart focus.
    private var touchMovesPointer: Bool { pageMode == .pointer }

    /// Pointer Speed, with Normal (1.6) as 1.
    private var arrowScale: Double { settings.cursorSpeed / 1.6 }

    private var arrowDirection: CGVector {
        PointerKeys.direction(
            up: heldArrows.contains(.upArrow), down: heldArrows.contains(.downArrow),
            left: heldArrows.contains(.leftArrow), right: heldArrows.contains(.rightArrow))
    }

    private func moveCursor(along direction: CGVector, by distance: Double) {
        moveCursor(by: CGPoint(x: direction.dx * distance, y: direction.dy * distance))
    }

    // MARK: Smart focus

    /// The page's mode (`PageMode.resolve`): smart focus under VoiceOver; else what a held Select
    /// switched this page to, its site's Pointer Mode, or the profile's (Settings > Siri Remote >
    /// Pointer Mode, smart focus unless changed).
    private var pageMode: PointerMode {
        PageMode.resolve(
            voiceOver: UIAccessibility.isVoiceOverRunning, page: currentTab?.pagePointer, site: sitePointer,
            profile: settings.pointerMode)
    }

    /// The Pointer Mode of the page's site, nil when it has none (`refreshSitePointer`).
    private var sitePointer: PointerMode?

    /// The mode VoiceOver hears with the page (the pill draws none): nothing for smart focus, the
    /// default (DESIGN.md: no mode is shown), else the same names as Pointer Mode's, and Drag.
    private var modeName: String {
        switch mode {
        case .normal: pageMode == .smartFocus ? "" : pageMode.localizedName
        case .drag: String(localized: "Drag", comment: "Input mode")
        }
    }

    /// Smart focus: the pointer is hidden and the arrows and swipes move
    /// the highlight (`LinkNavigation`). Drag mode is not, whatever the page's mode.
    private var isSmartFocus: Bool { mode == .normal && pageMode == .smartFocus }

    /// Keyboard mode (C7, `PageKey`): no pointer and no highlight; the arrows, the swipes and Select
    /// are keys for the page. Play/Pause and Back stay the browser's, and a held Select switches
    /// the page to the pointer.
    private var isKeyMode: Bool { mode == .normal && pageMode == .keys }

    /// How keys reach the page: WebKit's own presses with Trusted Clicks on, else the script.
    private var keyDelivery: KeyDelivery {
        KeyDelivery.route(trustedInput: settings.trustedClicks, webKitCanPress: WebKitRuntime.keyInteraction != nil)
    }

    /// Sends one stroke of `key` to the shown page (`BrowserTab.sendKey`). Enter counts as the
    /// viewer's click, for what it starts (This Site > Autoplay).
    private func sendKey(_ key: PageKey, _ stroke: KeyStroke) {
        guard let tab = currentTab, !isPageCovered else { return }
        if key == .enter { tab.noteUserClick() }
        tab.sendKey(key, stroke, delivery: keyDelivery)
    }

    /// An arrow in Keyboard mode: its keydown now; held, `repeatHeldKey` repeats it.
    private func beginKey(_ press: UIPress, key: PageKey) {
        if heldKey != nil { endKey() }
        heldKey = (press, KeyRepeat(key: key, at: CACurrentMediaTime()))
        sendKey(key, .down)
    }

    /// The held arrow's keyup.
    private func endKey() {
        guard let held = heldKey else { return }
        heldKey = nil
        sendKey(held.rule.key, .up)
    }

    /// Repeats the held arrow's key every `KeyRepeat.interval` once held `KeyRepeat.delay`. A
    /// release that never arrived (the press ended, a screen came up, the page left Keyboard mode)
    /// sends its keyup, so the page never keeps a key down.
    private func repeatHeldKey(at now: CFTimeInterval) {
        guard let held = heldKey else { return }
        if presentedViewController != nil || isPageCovered || !isKeyMode || held.press.phase == .ended
            || held.press.phase == .cancelled
        {
            endKey()
            return
        }
        if heldKey?.rule.due(at: now) == true { sendKey(held.rule.key, .repeatDown) }
    }

    /// Shows or hides what smart focus draws after the mode or the setting changed: the pointer
    /// goes, and the ring comes onto the element nearest where the pointer was; leaving smart
    /// focus hides the ring and brings the pointer back where the ring was.
    /// `placeRing` false leaves the ring for later: a page that has just committed has nothing to
    /// put it on yet (`needsFirstHighlight`).
    private func applySmartFocus(placeRing: Bool = true) {
        let on = isSmartFocus && !isPageCovered
        // Keyboard mode has no pointer either.
        let noPointer = (isSmartFocus || isKeyMode) && !isPageCovered
        UIView.animate(withDuration: 0.2) {
            self.cursor.alpha = noPointer ? 0 : 1
        }
        if on {
            if placeRing, !linkRing.isShown { moveLinkFocus(nil) }
        } else {
            linkRing.hide()
            visionFocus = nil
            heldLinkArrow = nil
            pendingLinkMoves.removeAll()
        }
        syncContent()
    }

    private static func linkDirection(of type: UIPress.PressType) -> LinkDirection? {
        switch type {
        case .upArrow: .up
        case .downArrow: .down
        case .leftArrow: .left
        case .rightArrow: .right
        default: nil
        }
    }

    /// An arrow in smart focus: the ring moves at once; held, it moves on (`repeatHeldLinkArrow`).
    private func beginLinkArrow(_ press: UIPress, direction: LinkDirection) {
        linkSwipe.begin()
        linkUpMayRaiseToolbar = isPageViewAtTop
        linkLeftMayOpenSidebar = isPageViewAtLeft
        let now = CACurrentMediaTime()
        heldLinkArrow = (press, direction, now, now)
        moveLinkFocus(direction)
    }

    /// A held arrow moves the ring again every `linkRepeatInterval` once held `linkRepeatDelay`,
    /// one move at a time. A release that never arrived (the press ended, or a screen came up)
    /// lets go of it, as `releaseLostArrows` does for the pointer.
    private func repeatHeldLinkArrow(at now: CFTimeInterval) {
        guard let held = heldLinkArrow else { return }
        if presentedViewController != nil || isPageCovered || !isSmartFocus || held.press.phase == .ended
            || held.press.phase == .cancelled
        {
            heldLinkArrow = nil
            return
        }
        guard now - held.since > linkRepeatDelay, now - held.last > linkRepeatInterval, !isLinkMoveInFlight else {
            return
        }
        heldLinkArrow?.last = now
        moveLinkFocus(held.direction)
    }

    /// Moves the ring `direction`, or with nil onto the element on screen nearest the hidden
    /// pointer (entering smart focus, or Select with no ring). With `first` (a page that just
    /// opened) it goes to the element on screen nearest the screen's top leading corner instead,
    /// where reading starts (on a news list the site's logo, not the third story), and the page
    /// does not scroll for it. The page is asked for what can be reached each time, so a page
    /// that changed since is read afresh. One move at a time.
    private func moveLinkFocus(_ direction: LinkDirection?, first: Bool = false) {
        guard isSmartFocus, !isPageCovered, presentedViewController == nil, let tab = currentTab,
            let webView = tab.webView
        else { return }
        guard !isLinkMoveInFlight else {
            if pendingLinkMoves.count < 2 { pendingLinkMoves.append(direction) }
            return
        }
        isLinkMoveInFlight = true
        let url = tab.url
        let pointer = first ? CGPoint(x: view.bounds.minX, y: view.bounds.minY) : cursor.hotspot
        Task { [weak self] in
            let scan = await tab.scanLinks()
            guard let self else { return }
            if let scan, tab === self.currentTab, tab.url == url, self.isSmartFocus,
                self.presentedViewController == nil
            {
                await self.applyLinkMove(
                    direction, scan: scan, tab: tab, webView: webView, pointer: pointer, scrolls: !first)
            }
            self.isLinkMoveInFlight = false
            if !self.pendingLinkMoves.isEmpty { self.moveLinkFocus(self.pendingLinkMoves.removeFirst()) }
        }
    }

    private func applyLinkMove(
        _ direction: LinkDirection?, scan: BrowserTab.LinkScan, tab: BrowserTab, webView: BrowserWebView,
        pointer: CGPoint, scrolls: Bool
    ) async {
        let viewport = CGRect(origin: .zero, size: scan.viewport)
        let rects = scan.candidates.map(\.rect)
        let page = pagePoint(for: pointer, in: webView)
        let pointerInViewport = CGPoint(x: page.x - scan.scroll.x, y: page.y - scan.scroll.y)
        // The ring's element, if its frame still lists it.
        let current = linkFocus.flatMap { focus in
            focus.tab === tab
                ? scan.candidates.firstIndex(where: { $0.isCurrent && Self.sameOwner($0.owner, focus.candidate.owner) })
                : nil
        }
        // Text in Pictures: the drawn labels a reading still good for the screen found, after the
        // page's own targets (`pictureTargets`; nil when there is no such reading). The ring may
        // be on one of them.
        let held = pictureTargets(tab: tab, webView: webView, scan: scan)
        var drawn = held ?? []
        let index: Int?
        if let direction {
            func step(_ drawn: [(line: VisionText.Line, rect: CGRect)]) -> LinkNavigation.Step {
                let all = rects + drawn.map(\.rect)
                let onDrawn = visionFocus.flatMap { focus in
                    focus.tab === tab ? drawn.firstIndex { $0.line == focus.line }.map { rects.count + $0 } : nil
                }
                let skip = current ?? onDrawn
                // From the ring's element while it is on screen, else from where the ring was last seen.
                var origin = CGRect(origin: pointerInViewport, size: .zero)
                if let skip, viewport.intersects(all[skip]) { origin = all[skip] }
                return LinkNavigation.step(
                    from: origin, direction: direction, candidates: all, viewport: viewport, skip: skip,
                    players: scan.candidates.map(\.isPlayer) + drawn.map { _ in false })
            }
            var result = step(drawn)
            // With no reading for this screen yet: read the text drawn on screen when a picture
            // of its own lies that way and nothing the page lists comes before it
            // (`VisionText.worthReading`), then move among both.
            if held == nil, settings.pictureText {
                var origin = CGRect(origin: pointerInViewport, size: .zero)
                if let current, viewport.intersects(rects[current]) { origin = rects[current] }
                let next: CGRect? = if case .focus(let found) = result { rects[found] } else { nil }
                if VisionText.worthReading(
                    pictures: scan.pictures, reachable: rects, from: origin, direction: direction, before: next)
                {
                    drawn = await readPictureTargets(tab: tab, webView: webView, scan: scan)
                    guard tab === currentTab, isSmartFocus, presentedViewController == nil else { return }
                    if !drawn.isEmpty { result = step(drawn) }
                }
            }
            switch result {
            case .focus(let found):
                // A move made: a held arrow or a long swipe that reaches the top later stops there.
                linkUpMayRaiseToolbar = false
                linkLeftMayOpenSidebar = false
                if found >= rects.count { return focusDrawn(drawn[found - rects.count].line, tab: tab) }
                index = found
            case .scroll:
                // Nothing above, and the press or swipe began with the page and what scrolls under
                // the highlight already at the top: Up raises the toolbar (DESIGN.md, When the
                // toolbar shows). A move that scrolled to the top on the way stops there.
                if direction == .up, linkUpMayRaiseToolbar, isPageViewAtTop, await isScrollerAtTop() {
                    linkUpMayRaiseToolbar = false
                    raiseToolbarFromUp()
                    return
                }
                // Left with nothing that way, begun at the page's leading edge: the sidebar.
                if direction == .left, linkLeftMayOpenSidebar, isPageViewAtLeft {
                    linkLeftMayOpenSidebar = false
                    openSidebarFromLeftEdge()
                    return
                }
                linkUpMayRaiseToolbar = false
                linkLeftMayOpenSidebar = false
                jumpScroll(share: LinkNavigation.scrollShare(direction), page: webView.scrollView.bounds.size)
                scheduleLinkRefresh(after: 0.45)
                return
            }
        } else {
            index = LinkNavigation.nearest(
                to: pointerInViewport, candidates: rects, visible: scan.candidates.map { !$0.isHidden })
            // Nothing the page lists on screen: the nearest label drawn there, if any.
            // Not for the highlight a page gets as it opens: it is still settling (its zoom
            // changed under the first reading, simulator, 2026-11-16), and a page with nothing
            // to reach should not cost a reading per page opened.
            if index == nil, scrolls, settings.pictureText,
                VisionText.worthReading(pictures: scan.pictures, reachable: rects, from: .zero, direction: nil)
            {
                if held == nil { drawn = await readPictureTargets(tab: tab, webView: webView, scan: scan) }
                guard tab === currentTab, isSmartFocus, presentedViewController == nil else { return }
                if let near = LinkNavigation.nearest(
                    to: pointerInViewport, candidates: drawn.map(\.rect), visible: drawn.map { _ in true })
                {
                    return focusDrawn(drawn[near].line, tab: tab)
                }
            }
        }
        guard let index else { return }
        followLinkHover(onto: scan.candidates[index], tab: tab)
        linkFocusHeld = Self.held(by: index, rects: rects, scroll: scan.scroll)
        await focusLink(scan.candidates[index], tab: tab, webView: webView, scrolls: scrolls)
    }

    // MARK: Text in Pictures

    /// The drawn labels of the last reading (`visionReading`), when it still holds for the screen
    /// as it is: each line in screen points and in `scan`'s viewport pixels, for `LinkNavigation`.
    /// Nil when there is no such reading, or Text in Pictures is off; empty when the reading
    /// found nothing, so the screen is not read again for every press.
    private func pictureTargets(
        tab: BrowserTab, webView: BrowserWebView, scan: BrowserTab.LinkScan
    ) -> [(line: VisionText.Line, rect: CGRect)]? {
        guard settings.pictureText, let reading = visionReading,
            reading.holds(
                tab: tab.id, url: tab.url, offset: webView.scrollView.contentOffset, zoom: webView.scrollView.zoomScale,
                time: CACurrentMediaTime())
        else { return nil }
        return reading.lines.map { line in
            let topLeft = pagePoint(for: line.rect.origin, in: webView)
            let bottomRight = pagePoint(for: CGPoint(x: line.rect.maxX, y: line.rect.maxY), in: webView)
            let rect = CGRect(
                x: topLeft.x - scan.scroll.x, y: topLeft.y - scan.scroll.y, width: bottomRight.x - topLeft.x,
                height: bottomRight.y - topLeft.y)
            return (line, rect)
        }
    }

    /// Reads the text on the page's snapshot (`PageTextRecognizer`, about a second) and keeps the
    /// labels drawn in `scan`'s pictures that no listed target covers (`VisionText.targets`) as
    /// `visionReading`, in memory only. Nothing is logged, kept on disk or sent, in any tab. A
    /// reading the screen moved away from meanwhile is dropped.
    private func readPictureTargets(
        tab: BrowserTab, webView: BrowserWebView, scan: BrowserTab.LinkScan
    ) async -> [(line: VisionText.Line, rect: CGRect)] {
        let scrollView = webView.scrollView
        let offset = scrollView.contentOffset
        let zoom = scrollView.zoomScale
        let url = tab.url
        // One pixel per point: Vision found the same lines at 1920 × 1080 as at 3840 × 2160, from a
        // snapshot a quarter of the size.
        let scale = max(webView.traitCollection.displayScale, 1)
        isReadingPictures = true
        let report = await PageTextRecognizer.run(webView, fast: false, width: webView.bounds.width / scale)
        isReadingPictures = false
        guard let report,
            tab === currentTab, tab.url == url, scrollView.contentOffset == offset, scrollView.zoomScale == zoom
        else { return [] }
        let toScreen = { (rect: CGRect) in
            self.screenRect(forPage: rect.offsetBy(dx: scan.scroll.x, dy: scan.scroll.y), in: webView)
        }
        let lines = report.lines.map { line in
            var onScreen = line
            onScreen.rect = webView.convert(line.rect, to: view)
            return onScreen
        }
        let targets = VisionText.targets(
            lines, pictures: scan.pictures.map(toScreen), reachable: scan.candidates.map { toScreen($0.rect) },
            screen: view.bounds)
        visionReading = VisionText.Reading(
            tab: tab.id, url: url, offset: offset, zoom: zoom, time: CACurrentMediaTime(), lines: targets)
        return pictureTargets(tab: tab, webView: webView, scan: scan) ?? []
    }

    /// Puts the ring on a drawn label: no element holds it, so the ring and the hidden pointer go
    /// to its box on screen, and Select clicks its middle (`activateLink`).
    private func focusDrawn(_ line: VisionText.Line, tab: BrowserTab) {
        linkFocus = nil
        linkFocusSerial += 1
        linkHover = .none
        linkFocusHeld = []
        visionFocus = (tab, tab.url, line)
        linkRing.show(around: line.rect, name: line.text, animated: true)
        placeLinkPointer(on: line.rect)
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: line.text)
        }
    }

    /// Whether the ring's drawn label is still where the reading saw it: same page, scroll and zoom.
    private func drawnFocusHolds(_ tab: BrowserTab, webView: BrowserWebView) -> Bool {
        guard let focus = visionFocus, focus.tab === tab, Self.samePage(focus.url, tab.url), let reading = visionReading
        else {
            return false
        }
        return reading.shows(
            tab: tab.id, url: tab.url, offset: webView.scrollView.contentOffset, zoom: webView.scrollView.zoomScale)
    }

    /// Select on a drawn label: a click at its middle, where the hidden pointer is. There is no
    /// element to hover or follow. The picture may change under the click (a game's next menu),
    /// so the next move reads it again; the ring stays, and a second Select clicks again.
    private func activateDrawn(tab: BrowserTab, webView: BrowserWebView) {
        guard drawnFocusHolds(tab, webView: webView), let focus = visionFocus, view.bounds.intersects(focus.line.rect)
        else {
            clearLinkFocus()
            moveLinkFocus(nil)
            return
        }
        placeLinkPointer(on: focus.line.rect)
        performClick()
        visionReading?.expire()
    }

    /// The ring is moving onto `candidate`. After Select's hover opened a menu, WebKit's mouse
    /// follows it on the trigger and among the targets that appeared, so the menu stays open
    /// while the arrows walk it; anywhere else the mouse leaves the page (`hoverPoint`) and the
    /// menu closes. Decided before the ring moves, so the mouse never visits the new element.
    private func followLinkHover(onto candidate: BrowserTab.LinkCandidate, tab: BrowserTab) {
        if case .menu(let hovered, _, let owner) = linkHover, hovered === tab, Self.sameOwner(owner, candidate.owner),
            candidate.isTrigger || candidate.appeared
        {
            return
        }
        linkHover = .none
    }

    private static func sameOwner(_ a: BrowserTab.LinkOwner, _ b: BrowserTab.LinkOwner) -> Bool {
        switch (a, b) {
        case (.main, .main): true
        case (.frame(_, let one), .frame(_, let other)): one == other
        default: false
        }
    }

    /// Puts the ring on `candidate`: the page scrolls its own boxes to show it, then the browser
    /// scrolls the page so it sits in the middle band (`LinkNavigation.safeArea`), and the ring and
    /// the hidden pointer go to it. Select then clicks there, through the usual click.
    private func focusLink(
        _ candidate: BrowserTab.LinkCandidate, tab: BrowserTab, webView: BrowserWebView, scrolls: Bool = true
    ) async {
        guard let shown = await tab.revealLink(candidate), tab === currentTab, isSmartFocus else { return }
        linkFocus = (tab, tab.url, candidate)
        visionFocus = nil
        linkFocusSerial += 1
        let screen = screenRect(forPage: shown.pageRect, in: webView)
        let delta =
            scrolls ? LinkNavigation.revealDelta(rect: screen, safe: LinkNavigation.safeArea(in: view.bounds)) : .zero
        let applied = delta == .zero ? .zero : scrollPageView(by: delta, animated: true)
        let ring = screen.offsetBy(dx: -applied.x, dy: -applied.y)
        linkRing.show(around: ring, corner: shown.corner, name: shown.name, animated: true)
        placeLinkPointer(on: ring)
        if UIAccessibility.isVoiceOverRunning, !shown.name.isEmpty {
            UIAccessibility.post(notification: .announcement, argument: shown.name)
        }
        if applied != .zero { scheduleLinkRefresh(after: 0.45) }
    }

    /// Select in smart focus: clicks the ring's element where it is now (it may have moved since
    /// the ring did), through the click the pointer uses, so fields open the keyboard prompt and
    /// frames from other origins get the click. With no ring on screen it only shows the ring:
    /// Select never acts on what the viewer cannot see highlighted. An arrow with nothing that
    /// way scrolls the page and the ring's element off screen; the next Select clicked where that
    /// element had been, on something else, with no ring drawn (owner's trial, 2026-11-14).
    /// Before the click, Select may hover the element first and stop there (`selectStopsAtHover`).
    private func activateLink() {
        if isReadingPictures { return }
        if visionFocus != nil, linkRing.isShown, let tab = currentTab, let webView = tab.webView {
            return activateDrawn(tab: tab, webView: webView)
        }
        guard let focus = linkFocus, linkRing.isShown, let tab = currentTab, focus.tab === tab,
            let webView = tab.webView
        else {
            moveLinkFocus(nil)
            return
        }
        // The page moved the ring a moment ago: this press may have been meant before it moved.
        if let moved = ringMovedByPage, moved.serial == linkFocusSerial,
            !LinkNavigation.selectActs(movedAt: moved.at, now: CACurrentMediaTime())
        {
            return
        }
        let serial = linkFocusSerial
        Task {
            let now = await tab.linkRect(of: focus.candidate)
            guard tab === currentTab, isSmartFocus, serial == linkFocusSerial, presentedViewController == nil else {
                return
            }
            guard let now else {
                // The element went away: show the ring on what is there now instead of clicking blind.
                clearLinkFocus()
                moveLinkFocus(nil)
                return
            }
            // A modal came up over the element: Select would land on its backdrop.
            if now.isOutsideModal {
                moveLinkFocusIntoModal()
                return
            }
            let ring = screenRect(forPage: now.pageRect, in: webView)
            guard view.bounds.intersects(ring) else {
                // Scrolled off screen since: the ring goes to what is there instead of a blind click.
                linkRing.hide()
                moveLinkFocus(nil)
                return
            }
            linkRing.show(around: ring, corner: now.corner, name: now.name, animated: true)
            placeLinkPointer(on: ring)
            if await selectStopsAtHover(on: focus.candidate, tab: tab, webView: webView, serial: serial) { return }
            guard tab === currentTab, isSmartFocus, serial == linkFocusSerial, presentedViewController == nil else {
                return
            }
            // The click's own move (`hoverBeforeClick`) puts the mouse here; it stays until the ring moves.
            if !isMouseOnRing { linkHover = .element(serial: serial) }
            performClick()
            followSelect(tab: tab, webView: webView, owner: focus.candidate.owner, serial: serial, page: now.pageRect)
        }
    }

    /// After Select clicked the ring's element, the page may put something else there. For
    /// about two seconds, unless the ring moves or the page goes (a new fragment keeps the page,
    /// as YouTube's `#searching` does): when the element went away and
    /// something took its place (`LinkNavigation.replacement`: a play poster the page replaced
    /// with its player), the ring moves onto it, so the next Select starts the film; when the
    /// element now holds targets it did not when the ring came (a player that showed its
    /// controls), the ring moves onto the new one nearest the hidden pointer, which sat on the
    /// element's middle (its play button). Second trial, 2026-11-15. When the element went away
    /// and neither applies, the ring goes to the target the page focused
    /// (`LinkNavigation.focusTaken`: a search box that opened a search bar at the top of the page;
    /// new-user walkthrough, 2026-12-17), else to what now lies under that middle
    /// (`LinkNavigation.successor`: a search button that became the search bar; first-time
    /// walkthrough, 2026-12-16). A ring moved this way takes Select only after
    /// `LinkNavigation.movedRingSettle`.
    private func followSelect(
        tab: BrowserTab, webView: BrowserWebView, owner: BrowserTab.LinkOwner, serial: Int, page: CGRect
    ) {
        let url = tab.url
        let held = linkFocusHeld
        Task {
            for wait in [0.4, 0.8, 1.6] {
                try? await Task.sleep(for: .seconds(wait))
                // A new fragment is the same page: YouTube's search box adds #searching.
                guard tab === currentTab, Self.samePage(tab.url, url), isSmartFocus, !isPageCovered,
                    presentedViewController == nil
                else { return }
                // An arrow moved the ring on: nothing to follow.
                if linkFocus != nil, linkFocusSerial != serial { return }
                guard !isLinkMoveInFlight else { continue }
                isLinkMoveInFlight = true
                let done = await followSelectOnce(
                    tab: tab, webView: webView, owner: owner, serial: serial, page: page, held: held)
                finishLinkMove()
                if done { return }
            }
        }
    }

    /// One look for `followSelect`; true when it is over (the ring moved, or the page went).
    private func followSelectOnce(
        tab: BrowserTab, webView: BrowserWebView, owner: BrowserTab.LinkOwner, serial: Int, page: CGRect,
        held: [CGRect]
    ) async -> Bool {
        guard let scan = await tab.scanLinks() else { return false }
        guard tab === currentTab, isSmartFocus, presentedViewController == nil else { return true }
        if linkFocus != nil, linkFocusSerial != serial { return true }
        let rects = scan.candidates.map(\.rect)
        let old = page.offsetBy(dx: -scan.scroll.x, dy: -scan.scroll.y)
        let current =
            linkFocus == nil
            ? nil : scan.candidates.firstIndex { $0.isCurrent && Self.sameOwner($0.owner, owner) }
        var index: Int?
        if current == nil { index = LinkNavigation.replacement(of: old, candidates: rects) }
        if index == nil {
            let inside = LinkNavigation.contained(
                in: current.map { rects[$0] } ?? old, candidates: rects, skip: current)
            let shown = LinkNavigation.added(
                inside.map { rects[$0].offsetBy(dx: scan.scroll.x, dy: scan.scroll.y) }, since: held
            ).map { inside[$0] }
            if !shown.isEmpty {
                let point = pagePoint(for: cursor.hotspot, in: webView)
                let pointer = CGPoint(x: point.x - scan.scroll.x, y: point.y - scan.scroll.y)
                index = LinkNavigation.nearest(
                    to: pointer, candidates: shown.map { rects[$0] },
                    visible: shown.map { !scan.candidates[$0].isHidden }
                ).map { shown[$0] }
            }
        }
        // The element went away and nothing took its place: the field the page focused (a search
        // box that opened a search bar elsewhere), else what the page put under the click (a
        // search button that became the search bar), so the next Select acts there.
        if index == nil, current == nil {
            let visible = scan.candidates.map { !$0.isHidden }
            index =
                LinkNavigation.focusTaken(focused: scan.candidates.map(\.isFocused), visible: visible)
                ?? LinkNavigation.successor(of: old, candidates: rects, visible: visible)
        }
        guard let index else { return false }
        followLinkHover(onto: scan.candidates[index], tab: tab)
        linkFocusHeld = Self.held(by: index, rects: rects, scroll: scan.scroll)
        await focusLink(scan.candidates[index], tab: tab, webView: webView)
        ringMovedByPage = (linkFocusSerial, CACurrentMediaTime())
        return true
    }

    /// A modal came up over the ring's element (a popup a page opens a moment after it loads,
    /// whose backdrop now covers the element): the ring moves into it, onto its `autofocus`
    /// element or the page's focus, else its first target (`LinkNavigation.modalStart`). The
    /// scan lists only what the modal holds. A move already asking the page tries again shortly.
    private func moveLinkFocusIntoModal() {
        guard isSmartFocus, !isPageCovered, presentedViewController == nil, let tab = currentTab,
            let webView = tab.webView
        else { return }
        guard !isLinkMoveInFlight else {
            scheduleLinkRefresh(after: 0.3)
            return
        }
        isLinkMoveInFlight = true
        let url = tab.url
        Task {
            defer { finishLinkMove() }
            guard let scan = await tab.scanLinks(), tab === currentTab, tab.url == url, isSmartFocus,
                presentedViewController == nil,
                let index = LinkNavigation.modalStart(
                    autofocus: scan.candidates.map(\.isAutofocus), visible: scan.candidates.map { !$0.isHidden })
            else { return }
            let rects = scan.candidates.map(\.rect)
            followLinkHover(onto: scan.candidates[index], tab: tab)
            linkFocusHeld = Self.held(by: index, rects: rects, scroll: scan.scroll)
            await focusLink(scan.candidates[index], tab: tab, webView: webView)
        }
    }

    /// What candidate `index` holds (`LinkNavigation.contained`), in page coordinates.
    private static func held(by index: Int, rects: [CGRect], scroll: CGPoint) -> [CGRect] {
        LinkNavigation.contained(in: rects[index], candidates: rects, skip: index).map {
            rects[$0].offsetBy(dx: scroll.x, dy: scroll.y)
        }
    }

    /// A move that asked the page is over: the next waiting press goes.
    private func finishLinkMove() {
        isLinkMoveInFlight = false
        if !pendingLinkMoves.isEmpty { moveLinkFocus(pendingLinkMoves.removeFirst()) }
    }

    /// Hover on Select (docs/bugs/2026-11-14-hover-menu-traps-down.md, rule A): the ring does not
    /// hover its element as it moves, so a `:hover` menu stays shut and the arrows pass it. Select
    /// on an element WebKit's mouse is not over first moves the mouse there, waits
    /// `LinkHover.settle` and asks the page again. True when Select stops there and clicks
    /// nothing: targets appeared on screen in the element's frame (a menu opened), and the mouse
    /// then follows the ring on the trigger and among them (`followLinkHover`); or the ring moved
    /// or the page went meanwhile. False when the click goes ahead: nothing appeared, the mouse
    /// was already there (the second Select on a trigger, an item of the open menu), Hover is
    /// off, or a move is still asking the page (its answer would mix with this one's).
    private func selectStopsAtHover(
        on candidate: BrowserTab.LinkCandidate, tab: BrowserTab, webView: BrowserWebView, serial: Int
    ) async -> Bool {
        guard canHover, !isMouseOnRing, !isLinkMoveInFlight else { return false }
        isLinkMoveInFlight = true
        defer { finishLinkMove() }
        func gone() -> Bool {
            tab !== currentTab || !isSmartFocus || serial != linkFocusSerial || presentedViewController != nil
        }
        let before = await tab.scanLinks(hoverBase: true)
        if gone() { return true }
        guard before != nil else { return false }
        linkHover = .element(serial: serial)
        let point = convert(cursor.hotspot, from: view, to: webView)
        hoverPacer.noteReported(point)
        await webView.hoverAsUser(.move(point))
        try? await Task.sleep(for: .seconds(LinkHover.settle))
        if gone() { return true }
        let after = await tab.scanLinks()
        if gone() { return true }
        guard let after else { return false }
        let items = after.candidates.filter { Self.sameOwner($0.owner, candidate.owner) }.map {
            LinkTargets.Item(rect: $0.rect, isHidden: $0.isHidden, appeared: $0.appeared)
        }
        guard LinkHover.opened(items, in: after.viewport) else { return false }
        linkHover = .menu(tab: tab, url: tab.url, owner: candidate.owner)
        return true
    }

    /// Whether WebKit's mouse is on the ring's element (`LinkHoverState`), so Select clicks at once.
    private var isMouseOnRing: Bool {
        switch linkHover {
        case .none: false
        case .element(let serial): serial == linkFocusSerial
        case .menu(let tab, let url, _): tab === currentTab && linkFocus?.tab === tab && tab.url == url
        }
    }

    /// Checks where the ring's element is now and moves the ring there: after a page change
    /// (`PageScripts.pageChanges`), a scroll, or a jump. An element that went away takes the ring with
    /// it; one scrolled off screen hides the ring, and the next arrow starts where it was.
    private func refreshLinkRing() {
        // A drawn label has no element to ask: the ring goes once the page scrolled or changed.
        if visionFocus != nil, let tab = currentTab, let webView = tab.webView {
            if isSmartFocus, !isPageCovered, drawnFocusHolds(tab, webView: webView) { return }
            visionFocus = nil
            linkRing.hide()
            return
        }
        guard isSmartFocus, !isPageCovered, let focus = linkFocus, let tab = currentTab, focus.tab === tab,
            let webView = tab.webView
        else { return }
        let serial = linkFocusSerial
        Task {
            let now = await tab.linkRect(of: focus.candidate)
            guard tab === currentTab, isSmartFocus, serial == linkFocusSerial, !isPageCovered else { return }
            guard let now else {
                clearLinkFocus()
                return
            }
            if now.isOutsideModal {
                moveLinkFocusIntoModal()
                return
            }
            let ring = screenRect(forPage: now.pageRect, in: webView)
            if view.bounds.intersects(ring) {
                linkRing.show(around: ring, corner: now.corner, name: now.name, animated: true)
                placeLinkPointer(on: ring)
            } else {
                linkRing.hide()
            }
        }
    }

    /// A tab shown again: the highlight goes back on the element it was on when the tab was left
    /// (`BrowserTab.leftLinkFocus`), as it does after the toolbar or the sidebar. An element that
    /// is gone, or a page that cannot say, gets the first highlight instead, as a page that opens.
    private func restoreLinkFocus(_ candidate: BrowserTab.LinkCandidate, url: URL?, in tab: BrowserTab) {
        linkFocus = (tab, url, candidate)
        linkFocusSerial += 1
        let serial = linkFocusSerial
        Task {
            let now = await tab.linkRect(of: candidate)
            guard tab === currentTab, serial == linkFocusSerial else { return }
            guard now != nil else {
                clearLinkFocus()
                needsFirstHighlight = true
                syncContent()
                return
            }
            refreshLinkRing()
        }
    }

    private func scheduleLinkRefresh(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.refreshLinkRing() }
    }

    /// Whether the ring's page is still the one shown: the same address, the fragment aside
    /// (`PopupGuard.sameAddress`). YouTube's search box adds #searching, and a page that writes its
    /// reading place into the fragment does so every few seconds; each took the ring away
    /// (2026-12-17). A new path or query is another page, `pushState` included. A Text in Pictures
    /// reading follows the same rule (`VisionText.Reading.shows`).
    private static func samePage(_ a: URL?, _ b: URL?) -> Bool {
        a == b || PopupGuard.sameAddress(a, b)
    }

    private func clearLinkFocus() {
        linkFocus = nil
        linkFocusSerial += 1
        linkRing.hide()
        visionFocus = nil
        // Another page or tab: the reading's text goes with it (a private tab's included).
        visionReading = nil
    }

    /// The hidden pointer goes to the middle of the ring's element (`LinkNavigation.aim`), so
    /// Select, Play/Pause held over a video and a held Select's grab all aim at it.
    private func placeLinkPointer(on rect: CGRect) {
        guard let point = LinkNavigation.aim(at: rect, screen: view.bounds.insetBy(dx: 4, dy: 4)) else { return }
        cursor.hotspot = point
    }

    /// Page rectangle `rect` (CSS pixels from the page's top left) on screen.
    private func screenRect(forPage rect: CGRect, in webView: BrowserWebView) -> CGRect {
        let topLeft = screenPoint(forPage: rect.origin, in: webView)
        let bottomRight = screenPoint(forPage: CGPoint(x: rect.maxX, y: rect.maxY), in: webView)
        return CGRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
    }

    // MARK: Remote input — touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, !isPageCovered, presentedViewController == nil, !isToolbarRaisedOverPage
        else {
            super.touchesBegan(touches, with: event)
            return
        }
        isTouching = true
        touchPointer.begin()
        linkSwipe.begin()
        lastTouchPoint = touch.location(in: view)
        lastTouchTimestamp = touch.timestamp
        // Smart focus: a swipe begun at the page's top or leading edge may raise the toolbar or
        // open the sidebar when nothing lies that way (`moveLinkFocus`).
        linkUpMayRaiseToolbar = isSmartFocus && isPageViewAtTop
        linkLeftMayOpenSidebar = isSmartFocus && isPageViewAtLeft
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, isTouching, let last = lastTouchPoint else {
            super.touchesMoved(touches, with: event)
            return
        }
        let point = touch.location(in: view)
        let delta = CGPoint(x: point.x - last.x, y: point.y - last.y)
        // A thumb on the clickpad's edge, pressing an arrow, must not also drag the pointer, nor
        // one pressing Select (until its click is sent). With Pointer Mode on Click Only, touch
        // never moves it.
        let now = CACurrentMediaTime()
        // Smart focus: a swipe of a fifth of the surface moves the ring once (`LinkSwipe`); not
        // while Select is down or an arrow holds the ring.
        if isSmartFocus || isKeyMode {
            lastTouchPoint = point
            lastTouchTimestamp = touch.timestamp
            guard !pointerFreeze.isFrozen(at: now), heldLinkArrow == nil, heldKey == nil else { return }
            guard let direction = linkSwipe.move(dx: Double(delta.x), dy: Double(delta.y)) else { return }
            // Keyboard mode: each step of a swipe is one press of that arrow.
            if isKeyMode { sendKey(PageKey(direction), .tap) } else { moveLinkFocus(direction) }
            return
        }
        if pointerFreeze.isFrozen(at: now) || !touchMovesPointer
            || !arrowTouchGuard.admits(dx: Double(delta.x), dy: Double(delta.y), at: now)
        {
            lastTouchPoint = point
            lastTouchTimestamp = touch.timestamp
            return
        }
        let dt = max(touch.timestamp - lastTouchTimestamp, 1.0 / 240.0)
        lastTouchPoint = point
        lastTouchTimestamp = touch.timestamp

        let move = touchPointer.move(
            dx: Double(delta.x), dy: Double(delta.y), dt: dt, multiplier: settings.cursorSpeed)
        if move != .zero {
            moveCursor(by: CGPoint(x: move.dx, y: move.dy))
            arrowTouchGuard.recordTouchMove(move, at: now)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isTouching else {
            super.touchesEnded(touches, with: event)
            return
        }
        endTouch()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isTouching else {
            super.touchesCancelled(touches, with: event)
            return
        }
        endTouch()
    }

    /// Tap to Click (`TapToClickInput`): the page takes a tap only with nothing over it, the
    /// toolbar down, as it takes touches (`touchesBegan`); its pointer mode, a drag and the page's
    /// own media (its reports, `isPlayingMedia`) decide what the tap does (`TapToClick.action`).
    /// Nil when the tap is for another screen.
    var tapScreen: TapToClick.Screen? {
        guard !isPageCovered, presentedViewController == nil, !isToolbarRaisedOverPage else { return nil }
        return .page(pageMode, isDragging: mode == .drag, isMediaPlaying: currentTab?.isPlayingMedia == true)
    }

    private func endTouch() {
        isTouching = false
        lastTouchPoint = nil
    }

    /// A pointer move from the phone's touchpad: as `moveCursor`, and a push against an edge
    /// scrolls the page there while pushes keep coming (`EdgePush`, Scroll at Screen Edges). On a
    /// page in smart focus it first shows the pointer for this page, as a held Select does: the
    /// touchpad is a pointer, and in smart focus the hidden pointer went back to the highlight
    /// each time the page changed, so the phone's next click landed on the highlighted element
    /// rather than where the phone had moved (the phone's e2e double click, stage 6c).
    func movePointerFromPhone(by delta: CGPoint) {
        if isSmartFocus || isKeyMode, !UIAccessibility.isVoiceOverRunning, let tab = currentTab {
            switchPage(tab, to: .pointer)
        }
        if settings.edgeScrolling {
            phoneEdgePush.move(
                from: cursor.hotspot, by: CGVector(dx: delta.x, dy: delta.y), in: view.bounds, at: CACurrentMediaTime())
        }
        moveCursor(by: delta)
    }

    func moveCursor(by move: CGPoint) {
        // Half speed while the lens shows (`Magnifier.speed`): the thumb, the arrows, the phone.
        let delta = magnifierTab != nil ? Magnifier.slowed(move) : move
        if magnifierTab != nil { magnifierNeedsRefresh = true }
        let bounds = view.bounds
        var point = cursor.hotspot
        point.x = max(bounds.minX + 4, min(bounds.maxX - 4, point.x + delta.x))
        point.y = max(bounds.minY + 4, min(bounds.maxY - 4, point.y + delta.y))
        cursor.hotspot = point
        hoverNeedsCheck = true
        lastPointerMove = CACurrentMediaTime()
        if pointerIdle.moved(at: lastPointerMove) { cursor.isResting = false }
        if mode == .drag { stepGrab() }
        grabIfHeldLinkMoved()
        if delta != .zero { lastPointerHeading = CGVector(dx: delta.x, dy: delta.y) }
        hasLookedForSnap = false
        snapTask?.cancel()
        snapTask = nil
    }

    /// Scrolls what is under the anchor (`scrollAnchorPoint`) by `delta` points: the phone's
    /// scroll; the arrows' jumps go through `jumpScroll`.
    /// The scrollable elements there take what they can, nearest first, and the rest goes to the
    /// page's scroll view, as a desktop wheel chains (`PageFunctions.scrollAlong`). With nothing
    /// scrollable there, or while the page does not answer, the page scrolls as before.
    func scroll(by delta: CGPoint, animated: Bool) {
        guard delta != .zero, let tab = currentTab, tab.webView != nil else { return }
        let now = CACurrentMediaTime()
        if needsScrollLookup(for: tab) { lookUpScrollAnchor() }
        if let started = scrollLookupStarted {
            // A page that has not said within 0.3 s what is under the anchor scrolls as a page.
            if now - started > 0.3 {
                flushAnchoredScrollToPage()
                scrollPageView(by: delta, animated: animated)
            } else {
                queueAnchoredScroll(delta, animated: animated)
            }
            return
        }
        guard let lookup = scrollLookup, lookup.tab === tab, case .page = lookup.holder else {
            queueAnchoredScroll(delta, animated: animated)
            if let started = scrollStepStarted, now - started > 0.5 {
                // The page is busy: its own scroll view moves rather than nothing at all.
                flushAnchoredScrollToPage()
            } else {
                sendAnchoredScroll()
            }
            return
        }
        scrollPageView(by: delta, animated: animated)
    }

    /// The point scrolls are aimed at: the pointer's position now.
    private var scrollAnchorPoint: CGPoint { cursor.hotspot }

    private func needsScrollLookup(for tab: BrowserTab) -> Bool {
        if scrollLookupStarted != nil { return false }
        let changed = scrollLookup.map { $0.tab !== tab || $0.url != tab.url } ?? true
        return ScrollRouting.needsLookup(
            anchor: scrollAnchorPoint, lookedUpAt: scrollLookup?.point, pageChanged: changed,
            stale: isScrollLookupStale)
    }

    /// Asks the page what scrolls under the anchor (`BrowserTab.lookUpScrollAnchor`); scrolls
    /// that come meanwhile wait, and go once it answers.
    private func lookUpScrollAnchor() {
        guard let tab = currentTab, let webView = tab.webView, !isPageCovered else {
            scrollLookup = nil
            return
        }
        let point = scrollAnchorPoint
        let page = pagePoint(for: point, in: webView)
        let url = tab.url
        scrollLookupStarted = CACurrentMediaTime()
        isScrollLookupStale = false
        Task { [weak self] in
            let holder = await tab.lookUpScrollAnchor(x: Double(page.x), y: Double(page.y))
            guard let self else { return }
            self.scrollLookupStarted = nil
            self.scrollLookup = (tab, url, point, holder)
            let jump = self.pendingJump
            self.pendingJump = nil
            guard tab === self.currentTab else { return }
            if let jump { self.jumpScroll(share: jump.share, page: jump.page) }
            if case .page = holder {
                self.flushAnchoredScrollToPage()
            } else {
                self.sendAnchoredScroll()
            }
        }
    }

    private func queueAnchoredScroll(_ delta: CGPoint, animated: Bool) {
        pendingAnchoredScroll.x += delta.x
        pendingAnchoredScroll.y += delta.y
        pendingAnchoredAnimated = pendingAnchoredAnimated || animated
    }

    private func flushAnchoredScrollToPage() {
        let delta = pendingAnchoredScroll
        pendingAnchoredScroll = .zero
        if delta != .zero { scrollPageView(by: delta, animated: pendingAnchoredAnimated) }
        pendingAnchoredAnimated = false
    }

    /// Sends the waiting scroll to the elements under the anchor, one step at a time; what they
    /// leave goes to the page's scroll view.
    private func sendAnchoredScroll() {
        guard scrollStepStarted == nil, pendingAnchoredScroll != .zero, let lookup = scrollLookup,
            let tab = currentTab, lookup.tab === tab, let webView = tab.webView
        else { return }
        let zoomScale = Double(webView.scrollView.zoomScale)
        let scale = zoomScale.isFinite && zoomScale > 0 ? zoomScale : 1
        let delta = pendingAnchoredScroll
        let animated = pendingAnchoredAnimated
        pendingAnchoredScroll = .zero
        pendingAnchoredAnimated = false
        scrollStepStarted = CACurrentMediaTime()
        let script = PageScripts.scrollStep(
            dx: Double(delta.x) / scale, dy: Double(delta.y) / scale, smooth: animated)
        Task { [weak self] in
            let answer = await tab.runScroll(script, in: lookup.holder)
            guard let self else { return }
            self.scrollStepStarted = nil
            guard tab === self.currentTab else { return }
            if let rest = ScrollRouting.rest(answer: answer, zoomScale: scale) {
                if rest.x != 0 || rest.y != 0 {
                    self.scrollPageView(by: CGPoint(x: rest.x, y: rest.y), animated: animated)
                }
                self.hoverNeedsCheck = true
            } else {
                // The elements are gone (the page changed them): look again on the next scroll.
                self.isScrollLookupStale = true
                self.scrollPageView(by: delta, animated: animated)
            }
            self.sendAnchoredScroll()
        }
    }

    /// An arrow's or Page Up's jump, `share` of what scrolls under the anchor: of
    /// `page` (the screen) for the page, of the element's box for a scrolling element
    /// (`PageScripts.scrollJump`). A jump that moves an element does not also jump the page.
    private func jumpScroll(share: CGPoint, page: CGSize) {
        let pageDelta = CGPoint(x: share.x * page.width, y: share.y * page.height)
        guard let tab = currentTab, tab.webView != nil else { return }
        if needsScrollLookup(for: tab) { lookUpScrollAnchor() }
        // The page has not said yet what scrolls under the anchor (the first arrow over a new
        // spot): the jump waits for its answer, at most a second, instead of going to the page.
        if let started = scrollLookupStarted, CACurrentMediaTime() - started < 1 {
            let waiting = pendingJump?.share ?? .zero
            pendingJump = (CGPoint(x: waiting.x + share.x, y: waiting.y + share.y), page)
            return
        }
        guard scrollLookupStarted == nil, let lookup = scrollLookup, lookup.tab === tab else {
            scrollPageView(by: pageDelta, animated: true)
            return
        }
        if case .page = lookup.holder {
            scrollPageView(by: pageDelta, animated: true)
            return
        }
        let script = PageScripts.scrollJump(fx: Double(share.x), fy: Double(share.y))
        Task { [weak self] in
            let answer = await tab.runScroll(script, in: lookup.holder)
            guard let self, tab === self.currentTab else { return }
            guard let rest = ScrollRouting.rest(answer: answer, zoomScale: 1) else {
                self.isScrollLookupStale = true
                self.scrollPageView(by: pageDelta, animated: true)
                return
            }
            let x = share.x != 0 ? pageDelta.x * CGFloat(rest.x / Double(share.x)) : 0
            let y = share.y != 0 ? pageDelta.y * CGFloat(rest.y / Double(share.y)) : 0
            if x != 0 || y != 0 { self.scrollPageView(by: CGPoint(x: x, y: y), animated: true) }
            self.hoverNeedsCheck = true
        }
    }

    /// Moves the page's own scroll view by `delta` points, within its range: the scroll of a page
    /// with nothing scrollable under the anchor, what a scrolling element left over, and the
    /// pointer pushed against a screen edge.
    @discardableResult
    private func scrollPageView(by delta: CGPoint, animated: Bool) -> CGPoint {
        guard let scrollView = currentTab?.webView?.scrollView else { return .zero }
        let inset = scrollView.adjustedContentInset
        let range = PageGeometry.scrollRange(
            contentSize: scrollView.contentSize, boundsSize: scrollView.bounds.size,
            inset: (inset.top, inset.left, inset.bottom, inset.right))
        let current = scrollView.contentOffset
        let target = CGPoint(
            x: max(range.min.x, min(range.max.x, current.x + delta.x)),
            y: max(range.min.y, min(range.max.y, current.y + delta.y)))
        if target == current { return .zero }
        if animated {
            UIView.animate(
                withDuration: 0.35, delay: 0, options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
            ) {
                scrollView.contentOffset = target
            } completion: { [weak self] _ in
                // The page has come to rest under the pointer.
                self?.hoverNeedsCheck = true
            }
        } else {
            scrollView.contentOffset = target
        }
        hoverNeedsCheck = true
        return CGPoint(x: target.x - current.x, y: target.y - current.y)
    }

    /// Top and Bottom in the page menu: the page's main scroll view, animated, to its first or last
    /// screen. A page that scrolls inside an element of its own (a chat log, say) is not moved.
    private func scrollPage(to edge: PageGeometry.Edge) {
        guard let scrollView = currentTab?.webView?.scrollView else { return }
        let inset = scrollView.adjustedContentInset
        let target = PageGeometry.offset(
            scrolledTo: edge, current: scrollView.contentOffset, contentSize: scrollView.contentSize,
            boundsSize: scrollView.bounds.size, inset: (inset.top, inset.left, inset.bottom, inset.right))
        scrollView.setContentOffset(target, animated: true)
        hoverNeedsCheck = true
    }

    @objc private func tick(_ link: CADisplayLink) {
        // Focus guard, twice a second (`restoreFocusIfLost`), whatever path lost it.
        if link.timestamp - lastFocusCheck > 0.5 {
            lastFocusCheck = link.timestamp
            restoreFocusIfLost()
        }
        if isOverPageFullscreen { keepWindowOverPageFullscreen() }
        followCoveringScreen()
        ProfileSwitch.openWaiting(in: self)
        focusShownTabIfLeftInToolbar()
        // A screen over the page gets the arrows' releases, so nothing it covers stays held.
        releaseLostArrows(all: presentedViewController != nil || isPageCovered)
        repeatHeldLinkArrow(at: link.timestamp)
        repeatHeldKey(at: link.timestamp)
        repeatHeldVideoSkip(at: link.timestamp)
        restPointerIfIdle(at: link.timestamp)
        updateMagnifier(at: link.timestamp)
        stepGamepad(at: link.timestamp, dt: link.targetTimestamp - link.timestamp)
        if let scrollView = currentTab?.webView?.scrollView,
            scrollSettle.rested(at: scrollView.contentOffset, now: link.timestamp)
        {
            settleFixedElements()
        }
        guard presentedViewController == nil, !isPageCovered else { return }
        let dt = max(link.targetTimestamp - link.timestamp, 1.0 / 120.0)

        // A held arrow glides the pointer on.
        if !heldArrows.isEmpty {
            let travelled = PointerKeys.distance(heldFor: link.timestamp - arrowHoldStart, scale: arrowScale)
            moveCursor(along: arrowDirection, by: travelled - arrowTravelled)
            arrowTravelled = travelled
        }

        // Edge scrolling: push the pointer against an edge to scroll that way.
        let stickMovesPointer = link.timestamp - lastStickMove < 0.1
        if (isTouching && touchMovesPointer) || !heldArrows.isEmpty || stickMovesPointer, settings.edgeScrolling {
            let margin: CGFloat = 70
            let bounds = view.bounds
            let p = cursor.hotspot
            var delta = CGPoint.zero
            let maxSpeed: CGFloat = 1800 * settings.scrollSpeed
            if p.y < bounds.minY + margin { delta.y = -maxSpeed * (1 - (p.y - bounds.minY) / margin) * dt }
            if p.y > bounds.maxY - margin { delta.y = maxSpeed * (1 - (bounds.maxY - p.y) / margin) * dt }
            if p.x < bounds.minX + margin { delta.x = -maxSpeed * (1 - (p.x - bounds.minX) / margin) * dt }
            if p.x > bounds.maxX - margin { delta.x = maxSpeed * (1 - (bounds.maxX - p.x) / margin) * dt }
            if delta != .zero {
                scrollPageView(by: delta, animated: false)
                // Pushing at an edge is using the pointer: it stays.
                pointerIdle.moved(at: link.timestamp)
                // The page moved under a held grab.
                if mode == .drag { stepGrab() }
            }
        }
        // The same from the phone's touchpad: its pushes against an edge (`EdgePush`).
        if settings.edgeScrolling {
            let push = phoneEdgePush.scroll(
                at: link.timestamp, dt: dt, pointer: cursor.hotspot, in: view.bounds,
                maxSpeed: 1800 * settings.scrollSpeed)
            if push != .zero {
                scrollPageView(by: CGPoint(x: push.dx, y: push.dy), animated: false)
                if mode == .drag { stepGrab() }
            }
        }

        // Snap to Links, once the pointer has come to rest after the user moved it.
        let now = link.timestamp
        // Not while the lens shows: the viewer aims at a target smaller than the snap's reach.
        if mode == .normal, !isSmartFocus, !isKeyMode, settings.snapToLinks, magnifierTab == nil, !hasLookedForSnap,
            !isTouching,
            heldArrows.isEmpty,
            !pointerFreeze.isFrozen(at: now),
            snapTask == nil, now - lastPointerMove > PointerMagnet.restDelay
        {
            hasLookedForSnap = true
            snapToNearbyLink()
        }

        // Adaptive pointer: check what's under the cursor at up to ~8 Hz, one query at a time.
        if mode == .normal, !isSmartFocus, !isKeyMode, hoverNeedsCheck, hoverTask == nil, now - lastHoverCheck > 0.12 {
            hoverNeedsCheck = false
            lastHoverCheck = now
            updateHover()
        }

        reportHover(at: now)
    }

    /// The page's fixed elements back where the screen shows them (`PageFunctions.settleFixed`), and
    /// the pointer's look at what it is over after that.
    private func settleFixedElements() {
        scrollSettle.settled()
        currentTab?.runPointer(PageScripts.settleFixed)
        hoverNeedsCheck = true
    }

    /// Hide Pointer When Idle (C3): fades the pointer after a few still seconds where it is the way
    /// to use the page (Pointer and Click Only), never in Drag mode or with anything over the page
    /// (`PointerIdle`). Held Select keeps it, so a hold never begins on a pointer about to fade.
    private func restPointerIfIdle(at now: CFTimeInterval) {
        let canHide =
            settings.hideIdlePointer && mode == .normal && (pageMode == .pointer || pageMode == .clicksOnly)
            && presentedViewController == nil && !isPageCovered && !isToolbarRaisedOverPage && !isSelectHeldDown
            && heldArrows.isEmpty && magnifierTab == nil
        if pointerIdle.tick(at: now, canHide: canHide) {
            Diagnostics.log(.input, "The pointer faded after \(pointerIdle.wait.formatted()) s without a move")
        }
        cursor.isResting = pointerIdle.isHidden
    }

    // MARK: Magnifier

    /// The page menu's Magnifier (C6): on, it shows the lens beside the pointer and the pointer
    /// moves at half speed; off, both end. A page in smart focus or Keyboard switches to the
    /// pointer for this page, as a held Select does: the lens follows the pointer. The menu closed
    /// onto the toolbar; the page takes focus, so the lens shows at once.
    private func toggleMagnifier(in tab: BrowserTab) {
        pageChosen()
        if magnifierTab === tab {
            endMagnifier("the page menu")
            return
        }
        guard !UIAccessibility.isVoiceOverRunning, tab.webView != nil else { return }
        if pageMode != .pointer, pageMode != .clicksOnly { switchPage(tab, to: .pointer) }
        magnifierTab = tab
        magnifierNeedsRefresh = true
        hasLookedForSnap = true
        snapTask?.cancel()
        snapTask = nil
        if pointerIdle.moved(at: CACurrentMediaTime()) { cursor.isResting = false }
        Diagnostics.log(.input, "Magnifier on")
        toast.show(
            String(
                localized: "Magnifier on. Press Back to close it.",
                comment: "Toast when the page menu's Magnifier shows the lens beside the pointer"))
    }

    private func endMagnifier(_ why: String) {
        guard magnifierTab != nil else { return }
        magnifierTab = nil
        magnifier.hide()
        Diagnostics.log(.input, "Magnifier off (\(why)): \(magnifier.takeSummary())")
    }

    /// Each frame: the lens beside the pointer while it may show (the page with the pointer, nothing
    /// over it, not dragging); hidden, and kept on, while something covers the page. It ends when its
    /// tab is no longer shown or the page leaves the pointer (a held Select back to smart focus, a
    /// new page that forgets the switch).
    private func updateMagnifier(at now: CFTimeInterval) {
        guard let tab = magnifierTab else {
            // Its tab closed: the reference let go without `endMagnifier`.
            if !magnifier.isHidden { magnifier.hide() }
            return
        }
        guard tab === currentTab else {
            endMagnifier("another tab")
            return
        }
        guard pageMode == .pointer || pageMode == .clicksOnly else {
            endMagnifier("the page left the pointer")
            return
        }
        guard mode == .normal, presentedViewController == nil, !isPageCovered, !isToolbarRaisedOverPage,
            !cursor.isHidden, let webView = tab.webView
        else {
            if !magnifier.isHidden { magnifier.hide() }
            magnifierNeedsRefresh = true
            return
        }
        guard magnifierNeedsRefresh || now - lastMagnifierRefresh >= Self.magnifierRefresh else { return }
        magnifierNeedsRefresh = false
        lastMagnifierRefresh = now
        let pointer = cursor.hotspot
        let safe = view.bounds.insetBy(dx: SpacingToken.safeSide.value, dy: SpacingToken.safeTop.value)
        let area = Magnifier.source(around: pointer)
        let topLeft = convert(area.origin, from: view, to: webView)
        let bottomRight = convert(CGPoint(x: area.maxX, y: area.maxY), from: view, to: webView)
        magnifier.show(
            CGRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y),
            of: webView, at: Magnifier.lens(for: pointer, in: safe))
    }

    // MARK: Game controllers (C2, C46)

    /// Whether the controller drives the page now: a page on screen with nothing over it, the
    /// toolbar and the sidebar down. Elsewhere tvOS's own handling of the controller stays (its
    /// A, B and d-pad move focus as the remote's buttons do).
    private var gamepadOnPage: Bool {
        presentedViewController == nil && !isPageCovered && !isToolbarRaisedOverPage && !isToolbarFocused
            && toolbar.state != .expandedWithSidebar && !isPicking && !isStartPageVisible
            && currentTab?.webView != nil
    }

    /// One frame of the controller (`GamepadDriver`). While the page's game polls
    /// `getGamepads()` (`GamepadOwner`), the pad is the page's: the pointer stays, the browser's
    /// buttons do nothing, and the state goes to the page (`BrowserTab.sendGamepad`).
    private func stepGamepad(at now: CFTimeInterval, dt: Double) {
        guard GamepadInput.isConnected else { return }
        if gamepad.isScriptWaiting, let tab = currentTab, tab.url != nil, !tab.isLoading {
            gamepad.startScript(at: now)
        }
        let state = gamepad.read(at: now)
        gamepadPresses.note(state, at: now)
        guard let tab = currentTab else { return }
        // A page that started before the controller was used gets the bridge in its main frame
        // once it is on screen (`BrowserTab.hookGamepads`); later pages have it from the start.
        if GamepadInput.isInUse { tab.hookGamepads() }
        if tab.gamepadOwner.pageOwns(at: now) {
            gamepadDriver.reset(held: state)
            tab.sendGamepad(state)
            return
        }
        guard gamepadOnPage else {
            gamepadDriver.reset(held: state)
            return
        }
        let out = gamepadDriver.step(
            state, now: now, dt: dt, stick: isKeyMode ? .keys : .pointer, pointerScale: arrowScale,
            scrollScale: settings.scrollSpeed)
        if out.pointer != .zero {
            // In smart focus the stick is a pointer, as the phone's touchpad is: the page switches.
            if isSmartFocus, !UIAccessibility.isVoiceOverRunning { switchPage(tab, to: .pointer) }
            if !isSmartFocus {
                moveCursor(by: CGPoint(x: out.pointer.dx, y: out.pointer.dy))
                lastStickMove = now
            }
        }
        for key in out.keys { sendKey(PageKey(key), .tap) }
        if out.scroll != .zero { scroll(by: CGPoint(x: out.scroll.dx, y: out.scroll.dy), animated: false) }
        for action in out.actions { runGamepadAction(action, in: tab) }
    }

    private func runGamepadAction(_ action: GamepadDriver.Action, in tab: BrowserTab) {
        switch action {
        case .newTab: run(.newTab)
        case .history: run(.history)
        case .zoomIn: run(.zoomIn)
        case .zoomOut: run(.zoomOut)
        case .previousTab, .nextTab:
            guard let id = tabManager.order.neighbor(of: tab.id, step: action == .nextTab ? 1 : -1),
                let next = tabManager.tabs.first(where: { $0.id == id })
            else { return }
            tabManager.select(next)
            pageChosen()
        }
    }

    /// Whether `press` is tvOS's copy of the controller's input that the browser drops
    /// (`GamepadPresses`). The controller is read again first: the press may come before this
    /// frame's reading.
    private func dropsGamepadCopy(_ press: GamepadPresses.Press) -> Bool {
        guard GamepadInput.isConnected else { return false }
        let now = CACurrentMediaTime()
        gamepadPresses.note(gamepad.read(at: now), at: now)
        let owned = currentTab?.gamepadOwner.pageOwns(at: now) == true
        guard gamepadPresses.drops(press, pageOwnsPad: owned, at: now) else { return false }
        if press != .arrow || owned {
            let why = owned ? ", the page's game has it" : ""
            Diagnostics.log(.input, "Dropped tvOS's \(press) copy of the game controller\(why)")
        }
        return true
    }

    // MARK: Page interaction

    /// Where Send to Phone and the link menu look for a link: the element smart focus's ring is on
    /// while the ring shows, else the pointer's point on the page; nil without a page (the start
    /// page), and in smart focus with no ring on screen (Select acts only on what is highlighted).
    var sendToPhoneTarget: SendToPhone.Target? {
        guard !isPageCovered, !isKeyMode, let tab = currentTab, let webView = tab.webView else { return nil }
        if isSmartFocus {
            guard linkRing.isShown, let focus = linkFocus, focus.tab === tab else { return nil }
            return .ring(focus.candidate)
        }
        return .point(pagePoint(for: cursor.hotspot, in: webView))
    }

    /// Maps a screen point to CSS page coordinates. The engine draws the page into its scroll
    /// view at `zoomScale` points per CSS pixel; the page scripts subtract its scroll position.
    private func pagePoint(for screenPoint: CGPoint, in webView: BrowserWebView) -> CGPoint {
        let scrollView = webView.scrollView
        let content = convert(screenPoint, from: view, to: scrollView)
        return PageGeometry.pagePoint(contentPoint: content, zoomScale: scrollView.zoomScale)
    }

    /// `point` in `source`'s coordinates, in `target`'s. While the page is full screen the web view
    /// sits in WebKit's window, not the browser's, so the conversion goes through both windows.
    private func convert(_ point: CGPoint, from source: UIView, to target: UIView) -> CGPoint {
        guard let sourceWindow = source.window, let targetWindow = target.window, sourceWindow !== targetWindow
        else { return source.convert(point, to: target) }
        let inSource = source.convert(point, to: sourceWindow)
        let inTarget = sourceWindow.convert(inSource, to: targetWindow)
        return targetWindow.convert(inTarget, to: target)
    }

    /// Asks the page whether the pointer is over something clickable. Never blocks: the answer
    /// arrives later, and a newer pointer position waits until this query is done.
    private func updateHover() {
        guard let tab = currentTab, let webView = tab.webView else { return }
        let point = pagePoint(for: cursor.hotspot, in: webView)
        if isPicking {
            Task { _ = await tab.evaluatePicker(ElementPicker.point(x: Double(point.x), y: Double(point.y))) }
        }
        hoverTask = Task { [weak self] in
            let result = await tab.evaluatePointer(
                PageScripts.hoverTest(x: Double(point.x), y: Double(point.y)), fallback: .page)
            guard let self else { return }
            self.hoverTask = nil
            guard tab === self.currentTab else { return }
            self.cursor.isHoveringInteractive = result == "1"
        }
    }

    /// Hover (Settings > Siri Remote > Hover): tells WebKit where the pointer is, so the page
    /// hovers as under a mouse (`PointerHover`). Coalesced by `HoverPacer`: one call at a time,
    /// asynchronous, never one per touch. When the pointer goes (the setting turned off) the
    /// mouse leaves the page.
    private func reportHover(at now: CFTimeInterval) {
        guard let tab = currentTab, let webView = tab.webView else { return }
        if tab !== hoverTab {
            hoverTab = tab
            hoverPacer.forget()
        }
        // A drag sends its own moves with the button down; a leave now would tell the grabbed
        // element the mouse went away. The hover stays where the drag began.
        guard mode != .drag, let report = hoverPacer.next(pointer: hoverPoint(in: webView), at: now) else { return }
        Task { [weak self] in
            await webView.hoverAsUser(report)
            self?.hoverPacer.finished()
        }
    }

    /// Where the page should be hovered, in `webView`'s coordinates, or nil for nowhere: the
    /// pointer in the normal mode, and in smart focus the ring's element (the hidden pointer sits at
    /// its middle, `placeLinkPointer`) while the ring shows and Select has put the mouse there
    /// (`isMouseOnRing`). The ring moving on its own hovers nothing, so a `:hover` menu opens on
    /// Select, not under the passing ring (`selectStopsAtHover`).
    private func hoverPoint(in webView: BrowserWebView) -> CGPoint? {
        guard canHover, !isKeyMode, !isSmartFocus || (linkRing.isShown && isMouseOnRing) else { return nil }
        return convert(cursor.hotspot, from: view, to: webView)
    }

    /// Whether the page may be hovered at all: Settings > Siri Remote > Hover, on a WebKit that has
    /// it, with the pointer (shown or hidden for smart focus) over an uncovered page.
    private var canHover: Bool {
        settings.pageHover && WebKitRuntime.hoverInteraction != nil && mode == .normal && !isPageCovered
            && !cursor.isHidden
    }

    /// Before a click, the mouse moves to where it clicks, as a real one has: the last report may
    /// be up to `HoverPacer.interval` behind the pointer. Nothing when WebKit already has it.
    private func hoverBeforeClick(in webView: BrowserWebView) async {
        guard let point = hoverPoint(in: webView), !hoverPacer.hasReported(point) else { return }
        hoverPacer.noteReported(point)
        await webView.hoverAsUser(.move(point))
    }

    /// The screen point of page point `page` (CSS pixels): the inverse of `pagePoint`.
    private func screenPoint(forPage page: CGPoint, in webView: BrowserWebView) -> CGPoint {
        let scrollView = webView.scrollView
        let scale = scrollView.zoomScale.isFinite && scrollView.zoomScale > 0 ? scrollView.zoomScale : 1
        return convert(CGPoint(x: page.x * scale, y: page.y * scale), from: scrollView, to: view)
    }

    /// Asks the page for the clickable boxes around the resting pointer and eases it onto the
    /// nearest one in reach (`PointerMagnet`). An answer that comes back after the pointer moved
    /// again is dropped, so it never pulls a moving pointer.
    private func snapToNearbyLink() {
        guard !isPicking, let tab = currentTab, let webView = tab.webView else { return }
        let start = cursor.hotspot
        let heading = lastPointerHeading
        let point = pagePoint(for: start, in: webView)
        let scale = max(webView.scrollView.zoomScale, 0.01)
        snapTask = Task { [weak self] in
            let json = await tab.evaluatePointer(
                PageScripts.clickableBoxes(
                    x: Double(point.x), y: Double(point.y), radius: Double(PointerMagnet.radius / scale)),
                fallback: .page)
            guard let self, !Task.isCancelled else { return }
            self.snapTask = nil
            guard tab === self.currentTab, self.mode == .normal, self.cursor.hotspot == start, !self.isTouching,
                self.heldArrows.isEmpty, let json, let data = json.data(using: .utf8),
                let boxes = try? JSONSerialization.jsonObject(with: data) as? [[String: Double]]
            else { return }
            let rects = boxes.compactMap { box -> CGRect? in
                guard let l = box["l"], let t = box["t"], let r = box["r"], let b = box["b"] else { return nil }
                let topLeft = self.screenPoint(forPage: CGPoint(x: l, y: t), in: webView)
                let bottomRight = self.screenPoint(forPage: CGPoint(x: r, y: b), in: webView)
                return CGRect(
                    x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
            }
            guard let target = PointerMagnet.target(pointer: start, candidates: rects, heading: heading) else { return }
            UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.cursor.hotspot = target
            }
            self.hoverNeedsCheck = true
        }
    }

    /// Clicks what is under the pointer. The phone remote passes `detail` itself (its taps cross
    /// the network, so their timing here says nothing); the remote's clicks are counted here.
    func performClick(detail override: Int? = nil) {
        guard let tab = currentTab, let webView = tab.webView else { return }
        if isPicking {
            confirmPickedElement(in: tab)
            return
        }
        cursor.pulse()
        // A click from the phone on a faded pointer shows where it landed.
        if pointerIdle.moved(at: CACurrentMediaTime()) { cursor.isResting = false }
        tab.noteUserClick()
        // A click soon after a scroll does not wait for the page to rest.
        if scrollSettle.isPending { settleFixedElements() }
        let point = pagePoint(for: cursor.hotspot, in: webView)
        let detail = override ?? clickCounter.register(at: CACurrentMediaTime(), point: cursor.hotspot)
        // Settings > Siri Remote > Trusted Clicks: WebKit clicks at the pointer as the user.
        let asUserAt =
            settings.trustedClicks && WebKitRuntime.clickInteraction != nil
            ? convert(cursor.hotspot, from: view, to: webView) : nil
        isClickInFlight = true
        Task {
            // When You Start a Video, at once: a Select on a ready video opens the native player
            // and the page gets no click.
            if tab.opensStartedVideosNatively, await openSelectedVideo(in: tab, at: point) {
                isClickInFlight = false
                pointerFreeze.release()
                return
            }
            await hoverBeforeClick(in: webView)
            let json = await tab.click(x: Double(point.x), y: Double(point.y), detail: detail, asUserAt: asUserAt)
            isClickInFlight = false
            pointerFreeze.release()
            guard tab === currentTab, presentedViewController == nil else { return }
            handleClickResult(json, in: tab)
            await openDASHThePageCannotPlay(in: tab, at: point)
        }
    }

    private func handleClickResult(_ json: String?, in tab: BrowserTab) {
        guard let json, let data = json.data(using: .utf8),
            let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let kind = result["kind"] as? String
        else { return }

        // The page's own origin, as its script read it. The engine's URL is no use here: it
        // already shows a pending navigation's address while this page is still on screen.
        let origin = result["origin"] as? String ?? ""
        switch kind {
        case "text":
            presentTextInput(
                value: result["value"] as? String ?? "",
                label: result["label"] as? String ?? "",
                inputType: result["inputType"] as? String ?? "text",
                hasForm: result["hasForm"] as? Bool ?? false,
                autocomplete: result["autocomplete"] as? String ?? "",
                origin: origin, in: tab)
        case "login":
            presentLogin(
                username: result["username"] as? String,
                isNewPassword: result["newPassword"] as? Bool ?? false,
                origin: origin, in: tab)
        case "select":
            presentSelect(
                options: result["options"] as? [String] ?? [],
                selected: result["selected"] as? Int ?? -1, in: tab)
        default:
            hoverNeedsCheck = true
        }
    }

    /// A prompt for the text field the user clicked. `origin` is the page's `location.origin`:
    /// it names the site, and the fill writes nothing once the page has left it.
    private func presentTextInput(
        value: String, label: String, inputType: String, hasForm: Bool, autocomplete: String, origin: String,
        in tab: BrowserTab
    ) {
        let title =
            label.isEmpty ? String(localized: "Enter Text") : label.trimmingCharacters(in: .whitespacesAndNewlines)
        var field = PageEntryViewController.Field(
            text: value, placeholder: title, isSecure: inputType == "password",
            isLiteral: ["email", "url", "password"].contains(inputType))
        switch inputType {
        case "email": field.keyboardType = .emailAddress
        case "url": field.keyboardType = .URL
        case "number", "tel": field.keyboardType = .numbersAndPunctuation
        default: break
        }
        // A date or time field keeps only its own form: the prompt shows an example of it and
        // writes what was typed in that form, or asks again (`DateFieldText`).
        if let example = DateFieldText.example(for: inputType) {
            field.placeholder = example
            field.keyboardType = .numbersAndPunctuation
            field.isLiteral = true
            field.check = { DateFieldText.value($0, type: inputType) }
            field.hint = String(localized: "Type it in this form: \(example)")
        }
        // Lets tvOS offer AutoFill from a nearby iPhone, e.g. the username step of a two-page
        // sign-in, or a code sent by text message.
        switch autocomplete {
        case "username", "email": field.contentType = .username
        case "one-time-code": field.contentType = .oneTimeCode
        default: if inputType == "password" { field.contentType = .password }
        }
        let entry = PageEntryViewController(
            title: title, site: AutoFillSite.site(reportedOrigin: origin), fields: [field],
            primaryTitle: inputType == "search" ? String(localized: "Search") : String(localized: "Go")
        ) { [weak tab] values, submit in
            // Text in the page keeps its tab's web view when the tab goes idle (`IdleTabs`).
            if values.first?.isEmpty == false { tab?.noteTypedText() }
            tab?.runPointer(PageFill.focusedValue(values.first ?? "", submit: submit, origin: origin))
        }
        present(entry, animated: true)
    }

    /// One prompt for a whole sign-in form. The fields are marked as username and password and
    /// carry the page's origin, so tvOS can offer the matching login from the user's iPhone or
    /// their Apple TV's saved passwords.
    private func presentLogin(username: String?, isNewPassword: Bool, origin: String, in tab: BrowserTab) {
        let site = AutoFillSite.site(reportedOrigin: origin)
        let host = AutoFillSite.displayHost(of: site)
        let title =
            host == nil
            ? (isNewPassword ? String(localized: "Create Account") : String(localized: "Sign In"))
            : (isNewPassword
                ? String(localized: "Create Account on \(host ?? "")") : String(localized: "Sign In to \(host ?? "")"))
        var fields: [PageEntryViewController.Field] = []
        if let username {
            fields.append(
                .init(
                    text: username, placeholder: String(localized: "Username or Email"), contentType: .username,
                    keyboardType: .emailAddress, isLiteral: true))
        }
        fields.append(
            .init(
                placeholder: String(localized: "Password"), contentType: isNewPassword ? .newPassword : .password,
                isSecure: true))
        let entry = PageEntryViewController(
            title: title, site: site, fields: fields,
            primaryTitle: isNewPassword ? String(localized: "Continue") : String(localized: "Sign In")
        ) { [weak tab] values, submit in
            let user = username == nil ? nil : values.first ?? ""
            let password = values.last ?? ""
            if values.contains(where: { !$0.isEmpty }) { tab?.noteTypedText() }
            tab?.runPointer(
                PageFill.login(username: user, password: password, submit: submit, origin: origin))
        }
        present(entry, animated: true)
    }

    private func presentSelect(options: [String], selected: Int, in tab: BrowserTab) {
        guard !options.isEmpty else { return }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        for (index, option) in options.enumerated() {
            let title = index == selected ? "✓  \(option)" : option
            sheet.addAction(
                UIAlertAction(title: title, style: .default) { [weak tab] _ in
                    tab?.runPointer(PageScripts.selectOption(index))
                })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        // The options are the page's words: no identifiers, so a private tab's phone list hides them.
        SystemAlertPress.markPageWords(sheet)
        present(sheet, animated: true)
    }

    // MARK: The toolbar

    /// The expanded toolbar holds focus over a page (not the start page, where it always shows and
    /// shares focus with the shelves). The phone lists its controls then, and the pointer rests.
    var isToolbarRaisedOverPage: Bool { toolbar.state.isExpanded && !isStartPageVisible }

    /// Focus is on one of the toolbar's controls.
    private var isToolbarFocused: Bool {
        guard !toolbarHost.view.isHidden, let item = UIFocusSystem.focusSystem(for: view)?.focusedItem else {
            return false
        }
        return Self.environment(item, isInside: toolbarHost.view)
    }

    /// Tells the toolbar and the pill what the shown tab is doing, and the state machine what
    /// changed: the start page coming or going, a load starting or ending, another site, a video
    /// playing, page full screen.
    private func updateToolbar(for tab: BrowserTab) {
        let now = CACurrentMediaTime()
        let focus = toolbar.handle(.startPage(isStartPageVisible), now: now)
        // Before the load's events, so an app's first load never shows the pill (C32).
        toolbar.handle(.webApp(showsWebApp(tab)), now: now)
        if tab.isLoading != pillSawLoading {
            pillSawLoading = tab.isLoading
            toolbar.handle(tab.isLoading ? .loadStarted : .loadFinished, now: now)
            if !tab.isLoading {
                showFirstPageHintIfDue(for: tab)
                showUpdateNoticeIfDue()
            }
        }
        // A site is the tab and its host: another tab shown is a change too, and so is a page with no
        // site in place of one.
        if let url = tab.address.shown, !tab.isStartPage {
            let site = "\(tab.id)|\(url.host ?? url.absoluteString)"
            if site != pillSite {
                pillSite = site
                toolbar.handle(.siteChanged, now: now)
            }
        }
        toolbar.handle(.videoPlaying(tab.media.isPlayingVideo), now: now)
        let fullScreen = (tab.webView?.fullscreenState ?? 0) != 0 || inPageVideoTab === tab
        toolbar.handle(.fullScreen(fullScreen), now: now)

        // Over the PDF reader the toolbar names the document's address, and Back closes the reader.
        let shown = tab.isStartPage && tab.document == nil ? nil : tab.shownAddress
        let context = ToolbarContext(
            isStartPage: tab.isStartPage && tab.document == nil,
            canGoBack: tab.canGoBack || tab.webView?.canGoBack == true || tab.document != nil,
            canGoForward: tab.canGoForward, hasSite: BlockingOffSites.site(of: tab.url) != nil,
            offer: tab.isStartPage ? nil : toolbarModel.context.offer, hasSidebar: true, hasShare: tab.url != nil,
            hasOpener: tabManager.opener(of: tab) != nil)
        if context != toolbarModel.context { toolbarModel.context = context }
        let host = shown.map { URLResolver.displayHost($0) }
        if host != toolbarModel.host { toolbarModel.host = host }
        // A page of a host and port the user opened with Visit This Website Anyway is not secure,
        // whatever its scheme (`CertificateExceptions.covers`).
        let overridden = CertificateSession.exceptions.covers(shown, isPrivate: tab.isPrivate)
        let isSecure = shown?.scheme == "https" && !overridden
        if isSecure != toolbarModel.isSecure { toolbarModel.isSecure = isSecure }
        if tab.isPrivate != toolbarModel.isPrivate { toolbarModel.isPrivate = tab.isPrivate }
        if tab.isLoading != toolbarModel.isLoading { toolbarModel.isLoading = tab.isLoading }
        if tab.progress != toolbarModel.progress { toolbarModel.progress = tab.progress }
        pill.update(
            url: shown, isSecure: isSecure, isPrivate: tab.isPrivate,
            progress: tab.isLoading ? tab.progress : nil, stalled: isLoadStalled(tab),
            siteColor: tab.isStartPage ? nil : tab.siteColor, spokenMode: modeName)
        applyToolbar(focus)
    }

    /// The tab shows its favourite's app on the app's own site (C32, `WebApp`): no pill, and the
    /// page keeps Up at its top and Left at its edge. A page of another site, a PDF over it, or a
    /// favourite that stopped opening as an app gets the browser back around it.
    private func showsWebApp(_ tab: BrowserTab) -> Bool {
        guard let id = tab.webApp, !tab.isStartPage, tab.document == nil, let app = library.app(id) else {
            return false
        }
        return WebApp.isInScope(tab.url, app: app.url)
    }

    /// Opens a favourite marked Open as App (C32): its own tab, on the side of the tab on screen.
    func openApp(_ app: Bookmark) {
        Diagnostics.log(.navigation, "Opening a favourite as an app")
        tabManager.openApp(app, isPrivate: currentTab?.isPrivate ?? false)
    }

    /// Whether the shown tab's load made no progress for 15 s (`StalledLoad`): the pill then says
    /// it is still loading and where Stop is, until the load moves or ends. Not over page media:
    /// a stream can keep a load open as long as it plays. Looks again when the note comes due.
    private func isLoadStalled(_ tab: BrowserTab) -> Bool {
        let now = Date()
        if stalledLoadTab != tab.id {
            stalledLoad = StalledLoad()
            stalledLoadTab = tab.id
        }
        stalledLoad.observe(isLoading: tab.isLoading && !tab.isStartPage, progress: tab.progress, now: now)
        stalledLoadCheck?.cancel()
        stalledLoadCheck = nil
        if let due = stalledLoad.due(after: now) {
            let check = DispatchWorkItem { [weak self] in
                guard let self, let tab = self.currentTab, tab.id == self.stalledLoadTab else { return }
                self.updateToolbar(for: tab)
            }
            stalledLoadCheck = check
            DispatchQueue.main.asyncAfter(deadline: .now() + due.timeIntervalSince(now), execute: check)
        }
        let stalled = stalledLoad.isStalled(now: now, playingMedia: tab.isPlayingMedia)
        if stalled, pill.isShowingStalledNote == false {
            Diagnostics.log(.navigation, "Still loading: no progress for \(Int(StalledLoad.quietTime)) s")
        }
        return stalled
    }

    /// Shows what the state machine says, and moves focus where it says.
    /// The strip a swipe down reaches: only while the toolbar is raised over a page (on the start
    /// page Down goes into the shelves), across the capsule, just under it. The three glass groups of
    /// Design Options span the same width (`ToolbarLayout.groups`), and beside the sidebar the frame
    /// is the moved toolbar's, so the strip is under the toolbar in every drawing.
    private func placeToolbarDownCatcher() {
        let frame = toolbarModel.frame
        toolbarDownCatcher.frame = CGRect(
            x: frame.leading, y: ToolbarGeometry.top + ToolbarGeometry.height + SpacingToken.md.value,
            width: frame.width, height: 2)
        toolbarDownCatcher.isActive = isToolbarRaisedOverPage
        // Before the capsule's leading edge, on its line, so the leading control's Left meets it.
        toolbarLeftCatcher.frame = CGRect(
            x: frame.leading - SpacingToken.md.value - 2, y: ToolbarGeometry.top, width: 2,
            height: ToolbarGeometry.height)
        if toolbar.state != .expanded { toolbarLeftCatcher.isActive = false }
    }

    func applyToolbar(_ focus: ToolbarFocus?) {
        syncSidebar()
        let expanded = toolbar.state.isExpanded
        if expanded == toolbarHost.view.isHidden {
            // A cross-fade of the whole view, which keeps its alpha: the focus engine skips a
            // transparent view, so a fade from 0 would leave the address unfocused while it ran.
            UIView.transition(
                with: toolbarHost.view, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: { self.toolbarHost.view.isHidden = !expanded })
        }
        surface.isUnderToolbar = isToolbarRaisedOverPage
        placeToolbarDownCatcher()
        cursor.isHidden = isPageCovered || isToolbarRaisedOverPage
        pill.setShown(toolbar.state == .pill && !isPageCovered)
        schedulePillTimeout()
        switch focus {
        case .address?, .sidebarButton?:
            refreshOffer()
            // The Sidebar button after Back from a sidebar it opened, a Left from it included.
            toolbarModel.focusTarget = focus == .sidebarButton ? .sidebar : .address
            // Focus is inside the browser, so its own update moves it: to the toolbar, which it
            // prefers while the toolbar is raised over a page, and here for this update on the
            // start page. (A request for the toolbar's controller from outside it moved nothing.)
            prefersToolbarFocus = true
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
            releaseFocusFromSurface()
            prefersToolbarFocus = false
            toolbarModel.focusRequest += 1
        case .page?:
            if isStartPageVisible {
                focusShelves()
            } else {
                setNeedsFocusUpdate()
                updateFocusIfNeeded()
            }
        case .sidebar?:
            // Opened from anything but a tile: no tile to come back to.
            if toolbar.sidebarOpener != .startPageItem { sidebarShelfItem = nil }
            // As for the address: the browser's own focus update, which prefers the sidebar for it.
            // Its view was just added; SwiftUI has its rows only after a layout pass, and an update
            // made before then put focus on the toolbar beside it (simulator, 2026-11-15).
            sidebarHost?.view.layoutIfNeeded()
            prefersSidebarFocus = true
            // Opened by a Left: the row nearest, by height, to where the press came from, found
            // once the list has laid out its scroll to the current tab.
            let entryHeight = sidebarEntryHeight
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                defer {
                    prefersSidebarFocus = false
                    sidebarEntryRow = nil
                }
                guard toolbar.state == .expandedWithSidebar else { return }
                if let entryHeight {
                    sidebarHost?.view.layoutIfNeeded()
                    sidebarEntryRow = sidebarRow(nearestTo: entryHeight)
                }
                setNeedsFocusUpdate()
                updateFocusIfNeeded()
            }
        case nil:
            break
        }
        PhoneRemote.shared.screenMayHaveChanged()
        // The toolbar may have gone from over the page: a question from the rule guard can come.
        scheduleRuleQuestion()
    }

    /// A tab shown while a screen was up, or just as it closed: once the screen has gone and UIKit
    /// has put focus back (a request made as the dismissal ended was undone, simulator), focus left
    /// on the start page's toolbar goes to the shelves.
    private func focusShownTabIfLeftInToolbar() {
        guard focusShownTabAfterScreen, presentedViewController == nil, !isCheckingLeftFocus else { return }
        isCheckingLeftFocus = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.isCheckingLeftFocus = false
            // Another screen came up meanwhile (a screen can open the next one as it closes): wait
            // for that one to close too.
            guard self.presentedViewController == nil else { return }
            self.focusShownTabAfterScreen = false
            guard self.isStartPageVisible, self.isToolbarFocused else { return }
            self.focusShelves()
        }
    }

    /// Focus from the start page's toolbar to its shelves. A focus update alone left it in the
    /// toolbar after a screen had closed over it (the window keeps sending updates to the item it
    /// remembers, as `takeFocusBack` found for page full screen), so the toolbar sits out of one
    /// update; nothing is drawn in between.
    private func focusShelves() {
        // Closing a sidebar a tile's Left opened, onto the same start page: back to that tile. The
        // default, the first tile, scrolled the page back up (focus audit, 2026-11-16).
        if toolbar.sidebarOpener == .startPageItem, sidebarShelfTab === currentTab, let tile = sidebarShelfItem,
            let cover = coverHost, Self.environment(tile, isInside: cover.view)
        {
            shelfFocusTarget = tile
        }
        sidebarShelfItem = nil
        toolbarHost.view.isHidden = true
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        toolbarHost.view.isHidden = false
        shelfFocusTarget = nil
    }

    /// The pill's 4 s: a deadline the state machine keeps, checked when it is due.
    private func schedulePillTimeout() {
        pillTimer?.cancel()
        pillTimer = nil
        guard toolbar.state == .pill, let deadline = toolbar.pillDeadline else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.toolbar.handle(.pillTimeout, now: CACurrentMediaTime())
            self.applyToolbar(nil)
        }
        pillTimer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, deadline - CACurrentMediaTime()) + 0.05, execute: item)
    }

    /// What the page offers in the address field's slot, asked each time the toolbar comes up: the
    /// field being typed into (Send Enter), else a part Skip Sponsored Segments just skipped (Undo
    /// Skip), else a video (Play Video) (`MenuContext.pick`).
    private func refreshOffer() {
        guard let tab = currentTab, !tab.isStartPage, tab.webView != nil else {
            if toolbarModel.context.offer != nil { toolbarModel.context.offer = nil }
            return
        }
        Task { [weak self, weak tab] in
            guard let tab else { return }
            let field = await tab.evaluatePointer(ActiveField.offer, fallback: .page).flatMap(OfferField.init)
            let hasVideo = tab.streams.preferred != nil ? true : await tab.pickVideo(at: nil) != nil
            guard let self, tab === self.currentTab else { return }
            let offer = MenuContext.pick(
                field: field, hasVideo: hasVideo, isMediaPlaying: tab.isPlayingMedia,
                canUndoSkip: tab.sponsorSkips.offersUndo)
            if offer != self.toolbarModel.context.offer { self.toolbarModel.context.offer = offer }
        }
    }

    /// A toolbar control was pressed. Back, Forward and Reload keep the toolbar up; a screen opened
    /// from it closes back to the control that opened it.
    private func toolbarPressed(_ control: ToolbarControl) {
        guard let tab = currentTab else { return }
        PressLog.note("Toolbar: \(control.rawValue)")
        switch control {
        case .sidebar:
            applyToolbar(toolbar.handle(.sidebarButton, now: CACurrentMediaTime()))
        case .share:
            presentShareMenu()
        case .back:
            // On a first page that another tab opened, back to that tab, as the remote's Back.
            if !(tab.canGoBack || tab.webView?.canGoBack == true), let opener = tabManager.opener(of: tab) {
                tabManager.close(tab, returningTo: opener)
            } else {
                run(.back)
            }
        case .forward: run(.forward)
        case .pageMenu: presentPageMenu()
        case .address: presentSearch()
        case .pageOffer:
            switch toolbarModel.context.offer {
            case .playVideo?: run(.playVideo)
            case .sendEnter?: run(.sendEnter)
            case .undoSkip?:
                tab.sponsorSkips.undo()
                pageChosen()
            case nil: break
            }
        case .reload: run(tab.isLoading ? .stop : .reload)
        case .newTab: run(.newTab)
        case .allTabs: run(.tabs)
        }
    }

    /// All Tabs' held menu: Close Other Tabs, on the current tab's side of the switch.
    private func closeOtherTabs() {
        guard let tab = currentTab else { return }
        for other in tabManager.tabs where other !== tab && other.isPrivate == tab.isPrivate {
            tabManager.close(other)
        }
    }

    /// A fresh Up at the top of the page: the toolbar, focus on the address.
    private func raiseToolbarFromUp() {
        guard presentedViewController == nil, !isPageCovered, !toolbar.state.isExpanded else { return }
        isTouching = false
        PressLog.note("Up at the top: the toolbar")
        applyToolbar(toolbar.handle(.upAtTop, now: CACurrentMediaTime()))
    }

    /// Gives the state machine `event` now, and shows what it says.
    func handleToolbar(_ event: ToolbarEvent) {
        applyToolbar(toolbar.handle(event, now: CACurrentMediaTime()))
    }

    /// A page was chosen from a screen the toolbar opened: focus goes to the page.
    func pageChosen() {
        applyToolbar(toolbar.handle(.pageChosen, now: CACurrentMediaTime()))
    }

    /// The page's own scroll view is at its leading edge.
    private var isPageViewAtLeft: Bool {
        guard let scrollView = currentTab?.webView?.scrollView else { return false }
        let inset = scrollView.adjustedContentInset
        let range = PageGeometry.scrollRange(
            contentSize: scrollView.contentSize, boundsSize: scrollView.bounds.size,
            inset: (inset.top, inset.left, inset.bottom, inset.right))
        return scrollView.contentOffset.x <= range.min.x + 0.5
    }

    /// Left at the page's leading edge: the sidebar, the toolbar beside it, focus on the row level
    /// with the highlight in smart focus or with the pointer (`SidebarEntry.pageHeight`).
    private func openSidebarFromLeftEdge() {
        guard presentedViewController == nil, !isPageCovered else { return }
        isTouching = false
        PressLog.note("Left at the leading edge: the sidebar")
        sidebarEntryHeight = SidebarEntry.pageHeight(
            isSmartFocus: isSmartFocus, highlightMidY: linkRing.isShown ? Double(linkRing.frame.midY) : nil,
            pointerY: Double(cursor.center.y)
        ).map { CGFloat($0) }
        applyToolbar(toolbar.handle(.leftAtEdge, now: CACurrentMediaTime()))
        sidebarEntryHeight = nil
    }

    /// The page's own scroll view is at its top.
    private var isPageViewAtTop: Bool {
        guard let scrollView = currentTab?.webView?.scrollView else { return false }
        let inset = scrollView.adjustedContentInset
        let range = PageGeometry.scrollRange(
            contentSize: scrollView.contentSize, boundsSize: scrollView.bounds.size,
            inset: (inset.top, inset.left, inset.bottom, inset.right))
        return scrollView.contentOffset.y <= range.min.y + 0.5
    }

    /// Whether the scroller under the pointer (the scroll anchor) is at its top, the page's own
    /// scroll view included (DESIGN.md: "at the top" is not only the document). The lookup is the
    /// one a scroll makes, and is kept for the scrolls that follow.
    private func isScrollerAtTop() async -> Bool {
        guard let tab = currentTab, let webView = tab.webView, !isPageCovered else { return false }
        let point = scrollAnchorPoint
        let page = pagePoint(for: point, in: webView)
        let url = tab.url
        let holder = await tab.lookUpScrollAnchor(x: Double(page.x), y: Double(page.y))
        guard tab === currentTab else { return false }
        scrollLookup = (tab, url, point, holder)
        isScrollLookupStale = false
        if case .page = holder { return isPageViewAtTop }
        let answer = await tab.runScroll(PageScripts.scrollChainAtTop, in: holder)
        guard tab === currentTab else { return false }
        return answer == "1" && isPageViewAtTop
    }

    // MARK: Panels

    /// The open page menu shows the current tab as it is now.
    func refreshMenu() {
        guard let tab = currentTab, let model = pageMenuModel, pageMenuController?.presentingViewController != nil
        else { return }
        model.state = pageMenuState(for: tab)
    }

    // MARK: The page menu

    /// The page menu (DESIGN.md, The page menu): over the page, on Zoom or on the row last
    /// adjusted on this page (`MenuFocusMemory`), from the toolbar's address field.
    private func presentPageMenu() {
        guard let tab = currentTab, !tab.isStartPage, BlockingOffSites.site(of: tab.url) != nil else { return }
        // Over the PDF reader the menu has Find on Page alone: its other rows act on the web page,
        // which the reader covers.
        let isDocument = tab.document != nil
        let model = PageMenuModel(
            state: pageMenuState(for: tab),
            initialFocus: isDocument ? .find : menuFocusMemory.focus(tab: tab.id, page: tab.url, at: Date()))
        let menu = PageMenuView(
            model: model,
            onAction: { [weak self] action in self?.pageMenuPressed(action) },
            onDismiss: { [weak self] in self?.dismiss(animated: true) },
            toolbarLeading: toolbarModel.frame.leading)
        pageMenuModel = model
        pageMenuController = presentPanel(menu, animated: true)
        toolbarModel.openControl = .pageMenu
        // Over the PDF reader the web page's offers and its article do not apply.
        guard !isDocument else { return }
        scanPageOffers(for: tab)
        // A page that built its article since it loaded gets Show Reader now.
        if !tab.isReaderActive {
            Task {
                let was = tab.isReaderable
                if await tab.checkReaderable() != was, tab === currentTab { refreshMenu() }
            }
        }
    }

    /// What the page offers that takes asking it (the site's Skip Intro and Next Episode), found
    /// after the menu opened: its rows join the menu's top when the answer comes, and focus stays
    /// where it is.
    private func scanPageOffers(for tab: BrowserTab) {
        pageScanOffers = []
        pageScanFeed = nil
        Task {
            let found = await tab.pageControls().map { PageOffer.pageControl($0.kind) }
            guard tab === currentTab, pageMenuModel != nil else { return }
            pageScanOffers = found
            refreshMenu()
        }
        // The feed the page advertises (C49), on its own: a slow scan of the page's controls does
        // not hold it up.
        Task {
            let feed = await tab.advertisedFeed()
            guard tab === currentTab, pageMenuModel != nil, feed != nil else { return }
            pageScanFeed = feed
            refreshMenu()
        }
    }

    /// The offers the last scan found, for the page menu on screen.
    private var pageScanOffers: [PageOffer] = []
    /// The feed the last scan found, for Latest from This Site.
    private var pageScanFeed: FeedLink?

    /// The page menu's rows for what the page offers now, in their order (`PageOffer.ordered`).
    /// A new offer adds itself to `offers` here and draws its row in the switch below.
    private func pageOfferRows(for tab: BrowserTab) -> [PageOfferRow] {
        var offers = pageScanOffers
        if tab.sponsorSkips.offersUndo { offers.append(.undoSkip) }
        if tab.stoppedRedirect != nil { offers += [.allowRedirect, .alwaysAllowRedirects] }
        if tab.failure?.siteToAllow != nil { offers.append(.allowBlockedSite) }
        if StreamChooser.offers(tab.streams) { offers.append(.chooseStream) }
        // Not over the feed itself: Hide Reader leaves it.
        if pageScanFeed != nil, !(tab.isReaderActive && tab.readerShowsFeed) { offers.append(.showFeed) }
        return PageOffer.ordered(offers).map { offer in
            switch offer {
            case .undoSkip:
                return PageOfferRow(
                    offer: offer,
                    title: String(
                        localized: "Undo Skip",
                        comment:
                            "Native player: the button after a SponsorBlock skip; choosing it plays the part skipped"),
                    subtitle: String(localized: "Skip Sponsored Segments"), symbol: "arrow.uturn.backward")
            case .pageControl(let kind):
                let title =
                    switch kind {
                    case .skipIntro: String(localized: "Skip Intro")
                    case .skipRecap: String(localized: "Skip Recap")
                    case .skipAd: String(localized: "Skip Ad")
                    case .nextEpisode: String(localized: "Next Episode")
                    }
                return PageOfferRow(
                    offer: offer, title: title, subtitle: String(localized: "The site's own button"),
                    symbol: kind == .nextEpisode ? "forward.end.fill" : "forward.end")
            case .allowRedirect:
                let host = tab.stoppedRedirect.map(URLResolver.displayHost) ?? ""
                return PageOfferRow(
                    offer: offer, title: String(localized: "Open \(host)"),
                    subtitle: String(localized: "A redirect this page tried by itself"), symbol: "arrow.uturn.right")
            case .alwaysAllowRedirects:
                return PageOfferRow(
                    offer: offer, title: String(localized: "Allow Redirects on This Site"), subtitle: nil,
                    symbol: "arrow.triangle.turn.up.right.diamond")
            case .allowBlockedSite:
                let site = tab.failure?.siteToAllow ?? ""
                return PageOfferRow(
                    offer: offer, title: String(localized: "Allow This Website"),
                    subtitle: String(localized: "\(site) was blocked"), symbol: "checkmark.shield")
            case .chooseStream:
                return PageOfferRow(
                    offer: offer, title: String(localized: "Video Streams"),
                    subtitle: String(
                        localized: "Pick the film over an ad",
                        comment:
                            "The page menu's Video Streams row: it lists the streams the page loaded, to play the film rather than an ad or a trailer"
                    ), symbol: "film.stack")
            case .showFeed:
                return PageOfferRow(
                    offer: offer,
                    title: String(
                        localized: "Latest from This Site",
                        comment: "The page menu's row that shows the site's feed (RSS or Atom) as a list in Reader"),
                    subtitle: pageScanFeed?.title
                        ?? String(
                            localized: "The site's feed",
                            comment: "Latest from This Site's subtitle when the feed has no title of its own"),
                    symbol: "dot.radiowaves.up.forward")
            }
        }
    }

    /// Infuse's play link for the video Play Video would play, at the page's time; nil when it
    /// has no http(s) address (a `blob:` stream nothing captured).
    func infuseLink(for tab: BrowserTab) async -> URL? {
        let video = await tab.pickVideo(at: nil)
        switch StreamCapture.source(for: video, captured: tab.streams.preferred) {
        case .video(let url): return InfuseLink.play(video: url, position: video?.time)
        // Whether Infuse opens a DASH manifest is not known, so none is offered.
        case .stream(let stream) where stream.kind != .dash:
            return InfuseLink.play(video: stream.url, position: video?.time)
        case .stream, .inPage, .unavailable: return nil
        }
    }

    /// Opens Infuse at `link`. Only the address goes: the site's cookies, Referer and agent stay
    /// here (docs/engine.md, Video).
    func openInInfuse(_ link: URL) {
        currentTab?.pauseMedia()
        openApp(link, failure: String(localized: "Infuse didn't open"))
    }

    /// Opens another app at `url`; with the test opener the address shows in a toast instead.
    func openApp(_ url: URL, failure: String) {
        AppOpener.open(url, isPrivate: currentTab?.isPrivate == true) { [weak self] opened in
            guard let self else { return }
            if !opened {
                self.toast.show(failure)
            } else if AppOpener.isFake {
                // Test only (`-WBTestAppOpener`): what would have opened, for the UI test to read.
                self.toast.show("App: " + url.absoluteString)
            }
        }
    }

    /// A row the page offers was pressed.
    private func runOffer(_ offer: PageOffer, in tab: BrowserTab) {
        switch offer {
        case .undoSkip:
            tab.sponsorSkips.undo()
        case .pageControl(let kind):
            Task {
                guard let control = await tab.pageControls().first(where: { $0.kind == kind }) else {
                    toast.show(String(localized: "The site's button is gone"))
                    return
                }
                // The user's click, as Select would send it: pop-ups, redirects and the native
                // player treat it so.
                tab.noteUserClick()
                let answer = await tab.click(x: Double(control.point.x), y: Double(control.point.y), detail: 1)
                let landed = TrustedClick.kind(ofClickResult: answer) ?? "nothing"
                Diagnostics.log(
                    .input, "Pressed the site's \(kind.rawValue) from the page menu; the click found \(landed)")
            }
        case .allowRedirect:
            guard let target = tab.stoppedRedirect else { return }
            tab.load(target)
        case .alwaysAllowRedirects:
            guard let target = tab.stoppedRedirect else { return }
            if var model = SiteSettingsModel(page: tab.url, isPrivate: tab.isPrivate) {
                model.set(\.redirects, to: .allow)
            }
            tab.load(target)
        case .allowBlockedSite:
            allowBlockedSite(in: tab)
        case .chooseStream:
            // The page's video gives the player its title and subtitles, as for Play Video.
            Task {
                let video = await tab.pickVideo(at: nil)
                chooseStream(in: tab, video: video, frame: nil, playing: nil)
            }
        case .showFeed:
            guard let feed = pageScanFeed else { return }
            Task {
                // Over an article in Reader, the feed takes its place.
                if tab.isReaderActive { await tab.hideReader(byViewer: false) }
                if await !tab.showFeed(feed), tab === currentTab {
                    toast.show(
                        String(
                            localized: "The site's feed could not be read",
                            comment: "Toast when Latest from This Site could not fetch or read the feed"))
                }
            }
        }
    }

    /// What the page menu shows for `tab`, read again after each adjustment.
    private func pageMenuState(for tab: BrowserTab) -> PageMenuState {
        let model = SiteSettingsModel(page: tab.url, isPrivate: tab.isPrivate)
        let fallbackAgent = model?.inherited.userAgent(settings: settings.userAgentMode, for: tab.url)
        let agent = model?.preferences.requestAs ?? fallbackAgent ?? settings.userAgentMode
        let reader = settings.readerAppearance(isPrivate: tab.isPrivate)
        return PageMenuState(
            site: model?.site ?? "",
            isPrivate: tab.isPrivate,
            zoom: PageZoomLevel.of(
                page: tab.zoom, site: settings.siteZoom(for: tab.url, isPrivate: tab.isPrivate),
                defaultZoom: settings.defaultZoom),
            isReaderActive: tab.isReaderActive,
            reader: ReaderOffer.row(isActive: tab.isReaderActive, isReaderable: tab.isReaderable),
            readAloud: readAloud.tab === tab ? readAloud.state : .off,
            readerTheme: reader.theme,
            readerThemeShown: reader.theme.resolved(
                pageIsDark: settings.isDarkPages(for: tab.url, isPrivate: tab.isPrivate),
                appearance: BrowserSettings.appearance),
            readerTextSize: reader.textSize,
            readerFont: reader.font,
            isDark: settings.isDarkPages(for: tab.url, isPrivate: tab.isPrivate),
            darkChoice: model?.preferences.dark,
            darkFallback: model?.inherited.darkPages(settings: settings.darkPages) ?? settings.darkPages,
            hasHiddenItems: (model?.hiddenCount ?? 0) > 0,
            canHideItems: tab.webView != nil,
            blockedCount: tab.blockedCount,
            siteBlocking: !ContentBlocker.isEnabled || !ContentBlocker.isSupported
                ? nil : !ContentBlocker.isBlockingOff(for: tab.url, isPrivate: tab.isPrivate),
            requestsDesktop: agent == .desktop,
            pointer: model?.pointer ?? settings.pointerMode,
            isMagnifying: magnifierTab === tab,
            canMagnify: !UIAccessibility.isVoiceOverRunning && tab.webView != nil,
            offers: tab.document == nil ? pageOfferRows(for: tab) : [],
            isDocument: tab.document != nil)
    }

    /// A page menu button was pressed: an adjustment runs with the menu kept open, which then
    /// shows its result with focus where it was; anything else closes the menu first.
    private func pageMenuPressed(_ action: BrowserAction) {
        guard let tab = currentTab else { return }
        menuFocusMemory.press(action, tab: tab.id, page: tab.url, at: Date())
        if action.menuBehavior.keepsMenuOpen, pageMenuController?.presentingViewController != nil {
            run(action)
            refreshMenu()
        } else {
            dismiss(animated: true) { [weak self] in self?.run(action) }
        }
    }

    /// The page menu's model while it is on screen.
    private weak var pageMenuModel: PageMenuModel?
    /// The page menu while it is on screen.
    private(set) weak var pageMenuController: UIViewController?

    /// The page menu's Pointer Mode: the site's choice, through Website Settings' model, so a
    /// private tab's stays in `PrivateSession`. It applies to the page on screen at once.
    private func chooseSitePointer(_ mode: PointerMode, in tab: BrowserTab) {
        guard var model = SiteSettingsModel(page: tab.url, isPrivate: tab.isPrivate) else { return }
        model.set(\.pointer, to: SiteSwitches.chosen(pointer: mode, fallback: model.pointerFallback))
        // The page menu's choice applies at once, over what a held Select did on this page.
        tab.pagePointer = nil
        refreshSitePointer()
        toast.show(String(localized: "Pointer Mode: \(mode.localizedName)"))
    }

    /// Where the page menu puts focus when it opens again (owner, 2026-11-08; narrowed to the
    /// page menu, 2026-11-14).
    private var menuFocusMemory = MenuFocusMemory()
    /// A change made from the open page menu that needs the page reloaded: done when the menu
    /// closes, as Website Settings does, so the page does not reload under the menu.
    private var reloadAfterMenu: (tab: BrowserTab, url: URL?)?

    /// Reloads the page now, or when the page menu closes if it is open.
    private func reloadForSiteChange(_ tab: BrowserTab) {
        if pageMenuController?.presentingViewController != nil {
            reloadAfterMenu = (tab, tab.url)
        } else {
            applySiteSettings(to: tab, reload: true)
        }
    }

    @discardableResult
    func presentPanel<Content: View>(_ content: Content, animated: Bool = true) -> UIViewController {
        // Bookmarks' tiles can be carried (`TileCarryHost`); on the other panels it changes nothing.
        let host = TileCarryHost(rootView: content)
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        host.view.backgroundColor = .clear
        present(host, animated: animated)
        coveringScreen = host
        return host
    }

    /// A panel, a menu or the search screen covers the page: its media is suspended while they
    /// show, and plays on, from where it was, when they close (`BrowserTab.suspendMedia`). A text
    /// prompt, an alert and the native player do not count: the first two are the page's own,
    /// the player suspends the page itself (`.nativePlayer`). Checked on every frame, so every
    /// way a screen closes is covered.
    private func followCoveringScreen() {
        // The phone's Back and an opened address close the find bar without its own Done.
        if let find = openFind, find.host?.presentingViewController == nil {
            endFind(find)
            goToMatch(of: find)
        }
        let covers = coveringScreen?.presentingViewController != nil
        guard covers != isCoveringScreenShown else { return }
        isCoveringScreenShown = covers
        if !covers {
            // The page menu or Share closed: the button that opened it is no longer open.
            toolbarModel.openControl = toolbar.state == .expandedWithSidebar ? .sidebar : nil
            if let pending = reloadAfterMenu {
                reloadAfterMenu = nil
                if pending.tab.url == pending.url { applySiteSettings(to: pending.tab, reload: true) }
            }
        }
        if covers, let tab = currentTab, !tab.isStartPage {
            coveredTab = tab.suspendMedia(true, for: .covered) ? tab : nil
        } else if !covers {
            coveredTab?.suspendMedia(false, for: .covered)
            coveredTab = nil
        }
        updateMedia()
    }

    /// `address` fills the field, to edit an address that did not open (the error screen).
    private func presentSearch(editing address: URL? = nil) {
        // Find on This Page is a row only where a page is open: not on the start page or the error
        // screen, and not for the address of a page that did not open (`address`).
        var page: FindOnPage?
        if address == nil, let tab = currentTab, tab.url != nil, tab.webView != nil, !isPageCovered {
            page = FindOnPage(
                countMatches: { [weak self] words in
                    Int(await self?.currentTab?.evaluateClientWorld(PageScripts.findCount(words)) ?? "") ?? 0
                },
                find: { [weak self] words in
                    self?.dismiss(animated: true) { self?.presentFind(starting: words) }
                })
        }
        let isPrivate = currentTab?.isPrivate ?? false
        let search = AddressSearchController(
            library: library,
            settings: settings,
            isPrivate: isPrivate,
            initialText: address?.absoluteString,
            // Edit Address, for the page on screen: none over the start page or the error screen,
            // which fills the field itself (`address`).
            currentAddress: address == nil && !isPageCovered
                ? AddressCompletion.editableAddress(currentTab?.url) : nil,
            page: page,
            openTabs: { [weak self] in self?.otherOpenTabs ?? [] },
            onSubmit: { [weak self] text in
                // Recent Searches: a search from a normal tab only, never a private tab or Guest.
                if let self {
                    self.library.recordSearch(
                        text, engines: self.settings.searchEngines,
                        isPrivate: isPrivate || ProfileContext.current.isGuest)
                }
                self?.dismiss(animated: true) {
                    self?.currentTab?.load(input: text)
                    self?.pageChosen()
                }
            },
            onSwitch: { [weak self] open in
                self?.dismiss(animated: true) {
                    guard let self else { return }
                    // The phone may have closed the tab meanwhile: then the page opens here.
                    if let tab = self.tabManager.tabs.first(where: { $0.id == open.id }) {
                        self.tabManager.select(tab)
                    } else {
                        self.currentTab?.load(open.url)
                    }
                    self.pageChosen()
                }
            },
            onOpen: { [weak self] url in
                self?.dismiss(animated: true) {
                    self?.currentTab?.load(url)
                    self?.pageChosen()
                }
            },
            onOpenApp: { [weak self] app in
                self?.dismiss(animated: true) {
                    self?.openApp(app)
                    self?.pageChosen()
                }
            },
            dismiss: { [weak self] in self?.dismiss(animated: true) }
        )
        present(search, animated: true)
        coveringScreen = search
    }

    /// The pages open in the other tabs, the last shown first, for the search screen's Switch to Tab:
    /// of the current tab's side only, so a normal tab's search never names a private tab.
    private var otherOpenTabs: [OpenTab] {
        guard let current = currentTab else { return [] }
        return tabManager.tabs(on: current.isPrivate ? .private : .normal)
            .filter { $0 !== current }
            .sorted { $0.lastShown > $1.lastShown }
            .compactMap { tab in tab.url.map { OpenTab(id: tab.id, title: tab.title, url: $0) } }
    }

    /// Opens a site from outside the browser (a Top Shelf favourite, `appletvbrowser://open`): in
    /// the current tab if it's a normal tab showing the start page, otherwise in a new normal tab.
    /// With `resume` (a Top Shelf video's Play) its video plays once the page has loaded, from
    /// where it stopped, as from the start page's Continue Watching.
    func open(_ url: URL, resume: Bool = false, asApp: Bool = false) {
        if ProfileSwitch.keepsForNext(url, resume: resume, asApp: asApp, from: self) { return }
        // A userscript or an extension from outside (the phone, a deep link) goes straight to the
        // install sheet, without a tab that would be left empty.
        if UserscriptAddress.isInstallable(url) || ExtensionAddress.opensInstallSheet(url) {
            presentInstallSheet(url)
            return
        }
        let load = { [weak self] in
            guard let self else { return }
            // A switch may have begun, or ended, while the screen in front closed.
            if ProfileSwitch.keepsForNext(url, resume: resume, asApp: asApp, from: self) { return }
            // A Top Shelf tile of a favourite marked Open as App (C32), while the profile still has
            // it so; otherwise the page opens as any other.
            if asApp, let app = self.library.app(at: url) {
                Diagnostics.log(.navigation, "Opening a favourite as an app from outside")
                self.tabManager.openApp(app, isPrivate: self.tabManager.opensPrivate(.outside, from: self.currentTab))
                return
            }
            let tab: BrowserTab
            if TestMode.privateTabs {
                tab = self.tabManager.newTab(url: url, isPrivate: true)
            } else if let current = self.currentTab, current.isStartPage, !current.isPrivate {
                current.load(url)
                tab = current
            } else {
                // A private tab on screen opens it in a private tab (`NewTabSide`).
                tab = self.tabManager.newTab(
                    url: url, isPrivate: self.tabManager.opensPrivate(.outside, from: self.currentTab))
            }
            if resume {
                self.resumeTab = tab
                self.resumeTabStartedLoading = false
            }
        }
        if presentedViewController != nil { dismiss(animated: false, completion: load) } else { load() }
    }

    /// What Siri asked for (`SiriIntents`). A page opens as from a deep link; the rest run as New
    /// Private Tab and the phone's Home do, after closing whatever screen is in front, as `open(_:)`
    /// does.
    func perform(_ command: SiriCommand) {
        if case .open(let url) = command { return open(url) }
        let run = { [weak self] in
            // A switch began while the screen in front closed: the command is for the next profile.
            if let self, ProfileSwitch.isLeaving(self) { return SiriRouter.run(command) }
            switch command {
            case .open: break
            case .newPrivateTab: self?.run(.newPrivateTab)
            case .startPage: self?.run(.home)
            }
        }
        if presentedViewController != nil { dismiss(animated: false, completion: run) } else { run() }
    }

    /// All Tabs (DESIGN.md, All Tabs).
    func presentAllTabs() {
        presentPanel(
            TabSwitcherView(
                tabManager: tabManager,
                library: library,
                onSelect: { [weak self] selected in
                    self?.tabManager.select(selected)
                    self?.dismiss(animated: true)
                },
                onNewTab: { [weak self] isPrivate in
                    guard let self else { return }
                    // Counts as opened by the tab that was shown until it loads a page (`TabOpeners`).
                    self.tabManager.newTab(
                        url: self.settings.homePageURL, select: true,
                        isPrivate: self.tabManager.opensPrivate(
                            .picked(isPrivate ? .private : .normal), from: self.currentTab),
                        openedBy: self.currentTab.map { ($0, .newTab) })
                    self.dismiss(animated: true)
                },
                onReopen: { [weak self] in
                    self?.tabManager.reopenClosedTab()
                    self?.dismiss(animated: true)
                },
                onSave: { [weak self] title, url in self?.saveForLater(title: title, url: url) },
                dismiss: { [weak self] in self?.dismiss(animated: true) }
            ))
    }

    func run(_ action: BrowserAction) {
        guard let tab = currentTab else { return }
        switch action {
        case .back: tab.goBack()
        case .forward: tab.goForward()
        case .reload: tab.reload()
        case .stop: tab.stop()
        case .home:
            if let home = settings.homePageURL { tab.load(home) } else { tab.showStartPage() }
        case .search:
            presentSearch()
        case .newTab:
            // A new tab shows the start page (DESIGN.md, The start page), with focus on its first item.
            // It counts as opened by this tab until it loads a page (`TabOpeners`).
            // On the shown tab's side: from a private tab, a private one (`NewTabSide`).
            tabManager.newTab(
                url: settings.homePageURL, select: true, after: tab,
                isPrivate: tabManager.opensPrivate(.newTab, from: tab), openedBy: (tab, .newTab))
        case .closeTab:
            tabManager.close(tab)
        case .reopenTab:
            if tabManager.reopenClosedTab() == nil { toast.show(String(localized: "No recently closed tabs")) }
        case .find:
            presentFind()
        case .siteDarkPages(let choice):
            chooseSiteDarkPages(choice, in: tab)
        case .tabs:
            presentAllTabs()
        case .toggleBookmark:
            guard let url = tab.url else { return }
            guard !ProfileContext.current.isGuest else {
                toast.show(String(localized: "favorite.guest.footer", defaultValue: "Guest can't save favorites."))
                return
            }
            switch library.toggleBookmark(title: tab.displayTitle, url: url) {
            case .added:
                toast.show(String(localized: "★ Added to Favorites"))
                tab.pageBecameFavorite()
            case .removed: toast.show(String(localized: "Removed from Favorites"))
            case .full: toast.show(String(localized: "Favorites are full. Remove one to add another."))
            case .notSaved: break
            }
        case .bookmarks:
            presentPanel(
                BookmarksView(
                    library: library,
                    onOpen: { [weak self] url in
                        self?.dismiss(animated: true) {
                            self?.currentTab?.load(url)
                            self?.pageChosen()
                        }
                    },
                    dismiss: { [weak self] in self?.dismiss(animated: true) }
                ))
        case .savedForLater:
            presentPanel(
                SavedForLaterView(
                    library: library,
                    onOpen: { [weak self] url in
                        // Opened from the list, so it is read now, as in Safari.
                        self?.library.openedSaved(url)
                        self?.dismiss(animated: true) {
                            self?.currentTab?.load(url)
                            self?.pageChosen()
                        }
                    },
                    dismiss: { [weak self] in self?.dismiss(animated: true) }
                ))
        case .history:
            presentPanel(
                HistoryView(
                    library: library,
                    onOpen: { [weak self] url in
                        self?.dismiss(animated: true) {
                            self?.currentTab?.load(url)
                            self?.pageChosen()
                        }
                    },
                    onClear: { [weak self] in self?.clearHistory() },
                    dismiss: { [weak self] in self?.dismiss(animated: true) }
                ))
        case .settings:
            presentPanel(
                SettingsView(
                    settings: settings,
                    library: library,
                    onClearData: { [weak self] in
                        self?.tabManager.rebuildNormalEngines()
                        self?.displaySelectedTab()
                    },
                    onClearHistory: { [weak self] in self?.clearHistory() },
                    onShowControls: { [weak self] in
                        // Over Settings, so Done and Back come back to Settings > Siri Remote.
                        guard let settingsScreen = self?.presentedViewController else { return }
                        self?.presentControlsGuide(over: settingsScreen)
                    },
                    onPairPhone: { [weak self] in
                        // Over Settings, so Done comes back to Settings > Phone Remote.
                        guard let settingsScreen = self?.presentedViewController else { return }
                        PhoneRemote.shared.setOn(true)
                        PhoneRemote.shared.present(from: settingsScreen)
                    },
                    dismiss: { [weak self] in
                        // Website Settings may have changed a site's agent or Dark Pages.
                        for tab in self?.tabManager.tabs ?? [] { tab.applySiteSettings() }
                        self?.dismiss(animated: true)
                    },
                    currentPage: isPageCovered ? nil : tab.url,
                    currentPageIsPrivate: tab.isPrivate,
                    onClearCache: { [weak self] in
                        // A private tab's store has no disk cache to lose; its page stays as it is.
                        guard let self, let tab = self.currentTab, !tab.isPrivate, !self.isPageCovered else {
                            return
                        }
                        tab.reload()
                    },
                    onReadAloudSample: { [weak self] language in
                        self?.readAloud.playSample(language: language) ?? false
                    }
                ))
        case .reader:
            Task {
                if tab.isReaderActive {
                    await tab.hideReader(byViewer: true)
                } else if await !tab.showReader() {
                    toast.show(String(localized: "Reader isn't available for this page"))
                }
                refreshMenu()
            }
        case .readAloud:
            toggleReadAloud(in: tab)
        case .readerTheme(let theme):
            var look = settings.readerAppearance(isPrivate: tab.isPrivate)
            look.theme = theme
            setReaderAppearance(look, from: tab)
        case .readerFont(let font):
            var look = settings.readerAppearance(isPrivate: tab.isPrivate)
            look.font = font
            setReaderAppearance(look, from: tab)
        case .playVideo:
            playPageVideo(in: tab, at: nil)
        case .scrollToTop:
            scrollPage(to: .top)
        case .scrollToBottom:
            scrollPage(to: .bottom)
        case .clearOverlays:
            clearOverlays(in: tab)
        case .showQRCode:
            presentQRCode(for: tab.url, in: tab)
        case .sendEnter:
            // A form Enter submits, and where it goes, is the user's (`RedirectGuard`).
            tab.noteUserNavigation()
            Task {
                switch await tab.evaluatePointer(ActiveField.sendEnter, fallback: .client) {
                case "submitted": toast.show(String(localized: "Submitted"))
                case "sent": toast.show(String(localized: "Sent Enter"))
                default: toast.show(String(localized: "Click a text field first"))
                }
            }
        case .zoomIn where tab.isReaderActive, .zoomOut where tab.isReaderActive, .zoomReset where tab.isReaderActive:
            stepReaderTextSize(action, in: tab)
        case .zoomIn:
            if let next = ZoomSteps.step(from: tab.zoom, direction: 1) { tab.applyZoom(next) }
            toast.show(String(localized: "Zoom \(Int((tab.zoom * 100).rounded()))%"))
        case .zoomOut:
            if let next = ZoomSteps.step(from: tab.zoom, direction: -1) { tab.applyZoom(next) }
            toast.show(String(localized: "Zoom \(Int((tab.zoom * 100).rounded()))%"))
        case .zoomReset:
            tab.applyZoom(nil)
            toast.show(String(localized: "Zoom \(Int((tab.zoom * 100).rounded()))%"))
        case .newPrivateTab:
            tabManager.newTab(
                url: settings.homePageURL, select: true, after: tab,
                isPrivate: tabManager.opensPrivate(.picked(.private), from: tab), openedBy: (tab, .newTab))
        case .toggleSiteBlocking:
            // In a private tab the choice is for private tabs only, until they are closed.
            guard let url = tab.url, let site = BlockingOffSites.site(of: url) else { return }
            let turnOn = ContentBlocker.isBlockingOff(for: url, isPrivate: tab.isPrivate)
            ContentBlocker.setBlocking(turnOn, for: url, isPrivate: tab.isPrivate)
            tab.resetBlockedCount()
            let message =
                switch (turnOn, tab.isPrivate) {
                case (true, false): String(localized: "Blocking on for \(site)")
                case (false, false): String(localized: "Blocking off for \(site)")
                case (true, true): String(localized: "Blocking on for \(site) in private tabs")
                case (false, true): String(localized: "Blocking off for \(site) in private tabs")
                }
            toast.show(message)
            tab.resetBlockedCount()
            reloadForSiteChange(tab)
        case .siteSettings:
            guard let url = tab.url, let site = BlockingOffSites.site(of: url) else { return }
            let page = SitePageActions(
                goTo: { [weak self, weak tab] root in
                    self?.dismiss(animated: true) { tab?.load(root) }
                },
                fitToWidth: { [weak self, weak tab] in
                    self?.dismiss(animated: true) { if let tab { self?.fitToWidth(tab) } }
                },
                hideElement: { [weak self] in
                    self?.dismiss(animated: true) { self?.startElementPicker() }
                },
                applyZoom: { [weak tab] zoom in tab?.applyZoom(zoom) },
                pageZoom: { [weak tab] in tab?.zoom },
                scriptCommands: tab.webView.map(UserscriptHost.commands(in:)) ?? [],
                runScriptCommand: { [weak self, weak tab] command in
                    self?.dismiss(animated: true) {
                        if let view = tab?.webView { UserscriptHost.run(command, in: view) }
                    }
                },
                extensionCommands: tab.webView.map(ExtensionHost.commands(in:)) ?? [],
                runExtensionCommand: { [weak self, weak tab] command in
                    self?.dismiss(animated: true) {
                        if let view = tab?.webView { ExtensionHost.run(command, in: view) }
                    }
                },
                thirdPartyBlocked: tab.thirdPartyBlocked.sites,
                videoHosts: { [weak tab] in await tab?.videoHosts() ?? [] })
            presentPanel(
                WebsiteSettingsPanel(
                    site: site, url: url, isPrivate: tab.isPrivate, page: page,
                    dismiss: { [weak self, weak tab] changed in
                        self?.dismiss(animated: true) { self?.applySiteSettings(to: tab, reload: changed) }
                    }))
        case .phoneRemote:
            PhoneRemote.shared.present(from: self)
        case .sendToPhone:
            SendToPhone.run(in: self, tab: tab)
        case .profiles:
            presentProfilePicker(.overPage(active: ProfileContext.current.id))
        case .siteRequestDesktop:
            requestDesktop(in: tab)
        case .pageMenu:
            presentPageMenu()
        case .hideItems:
            startElementPicker()
        case .showHiddenItems:
            guard var model = SiteSettingsModel(page: tab.url, isPrivate: tab.isPrivate), model.hiddenCount > 0 else {
                return
            }
            model.showHiddenElements()
            reloadForSiteChange(tab)
        case .sitePointerMode(let mode):
            chooseSitePointer(mode, in: tab)
        case .magnifier:
            toggleMagnifier(in: tab)
        case .offer(let offer):
            runOffer(offer, in: tab)
        case .tabHistory:
            // A held Select on the toolbar's Back or Forward, and the phone's held Back
            // (`RemoteCommand.Button.tabHistory`, `PhoneRemote.press`). The page on screen gets its
            // snapshot first, for the tree's current node.
            tab.captureSnapshot()
            presentPanel(
                TabHistoryView(
                    tree: tab.navigationTree, tabID: tab.id, isPrivate: tab.isPrivate,
                    // A page chosen goes to the page, as from Bookmarks or History: Tab History opens
                    // from the toolbar's Back held since the old menu went (stage 6d), and focus
                    // stayed on Back over the page that opened.
                    onChoose: { [weak self, weak tab] id in
                        self?.dismiss(animated: true) {
                            tab?.openFromHistory(id)
                            self?.pageChosen()
                        }
                    },
                    onOpenInNewTab: { [weak self, weak tab] id in
                        guard let url = tab?.navigationTree.node(id)?.url else { return }
                        // Play/Pause: the page in a new tab, switched to; private from a private tab.
                        self?.dismiss(animated: true) {
                            guard let self else { return }
                            self.tabManager.newTab(
                                url: url, select: true, after: tab,
                                isPrivate: self.tabManager.opensPrivate(.link, from: tab))
                            self.pageChosen()
                        }
                    },
                    dismiss: { [weak self] in self?.dismiss(animated: true) },
                    onPlayPause: { [weak self] in self?.dismiss(animated: true) { self?.pageChosen() } }))
        }
    }

    /// The page menu's Request Desktop Website, through Website Settings' model, so a private tab's
    /// change stays in private tabs, in memory (`SiteSettingsModel`). The new agent shows after a
    /// reload, done when the page menu closes.
    private func requestDesktop(in tab: BrowserTab) {
        guard var model = SiteSettingsModel(page: tab.url, isPrivate: tab.isPrivate) else { return }
        let fallback = model.inherited.userAgent(settings: settings.userAgentMode, for: tab.url)
        let reloads = model.set(
            \.requestAs, to: SiteSwitches.toggled(requestDesktop: model.preferences.requestAs, fallback: fallback))
        if reloads { reloadForSiteChange(tab) }
    }

    // MARK: Reader

    /// Read Aloud's row: starts reading the article on screen, or pauses or resumes it.
    private func toggleReadAloud(in tab: BrowserTab) {
        guard readAloud.tab === tab, readAloud.state != .off else {
            Task {
                switch await readAloud.start(in: tab) {
                case .started:
                    readAloudPress = ReadAloudPress()
                case .nothingToRead:
                    toast.show(String(localized: "There's nothing to read on this page"))
                case .noVoice(let language):
                    let name = Locale.current.localizedString(forIdentifier: language) ?? language
                    toast.show(String(localized: "This Apple TV has no voice for \(name)"))
                }
            }
            return
        }
        readAloud.toggle()
    }

    /// The Zoom row while Reader shows: Reader's own text size, larger, smaller or back to 100%,
    /// for every Reader (private tabs' in memory).
    private func stepReaderTextSize(_ action: BrowserAction, in tab: BrowserTab) {
        var look = settings.readerAppearance(isPrivate: tab.isPrivate)
        switch action {
        case .zoomIn: look.textSize = ReaderTextSize.step(from: look.textSize, direction: 1) ?? look.textSize
        case .zoomOut: look.textSize = ReaderTextSize.step(from: look.textSize, direction: -1) ?? look.textSize
        default: look.textSize = ReaderTextSize.standard
        }
        setReaderAppearance(look, from: tab)
        toast.show(String(localized: "Text Size \(look.textSize)%"))
    }

    /// Reader's new look or text size, for the tab's kind (normal tabs in the profile, private tabs
    /// in memory): every Reader of that kind on screen or behind follows.
    private func setReaderAppearance(_ look: ReaderAppearance, from tab: BrowserTab) {
        settings.setReaderAppearance(look, isPrivate: tab.isPrivate)
        for other in tabManager.tabs where other.isPrivate == tab.isPrivate { other.restyleReader() }
    }

    /// Dark in the page menu: Default, Off, On or Automatic for the page's site (This Site > Dark
    /// Pages; in a private tab for private tabs only, in memory), through Website Settings' model.
    /// Every open tab on the site follows at once.
    private func chooseSiteDarkPages(_ choice: DarkPages?, in tab: BrowserTab) {
        guard var model = SiteSettingsModel(page: tab.url, isPrivate: tab.isPrivate) else { return }
        model.set(\.dark, to: choice)
        for other in tabManager.tabs {
            other.applyDarkPages(settings.isDarkPages(for: other.url, isPrivate: other.isPrivate))
            other.restyleReader()
        }
        let name = settings.darkPages(for: tab.url, isPrivate: tab.isPrivate).localizedName
        toast.show(String(localized: "Dark Pages: \(name)"))
    }

    /// The app's appearance changed (the Apple TV's Appearance, or its Automatic at dusk and
    /// dawn): every open tab whose Dark Pages is Automatic follows at once, private tabs included.
    private func appearanceChanged() {
        let appearance = traitCollection.designAppearance
        guard appearance != BrowserSettings.appearance else { return }
        BrowserSettings.appearance = appearance
        for tab in tabManager.tabs where settings.darkPages(for: tab.url, isPrivate: tab.isPrivate) == .automatic {
            tab.applyDarkPages(settings.isDarkPages(for: tab.url, isPrivate: tab.isPrivate))
        }
        // Reader's Automatic follows the appearance too.
        for tab in tabManager.tabs { tab.restyleReader() }
        refreshMenu()
    }

    /// After This Site's choices changed (the panel closing, or the phone's Page tab): every tab
    /// takes a new agent or Dark Pages at once, and `tab`, the page they were made over, reloads
    /// when `reload` says a change needs it and the new agent did not already reload it.
    func applySiteSettings(to tab: BrowserTab?, reload: Bool) {
        for other in tabManager.tabs where other !== tab { other.applySiteSettings() }
        // A Pointer Mode changed on the phone or in Website Settings applies at once.
        if tab === currentTab { refreshSitePointer() }
        guard let tab else { return }
        if !tab.applySiteSettings(), reload {
            tab.resetBlockedCount()
            tab.reload()
        }
        syncContent()
    }

    /// This Site > Fit to Width: zooms the page so its content fills the screen's width
    /// (`FitToWidth.zoom`), and keeps the zoom for the site like Zoom In and Out do.
    func fitToWidth(_ tab: BrowserTab) {
        Task {
            guard let measured = await tab.measureLayout(),
                let fit = FitToWidth.zoom(for: measured.layout, measuredAt: measured.measuredAt)
            else {
                toast.show(String(localized: "This page already fills the screen's width."))
                return
            }
            tab.applyZoom(fit)
            toast.show(String(localized: "Zoom \(Int((tab.zoom * 100).rounded()))%"))
        }
    }

    /// Clear History (Settings, the History panel) and Clear History & Website Data: the visited
    /// pages, the per-site zoom list and the sites with blocking off (both name visited hosts),
    /// Recently Closed, and the site icons of all but favourites and bookmarks.
    func clearHistory() {
        library.clearHistory()
        settings.clearSiteZooms()
        settings.clearSitePreferences()
        settings.clearPlayerChoices()
        ContentBlocker.clearOffSites()
        CookieBanners.clearOffSites()
        TrackingParameterRemoval.clearKeptSites()
        tabManager.clearRecentlyClosed()
        tabManager.forgetTabHistory()
        FaviconStore.shared.removeAll(keeping: LibraryStore.everyProfilesBookmarkedPages())
    }

    /// Clear History On Exit, as the app goes to the background or is quit: the visited pages, the
    /// video positions (Continue Watching), Recently Closed and the site icons of all but favourites
    /// and bookmarks. Not cookies, the open tabs, nor the
    /// per-site settings that Clear History also takes.
    private func clearHistoryIfLeaving() {
        guard settings.clearHistoryOnExit else { return }
        library.clearHistory()
        tabManager.clearRecentlyClosed()
        tabManager.forgetTabHistory()
        FaviconStore.shared.removeAll(keeping: LibraryStore.everyProfilesBookmarkedPages())
        Diagnostics.log(.storage, "Cleared history on exit")
    }

    /// `words` fill the field and are searched for at once (Find on This Page, from the search screen).
    private func presentFind(starting words: String = "") {
        // Over the PDF reader the document's text is searched, page by page.
        if let reader = coverHost as? PDFReaderViewController {
            var hasMatch = false
            presentPanel(
                FindBarView(
                    initialText: words,
                    onFind: { [weak reader] query in
                        let count = await reader?.find(query) ?? 0
                        hasMatch = count > 0
                        return count
                    },
                    onStep: { [weak reader] delta in await reader?.findStep(delta) ?? "0/0" },
                    dismiss: { [weak self, weak reader] in
                        reader?.endFind()
                        // To the document, which shows the match's page (`goToMatch`).
                        self?.dismiss(animated: true) { if hasMatch { self?.pageChosen() } }
                    }))
            return
        }
        guard let tab = currentTab else { return }
        let find = PageFindBar(tab: tab)
        openFind = find
        find.host = presentPanel(
            FindBarView(
                initialText: words, placement: find.placement,
                onFind: { [weak self] query in await self?.startFind(query, in: find) ?? 0 },
                onStep: { [weak self] delta in await self?.stepFind(delta, in: find) ?? "0/0" },
                dismiss: { [weak self] in
                    self?.endFind(find)
                    self?.dismiss(animated: true) { self?.goToMatch(of: find) }
                }
            ))
    }

    /// Runs one of Find on Page's scripts in the page `find` is over, and gives its answer, empty when
    /// the page gave none. Nil once that bar is closed, also when another one is open over the same
    /// page by then: the answer is of a search nobody waits for, and what it would put on the page
    /// nobody would take off (docs/bugs/2026-12-23-find-closed-during-a-search-dims-the-page.md).
    /// Every search and step goes through here.
    private func ask(_ script: String, for find: PageFindBar) async -> String? {
        let answer = await find.tab?.evaluateClientWorld(script)
        return openFind === find ? answer ?? "" : nil
    }

    /// Find on Page's search: the client world keeps the matches (`PageScripts.find`) and WebKit
    /// shows them (`BrowserWebView.markFindMatches`); the ring waits for the first step. Returns
    /// how many there are.
    private func startFind(_ query: String, in find: PageFindBar) async -> Int {
        guard openFind === find else { return 0 }
        findRing.hide()
        guard let answer = await ask(PageScripts.find(query), for: find) else { return 0 }
        let count = Int(answer) ?? 0
        find.words = count > 0 ? query : nil
        find.match = nil
        find.tab?.webView?.markFindMatches(find.words)
        return count
    }

    /// Moves to the next (1) or previous (-1) match and returns "current/total": the page's own
    /// scrolling boxes show it, the browser scrolls the page so it sits in the middle band
    /// (`LinkNavigation.safeArea`, clear of the find bar), and the ring goes on it.
    private func stepFind(_ delta: Int, in find: PageFindBar) async -> String {
        guard let match = PageFind.Match(json: await ask(PageScripts.findStep(delta), for: find)), let tab = find.tab
        else { return "0/0" }
        if match.openedRows {
            await waitForPage(toHold: match, in: tab)
            guard openFind === find else { return match.position }
            tab.webView?.markFindMatches(find.words)
        }
        showFindMatch(match, in: find, scrolls: true)
        return match.position
    }

    /// Waits, at most 2 s, until the scroll view is as tall as the page has become. The rows a step
    /// opens are drawn in the page's process, and the scroll view learns of the new height with
    /// WebKit's next frame; before that a scroll to the match stops at the old end of the page.
    private func waitForPage(toHold match: PageFind.Match, in tab: BrowserTab) async {
        guard let rect = match.pageRect else { return }
        for _ in 0..<40 {
            guard let webView = tab.webView else { return }
            let scrollView = webView.scrollView
            let bottom = scrollView.convert(screenRect(forPage: rect, in: webView), from: view).maxY
            if bottom <= scrollView.contentSize.height + 1 { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Puts the ring on `match`. `scrolls`: a step, which also scrolls the page to it and moves the
    /// bar to the top when the match is at the very end of the page (`PageFind.barAtTop`).
    private func showFindMatch(_ match: PageFind.Match, in find: PageFindBar, scrolls: Bool) {
        guard let tab = find.tab, tab === currentTab, let webView = tab.webView, let rect = match.pageRect else {
            find.match = nil
            findRing.hide()
            return
        }
        find.match = match
        let screen = screenRect(forPage: rect, in: webView)
        let safe = PageFind.area(
            in: LinkNavigation.safeArea(in: view.bounds), barTop: find.placement.bottomBarTop)
        let delta = scrolls ? LinkNavigation.revealDelta(rect: screen, safe: safe) : .zero
        let applied = delta == .zero ? .zero : scrollPageView(by: delta, animated: true)
        let ring = screen.offsetBy(dx: -applied.x, dy: -applied.y)
        if scrolls { find.placement.atTop = PageFind.barAtTop(match: ring, safe: safe) }
        guard view.bounds.intersects(ring) else {
            findRing.hide()
            return
        }
        let name = String(
            localized: "\(match.index) of \(match.total)", comment: "Find on Page: current match of all matches")
        findRing.show(around: ring, name: name, animated: true)
        if applied != .zero {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.refreshFindRing() }
        }
    }

    /// The ring follows its match after a scroll or a change of the page, and goes with it.
    private func refreshFindRing() {
        guard let find = openFind, find.tab === currentTab else { return }
        Task {
            guard let answer = await ask(PageScripts.findRect, for: find) else { return }
            guard let match = PageFind.Match(json: answer) else {
                findRing.hide()
                return
            }
            showFindMatch(match, in: find, scrolls: false)
        }
    }

    /// The find bar closed: WebKit's overlay and the ring go, and the client world forgets the
    /// matches. A search that still runs is dropped as it answers (`ask`).
    private func endFind(_ find: PageFindBar) {
        guard openFind === find else { return }
        openFind = nil
        findRing.hide()
        guard let tab = find.tab else { return }
        tab.webView?.markFindMatches(nil)
        Task { _ = await tab.evaluateClientWorld(PageScripts.findClear) }
    }

    /// The find bar has closed on a match: the focus goes to the page, there. It went back to the
    /// toolbar button Find was opened from, and the highlight to the top of the screen, so the
    /// match just found was the one place the remote was not. The pointer goes to the match, and
    /// smart focus's highlight to what is nearest it. Without a match nothing was found to go to, and
    /// the bar closes onto its button, as any screen does.
    private func goToMatch(of find: PageFindBar) {
        guard openFind == nil, presentedViewController == nil, let tab = find.tab, tab === currentTab,
            let webView = tab.webView, let rect = find.match?.pageRect
        else { return }
        pageChosen()
        let shown = screenRect(forPage: rect, in: webView).intersection(view.bounds.insetBy(dx: 4, dy: 4))
        guard !shown.isNull, !shown.isEmpty else { return }
        cursor.hotspot = CGPoint(x: shown.midX, y: shown.midY)
        hoverNeedsCheck = true
        guard isSmartFocus else { return }
        clearLinkFocus()
        moveLinkFocus(nil)
    }

    // MARK: Native video

    /// Plays the page's video (the one at `point`, in page coordinates, if there is one) in
    /// the native player. The main frame's script also reaches videos in same-origin frames;
    /// without one there, the frames from other origins that reported media are asked
    /// (`pickFramedVideo`), so their text tracks and full-screen events come along.
    private func playPageVideo(in tab: BrowserTab, at point: CGPoint?) {
        tab.forgetPageClick()
        Task {
            var video = await tab.pickVideo(at: point)
            if let picked = video { video = await withSource(picked, in: tab, at: point) }
            var frame: WebKitFrameInfo?
            if video == nil, let framed = await tab.pickFramedVideo() {
                video = framed.video
                frame = framed.frame
                Diagnostics.log(.video, "Play Video took the video of a frame from another origin")
            }
            // A video no frame answers for may still have left a captured stream.
            guard video != nil || tab.streams.preferred != nil else {
                Diagnostics.log(.video, "Play Video found no video on the page")
                toast.show(String(localized: "No video on this page"))
                return
            }
            await startNativePlayback(of: video, in: tab, frame: frame, trigger: .userRequest)
        }
    }

    /// When You Start a Video, at once (owner, 2026-11-15, after Nebula's "Full Screen Player:
    /// On"): on a site set to Open the Native Player, a Select on a paused video, or on its play
    /// control, whose address the player can open now (`NativeOnPlay.opensAtSelect`) opens the
    /// native player without waiting for the page to start the video. The page then gets no
    /// click: it would start its own copy under the player (sound twice until the browser pauses
    /// it) and run whatever a play overlay does on a click, an ad's pop-up included. False when
    /// the Select is left to the page, which then starts the video as before (`videoStarted`).
    private func openSelectedVideo(in tab: BrowserTab, at point: CGPoint) async -> Bool {
        let start = CACurrentMediaTime()
        guard let selected = await tab.selectedVideo(at: point), tab === currentTab, presentedViewController == nil
        else { return false }
        let source = StreamCapture.source(for: selected.video, captured: tab.streams.preferred)
        guard NativeOnPlay.opensAtSelect(selected, choice: .native, source: source) else { return false }
        tab.forgetPageClick()
        let found = Int((CACurrentMediaTime() - start) * 1000)
        await startNativePlayback(of: selected.video, in: tab, frame: nil, trigger: .pagePlay)
        Diagnostics.log(
            .video,
            "Select opened the native player at once (\(selected.how)): found in \(found) ms, "
                + "presented after \(Int((CACurrentMediaTime() - start) * 1000)) ms")
        return true
    }

    /// Select on a DASH film the page only names in its `<video>`: WebKit crosses its play sign out, so
    /// the native player opens, as Play Video would, once the page has had the click and its time to
    /// play the film itself (`NativeOnPlay.opensAfterSelect`). The page's click is done with by then.
    private func openDASHThePageCannotPlay(in tab: BrowserTab, at point: CGPoint) async {
        guard !isWaitingForDASH,
            tab.streams.entries.contains(where: { $0.kind == .element && PlaylistSniff.isDASH($0.url) })
        else { return }
        // More presses on the crossed-out sign meanwhile ask for the same film.
        isWaitingForDASH = true
        defer { isWaitingForDASH = false }
        try? await Task.sleep(for: .seconds(NativeOnPlay.dashWait))
        guard tab === currentTab, presentedViewController == nil, let selected = await tab.selectedVideo(at: point),
            NativeOnPlay.opensAfterSelect(selected, captured: tab.streams.entries)
        else { return }
        Diagnostics.log(.video, "Select on a DASH video the page cannot play: opening the native player")
        tab.forgetPageClick()
        await startNativePlayback(of: selected.video, in: tab, frame: nil, trigger: .userRequest)
    }

    /// A video that has no source yet, after what a person would do to get one
    /// (`VideoActivation`): a `preload=none` video is played and paused (waiting up to 0.75 s),
    /// then its play overlay, or what is under the pointer, is clicked (waiting up to 1.5 s). The
    /// clicks do not count as the user's for pop-ups or full-screen requests.
    private func withSource(_ video: PageVideo, in tab: BrowserTab, at point: CGPoint?) async -> PageVideo {
        var video = video
        var primed = false
        var activated = false
        while true {
            let wait: TimeInterval
            switch VideoActivation.next(for: video, primed: primed, activated: activated) {
            case .play, .giveUp:
                return video
            case .prime:
                primed = true
                _ = await tab.evaluateVideo(PageScripts.primeVideo(id: video.id))
                wait = VideoActivation.primeWait
            case .activate:
                activated = true
                let how = await tab.evaluateVideo(
                    PageScripts.activateVideo(
                        id: video.id, x: point.map { Double($0.x) }, y: point.map { Double($0.y) }))
                guard let how, !how.isEmpty else { return video }
                Diagnostics.log(
                    .video, "Clicked the video's \(how == "control" ? "play control" : "pointer target") for a source")
                wait = VideoActivation.activationWait
            }
            let deadline = Date().addingTimeInterval(wait)
            while Date() < deadline, video.playback == .unavailable {
                try? await Task.sleep(for: .seconds(VideoActivation.pollInterval))
                guard let now = await tab.describeVideo(id: video.id) else { return video }
                video = now
            }
        }
    }

    /// Enlarges the page's own video to the screen (`PageScripts.fillVideo`), for a video only the
    /// page can play: a `blob:` source, or protected content. The toast names `reason` when given:
    /// not after Can't Play This Video, which said why already.
    private func fillInPage(_ video: PageVideo, in tab: BrowserTab, because reason: VideoReason? = nil) async {
        tab.webView?.reachesScreenEdges = true
        if await tab.evaluateVideo(PageScripts.fillVideo(id: video.id)) == "1" {
            inPageVideoTab = tab
            let back = String(localized: "Playing in the page. Press Back to return.")
            toast.show(reason.map { "\($0.text)\n\(back)" } ?? back)
        } else {
            Diagnostics.log(.video, "The page's video could not be enlarged")
            tab.webView?.reachesScreenEdges = false
        }
    }

    /// A fresh address for the native player's video from its page (`PlaybackRecovery.Step.freshLink`):
    /// reloads the frame the video plays in (the whole page for one in the main frame), waits up to
    /// 20 s for the address it loads then (`StreamCapture.fresh`), pauses the page's media again
    /// and gives the address with the Referer and cookies the first one got, and a prepared loader
    /// when Check Video Streams is on. Nil when nothing came. AirSurf asks its page the same way
    /// (docs/SOURCES.md).
    private func freshStream(
        in tab: BrowserTab, frame: WebKitFrameInfo?, checksStreams: Bool, userAgent: String?
    ) async -> NativeVideoPlayer.FreshSource? {
        let asked = Date()
        let inMainFrame = frame?.isMainFrame ?? true
        Diagnostics.log(
            .video, "Native player: asking the page for a fresh address (\(inMainFrame ? "page" : "frame") reload)")
        if inMainFrame {
            nativePlayerRefreshesPage = true
            tab.reload()
        } else {
            _ = await tab.webView?.evaluateVideo("location.reload(); '1'", in: frame)
        }
        defer { nativePlayerRefreshesPage = false }
        let frameHost = inMainFrame ? nil : frame?.securityOrigin.host
        var found: CapturedStream?
        while found == nil, Date().timeIntervalSince(asked) < 20 {
            try? await Task.sleep(for: .milliseconds(250))
            found = tab.streams.fresh(since: asked, frameHost: frameHost, now: Date())
        }
        // The reloaded page starts its video again under the player.
        tab.pauseMedia()
        guard let found, tab === nativePlayerTab else { return nil }
        let shown = tab.shownPage
        let storedCookies = await tab.storedCookies()
        let cookies = MediaRequest.cookies(storedCookies, for: found.url, page: shown, frameURL: found.frameURL)
        let referrer = MediaRequest.referrer(mediaURL: found.url, referrerURL: found.frameURL ?? shown.committed)
        let headers = referrer.value.map { ["Referer": $0] } ?? [:]
        let loader =
            checksStreams
            ? await PlaybackLoader.prepare(
                url: found.url,
                rules: PlaybackRequestRules(
                    headers: headers, cookies: cookies, userAgent: userAgent,
                    logsAddresses: TestMode.mediaAddressLog)) : nil
        return NativeVideoPlayer.FreshSource(url: found.url, headers: headers, cookies: cookies, loader: loader)
    }

    /// Play Stream Address from the phone (C22): `url` plays in the native player as if the page on
    /// screen had `<video src>` with it, so the same Referer and cookie rules and Check Video
    /// Streams' loader apply (`startNativePlayback`). A `notice` code for the phone when it cannot
    /// open now: something covers the browser, or the player is already open.
    func playStreamAddress(_ url: URL) -> String? {
        guard let tab = currentTab, presentedViewController == nil, nativePlayer == nil else { return "busy" }
        let stream = CapturedStream(url: url, kind: StreamCapture.requestKind(url) ?? .element, date: Date())
        Task {
            await startNativePlayback(
                of: nil, in: tab, frame: nil, trigger: .userRequest, stream: stream, isFromPhone: true)
        }
        return nil
    }

    /// Pauses the page's video, plays its source in AVPlayerViewController from the page's
    /// position, and writes the position back when the player closes. A video whose source
    /// AVPlayer cannot open (`blob:`, or none yet), or no video at all, plays the stream the page
    /// loaded instead, when one was captured (`StreamCapture.source`). Only the user's own
    /// request, a page's request right after a click (`NativePlayback`), or a video the viewer
    /// started on a site whose videos open here (`NativeOnPlay`) gets here. `stream`, when given,
    /// is played instead of what the page has: a stream address from the phone, or one the viewer
    /// chose of those the page loaded. `isFromPhone`: a stream address, which goes by its own name
    /// and site (`CapturedStream.names`), not by those of the page that happens to be on screen
    /// (docs/bugs/2026-12-24-sent-stream-named-after-the-page.md).
    private func startNativePlayback(
        of video: PageVideo?, in tab: BrowserTab, frame: WebKitFrameInfo?, trigger: NativePlaybackTrigger,
        stream chosen: CapturedStream? = nil, isFromPhone: Bool = false
    ) async {
        let requestedAt = ContinuousClock.now
        // A session whose player left the screen without ending it would block every later one.
        nativePlayer?.finishIfClosed()
        // A video in Picture in Picture gives way to this one, below; a full-screen one is on screen.
        guard tab === currentTab, presentedViewController == nil, nativePlayer?.isInPictureInPicture ?? true else {
            Diagnostics.log(.video, "Play Video skipped: the tab changed or something is on screen")
            return
        }
        // What the page loaded and how much memory the app holds, for a report of a video that
        // would not open (C48): addresses cut by `DiagnosticsLog.stream`, none for a private tab.
        Diagnostics.log(
            .video,
            "Native player asked (\(trigger)); app memory \(ContentBlocker.memoryFootprint()) MB. "
                + DiagnosticsLog.streams(tab.streams, isPrivate: tab.isPrivate))
        // With element full screen the page's own request also made the page full screen; the
        // player opens over it and ends it on closing. What the player cannot open stays there.
        let pageGoesFullscreen = trigger == .pageFullScreen && tab.webView?.hasElementFullscreen == true
        // The document that asked for the video: a subframe's own address as WebKit reports the
        // frame (never what the page says about itself), nil for the main frame. A browser takes
        // the Referer of a frame's request from the frame, so a hotlink-protected host behind a
        // player in a frame answers 404 to the top page's
        // (docs/bugs/2026-11-07-framed-player-404.md).
        let videoFrameURL = frame.flatMap { $0.isMainFrame ? nil : $0.documentURL }
        let url: URL
        let mediaFrameURL: URL?
        switch chosen.map(PlaybackSource.stream) ?? StreamCapture.source(for: video, captured: tab.streams.preferred) {
        case .video(let playable):
            url = playable
            mediaFrameURL = videoFrameURL
        case .stream(let stream):
            // The stream's own address, and the frame WebKit says loaded it, decide the Referer
            // and cookies below.
            url = stream.url
            mediaFrameURL = stream.frameURL
            Diagnostics.log(
                .video,
                chosen == nil
                    ? "Playing the \(stream.kind.rawValue) the page loaded; its video has no address"
                    : "Playing a \(stream.kind.rawValue) address chosen for the player")
        case .inPage:
            // A video that opens because it started stays in the page as it is, playing. In the
            // page's own full screen the viewer sees the site's player where they asked for a
            // full-screen video, so one line says why (C22).
            guard let video, !pageGoesFullscreen, trigger != .pagePlay else {
                if pageGoesFullscreen, let reason = VideoReason.staying(.inPage, video: video) {
                    toast.show(reason.text)
                }
                return
            }
            // A blob: source exists only inside the page, so the page's own video is enlarged
            // instead (after Nebula's CSS full-screen fallback). A frame from another origin
            // cannot enlarge itself on the page, so only its button's request is refused there.
            guard frame == nil || frame?.isMainFrame == true else {
                toast.show(VideoReason.otherFrame.text)
                return
            }
            if video.isEncrypted {
                Diagnostics.log(.video, "The page's video is protected (EME); it plays in the page's own player")
            }
            await fillInPage(video, in: tab, because: VideoReason.staying(.inPage, video: video))
            return
        case .unavailable:
            // A video that failed to load, or has not chosen a source yet, has nothing to play.
            Diagnostics.log(
                .video, "No source the player can open (\(video.flatMap { URL(string: $0.src)?.scheme } ?? "empty"))")
            if trigger == .pagePlay { return }
            toast.show((VideoReason.staying(.unavailable, video: video) ?? .noSource).text)
            return
        }
        // The page on screen, not a load it started and still waits for (`ShownPage`): its
        // address is the Referer, the key of the remembered position and choices, and the site
        // Now Playing names.
        let shown = tab.shownPage
        let pageURL = shown.committed
        let storedCookies = await tab.storedCookies()
        // Only the cookies the page's own site would send with this URL, from a frame of that site,
        // and none while it waits for a load of another site.
        var cookies = MediaRequest.cookies(storedCookies, for: url, page: shown, frameURL: mediaFrameURL)
        let referrer = MediaRequest.referrer(mediaURL: url, referrerURL: mediaFrameURL ?? pageURL)
        Diagnostics.log(
            .video,
            "Native player request: Referer \(referrer.kind)\(mediaFrameURL == nil ? "" : " from its frame"), "
                + "\(cookies.count) cookies")
        let userAgent = await tab.webView?.userAgentInUse()
        var headers = referrer.value.map { ["Referer": $0] } ?? [:]
        let pageHeaders = headers
        let pageCookies = cookies
        // Check Video Streams (on by default): the browser loads every address the player asks
        // for (`PlaybackLoader`) and finds out itself whether the address holds a playlist, before
        // the player is made: AVFoundation must be told so before it asks (`PlaybackLoader.prepare`).
        // Off, AVFoundation loads them, and a playlist behind an address that does not say so
        // needs its type given (`PlaylistSniff`). A DASH film always goes through the loader:
        // AVFoundation cannot read its manifest, and the loader turns it into HLS (`DashStream`).
        let checksStreams = settings.checkVideoStreams || PlaylistSniff.isDASH(url)
        // AVPlayer would carry the Referer through a redirect to another host (`MediaRedirects`):
        // without the loader, that host's address is played instead, without it. The loader
        // follows every hop itself with the same rule and keeps the page's address, so a counted
        // token is not spent on a check and a short-lived target is fetched afresh on each range
        // (docs/research/2026-12-13-native-player-loading.md, gap 2).
        var playURL = url
        if !checksStreams, !headers.isEmpty,
            let moved = await MediaRedirects.crossHostTarget(of: url, headers: headers, userAgent: userAgent)
        {
            headers = MediaRequest.redirectHeaders(headers, from: url, to: moved)
            cookies = MediaRequest.cookies(storedCookies, for: moved, page: shown, frameURL: mediaFrameURL)
            playURL = moved
            Diagnostics.log(.video, "The video's address redirects to another host; playing it there without a Referer")
        }
        let mimeType =
            !checksStreams && PlaylistSniff.needsSniff(playURL)
            ? await Self.sniffPlaylist(playURL, headers: headers, cookies: cookies, userAgent: userAgent) : nil
        let loader =
            checksStreams
            ? await PlaybackLoader.prepare(
                url: playURL,
                rules: PlaybackRequestRules(
                    headers: headers, cookies: cookies, userAgent: userAgent,
                    logsAddresses: TestMode.mediaAddressLog)) : nil
        // A DASH manifest the browser cannot convert: the video stays with the site, and the
        // viewer reads why instead of meeting a player with nothing to show.
        if let loader, let reason = loader.refusedDash {
            loader.close()
            toast.show(reason.text)
            return
        }
        // AVFoundation sends the asset's headers with the segments it fetches itself: when the
        // address answered from another host, they take the redirect rule there, as the hop did.
        if let answered = loader?.rootAddress, !RedirectRule.staysOnHost(from: url, to: answered) {
            headers = MediaRequest.redirectHeaders(headers, from: url, to: answered)
            cookies = MediaRequest.cookies(storedCookies, for: answered, page: shown, frameURL: mediaFrameURL)
            Diagnostics.log(
                .video, "The video's address redirects to another host; its segments go there without a Referer")
        }
        // A try without the loader hands the address to AVFoundation, which has no redirect callback:
        // the first-hop check runs when it starts, so the target it finds is fresh.
        var uncheckedSource: NativeVideoPlayer.UncheckedSource?
        if checksStreams {
            uncheckedSource = { @MainActor in
                guard !pageHeaders.isEmpty,
                    let moved = await MediaRedirects.crossHostTarget(
                        of: url, headers: pageHeaders, userAgent: userAgent)
                else { return (url, pageHeaders, pageCookies) }
                Diagnostics.log(
                    .video, "The video's address redirects to another host; playing it there without a Referer")
                return (
                    moved, MediaRequest.redirectHeaders(pageHeaders, from: url, to: moved),
                    MediaRequest.cookies(storedCookies, for: moved, page: shown, frameURL: mediaFrameURL)
                )
            }
        }
        if video?.tracks.contains(where: \.cut) == true {
            Diagnostics.log(.video, "Reading the page's subtitle cues stopped after \(PageTextTrack.cueBudget) ms")
        }
        // A video's text tracks belong to the video's own frame. Cues WebKit has loaded are shown
        // as they are; a file is fetched only for a track without them (`inlineTimeline`). Files
        // the frame's script fetched and drew itself, and those of the page's player's list, come
        // the same way, with the frame's Referer (`FetchedSubtitles`, `PlayerCaptions`); two with
        // no label of their own and the same name get a number.
        func playerSubtitles(_ tracks: [PageTextTrack], besides names: [String]) -> [NativeVideoPlayer.Subtitles] {
            var names = names
            return tracks.map { track in
                var name = track.localizedDisplayName
                if track.isFetched || (track.isFromPlayer && track.label.isEmpty) {
                    let count = names.filter { $0 == name || $0.hasPrefix(name + " ") }.count
                    if count > 0 { name += " \(count + 1)" }
                }
                names.append(name)
                return NativeVideoPlayer.Subtitles(
                    name: name, language: track.language,
                    request: track.url.map {
                        subtitleRequest(
                            for: $0, page: shown, frameURL: videoFrameURL, cookies: storedCookies,
                            userAgent: userAgent)
                    },
                    cues: track.inlineTimeline, readsAnyFormat: track.isFetched || track.isFromPlayer,
                    key: LateSubtitles.key(of: track))
            }
        }
        let subtitles = playerSubtitles(video?.subtitleTracks ?? [], besides: [])
        if let video, !video.fetchedFiles.isEmpty {
            let offered = video.subtitleTracks.filter(\.isFetched).count
            Diagnostics.log(
                .video,
                "Native player: the page fetched \(video.fetchedFiles.count) subtitle file(s); \(offered) offered "
                    + "beside \(video.subtitleTracks.count - offered) track(s) of its own")
        }
        if let video, !video.playerTracks.isEmpty {
            let players = Set(video.playerTracks.map(\.player)).sorted().joined(separator: ", ")
            let offered = video.subtitleTracks.filter(\.isFromPlayer).count
            Diagnostics.log(
                .video,
                "Native player: the page's player (\(players)) lists \(video.playerTracks.count) subtitle file(s); "
                    + "\(offered) offered beside \(video.subtitleTracks.count - offered) other track(s)")
        }
        // A normal tab remembers where each video stopped; a private tab neither reads nor writes it,
        // in Picture in Picture too.
        let playerSession = NativePlayerSession(isPrivate: tab.isPrivate)
        // Whose the video is decides what it is kept under, whose choices it takes and who may be asked
        // for it again (`PlaybackOrigin`).
        let origin = isFromPhone ? PlaybackOrigin.sent(url) : .page(pageURL)
        let resumeKey = playerSession.savesPosition ? origin.key(for: url) : nil
        // A stream the viewer chose (Video Streams) may not be what the page's video plays, a film
        // where the page plays its ad: it starts where it stopped before, or at its start.
        let pageStart = chosen == nil ? video?.startTime ?? 0 : 0
        let resumeTime = PlaybackResume.resumeTime(
            saved: resumeKey.flatMap { BrowserStore.shared.playbackPosition(forKey: $0) },
            pageStart: pageStart, duration: chosen == nil ? video?.duration : nil)
        // The subtitle delay chosen for this video before, and a subtitle file sent from the phone
        // for it: in the profile's store for a normal tab, in memory only for a private one
        // (`PrivateSession`). Looked up for a video without page subtitles too: a file from the
        // phone gives it some.
        let isPrivate = tab.isPrivate
        let delayKey = origin.key(for: url)
        let subtitleDelay = delayKey.map {
            isPrivate ? PrivateSession.subtitleDelays.delay(forKey: $0) : BrowserStore.shared.subtitleDelay(forKey: $0)
        }
        let sent = isFromPhone ? CapturedStream.names(for: url) : nil
        let title = sent?.title ?? video.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? tab.displayTitle
        // Remembered player choices (`PlayerChoices`): read in a private tab too, written only from
        // a normal one. A track the page shows, or captions its own button shows on, win over a
        // remembered subtitle choice: the viewer turned them on in the page. A track the page shows
        // on begin does not: a remembered Off keeps it off (owner, 2026-12-17;
        // `PageVideo.startingSubtitles`).
        let profileSettings = settings
        let remembered = profileSettings.playerStart(for: origin.choicesURL)
        let rememberedSubtitles = PlayerChoices.subtitleStart(
            remembered: remembered.subtitles, languages: subtitles.map(\.language))
        func initialSubtitles(shownOnBegin: [Bool]?) -> (index: Int?, rule: PageVideo.SubtitleStartRule)? {
            video?.startingSubtitlesRule(
                captionsAlwaysOn: NativeVideoPlayer.systemCaptionsAlwaysOn,
                preferredLanguages: NativeVideoPlayer.systemCaptionLanguages, remembered: rememberedSubtitles,
                shownOnBegin: shownOnBegin)
        }
        // Full Screen Like an iPhone: the page is told its video went full screen as the player
        // opens, and left it as it closes, as iPhone Safari tells it (`PageFunctions.fullscreenEvent`).
        let likeIPhone = profileSettings.isLikeIPhone(for: pageURL, isPrivate: tab.isPrivate)
        var subtitleStart = initialSubtitles(shownOnBegin: nil)
        // A video whose page address expired too (signed, short-lived) gets a new one from the
        // page, as AirSurf does: the video's frame loads again and what it loads is played.
        var freshLink: NativeVideoPlayer.FreshLink?
        if origin.canAskPage {
            freshLink = { [weak self, weak tab] in
                guard let self, let tab else { return nil }
                return await self.freshStream(in: tab, frame: frame, checksStreams: checksStreams, userAgent: userAgent)
            }
        }
        // Now Playing shows the player's title too; a private tab shows only "Private Tab".
        var source = NativeVideoPlayer.Source(
            url: playURL, title: tab.isPrivate ? String(localized: "Private Tab") : title,
            startTime: resumeTime ?? pageStart,
            autoplays: NativePlayback.autoplays(trigger: trigger, pageWasPaused: video?.paused ?? true),
            headers: headers, cookies: cookies,
            // The agent the page's own requests carry, so the host sees the same browser.
            userAgent: userAgent, mimeType: mimeType, subtitles: subtitles,
            initialSubtitles: subtitleStart?.index,
            isResuming: resumeTime != nil,
            rate: remembered.speed ?? PlaybackSpeed.startRate(pageRate: video?.rate ?? 1),
            subtitleDelay: subtitleDelay ?? 0,
            subtitleFile: delayKey.flatMap { RememberedSubtitles.file(forKey: $0, isPrivate: isPrivate) },
            audioLanguage: remembered.audio, streamSubtitles: remembered.subtitles, loader: loader,
            uncheckedSource: uncheckedSource, requestedAt: requestedAt, freshLink: freshLink)
        guard tab === currentTab, presentedViewController == nil, nativePlayer?.isInPictureInPicture ?? true else {
            return
        }
        // The browser keeps one player: the small window's video stops, its position saved, and
        // its page gets the time back.
        nativePlayer?.handle(.anotherVideo)
        if let video {
            // A page that shows its track once told it went full screen has it shown in the player.
            let shown = await tab.pauseVideo(video, like: likeIPhone, in: frame)
            if likeIPhone {
                subtitleStart = initialSubtitles(shownOnBegin: shown)
                source.initialSubtitles = subtitleStart?.index
            }
            // Why the page's subtitles start on or off (`PageVideo.SubtitleStartRule`), which the log
            // could not tell from a page without subtitles.
            if !video.subtitleTracks.isEmpty, let subtitleStart {
                let over = subtitleStart.index != nil && remembered.subtitles == .off ? ", over a remembered Off" : ""
                Diagnostics.log(
                    .video,
                    "Native player: \(video.subtitleTracks.count) page subtitle track(s), "
                        + "starts \(subtitleStart.index == nil ? "off" : "on one"): "
                        + "\(subtitleStart.rule.rawValue)\(over)")
            }
        } else {
            // The video sits where no script of ours reaches (a frame from another origin).
            tab.pauseMedia()
        }
        // Paused is not enough: some players restart a paused video within a second, which played
        // and decoded it under AVKit, sound doubled
        // (docs/bugs/2026-11-08-watchdog-replay-under-player.md). Suspended, the page cannot start
        // it until the player closes. Paused first, so it stays paused then.
        tab.suspendMedia(true, for: .nativePlayer)

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        // Now Playing trial (docs/bugs/2026-11-08-control-center-no-audio.md):
        // `-WBNativeSessionActive YES` activates the session here, not mixable, instead of leaving
        // it to AVPlayer; the log says what the session is either way.
        if TestMode.nativeSessionActive {
            do { try session.setActive(true) } catch {
                Diagnostics.log(.video, "Native player: audio session activation failed: \(error)")
            }
        }
        Diagnostics.log(
            .video,
            "Native player audio session: \(session.category.rawValue), \(session.mode.rawValue), options \(session.categoryOptions.rawValue)\(session.isOtherAudioPlaying ? ", other audio playing" : "")"
        )
        let hidesNowPlaying = settings.hidesNowPlaying
        let player = NativeVideoPlayer(
            source: source, session: playerSession, isPrivate: tab.isPrivate, hidesNowPlaying: hidesNowPlaying)
        // Full Screen from the small window. A menu or panel over the page gives way, as the
        // viewer asked for the video; a locked profile gets nothing back (the lock ended it).
        player.restoreUserInterface = { [weak self, weak tab] controller, completion in
            guard let self, !ProfileLockState.isLocked else {
                completion(false)
                return
            }
            // Userscripts' full-screen listeners hear the player come back full screen (C44).
            let restored = {
                if let view = tab?.webView { UserscriptHost.playerFullscreen(true, in: view, frame: frame) }
                completion(true)
            }
            guard self.presentedViewController != nil else {
                self.present(controller, animated: false) { restored() }
                return
            }
            self.dismiss(animated: false) {
                self.present(controller, animated: false) { restored() }
            }
        }
        // A player over an element full screen: the browser comes back usable under the small
        // window, so the page leaves its full screen as the video goes.
        player.onPictureInPictureChange = { [weak self, weak tab] isInPictureInPicture in
            if isInPictureInPicture, pageGoesFullscreen { tab?.webView?.exitFullscreen() }
            if isInPictureInPicture, let view = tab?.webView {
                UserscriptHost.playerFullscreen(false, in: view, frame: frame)
            }
            self?.updateMedia()
        }
        if let delayKey {
            player.onSubtitleDelayChange = { delay in
                if isPrivate {
                    PrivateSession.subtitleDelays.set(delay, forKey: delayKey)
                } else {
                    BrowserStore.shared.setSubtitleDelay(delay, forKey: delayKey)
                }
            }
            player.onSubtitleFileChange = { RememberedSubtitles.set($0, forKey: delayKey, isPrivate: isPrivate) }
        }
        if let resumeKey {
            player.onCheckpoint = { position, duration in
                BrowserStore.shared.setPlaybackPosition(
                    position, forKey: resumeKey, page: origin.listedPage, title: title, duration: duration)
            }
        }
        player.onOpenInInfuse = { [weak self] link in self?.openInInfuse(link) }
        // Skip Sponsored Segments: a YouTube video's marked parts, asked for by a hash prefix of its
        // id (`SponsorBlock`). A stream the viewer chose may be another video, so it asks nothing.
        if profileSettings.sponsorBlock, !profileSettings.sponsorBlockCategories.isEmpty, chosen == nil,
            let videoID = SponsorBlockLookup.videoID(onPage: pageURL)
        {
            let categories = profileSettings.sponsorBlockCategories
            Task { [weak player] in
                guard let segments = await SponsorBlockLookup.segments(for: videoID, isPrivate: isPrivate), let player
                else { return }
                player.skipSponsorSegments(segments, categories: categories)
            }
        }
        // Video Streams (C20) in the transport bar, when the page loaded another stream to pick.
        if StreamChooser.offers(tab.streams, playing: url) {
            player.onChooseStream = { [weak self, weak tab] in
                guard let self, let tab else { return }
                self.chooseStream(in: tab, video: video, frame: frame, playing: url)
            }
        }
        player.onFinish = { [weak self, weak tab] ending in
            self?.nativePlayer = nil
            self?.nativePlayerLateSubtitles = nil
            // Before the hand-back below, which must reach a page that can move its video.
            tab?.suspendMedia(false, for: .nativePlayer)
            self?.updateMedia()
            if pageGoesFullscreen { tab?.webView?.exitFullscreen() }
            if let view = tab?.webView { UserscriptHost.playerFullscreen(false, in: view, frame: frame) }
            if let resumeKey { Self.rememberPosition(ending, forKey: resumeKey, page: origin.listedPage, title: title) }
            // What the viewer changed in the player is kept for the next video (`PlayerChoices`);
            // a private tab keeps nothing.
            profileSettings.remember(
                subtitles: ending.subtitles, audio: ending.audioLanguage,
                speed: ending.rate.flatMap { $0 != source.rate ? Double($0) : nil },
                on: origin.choicesURL, isPrivate: isPrivate)
            // A page that showed another document since, or closed, has no video to take it.
            guard let tab, let video, ending.handsBack else { return }
            let rate = PlaybackSpeed.handbackRate(selected: ending.rate, started: source.rate)
            // A live stream's time in the player means nothing in the page: the ladder sends the
            // page's stream to its live edge instead (`HandbackReattach`).
            let time = ending.isLive ? nil : ending.handbackTime
            Task {
                let told = await tab.restoreVideo(
                    video, time: time, rate: rate, length: ending.duration, like: likeIPhone, in: frame)
                if likeIPhone {
                    Diagnostics.log(
                        .video, "Hand-back: the page was told its video left full screen (\(told ?? "no answer"))")
                }
                tab.reattachVideo(video, time: time, live: ending.isLive, play: ending.wasPlaying, in: frame) {
                    [weak self] in self?.nativePlayer == nil
                }
            }
        }
        // A protected stream (FairPlay), or a format the viewer asks the page to try, closes the
        // player, which hands the video back playing; the page's own player, enlarged, plays it.
        player.onPlayInPage = { [weak self, weak tab] in
            guard let self, let tab, let video, frame == nil || frame?.isMainFrame == true else { return }
            Task { await self.fillInPage(video, in: tab) }
        }
        // Subtitles the page fetches, or a track it adds, after the player opened: a player opened
        // as the site's play button starts the video comes before the site's player has them.
        nativePlayerLateSubtitles = { [weak player] update in
            guard let player else { return }
            let state = player.lateSubtitleState
            let plan = LateSubtitles.plan(
                update: update, offered: state.offered, shown: state.shown, viewerChose: state.viewerChose,
                remembered: remembered.subtitles)
            guard !plan.changesNothing else { return }
            player.addLateSubtitles(
                playerSubtitles(plan.added, besides: state.names), dropsFetched: plan.dropsFetched,
                turnsOn: plan.turnsOn)
            let fetched = plan.added.filter(\.isFetched).count
            Diagnostics.log(
                .video,
                "Native player: \(plan.added.count) subtitle track(s) arrived after it opened (\(fetched) fetched)"
                    + (plan.dropsFetched ? ", the fetched copies gone" : "")
                    + (plan.turnsOn != nil ? ", turned on" : ", left off"))
        }
        nativePlayer = player
        isNativePlayerPrivate = tab.isPrivate
        nativePlayerTab = tab
        nativePlayerDocument = tab.documentCount
        updateMedia()
        // The site and the page's image only reach Now Playing; with it hidden nothing is fetched.
        if !tab.isPrivate, !hidesNowPlaying, let sent {
            player.setNowPlaying(site: sent.site, artwork: nil)
        } else if !tab.isPrivate, !hidesNowPlaying {
            let site = URLResolver.displayHost(pageURL)
            player.setNowPlaying(site: site, artwork: pageURL.flatMap { FaviconStore.shared.cachedImage(for: $0) })
            Task { [weak player, weak tab] in
                guard let tab, let image = await PageMediaCenter.shareImage(of: tab) else { return }
                player?.setNowPlaying(site: site, artwork: image)
            }
        }
        present(player.controller, animated: true) { [weak tab] in
            player.playerDidAppear()
            // Userscripts' full-screen listeners hear the player open (C44; `GM_addFullscreenListener`).
            if let view = tab?.webView { UserscriptHost.playerFullscreen(true, in: view, frame: frame) }
        }
    }

    /// Video Streams (C20): reads the streams the page loaded (`StreamProbe`) and lists them
    /// (`StreamChooser`) in a system sheet, over the native player when it plays one of them
    /// (`playing`), else over the page. The stream picked plays in the native player, with the
    /// page's video (`video`, in `frame`) giving its title and subtitles; picked in the player, the
    /// player closes first. The log gets counts only: the addresses carry tokens (C48).
    private func chooseStream(in tab: BrowserTab, video: PageVideo?, frame: WebKitFrameInfo?, playing: URL?) {
        let candidates = StreamChooser.candidates(tab.streams)
        Task {
            let shown = tab.shownPage
            let storedCookies = await tab.storedCookies()
            let userAgent = await tab.webView?.userAgentInUse()
            // The player's rules for each: its frame's address (else the page's) as Referer, the
            // page's site's cookies for it, the tab's agent.
            let requests = candidates.map { stream in
                let referrer = MediaRequest.referrer(
                    mediaURL: stream.url, referrerURL: stream.frameURL ?? shown.committed)
                return (
                    stream: stream,
                    rules: PlaybackRequestRules(
                        headers: referrer.value.map { ["Referer": $0] } ?? [:],
                        cookies: MediaRequest.cookies(
                            storedCookies, for: stream.url, page: shown, frameURL: stream.frameURL),
                        userAgent: userAgent)
                )
            }
            let details = await StreamProbe.details(of: requests)
            let choices = StreamChooser.choices(candidates, details: details, playing: playing)
            Diagnostics.log(
                .video,
                "Video Streams: \(candidates.count) stream(s) read, \(details.count) answered, "
                    + "\(choices.count) offered")
            // Over the player it was asked from, or over the page with nothing else on screen.
            let presenter: UIViewController
            if playing != nil {
                guard let player = nativePlayer?.controller, player.presentingViewController != nil,
                    player.presentedViewController == nil
                else { return }
                presenter = player
            } else {
                guard tab === currentTab, presentedViewController == nil else { return }
                presenter = self
            }
            presentStreamChoices(choices, over: presenter) { [weak self, weak tab] choice in
                guard let self, let tab, !choice.isPlaying else { return }
                let start: () -> Void = { [weak self] in
                    Task {
                        await self?.startNativePlayback(
                            of: video, in: tab, frame: frame, trigger: .userRequest, stream: choice.stream)
                    }
                }
                if playing != nil, let player = self.nativePlayer {
                    player.closeForAnotherStream(then: start)
                } else {
                    start()
                }
            }
        }
    }

    /// The sheet of Video Streams: one button per stream, longest first, and Cancel. The rows name
    /// hosts the page used, so they are the page's words (`SystemAlertPress.markPageWords`).
    private func presentStreamChoices(
        _ choices: [StreamChoice], over presenter: UIViewController, onPick: @escaping (StreamChoice) -> Void
    ) {
        let sheet = UIAlertController(
            title: String(localized: "Video Streams"),
            message: choices.isEmpty
                ? String(
                    localized: "This page loaded no stream longer than a minute.",
                    comment: "Video Streams: every stream the page loaded is a short clip, such as an ad")
                : String(
                    localized: "Longest first. Clips of a minute or less are left out.",
                    comment: "Video Streams: how the list of the page's streams is ordered and what it leaves out"),
            preferredStyle: .actionSheet)
        for choice in choices {
            sheet.addAction(UIAlertAction(title: choice.label, style: .default) { _ in onPick(choice) })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        SystemAlertPress.markPageWords(sheet)
        presenter.present(sheet, animated: true)
    }

    /// Keeps where the player stopped for the next time this video opens, or forgets a video that
    /// was watched to the end (`PlaybackResume.closing`).
    private static func rememberPosition(
        _ ending: NativeVideoPlayer.Ending, forKey key: String, page: URL?, title: String
    ) {
        switch PlaybackResume.closing(time: ending.time, duration: ending.duration) {
        case .save(let time):
            BrowserStore.shared.setPlaybackPosition(
                time, forKey: key, page: page, title: title, duration: ending.duration)
        case .remove: BrowserStore.shared.removePlaybackPosition(forKey: key)
        case .keep: break
        }
    }

    /// The HLS type for an address whose path names no media type but whose first bytes open a
    /// playlist (`PlaylistSniff`), read with the same Referer, cookies and agent the player will
    /// send; nil otherwise, and after 4 s without an answer.
    private static func sniffPlaylist(
        _ url: URL, headers: [String: String], cookies: [HTTPCookie], userAgent: String?
    ) async -> String? {
        var request = URLRequest(url: url, timeoutInterval: 4)
        request.setValue("bytes=0-\(PlaylistSniff.prefixLength - 1)", forHTTPHeaderField: "Range")
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        for (field, value) in HTTPCookie.requestHeaderFields(with: cookies) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        // A server that ignores Range would send the whole video: only the first bytes are read.
        guard
            let (data, response) = try? await CappedFetch.data(
                for: request, session: sniffSession, maxBytes: PlaylistSniff.prefixLength, overflow: .keepPrefix,
                redirects: MediaRedirects.headerRule),
            let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status),
            PlaylistSniff.isHLSPlaylist(data.prefix(PlaylistSniff.prefixLength))
        else { return nil }
        Diagnostics.log(.video, "The video's address holds an HLS playlist; playing it as one")
        return PlaylistSniff.hlsMIMEType
    }

    /// No cookie jar, cache or credentials: the only cookies sent are those set on the request.
    private static let sniffSession = URLSession(configuration: .browserEphemeral(resourceTimeout: 8))

    /// A request for a WebVTT file, with the Referer and cookies on the same rules as the video
    /// itself: from the video's frame (`frameURL`, nil for the main frame), else the page on
    /// screen; and the page's user agent.
    private func subtitleRequest(
        for url: URL, page: ShownPage, frameURL: URL?, cookies: [HTTPCookie], userAgent: String?
    ) -> URLRequest {
        var request = URLRequest(url: url)
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        for (field, value) in MediaRequest.headers(mediaURL: url, referrerURL: frameURL ?? page.committed) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let matching = MediaRequest.cookies(cookies, for: url, page: page, frameURL: frameURL)
        for (field, value) in HTTPCookie.requestHeaderFields(with: matching) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return request
    }

    // MARK: Clear Overlays

    /// Clear Overlays in the page menu: hides the layers left over the page (a backdrop whose
    /// pop-up a block list hid, a dialog) and unlocks its scrolling, for this page only
    /// (`ClearOverlays`). It runs where the pointer scripts run, so closed shadow roots are
    /// reached on tvOS 27; frames from another origin are not.
    private func clearOverlays(in tab: BrowserTab) {
        Task {
            let result = ClearOverlays.Result(
                json: await tab.evaluatePointer(ClearOverlays.script, fallback: .client))
            guard let result else {
                toast.show(
                    String(
                        localized: "This page can't be cleared",
                        comment: "Clear Overlays could not run on this page, so nothing was removed"))
                return
            }
            Diagnostics.log(
                .input,
                "Clear Overlays: hid \(result.hidden) (\(result.reasons.joined(separator: ", "))), "
                    + (result.unlocked ? "unlocked scrolling" : "scrolling was free"))
            if result.hidden > 0 {
                toast.show(
                    String(
                        localized:
                            "Cleared \(result.hidden) overlays. Website Settings > Hide an Element hides one for good.")
                )
            } else if result.unlocked {
                toast.show(String(localized: "No overlays found. Scrolling unlocked."))
            } else {
                toast.show(String(localized: "No overlays found"))
            }
        }
    }

    // MARK: Hide an Element

    /// Starts the picker on the page on screen, in the normal mode.
    private func startElementPicker() {
        guard let tab = currentTab, !tab.isStartPage, tab.webView != nil else { return }
        // The picker's scripts run only in the client world, where the page cannot write their
        // answer (`BrowserTab.evaluatePicker`); a WebKit without it has no picker.
        guard WebKitRuntime.contentWorld?.defaultClientWorld != nil else {
            toast.show(String(localized: "That element can't be hidden with a rule"))
            return
        }
        // The picker takes the page: the toolbar that led to it (page menu, Website Settings) goes
        // down, or the pointer stays hidden under it and every move goes to the toolbar
        // (docs/bugs/2026-11-15-e2e-addons-hide-element-toolbar-stays.md).
        if isToolbarRaisedOverPage { pageChosen() }
        if mode != .normal { setMode(.normal, announce: false) }
        isPicking = true
        toast.show(
            String(localized: "Point at what to hide. Up and Down: larger or smaller. Click to hide it, Back to stop."))
        updateHover()
    }

    private func stopElementPicker(in tab: BrowserTab? = nil) {
        isPicking = false
        guard let tab = tab ?? currentTab else { return }
        Task { _ = await tab.evaluatePicker(ElementPicker.stop) }
    }

    /// Click while picking: asks before keeping the rule; Cancel goes on picking.
    private func confirmPickedElement(in tab: BrowserTab) {
        Task { [weak self] in
            let answer = await tab.evaluatePicker(ElementPicker.selection)
            guard let self else { return }
            guard let selection = ElementPicker.Selection(json: answer),
                let site = selection.site(inTabAt: tab.url), tab === self.currentTab, self.isPicking
            else {
                self.toast.show(String(localized: "Point at an element first"))
                return
            }
            let message =
                tab.isPrivate
                ? String(
                    localized:
                        "\(selection.label)\n\(selection.selector)\n\nIt will stay hidden on \(site) and its subdomains in private tabs, until they are closed."
                )
                : String(
                    localized:
                        "\(selection.label)\n\(selection.selector)\n\nIt will stay hidden on \(site) and its subdomains, also after a reload. Settings > General > Userscripts lists it."
                )
            let alert = UIAlertController(
                title: String(localized: "Hide This Element?"), message: message, preferredStyle: .alert)
            alert.addAction(
                UIAlertAction(title: String(localized: "Hide"), style: .default) { [weak self] _ in
                    self?.hidePickedElement(selection, site: site, in: tab)
                })
            alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
            self.present(alert, animated: true)
        }
    }

    private func hidePickedElement(_ selection: ElementPicker.Selection, site: String, in tab: BrowserTab) {
        switch PageAddOns.hide(
            SiteStyleRule(site: site, kind: .hide, text: selection.selector), isPrivate: tab.isPrivate)
        {
        case .added, .exists:
            // The page's style sheets follow the rule at once (`BrowserWebView.applyStyleSheets`).
            stopElementPicker(in: tab)
            toast.show(String(localized: "Hidden on \(site)"))
        case .full:
            toast.show(
                String(
                    localized: "There's no room for more site rules. Delete one in Settings > General > Userscripts."))
        case .invalid, .loadsAddress:
            toast.show(String(localized: "That element can't be hidden with a rule"))
        }
    }

    private func presentEngineUnavailableAlert() {
        Diagnostics.log(.engine, "Web engine unavailable: \(WebKitRuntime.unavailableReason)")
        let alert = UIAlertController(
            title: String(localized: "Web Engine Unavailable"),
            message: String(
                localized:
                    "This version of tvOS doesn't include the WebKit engine this browser relies on. Please check for an app update."
            ),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }
}

// MARK: - BrowserTabDelegate

extension BrowserViewController: BrowserTabDelegate {
    /// A link a private tab opens in a new tab stays private. A `window.open` tab is its opener's
    /// window, which keeps the opener's web view while it is open (`TabOpeners.hasOpenWindow`); a
    /// `target=_blank` link opens without an opener in other browsers (`noopener`). A form comes
    /// here only when it could not get a real window (`PageWindow.opening`).
    func tab(_ tab: BrowserTab, requestsNewTabWith url: URL, inBackground: Bool, scripted: Bool) {
        tabManager.newTab(
            url: url, select: !inBackground, after: tab, isPrivate: tabManager.opensPrivate(.link, from: tab),
            openedBy: (tab, scripted ? .window : .link))
        toast.show(String(localized: "Opened in New Tab"))
    }

    /// A page's window with `window.opener` (`PageWindow`), or a form's window: its tab is shown at
    /// once, as the window a sign-in or a payment waits on, and is the opener's window like the tab
    /// above. A form's window counts as one whether WebKit gave it an opener or not: a named target
    /// or `rel=opener` has one, and the browser cannot tell which.
    func tab(_ tab: BrowserTab, opensWindowWith configuration: WebKitWebViewConfiguration, url: URL?)
        -> BrowserWebView?
    {
        guard let window = tabManager.newWindow(opener: tab, url: url, configuration: configuration) else {
            return nil
        }
        toast.show(String(localized: "Opened in New Tab"))
        return window
    }

    func tabClosesWindow(_ tab: BrowserTab) {
        tabManager.closeWindow(tab)
    }

    func tab(_ tab: BrowserTab, opensScriptTab url: URL, active: Bool, insert: Bool) -> BrowserTab? {
        let opened = tabManager.newTab(
            url: url, select: active, after: insert ? tab : nil, isPrivate: tabManager.opensPrivate(.link, from: tab),
            openedBy: (tab, .link))
        if !active { toast.show(String(localized: "Opened in New Tab")) }
        return opened
    }

    func tab(_ tab: BrowserTab, closesScriptTab other: BrowserTab) {
        guard tabManager.tabs.contains(where: { $0 === other }) else { return }
        tabManager.close(other)
    }

    /// A userscript wants to reach a host it does not name (`ConnectPolicy`): asked only while
    /// its tab is on screen and nothing else is, like a page's dialogs.
    func tab(_ tab: BrowserTab, asksToReach host: String, script: String, answer: OnceReply<Bool?>) {
        guard tab === currentTab, !isPageCovered, presentedViewController == nil, view.window != nil else {
            answer.reply(nil)
            return
        }
        let alert = UIAlertController(
            title: String(localized: "Let \(script) Reach \(host)?"),
            message: String(
                localized:
                    "The userscript wants to send requests to \(host), which it does not name. From a normal tab they carry your cookies for that site. Your answer is kept for this script."
            ), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Allow"), style: .default) { _ in answer.reply(true) })
        alert.addAction(
            UIAlertAction(title: String(localized: "Don't Allow"), style: .cancel) { _ in answer.reply(false) })
        present(alert, animated: true)
    }

    func tabDidBlockPopup(_ tab: BrowserTab) {
        guard tab === currentTab else { return }
        toast.show(String(localized: "Blocked a pop-up"))
    }

    func tabIsShown(_ tab: BrowserTab) -> Bool { tab === currentTab }

    func tabShownFor(_ tab: BrowserTab) -> TimeInterval? {
        guard tab === currentTab, let inFrontSince else { return nil }
        return CACurrentMediaTime() - inFrontSince
    }

    func tabHasRuleQuestion(_ tab: BrowserTab) {
        scheduleRuleQuestion()
    }

    /// Asks the advanced-rule guard's question once this turn of the run loop is over: what
    /// covered the page may be going away right now (a dismissal, the toolbar lowering).
    func scheduleRuleQuestion() {
        guard currentTab?.ruleQuestion != nil else { return }
        DispatchQueue.main.async { [weak self] in self?.askRuleQuestionIfDue() }
    }

    /// The current tab's question from the advanced-rule guard (`BrowserTab.ruleQuestion`), as a
    /// system alert, when its page is on screen with nothing over it: not over the start page, a
    /// reader, Reader, the toolbar, a panel, a sheet, the native player, the text prompt or
    /// another alert, and not for a tab in the background. Until then the question waits with its
    /// page, which keeps its rules; another document drops it, and that one is measured anew. It
    /// is asked once: an alert something else closed (a profile switch) is not asked again.
    /// Keep Blocking holds focus at the start, and Menu answers it: the page may have arranged to
    /// look broken (owner, 2026-11-21). A paired phone can answer, as it can Pause Blocking.
    private func askRuleQuestionIfDue() {
        guard let tab = currentTab, tab.ruleQuestion != nil, view.window != nil, !isPageCovered,
            presentedViewController == nil, !isToolbarRaisedOverPage, !tab.isReaderActive,
            !ProfileLockState.isLocked, let question = tab.takeRuleQuestion()
        else { return }
        let host = question.site
        let message =
            switch (question.kinds.contains(.coveredScreen), question.kinds.contains(.emptiedScripts)) {
            case (true, true):
                String(
                    localized:
                        "Rules from your block lists hid something that covers the screen and emptied many of the page's scripts. A page can also make itself look like this so that its ads show. Turn the rules off on this site?"
                )
            case (true, false):
                String(
                    localized:
                        "A rule from your block lists hid something that covers the screen, and the page was left blurred or unable to scroll. A page can also make itself look like this so that its ads show. Turn the rule off on this site?"
                )
            default:
                String(
                    localized:
                        "A rule from your block lists emptied many of the page's scripts. A page can also make itself look like this so that its ads show. Turn the rule off on this site?"
                )
            }
        let alert = UIAlertController(
            title: String(localized: "A block list rule may be breaking \(host)"), message: message,
            preferredStyle: .alert)
        let keep = UIAlertAction(title: String(localized: "Keep Blocking"), style: .cancel) { [weak tab] _ in
            tab?.answer(question, turnOff: false)
        }
        alert.addAction(keep)
        alert.addAction(
            UIAlertAction(title: String(localized: "Turn Off on This Site"), style: .default) { [weak tab] _ in
                tab?.answer(question, turnOff: true)
            })
        alert.preferredAction = keep
        present(alert, animated: true)
        Diagnostics.log(
            .engine,
            "Advanced rule guard: asked about \(question.keys.count) rule\(question.keys.count == 1 ? "" : "s") on this site"
        )
    }

    /// Shows a page's `alert`, `confirm` or `prompt` as a native alert titled with the host of
    /// the frame that opened it. A tab in the background, or a page while anything else is on
    /// screen, gets no dialog: it is dismissed at once (`confirm` false, `prompt` null). The
    /// alert's buttons hold `answer`, so an alert that goes away unanswered still replies.
    func tab(
        _ tab: BrowserTab, runs dialog: JavaScriptDialog, fromHost host: String?,
        answer: OnceReply<JavaScriptDialog.Answer>
    ) {
        guard tab === currentTab, !isPageCovered, presentedViewController == nil, view.window != nil else {
            answer.reply(.dismissed)
            return
        }
        let alert = UIAlertController(
            title: host ?? String(localized: "This Page"), message: dialog.message, preferredStyle: .alert)
        switch dialog {
        case .alert:
            alert.addAction(
                UIAlertAction(title: String(localized: "OK"), style: .default) { _ in
                    answer.reply(.accepted(text: nil))
                })
        case .confirm:
            alert.addAction(
                UIAlertAction(title: String(localized: "OK"), style: .default) { _ in
                    answer.reply(.accepted(text: nil))
                })
            alert.addAction(
                UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in
                    answer.reply(.dismissed)
                })
        case .prompt(_, let defaultText):
            alert.addTextField { $0.text = defaultText }
            alert.addAction(
                UIAlertAction(title: String(localized: "OK"), style: .default) { [weak alert] _ in
                    answer.reply(.accepted(text: alert?.textFields?.first?.text))
                })
            alert.addAction(
                UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in
                    answer.reply(.dismissed)
                })
        }
        present(alert, animated: true)
    }

    func tabDidUpdate(_ tab: BrowserTab) {
        // Reader closed (Hide Reader, Back, a new page): its reading ends with it.
        if tab === readAloud.tab, !tab.isReaderActive { readAloud.stop() }
        // A tab's newest page reaches the saved session soon, not only when tabs change.
        tabManager.scheduleSave()
        // A New Tab that has a page now is no longer its opener's (`TabOpeners`).
        if tab.url != nil { tabManager.tabLoadedPage(tab) }
        // A background tab that was loading when it fell past the live-engine limit can go now.
        if !tab.isLoading, tab !== currentTab { tabManager.suspendSurplusEngines() }
        guard tab === currentTab else { return }
        // A Continue Watching page has loaded: play its video, which resumes where it stopped.
        if tab === resumeTab, tab.isLoading {
            resumeTabStartedLoading = true
        } else if tab === resumeTab, resumeTabStartedLoading {
            resumeTab = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak tab] in
                guard let self, let tab, tab === self.currentTab, self.presentedViewController == nil else { return }
                self.playPageVideo(in: tab, at: nil)
            }
        }
        // A drag ends when its page navigates away.
        if mode == .drag, tab === grabTab, tab.url != grabURL { cancelGrab() }
        // The page under the pointer may have changed, so refresh its hover state.
        hoverNeedsCheck = true
        hoverPacer.forget()
        // Another page: the ring's element is gone with the old one. A new fragment is not one.
        if let focus = linkFocus, focus.tab === tab, !Self.samePage(focus.url, tab.url) { clearLinkFocus() }
        syncContent()
    }

    /// The page changed under a pointer that may not have moved: check what it is over again.
    /// In smart focus the ring follows its element (a scroll, a menu that opened), or goes.
    func tabPageDidChange(_ tab: BrowserTab) {
        guard tab === currentTab else { return }
        hoverNeedsCheck = true
        refreshLinkRing()
        refreshFindRing()
    }

    func tab(
        _ tab: BrowserTab, requestsNativePlaybackOf video: PageVideo, in frame: WebKitFrameInfo,
        trigger: NativePlaybackTrigger
    ) {
        Task { await startNativePlayback(of: video, in: tab, frame: frame, trigger: trigger) }
    }

    func tab(_ tab: BrowserTab, hasLateSubtitlesFor video: PageVideo) {
        guard tab === nativePlayerTab else { return }
        nativePlayerLateSubtitles?(video)
    }

    /// The viewer drew the page after its load: the highlight placed then goes, and smart focus
    /// places it again on what is there now.
    func tabDidRedrawPage(_ tab: BrowserTab) {
        guard tab === currentTab else { return }
        clearLinkFocus()
        needsFirstHighlight = true
        syncContent()
    }

    /// A new page starts in its site's Pointer Mode, or the profile's (smart focus unless
    /// changed): the old page's highlight goes, and once the page has loaded
    /// smart focus puts the highlight on it (`syncContent`). Drag mode is left alone: something
    /// is held, and its own checks end it.
    func tabDidOpenPage(_ tab: BrowserTab) {
        guard tab === currentTab else { return }
        clearLinkFocus()
        needsFirstHighlight = true
        refreshSitePointer()
        // The tab forgot what a held Select did before this call, so `refreshSitePointer` cannot
        // see the change: a page left with the pointer would keep showing it.
        applySmartFocus(placeRing: false)
    }

    /// Reads the current page's site Pointer Mode again (`sitePointer`), and shows the page in
    /// its mode when that changed.
    func refreshSitePointer() {
        let tab = currentTab
        let before = pageMode
        sitePointer = tab.flatMap { settings.sitePreferences(for: $0.url, isPrivate: $0.isPrivate).pointer }
        if pageMode != before {
            applySmartFocus()
            // The way out of Keyboard mode, said once as the page enters it.
            if isKeyMode {
                toast.show(String(localized: "The arrows and Select go to the page. Hold Select for the pointer."))
            }
        }
    }

    func tabMediaDidChange(_ tab: BrowserTab) {
        // A new document in the tab the native player's video came from: the video plays on, and
        // the new page's media is its own again (`NativePlayerSession.holdsOwnerMedia`).
        if tab === nativePlayerTab, nativePlayerRefreshesPage {
            nativePlayerDocument = tab.documentCount
        }
        if tab === nativePlayerTab, tab.documentCount != nativePlayerDocument, let player = nativePlayer {
            player.handle(.ownerNavigated)
            if !player.holdsOwnerMedia { tab.suspendMedia(false, for: .nativePlayer) }
        }
        guard tab === currentTab || tab.playsBehind else { return }
        updateMedia()
        if tab === currentTab { syncContent() }
        // A player that makes its video after it went full screen: ask again once it reports one.
        if tab === currentTab, fullScreenVideoTab !== tab, (tab.webView?.fullscreenState ?? 0) != 0,
            tab.media.latest?.isVideo == true
        {
            checkFullScreenVideo(in: tab)
        }
    }

    /// A Play/Pause press went to the page's media instead of the app, as tvOS does while page
    /// media plays: the media played or paused already. The second of two within half a second
    /// raises the toolbar as a held Play/Pause does, and the media, toggled twice, is as it was
    /// (`MediaDoublePress`; design C of docs/bugs/2026-11-08-held-play-pause-missed.md).
    func tab(_ tab: BrowserTab, mediaSessionGot command: MediaDoublePress.Command, pageHandler: Bool) {
        guard tab === currentTab || tab.playsBehind else { return }
        let handler = pageHandler ? "the page's handler" : "the browser's handler"
        PressLog.note("Media session \(command.rawValue) (\(handler))")
        guard mediaDoublePress.command(command, at: CACurrentMediaTime()) else {
            mediaSessionTab = tab
            return
        }
        Diagnostics.log(.input, "Play/Pause twice over page media: the toolbar")
        raiseToolbarKeepingMedia()
    }

    /// The tab whose media the screen saver, the audio session and Now Playing follow: the shown
    /// tab when it has media, else the tab playing behind it (`BackgroundMedia.owner`). The phone
    /// remote's media buttons should act on it too (they use the shown tab today).
    var mediaTab: BrowserTab? {
        let behind = tabManager.tabsPlayingBehind
        let owner = BackgroundMedia.owner(
            shown: currentTab?.id, shownHasMedia: currentTab?.media.nowPlaying != nil, behind: behind.map(\.id))
        return behind.first { $0.id == owner } ?? currentTab
    }

    /// A page's element went full screen, or came back. WebKit shows it in a window of its own,
    /// over the browser's, and that window would take the remote: the browser's window goes over
    /// it, clear, so the pointer, Back and the toolbar work as on any page. A tab in the background
    /// gets no full screen.
    func tabFullscreenDidChange(_ tab: BrowserTab) {
        // Leaving the profile ends every full screen; the window is already back in place.
        guard !isLeavingProfile else { return }
        guard tab === currentTab else {
            if fullScreenVideoTab === tab { fullScreenVideoTab = nil }
            tab.webView?.exitFullscreen()
            return
        }
        followPageFullscreen()
        checkFullScreenVideo(in: tab)
        syncContent()
    }

    /// Asks the page whether its full-screen element shows a video (`fullScreenVideoTab`); out of
    /// full screen it does not. A game, a map or a slide show keeps the arrows.
    private func checkFullScreenVideo(in tab: BrowserTab) {
        fullScreenVideoCheck?.cancel()
        guard (tab.webView?.fullscreenState ?? 0) != 0 else {
            if fullScreenVideoTab === tab { fullScreenVideoTab = nil }
            return
        }
        fullScreenVideoCheck = Task { [weak self, weak tab] in
            guard let tab else { return }
            let holds = await tab.screenVideo(fullScreen: true) != nil
            guard !Task.isCancelled, let self, tab === self.currentTab, (tab.webView?.fullscreenState ?? 0) != 0,
                holds != (self.fullScreenVideoTab === tab)
            else { return }
            self.fullScreenVideoTab = holds ? tab : nil
            Diagnostics.log(
                .video, "Page full screen \(holds ? "shows a video: Left and Right skip it" : "has no video")")
        }
    }

    /// Left and Right skip the video on screen in full screen (C19): the page's element full
    /// screen when it shows one, or the in-page enlarged video.
    private func isVideoFullScreen(_ tab: BrowserTab) -> Bool {
        inPageVideoTab === tab || ((tab.webView?.fullscreenState ?? 0) != 0 && fullScreenVideoTab === tab)
    }

    /// Skips the full-screen video by `seconds`, within what it can reach (`MediaSeek.target`),
    /// and says where it landed. Clicks that come while one is applied add up, as the TV app's do.
    private func skipScreenVideo(in tab: BrowserTab, by seconds: Double) {
        pendingVideoSkip += seconds
        guard !isSkippingVideo else { return }
        isSkippingVideo = true
        Task { [weak self, weak tab] in
            while let self, let tab, self.pendingVideoSkip != 0, tab === self.currentTab {
                let step = self.pendingVideoSkip
                self.pendingVideoSkip = 0
                await self.applyVideoSkip(step, in: tab)
            }
            self?.pendingVideoSkip = 0
            self?.isSkippingVideo = false
        }
    }

    /// A held Left or Right skips again every `MediaSeek.HeldSkip.interval`, while the full-screen
    /// video is still on screen and nothing covers it. A release that never arrived (the press
    /// ended, or a screen came up) ends it, as for the highlight's held arrow.
    private func repeatHeldVideoSkip(at now: CFTimeInterval) {
        guard var held = heldVideoSkip else { return }
        guard presentedViewController == nil, !isPageCovered, !isToolbarFocused, let tab = currentTab,
            isVideoFullScreen(tab), held.press.phase != .ended, held.press.phase != .cancelled
        else {
            heldVideoSkip = nil
            return
        }
        guard let seconds = held.rule.step(at: now, busy: isSkippingVideo) else { return }
        heldVideoSkip = held
        skipScreenVideo(in: tab, by: seconds)
    }

    private func applyVideoSkip(_ seconds: Double, in tab: BrowserTab) async {
        guard let found = await tab.screenVideo(fullScreen: inPageVideoTab !== tab) else {
            Diagnostics.log(.video, "Skip: no video on screen")
            heldVideoSkip?.rule.end()
            return
        }
        guard let target = MediaSeek.target(found.state, by: seconds) else {
            // Either end, or a live stream's live edge: a held arrow stops here.
            Diagnostics.log(.video, "Skip: the video cannot go further that way")
            heldVideoSkip?.rule.end()
            return
        }
        guard await tab.seekScreenVideo(to: target, in: found.frame), tab === currentTab else { return }
        Diagnostics.log(.video, "Skip \(Int(saturating: seconds)) s in full screen")
        showMediaPosition(target, in: found.state)
    }

    /// Siri or Control Center moved the page's media (C18): the same position toast as a skip in
    /// full screen, as the TV app shows where its video went. Only over the shown tab.
    func tab(_ tab: BrowserTab, remoteSought time: Double, in state: MediaSeek.State) {
        guard tab === currentTab else { return }
        showMediaPosition(time, in: state)
    }

    /// Skip Sponsored Segments skipped a part in the page's player: a toast names it and says where
    /// Undo Skip is. The toast takes no focus and no press, which over a page may be meant for the
    /// page; the toolbar's offer slot and the page menu hold the button.
    func tab(_ tab: BrowserTab, skippedInPage segment: SponsorSegment) {
        guard tab === currentTab else { return }
        let skipped = String(
            localized: "Skipped: \(segment.category.localizedName)",
            comment: "Native player: what a SponsorBlock skip left out, shown beside Undo Skip")
        let undo = String(
            localized: "Undo Skip is in the toolbar",
            comment: "The second line of the toast after a SponsorBlock skip in a web page's own video player")
        toast.show(skipped + "\n" + undo, for: PageSponsorSkipper.noticeShown)
        // A raised toolbar offers it at once, but never under the finger that is on Play Video.
        if toolbar.state.isExpanded, toolbarModel.focused != .pageOffer { refreshOffer() }
    }

    func tabIsUnderToolbar(_ tab: BrowserTab) -> Bool {
        tab === currentTab && (toolbar.state.isExpanded || presentedViewController != nil)
    }

    /// "0:52 / 3:00", or for a live stream how far behind live, or "Live".
    private func showMediaPosition(_ target: Double, in state: MediaSeek.State) {
        let position = MediaSeek.clock(target)
        if let duration = state.duration {
            // The TV's own way to write it, the same in every language.
            toast.show("\(position) / \(MediaSeek.clock(duration))")
        } else if let edge = MediaSeek.liveEdge(state), edge - target >= 1 {
            toast.show(
                String(localized: "\(MediaSeek.clock(edge - target)) behind live", comment: "A live stream's position"))
        } else {
            toast.show(String(localized: "Live", comment: "A live stream at its newest point"))
        }
    }

    /// While the page is full screen, other windows may become key after the browser's took it
    /// back: WebKit's own when its animation ends, and a window WebKit adds over it when the
    /// full-screen element holds a video (simulator, tvOS 27.2). The key window gets the remote's
    /// presses, so a Menu press there left the app. Take it back.
    private func keepWindowOverPageFullscreen() {
        guard let window = view.window ?? topController.view.window, !window.isKeyWindow else { return }
        window.makeKey()
        takeFocusBack()
    }

    /// The browser's window took the key status back from another window (WebKit's full-screen
    /// one). While it was not key, UIKit had it remember its focused item, the page's surface, and
    /// the window then sends every later focus update there (`_rememberedFocusedItem`, read in
    /// lldb; nil before the page went full screen): the menu or a panel opened over the page,
    /// during full screen or after it, showed with nothing focused, and Menu left the app
    /// (docs/bugs/2026-11-08-menu-unfocused-after-full-screen.md). Hiding the surface for one focus
    /// update moves focus off it, which makes the window forget it; focus then goes to the screen
    /// on top.
    /// Focus stayed on the page's surface although it may not take focus now (it is covered, or under
    /// the raised toolbar): the window holds on to it, as after a window lost the key status
    /// (`takeFocusBack`), and no request moves it. Seen with the phone remote's Menu after the
    /// Phone Remote screen closed: the toolbar came up, focus stayed on the surface, and the focus
    /// guard asked the toolbar for it twice a second to no avail (e2e-secure, 2026-11-15, on main
    /// too). Hiding the surface for one focus update makes the window let go.
    private func releaseFocusFromSurface() {
        guard !surface.canBecomeFocused, UIFocusSystem.focusSystem(for: view)?.focusedItem === surface else { return }
        Diagnostics.log(.input, "Focus held on the page's surface; released it")
        surface.isHidden = true
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        surface.isHidden = false
    }

    private func takeFocusBack() {
        surface.isHidden = true
        Self.requestFocus(into: self)
        if let window = view.window { UIFocusSystem.focusSystem(for: window)?.updateFocusIfNeeded() }
        surface.isHidden = false
        Self.requestFocus(into: topController)
    }

    private func followPageFullscreen() {
        // A screen presented full screen (the native player) takes the browser's view out of the
        // window; the presented one is still in it.
        guard let window = view.window ?? topController.view.window else { return }
        let webView = currentTab?.webView
        let state = webView?.fullscreenState ?? 0
        if state != 0, let pageWindow = webView?.pageView.window, pageWindow !== window {
            guard !isOverPageFullscreen || window.windowLevel <= pageWindow.windowLevel else { return }
            isOverPageFullscreen = true
            window.windowLevel = pageWindow.windowLevel + 1
            view.backgroundColor = .clear
            // WebKit leaves a snapshot of the page where the web view was; it would hide the
            // full-screen element underneath.
            webContainer.isHidden = true
            window.makeKeyAndVisible()
            // WebKit's window took focus for its close button; bring it back to the screen on top.
            takeFocusBack()
            hoverNeedsCheck = true
        } else if state == 0, isOverPageFullscreen {
            isOverPageFullscreen = false
            window.windowLevel = .normal
            view.backgroundColor = Theme.uiColor(.neutral)
            webContainer.isHidden = false
            window.makeKeyAndVisible()
            takeFocusBack()
            hoverNeedsCheck = true
        }
    }

    /// A `.user.js`, `.crx` or `.xpi` address opened in a tab: the install sheet, one at a time. A page that sends
    /// itself to the same script again right after the sheet closed gets nothing.
    func tab(_ tab: BrowserTab, requestsInstallOf url: URL) {
        guard tab === currentTab else { return }
        presentInstallSheet(url)
    }

    private func presentInstallSheet(_ url: URL) {
        guard
            !(lastInstallRequest?.url == url
                && Date().timeIntervalSince(lastInstallRequest?.closed ?? .distantPast) < 10)
        else { return }
        presentInstallSheet(.address(url, extension: ExtensionAddress.opensInstallSheet(url)), closed: nil)
    }

    /// The install sheet for `sheet`, one at a time: false, showing nothing, while one is up.
    /// `closed` hears the name of what was installed, nil when nothing was (the phone that asked
    /// for it, `PhoneAddOns`).
    @discardableResult
    func presentInstallSheet(_ sheet: InstallSheet, closed: ((String?) -> Void)?) -> Bool {
        guard !isShowingInstallSheet else { return false }
        let close: (String?) -> Void = { [weak self] installed in
            self?.closeInstallSheet(sheet.address, installed: installed)
            closed?(installed)
        }
        let present = { [weak self] () -> Void in
            // A switch began while the screen in front closed: nothing is installed for the next profile.
            guard self.map({ !ProfileSwitch.isLeaving($0) }) == true else {
                closed?(nil)
                return
            }
            self?.installSheet = self?.presentPanel(
                PanelContainer(title: sheet.title, width: .list, dismiss: { close(nil) }) { sheet.content(done: close) }
            )
        }
        if presentedViewController != nil { dismiss(animated: false, completion: present) } else { present() }
        return true
    }

    /// `installed` is the name of what was installed, nil when nothing was.
    private func closeInstallSheet(_ url: URL?, installed: String?) {
        if let url { lastInstallRequest = (url, Date()) }
        dismiss(animated: true) { [weak self] in
            if let installed {
                self?.toast.show(String(localized: "Installed \(installed). It runs from the next page load."))
            }
        }
    }

    /// Tells the system about the shown tab's media: whether the screen may sleep, and what Now
    /// Playing shows (`PageMediaCenter`).
    func updateMedia() {
        mediaUpdate += 1
        let update = mediaUpdate
        // Sound in the shown tab stops the sound playing behind it.
        if let shown = currentTab, shown.playsAudio { tabManager.silencePlayingBehind(shownPlaysAudio: true) }
        let tab = mediaTab
        // Weak: a recheck waits up to seconds, and it must not keep a closed tab or a left
        // profile's browser alive meanwhile.
        Task { [weak self, weak tab] in
            // WebKit's own state is weighed against the page script's reports
            // (`PageMediaSession.verdict`); nil on a WebKit that cannot tell.
            let state = await tab?.webView?.mediaPlaybackState()
            let recheck: TimeInterval?
            do {
                guard let self, update == mediaUpdate else { return }
                recheck = mediaCenter.update(
                    tab: tab, webKitState: state, isAppActive: UIApplication.shared.applicationState == .active,
                    isNativePlayerShown: nativePlayer != nil)
            }
            // WebKit tells nobody when its state changes, and a grace period runs out silently:
            // ask again then, unless something newer asked first.
            guard let recheck else { return }
            try? await Task.sleep(for: .seconds(recheck))
            guard let self, update == mediaUpdate else { return }
            updateMedia()
        }
    }

    /// A typed address whose host could not be found: offer to search for the text instead, with
    /// the search engine from Settings.
    func tab(_ tab: BrowserTab, offersSearchFor text: String) {
        let failed = String(localized: "“\(text)” could not be reached.")
        guard tab === currentTab, !isPageCovered, presentedViewController == nil, view.window != nil else {
            toast.show(failed)
            return
        }
        let engine = settings.searchEngine
        let alert = UIAlertController(
            title: String(localized: "Search for “\(text)” instead?"), message: failed, preferredStyle: .alert)
        let search = UIAlertAction(title: String(localized: "Search \(engine.name)"), style: .default) {
            [weak tab] _ in
            tab?.load(engine.searchURL(for: text))
        }
        alert.addAction(search)
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.preferredAction = search
        present(alert, animated: true)
    }

    /// HTTPS-Only refused an http page that has no https: say so, and offer it over http once.
    /// A tab in the background, or with something on screen, gets a toast.
    func tab(_ tab: BrowserTab, refusesInsecure url: URL) {
        let host = URLResolver.displayHost(url)
        guard tab === currentTab, !isPageCovered, presentedViewController == nil, view.window != nil else {
            toast.show(String(localized: "\(host) has no secure connection. HTTPS-Only stopped it."))
            return
        }
        let alert = UIAlertController(
            title: String(localized: "\(host) has no secure connection"),
            message: String(
                localized:
                    "HTTPS-Only is on in Settings, so the page did not open. Over HTTP, what you send and see on it can be read and changed on the way."
            ),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: String(localized: "Open over HTTP Once"), style: .destructive) { [weak tab] _ in
                tab?.openOverHTTPOnce(url)
            })
        present(alert, animated: true)
    }

    func tab(_ tab: BrowserTab, showsNotice message: String) {
        guard tab === currentTab else { return }
        toast.show(message)
    }

    /// Block Automatic Redirects stopped the page: a toast names where it wanted to go, and the
    /// page menu offers it (Open, Allow Redirects on This Site). A toast never asks.
    func tab(_ tab: BrowserTab, stoppedRedirectTo target: URL) {
        guard tab === currentTab else { return }
        toast.show(
            String(localized: "Stopped a redirect to \(URLResolver.displayHost(target)). The page menu can open it."))
        refreshMenu()
    }

    /// A page's own Open App button for YouTube, pressed by the user.
    func tab(_ tab: BrowserTab, opensApp url: URL) {
        guard tab === currentTab else { return }
        guard AppOpener.canOpen(YouTubeLink.probe) else {
            toast.show(String(localized: "YouTube isn't installed on this Apple TV"))
            return
        }
        tab.pauseMedia()
        openApp(url, failure: String(localized: "YouTube didn't open"))
    }
}
