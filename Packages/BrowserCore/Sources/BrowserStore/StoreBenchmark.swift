//
//  StoreBenchmark.swift
//  BrowserStore
//
//  Sizes and times of the plain store for made-up profiles: what `-WBStoreBenchmark YES` logs on
//  the simulator and the TV, and what `StoreBenchmarkTests` prints (docs/storage.md, Measured).
//  History at its cap of 5,000 pages is encoded and decoded on its own, hot's 250 pages with each
//  codec, then a realistic and a heavy profile are written and each suite's size read back, with
//  the launch with and without cold, a merge, and the tabs' and positions' encodes. The data is synthetic (words, a pool
//  of hosts, numbered paths), so its sizes are an estimate: real addresses and titles compressed
//  somewhat better in the coordinator's measurement on 2026-11-10.
//

import BrowserCore
import Foundation

@MainActor public enum StoreBenchmark {
    /// A made-up profile.
    public struct Profile: Sendable {
        public var name: String
        public var bookmarks: Int
        public var pages: Int
        public var tabs: Int
        /// Pages behind each tab in its Back and Forward list, at most.
        public var tabDepth: Int
        public var videos: Int
        public var subtitleFiles: Int
        /// Bytes of add-on values, as JSON text.
        public var addOnBytes: Int

        public static let realistic = Profile(
            name: "realistic", bookmarks: 300, pages: 2_000, tabs: 12, tabDepth: 8, videos: 60, subtitleFiles: 2,
            addOnBytes: 20 * 1024)
        public static let heavy = Profile(
            name: "heavy", bookmarks: 3_000, pages: 5_000, tabs: 60, tabDepth: 30, videos: 500, subtitleFiles: 20,
            addOnBytes: 300 * 1024)
    }

    /// A line per measurement, in order. `prefix` names throwaway suites, emptied before and after.
    public static func run(prefix: String, profiles: [Profile] = [.realistic, .heavy]) -> [String] {
        var lines = historyTimes()
        lines.append(contentsOf: hotTimes())
        for profile in profiles { lines.append(contentsOf: sizes(profile, prefix: prefix)) }
        return lines
    }

    /// Encoding and decoding history at its cap, five times each, the median.
    static func historyTimes() -> [String] {
        var generator = Generator(seed: 1)
        let rows = (0..<BrowserStore.maxHistoryPages).map { n in
            VisitRow(
                address: generator.page().absoluteString, title: generator.title(), seconds: 800_000_000 + n * 97,
                count: 1 + generator.next(9), sequence: n + 1)
        }
        var json = Data()
        var blob = Data()
        let encode = median {
            json = (try? StoredList.json(rows, version: ChurnList.version)) ?? Data()
            blob = CompactBlob.encode(json, codec: .lzma, key: ChurnList.history.rawValue)
        }
        let jsonOnly = median { _ = try? StoredList.json(rows, version: ChurnList.version) }
        var decoded = 0
        let decode = median {
            if case .success(let list) = BrowserStore.decode(blob, key: ChurnList.history.rawValue, as: VisitRow.self) {
                decoded = list.r.count
            }
        }
        return [
            "history \(rows.count) pages: \(json.count / 1024) KB of JSON, \(blob.count / 1024) KB stored; "
                + "encode \(ms(encode)) (JSON alone \(ms(jsonOnly))), decode \(ms(decode)) (\(decoded) rows)"
        ]
    }

