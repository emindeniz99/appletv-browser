//
//  StoreTables.swift
//  BrowserStore
//
//  Each model's table (its columns and the key paths queries use) and how it is written: one
//  `CompactBlob` per model, history in sealed segments of `visitsPerSegment` pages so a new visit
//  rewrites only one segment. The columns are JSON (`ColumnPayload`): no key names per record,
//  addresses split into a table of beginnings and the rest, dates as whole seconds and each a
//  difference from the one before, binary values as attachments.
//

import BrowserCore
import Foundation
import SwiftData

/// What a blob decodes to, off the main actor, before its rows join their table.
protocol DecodedRows: Sendable {
    var count: Int { get }
    func append(to table: Table)
}

/// A blob to write: its name, codec, and the work that encodes it (off the main actor) from the
/// values captured when it was planned. Nil from `encode` removes the blob.
struct BlobPlan: Sendable {
    let name: String
    let codec: CompactBlob.Codec
    let encode: @Sendable () throws -> Data?
}

/// One model's table and its blobs.
protocol EntityCodec: Sendable {
    var entity: String { get }
    func makeTable() -> Table
    /// Whether the blob called `name` holds this model's rows.
    func owns(_ name: String) -> Bool
    func decode(_ payload: Data) throws -> any DecodedRows
    /// The blobs a change to `row` (its values before or after) makes stale.
    func blobs(touchedBy values: [String: Any]) -> [String]
    /// Every blob name this model may have written, so a clear removes them all.
    func plans(for table: Table, blobs: Set<String>, limits: StoreLimits) -> [BlobPlan]
}

/// Caps on single blobs, in stored (compressed) bytes, that `StoreBudget` may lower.
struct StoreLimits: Sendable {
    /// The tab session: past it, the Back and Forward lists, session storage and trees of the tabs
    /// opened longest ago are left out of what is written (they stay in memory for the run).
    var session = 192 * 1024
    /// Subtitle files from the phone: past it, the oldest files are left out of what is written.
    var subtitles = 192 * 1024
}

enum StoreTables {
    static let visitsPerSegment = 4_096

    static let codecs: [any EntityCodec] = [
        VisitCodec(), TabCodec(), ResumeCodec(), SubtitleDelayCodec(), SubtitleFileCodec(), ScriptValueCodec(),
        PreferenceCodec(),
    ]
}

private func entityName<Model: PersistentModel>(_: Model.Type) -> String { Schema.entityName(for: Model.self) }

// MARK: History

struct VisitCodec: EntityCodec {
    let entity = entityName(VisitRecord.self)

    func makeTable() -> Table {
        Table(
            entity: entity,
            columns: [
                "number": Column(0), "key": Column(""), "address": Column(""), "title": Column(""),
                "lastVisited": Column(Date.distantPast), "visitCount": Column(0),
            ],
            keyPaths: [
                \VisitRecord.number: "number", \VisitRecord.key: "key", \VisitRecord.address: "address",
                \VisitRecord.title: "title", \VisitRecord.lastVisited: "lastVisited",
                \VisitRecord.visitCount: "visitCount", \VisitRecord.persistentModelID: Table.identifierName,
            ])
    }

    static func segmentName(_ index: Int) -> String { "visits.\(index)" }
    static func segment(of number: Int) -> Int { max(0, number) / StoreTables.visitsPerSegment }

    func owns(_ name: String) -> Bool { name.hasPrefix("visits.") }

    func blobs(touchedBy values: [String: Any]) -> [String] {
        [Self.segmentName(Self.segment(of: values["number"] as? Int ?? 0))]
    }

    struct Segment: Codable, Sendable, DecodedRows {
        /// Page numbers, each a difference from the one before.
        var n: [Int] = []
        var a = Columns.Addresses()
        var t: [String] = []
        /// Last visits, whole seconds since 2001, each a difference from the one before.
        var d: [Int] = []
        var c: [Int] = []
        /// Titles and addresses folded for search (`Table.fold`), made while decoding.
        var foldedTitles: [String] = []
        var foldedAddresses: [String] = []

        enum CodingKeys: String, CodingKey { case n, a, t, d, c }

        var count: Int { n.count }

