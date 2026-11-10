//
//  StoreBenchmark.swift
//  BrowserStore
//
//  Sizes and times of the compact store for a made-up profile, at 1x (10,000 pages of history,
//  50 tabs, 300 video positions and delays) and larger, against the SQLite store it replaced with
//  the same data: what `-WBStoreBenchmark YES` logs on the simulator and the TV, and what
//  `StoreBenchmarkTests` prints. The data is synthetic (words, a pool of hosts, numbered paths),
//  so its sizes are an estimate; real addresses and titles compressed somewhat better in the
//  coordinator's measurement on 2026-11-10 (docs/storage.md).
//

import BrowserCore
import Foundation
import SwiftData

@MainActor public enum StoreBenchmark {
    /// A line per measurement, in order. `shelf` must be throwaway suites; they are emptied
    /// before and after. `sqliteFolder`, when given, also fills and opens a SQLite store there.
    public static func run(scale: Int, shelf: StoreShelf, sqliteFolder: URL? = nil) -> [String] {
        var lines: [String] = []
        shelf.removeAll()
        defer { shelf.removeAll() }
        let visits = 10_000 * scale
        let tabs = 50 * scale
        let videos = 300 * scale
        var generator = Generator(seed: UInt64(scale))
        let clock = ContinuousClock()

        // Fill and write.
        let filling = BrowserStore.open(shelf: shelf)
        let fillTime = clock.measure { fill(filling, visits: visits, tabs: tabs, videos: videos, with: &generator) }
        let writeTime = clock.measure { filling.flush() }
        let sizes = shelf.sizes
        func kilobytes(_ match: (String) -> Bool) -> Int {
            (sizes.filter { match($0.key) }.values.reduce(0, +) + 1023) / 1024
        }
        lines.append(
            "\(scale)x: \(visits) pages, \(tabs) tabs, \(videos) positions and delays; filled in \(ms(fillTime)), "
                + "encoded and written in \(ms(writeTime))")
        lines.append(
            "\(scale)x stored: \(kilobytes { _ in true }) KB in all; history \(kilobytes { $0.hasPrefix("visits.") }) KB "
                + "in \(sizes.keys.filter { $0.hasPrefix("visits.") }.count) segments, tabs \(kilobytes { $0 == "tabs" }) KB, "
                + "positions \(kilobytes { $0 == "positions" }) KB, delays \(kilobytes { $0 == "delays" }) KB")
        lines.append(
            "\(scale)x one new visit: \(ms(clock.measure { oneVisit(filling, &generator) })) to record and write")

        // Codecs for the tab session.
        let session = filling.backend.table(for: Schema.entityName(for: TabRecord.self))
        if let plan = TabCodec().plans(for: session, blobs: [TabCodec.blob], limits: StoreLimits(session: .max)).first,
            let payload = try? plan.encode()
        {
            for codec in [CompactBlob.Codec.lzma, .lzfse] {
                var blob = Data()
                let encode = clock.measure { blob = CompactBlob.encode(payload, codec: codec) }
                let decode = clock.measure { _ = try? CompactBlob.decode(blob) }
                lines.append(
                    "\(scale)x tabs with \(codec): \(payload.count / 1024) KB raw, \(blob.count / 1024) KB stored, "
                        + "compress \(ms(encode)), decompress \(ms(decode))")
            }
        }

        // Open again, as a launch would.
        var reopened: BrowserStore?
        let openTime = clock.measure { reopened = BrowserStore.open(shelf: shelf) }
        let historyTime = clock.measure { reopened?.backend.finishHistory() }
        let queryTime = clock.measure { queries(reopened) }
        lines.append(
            "\(scale)x launch: open and decode all but history \(ms(openTime)), history \(ms(historyTime)) more, "
                + "first queries \(ms(queryTime)); \(reopened?.loadReport ?? "")")
        reopened = nil

        if let sqliteFolder {
            lines.append(contentsOf: sqlite(scale: scale, folder: sqliteFolder))
        }
        return lines
    }

    private static func fill(
        _ store: BrowserStore, visits: Int, tabs: Int, videos: Int, with generator: inout Generator
    ) {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for n in 0..<visits {
            let url = generator.page()
            store.context.insert(
                VisitRecord(
                    number: n + 1, key: url.normalizedForComparison, address: url.absoluteString,
                    title: generator.title(), lastVisited: start + Double(n * 97), visitCount: 1 + generator.next(9)))
        }
        try? store.save()
        var saved: [SavedSession.Tab] = []
        for n in 0..<tabs {
            let url = generator.page()
            let pages = (0..<(1 + generator.next(20))).map { _ in generator.page().absoluteString }
            let state = try? NSKeyedArchiver.archivedData(withRootObject: pages, requiringSecureCoding: true)
            saved.append(
                SavedSession.Tab(
                    id: UUID(), url: url, title: generator.title(), opened: n,
                    history: state.map { TabHistory(state: $0, webKit: "8625.2.8.13.1 Version 27.2 (Build 24K150)") }))
        }
        store.saveSession(SavedSession(tabs: saved, selected: saved.last?.id))
        for n in 0..<videos {
            let page = generator.page()
            let key = page.absoluteString + "\n" + "video.example/\(n).mp4"
            store.context.insert(
                {
                    let record = ResumeRecord(
                        key: key, position: Double(generator.next(7200)), updated: start + Double(n))
                    record.pageAddress = page.absoluteString
                    record.title = generator.title()
                    record.duration = 7200
                    return record
                }())
            store.context.insert(SubtitleDelayRecord(key: key, delay: 0.5, updated: start + Double(n)))
        }
        try? store.save()
    }