    /// Hot at its merge point: 250 pages encoded as JSON, then compressed with each codec hot could
    /// use (LZ4 is not a `CompactBlob` codec, so it is timed as Apple's compression alone), and the
    /// stored blob decoded as an open decodes it, rows made ready for search included.
    static func hotTimes() -> [String] {
        var generator = Generator(seed: 3)
        let rows = (0..<250).map { n in
            VisitRow(
                address: generator.page().absoluteString, title: generator.title(), seconds: 800_000_000 + n * 97,
                count: 1 + generator.next(9), sequence: n + 1)
        }
        let key = HotList.hot.rawValue
        var json = Data()
        let jsonTime = median { json = (try? StoredList.json(rows, version: ChurnList.version)) ?? Data() }
        var lines = ["hot 250 pages: JSON \(json.count) bytes in \(ms(jsonTime))"]
        let codecs: [(String, NSData.CompressionAlgorithm?)] = [
            ("none", nil), ("lz4", .lz4), ("lzfse", .lzfse), ("lzma", .lzma),
        ]
        for (name, algorithm) in codecs {
            var bytes = json.count
            let time = median {
                guard let algorithm else { return }
                bytes = ((try? (json as NSData).compressed(using: algorithm)) as Data?)?.count ?? 0
            }
            lines.append("hot 250 pages, \(name): \(bytes) bytes, compress \(ms(time))")
        }
        var blob = Data()
        let write = median {
            blob = (try? BrowserStore.hotBlob(rows, share: HotList.hot.share).0) ?? Data()
        }
        let read = median { _ = BrowserStore.decode(blob, key: key, as: VisitRow.self) }
        lines.append(
            "hot 250 pages as stored (\(HotList.codec)): \(blob.count) bytes; encode with JSON \(ms(write)), "
                + "decode \(ms(read))")
        return lines
    }

