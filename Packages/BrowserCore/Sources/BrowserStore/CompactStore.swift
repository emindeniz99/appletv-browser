//
//  CompactStore.swift
//  BrowserStore
//
//  A custom SwiftData data store (WWDC24, "Create a custom data store with SwiftData") that keeps
//  the store's models as compressed columns in UserDefaults (`StoreShelf`), which tvOS keeps,
//  instead of a SQLite file in Caches, which tvOS may empty. `BrowserStore` keeps its
//  `ModelContext`, `FetchDescriptor` and `#Predicate` queries.
//
//  - Everything loads into memory once, when the store opens: each blob is decoded off the main
//    actor, all in parallel; history, the largest, goes on in the background and a query that
//    needs it first waits for it (`CompactBackend.table(for:)`). Reads come from memory.
//  - A fetch filters, sorts, offsets and limits in `Table` and builds snapshots only for what it
//    returns.
//  - A save marks the blobs it touched dirty; they are written after `quiet` seconds without
//    another change, and at once when the app goes to the background (`flush`). Encoding and
//    compressing run on a serial queue, so writes land in order.
//  - A damaged blob is skipped, logged and rewritten from memory at the next change; it never
//    stops the store from opening.
//

import BrowserCore
import Foundation
import SwiftData

final class CompactConfiguration: DataStoreConfiguration, @unchecked Sendable {
    typealias Store = CompactDataStore

    let name: String
    var schema: Schema?
    let backend: CompactBackend

    init(name: String, schema: Schema, backend: CompactBackend) {
        self.name = name
        self.schema = schema
        self.backend = backend
    }

    static func == (first: CompactConfiguration, second: CompactConfiguration) -> Bool { first.name == second.name }
    func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

final class CompactDataStore: DataStore, DataStoreBatching {
    typealias Configuration = CompactConfiguration
    typealias Snapshot = DefaultSnapshot

    let configuration: CompactConfiguration
    let identifier: String
    let schema: Schema
    private let backend: CompactBackend
    /// Identifiers made for rows, both ways; a row's key lasts the run, so these do too.
    private var identifiers: [String: [Int: PersistentIdentifier]] = [:]
    private var keys: [PersistentIdentifier: Int] = [:]

    init(_ configuration: CompactConfiguration, migrationPlan: (any SchemaMigrationPlan.Type)?) throws {
        self.configuration = configuration
        identifier = configuration.name
        schema = configuration.schema ?? Schema()
        backend = configuration.backend
    }

    func fetch<T: PersistentModel>(_ request: DataStoreFetchRequest<T>) throws -> DataStoreFetchResult<
        T, DefaultSnapshot
    > {
        let table = backend.table(for: Schema.entityName(for: T.self))
        let rows = try matchingRows(table, request.descriptor, limited: true)
        return DataStoreFetchResult(
            descriptor: request.descriptor, fetchedSnapshots: try rows.map { try snapshot(table, row: $0) })
    }

    func fetchCount<T: PersistentModel>(_ request: DataStoreFetchRequest<T>) throws -> Int {
        let table = backend.table(for: Schema.entityName(for: T.self))
        if request.descriptor.predicate == nil, request.descriptor.fetchLimit == nil,
            (request.descriptor.fetchOffset ?? 0) == 0
        {
            return table.count
        }
        return try matchingRows(table, request.descriptor, limited: true).count
    }

    func fetchIdentifiers<T: PersistentModel>(_ request: DataStoreFetchRequest<T>) throws -> [PersistentIdentifier] {
        let table = backend.table(for: Schema.entityName(for: T.self))
        return try matchingRows(table, request.descriptor, limited: true).map {
            try identifier(table, key: table.keys[$0])
        }
    }

