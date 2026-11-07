//
//  TabManager.swift
//  Browser
//

import BrowserCore
import Foundation
import Observation

@Observable
final class TabManager {

    private(set) var tabs: [BrowserTab] = []
    private(set) var selectedID: UUID?
    /// Most recent first; kept for this session only, and never for private tabs.
    private(set) var recentlyClosed: [ClosedTab] = []

    struct ClosedTab: Identifiable {
        let id = UUID()
        var url: URL
        var title: String
    }

    /// Apple TV memory is tight; tabs beyond this many live engines are suspended.
    let maxLiveEngines = 4
    let maxTabs = 24

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let settings = BrowserSettings.shared
    @ObservationIgnored private lazy var liveEngines = LiveEngines<UUID>(limit: maxLiveEngines)
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var saveSchedule = SaveSchedule(delay: 2, maxWait: 10)

    private struct SavedTab: Codable {
        var id: UUID
        var url: URL?
        var title: String
    }
    private struct SavedSession: Codable {
        var tabs: [SavedTab]
        var selected: UUID?
    }
    private static let sessionKey = "tabs.session"

    @ObservationIgnored weak var tabDelegate: BrowserTabDelegate? {
        didSet { for tab in tabs { tab.delegate = tabDelegate } }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var selectedTab: BrowserTab? {
        tabs.first { $0.id == selectedID } ?? tabs.first
    }

    var selectedIndex: Int? {
        guard let selectedTab else { return nil }
        return tabs.firstIndex { $0 === selectedTab }
    }

    // MARK: Session

    func restoreSession() {
        if settings.restoreTabs,
            let data = defaults.data(forKey: Self.sessionKey),
            let session = try? JSONDecoder().decode(SavedSession.self, from: data), !session.tabs.isEmpty
        {
            tabs = session.tabs.map { BrowserTab(id: $0.id, url: $0.url, title: $0.title) }
            for tab in tabs { tab.delegate = tabDelegate }
            selectedID = session.selected.flatMap { id in tabs.contains { $0.id == id } ? id : nil } ?? tabs.first?.id
        }
        if tabs.isEmpty {
            _ = newTab(url: settings.homePageURL, select: true, isPrivate: settings.openedWithLegacyPrivateBrowsing)
        }
    }

    /// Saves the session two seconds after the last call, so the page loads of a navigation
    /// write it once, and a kill soon after still finds the newest page. Changes that keep
    /// coming are still saved at least every 10 seconds (`SaveSchedule`).
    func scheduleSave() {
        let due = saveSchedule.changed(at: Date())
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            saveSession()
        }
    }

