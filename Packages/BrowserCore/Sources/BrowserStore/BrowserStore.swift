//
//  BrowserStore.swift
//  BrowserStore
//
//  The data that grows with use: full history, the full tab session, where videos stopped, their
//  subtitle delays and the subtitle files sent from the phone, and what userscripts and
//  extensions store. It lives in SwiftData models over `CompactDataStore`, compressed columns in
//  the profile's store suites in UserDefaults (`StoreShelf`), which tvOS keeps; it used to be a
//  SQLite file in Caches, which tvOS may empty. Every call runs on the main actor with the main
//  context and reads from memory.
//

import BrowserCore
import Foundation
import SwiftData

@MainActor public final class BrowserStore {

    /// How `open(shelf:)` found the store; the app writes anything but `.opened` to its log.
    public enum Opening: Equatable, Sendable {
        /// Blobs were there and read.
        case opened
        /// There were none (first launch, a new profile); an empty store.
        case created
        /// Some blobs did not read (their names and why); they were skipped, and the rest opened.
        case repaired([String])
    }

    /// What the open found. History is decoded in the background, so this waits for it; the app
    /// reads it once `whenHistoryLoaded` calls.
    public var opening: Opening {
        backend.finishHistory()
        if !backend.skipped.isEmpty { return .repaired(backend.skipped) }
        return backend.foundBlobs ? .opened : .created
    }
    /// Called with a message when a save or a write fails; the app writes it to its diagnostics log.
    public var onError: (String) -> Void = { _ in } {
        didSet { backend.onError = { [weak self] in self?.onError($0) } }
    }

    let context: ModelContext
    private let container: ModelContainer
    let backend: CompactBackend
    private var historyHandlers: [() -> Void] = []
    var madeDefaults: StoreDefaults?
    private var lastVisitNumber: Int?

    static let schema = Schema([
        VisitRecord.self, TabRecord.self, ResumeRecord.self, SubtitleDelayRecord.self, SubtitleFileRecord.self,
        ScriptValueRecord.self, PreferenceRecord.self,
    ])

    private init(backend: CompactBackend) {
        self.backend = backend
        let configuration = CompactConfiguration(
            name: "store-\(UUID().uuidString)", schema: Self.schema, backend: backend)
        // The schema is fixed and the data store opens nothing that can fail: its blobs were read
        // and decoded before this, and a blob that did not decode was skipped.
        container = try! ModelContainer(for: Self.schema, configurations: [configuration])
        context = ModelContext(container)
        context.autosaveEnabled = false
        backend.onWritten = { [weak self] stored, allowance, refused in
            self?.keepWithinBudget(stored: stored, allowance: allowance, refused: refused)
        }
        backend.whenHistoryDecoded { [weak self] in self?.historyDecoded() }
    }

    /// Opens the store kept in `shelf`'s suites. Never fails: a blob that does not read is skipped
    /// (`Opening.repaired`), and everything in the store may be lost.
    public static func open(shelf: StoreShelf, budget: StoreBudget = .perSuite) -> BrowserStore {
        // A store still open on the same suites (a profile left and opened again, a copy into it)
        // writes what it has first, so this one reads it.
        let name = shelf.suiteNames.first ?? ""
        openStores[name]?.value?.flush(wait: true)
        let backend = CompactBackend(shelf: shelf, budget: budget)
        openStores[name] = WeakBackend(value: backend)
        return BrowserStore(backend: backend)
    }

    private struct WeakBackend { weak var value: CompactBackend? }
    private static var openStores: [String: WeakBackend] = [:]
    private struct WeakStore { weak var value: BrowserStore? }
    private static var sharedStores: [String: WeakStore] = [:]

    /// The store kept in `shelf`'s suites, the same instance for as long as one is in use: the app
    /// reads a profile's preferences from wherever it is, and two stores on the same suites would
    /// each write their own.
    public static func shared(shelf: StoreShelf, budget: StoreBudget = .perSuite) -> BrowserStore {
        let name = shelf.suiteNames.first ?? ""
        if let live = sharedStores[name]?.value { return live }
        let store = open(shelf: shelf, budget: budget)
        sharedStores[name] = WeakStore(value: store)
        return store
    }

