//
//  BrowserStore.swift
//  BrowserStore
//
//  The data that grows with use (docs/storage.md, The churn suite and The add-on data suite):
//  history, the full tab session, where videos stopped, their subtitle delays and the subtitle
//  files sent from the phone, in the profile's churn suite; and what userscripts and extensions
//  store, in its add-on data suite. Each list is an array of plain structs in memory, and every
//  query is a filter or a sort over it: a TV browser keeps at most 5,000 pages of history.
//
//  - Each list is one `StoredList` blob under its own key, with a fixed share of its suite.
//  - A change bumps the list's generation and marks it dirty; two seconds after the last change,
//    and at once on `flush`, the rows are copied and written by the store's `StoreWriter`.
//  - A blob that is missing starts its list empty. One that is damaged or newer is kept as it is:
//    its list reads as empty for the run and is never written over (Clear History aside).
//

import BrowserCore
import Foundation
import Synchronization

@MainActor public final class BrowserStore {

    /// How `open` found the store; the app writes anything but `.opened` to its log.
    public enum Opening: Equatable, Sendable {
        /// Blobs were there and read.
        case opened
        /// There were none (first launch, a new profile); an empty store.
        case created
        /// Some blobs did not read (their keys and why); they are kept as they are and their lists
        /// are read-only for the run. The rest opened.
        case repaired([String])
    }

    /// The two suites a profile's store writes.
    public struct Suites: Sendable, Equatable {
        public let churn: String
        public let addOnData: String

        public init(churn: String, addOnData: String) {
            self.churn = churn
            self.addOnData = addOnData
        }
    }

    /// The add-on data suite's cap: every add-on's values together.
    public static let addOnDataCap = 400 * 1024
    /// History keeps at most this many pages; past it the lowest `lastVisitSequence` goes.
    public static let maxHistoryPages = 5_000

    /// What the open found. History is decoded in the background, so this waits for it.
    public var opening: Opening {
        finishHistory()
        if !skipped.isEmpty { return .repaired(skipped) }
        return foundBlobs ? .opened : .created
    }

    /// Called with a message when a write fails, is refused, or a list is trimmed; the app writes
    /// it to its diagnostics log.
    public var onError: (String) -> Void = { _ in }

    /// Seconds without a change before dirty lists are written.
    var quiet: TimeInterval = 2

    let churn: StoreWriter?
    let addOnData: StoreWriter?

    // The lists. History is in ascending `lastVisitSequence`; positions, delays and subtitle files
    // in the order they were last changed, oldest first.
    var visits: [VisitRow] = []
    var nextSequence = 1
    var tabRows: [TabRow] = []
    var positions: [PositionRow] = []
    var delays: [DelayRow] = []
    var subtitleRows: [SubtitleRow] = []
    /// Owner to key to JSON text, for the owners read so far.
    var addOnValues: [String: [String: String]] = [:]
    /// Owners' blobs not yet read (an owner is read at its first use).
    private var addOnBlobs: [String: Data] = [:]

    private var generations: [String: Int] = [:]
    private var dirtyChurn: Set<ChurnList> = []
    private var dirtyOwners: Set<String> = []
    /// Keys whose stored blob did not read, with why: kept as they are, never written this run.
    private(set) var readOnly: [String: String] = [:]
    private var flushItem: DispatchWorkItem?
    private(set) var loadLines: [String] = []
    private var skipped: [String] = []
    private var foundBlobs = false
    private var pendingHistory: (group: DispatchGroup, load: HistoryLoad)?
    private var historyHandlers: [() -> Void] = []

    private init(churn: StoreSuite?, addOnData: StoreSuite?) {
        self.churn = churn.map(StoreWriter.init)
        self.addOnData = addOnData.map(StoreWriter.init)
        if let churn { load(churn.domain()) }
        if let addOnData {
            addOnBlobs = addOnData.domain().compactMapValues { $0 as? Data }
            foundBlobs = foundBlobs || !addOnBlobs.isEmpty
        }
    }

    /// Opens the store kept in `suites`. Never fails: a blob that does not read is kept as it is
    /// and its list starts empty for the run (`Opening.repaired`).
    public static func open(suites: Suites) -> BrowserStore {
        // A store still open on the same suites (a profile left and opened again, a copy into it)
        // writes what it has first, so this one reads it.
        openStores[suites.churn]?.value?.flush()
        let store = BrowserStore(
            churn: StoreSuite(name: suites.churn, cap: ChurnList.cap),
            addOnData: StoreSuite(name: suites.addOnData, cap: addOnDataCap))
        openStores[suites.churn] = WeakStore(value: store)
        return store
    }

