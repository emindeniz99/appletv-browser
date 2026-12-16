//
//  BlocklistRefresh.swift
//  BrowserCore
//
//  When to fetch a list again, what a response means, and which converted JSON each compiled
//  list comes from. The rule throughout: a failure never takes blocking away. A list keeps its
//  last good text, a group keeps its last good JSON, and the JSON built into the app is the floor.
//

import Foundation

/// Turns the filter text of one group (lists joined, conditions and includes applied) into the
/// JSON WebKit compiles. On the TV and in the build it is SafariConverterLib
/// (`SafariListConverter` in BrowserBlocking, the owner's option A of 2026-11-07).
public protocol ListConverter: Sendable {
    func convert(_ text: String) async throws -> ConvertedRules
}

public struct ConvertedRules: Equatable, Sendable {
    public var json: String
    public var rules: Int
    /// Rules past WebKit's limit, left out.
    public var discarded: Int
    /// Lines the converter could not read or translate.
    public var errors: Int
    /// The rules WebKit cannot express (scriptlets, extended CSS), one per line, for the
    /// advanced-rule engine; empty when there are none.
    public var advanced: String
    public var advancedRules: Int

    public init(
        json: String, rules: Int, discarded: Int = 0, errors: Int = 0, advanced: String = "", advancedRules: Int = 0
    ) {
        self.json = json
        self.rules = rules
        self.discarded = discarded
        self.errors = errors
        self.advanced = advanced
        self.advancedRules = advancedRules
    }
}

/// The small per-list state kept in UserDefaults (`DefaultsBudget.blocklistState`): enough to
/// ask the server "anything new?" and to know when to ask. The text itself lives in Caches.
public struct ListFetchState: Codable, Equatable, Sendable {
    public var etag: String?
    public var lastModified: String?
    public var version: String?
    /// The last 200 or 304.
    public var lastSuccess: Date?
    /// The last request, whatever came of it.
    public var lastAttempt: Date?
    /// From the list's `! Expires:` line.
    public var expires: TimeInterval?
    /// The last request failed because the server offers only TLS 1.0 or 1.1 (`TLSFloor`); nil
    /// after any other outcome.
    public var oldTLS: Bool?

    public init(
        etag: String? = nil, lastModified: String? = nil, version: String? = nil, lastSuccess: Date? = nil,
        lastAttempt: Date? = nil, expires: TimeInterval? = nil
    ) {
        self.etag = etag
        self.lastModified = lastModified
        self.version = version
        self.lastSuccess = lastSuccess
        self.lastAttempt = lastAttempt
        self.expires = expires
    }
}

public enum BlocklistRefresh {
    /// When neither the list nor the catalog says.
    public static let defaultInterval: TimeInterval = 4 * 86_400
    /// After a failed fetch, the next try waits this long (or the list's own interval, if shorter).
    public static let retryAfterFailure: TimeInterval = 3_600
    /// A list larger than this is refused: EasyList is about 2 MB.
    public static let maxListBytes = 10 * 1024 * 1024
    /// A catalog larger than this is refused: both are under 100 KB.
    public static let maxCatalogBytes = 1024 * 1024

    public enum Decision: Equatable, Sendable {
        case keep
        /// Fetch, sending the validators when there is a cached copy to fall back on.
        case fetch(ifNoneMatch: String?, ifModifiedSince: String?)
    }

    /// Whether to fetch a list now. `baseline` is when the copy the app has was fetched (the
    /// bundled one's build date) for a list never fetched on the device. `override` replaces
    /// every interval (a debug launch argument).
    public static func decide(
        _ state: ListFetchState?, baseline: Date?, hasCachedText: Bool, catalogInterval: TimeInterval?,
        override: TimeInterval? = nil, now: Date
    ) -> Decision {
        let interval = override ?? state?.expires ?? catalogInterval ?? defaultInterval
        let last = state?.lastSuccess ?? baseline
        if let attempt = state?.lastAttempt, attempt > (last ?? .distantPast),
            now.timeIntervalSince(attempt) < min(retryAfterFailure, interval)
        {
            return .keep
        }
        if let last, now.timeIntervalSince(last) < interval { return .keep }
        guard hasCachedText else { return .fetch(ifNoneMatch: nil, ifModifiedSince: nil) }
        return .fetch(ifNoneMatch: state?.etag, ifModifiedSince: state?.lastModified)
    }

    public enum Response: Sendable {
        case notModified
        case ok(body: Data, etag: String?, lastModified: String?)
        /// No answer, an HTTP error, or a body past the size cap, with why for the diagnostics
        /// log ("HTTP 404", "2048 KB, over the 1024 KB cap", the URL error).
        case failed(String)
        /// The server offers only TLS 1.0 or 1.1, below URLSession's minimum (`TLSFloor`).
        case oldTLS
    }