    /// A store that keeps nothing (Guest, tests).
    public static func inMemory() -> BrowserStore {
        BrowserStore(backend: CompactBackend(shelf: nil, budget: .perSuite))
    }

    /// The budget rule, which the app can change once the TV has answered how tvOS counts.
    public var budget: StoreBudget {
        get { backend.budget }
        set { backend.budget = newValue }
    }

    /// What the load found: a line per kind of blob (rows, KB, decode time), for the log.
    public var loadReport: String { backend.loadLines.joined(separator: "; ") }

    /// Bytes the store keeps in its suites, as last written.
    public var storedBytes: Int { backend.shelf?.storedBytes ?? 0 }

    /// Blob name to its stored bytes.
    public var storedSizes: [String: Int] { backend.shelf?.sizes ?? [:] }

    /// Writes every change now and returns once it is in UserDefaults: when the app goes to the
    /// background, before a profile closes, and in tests before reopening.
    public func flush() {
        backend.flush(wait: true)
    }

    /// Whether history has finished loading; until then a history query waits for it.
    public var isHistoryLoaded: Bool { backend.isHistoryLoaded }

    /// Runs `body` once history has loaded: at once if it has, else when its decode finishes,
    /// without blocking. The start page fetches Frequently Visited again then.
    public func whenHistoryLoaded(_ body: @escaping () -> Void) {
        if backend.isHistoryLoaded {
            body()
        } else {
            historyHandlers.append(body)
        }
    }

    private func historyDecoded() {
        backend.finishHistory()
        let handlers = historyHandlers
        historyHandlers.removeAll()
        for handler in handlers { handler() }
    }

    /// After a write: past what the budget allows, the oldest history goes first, then the oldest
    /// video positions, then the Back and Forward lists of the tabs opened longest ago (from what
    /// is written; the tabs keep them for the run). Never bookmarks, which are not here. A blob no
    /// suite had room for (`refused`, the suites' room is cut up between blobs) counts as excess too.
    private func keepWithinBudget(stored: Int, allowance: Int, refused: Int) {
        let excess = max(stored - allowance, refused)
        guard excess > 0 else { return }
        let sizes = storedSizes
        func bytes(_ match: (String) -> Bool) -> Int { sizes.filter { match($0.key) }.values.reduce(0, +) }
        let historyBytes = bytes { $0.hasPrefix("visits.") }
        let visits = historyCount()
        if visits > 0, historyBytes > 0 {
            let count = Self.share(of: visits, excess: excess, bytes: historyBytes)
            var oldest = FetchDescriptor<VisitRecord>(sortBy: [SortDescriptor(\.lastVisited)])
            oldest.fetchLimit = count
            for record in (try? context.fetch(oldest)) ?? [] { context.delete(record) }
            saveOrReport("history trimmed to the budget")
            onError(
                "Store \(excess / 1024) KB over its budget of \(allowance / 1024) KB: removed the \(count) oldest pages"
            )
            return
        }
        let positionBytes = bytes { $0 == ResumeCodec.blob }
        let positions = playbackPositionCount()
        if positions > 0, positionBytes > 0 {
            let count = Self.share(of: positions, excess: excess, bytes: positionBytes)
            var oldest = FetchDescriptor<ResumeRecord>(sortBy: [SortDescriptor(\.updated)])
            oldest.fetchLimit = count
            for record in (try? context.fetch(oldest)) ?? [] { context.delete(record) }
            saveOrReport("video positions trimmed to the budget")
            onError("Store \(excess / 1024) KB over its budget: removed the \(count) oldest video positions")
            return
        }
        let sessionBytes = bytes { $0 == TabCodec.blob }
        let limit = max(8 * 1024, sessionBytes - excess)
        guard limit < backend.limits.session else { return }
        backend.limits.session = limit
        backend.rewrite(Schema.entityName(for: TabRecord.self))
        onError("Store \(excess / 1024) KB over its budget: the tab session is written within \(limit / 1024) KB")
    }