        func append(to table: Table) {
            let addresses = a.addresses
            guard [addresses.count, t.count, d.count, c.count].allSatisfy({ $0 == n.count }) else { return }
            table.column("number", Int.self).values += Columns.undeltas(n)
            table.column("address", String.self).values += addresses
            table.column("key", String.self).values += addresses.map(URL.normalizedForComparison)
            table.column("title", String.self).values += t
            table.column("lastVisited", Date.self).values += Columns.undeltas(d).map(Columns.date)
            table.column("visitCount", Int.self).values += c
            table.adoptAppendedRows(n.count)
            if foldedTitles.count == n.count, foldedAddresses.count == n.count {
                table.appendFolded("title", foldedTitles, appended: n.count)
                table.appendFolded("address", foldedAddresses, appended: n.count)
            }
        }
    }

    func decode(_ payload: Data) throws -> any DecodedRows {
        var (segment, _) = try ColumnPayload.decode(Segment.self, from: payload)
        guard
            [segment.a.count, segment.t.count, segment.d.count, segment.c.count].allSatisfy({ $0 == segment.n.count })
        else { throw CompactBlob.Failure.wrongLength }
        // Off the main actor, so the first search after a launch does not fold every page.
        segment.foldedTitles = segment.t.map(Table.fold)
        segment.foldedAddresses = segment.a.addresses.map(Table.fold)
        return segment
    }

    func plans(for table: Table, blobs: Set<String>, limits: StoreLimits) -> [BlobPlan] {
        let numbers = table.column("number", Int.self).values
        let addresses = table.column("address", String.self).values
        let titles = table.column("title", String.self).values
        let dates = table.column("lastVisited", Date.self).values
        let counts = table.column("visitCount", Int.self).values
        return blobs.filter(owns).map { name in
            let index = Int(name.dropFirst("visits.".count)) ?? -1
            return BlobPlan(name: name, codec: .lzma) {
                let rows = numbers.indices.filter { Self.segment(of: numbers[$0]) == index }
                    .sorted { numbers[$0] < numbers[$1] }
                guard !rows.isEmpty else { return nil }
                let segment = Segment(
                    n: Columns.deltas(rows.map { numbers[$0] }), a: Columns.Addresses(rows.map { addresses[$0] }),
                    t: rows.map { titles[$0] }, d: Columns.deltas(rows.map { Columns.seconds(dates[$0]) }),
                    c: rows.map { counts[$0] })
                return try ColumnPayload.encode(segment)
            }
        }
    }
}

// MARK: Tabs

struct TabCodec: EntityCodec {
    let entity = entityName(TabRecord.self)
    static let blob = "tabs"
    /// LZMA or LZFSE: measured in `StoreCodecTests.sessionCodec`.
    static let codec = CompactBlob.Codec.lzma

    func makeTable() -> Table {
        Table(
            entity: entity,
            columns: [
                "id": Column.unordered(UUID()), "address": Column<String?>.optional(String.self), "title": Column(""),
                "opened": Column(0), "position": Column(0), "isSelected": Column.unordered(false),
                "historyState": Column<Data?>.unordered(nil), "historyWebKit": Column(""),
                "sessionStorage": Column<Data?>.unordered(nil), "historyTree": Column<Data?>.unordered(nil),
            ],
            keyPaths: [
                \TabRecord.id: "id", \TabRecord.address: "address", \TabRecord.title: "title",
                \TabRecord.opened: "opened", \TabRecord.position: "position", \TabRecord.isSelected: "isSelected",
                \TabRecord.historyState: "historyState", \TabRecord.historyWebKit: "historyWebKit",
                \TabRecord.sessionStorage: "sessionStorage", \TabRecord.historyTree: "historyTree",
                \TabRecord.persistentModelID: Table.identifierName,
            ])
    }

    func owns(_ name: String) -> Bool { name == Self.blob }
    func blobs(touchedBy values: [String: Any]) -> [String] { [Self.blob] }

    struct Session: Codable, Sendable, DecodedRows {
        var i: [String] = []
        var a: [String?] = []
        var t: [String] = []
        var o: [Int] = []
        var p: [Int] = []
        /// The rows of the selected tab.
        var s: [Int] = []
        /// WebKit builds, each once, and per tab its index or -1.
        var wk: [String] = []
        var w: [Int] = []
        /// Per tab the attachment of its history state, session storage and tree, or -1.
        var h: [Int] = []
        var ss: [Int] = []
        var tr: [Int] = []
        var attachments: [Data] = []

        enum CodingKeys: String, CodingKey { case i, a, t, o, p, s, wk, w, h, ss, tr }

        var count: Int { i.count }