    public enum Result: Equatable, Sendable {
        /// Keep using the cached text (a 304, or the same bytes again).
        case unchanged
        /// New text to convert and compile.
        case changed(String)
        /// Keep using what there is; why, for the diagnostics log.
        case failed(String)
    }

    /// What a response means, and the state to keep. `cachedDigest` is the SHA-256 of the
    /// cached text, if any: a 200 with the same bytes is not a change.
    public static func apply(
        _ response: Response, to state: ListFetchState?, cachedDigest: String?, maxBytes: Int = maxListBytes,
        now: Date
    ) -> (state: ListFetchState, result: Result) {
        var state = state ?? ListFetchState()
        state.lastAttempt = now
        state.oldTLS = nil
        switch response {
        case .failed(let reason):
            return (state, .failed(reason))
        case .oldTLS:
            state.oldTLS = true
            return (state, .failed(TLSFloor.reason))
        case .notModified:
            guard cachedDigest != nil else { return (state, .failed("304 with no cached copy")) }
            state.lastSuccess = now
            return (state, .unchanged)
        case .ok(let body, let etag, let lastModified):
            guard body.count <= maxBytes else {
                return (state, .failed("\(size(body.count)), over the \(size(maxBytes)) cap"))
            }
            guard let text = String(data: body, encoding: .utf8) else { return (state, .failed("not UTF-8")) }
            guard looksLikeFilterList(text) else {
                return (state, .failed("not a filter list (\(size(body.count)))"))
            }
            state.lastSuccess = now
            state.etag = etag
            state.lastModified = lastModified
            state.version =
                FilterListText.header("Version", in: text) ?? FilterListText.header("Last modified", in: text)
            state.expires = FilterListText.expiry(in: text)
            if RuleListIdentifier.sha256(body) == cachedDigest { return (state, .unchanged) }
            return (state, .changed(text))
        }
    }