    /// How many of `count` records to remove for `excess` of their `bytes`, a tenth more for the
    /// compression's slack, at least one.
    static func share(of count: Int, excess: Int, bytes: Int) -> Int {
        min(count, max(1, Int((Double(excess) / Double(bytes) * Double(count) * 1.1).rounded(.up))))
    }

    func save() throws {
        guard context.hasChanges else { return }
        try context.save()
    }

    func saveOrReport(_ what: String) {
        do {
            try save()
        } catch {
            context.rollback()
            onError("Store could not save \(what): \(error)")
        }
    }

    // MARK: History

    /// Counts a visit to `url`, newest first; one record per page however often it is visited.
    public func recordVisit(title: String, url: URL, at date: Date = Date()) {
        let key = url.normalizedForComparison
        if let record = visit(key: key) {
            record.lastVisited = date
            record.visitCount += 1
            if !title.isEmpty { record.title = title }
            record.address = url.absoluteString
        } else {
            context.insert(
                VisitRecord(
                    number: nextVisitNumber(), key: key, address: url.absoluteString, title: title,
                    lastVisited: date, visitCount: 1))
        }
        saveOrReport("a visit")
    }

    /// The number for a new visit record: one past the largest in history, never one a record
    /// still has.
    func nextVisitNumber() -> Int {
        let last =
            lastVisitNumber
            ?? (backend.table(for: Schema.entityName(for: VisitRecord.self))
                .column("number", Int.self).values.max() ?? 0)
        lastVisitNumber = last + 1
        return last + 1
    }

    /// Sets the title of the visit record for `url`, when there is one and the title differs.
    /// Returns true when it changed. A page whose title arrives after its load finished gets it
    /// here (`HistoryTitle` in BrowserCore decides when).
    @discardableResult
    public func updateTitle(_ title: String, for url: URL) -> Bool {
        guard !title.isEmpty, let record = visit(key: url.normalizedForComparison), record.title != title else {
            return false
        }
        record.title = title
        saveOrReport("a title")
        return true
    }