    /// Writes the normal tabs; private tabs never reach the disk (PrivateTabs in BrowserCore).
    func saveSession() {
        pendingSave?.cancel()
        pendingSave = nil
        saveSchedule.saved()
        let saved = PrivateTabs.savedSession(tabs: tabs.map { ($0.id, $0.isPrivate) }, selected: selectedID)
        // Kept to its share of the defaults budget; a tab with a huge URL is not restored.
        let savedTabs = DefaultsBudget.trimmed(
            tabs.filter { saved.ids.contains($0.id) }.map { SavedTab(id: $0.id, url: $0.url, title: $0.title) },
            to: DefaultsBudget.session)
        let session = SavedSession(tabs: savedTabs, selected: saved.selected)
        if let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: Self.sessionKey)
        }
    }

    // MARK: Tabs

    /// Opens a tab the user asked for; `isPrivate` makes it a private tab that shares the
    /// in-memory data store. At the cap the oldest tab the user is not on closes first.
    @discardableResult
    func newTab(url: URL? = nil, select: Bool = true, after anchor: BrowserTab? = nil, isPrivate: Bool = false)
        -> BrowserTab
    {
        if TabOpening.decide(openTabs: tabs.count, maxTabs: maxTabs, requester: .user) == .closeOldestFirst,
            let oldest = tabs.first(where: { $0 !== selectedTab })
        {
            close(oldest)
        }
        return insertTab(url: url, select: select, after: anchor, isPrivate: isPrivate)
    }

    /// Opens and selects a tab a page or another app asked for. It never closes a tab to make
    /// room: at the cap it opens nothing and returns nil.
    func openTabIfRoom(url: URL, after anchor: BrowserTab?, isPrivate: Bool, for requester: TabOpening.Requester)
        -> BrowserTab?
    {
        guard TabOpening.decide(openTabs: tabs.count, maxTabs: maxTabs, requester: requester) == .open else {
            return nil
        }
        return insertTab(url: url, select: true, after: anchor, isPrivate: isPrivate)
    }

    private func insertTab(url: URL?, select: Bool, after anchor: BrowserTab?, isPrivate: Bool) -> BrowserTab {
        let tab = BrowserTab(url: url, isPrivate: isPrivate)
        tab.delegate = tabDelegate
        if let anchor, let index = tabs.firstIndex(where: { $0 === anchor }) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
        if select { self.select(tab) }
        saveSession()
        return tab
    }

    func select(_ tab: BrowserTab) {
        if let previous = selectedTab, previous !== tab {
            // A tab in the background keeps its page, but not its sound or moving picture.
            previous.pauseMedia()
        }
        selectedTab?.captureSnapshot()
        selectedID = tab.id
        touch(tab)
        saveSession()
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        let wasSelected = tab.id == selectedID
        remember(tab)
        tab.stop()
        tab.webView?.removeFromSuperview()
        tabs.remove(at: index)
        liveEngines.remove(tab.id)
        discardPrivateStoreIfUnused()
        if tabs.isEmpty {
            newTab(url: nil, select: true)
            return
        }
        if wasSelected {
            let next = tabs[min(index, tabs.count - 1)]
            select(next)
        }
        saveSession()
    }

    func closeAll() {
        tabs.reversed().forEach(remember)
        for tab in tabs {
            tab.stop()
            tab.webView?.removeFromSuperview()
        }
        tabs.removeAll()
        liveEngines.removeAll()
        discardPrivateStoreIfUnused()
        newTab(url: nil, select: true)
    }

    /// Reopens the most recently closed tab (or a specific one) next to the current tab.
    @discardableResult
    func reopenClosedTab(_ closed: ClosedTab? = nil) -> BrowserTab? {
        guard let target = closed ?? recentlyClosed.first else { return nil }
        recentlyClosed.removeAll { $0.id == target.id }
        // A lone blank start page tab is replaced rather than kept beside the reopened one.
        let blank = tabs.count == 1 && tabs[0].isStartPage && tabs[0].webView == nil ? tabs[0] : nil
        let tab = newTab(url: target.url, select: true, after: selectedTab)
        if let blank, let index = tabs.firstIndex(where: { $0 === blank }) {
            tabs.remove(at: index)
            liveEngines.remove(blank.id)
            discardPrivateStoreIfUnused()
            saveSession()
        }
        return tab
    }

    /// Clear History: the list names pages the user had open.
    func clearRecentlyClosed() {
        recentlyClosed.removeAll()
    }

    /// After the last private tab closes, its cookies and storage go with it.
    private func discardPrivateStoreIfUnused() {
        if !tabs.contains(where: \.isPrivate) { WebsiteData.discardPrivateStore() }
    }

    private func remember(_ tab: BrowserTab) {
        guard !tab.isPrivate, let url = tab.url else { return }
        recentlyClosed.removeAll { $0.url == url }
        recentlyClosed.insert(ClosedTab(url: url, title: tab.displayTitle), at: 0)
        if recentlyClosed.count > 10 { recentlyClosed.removeLast(recentlyClosed.count - 10) }
    }

    func selectNext(offset: Int) {
        guard let index = selectedIndex, tabs.count > 1 else { return }
        let next = (index + offset + tabs.count) % tabs.count
        select(tabs[next])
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
    /// tracked and goes on a later call (the next tab switch, or when a page finishes loading).
    func suspendSurplusEngines() {
        liveEngines.trim { id in tabs.first { $0.id == id }?.suspend() ?? true }
    }
}