        func append(to table: Table) {
            guard
                [a.count, t.count, o.count, p.count, w.count, h.count, ss.count, tr.count].allSatisfy({ $0 == i.count })
            else { return }
            func attachment(_ index: Int) -> Data? { attachments.indices.contains(index) ? attachments[index] : nil }
            let selected = Set(s)
            table.column("id", UUID.self).values += i.map { UUID(uuidString: $0) ?? UUID() }
            table.column("address", String?.self).values += a
            table.column("title", String.self).values += t
            table.column("opened", Int.self).values += o
            table.column("position", Int.self).values += p
            table.column("isSelected", Bool.self).values += i.indices.map(selected.contains)
            table.column("historyWebKit", String.self).values += w.map { wk.indices.contains($0) ? wk[$0] : "" }
            table.column("historyState", Data?.self).values += h.map(attachment)
            table.column("sessionStorage", Data?.self).values += ss.map(attachment)
            table.column("historyTree", Data?.self).values += tr.map(attachment)
            table.adoptAppendedRows(i.count)
        }
    }

    func decode(_ payload: Data) throws -> any DecodedRows {
        var (session, attachments) = try ColumnPayload.decode(Session.self, from: payload)
        session.attachments = attachments
        return session
    }

    func plans(for table: Table, blobs: Set<String>, limits: StoreLimits) -> [BlobPlan] {
        guard blobs.contains(Self.blob) else { return [] }
        let ids = table.column("id", UUID.self).values
        let addresses = table.column("address", String?.self).values
        let titles = table.column("title", String.self).values
        let opened = table.column("opened", Int.self).values
        let positions = table.column("position", Int.self).values
        let selected = table.column("isSelected", Bool.self).values
        let webKits = table.column("historyWebKit", String.self).values
        let states = table.column("historyState", Data?.self).values
        let storages = table.column("sessionStorage", Data?.self).values
        let trees = table.column("historyTree", Data?.self).values
        let cap = limits.session
        return [
            BlobPlan(name: Self.blob, codec: Self.codec) {
                let rows = positions.indices.sorted { positions[$0] < positions[$1] }
                guard !rows.isEmpty else { return nil }
                // Tabs whose lists are left out first when the session passes its cap: opened
                // longest ago first, the selected tab last.
                var dropOrder = rows.sorted { (selected[$0] ? 1 : 0, opened[$0]) < (selected[$1] ? 1 : 0, opened[$1]) }
                var dropped = Set<Int>()
                while true {
                    var session = Session()
                    var attachments: [Data] = []
                    var builds: [String: Int] = [:]
                    func attach(_ data: Data?, _ row: Int) -> Int {
                        guard let data, !dropped.contains(row) else { return -1 }
                        attachments.append(data)
                        return attachments.count - 1
                    }
                    for (index, row) in rows.enumerated() {
                        session.i.append(ids[row].uuidString)
                        session.a.append(addresses[row])
                        session.t.append(titles[row])
                        session.o.append(opened[row])
                        session.p.append(positions[row])
                        if selected[row] { session.s.append(index) }
                        let build = dropped.contains(row) ? "" : webKits[row]
                        if let known = builds[build] {
                            session.w.append(known)
                        } else {
                            builds[build] = session.wk.count
                            session.w.append(session.wk.count)
                            session.wk.append(build)
                        }
                        session.h.append(attach(states[row], row))
                        session.ss.append(attach(storages[row], row))
                        session.tr.append(attach(trees[row], row))
                    }
                    let payload = try ColumnPayload.encode(session, attachments: attachments)
                    // The budget is checked on the compressed size, which the writer computes
                    // again; an estimate here would be worse than one more compression.
                    let size = CompactBlob.encode(payload, codec: Self.codec).count
                    guard size > cap, !dropOrder.isEmpty, !attachments.isEmpty else { return payload }
                    // Drop about as many tabs' lists as the excess needs, at least one.
                    let share = max(1, Int((Double(size - cap) / Double(size)) * Double(rows.count) * 1.2))
                    for _ in 0..<share where !dropOrder.isEmpty { dropped.insert(dropOrder.removeFirst()) }
                }
            }
        ]
    }
}

// MARK: Video positions and subtitle delays

struct ResumeCodec: EntityCodec {
    let entity = entityName(ResumeRecord.self)
    static let blob = "positions"

