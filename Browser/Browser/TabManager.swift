//
//  TabManager.swift
//  Browser
//

import BrowserCore
import BrowserStore
import Foundation
import Observation

@Observable
final class TabManager {

    private(set) var tabs: [BrowserTab] = [] {
        didSet { notePrivateTabs() }
    }
    private(set) var selectedID: UUID?
    /// Most recent first; kept for this session only, and never for private tabs.
    private(set) var recentlyClosed: [ClosedTab] = []
    /// Tabs whose sound goes on while another tab is shown (When You Switch Tabs > Keep Playing),
    /// the one left most recently first.
    @ObservationIgnored private(set) var playingBehind: [UUID] = []

    struct ClosedTab: Identifiable {
        let id = UUID()
        var url: URL
        var title: String
    }

    /// Apple TV memory is tight; tabs beyond this many live engines are suspended, except what
    /// `IdleTabs.capKeep` keeps (docs/engine.md, Idle tabs).
    let maxLiveEngines = 4
    /// How many kept tabs may hold an engine past `maxLiveEngines`, six in all; the native player's
    /// tab stays even past them. The TV warned of memory with two to four tabs open.
    let maxKeptPastLimit = 2

    /// How long a tab may go unseen before its engine is freed (`IdleTabs.limit`, five minutes);
    /// `-WBIdleTabSeconds` shortens it for a test.
    static let idleLimit = TestMode.idleTabSeconds ?? IdleTabs.limit

    @ObservationIgnored private let defaults: UserDefaults
    /// Holds the whole session; tvOS may empty it (docs/storage.md).
    @ObservationIgnored private let store: BrowserStore
    @ObservationIgnored private let settings = BrowserSettings.shared
    @ObservationIgnored private lazy var liveEngines = LiveEngines<UUID>(limit: maxLiveEngines, extra: maxKeptPastLimit)
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var saveSchedule = SaveSchedule(delay: 2, maxWait: 10)
    /// The next tab's `opened`.
    @ObservationIgnored private var nextOpened = 0

    /// Set by a restore from the phone (`ProfileSwitch.reopen`): the next session comes back even
    /// with On Launch set to Home Page, since the profile was not left.
    static var restoresNextSession = false

    /// The few tabs kept in UserDefaults in case tvOS empties the store (`FallbackSession`).
    private static let fallbackKey = "tabs.fallback"
    /// The session before it moved to the store; deleted at launch, not moved (owner, 2026-11-07).
    private static let removedSessionKey = "tabs.session"
    /// The fallback last written, so an unchanged one is not written again.
    @ObservationIgnored private var writtenFallback: Data?
    /// Its share; smaller after tvOS warned that the defaults outgrew their limit.
    @ObservationIgnored private var fallbackShare = DefaultsBudget.fallbackSession

    /// Which tab opened which, for Back on a tab's first page (`BackPress`); in memory only, so a
    /// relaunch forgets it (owner, 2026-11-12).
    @ObservationIgnored private(set) var openers = TabOpeners<UUID>()

    /// The tab whose video the native player shows, full screen or in Picture in Picture; set by the
    /// browser. Its page takes the video's time back when the player closes, so it keeps its engine.
    @ObservationIgnored var nativePlayerTab: () -> BrowserTab? = { nil }

    /// Called with each tab as it closes (not for a profile switch, which ends everything).
    @ObservationIgnored var onClose: ((BrowserTab) -> Void)?

    /// Its profile was left (`closeForProfileSwitch`): it opens and saves nothing any more. What waited
    /// for a screen to close, or for a page, can still come; its list is empty by now, and one tab
    /// saved over the profile's own tabs would lose them all
    /// (docs/bugs/2026-12-23-waiting-phone-command-runs-in-the-left-browser.md).
    @ObservationIgnored private(set) var hasLeft = false

    @ObservationIgnored weak var tabDelegate: BrowserTabDelegate? {
        didSet { for tab in tabs { tab.delegate = tabDelegate } }
    }

    init(defaults: UserDefaults = ProfileStorage.current.defaults, store: BrowserStore = .shared) {
        self.defaults = defaults
        self.store = store
        defaults.removeObject(forKey: Self.removedSessionKey)
    }

    var selectedTab: BrowserTab? {
        tabs.first { $0.id == selectedID } ?? tabs.first
    }