    /// Fills a profile into throwaway suites, writes it, and reads back each suite's size.
    static func sizes(_ profile: Profile, prefix: String) -> [String] {
        let suites = BrowserStore.Suites(
            churn: prefix + ".churn", hot: prefix + ".hot", addOnData: prefix + ".addondata")
        let keepName = prefix + ".keep"
        func clear() {
            for name in [suites.churn, suites.hot, suites.addOnData, keepName] {
                UserDefaults.standard.removePersistentDomain(forName: name)
            }
        }
        clear()
        defer { clear() }
        var generator = Generator(seed: 2)
        let store = BrowserStore.open(suites: suites)
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let fill = ContinuousClock().measure {
            for n in 0..<profile.pages {
                store.recordVisit(title: generator.title(), url: generator.page(), at: start + Double(n * 97))
            }
            var tabs: [SavedSession.Tab] = []
            for n in 0..<profile.tabs {
                let pages = (0..<(1 + generator.next(profile.tabDepth))).map { _ in generator.page().absoluteString }
                let state = try? NSKeyedArchiver.archivedData(withRootObject: pages, requiringSecureCoding: true)
                let webKit = "8625.2.8.13.1 Version 27.2 (Build 24K150)"
                tabs.append(
                    SavedSession.Tab(
                        id: UUID(), url: generator.page(), title: generator.title(), opened: n,
                        history: state.map { TabHistory(state: $0, webKit: webKit) }))
            }
            store.saveSession(SavedSession(tabs: tabs, selected: tabs.last?.id))
            for n in 0..<profile.videos {
                let page = generator.page()
                let key = page.normalizedForComparison + "\nvideo.example/\(n).mp4"
                store.setPlaybackPosition(
                    Double(generator.next(7200)), forKey: key, page: page, title: generator.title(), duration: 7200,
                    at: start + Double(n))
                store.setSubtitleDelay(0.5, forKey: key, at: start + Double(n))
            }
            for n in 0..<profile.subtitleFiles {
                let cues = (0..<1_200).map { index in
                    SubtitleCue(
                        start: Double(index) * 4, end: Double(index) * 4 + 3,
                        text: (0..<(4 + generator.next(8))).map { _ in generator.word() }.joined(separator: " "))
                }
                store.setSubtitleFile(SubtitleFile.Entry(name: "film-\(n).srt", cues: cues), forKey: "film-\(n)")
            }
            var written = 0
            var owner = 0
            var key = 0
            while written < profile.addOnBytes, owner < 40 {
                let value = "{\"settings\":\"" + (0..<200).map { _ in generator.word() }.joined(separator: " ") + "\"}"
                key += 1
                if store.setScriptValue(value, forKey: "k\(key)", owner: "extension:bench\(owner)") {
                    written += value.utf8.count
                } else {
                    owner += 1
                }
            }
        }
        let write = ContinuousClock().measure { store.flush() }
        // The tabs and the positions as their writes encode them, at this profile's size.
        let tabRows = store.tabRows
        let positionRows = store.positions
        let tabsEncode = median { _ = try? BrowserStore.sessionBlob(tabRows, share: ChurnList.tabs.share) }
        let positionsEncode = median {
            _ = try? BrowserStore.rowsJob("positions", 0, ChurnList.positions.share, positionRows).encode()
        }
        let marks = (0..<profile.bookmarks).map { n in
            BackupBookmark(
                id: BookmarkID.uuid(n + 1), title: generator.title(), url: generator.page(), isFavorite: n < 12,
                dateAdded: start + Double(n))
        }
        let keep = KeepDefaults(suite: keepName, copyFile: nil)
        let bookmarksSaved = keep?.save(BookmarkRows.encode(marks), forKey: "library.bookmarks") ?? false
        var reopened: BrowserStore?
        let open = ContinuousClock().measure { reopened = BrowserStore.open(suites: suites) }
        let hotPages = reopened?.visits.count ?? 0
        let launchDecodes = reopened?.coldDecodes ?? 0
        let history = ContinuousClock().measure { _ = reopened?.historyCount() }
        // A merge: hot filled to its merge point with new pages (cold already read), then written.
        var merged = ""
        if let reopened, reopened.visits.count >= reopened.keepAfterMerge {
            let pages = reopened.mergeAt - reopened.hotRows().count
            for n in 0..<max(0, pages) {
                reopened.recordVisit(title: generator.title(), url: generator.page(), at: start + Double(900_000 + n))
            }
            let mergeTime = ContinuousClock().measure { reopened.flush() }
            merged =
                "; a merge of \(max(0, pages)) new pages (cold read) written in \(ms(mergeTime)), hot then "
                + "\(reopened.hotRows().count) pages"
        }
        func kilobytes(_ name: String) -> Int { (StoreSuite.measuredBytes(ofSuite: name) + 1023) / 1024 }
        func listed(_ keep: (String) -> Bool) -> String {
            store.storedSizes.filter { keep($0.key) }.sorted { $0.key < $1.key }
                .map { "\($0.key) \(($0.value + 1023) / 1024) KB" }.joined(separator: ", ")
        }
        let lists = listed { ChurnList(rawValue: $0) != nil }
        let hotLists = listed { HotList(rawValue: $0) != nil }
        return [
            "\(profile.name): \(store.historyCount()) pages, \(profile.tabs) tabs, \(store.playbackPositionCount()) "
                + "positions, \(store.subtitleFileCount()) subtitle files, \(profile.bookmarks) bookmarks; "
                + "filled in \(ms(fill)), written in \(ms(write))",
            "\(profile.name) suites as plists: churn \(kilobytes(suites.churn)) KB (\(lists)), hot "
                + "\(kilobytes(suites.hot)) KB (\(hotLists)), add-on data \(kilobytes(suites.addOnData)) KB, keep with the "
                + "bookmarks alone \(kilobytes(keepName)) KB" + (bookmarksSaved ? "" : " (bookmarks refused)"),
            "\(profile.name) encodes: tabs \(ms(tabsEncode)), positions \(ms(positionsEncode))",
            "\(profile.name) reopened in \(ms(open)) with \(hotPages) hot pages and \(launchDecodes) cold decodes, "
                + "all history \(ms(history)) more\(merged); \(reopened?.loadReport ?? "")",
        ]
    }

    private static func median(_ body: () -> Void) -> Duration {
        let clock = ContinuousClock()
        let times = (0..<5).map { _ in clock.measure(body) }.sorted()
        return times[2]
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
