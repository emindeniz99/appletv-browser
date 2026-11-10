//
//  BrowserStore.swift
//  BrowserStore
//
//  The data the user can afford to lose: full history, the full tab session, where videos
//  stopped, their subtitle delays and the subtitle files sent from the phone. It lives in a
//  SwiftData store in Library/Caches, which tvOS may empty at a reboot or under storage
//  pressure; what must survive stays in UserDefaults (DefaultsBudget in BrowserCore). Every
//  call runs on the main actor with the main context: each one is a small indexed query or a
//  write of at most one session, so nothing here needs a background actor.
//

import BrowserCore
import Foundation
import SwiftData

@MainActor public final class BrowserStore {

    /// How `open(at:)` got its store; the app writes anything but `.opened` to its diagnostics log.
    public enum Opening: Equatable, Sendable {
        /// The file was there and opened.
        case opened
        /// There was no file (first launch, or tvOS emptied Caches); a new empty store.
        case created
        /// The file did not open (the error); it was deleted and a new empty store made.
        case recreated(String)
        /// Not even a new file opened (the error); this run keeps its data in memory only.
        case inMemory(String)
    }

    public let opening: Opening
    /// Called with a message when a save fails; the app writes it to its diagnostics log.
    public var onError: (String) -> Void = { _ in }

    let context: ModelContext
    private let container: ModelContainer

    private static let schema = Schema([
        VisitRecord.self, TabRecord.self, ResumeRecord.self, SubtitleDelayRecord.self, SubtitleFileRecord.self,
        ScriptValueRecord.self,
    ])

    private init(container: ModelContainer, opening: Opening) {
        self.container = container
        self.opening = opening
        context = container.mainContext
        context.autosaveEnabled = false
    }

    /// Opens the store at `url`, creating its folder. A store that is missing is created empty; one
    /// that does not open (a corrupt file, a schema from a newer build) is deleted and created
    /// empty, since everything in it may be lost. Never throws: the app must start.
    public static func open(at url: URL) -> BrowserStore {
        let files = FileManager.default
        let existed = files.fileExists(atPath: url.path)
        let firstError: String
        do {
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            return BrowserStore(container: try container(at: url), opening: existed ? .opened : .created)
        } catch {
            firstError = String(describing: error)
        }
        for suffix in ["", "-wal", "-shm"] {
            try? files.removeItem(atPath: url.path + suffix)
        }
        do {
            return BrowserStore(container: try container(at: url), opening: .recreated(firstError))
        } catch {
            return inMemory(opening: .inMemory(String(describing: error)))
        }
    }

    /// A store that keeps nothing on disk.
    public static func inMemory(opening: Opening = .created) -> BrowserStore {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        // The schema is fixed and an in-memory store has no file to fail on.
        let container = try! ModelContainer(for: schema, configurations: configuration)
        return BrowserStore(container: container, opening: opening)
    }

    private static func container(at url: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: configuration)
        // SwiftData opens the file lazily; a fetch makes a corrupt file fail here, not later.
        _ = try container.mainContext.fetchCount(FetchDescriptor<TabRecord>())
        return container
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
                    id: UUID(), key: key, address: url.absoluteString, title: title, lastVisited: date,
                    visitCount: 1))
        }
        saveOrReport("a visit")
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
        try? context.delete(model: VisitRecord.self, where: #Predicate { $0.id == id })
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
    /// diacritics. The database filters and stops at `limit`; nothing else is loaded.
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
    /// pages on a few hosts costs a bounded read.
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
                    id: record.id, title: record.title, url: $0, lastVisited: record.lastVisited,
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