    public func removeVisit(id: UUID) {
        guard let number = VisitID.number(id) else { return }
        try? context.delete(model: VisitRecord.self, where: #Predicate { $0.number == number })
        saveOrReport("a removed visit")
    }

    /// Clears every visit, every video position, every subtitle delay and every subtitle file from
    /// the phone: where a video stopped, that its subtitles were moved, or which film a subtitle
    /// file is for, tells what was watched.
    public func clearHistory() {
        try? context.delete(model: VisitRecord.self)
        try? context.delete(model: ResumeRecord.self)
        try? context.delete(model: SubtitleDelayRecord.self)
        try? context.delete(model: SubtitleFileRecord.self)
        saveOrReport("cleared history")
    }

    public func historyCount() -> Int {
        (try? context.fetchCount(FetchDescriptor<VisitRecord>())) ?? 0
    }

    /// The newest `limit` visits, from `offset`.
    public func recentHistory(limit: Int, offset: Int = 0) -> [HistoryEntry] {
        entries(Self.recentHistoryDescriptor(limit: limit, offset: offset))
    }

    /// The query behind `recentHistory`; tests read it to check the store sorts and limits.
    static func recentHistoryDescriptor(limit: Int, offset: Int = 0) -> FetchDescriptor<VisitRecord> {
        var descriptor = FetchDescriptor<VisitRecord>(sortBy: [SortDescriptor(\.lastVisited, order: .reverse)])
        descriptor.fetchLimit = limit
        descriptor.fetchOffset = offset
        return descriptor
    }

    /// The newest `limit` visits whose title or address contains `query`, ignoring case and
    /// diacritics. The data store filters in its newest-first order and stops at `limit`.
    public func historyMatches(_ query: String, limit: Int) -> [HistoryEntry] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return recentHistory(limit: limit) }
        return entries(Self.historyMatchesDescriptor(query, limit: limit))
    }

    /// The query behind `historyMatches` for a non-empty `query`; tests read it to check the store
    /// filters, sorts and limits.
    static func historyMatchesDescriptor(_ query: String, limit: Int) -> FetchDescriptor<VisitRecord> {
        var descriptor = FetchDescriptor<VisitRecord>(
            predicate: #Predicate {
                $0.title.localizedStandardContains(query) || $0.address.localizedStandardContains(query)
            },
            sortBy: [SortDescriptor(\.lastVisited, order: .reverse)])
        descriptor.fetchLimit = limit
        return descriptor
    }

    /// The most visited pages, one per host, for "Frequently Visited". Reads the most visited
    /// records in pages of 200 and stops after `scanLimit`, so a history of tens of thousands of
    /// pages on a few hosts makes a bounded number of models.
    public func topSites(limit: Int, scanLimit: Int = 2_000) -> [HistoryEntry] {
        var descriptor = Self.topSitesDescriptor()
        let page = Self.topSitesPage
        var seenHosts = Set<String>()
        var sites: [HistoryEntry] = []
        var offset = 0
        while sites.count < limit, offset < scanLimit {
            descriptor.fetchOffset = offset
            let batch = entries(descriptor)
            for entry in batch where sites.count < limit {
                if seenHosts.insert(entry.url.host ?? entry.url.absoluteString).inserted { sites.append(entry) }
            }
            guard batch.count == page else { break }
            offset += page
        }
        return sites
    }

    static let topSitesPage = 200

    /// One page of the query behind `topSites` (the caller moves `fetchOffset`); tests read it to
    /// check the store sorts and reads a bounded page at a time.
    static func topSitesDescriptor() -> FetchDescriptor<VisitRecord> {
        var descriptor = FetchDescriptor<VisitRecord>(sortBy: [
            SortDescriptor(\.visitCount, order: .reverse), SortDescriptor(\.lastVisited, order: .reverse),
        ])
        descriptor.fetchLimit = topSitesPage
        return descriptor
    }

    private func visit(key: String) -> VisitRecord? {
        var descriptor = FetchDescriptor<VisitRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func entries(_ descriptor: FetchDescriptor<VisitRecord>) -> [HistoryEntry] {
        ((try? context.fetch(descriptor)) ?? []).compactMap { record in
            URL(string: record.address).map {
                HistoryEntry(
                    id: VisitID.uuid(record.number), title: record.title, url: $0, lastVisited: record.lastVisited,
                    visitCount: record.visitCount)
            }
        }
    }

    // MARK: Video positions

    /// Where the video `key` (`PlaybackResume.key`) stopped last, or nil.
    public func playbackPosition(forKey key: String) -> Double? {
        resumeRecord(key: key)?.position
    }

    /// Remembers `position` for the video `key`, newest first, and drops the oldest positions past
    /// `PlaybackResume.maxEntries`. `page`, `title` and `duration`, when given, are what Continue
    /// Watching shows; nil keeps what the record has.
    public func setPlaybackPosition(
        _ position: Double, forKey key: String, page: URL? = nil, title: String? = nil, duration: Double? = nil,
        at date: Date = Date()
    ) {
        let record: ResumeRecord
        if let existing = resumeRecord(key: key) {
            record = existing
            record.position = position
            record.updated = date
        } else {
            record = ResumeRecord(key: key, position: position, updated: date)
            context.insert(record)
            let count = (try? context.fetchCount(FetchDescriptor<ResumeRecord>())) ?? 0
            if count > PlaybackResume.maxEntries {
                var oldest = FetchDescriptor<ResumeRecord>(sortBy: [SortDescriptor(\.updated)])
                oldest.fetchLimit = count - PlaybackResume.maxEntries
                for record in (try? context.fetch(oldest)) ?? [] { context.delete(record) }
            }
        }
        if let page { record.pageAddress = page.absoluteString }
        if let title, !title.isEmpty { record.title = title }
        if let duration, duration.isFinite, duration > 0 { record.duration = duration }
        saveOrReport("a video position")
    }

    /// The newest unfinished videos with a known page and length, for the start page's Continue
    /// Watching row: at most `limit`, one per page. Finished videos are not stored at all
    /// (`PlaybackResume.closing`).
    public func continueWatching(limit: Int) -> [WatchEntry] {
        var descriptor = FetchDescriptor<ResumeRecord>(
            predicate: #Predicate { $0.pageAddress != "" && $0.duration > 0 },
            sortBy: [SortDescriptor(\.updated, order: .reverse)])
        descriptor.fetchLimit = limit * 3
        var seenPages = Set<String>()
        var entries: [WatchEntry] = []
        for record in (try? context.fetch(descriptor)) ?? [] where entries.count < limit {
            guard let page = URL(string: record.pageAddress), seenPages.insert(page.normalizedForComparison).inserted
            else { continue }
            entries.append(
                WatchEntry(
                    key: record.key, page: page, title: record.title, position: record.position,
                    duration: record.duration, updated: record.updated))
        }
        return entries
    }

    /// Takes `page` off Continue Watching: every video position recorded on it goes, so another
    /// video of the same page does not take its place. The page comes back once a video on it is
    /// watched again.
    public func removeFromContinueWatching(page: URL) {
        let target = page.normalizedForComparison
        let withPage = FetchDescriptor<ResumeRecord>(predicate: #Predicate { $0.pageAddress != "" })
        let records = (try? context.fetch(withPage)) ?? []
        for record in records where URL(string: record.pageAddress)?.normalizedForComparison == target {
            context.delete(record)
        }
        saveOrReport("a page removed from Continue Watching")
    }

    public func removePlaybackPosition(forKey key: String) {
        try? context.delete(model: ResumeRecord.self, where: #Predicate { $0.key == key })
        saveOrReport("a removed video position")
    }

    public func playbackPositionCount() -> Int {
        (try? context.fetchCount(FetchDescriptor<ResumeRecord>())) ?? 0
    }

    private func resumeRecord(key: String) -> ResumeRecord? {
        var descriptor = FetchDescriptor<ResumeRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: Subtitle delays

    /// The subtitle delay chosen for the video `key` (`SubtitleDelay.key`), 0 when none was.
    public func subtitleDelay(forKey key: String) -> Double {
        subtitleDelayRecord(key: key)?.delay ?? 0
    }

    /// Remembers `delay` for the video `key`, newest first; 0 forgets it. Past
    /// `SubtitleDelay.maxEntries` the oldest delays go.
    public func setSubtitleDelay(_ delay: Double, forKey key: String, at date: Date = Date()) {
        let delay = SubtitleDelay.clamped(delay)
        if delay == 0 {
            try? context.delete(model: SubtitleDelayRecord.self, where: #Predicate { $0.key == key })
        } else if let record = subtitleDelayRecord(key: key) {
            record.delay = delay
            record.updated = date
        } else {
            context.insert(SubtitleDelayRecord(key: key, delay: delay, updated: date))
            let count = (try? context.fetchCount(FetchDescriptor<SubtitleDelayRecord>())) ?? 0
            if count > SubtitleDelay.maxEntries {
                var oldest = FetchDescriptor<SubtitleDelayRecord>(sortBy: [SortDescriptor(\.updated)])
                oldest.fetchLimit = count - SubtitleDelay.maxEntries
                for record in (try? context.fetch(oldest)) ?? [] { context.delete(record) }
            }
        }
        saveOrReport("a subtitle delay")
    }

    public func subtitleDelayCount() -> Int {
        (try? context.fetchCount(FetchDescriptor<SubtitleDelayRecord>())) ?? 0
    }

    private func subtitleDelayRecord(key: String) -> SubtitleDelayRecord? {
        var descriptor = FetchDescriptor<SubtitleDelayRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: Session

    /// The saved session, or nil when the store has none (a new or emptied store).
    public func session() -> SavedSession? {
        let records = (try? context.fetch(FetchDescriptor<TabRecord>(sortBy: [SortDescriptor(\.position)]))) ?? []
        guard !records.isEmpty else { return nil }
        return SavedSession(
            tabs: records.map { record in
                SavedSession.Tab(
                    id: record.id, url: record.address.flatMap(URL.init(string:)), title: record.title,
                    opened: record.opened,
                    history: record.historyState.map {
                        TabHistory(state: $0, webKit: record.historyWebKit, sessionStorage: record.sessionStorage)
                    },
                    tree: record.historyTree)
            },
            selected: records.first(where: \.isSelected)?.id)
    }

    /// Replaces the saved session with `session`, all of its tabs. Records of tabs that stay are
    /// updated in place, so a save after a page change writes one row.
    public func saveSession(_ session: SavedSession) {
        let records = (try? context.fetch(FetchDescriptor<TabRecord>())) ?? []
        var byID = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (position, tab) in session.tabs.enumerated() {
            let record = byID.removeValue(forKey: tab.id) ?? TabRecord(id: tab.id)
            if record.modelContext == nil { context.insert(record) }
            let address = tab.url?.absoluteString
            if record.address != address { record.address = address }
            if record.title != tab.title { record.title = tab.title }
            let opened = tab.opened ?? position
            if record.opened != opened { record.opened = opened }
            if record.position != position { record.position = position }
            let isSelected = tab.id == session.selected
            if record.isSelected != isSelected { record.isSelected = isSelected }
            let history = tab.history
            if record.historyState != history?.state { record.historyState = history?.state }
            if record.historyWebKit != history?.webKit ?? "" { record.historyWebKit = history?.webKit ?? "" }
            if record.sessionStorage != history?.sessionStorage { record.sessionStorage = history?.sessionStorage }
            if record.historyTree != tab.tree { record.historyTree = tab.tree }
        }
        for record in byID.values { context.delete(record) }
        saveOrReport("the tab session")
    }

    /// Forgets every tab's session storage (website data was cleared); Back and Forward stay.
    public func removeTabSessionStorage() {
        let records =
            (try? context.fetch(FetchDescriptor<TabRecord>(predicate: #Predicate { $0.sessionStorage != nil }))) ?? []
        for record in records { record.sessionStorage = nil }
        saveOrReport("cleared tab session storage")
    }

    // MARK: Script values

    /// Every value `owner` stored, key to JSON text.
    public func scriptValues(owner: String) -> [String: String] {
        let records =
            (try? context.fetch(FetchDescriptor<ScriptValueRecord>(predicate: #Predicate { $0.owner == owner }))) ?? []
        return Dictionary(records.map { ($0.key, $0.value) }, uniquingKeysWith: { _, last in last })
    }

    /// Stores `value` (JSON text) under `key` for `owner`, or refuses it when the owner's values
    /// would leave `ScriptStorageBudget`. Returns whether it was kept.
    @discardableResult
    public func setScriptValue(_ value: String, forKey key: String, owner: String) -> Bool {
        let records =
            (try? context.fetch(FetchDescriptor<ScriptValueRecord>(predicate: #Predicate { $0.owner == owner }))) ?? []
        let values = Dictionary(records.map { ($0.key, $0.value) }, uniquingKeysWith: { _, last in last })
        guard ScriptStorageBudget.allows(setting: key, to: value, in: values) else { return false }
        if let record = records.first(where: { $0.key == key }) {
            guard record.value != value else { return true }
            record.value = value
        } else {
            context.insert(ScriptValueRecord(owner: owner, key: key, value: value))
        }
        saveOrReport("a script value")
        return true
    }

    public func removeScriptValue(forKey key: String, owner: String) {
        try? context.delete(model: ScriptValueRecord.self, where: #Predicate { $0.owner == owner && $0.key == key })
        saveOrReport("a removed script value")
    }

    /// Removes every value of `owner` (a script or extension that was deleted).
    public func removeScriptValues(owner: String) {
        try? context.delete(model: ScriptValueRecord.self, where: #Predicate { $0.owner == owner })
        saveOrReport("removed script values")
    }

    /// The bytes `owner`'s values take, keys included.
    public func scriptValueBytes(owner: String) -> Int {
        scriptValues(owner: owner).reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }
    }
}