    func save(_ request: DataStoreSaveChangesRequest<DefaultSnapshot>) throws -> DataStoreSaveChangesResult<
        DefaultSnapshot
    > {
        var remapped: [PersistentIdentifier: PersistentIdentifier] = [:]
        for snapshot in request.inserted {
            let table = backend.table(for: snapshot.persistentIdentifier.entityName)
            let values = try Self.values(of: snapshot)
            let key = table.insert(values)
            remapped[snapshot.persistentIdentifier] = try identifier(table, key: key)
            backend.changed(table, values)
        }
        for snapshot in request.updated {
            let table = backend.table(for: snapshot.persistentIdentifier.entityName)
            guard let key = keys[snapshot.persistentIdentifier], let row = table.rowOfKey[key] else { continue }
            let values = try Self.values(of: snapshot)
            backend.changed(table, table.values(at: row))
            table.update(key: key, values)
            backend.changed(table, values)
        }
        for snapshot in request.deleted {
            let table = backend.table(for: snapshot.persistentIdentifier.entityName)
            guard let key = keys[snapshot.persistentIdentifier], let row = table.rowOfKey[key] else { continue }
            backend.changed(table, table.values(at: row))
            table.delete(key: key)
        }
        return DataStoreSaveChangesResult(for: identifier, remappedIdentifiers: remapped)
    }

    func delete<T: PersistentModel>(_ request: DataStoreBatchDeleteRequest<T>) throws {
        let table = backend.table(for: Schema.entityName(for: T.self))
        guard request.predicate != nil else {
            backend.changedAll(table)
            table.removeAll()
            return
        }
        let rows = try matchingRows(table, FetchDescriptor(predicate: request.predicate), limited: false)
        let doomed = rows.map { table.keys[$0] }
        for key in doomed {
            guard let row = table.rowOfKey[key] else { continue }
            backend.changed(table, table.values(at: row))
            table.delete(key: key)
        }
    }

    // MARK: Rows

    /// The rows `descriptor` asks for, in its order, after its offset and up to its limit.
    private func matchingRows<T>(_ table: Table, _ descriptor: FetchDescriptor<T>, limited: Bool) throws -> [Int] {
        let test = try RowPredicate.make(descriptor.predicate)
        let sort: [(name: String, ascending: Bool)] = try descriptor.sortBy.map { item in
            guard let keyPath = item.keyPath, let name = table.keyPaths[keyPath] else {
                throw DataStoreError.unsupportedFeature
            }
            return (name, item.order == .forward)
        }
        let order = sort.isEmpty ? Array(0..<table.count) : table.sortedRows(sort)
        let offset = limited ? descriptor.fetchOffset ?? 0 : 0
        let limit = limited ? descriptor.fetchLimit : nil
        var rows: [Int] = []
        var skipped = 0
        for row in order {
            if let test {
                let reader = RowReader(table: table, row: row) { [weak self] in
                    guard let self else { throw DataStoreError.unsupportedFeature }
                    return try identifier(table, key: table.keys[row])
                }
                guard try test(reader) else { continue }
            }
            if skipped < offset {
                skipped += 1
                continue
            }
            rows.append(row)
            if let limit, rows.count >= limit { break }
        }
        return rows
    }

    private func snapshot(_ table: Table, row: Int) throws -> DefaultSnapshot {
        var values = table.values(at: row)
        values["persistentIdentifier"] = try identifier(table, key: table.keys[row])
        return try DefaultSnapshot(from: SnapshotDecoder(values))
    }

    private func identifier(_ table: Table, key: Int) throws -> PersistentIdentifier {
        if let known = identifiers[table.entity]?[key] { return known }
        let made = try PersistentIdentifier.identifier(for: identifier, entityName: table.entity, primaryKey: key)
        identifiers[table.entity, default: [:]][key] = made
        keys[made] = key
        return made
    }

    private static func values(of snapshot: DefaultSnapshot) throws -> [String: Any] {
        let encoder = SnapshotEncoder()
        try snapshot.encode(to: encoder)
        var values = encoder.values
        values["persistentIdentifier"] = nil
        return values
    }
}

/// The store's tables and their blobs: loading, dirty tracking, writing. Used from the main
/// actor (SwiftData's main context calls the data store there); the work it hands its queues
/// captures copies.
final class CompactBackend: @unchecked Sendable {
    let shelf: StoreShelf?
    var budget: StoreBudget
    var limits = StoreLimits()
    /// Seconds without a change before dirty blobs are written.
    var quiet: TimeInterval = 1.5
    /// A write failed or was refused (the message); the app logs it.
    var onError: @MainActor (String) -> Void = { _ in }
    /// After a write, on the main actor, with the store's stored bytes, what the budget allows, and
    /// the bytes of blobs no suite had room for (they stay dirty and are tried again).
    var onWritten: @MainActor (_ stored: Int, _ allowance: Int, _ refused: Int) -> Void = { _, _, _ in }