    private struct WeakStore { weak var value: BrowserStore? }
    private static var openStores: [String: WeakStore] = [:]
    private static var sharedStores: [String: WeakStore] = [:]

    /// The store kept in `suites`, the same instance for as long as one is in use: two stores on
    /// the same suites would each write their own lists.
    public static func shared(suites: Suites) -> BrowserStore {
        if let live = sharedStores[suites.churn]?.value { return live }
        let store = open(suites: suites)
        sharedStores[suites.churn] = WeakStore(value: store)
        return store
    }

    /// A store that keeps nothing (Guest, tests).
    public static func inMemory() -> BrowserStore { BrowserStore(churn: nil, addOnData: nil) }

    /// Drops every write the store on `churn` has not made yet, and every later one, and waits for
    /// the one in flight: before a profile's suites are deleted, so no write brings them back.
    public static func cancelWrites(churnSuite churn: String) {
        openStores[churn]?.value?.cancelWrites()
    }

    public func cancelWrites() {
        flushItem?.cancel()
        flushItem = nil
        dirtyChurn.removeAll()
        dirtyOwners.removeAll()
        churn?.cancel()
        addOnData?.cancel()
    }

    /// A line per list (rows, KB, decode time) and the rows dropped at load, for the log.
    public var loadReport: String {
        finishHistory()
        return loadLines.joined(separator: "; ")
    }

    /// Bytes the store's suites take, as the size guard projects them.
    public var storedBytes: Int { (churn?.suite.ledger.total ?? 0) + (addOnData?.suite.ledger.total ?? 0) }

    /// Each list's stored bytes, by its key.
    public var storedSizes: [String: Int] {
        var sizes: [String: Int] = [:]
        for list in ChurnList.allCases {
            if let bytes = churn?.suite.ledger.bytes(forKey: list.rawValue) { sizes[list.rawValue] = bytes }
        }
        if let ledger = addOnData?.suite.ledger {
            for owner in Set(addOnBlobs.keys).union(addOnValues.keys) {
                if let bytes = ledger.bytes(forKey: owner) { sizes[owner] = bytes }
            }
        }
        return sizes
    }

    // MARK: Loading