    /// Tabs by most recent use, newest first; only tabs used since launch.
    var recentlyUsedIDs: [UUID] { liveEngines.order }

    var selectedIndex: Int? {
        guard let selectedTab else { return nil }
        return tabs.firstIndex { $0 === selectedTab }
    }

    /// The one tab order (`TabOrder`): All Tabs and the sidebar list the same tabs in the same order,
    /// one side of the switch at a time.
    var order: TabOrder { TabOrder(tabs.map { ($0.id, $0.isPrivate) }) }

    /// The tabs of one side of the switch, in order.
    func tabs(on side: TabSide) -> [BrowserTab] {
        tabs.filter { $0.isPrivate == (side == .private) }
    }

    /// Moves `tab` to `position` among the tabs of its own side. A private tab's move writes
    /// nothing: the saved session leaves private tabs out (`PrivateTabs`).
    func move(_ tab: BrowserTab, toPosition position: Int) {
        var order = order
        guard order.move(tab.id, toPosition: position) else { return }
        let byID = Dictionary(uniqueKeysWithValues: tabs.map { ($0.id, $0) })
        tabs = order.entries.compactMap { byID[$0.id] }
        if !tab.isPrivate { saveSession() }
    }

    // MARK: Session

    /// Brings back the tabs from the store, or from the fallback in UserDefaults when the store
    /// has no session (tvOS emptied Caches). Then writes both, so the fallback exists from the
    /// first launch of this build on.
    func restoreSession() {
        let restores = settings.restoreTabs || Self.restoresNextSession
        // A restore from the phone opens the profile again without leaving it: the app On Launch
        // names is for a launch.
        let launchApp = Self.restoresNextSession ? nil : settings.onLaunch.app.flatMap(LibraryStore.shared.app)
        Self.restoresNextSession = false
        if restores, let session = store.session() ?? fallbackSession(), !session.tabs.isEmpty {
            // A session saved before tabs had `opened` takes tab order for it.
            tabs = session.tabs.enumerated().map { index, saved in
                let tab = BrowserTab(
                    id: saved.id, opened: saved.opened ?? index, url: saved.url, title: saved.title,
                    history: saved.history, tree: saved.tree)
                tab.webApp = saved.app
                return tab
            }
            nextOpened = (tabs.map(\.opened).max() ?? -1) + 1
            for tab in tabs { tab.delegate = tabDelegate }
            let shown = tabs.first { $0.id == session.selected } ?? tabs.first
            selectedID = shown?.id
            // The tab on screen is the most recently used one, as after `select(_:)`: Back on a new
            // tab returns to it, and it is one of the live engines
            // (docs/bugs/2026-12-07-launch-tab-not-recently-used.md).
            if let shown { touch(shown) }
        }
        if tabs.isEmpty {
            _ = newTab(url: settings.homePageURL, select: true, isPrivate: settings.openedWithLegacyPrivateBrowsing)
        } else {
            saveSession()
        }
        // On Launch's app (C32), in front of the session's tabs: its own tab when the session kept
        // one, else the empty tab on screen, else a new one.
        if let launchApp {
            Diagnostics.log(.navigation, "On Launch opens a favourite as an app")
            openApp(launchApp, isPrivate: settings.openedWithLegacyPrivateBrowsing)
        }
        // A profile opened behind its locked picker reads its pictures only once the PIN is typed
        // (`ProfileActions.unlock`): nothing of its pages is in memory before that.
        if !ProfileLockState.isLocked { showSavedPreviews() }
        // Tab History's snapshots of tabs that are gone (closed before a crash, a session not
        // restored), once launch is over.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self else { return }
            ProfileStorage.current.pageSnapshots.retain(tabs: Set(tabs.map(\.id)))
        }
    }

    /// Gives each normal tab without a picture the one kept in the profile's Caches, so All Tabs
    /// and the sidebar show them from the first frame after a relaunch. Tabs whose file tvOS
    /// purged show their site's colour and icon until they are shown again.
    func showSavedPreviews() {
        let start = ContinuousClock.now
        let snapshots = ProfileStorage.current.pageSnapshots
        var count = 0
        var bytes = 0
        for tab in tabs where !tab.isPrivate && tab.snapshot == nil && tab.url != nil {
            guard let data = snapshots.preview(tab: tab.id) else { continue }
            tab.showSavedPreview(data)
            count += 1
            bytes += data.count
        }
        guard count > 0 else { return }
        let milliseconds = (ContinuousClock.now - start) / .milliseconds(1)
        Diagnostics.log(
            .storage,
            "Tab pictures: \(count) read from Caches in \(String(format: "%.1f", milliseconds)) ms, \(bytes / 1024) KB")
    }

    private func fallbackSession() -> SavedSession? {
        guard let data = defaults.data(forKey: Self.fallbackKey),
            let fallback = try? JSONDecoder().decode(FallbackSession.self, from: data), !fallback.tabs.isEmpty
        else { return nil }
        Diagnostics.log(
            .storage, "No tabs in the store; restored \(fallback.tabs.count) from the UserDefaults fallback")
        return fallback.session
    }

    /// Saves the session two seconds after the last call, so the page loads of a navigation
    /// write it once, and a kill soon after still finds the newest page. Changes that keep
    /// coming are still saved at least every 10 seconds (`SaveSchedule`).
    func scheduleSave() {
        guard !hasLeft else { return }
        let due = saveSchedule.changed(at: Date())
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            // Session storage is read asynchronously; the live tabs' copies go with this save.
            for tab in tabs where tab.webView != nil && !tab.isPrivate { await tab.refreshSessionStorage() }
            guard !Task.isCancelled else { return }
            saveSession()
        }
    }

    /// Writes the normal tabs, all of them to the store and a few to the fallback in UserDefaults;
    /// private tabs never reach the disk (PrivateTabs in BrowserCore).
    func saveSession() {
        pendingSave?.cancel()
        pendingSave = nil
        guard !hasLeft else { return }
        saveSchedule.saved()
        let saved = PrivateTabs.savedSession(tabs: tabs.map { ($0.id, $0.isPrivate) }, selected: selectedID)
        let session = SavedSession(
            tabs: tabs.filter { saved.ids.contains($0.id) }.map {
                SavedSession.Tab(
                    id: $0.id, url: $0.addressToReopen, title: $0.titleToSave, opened: $0.opened,
                    history: $0.historyForSaving(), tree: $0.treeForSaving(), app: $0.webApp)
            },
            selected: saved.selected)
        store.saveSession(session)
        // The selected tab and the 20 opened most recently, kept to their share of the defaults
        // budget; a tab with a huge URL is left out.
        if let data = try? JSONEncoder().encode(FallbackSession(session, share: fallbackShare)), data != writtenFallback
        {
            defaults.set(data, forKey: Self.fallbackKey)
            writtenFallback = data
        }
    }

    /// tvOS warned that the app's defaults passed 512 KB: keep only the selected tab in the
    /// fallback for the rest of this run. The store still has every tab.
    func shrinkFallback() {
        fallbackShare = DefaultsBudget.Share(
            maxItems: 1, maxBytes: fallbackShare.maxBytes, maxItemBytes: fallbackShare.maxItemBytes)
        saveSession()
    }

    // MARK: Tabs

    /// Opens the app of the favourite `app` (C32) on the `isPrivate` side (`WebApp.placement`): its
    /// own tab when one is open, back on the app's address if that tab left the app's site; else
    /// the empty tab on screen; else a new tab. The tab shown keeps the bookmark's id, so the
    /// browser leaves its pages alone and the app comes back to it next time.
    @discardableResult
    func openApp(_ app: Bookmark, isPrivate: Bool) -> BrowserTab {
        let shown = selectedTab
        let placement = WebApp.placement(
            app: app.id, isPrivate: isPrivate || ProfileContext.current.isGuest,
            tabs: tabs.map {
                WebApp.Tab(
                    id: $0.id, app: $0.webApp, isPrivate: $0.isPrivate,
                    isEmpty: $0.isStartPage && $0.webView?.url == nil)
            },
            current: shown?.id)
        let tab: BrowserTab
        switch placement {
        case .show(let id):
            guard let own = tabs.first(where: { $0.id == id }) else { return newAppTab(app, isPrivate: isPrivate) }
            tab = own
            if !WebApp.isInScope(own.url, app: app.url) { own.load(app.url) }
        case .loadHere:
            guard let shown else { return newAppTab(app, isPrivate: isPrivate) }
            tab = shown
            tab.load(app.url)
        case .newTab:
            return newAppTab(app, isPrivate: isPrivate)
        }
        tab.webApp = app.id
        if tab !== shown { select(tab) }
        saveSession()
        return tab
    }

    private func newAppTab(_ app: Bookmark, isPrivate: Bool) -> BrowserTab {
        let tab = newTab(url: app.url, select: false, isPrivate: isPrivate)
        tab.webApp = app.id
        select(tab)
        saveSession()
        return tab
    }

    /// Opens a tab, after `anchor` or at the end; `isPrivate` makes it a private tab that shares
    /// the in-memory data store. There is no limit on open tabs, and none closes by itself.
    /// `openedBy` is the tab it was opened from, and how (`TabOpeners`).
    @discardableResult
    func newTab(
        url: URL? = nil, select: Bool = true, after anchor: BrowserTab? = nil, isPrivate: Bool = false,
        openedBy: (tab: BrowserTab, kind: TabOpeners<UUID>.Kind)? = nil
    ) -> BrowserTab {
        // Every Guest tab is private (docs/design/profiles.md, Guest).
        let tab = BrowserTab(opened: nextOpened, url: url, isPrivate: isPrivate || ProfileContext.current.isGuest)
        nextOpened += 1
        guard !hasLeft else {
            // Closed from the start, so nothing loads in it.
            tab.close()
            return tab
        }
        tab.delegate = tabDelegate
        if let openedBy { openers.opened(tab.id, by: openedBy.tab.id, as: openedBy.kind) }
        if let anchor, let index = tabs.firstIndex(where: { $0 === anchor }) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
        if select { self.select(tab) }
        saveSession()
        return tab
    }

    /// A page's window (`PageWindow.Opening.window`): a tab after `opener`, shown at once, whose
    /// web view is made from the configuration WebKit passed, so the window has `window.opener`.
    /// It is private when its opener is: the configuration carries the opener's data store. `url` is
    /// what the page asked for; the tab is not named for it until that page commits
    /// (`BrowserTab.makeWindow`). Nil, with no tab opened, when the view could not be made.
    func newWindow(opener: BrowserTab, url: URL?, configuration: WebKitWebViewConfiguration) -> BrowserWebView? {
        let tab = BrowserTab(opened: nextOpened, url: url, isPrivate: opener.isPrivate)
        guard let window = tab.makeWindow(configuration: configuration) else { return nil }
        nextOpened += 1
        tab.delegate = tabDelegate
        openers.opened(tab.id, by: opener.id, as: .window)
        if let index = tabs.firstIndex(where: { $0 === opener }) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
        select(tab)
        saveSession()
        return window
    }

    /// The page in `tab`'s window called `window.close()`: the tab closes, and its opener shows
    /// when the window was on screen (`PageWindow.close`).
    func closeWindow(_ tab: BrowserTab) {
        guard tabs.contains(where: { $0 === tab }) else { return }
        let opener = opener(of: tab)
        switch PageWindow.close(
            isWindow: tab.webView?.isWindow ?? false, isShown: tab.id == selectedID, hasOpener: opener != nil)
        {
        case .ignore:
            return
        case .close:
            close(tab)
        case .closeShowingOpener:
            if let opener { close(tab, returningTo: opener) }
        case .closeShowingPrevious:
            closeReturningToPrevious(tab)
        }
    }

    /// Whether a tab that `opener` opens from `tab` is private (`NewTabSide`): New Tab in a private
    /// tab opens a private one.
    func opensPrivate(_ opener: NewTabSide.Opener, from tab: BrowserTab?) -> Bool {
        NewTabSide.side(for: opener, from: tab.map { $0.isPrivate ? .private : .normal }) == .private
    }

    func select(_ tab: BrowserTab) {
        if let previous = selectedTab, previous !== tab {
            // Only the tab that was on screen is being left: after the shown tab closed,
            // `selectedTab` falls back to the first tab, whose own record must stay.
            if previous.id == selectedID {
                previous.lastShown = Date()
                previous.mediaPlayedWhenLeft = previous.isPlayingMedia
            }
            // A tab in the background keeps its page, but not its sound or moving picture: its
            // media is suspended, and plays on from there when the tab is shown again. A WebKit
            // that cannot suspend pauses it instead. With Keep Playing (Settings or This Site),
            // a tab that plays sound goes on behind the new one (`BackgroundMedia`).
            // The page on screen's choice, and the one of a site it started loading too: a page
            // cannot borrow another site's Keep Playing by starting a load of it (`ShownPage`).
            let keeps = previous.shownPage.allows {
                settings.tabSwitchMedia(for: $0, isPrivate: previous.isPrivate) == .keepPlaying
            }
            if BackgroundMedia.keepsPlaying(choice: keeps ? .keepPlaying : .pause, playsAudio: previous.playsAudio) {
                playingBehind.removeAll { $0 == previous.id }
                playingBehind.insert(previous.id, at: 0)
                previous.playsBehind = true
            } else if !previous.suspendMedia(true, for: .background) {
                previous.pauseMedia()
            }
        }
        stopPlayingBehind(tab, suspend: false)
        tab.suspendMedia(false, for: .background)
        selectedTab?.captureSnapshot()
        selectedID = tab.id
        touch(tab)
        saveSession()
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        let next = TabAfterClose.next(
            closing: [tab.id], order: order, shown: selectedID, recentlyUsed: recentlyUsedIDs)
        remember(tab)
        openers.closed(tab.id)
        onClose?(tab)
        // A reopened tab starts a new history, so its snapshots have nothing to show.
        ProfileStorage.current.pageSnapshots.remove(tab: tab.id)
        Self.checkReleased(tab.webView.map { [$0] } ?? [], "Closed 1 tab")
        tab.close()
        tabs.remove(at: index)
        liveEngines.remove(tab.id)
        playingBehind.removeAll { $0 == tab.id }
        endPrivateSessionIfUnused()
        showAfterClose(next)
    }

    func closeAll() {
        closeTabs(tabs, wholeSide: false)
    }

    /// Closes the tabs of one side of All Tabs' switch: "Close All Tabs" on the private side leaves
    /// the normal tabs alone, and the other way round.
    func closeAll(on side: TabSide) {
        closeTabs(tabs(on: side), wholeSide: true)
    }

    /// `wholeSide`: Close All Tabs on one side; on the normal side it never shows a private tab
    /// (`TabAfterClose`).
    private func closeTabs(_ closing: [BrowserTab], wholeSide: Bool) {
        guard !closing.isEmpty else { return }
        let ids = Set(closing.map(\.id))
        let next = TabAfterClose.next(
            closing: ids, order: order, shown: selectedID, recentlyUsed: recentlyUsedIDs, wholeSide: wholeSide)
        closing.reversed().forEach(remember)
        Self.checkReleased(
            closing.compactMap(\.webView), "Closed \(closing.count) \(closing.count == 1 ? "tab" : "tabs")")
        for tab in closing {
            openers.closed(tab.id)
            onClose?(tab)
            ProfileStorage.current.pageSnapshots.remove(tab: tab.id)
            tab.close()
        }
        tabs.removeAll { ids.contains($0.id) }
        for id in ids { liveEngines.remove(id) }
        playingBehind.removeAll { ids.contains($0) }
        endPrivateSessionIfUnused()
        showAfterClose(next)
    }

    /// Shows what `TabAfterClose` chose once tabs closed, and saves the session.
    private func showAfterClose(_ next: TabAfterClose.Next?) {
        switch next {
        case .tab(let id)?:
            if let tab = tabs.first(where: { $0.id == id }) { select(tab) }
        case .newTab?:
            newTab(url: nil, select: true)
            return
        case nil:
            break
        }
        saveSession()
    }

    /// The open tab that opened `tab`, while `tab` is on its first page (`TabOpeners`).
    func opener(of tab: BrowserTab) -> BrowserTab? {
        guard let id = openers.opener(of: tab.id) else { return nil }
        return tabs.first { $0.id == id }
    }

    /// `tab` loaded a page: a New Tab no longer returns to the tab it was opened from.
    func tabLoadedPage(_ tab: BrowserTab) {
        notePrivateTabs()
        openers.loadedPage(tab.id)
    }

    /// Back on `tab`'s first page: it closes and `opener` shows again.
    func close(_ tab: BrowserTab, returningTo opener: BrowserTab) {
        select(opener)
        close(tab)
    }

    /// Back on an empty tab with others open: it closes and the tab used before it shows.
    func closeReturningToPrevious(_ tab: BrowserTab) {
        let previous = recentlyUsedIDs.first { id in id != tab.id && tabs.contains { $0.id == id } }
        if let previous, let other = tabs.first(where: { $0.id == previous }) { select(other) }
        close(tab)
    }

    /// A profile switch: every tab goes, private ones included, without a new one and without a
    /// place in Recently Closed; the private store and the private session end with them. Private
    /// tabs never carry from one person to another (docs/design/profiles.md, Switching).
    func closeForProfileSwitch() {
        hasLeft = true
        pendingSave?.cancel()
        openers = TabOpeners()
        Self.checkReleased(tabs.compactMap(\.webView), "Old profile's tabs")
        for tab in tabs {
            // Normal tabs come back with the profile, their snapshots with them; private ones end.
            if tab.isPrivate { ProfileStorage.current.pageSnapshots.remove(tab: tab.id) }
            tab.close()
        }
        tabs.removeAll()
        liveEngines.removeAll()
        playingBehind.removeAll()
        recentlyClosed.removeAll()
        WebsiteData.discardPrivateStore()
        PrivateSession.end()
    }

    /// Reopens the most recently closed tab (or a specific one) next to the current tab.
    @discardableResult
    func reopenClosedTab(_ closed: ClosedTab? = nil) -> BrowserTab? {
        guard let target = closed ?? recentlyClosed.first else { return nil }
        recentlyClosed.removeAll { $0.id == target.id }
        // A lone blank start page tab is replaced rather than kept beside the reopened one.
        let blank = tabs.count == 1 && tabs[0].isStartPage && tabs[0].webView == nil ? tabs[0] : nil
        let tab = newTab(
            url: target.url, select: true, after: selectedTab, isPrivate: opensPrivate(.reopen, from: selectedTab))
        if let blank, let index = tabs.firstIndex(where: { $0 === blank }) {
            tabs.remove(at: index)
            liveEngines.remove(blank.id)
            endPrivateSessionIfUnused()
            saveSession()
        }
        return tab
    }

    /// Takes `closed` off Recently Closed without opening a tab: the start page opens it in its own
    /// tab.
    func forgetClosed(_ closed: ClosedTab) {
        recentlyClosed.removeAll { $0.id == closed.id }
    }

    /// The tabs playing behind the shown one, newest first.
    var tabsPlayingBehind: [BrowserTab] {
        playingBehind.compactMap { id in tabs.first { $0.id == id } }
    }

    /// `tab` no longer plays behind the shown tab; `suspend` stops its media as a hidden tab's.
    func stopPlayingBehind(_ tab: BrowserTab, suspend: Bool) {
        guard tab.playsBehind || playingBehind.contains(tab.id) else { return }
        playingBehind.removeAll { $0 == tab.id }
        tab.playsBehind = false
        if suspend, !tab.suspendMedia(true, for: .background) { tab.pauseMedia() }
    }

    /// The shown tab started making sound: the sound behind it stops (`BackgroundMedia.silenced`).
    func silencePlayingBehind(shownPlaysAudio: Bool) {
        let behind = tabsPlayingBehind
        let silenced = BackgroundMedia.silenced(
            shownPlaysAudio: shownPlaysAudio, behind: behind.map { (id: $0.id, playsAudio: $0.playsAudio) })
        for tab in behind where silenced.contains(tab.id) { stopPlayingBehind(tab, suspend: true) }
    }

    /// Clear History: the list names pages the user had open.
    func clearRecentlyClosed() {
        recentlyClosed.removeAll()
    }

    /// Clear History: the tabs' saved Back and Forward lists go too, from the store at once, and
    /// every Tab History snapshot with them.
    func forgetTabHistory() {
        for tab in tabs { tab.forgetHistory() }
        ProfileStorage.current.pageSnapshots.removeAll()
        saveSession()
    }

    /// Two seconds after tabs closed, how many of their web views are still in memory, in the
    /// diagnostics log ("Closed 1 tab: 0 of 1 web views still in memory 2 s later"). Each held a
    /// page; WebKit closes it at once where it can (`BrowserWebView.close`), and one still held
    /// is memory that should have gone (docs/bugs/2026-12-01-profile-switch-old-audio.md).
    private static func checkReleased(_ views: [BrowserWebView], _ what: String) {
        guard !views.isEmpty else { return }
        let held = views.map { view in { [weak view] in view != nil } }
        Task {
            try? await Task.sleep(for: .seconds(2))
            let alive = held.filter { $0() }.count
            Diagnostics.log(.memory, "\(what): \(alive) of \(held.count) web views still in memory 2 s later")
        }
    }

    /// Whether the log's last word was that a private tab holds a page.
    @ObservationIgnored private var notedPrivateTabs = false

    /// A line when the first private tab holds a page and when none does any more, for who would end the
    /// app: they are in memory only and go with it (`mise run tv-check`, docs/testing.md). It says
    /// nothing else of them. `again`: as the app leaves the front, so a log that has started anew
    /// since still says it.
    func notePrivateTabs(again: Bool = false) {
        let open = tabs.contains { $0.isPrivate && (!$0.isStartPage || $0.webView?.url != nil) }
        guard open != notedPrivateTabs || (open && again) else { return }
        notedPrivateTabs = open
        Diagnostics.log(.navigation, open ? "Private tabs: open" : "Private tabs: none open")
    }

    /// After the last private tab closes, its cookies and storage go with it, and so do the
    /// private tabs' per-site choices.
    private func endPrivateSessionIfUnused() {
        guard !tabs.contains(where: \.isPrivate) else { return }
        WebsiteData.discardPrivateStore()
        PrivateSession.end()
    }

    private func remember(_ tab: BrowserTab) {
        guard !tab.isPrivate, let url = tab.url else { return }
        recentlyClosed.removeAll { $0.url == url }
        recentlyClosed.insert(ClosedTab(url: url, title: tab.displayTitle), at: 0)
        if recentlyClosed.count > 10 { recentlyClosed.removeLast(recentlyClosed.count - 10) }
    }

    /// Gives every normal tab a new web view, e.g. after its website data was cleared. Private
    /// tabs keep theirs: their data was never on disk.
    func rebuildNormalEngines() {
        for tab in tabs where !tab.isPrivate { tab.rebuildWebView() }
    }

    /// Keeps only the most recently used tabs' engines alive.
    private func touch(_ tab: BrowserTab) {
        liveEngines.use(tab.id)
        suspendSurplusEngines()
    }

    /// Suspends the tabs past `maxLiveEngines`. A tab still loading cannot let go yet; it stays
    /// tracked and goes on a later call (the next tab switch, or when a page finishes loading). The
    /// native player's tab stays too, and so do up to `maxKeptPastLimit` tabs with typed text, media
    /// left playing or a window of theirs still open, the newest first (`IdleTabs.capKeep`); a
    /// memory warning still takes theirs.
    func suspendSurplusEngines() {
        let player = nativePlayerTab()
        liveEngines.trim(
            keeping: { id in
                tabs.first { $0.id == id }.map { IdleTabs.capKeep(idleState(of: $0, nativePlayer: player)) } ?? .no
            },
            suspending: { id in tabs.first { $0.id == id }?.suspend() ?? true })
    }

    /// What `IdleTabs` needs to know about a background tab.
    private func idleState(of tab: BrowserTab, nativePlayer: BrowserTab?) -> IdleTabs.Tab {
        IdleTabs.Tab(
            hasWebView: tab.webView != nil, isShown: false, lastShown: tab.lastShown,
            isLoading: tab.webView?.isLoading ?? false, playsBehind: tab.playsBehind,
            hasPlayingMedia: tab.mediaPlayedWhenLeft, holdsNativePlayer: tab === nativePlayer,
            hasTypedText: tab.hasTypedText, hasOpenWindow: openers.hasOpenWindow(tab.id))
    }

    /// Frees the engines of tabs nobody has looked at for `idleLimit`, as a memory warning does
    /// for every background tab, except what `IdleTabs` keeps: the shown tab, a page loading,
    /// sound or video that goes on, the tab of the native player's video, typed text, the opener of
    /// a window still open. Private tabs too: their Back and Forward list waits in memory (`BrowserTab.keepPrivateHistory`), and
    /// their cookies and storage in the private store, which lasts while any private tab is open.
    /// A freed tab keeps its order in `liveEngines`, as after a memory warning.
    func freeIdleTabs(now: Date = Date()) {
        let shown = selectedTab
        let player = nativePlayerTab()
        var freed = 0
        for tab in tabs where tab !== shown {
            let state = idleState(of: tab, nativePlayer: player)
            guard IdleTabs.keep(state, now: now, limit: Self.idleLimit) == nil, tab.suspend() else { continue }
            freed += 1
        }
        guard freed > 0 else { return }
        Diagnostics.log(
            .memory,
            "Freed \(freed) idle \(freed == 1 ? "tab's engine" : "tabs' engines") (unseen for \(Int(Self.idleLimit)) s)"
        )
    }
}