    /// What the load found: a line per blob kind with its count, bytes and decode time, and the
    /// blobs it skipped.
    private(set) var loadLines: [String] = []
    private(set) var skipped: [String] = []
    private(set) var foundBlobs = false

    private var tables: [String: Table] = [:]
    private let codecs: [String: any EntityCodec]
    private var pendingHistory: (group: DispatchGroup, results: LoadResults)?
    private var dirty = Set<String>()
    private var timer: DispatchWorkItem?
    private let writer = DispatchQueue(label: "local.appletvbrowser.store.writer", qos: .utility)

    deinit {
        // A store let go with changes still waiting writes them, as a close would.
        flush(wait: true)
    }

    init(shelf: StoreShelf?, budget: StoreBudget) {
        self.shelf = shelf
        self.budget = budget
        var codecs: [String: any EntityCodec] = [:]
        for codec in StoreTables.codecs {
            codecs[codec.entity] = codec
            tables[codec.entity] = codec.makeTable()
        }
        self.codecs = codecs
        if let shelf { load(from: shelf) }
    }

    /// The table of `entity`; history waits here for its load if that is still running.
    func table(for entity: String) -> Table {
        if pendingHistory != nil, entity == VisitCodec().entity { finishHistory() }
        return tables[entity] ?? Table(entity: entity, columns: [:], keyPaths: [:])
    }

    var isHistoryLoaded: Bool { pendingHistory == nil }

    // MARK: Loading

    private final class LoadResults: @unchecked Sendable {
        private let lock = NSLock()
        private var rows: [(name: String, rows: any DecodedRows)] = []
        private var failures: [String] = []
        private var times: [String: (count: Int, bytes: Int, ms: Double)] = [:]

        func add(_ name: String, kind: String, bytes: Int, ms: Double, _ result: Result<any DecodedRows, any Error>) {
            lock.withLock {
                switch result {
                case .success(let decoded):
                    rows.append((name, decoded))
                    times[kind, default: (0, 0, 0)].count += decoded.count
                case .failure(let error):
                    failures.append("\(name) (\(error))")
                }
                times[kind, default: (0, 0, 0)].bytes += bytes
                times[kind, default: (0, 0, 0)].ms += ms
            }
        }

        func take() -> (rows: [(name: String, rows: any DecodedRows)], failures: [String], lines: [String]) {
            lock.withLock {
                let lines = times.sorted { $0.key < $1.key }.map { kind, value in
                    "\(kind) \(value.count) rows, \((value.bytes + 1023) / 1024) KB, "
                        + String(format: "%.1f ms", value.ms)
                }
                return (rows.sorted { $0.name < $1.name }, failures, lines)
            }
        }
    }

    private func load(from shelf: StoreShelf) {
        let blobs = shelf.loadAll()
        foundBlobs = !blobs.isEmpty
        var history: [(String, Data)] = []
        var rest: [(String, Data, any EntityCodec)] = []
        for (name, blob) in blobs {
            guard let codec = codecs.values.first(where: { $0.owns(name) }) else { continue }
            if codec is VisitCodec { history.append((name, blob)) } else { rest.append((name, blob, codec)) }
        }
        let results = LoadResults()
        let small = rest
        DispatchQueue.concurrentPerform(iterations: small.count) { index in
            let (name, blob, codec) = small[index]
            Self.decode(name, blob, codec, kind: name, into: results)
        }
        apply(results)
        guard !history.isEmpty else { return }
        let group = DispatchGroup()
        let historyResults = LoadResults()
        let segments = history
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            DispatchQueue.concurrentPerform(iterations: segments.count) { index in
                Self.decode(segments[index].0, segments[index].1, VisitCodec(), kind: "history", into: historyResults)
            }
            group.leave()
        }
        pendingHistory = (group, historyResults)
    }

    private static func decode(
        _ name: String, _ blob: Data, _ codec: any EntityCodec, kind: String, into results: LoadResults
    ) {
        let start = ContinuousClock.now
        let result = Result { try codec.decode(CompactBlob.decode(blob)) }
        let elapsed = ContinuousClock.now - start
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        results.add(name, kind: kind, bytes: blob.count, ms: ms, result)
    }