    func makeTable() -> Table {
        Table(
            entity: entity,
            columns: [
                "key": Column(""), "position": Column(0.0), "updated": Column(Date.distantPast),
                "pageAddress": Column(""), "title": Column(""), "duration": Column(0.0),
            ],
            keyPaths: [
                \ResumeRecord.key: "key", \ResumeRecord.position: "position", \ResumeRecord.updated: "updated",
                \ResumeRecord.pageAddress: "pageAddress", \ResumeRecord.title: "title",
                \ResumeRecord.duration: "duration", \ResumeRecord.persistentModelID: Table.identifierName,
            ])
    }

    func owns(_ name: String) -> Bool { name == Self.blob }
    func blobs(touchedBy values: [String: Any]) -> [String] { [Self.blob] }

    struct Positions: Codable, Sendable, DecodedRows {
        /// Video keys: their page (`PlaybackResume.key`'s first line) as addresses, then the rest.
        var k = Columns.Addresses()
        var p: [Double] = []
        var u: [Int] = []
        var a = Columns.Addresses()
        var t: [String] = []
        var d: [Double] = []

        var count: Int { p.count }

        func append(to table: Table) {
            guard [k.count, u.count, a.count, t.count, d.count].allSatisfy({ $0 == p.count }) else { return }
            table.column("key", String.self).values += k.addresses
            table.column("position", Double.self).values += p
            table.column("updated", Date.self).values += Columns.undeltas(u).map(Columns.date)
            table.column("pageAddress", String.self).values += a.addresses
            table.column("title", String.self).values += t
            table.column("duration", Double.self).values += d
            table.adoptAppendedRows(p.count)
        }
    }

    func decode(_ payload: Data) throws -> any DecodedRows { try ColumnPayload.decode(Positions.self, from: payload).0 }

    func plans(for table: Table, blobs: Set<String>, limits: StoreLimits) -> [BlobPlan] {
        guard blobs.contains(Self.blob) else { return [] }
        let keys = table.column("key", String.self).values
        let positions = table.column("position", Double.self).values
        let updated = table.column("updated", Date.self).values
        let pages = table.column("pageAddress", String.self).values
        let titles = table.column("title", String.self).values
        let durations = table.column("duration", Double.self).values
        return [
            BlobPlan(name: Self.blob, codec: .lzma) {
                let rows = updated.indices.sorted { updated[$0] < updated[$1] }
                guard !rows.isEmpty else { return nil }
                return try ColumnPayload.encode(
                    Positions(
                        k: Columns.Addresses(rows.map { keys[$0] }), p: rows.map { positions[$0] },
                        u: Columns.deltas(rows.map { Columns.seconds(updated[$0]) }),
                        a: Columns.Addresses(rows.map { pages[$0] }), t: rows.map { titles[$0] },
                        d: rows.map { durations[$0] }))
            }
        ]
    }
}

struct SubtitleDelayCodec: EntityCodec {
    let entity = entityName(SubtitleDelayRecord.self)
    static let blob = "delays"

    func makeTable() -> Table {
        Table(
            entity: entity,
            columns: ["key": Column(""), "delay": Column(0.0), "updated": Column(Date.distantPast)],
            keyPaths: [
                \SubtitleDelayRecord.key: "key", \SubtitleDelayRecord.delay: "delay",
                \SubtitleDelayRecord.updated: "updated", \SubtitleDelayRecord.persistentModelID: Table.identifierName,
            ])
    }

    func owns(_ name: String) -> Bool { name == Self.blob }
    func blobs(touchedBy values: [String: Any]) -> [String] { [Self.blob] }

    struct Delays: Codable, Sendable, DecodedRows {
        var k = Columns.Addresses()
        var d: [Double] = []
        var u: [Int] = []

        var count: Int { d.count }

        func append(to table: Table) {
            guard k.count == d.count, u.count == d.count else { return }
            table.column("key", String.self).values += k.addresses
            table.column("delay", Double.self).values += d
            table.column("updated", Date.self).values += Columns.undeltas(u).map(Columns.date)
            table.adoptAppendedRows(d.count)
        }
    }

    func decode(_ payload: Data) throws -> any DecodedRows { try ColumnPayload.decode(Delays.self, from: payload).0 }

    func plans(for table: Table, blobs: Set<String>, limits: StoreLimits) -> [BlobPlan] {
        guard blobs.contains(Self.blob) else { return [] }
        let keys = table.column("key", String.self).values
        let delays = table.column("delay", Double.self).values
        let updated = table.column("updated", Date.self).values
        return [
            BlobPlan(name: Self.blob, codec: .lzma) {
                let rows = updated.indices.sorted { updated[$0] < updated[$1] }
                guard !rows.isEmpty else { return nil }
                return try ColumnPayload.encode(
                    Delays(
                        k: Columns.Addresses(rows.map { keys[$0] }), d: rows.map { delays[$0] },
                        u: Columns.deltas(rows.map { Columns.seconds(updated[$0]) })))
            }
        ]
    }
}

