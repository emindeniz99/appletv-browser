//
//  ContentBlocker.swift
//  Browser
//
//  Ad and tracker blocking with WebKit content rule lists. The block lists come in a few
//  compiled lists ("groups", see BlocklistGrouping in BrowserCore), each named after its group
//  and a digest of its JSON. A launch looks each name up in the store and compiles only on a
//  miss, so an unchanged list costs nothing; a changed one compiles under its new name, live
//  web views take it, and only then does the old name leave the store. Every web view attaches
//  every compiled group while "Block Ads & Trackers" is on, normal and private alike, except on a
//  site the user turned blocking off for (in a private tab, for private tabs only and until the
//  last one closes). Blocked loads never leave the TV.
//
//  The tvOS SDK does not list WKContentRuleListStore, so it is looked up at run time. Without
//  it there is no blocking and no fallback: Settings says so instead of pretending.
//

import BrowserCore
import Foundation

extension Notification.Name {
    /// Posted when a compiled list arrives or goes, the setting changes, or a site's blocking
    /// is turned off or on.
    static let contentBlockerDidChange = Notification.Name("ContentBlockerDidChange")
}

/// A WebKit object handed from a completion handler back to the main actor. WebKit calls the
/// content rule list store's handlers on the main thread, so it never crosses threads.
private struct MainThreadValue<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

enum ContentBlocker {

    /// A group as compiled in this run.
    struct CompiledGroup {
        var group: BlocklistGroup
        var source: GroupSource
        var list: WebKitContentRuleList
        /// Seconds the compile took in this run; nil when the store already had it.
        var compileSeconds: Double?
    }

    /// What became of a wanted group, for Settings.
    struct Outcome: Identifiable {
        var group: BlocklistGroup
        var source: GroupSource?
        var compileSeconds: Double?
        /// Nothing to compile yet (a group of lists the app was not built with), or every
        /// candidate failed to compile.
        var failure: Failure?
        var id: String { group.name }

        enum Failure { case notConverted, didNotCompile }
    }

    /// True when this WebKit has a content rule list store, and web views can take a list.
    static var isSupported: Bool { WebKitRuntime.contentRuleListStore != nil }

    /// Whether web views should attach the lists (the user's setting).
    static var isEnabled = true {
        didSet {
            guard isEnabled != oldValue else { return }
            NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
        }
    }

    /// The compiled groups in the order web views attach them.
    private(set) static var compiled: [CompiledGroup] = []

    /// The lists to attach right now: empty while the first compile runs, when blocking is off,
    /// and when the store is missing.
    static var activeRuleLists: [WebKitContentRuleList] { isEnabled ? compiled.map(\.list) : [] }

    // MARK: Sites with blocking off

    private static let offSitesKey = "blocking.offSites"

    /// Sites the user turned blocking off for ("Blocking on This Site") in normal tabs, in
    /// UserDefaults. A private tab's choices live in `PrivateSession` instead.
    private(set) static var offSites: BlockingOffSites = {
        guard let data = UserDefaults.standard.data(forKey: offSitesKey),
            let sites = try? JSONDecoder().decode(BlockingOffSites.self, from: data)
        else { return BlockingOffSites() }
        return sites
    }()

    static func isBlockingOff(for url: URL?, isPrivate: Bool) -> Bool {
        PrivateSession.choices.isOff(.blocking, for: url, saved: offSites, isPrivate: isPrivate)
    }

    /// Turns blocking off or on for the site of `url`. A normal tab's choice is written to
    /// UserDefaults; a private tab's stays in memory, for private tabs only (`PrivateSession`).
    static func setBlocking(_ on: Bool, for url: URL?, isPrivate: Bool) {
        if isPrivate {
            PrivateSession.choices.set(.blocking, off: !on, for: url)
        } else {
            offSites.set(!on, for: url)
            UserDefaults.standard.set(try? JSONEncoder().encode(offSites), forKey: offSitesKey)
        }
        NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
    }