    private func apply(_ results: LoadResults) {
        let (rows, failures, lines) = results.take()
        for (name, decoded) in rows {
            guard let codec = codecs.values.first(where: { $0.owns(name) }), let table = tables[codec.entity] else {
                continue
            }
            decoded.append(to: table)
        }
        loadLines += lines
        skipped += failures
    }

    /// Waits for the history load if it still runs, and adds its rows.
    func finishHistory() {
        guard let pending = pendingHistory else { return }
        pendingHistory = nil
        pending.group.wait()
        apply(pending.results)
    }

    /// Calls `body` on the main queue once the history load has finished, without blocking.
    func whenHistoryDecoded(_ body: @escaping @MainActor () -> Void) {
        guard let pending = pendingHistory else {
            DispatchQueue.main.async { MainActor.assumeIsolated { body() } }
            return
        }
        pending.group.notify(queue: .main) { MainActor.assumeIsolated { body() } }
    }

    // MARK: Writing

    /// A row of `table` changed (its values before or after the change): its blobs are dirty.
    func changed(_ table: Table, _ values: [String: Any]) {
        guard shelf != nil, let codec = codecs[table.entity] else { return }
        dirty.formUnion(codec.blobs(touchedBy: values))
        schedule()
    }

    /// Every row of `table` goes: every blob it has, loaded or stored, is dirty.
    func changedAll(_ table: Table) {
        guard let shelf, let codec = codecs[table.entity] else { return }
        for row in 0..<table.count { dirty.formUnion(codec.blobs(touchedBy: table.values(at: row))) }
        dirty.formUnion(shelf.sizes.keys.filter(codec.owns))
        schedule()
    }

    /// Marks every blob of `entity` dirty, so the next write encodes it again (a limit changed).
    func rewrite(_ entity: String) {
        guard let table = tables[entity] else { return }
        changedAll(table)
    }

    private func schedule() {
        timer?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.flush(wait: false) }
        timer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + quiet, execute: item)
    }

    var hasUnwrittenChanges: Bool { !dirty.isEmpty }

    /// Writes the dirty blobs now: encoded on the writer queue, and with `wait` the call returns
    /// once they are in UserDefaults (the app going to the background, a test reopening).
    func flush(wait: Bool) {
        timer?.cancel()
        timer = nil
        guard let shelf, !dirty.isEmpty else {
            // Nothing new, but writes already handed over must land before a waiting caller goes on.
            if wait { writer.sync {} }
            return
        }
        let names = dirty
        dirty.removeAll()
        let limits = limits
        // Everything but history first, then history from its newest segment: when the suites run
        // out of room, what waits for the budget to trim is the oldest history.
        let plans = codecs.values.flatMap { codec in
            tables[codec.entity].map { codec.plans(for: $0, blobs: names.filter(codec.owns), limits: limits) } ?? []
        }.sorted { Self.writeOrder($0.name) < Self.writeOrder($1.name) }
        let budget = budget
        let onError = onError
        let onWritten = onWritten
        let work: @Sendable () -> Void = { [weak self] in
            var errors: [String] = []
            var refused: [String: Int] = [:]
            for plan in plans {
                do {
                    let blob = try plan.encode().map { CompactBlob.encode($0, codec: plan.codec) }
                    if !shelf.write(plan.name, blob) {
                        refused[plan.name] = blob?.count ?? 0
                        errors.append("Store has no room for \(plan.name) (\((blob?.count ?? 0) / 1024) KB)")
                    }
                } catch {
                    errors.append("Store could not encode \(plan.name): \(error)")
                }
            }
            let stored = shelf.storedBytes
            let allowance = budget.allowance(own: stored)
            let report = errors
            let again = refused
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for error in report { onError(error) }
                    // Written again once the budget has made room.
                    self?.dirty.formUnion(again.keys)
                    onWritten(stored, allowance, again.values.reduce(0, +))
                }
            }
        }
        if wait { writer.sync(execute: work) } else { writer.async(execute: work) }
    }

    private static func writeOrder(_ name: String) -> Int {
        guard name.hasPrefix("visits.") else { return Int.min }
        return -(Int(name.dropFirst("visits.".count)) ?? 0)
    }

    /// Waits for every write already handed to the writer queue.
    func waitForWrites() { writer.sync {} }
}