// MARK: Subtitle files

struct SubtitleFileCodec: EntityCodec {
    let entity = entityName(SubtitleFileRecord.self)
    static let blob = "subtitles"

    func makeTable() -> Table {
        Table(
            entity: entity,
            columns: [
                "key": Column(""), "name": Column(""), "cues": Column.unordered(Data()), "size": Column(0),
                "updated": Column(Date.distantPast),
            ],
            keyPaths: [
                \SubtitleFileRecord.key: "key", \SubtitleFileRecord.name: "name", \SubtitleFileRecord.cues: "cues",
                \SubtitleFileRecord.size: "size", \SubtitleFileRecord.updated: "updated",
                \SubtitleFileRecord.persistentModelID: Table.identifierName,
            ])
    }

    func owns(_ name: String) -> Bool { name == Self.blob }
    func blobs(touchedBy values: [String: Any]) -> [String] { [Self.blob] }

    struct Files: Codable, Sendable, DecodedRows {
        var k: [String] = []
        var n: [String] = []
        var s: [Int] = []
        var u: [Int] = []
        var cues: [Data] = []

        enum CodingKeys: String, CodingKey { case k, n, s, u }

        var count: Int { k.count }

        func append(to table: Table) {
            guard [n.count, s.count, u.count, cues.count].allSatisfy({ $0 == k.count }) else { return }
            table.column("key", String.self).values += k
            table.column("name", String.self).values += n
            table.column("cues", Data.self).values += cues
            table.column("size", Int.self).values += s
            table.column("updated", Date.self).values += Columns.undeltas(u).map(Columns.date)
            table.adoptAppendedRows(k.count)
        }
    }

    func decode(_ payload: Data) throws -> any DecodedRows {
        var (files, attachments) = try ColumnPayload.decode(Files.self, from: payload)
        files.cues = attachments
        return files
    }

    func plans(for table: Table, blobs: Set<String>, limits: StoreLimits) -> [BlobPlan] {
        guard blobs.contains(Self.blob) else { return [] }
        let keys = table.column("key", String.self).values
        let names = table.column("name", String.self).values
        let cues = table.column("cues", Data.self).values
        let sizes = table.column("size", Int.self).values
        let updated = table.column("updated", Date.self).values
        let cap = limits.subtitles
        return [
            BlobPlan(name: Self.blob, codec: .lzma) {
                // Newest first while they fit the cap; the newest always.
                var rows = updated.indices.sorted { updated[$0] > updated[$1] }
                while true {
                    guard !rows.isEmpty else { return nil }
                    let ordered = rows.reversed()
                    let files = Files(
                        k: ordered.map { keys[$0] }, n: ordered.map { names[$0] }, s: ordered.map { sizes[$0] },
                        u: Columns.deltas(ordered.map { Columns.seconds(updated[$0]) }))
                    let payload = try ColumnPayload.encode(files, attachments: ordered.map { cues[$0] })
                    guard rows.count > 1, CompactBlob.encode(payload, codec: .lzma).count > cap else { return payload }
                    rows.removeLast()
                }
            }
        ]
    }
}

// MARK: Script values

struct ScriptValueCodec: EntityCodec {
    let entity = entityName(ScriptValueRecord.self)
    static let blob = "scripts"

    func makeTable() -> Table {
        Table(
            entity: entity,
            columns: ["owner": Column(""), "key": Column(""), "value": Column("")],
            keyPaths: [
                \ScriptValueRecord.owner: "owner", \ScriptValueRecord.key: "key", \ScriptValueRecord.value: "value",
                \ScriptValueRecord.persistentModelID: Table.identifierName,
            ])
    }

    func owns(_ name: String) -> Bool { name == Self.blob }
    func blobs(touchedBy values: [String: Any]) -> [String] { [Self.blob] }

    struct Values: Codable, Sendable, DecodedRows {
        /// Owners, each once, and per value its owner's index.
        var o: [String] = []
        var i: [Int] = []
        var k: [String] = []
        var v: [String] = []

        var count: Int { k.count }

        func append(to table: Table) {
            guard i.count == k.count, v.count == k.count else { return }
            table.column("owner", String.self).values += i.map { o.indices.contains($0) ? o[$0] : "" }
            table.column("key", String.self).values += k
            table.column("value", String.self).values += v
            table.adoptAppendedRows(k.count)
        }
    }