    private func load(_ domain: [String: Any]) {
        var historyBlob: Data?
        for list in ChurnList.allCases {
            guard let blob = domain[list.rawValue] as? Data else { continue }
            foundBlobs = true
            let start = ContinuousClock.now
            switch list {
            case .history:
                historyBlob = blob
                continue
            case .tabs: tabRows = read(blob, list, TabRow.self, merge: Self.mergedTabs)
            case .positions: positions = read(blob, list, PositionRow.self, merge: { Self.newestByKey($0, \.k) })
            case .delays: delays = read(blob, list, DelayRow.self, merge: { Self.newestByKey($0, \.k) })
            case .subtitles: subtitleRows = read(blob, list, SubtitleRow.self, merge: { Self.newestByKey($0, \.k) })
            }
            loadLines.append(Self.line(list.rawValue, rows: count(list), bytes: blob.count, since: start))
        }
        guard let historyBlob else { return }
        let load = HistoryLoad()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            load.run(historyBlob)
            group.leave()
        }
        pendingHistory = (group, load)
    }

    private func count(_ list: ChurnList) -> Int {
        switch list {
        case .history: visits.count
        case .tabs: tabRows.count
        case .positions: positions.count
        case .delays: delays.count
        case .subtitles: subtitleRows.count
        }
    }

    /// The rows of `list`'s blob, or none when it does not read (the list is then read-only).
    private func read<Row: Codable>(_ blob: Data, _ list: ChurnList, _: Row.Type, merge: ([Row]) -> [Row]) -> [Row] {
        switch Self.decode(blob, key: list.rawValue, as: Row.self) {
        case .success(let decoded):
            if decoded.dropped > 0 { loadLines.append("\(list.rawValue): \(decoded.dropped) rows did not read") }
            return merge(decoded.r)
        case .failure(let failure):
            markReadOnly(list.rawValue, failure)
            return []
        }
    }

    private func markReadOnly(_ key: String, _ failure: LoadFailure) {
        readOnly[key] = failure.description
        skipped.append("\(key) (\(failure.description))")
    }

    /// Why a stored list did not read.
    enum LoadFailure: Error, Sendable, CustomStringConvertible {
        case blob(CompactBlob.Failure)
        case rows
        case newerList(Int)

        var description: String {
            switch self {
            case .blob(let failure):
                failure.mayBeNewer ? "written by a newer build (\(failure))" : "damaged (\(failure))"
            case .newerList(let version): "written by a newer build (list version \(version))"
            case .rows: "damaged (its rows do not read)"
            }
        }
    }

    nonisolated static func decode<Row: Codable>(_ blob: Data, key: String, as _: Row.Type) -> Result<
        StoredList<Row>, LoadFailure
    > {
        let payload: Data
        do throws(CompactBlob.Failure) {
            payload = try CompactBlob.decode(blob, key: key)
        } catch {
            return .failure(.blob(error))
        }
        switch StoredList<Row>.read(payload, version: ChurnList.version) {
        case .success(let list): return .success(list)
        case .failure(.damaged): return .failure(.rows)
        case .failure(.newer(let version)): return .failure(.newerList(version))
        }
    }

    /// History's decode, run off the main actor.
    private final class HistoryLoad: Sendable {
        private let result = Mutex<(Result<StoredList<VisitRow>, LoadFailure>, bytes: Int, ms: Double)?>(nil)

        func run(_ blob: Data) {
            let start = ContinuousClock.now
            let decoded = BrowserStore.decode(blob, key: ChurnList.history.rawValue, as: VisitRow.self)
            let ms = BrowserStore.milliseconds(since: start)
            result.withLock { $0 = (decoded, blob.count, ms) }
        }

        func take() -> (Result<StoredList<VisitRow>, LoadFailure>, bytes: Int, ms: Double)? {
            result.withLock { $0 }
        }
    }

    /// Waits for the history load if it still runs, and takes its rows.
    func finishHistory() {
        guard let pending = pendingHistory else { return }
        pendingHistory = nil
        pending.group.wait()
        guard let (result, bytes, ms) = pending.load.take() else { return }
        switch result {
        case .success(let list):
            visits = Self.mergedVisits(list.r)
            nextSequence = (visits.last?.s ?? 0) + 1
            if list.dropped > 0 { loadLines.append("history: \(list.dropped) rows did not read") }
        case .failure(let failure):
            markReadOnly(ChurnList.history.rawValue, failure)
        }
        loadLines.append("history \(visits.count) rows, \((bytes + 1023) / 1024) KB, " + String(format: "%.1f ms", ms))
    }

    /// Whether history has finished loading; until then a history query waits for it.
    public var isHistoryLoaded: Bool { pendingHistory == nil }

    /// Runs `body` once history has loaded: at once if it has, else when its decode finishes,
    /// without blocking. The start page fetches Frequently Visited again then.
    public func whenHistoryLoaded(_ body: @escaping () -> Void) {
        guard let pending = pendingHistory else { return body() }
        historyHandlers.append(body)
        guard historyHandlers.count == 1 else { return }
        pending.group.notify(queue: .main) {
            Task { @MainActor [weak self] in self?.historyDecoded() }
        }
    }

    private func historyDecoded() {
        finishHistory()
        let handlers = historyHandlers
        historyHandlers.removeAll()
        for handler in handlers { handler() }
    }

    // MARK: Merging duplicates at load

    /// One row per page: of two rows with one key, the visits add up and the later visit wins.
    static func mergedVisits(_ rows: [VisitRow]) -> [VisitRow] {
        var byKey: [String: Int] = [:]
        var merged: [VisitRow] = []
        merged.reserveCapacity(rows.count)
        for row in rows {
            guard let index = byKey[row.key] else {
                byKey[row.key] = merged.count
                merged.append(row)
                continue
            }
            var kept = merged[index].s >= row.s ? merged[index] : row
            kept.c = merged[index].c + row.c
            kept.d = max(merged[index].d, row.d)
            merged[index] = kept
        }
        return merged.sorted { $0.s < $1.s }
    }

    /// One row per tab id, the first.
    static func mergedTabs(_ rows: [TabRow]) -> [TabRow] {
        var seen = Set<UUID>()
        return rows.filter { seen.insert($0.i).inserted }
    }

    /// One row per key, the last one in the list (the newest).
    static func newestByKey<Row>(_ rows: [Row], _ key: KeyPath<Row, String>) -> [Row] {
        var last: [String: Int] = [:]
        for (index, row) in rows.enumerated() { last[row[keyPath: key]] = index }
        return rows.enumerated().filter { last[$0.element[keyPath: key]] == $0.offset }.map(\.element)
    }

    // MARK: Writing

    /// A list changed: bump its generation and write it after the quiet time. A read-only list
    /// changes in memory only.
    func changed(_ list: ChurnList) {
        guard churn != nil, readOnly[list.rawValue] == nil else { return }
        generations[list.rawValue, default: 0] += 1
        dirtyChurn.insert(list)
        schedule()
    }

    func changedOwner(_ owner: String) {
        guard addOnData != nil, readOnly[owner] == nil else { return }
        generations[owner, default: 0] += 1
        dirtyOwners.insert(owner)
        schedule()
    }

    private func schedule(after delay: TimeInterval? = nil) {
        flushItem?.cancel()
        // Held strongly: a store let go with changes still waiting writes them first.
        let item = DispatchWorkItem { self.writeDirty(wait: false) }
        flushItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + (delay ?? quiet), execute: item)
    }

    /// Writes every change now and returns once it is in UserDefaults, each list within its
    /// share: when the app goes to the background, before a profile closes, and in tests before
    /// reopening.
    public func flush() {
        // A list past its share is trimmed and written again; one round of trimming is nearly
        // always enough.
        for _ in 0..<4 where hasUnwrittenChanges { writeDirty(wait: true) }
        churn?.wait()
        addOnData?.wait()
    }

    var hasUnwrittenChanges: Bool { !dirtyChurn.isEmpty || !dirtyOwners.isEmpty }

    private func writeDirty(wait: Bool) {
        flushItem?.cancel()
        flushItem = nil
        var jobs: [(StoreWriter, StoreWriter.Job)] = []
        if let churn {
            for list in dirtyChurn { jobs.append((churn, job(for: list))) }
        }
        if let addOnData {
            for owner in dirtyOwners { jobs.append((addOnData, job(forOwner: owner))) }
        }
        dirtyChurn.removeAll()
        dirtyOwners.removeAll()
        for (writer, job) in jobs {
            if wait {
                handle(job.key, writer.runNow(job))
            } else {
                writer.submit(job) { key, _, outcome in
                    Task { @MainActor [weak self] in self?.handle(key, outcome) }
                }
            }
        }
    }

    private func handle(_ key: String, _ outcome: StoreWriter.Outcome) {
        switch outcome {
        case .written, .removed, .skipped:
            break
        case .overShare(let bytes):
            guard let list = ChurnList(rawValue: key) else { return }
            trim(list, storedBytes: bytes)
        case .refused(let bytes):
            onError("Store: the \(key) blob (\(bytes / 1024) KB) was refused; its suite would pass its cap")
        case .failed(let error):
            onError("Store could not encode \(key): \(error)")
        }
    }

    /// `list` would take `storedBytes`, past its share: its oldest rows go, about as many as the
    /// excess needs and a tenth more, and it is written again.
    private func trim(_ list: ChurnList, storedBytes: Int) {
        let excess = storedBytes - list.share
        let count: Int
        switch list {
        case .history:
            count = Self.share(of: visits.count, excess: excess, bytes: storedBytes)
            visits.removeFirst(count)
        case .positions:
            count = Self.share(of: positions.count, excess: excess, bytes: storedBytes)
            positions.removeFirst(count)
        case .delays:
            count = Self.share(of: delays.count, excess: excess, bytes: storedBytes)
            delays.removeFirst(count)
        case .tabs, .subtitles:
            // Their encoders leave out what does not fit; they are never past their share.
            return
        }
        onError("Store: \(list.rawValue) past its \(list.share / 1024) KB share; removed its \(count) oldest rows")
        changed(list)
        schedule(after: 0)
    }

    /// How many of `count` rows to remove for `excess` of their `bytes`, a tenth more for the
    /// compression's slack, at least one.
    static func share(of count: Int, excess: Int, bytes: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(count, max(1, Int((Double(excess) / Double(bytes) * Double(count) * 1.1).rounded(.up))))
    }

    private func job(for list: ChurnList) -> StoreWriter.Job {
        let key = list.rawValue
        let generation = generations[key, default: 0]
        let share = list.share
        switch list {
        case .history: return Self.rowsJob(key, generation, share, visits)
        case .positions: return Self.rowsJob(key, generation, share, positions)
        case .delays: return Self.rowsJob(key, generation, share, delays)
        case .tabs:
            let rows = tabRows
            return StoreWriter.Job(key: key, generation: generation) { .blob(try Self.sessionBlob(rows, share: share)) }
        case .subtitles:
            let rows = subtitleRows
            return StoreWriter.Job(key: key, generation: generation) {
                .blob(try Self.subtitlesBlob(rows, share: share))
            }
        }
    }

    /// A job that writes `rows` whole, or reports them past `share`.
    nonisolated static func rowsJob<Row: Codable & Sendable>(
        _ key: String, _ generation: Int, _ share: Int, _ rows: [Row]
    ) -> StoreWriter.Job {
        StoreWriter.Job(key: key, generation: generation) {
            guard !rows.isEmpty else { return .blob(nil) }
            let blob = CompactBlob.encode(try StoredList.json(rows, version: ChurnList.version), codec: .lzma, key: key)
            return blob.count > share ? .overShare(bytes: blob.count) : .blob(blob)
        }
    }

    /// The tab session within `share`: past it, the Back and Forward lists, session storage and
    /// trees of the tabs opened longest ago (the selected one last) are left out of what is
    /// written, then those tabs themselves, the selected one never.
    nonisolated static func sessionBlob(_ rows: [TabRow], share: Int) throws -> Data? {
        guard !rows.isEmpty else { return nil }
        let key = ChurnList.tabs.rawValue
        func rank(_ index: Int) -> (Int, Int) { ((rows[index].s ?? false) ? 1 : 0, rows[index].o) }
        let order = rows.indices.sorted { rank($0) < rank($1) }
        var written = rows
        var bare = 0
        var dropped = Set<Int>()
        while true {
            let kept = written.indices.filter { !dropped.contains($0) }.map { written[$0] }
            let blob = CompactBlob.encode(try StoredList.json(kept, version: ChurnList.version), codec: .lzma, key: key)
            guard blob.count > share else { return blob }
            let step = max(1, Int(Double(blob.count - share) / Double(blob.count) * Double(rows.count) * 1.2))
            if order[bare...].contains(where: { written[$0].hasHistory }) {
                for _ in 0..<step where bare < order.count {
                    written[order[bare]] = written[order[bare]].withoutHistory
                    bare += 1
                }
            } else {
                let droppable = order.filter { !(rows[$0].s ?? false) && !dropped.contains($0) }
                guard !droppable.isEmpty else { return blob }
                for index in droppable.prefix(step) { dropped.insert(index) }
            }
        }
    }

    /// The newest subtitle files that fit `share`, the newest always. Each file is measured alone
    /// once, newest first, so a long list is not compressed again for every file left out.
    nonisolated static func subtitlesBlob(_ rows: [SubtitleRow], share: Int) throws -> Data? {
        let key = ChurnList.subtitles.rawValue
        func blob(_ kept: [SubtitleRow]) throws -> Data {
            CompactBlob.encode(try StoredList.json(kept, version: ChurnList.version), codec: .lzma, key: key)
        }
        guard !rows.isEmpty else { return nil }
        let whole = try blob(rows)
        guard whole.count > share, rows.count > 1 else { return whole }
        var count = 0
        var total = 0
        for row in rows.reversed() {
            total += try blob([row]).count
            guard count == 0 || total <= share else { break }
            count += 1
        }
        // Files compress better together than alone: take one more while that still fits.
        var kept = try blob(Array(rows.suffix(count)))
        while count < rows.count, kept.count <= share {
            let more = try blob(Array(rows.suffix(count + 1)))
            guard more.count <= share else { break }
            kept = more
            count += 1
        }
        while count > 1, kept.count > share {
            count -= 1
            kept = try blob(Array(rows.suffix(count)))
        }
        return kept
    }

    private func job(forOwner owner: String) -> StoreWriter.Job {
        let rows = (addOnValues[owner] ?? [:]).sorted { $0.key < $1.key }.map { AddOnValueRow(k: $0.key, v: $0.value) }
        return StoreWriter.Job(key: owner, generation: generations[owner, default: 0]) {
            guard !rows.isEmpty else { return .blob(nil) }
            let json = try StoredList.json(rows, version: ChurnList.version)
            return .blob(CompactBlob.encode(json, codec: .lzma, key: owner))
        }
    }

    nonisolated static func milliseconds(since start: ContinuousClock.Instant) -> Double {
        let elapsed = ContinuousClock.now - start
        return Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
    }

    private static func line(_ name: String, rows: Int, bytes: Int, since start: ContinuousClock.Instant) -> String {
        "\(name) \(rows) rows, \((bytes + 1023) / 1024) KB, " + String(format: "%.1f ms", milliseconds(since: start))
    }

    // MARK: History

    /// Counts a visit to `url`; one row per page however often it is visited, and the page becomes
    /// the newest whatever the clock says.
    public func recordVisit(title: String, url: URL, at date: Date = Date()) {
        finishHistory()
        let key = url.normalizedForComparison
        var row: VisitRow
        if let index = visits.lastIndex(where: { $0.key == key }) {
            row = visits.remove(at: index)
            row.u = url.absoluteString
            if !title.isEmpty { row.t = title }
            row.d = StoredTime.seconds(date)
            row.c += 1
            row.s = nextSequence
            row.refresh()
        } else {
            row = VisitRow(
                address: url.absoluteString, title: title, seconds: StoredTime.seconds(date), count: 1,
                sequence: nextSequence)
        }
        nextSequence += 1
        visits.append(row)
        if visits.count > Self.maxHistoryPages { visits.removeFirst(visits.count - Self.maxHistoryPages) }
        changed(.history)
    }

    /// Sets the title of the page `url`, when there is one and the title differs. Returns true when
    /// it changed. A page whose title arrives after its load finished gets it here (`HistoryTitle`
    /// in BrowserCore decides when).
    @discardableResult
    public func updateTitle(_ title: String, for url: URL) -> Bool {
        finishHistory()
        let key = url.normalizedForComparison
        guard !title.isEmpty, let index = visits.lastIndex(where: { $0.key == key }), visits[index].t != title else {
            return false
        }
        visits[index].t = title
        visits[index].refresh()
        changed(.history)
        return true
    }

    public func removeVisit(id: UUID) {
        finishHistory()
        guard let index = visits.firstIndex(where: { $0.id == id }) else { return }
        visits.remove(at: index)
        changed(.history)
    }

    /// Clears every visit, every video position, every subtitle delay and every subtitle file from
    /// the phone: where a video stopped, that its subtitles were moved, or which film a subtitle
    /// file is for, tells what was watched. Asked for by the user, it also removes a blob of these
    /// that did not read.
    public func clearHistory() {
        finishHistory()
        visits.removeAll()
        positions.removeAll()
        delays.removeAll()
        subtitleRows.removeAll()
        for list in [ChurnList.history, .positions, .delays, .subtitles] {
            readOnly[list.rawValue] = nil
            changed(list)
        }
    }

    public func historyCount() -> Int {
        finishHistory()
        return visits.count
    }

    /// The newest `limit` pages, from `offset`.
    public func recentHistory(limit: Int, offset: Int = 0) -> [HistoryEntry] {
        finishHistory()
        return visits.reversed().dropFirst(offset).prefix(limit).compactMap(\.entry)
    }

    /// The newest `limit` pages whose title or address contains `query`, ignoring case and
    /// diacritics, after the first `offset` that match.
    public func historyMatches(_ query: String, limit: Int, offset: Int = 0) -> [HistoryEntry] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return recentHistory(limit: limit, offset: offset) }
        finishHistory()
        let folded = VisitRow.fold(query)
        var skipped = 0
        var entries: [HistoryEntry] = []
        for row in visits.reversed() where row.folded.contains(folded) {
            if skipped < offset {
                skipped += 1
                continue
            }
            guard let entry = row.entry else { continue }
            entries.append(entry)
            if entries.count >= limit { break }
        }
        return entries
    }

    /// The most visited pages, one per host, for "Frequently Visited": of the `scanLimit` most
    /// visited, newest first among equals.
    public func topSites(limit: Int, scanLimit: Int = 2_000) -> [HistoryEntry] {
        finishHistory()
        let ranked = visits.indices.sorted { (visits[$0].c, visits[$0].s) > (visits[$1].c, visits[$1].s) }
        var seenHosts = Set<String>()
        var sites: [HistoryEntry] = []
        for index in ranked.prefix(scanLimit) where sites.count < limit {
            guard let entry = visits[index].entry else { continue }
            if seenHosts.insert(entry.url.host ?? entry.url.absoluteString).inserted { sites.append(entry) }
        }
        return sites
    }

    // MARK: Video positions

    /// Where the video `key` (`PlaybackResume.key`) stopped last, or nil.
    public func playbackPosition(forKey key: String) -> Double? {
        positions.last { $0.k == key }?.p
    }

    /// Remembers `position` for the video `key` as the newest, and drops the oldest positions past
    /// `PlaybackResume.maxEntries`. `page`, `title` and `duration`, when given, are what Continue
    /// Watching shows; nil keeps what the row has.
    public func setPlaybackPosition(
        _ position: Double, forKey key: String, page: URL? = nil, title: String? = nil, duration: Double? = nil,
        at date: Date = Date()
    ) {
        var row =
            positions.firstIndex { $0.k == key }.map { positions.remove(at: $0) }
            ?? PositionRow(key: key, position: position, seconds: StoredTime.seconds(date))
        row.p = position
        row.u = StoredTime.seconds(date)
        if let page { row.a = page.absoluteString }
        if let title, !title.isEmpty { row.t = title }
        if let duration, duration.isFinite, duration > 0 { row.d = duration }
        positions.append(row)
        if positions.count > PlaybackResume.maxEntries {
            positions.removeFirst(positions.count - PlaybackResume.maxEntries)
        }
        changed(.positions)
    }

    /// The newest unfinished videos with a known page and length, for the start page's Continue
    /// Watching row: at most `limit`, one per page. Finished videos are not stored at all
    /// (`PlaybackResume.closing`).
    public func continueWatching(limit: Int) -> [WatchEntry] {
        var seenPages = Set<String>()
        var entries: [WatchEntry] = []
        for row in positions.reversed() where entries.count < limit && !row.a.isEmpty && row.d > 0 {
            guard let page = URL(string: row.a), seenPages.insert(page.normalizedForComparison).inserted else {
                continue
            }
            entries.append(
                WatchEntry(
                    key: row.k, page: page, title: row.t, position: row.p, duration: row.d,
                    updated: StoredTime.date(row.u)))
        }
        return entries
    }

    /// Takes `page` off Continue Watching: every video position recorded on it goes, so another
    /// video of the same page does not take its place. The page comes back once a video on it is
    /// watched again.
    public func removeFromContinueWatching(page: URL) {
        let target = page.normalizedForComparison
        let before = positions.count
        positions.removeAll { !$0.a.isEmpty && URL(string: $0.a)?.normalizedForComparison == target }
        if positions.count != before { changed(.positions) }
    }

    public func removePlaybackPosition(forKey key: String) {
        let before = positions.count
        positions.removeAll { $0.k == key }
        if positions.count != before { changed(.positions) }
    }

    public func playbackPositionCount() -> Int { positions.count }

    // MARK: Subtitle delays

    /// The subtitle delay chosen for the video `key` (`SubtitleDelay.key`), 0 when none was.
    public func subtitleDelay(forKey key: String) -> Double {
        delays.last { $0.k == key }?.d ?? 0
    }

    /// Remembers `delay` for the video `key` as the newest; 0 forgets it. Past
    /// `SubtitleDelay.maxEntries` the oldest delays go.
    public func setSubtitleDelay(_ delay: Double, forKey key: String, at date: Date = Date()) {
        let delay = SubtitleDelay.clamped(delay)
        let before = delays
        delays.removeAll { $0.k == key }
        if delay != 0 {
            delays.append(DelayRow(k: key, d: delay, u: StoredTime.seconds(date)))
            if delays.count > SubtitleDelay.maxEntries { delays.removeFirst(delays.count - SubtitleDelay.maxEntries) }
        }
        if delays != before { changed(.delays) }
    }

    public func subtitleDelayCount() -> Int { delays.count }

    // MARK: Session

    /// The saved session, or nil when the store has none (a new or emptied store).
    public func session() -> SavedSession? {
        guard !tabRows.isEmpty else { return nil }
        return SavedSession(
            tabs: tabRows.map { row in
                SavedSession.Tab(
                    id: row.i, url: row.u.flatMap(URL.init(string:)), title: row.t, opened: row.o,
                    history: row.h.map { TabHistory(state: $0, webKit: row.w ?? "", sessionStorage: row.x) },
                    tree: row.r)
            },
            selected: tabRows.first { $0.s == true }?.i)
    }

    /// Replaces the saved session with `session`, all of its tabs.
    public func saveSession(_ session: SavedSession) {
        let rows = session.tabs.enumerated().map { position, tab in
            let webKit = tab.history?.webKit ?? ""
            return TabRow(
                i: tab.id, u: tab.url?.absoluteString, t: tab.title, o: tab.opened ?? position,
                s: tab.id == session.selected ? true : nil, w: webKit.isEmpty ? nil : webKit,
                h: tab.history?.state, x: tab.history?.sessionStorage, r: tab.tree)
        }
        guard rows != tabRows else { return }
        tabRows = rows
        changed(.tabs)
    }

    /// Forgets every tab's session storage (website data was cleared); Back and Forward stay.
    public func removeTabSessionStorage() {
        guard tabRows.contains(where: { $0.x != nil }) else { return }
        for index in tabRows.indices { tabRows[index].x = nil }
        changed(.tabs)
    }

    // MARK: Add-on values

    /// The values `owner` stored, reading its blob at the first use. A blob that does not read
    /// leaves the owner empty for the run, its blob kept and never written over.
    private func values(of owner: String) -> [String: String] {
        if let values = addOnValues[owner] { return values }
        var values: [String: String] = [:]
        if let blob = addOnBlobs.removeValue(forKey: owner) {
            switch Self.decode(blob, key: owner, as: AddOnValueRow.self) {
            case .success(let list):
                for row in list.r { values[row.k] = row.v }
                if list.dropped > 0 { onError("Store: \(list.dropped) stored values of \(owner) did not read") }
            case .failure(let failure):
                readOnly[owner] = failure.description
                onError(
                    "Store: the values of \(owner) are \(failure.description); kept as they are, read-only this run")
            }
        }
        addOnValues[owner] = values
        return values
    }

    /// Every value `owner` stored, key to JSON text.
    public func scriptValues(owner: String) -> [String: String] { values(of: owner) }

    /// Stores `value` (JSON text) under `key` for `owner`, or refuses it when the owner's values
    /// would leave `ScriptStorageBudget` or every owner's together the suite's cap. Returns whether
    /// it was kept; a refused value changes nothing.
    @discardableResult
    public func setScriptValue(_ value: String, forKey key: String, owner: String) -> Bool {
        var current = values(of: owner)
        guard ScriptStorageBudget.allows(setting: key, to: value, in: current) else { return false }
        guard current[key] != value else { return true }
        current[key] = value
        guard addOnBytesFit(owner: owner, values: current) else { return false }
        addOnValues[owner] = current
        changedOwner(owner)
        return true
    }

    /// Whether every owner's values fit the add-on data suite with `values` for `owner`: `owner`
    /// counted as its rows' JSON plus a blob's header (LZMA never makes them larger), each other
    /// owner as it is stored, or as its JSON while its blob waits to be written.
    private func addOnBytesFit(owner: String, values: [String: String]) -> Bool {
        guard let ledger = addOnData?.suite.ledger else { return true }
        var total = SuiteSize.perFile + Self.upperBound(owner: owner, values)
        for other in Set(addOnValues.keys).union(addOnBlobs.keys) where other != owner {
            if dirtyOwners.contains(other), let pending = addOnValues[other] {
                total += Self.upperBound(owner: other, pending)
            } else {
                total += ledger.bytes(forKey: other) ?? 0
            }
        }
        return total <= ledger.cap
    }

    /// The most `values` can take as `owner`'s stored blob: the exact length of their JSON, a
    /// blob's header, and the suite's bytes per key.
    static func upperBound(owner: String, _ values: [String: String]) -> Int {
        guard !values.isEmpty else { return 0 }
        // `{"r":[`, `],"v":1}`, and per row `{"k":<key>,"v":<value>}` and a comma.
        let json = values.reduce(16) { $0 + 12 + jsonStringBytes($1.key) + jsonStringBytes($1.value) }
        return SuiteSize.entry(key: owner, dataBytes: json + CompactBlob.headerBytes)
    }

    /// The bytes `text` takes as a JSON string: its quotes, and each character escaped as
    /// `JSONEncoder` escapes it (slashes left as they are).
    static func jsonStringBytes(_ text: String) -> Int {
        text.utf8.reduce(2) { total, byte in
            switch byte {
            case 0x22, 0x5C, 0x08, 0x0C, 0x0A, 0x0D, 0x09: total + 2
            case 0x00..<0x20: total + 6
            default: total + 1
            }
        }
    }

    public func removeScriptValue(forKey key: String, owner: String) {
        var current = values(of: owner)
        guard current.removeValue(forKey: key) != nil else { return }
        addOnValues[owner] = current
        changedOwner(owner)
    }

    /// Removes every value of `owner` (a script or extension that was deleted), a blob of them
    /// that did not read included.
    public func removeScriptValues(owner: String) {
        let wasReadOnly = readOnly[owner] != nil
        guard !values(of: owner).isEmpty || wasReadOnly else { return }
        addOnValues[owner] = [:]
        readOnly[owner] = nil
        changedOwner(owner)
    }

    /// The bytes `owner`'s values take, keys included.
    public func scriptValueBytes(owner: String) -> Int {
        values(of: owner).reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }
    }
}