    private static func oneVisit(_ store: BrowserStore, _ generator: inout Generator) {
        store.recordVisit(title: generator.title(), url: generator.page())
        store.flush()
    }

    /// What a launch asks of the store first: the session, Frequently Visited, Continue Watching.
    private static func queries(_ store: BrowserStore?) {
        _ = store?.session()
        _ = store?.topSites(limit: 12)
        _ = store?.continueWatching(limit: 10)
        _ = store?.historyMatches("page", limit: 8)
    }

    /// The same data in the SQLite store of builds before this one, for the launch before and after.
    private static func sqlite(scale: Int, folder: URL) -> [String] {
        let clock = ContinuousClock()
        let url = folder.appending(path: "benchmark-\(scale).store")
        let files = FileManager.default
        defer { for suffix in ["", "-wal", "-shm"] { try? files.removeItem(atPath: url.path + suffix) } }
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let configuration = ModelConfiguration(schema: BrowserStore.schema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: BrowserStore.schema, configurations: configuration)
            let context = ModelContext(container)
            var generator = Generator(seed: UInt64(scale))
            fill(sqliteSink: context, visits: 10_000 * scale, tabs: 50 * scale, videos: 300 * scale, with: &generator)
            try context.save()
            let bytes = ["", "-wal"].reduce(0) {
                $0 + ((try? files.attributesOfItem(atPath: url.path + $1)[.size] as? Int) ?? 0)
            }
            var second: ModelContainer?
            let open = clock.measure {
                second = try? ModelContainer(for: BrowserStore.schema, configurations: configuration)
                _ = try? second.map { try ModelContext($0).fetchCount(FetchDescriptor<TabRecord>()) }
            }
            let queries = clock.measure {
                guard let second else { return }
                let context = ModelContext(second)
                _ = try? context.fetch(FetchDescriptor<TabRecord>(sortBy: [SortDescriptor(\.position)]))
                var top = FetchDescriptor<VisitRecord>(sortBy: [
                    SortDescriptor(\.visitCount, order: .reverse), SortDescriptor(\.lastVisited, order: .reverse),
                ])
                top.fetchLimit = 200
                _ = try? context.fetch(top)
            }
            return [
                "\(scale)x SQLite store (before): \(bytes / 1024) KB file, open \(ms(open)), first queries \(ms(queries))"
            ]
        } catch {
            return ["\(scale)x SQLite store (before) did not open: \(error)"]
        }
    }

    private static func fill(
        sqliteSink context: ModelContext, visits: Int, tabs: Int, videos: Int, with generator: inout Generator
    ) {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for n in 0..<visits {
            let url = generator.page()
            context.insert(
                VisitRecord(
                    number: n + 1, key: url.normalizedForComparison, address: url.absoluteString,
                    title: generator.title(), lastVisited: start + Double(n * 97), visitCount: 1 + generator.next(9)))
        }
        for n in 0..<tabs {
            let record = TabRecord(id: UUID())
            record.address = generator.page().absoluteString
            record.title = generator.title()
            record.position = n
            let pages = (0..<(1 + generator.next(20))).map { _ in generator.page().absoluteString }
            record.historyState = try? NSKeyedArchiver.archivedData(withRootObject: pages, requiringSecureCoding: true)
            context.insert(record)
        }
        for n in 0..<videos {
            let page = generator.page()
            let record = ResumeRecord(
                key: page.absoluteString + "\nvideo.example/\(n).mp4", position: 60, updated: start)
            record.pageAddress = page.absoluteString
            record.title = generator.title()
            context.insert(record)
        }
    }

    private static func ms(_ duration: Duration) -> String {
        let value = Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
        return String(format: "%.1f ms", value)
    }

    /// Repeatable made-up pages and titles: words, a pool of hosts with a few common ones, numbered
    /// paths and some query strings.
    struct Generator {
        private var state: UInt64
        private static let words = """
            news world sport video music film review guide best how what new top home live today time
            weather recipe travel city game update story photo series season episode watch learn about
            market price history science health tech apple tv streaming football league match result
            """.split(whereSeparator: \.isWhitespace).map(String.init)

        init(seed: UInt64) { state = 0x9E37_79B9_7F4A_7C15 &* (seed + 1) }

        mutating func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(max(1, bound)))
        }

        mutating func word() -> String { Self.words[next(Self.words.count)] }

        mutating func page() -> URL {
            // A few hosts take most visits, as in a real history.
            let host = next(4) == 0 ? "site\(next(1_500)).example" : "popular\(next(30)).example"
            var path = "/\(word())/\(word())-\(word())-\(next(100_000))"
            if next(3) == 0 { path += "?id=\(next(1_000_000))&ref=\(word())" }
            // Letters, digits and the URL's own punctuation only: it always parses.
            return URL(string: "https://\(next(2) == 0 ? "www." : "")\(host)\(path)") ?? URL(filePath: "/")
        }

        mutating func title() -> String {
            (0..<(3 + next(6))).map { _ in word().capitalized }.joined(separator: " ") + " - Site \(next(30))"
        }
    }
}