    func decode(_ payload: Data) throws -> any DecodedRows { try ColumnPayload.decode(Values.self, from: payload).0 }

    func plans(for table: Table, blobs: Set<String>, limits: StoreLimits) -> [BlobPlan] {
        guard blobs.contains(Self.blob) else { return [] }
        let owners = table.column("owner", String.self).values
        let keys = table.column("key", String.self).values
        let values = table.column("value", String.self).values
        return [
            BlobPlan(name: Self.blob, codec: .lzma) {
                guard !keys.isEmpty else { return nil }
                let rows = owners.indices.sorted { (owners[$0], keys[$0]) < (owners[$1], keys[$1]) }
                var columns = Values()
                var index: [String: Int] = [:]
                for row in rows {
                    let owner = owners[row]
                    if index[owner] == nil {
                        index[owner] = columns.o.count
                        columns.o.append(owner)
                    }
                    columns.i.append(index[owner] ?? 0)
                    columns.k.append(keys[row])
                    columns.v.append(values[row])
                }
                return try ColumnPayload.encode(columns)
            }
        ]
    }
}

// MARK: Preferences

/// What UserDefaults held: one blob for the small values (a settings change rewrites a few KB) and
/// one each for the large ones, so a bookmark does not rewrite the settings or the other way round.
struct PreferenceCodec: EntityCodec {
    let entity = entityName(PreferenceRecord.self)
    static let blob = "prefs"
    /// Keys whose values grow with use, each in a blob of its own.
    static let largeKeys: Set<String> = [
        "library.bookmarks", "blocking.myFilters", "userscripts.installed", "extensions.installed",
        "settings.sitePreferences", "settings.siteZoomList", "tabs.fallback",
    ]

    static func blobName(_ key: String) -> String { largeKeys.contains(key) ? blob + "." + key : blob }

    func makeTable() -> Table {
        Table(
            entity: entity, columns: ["key": Column(""), "value": Column.unordered(Data())],
            keyPaths: [
                \PreferenceRecord.key: "key", \PreferenceRecord.value: "value",
                \PreferenceRecord.persistentModelID: Table.identifierName,
            ])
    }

    func owns(_ name: String) -> Bool { name == Self.blob || name.hasPrefix(Self.blob + ".") }

    func blobs(touchedBy values: [String: Any]) -> [String] { [Self.blobName(values["key"] as? String ?? "")] }

    struct Values: Codable, Sendable, DecodedRows {
        var k: [String] = []
        var values: [Data] = []

        enum CodingKeys: String, CodingKey { case k }

        var count: Int { k.count }

        func append(to table: Table) {
            guard values.count == k.count else { return }
            table.column("key", String.self).values += k
            table.column("value", Data.self).values += values
            table.adoptAppendedRows(k.count)
        }
    }

    func decode(_ payload: Data) throws -> any DecodedRows {
        var (columns, attachments) = try ColumnPayload.decode(Values.self, from: payload)
        guard attachments.count == columns.k.count else { throw CompactBlob.Failure.wrongLength }
        columns.values = attachments
        return columns
    }

    func plans(for table: Table, blobs: Set<String>, limits: StoreLimits) -> [BlobPlan] {
        let keys = table.column("key", String.self).values
        let values = table.column("value", Data.self).values
        return blobs.filter(owns).map { name in
            BlobPlan(name: name, codec: .lzma) {
                let rows = keys.indices.filter { Self.blobName(keys[$0]) == name }.sorted { keys[$0] < keys[$1] }
                guard !rows.isEmpty else { return nil }
                return try ColumnPayload.encode(Values(k: rows.map { keys[$0] }), attachments: rows.map { values[$0] })
            }
        }
    }

    /// Every value in `blobs` (a shelf's blobs), key to its property-list data: for reading another
    /// profile's preferences without opening its store.
    static func read(_ blobs: [String: Data]) -> [String: Data] {
        var result: [String: Data] = [:]
        let codec = PreferenceCodec()
        for (name, blob) in blobs where codec.owns(name) {
            guard let payload = try? CompactBlob.decode(blob),
                let (columns, attachments) = try? ColumnPayload.decode(Values.self, from: payload),
                attachments.count == columns.k.count
            else { continue }
            for (key, value) in zip(columns.k, attachments) { result[key] = value }
        }
        return result
    }
}