    /// Clear History, and so Reset Everything: the list names sites the user visited.
    static func clearOffSites() {
        offSites = BlockingOffSites()
        UserDefaults.standard.removeObject(forKey: offSitesKey)
        NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
    }

    // MARK: The store

    /// The compiled lists live in Caches. WebKit's default store (under Library/WebKit) fails
    /// to compile on an Apple TV ("Unspecified error during compile", tvOS 27.2) while it works
    /// in the simulator; a store in Caches works on both. A purge costs one compile per group.
    static var storeURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ContentRuleLists", isDirectory: true)
    }

    private static let store: WebKitContentRuleListStore? = {
        guard let storeClass = WebKitRuntime.contentRuleListStore, let storeURL else { return nil }
        return storeClass.store(with: storeURL)
    }()

    private static var cache: WebKitContentRuleListCache? {
        WebKitRuntime.canCacheRuleLists ? (store as AnyObject?) as? WebKitContentRuleListCache : nil
    }

    /// Deletes what compiles cut short by the app's end left behind, in the store's folder and in
    /// tmp. Run once at launch, before anything compiles.
    static func sweepOrphans() {
        let fileManager = FileManager.default
        var removed: [String] = []
        if let storeURL, let names = try? fileManager.contentsOfDirectory(atPath: storeURL.path) {
            for name in RuleListIdentifier.orphanFiles(inStore: names)
            where (try? fileManager.removeItem(at: storeURL.appendingPathComponent(name))) != nil {
                removed.append(name)
            }
        }
        let tmp = fileManager.temporaryDirectory
        if let names = try? fileManager.contentsOfDirectory(atPath: tmp.path) {
            for name in RuleListIdentifier.orphanFiles(inTemporary: names)
            where (try? fileManager.removeItem(at: tmp.appendingPathComponent(name))) != nil {
                removed.append(name)
            }
        }
        if !removed.isEmpty {
            Diagnostics.log(
                .engine, "Removed \(removed.count) unfinished block list compiles: \(removed.joined(separator: ", "))")
        }
    }

    // MARK: Compiling

    /// The update running now; the next one waits for it, so two never compile at once.
    private static var running: Task<[Outcome], Never>?

    /// Brings the compiled groups to `plan`. For each group the first candidate the store has, or
    /// that compiles, is used; `json` reads a candidate's JSON (off the main thread). A group
    /// whose candidates all fail keeps what it had. Live web views take each group as it is
    /// ready, and the store's old lists of ours go at the end.
    @discardableResult
    static func update(
        to plan: [BlocklistPlan.Entry], json: @escaping @Sendable (GroupSource) async throws -> String
    ) async -> [Outcome] {
        let previous = running
        let task = Task { () -> [Outcome] in
            _ = await previous?.value
            return await apply(plan, json: json)
        }
        running = task
        return await task.value
    }

    private static func apply(
        _ plan: [BlocklistPlan.Entry], json: @escaping @Sendable (GroupSource) async throws -> String
    ) async -> [Outcome] {
        guard let store else {
            return plan.map { Outcome(group: $0.group, failure: .didNotCompile) }
        }
        let footprintBefore = memoryFootprint()
        var outcomes: [Outcome] = []
        for entry in plan {
            if let current = compiled.first(where: { $0.group.name == entry.group.name }),
                let candidate = entry.candidates.first, current.source.identifier == candidate.identifier
            {
                outcomes.append(
                    Outcome(
                        group: entry.group, source: current.source, compileSeconds: current.compileSeconds))
                continue
            }
            guard !entry.candidates.isEmpty else {
                outcomes.append(Outcome(group: entry.group, failure: .notConverted))
                continue
            }
            var outcome = Outcome(group: entry.group, failure: .didNotCompile)
            for candidate in entry.candidates {
                guard let (list, seconds) = await load(candidate, store: store, json: json) else { continue }
                install(
                    CompiledGroup(
                        group: entry.group, source: candidate, list: list, compileSeconds: seconds))
                outcome = Outcome(
                    group: entry.group, source: candidate, compileSeconds: seconds)
                break
            }
            outcomes.append(outcome)
        }
        // Groups no longer wanted go; the rest keep the plan's order.
        let wanted = plan.map(\.group.name)
        let ordered = wanted.compactMap { name in compiled.first { $0.group.name == name } }
        if ordered.count != compiled.count || zip(ordered, compiled).contains(where: { $0.list !== $1.list }) {
            compiled = ordered
            NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
        }
        await removeStale()
        let rules = compiled.map(\.source.rules).reduce(0, +)
        Diagnostics.log(
            .memory,
            "Block lists ready: \(rules) rules in \(compiled.count) lists; app footprint \(memoryFootprint()) MB, "
                + "\(footprintBefore) MB before")
        return outcomes
    }

    /// The app's physical footprint in MB, as jetsam counts it.
    static func memoryFootprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    /// The compiled list for `source`: from the store when it has the name, else compiled now.
    private static func load(
        _ source: GroupSource, store: WebKitContentRuleListStore,
        json: @escaping @Sendable (GroupSource) async throws -> String
    ) async -> (WebKitContentRuleList, Double?)? {
        let identifier = source.identifier
        if let cache, let list = await lookUp(identifier, in: cache) {
            Diagnostics.log(.engine, "Block list \(source.group): \(source.rules) rules from the store")
            return (list, nil)
        }
        let text: String
        do {
            text = try await json(source)
        } catch {
            Diagnostics.log(.engine, "Block list \(source.group): reading its JSON failed: \(error)")
            return nil
        }
        let clock = ContinuousClock()
        let start = clock.now
        // WebKit calls back on the main thread, where this runs.
        let result: (WebKitContentRuleList?, NSError?) = await withCheckedContinuation { continuation in
            store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: text) { list, error in
                continuation.resume(returning: MainThreadValue((list, error as NSError?)))
            }
        }.value
        let elapsed = clock.now - start
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        guard let list = result.0 else {
            let error = result.1
            Diagnostics.log(
                .engine,
                "Compiling block list \(source.group) failed: \(error?.domain ?? "?") \(error?.code ?? 0) "
                    + "\(error?.userInfo ?? [:])")
            return nil
        }
        Diagnostics.log(
            .engine,
            "Block list \(source.group): compiled \(source.rules) rules in \(String(format: "%.1f", seconds)) s")
        return (list, seconds)
    }

    private static func lookUp(_ identifier: String, in cache: WebKitContentRuleListCache) async
        -> WebKitContentRuleList?
    {
        await withCheckedContinuation { continuation in
            cache.lookUpContentRuleList(forIdentifier: identifier) { list, _ in
                continuation.resume(returning: MainThreadValue(list))
            }
        }.value
    }

    /// Puts `group` in place of the group of the same name and tells live web views, which add
    /// the new list before they remove the old one: no load goes unblocked in between.
    private static func install(_ group: CompiledGroup) {
        if let index = compiled.firstIndex(where: { $0.group.name == group.group.name }) {
            compiled[index] = group
        } else {
            compiled.append(group)
        }
        NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
    }

    /// Removes our lists the store holds that no group uses now, the legacy single list included.
    private static func removeStale() async {
        guard let cache else { return }
        let identifiers: [String] = await withCheckedContinuation { continuation in
            cache.getAvailableContentRuleListIdentifiers { continuation.resume(returning: $0 ?? []) }
        }
        let keep = Set(compiled.map(\.source.identifier))
        for identifier in RuleListIdentifier.stale(identifiers, keeping: keep) {
            let error: NSError? = await withCheckedContinuation { continuation in
                cache.removeContentRuleList(forIdentifier: identifier) {
                    continuation.resume(returning: $0 as NSError?)
                }
            }
            Diagnostics.log(
                .engine,
                "Removed old block list \(identifier)" + (error.map { " (failed: \($0.domain) \($0.code))" } ?? ""))
        }
    }
}