    /// One GET over `session` (the app's ephemeral one: no cookies, no cache, no credentials),
    /// stopped at `maxBytes` (`CappedFetch`, which reads the network's chunks: an async byte
    /// sequence read one byte at a time took 39 s for EasyList's 2 MB on the TV). HTTPS only, but
    /// for a list added by address (`isCustom`), which may also be plain HTTP to the device's own
    /// loopback (`CustomBlocklists.isSecure`). The rule holds for every redirect too (`allows`).
    public static func fetch(
        _ url: URL, session: URLSession, serviceType: URLRequest.NetworkServiceType = .default,
        ifNoneMatch: String? = nil, ifModifiedSince: String? = nil, maxBytes: Int, isCustom: Bool = false
    ) async -> Response {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.networkServiceType = serviceType
        if let ifNoneMatch { request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match") }
        if let ifModifiedSince { request.setValue(ifModifiedSince, forHTTPHeaderField: "If-Modified-Since") }
        do {
            let (body, response) = try await CappedFetch.data(
                for: request, session: session, maxBytes: maxBytes, onlyTo: { allows($0, isCustom: isCustom) })
            guard let http = response as? HTTPURLResponse else { return .failed("not an HTTP response") }
            if http.statusCode == 304 { return .notModified }
            guard http.statusCode == 200 else { return .failed("HTTP \(http.statusCode)") }
            return .ok(
                body: body, etag: http.value(forHTTPHeaderField: "ETag"),
                lastModified: http.value(forHTTPHeaderField: "Last-Modified"))
        } catch CappedFetch.Failure.tooLarge {
            return .failed("over the \(maxBytes / 1024) KB cap")
        } catch CappedFetch.Failure.refused(let address) {
            let what = isCustom ? "not HTTPS or loopback HTTP" : "not HTTPS"
            return .failed(address == url ? "its address is \(what)" : "it redirected to an address that is \(what)")
        } catch let error as URLError {
            // URLSession's text for it says only "A TLS error caused the secure connection to fail."
            if TLSFloor.isServerTooOld(error) { return .oldTLS }
            return .failed("URL error \(error.code.rawValue) (\(error.localizedDescription))")
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Whether a list, a catalog or an `!#include` file may come from `url`, the address asked for
    /// and each redirect's: https, and for a list added by address also plain http to the device's
    /// own loopback (`CustomBlocklists.isSecure`). A list's trusted scriptlets run as page code, so
    /// nobody on the network path may write one.
    public static func allows(_ url: URL, isCustom: Bool) -> Bool {
        isCustom ? CustomBlocklists.isSecure(url) : url.scheme?.lowercased() == "https"
    }

    /// A size for the diagnostics log: bytes below 1 KB, whole KB above.
    static func size(_ bytes: Int) -> String {
        bytes < 1024 ? "\(bytes) bytes" : "\(bytes / 1024) KB"
    }

    /// A captive portal or an error page answers 200 with HTML; a filter list has rules, or
    /// `!#include` lines that bring them (Web Annoyances Ultralist has nothing else), and no
    /// markup at the start.
    public static func looksLikeFilterList(_ text: String) -> Bool {
        let start = text.prefix(512).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !start.hasPrefix("<"), !start.hasPrefix("{") else { return false }
        return FilterListText.ruleCount(in: text) > 0
            || FilterListText.evaluate(text).contains { if case .include = $0 { true } else { false } }
    }
}

/// Where a compiled list's JSON comes from.
public struct GroupSource: Equatable, Sendable {
    public enum Origin: Equatable, Sendable {
        /// Converted on this device from refreshed lists.
        case updated
        /// Built into the app.
        case bundled
    }

    public var group: String
    public var listIDs: [String]
    public var sha256: String
    public var rules: Int
    public var origin: Origin
    /// SHA-256 of the group's advanced rules (`ConvertedRules.advanced`); nil when it has none.
    public var advancedSHA256: String?
    /// The lists a hosts group was pruned against (`BlocklistGroup.prunedAgainst`).
    public var prunedAgainst: [String]
    /// The lists whose trusted rules were kept (`BlocklistGroup.trustedLists`).
    public var trustedLists: [String]
    /// My Filters' exceptions, appended to this JSON when it compiles (`ExceptionTail.apply`).
    /// Never stored with a group: the plan adds it for the profile whose rules they are.
    public var tail: ExceptionTail?
    /// For My Filters' own group: the exceptions it hands the other groups.
    public var exceptions: ExceptionTail?

    public init(
        group: String, listIDs: [String], sha256: String, rules: Int, origin: Origin, advancedSHA256: String? = nil,
        prunedAgainst: [String] = [], trustedLists: [String] = [], tail: ExceptionTail? = nil,
        exceptions: ExceptionTail? = nil
    ) {
        self.group = group
        self.listIDs = listIDs
        self.sha256 = sha256
        self.rules = rules
        self.origin = origin
        self.advancedSHA256 = advancedSHA256
        self.prunedAgainst = prunedAgainst
        self.trustedLists = trustedLists
        self.tail = tail
        self.exceptions = exceptions
    }

    /// The compiled list's name: after the JSON's digest, and with a tail after both digests, so
    /// the same JSON with other exceptions compiles under another name.
    public var identifier: String {
        guard let tail else { return baseIdentifier }
        return RuleListIdentifier.make(
            group: group, digest: RuleListIdentifier.sha256(Data((sha256 + "+" + tail.sha256).utf8)))
    }

    /// The name of the JSON without a tail: what its files in Caches are named after.
    public var baseIdentifier: String { RuleListIdentifier.make(group: group, digest: sha256) }

    /// Whether this JSON was made from exactly what `group` is: its name, its lists and, for the
    /// hosts group, the lists it was pruned against, for the custom group the lists whose trusted
    /// rules it kept. Profiles whose groups match the same source share its compiled list.
    public func matches(_ group: BlocklistGroup) -> Bool {
        self.group == group.name && listIDs == group.listIDs && prunedAgainst == group.prunedAgainst
            && trustedLists == group.trustedLists
    }
}

public enum BlocklistPlan {
    public struct Entry: Equatable, Sendable {
        public var group: BlocklistGroup
        /// To try in order: the first that compiles is used. Empty when nothing matches yet.
        public var candidates: [GroupSource]
        /// The JSON in use was built from other lists than the ones on now (a list was turned on
        /// or off), and nothing on the device can convert the new set yet.
        public var isApproximate: Bool
    }

    /// For each wanted group, the JSON to compile: one converted on the device from exactly its
    /// lists, else the bundled one built from exactly its lists, else, with a note, the bundled
    /// group of the same name (it blocks what it was built with, until a converter makes the
    /// new set). `updated` holds the last good JSON per group, which a failed refresh never
    /// replaces; `bundled` comes from the manifest.
    public static func entries(
        wanted: [BlocklistGroup], updated: [GroupSource], bundled: [GroupSource]
    ) -> [Entry] {
        wanted.map { group in
            var candidates = updated.filter { $0.matches(group) } + bundled.filter { $0.matches(group) }
            let isApproximate = candidates.isEmpty
            if isApproximate { candidates = bundled.filter { $0.group == group.name } }
            return Entry(group: group, candidates: candidates, isApproximate: isApproximate && !candidates.isEmpty)
        }
    }

    /// Whether the TV must convert `group` itself: neither a group converted here nor one built
    /// into the app was made from exactly its lists (a list was turned on or off), or one of its
    /// lists has new text that no conversion has taken in yet (`unconverted`, which keeps a list
    /// whose conversion failed until one succeeds). Every other group already has its JSON.
    public static func needsConversion(
        _ group: BlocklistGroup, updated: [GroupSource], bundled: [GroupSource], unconverted: Set<String>
    ) -> Bool {
        conversionReason(group, updated: updated, bundled: bundled, unconverted: unconverted) != nil
    }

    /// Why `needsConversion` picks `group`, for the diagnostics log; nil when it does not.
    public static func conversionReason(
        _ group: BlocklistGroup, updated: [GroupSource], bundled: [GroupSource], unconverted: Set<String>
    ) -> String? {
        let exact = (updated + bundled).contains { $0.matches(group) }
        let waiting = group.listIDs.filter(unconverted.contains)
        let reasons =
            (exact
                ? []
                : [
                    "no JSON made from exactly its lists" + (group.prunedAgainst.isEmpty ? "" : " and pruning")
                        + (group.trustedLists.isEmpty ? "" : " and trusted rules")
                ])
            + (waiting.isEmpty ? [] : ["new text in \(waiting.joined(separator: ", "))"])
        return reasons.isEmpty ? nil : reasons.joined(separator: "; ")
    }

    /// The compiled lists to attach before anything compiles, so pages are never unblocked while
    /// a group's new JSON compiles (owner, 2026-11-08: a new build left the TV without blocking
    /// for 8 minutes). For each wanted group that nothing is attached to and whose candidates the
    /// store does not have, the newest list of ours the store keeps for that group name: the one
    /// the last run used. The store removes it only after the new one is in, and a relaunch in
    /// between finds it again. A group the store has a candidate for gets that one at once anyway.
    /// `store` is every identifier in the store with its file's date, when known. With profiles,
    /// the store also holds other profiles' lists of the same name: a list in `claimed` (one another
    /// profile uses now) is taken only when the store has no other, so a profile coming back gets
    /// its own old list first (`BlocklistSharing`).
    public static func previousLists(
        for entries: [Entry], attached: Set<String>, store: [(identifier: String, modified: Date?)],
        claimed: Set<String> = []
    ) -> [String: String] {
        let available = Set(store.map(\.identifier))
        var result: [String: String] = [:]
        for entry in entries where !attached.contains(entry.group.name) {
            guard !entry.candidates.contains(where: { available.contains($0.identifier) }) else { continue }
            let older = store.filter { RuleListIdentifier.group(of: $0.identifier) == entry.group.name }
            let newest = older.max { a, b in
                (claimed.contains(a.identifier) ? 0 : 1, a.modified ?? .distantPast, a.identifier)
                    < (claimed.contains(b.identifier) ? 0 : 1, b.modified ?? .distantPast, b.identifier)
            }
            if let newest { result[entry.group.name] = newest.identifier }
        }
        return result
    }

    /// The order to compile in. Groups with nothing attached come first, so a first install (or
    /// a purged Caches) blocks something within seconds instead of after the largest group; then
    /// the groups an older list covers meanwhile. Within each, the smaller group first: its
    /// compile is shorter, so protection arrives sooner. Ties keep the plan's order.
    public static func compileOrder(_ entries: [Entry], attached: Set<String>) -> [Entry] {
        entries.enumerated().sorted { a, b in
            let left = (attached.contains(a.element.group.name) ? 1 : 0, rules(a.element), a.offset)
            let right = (attached.contains(b.element.group.name) ? 1 : 0, rules(b.element), b.offset)
            return left < right
        }.map(\.element)
    }

    private static func rules(_ entry: Entry) -> Int {
        entry.candidates.first?.rules ?? entry.group.estimatedRules
    }
}

/// Time the app was suspended, found from the gaps between the ticks of a timer that runs
/// every 100 ms. tvOS suspends an app some time after it leaves the front (at once, or when its
/// background task runs out), and nothing runs then, WebKit's compiles included, while a
/// monotonic clock keeps counting. A compile that started at launch as the app went to the
/// background was logged as 482 s on the TV, about 470 s of it suspended. Time in the
/// background is not suspension by itself: in the simulator, four groups compiled in the
/// background task's time. Durations subtract only the gaps.
public struct SuspendedTime: Sendable {
    /// A gap this long between ticks is time the process did not run. The main thread is
    /// never busy that long (the system's watchdog would end the app first).
    public static let gap: Duration = .seconds(3)

    private var last: ContinuousClock.Instant?
    public private(set) var total: Duration = .zero

    public init() {}

    public mutating func tick(at instant: ContinuousClock.Instant) {
        if let last, instant - last >= Self.gap { total += instant - last }
        last = instant
    }
}
