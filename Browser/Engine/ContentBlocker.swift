//
//  ContentBlocker.swift
//  Browser
//
//  Ad and tracker blocking with WebKit content rule lists. The block lists come in a few
//  compiled lists ("groups", see BlocklistGrouping in BrowserCore), each named after its group
//  and a digest of its JSON. A launch looks each name up in the store and compiles only on a
//  miss, so an unchanged list costs nothing; a changed one compiles under its new name while the
//  list the last run used stays attached (it is still in the store), live web views take the new
//  one, and only then does the old name leave the store. Every web view attaches
//  every compiled group while "Block Ads & Trackers" is on, normal and private alike, except on a
//  site the user turned blocking off for (in a private tab, for private tabs only and until the
//  last one closes). Blocked loads never leave the TV.
//
//  Each profile chooses its lists; the store is the device's. The lists attached are the active
//  profile's, and the store keeps every list any profile uses (`BlocklistSharing`), so profiles
//  with the same choices share one compiled set and a switch compiles only what no profile has.
//
//  The tvOS SDK does not list WKContentRuleListStore, so it is looked up at run time. Without
//  it there is no blocking and no fallback: Settings says so instead of pretending.
//

import BrowserCore
import BrowserStore
import Foundation
import UIKit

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

    /// A group's list attached in this run.
    struct CompiledGroup {
        var group: BlocklistGroup
        var identifier: String
        /// Nil for the list a previous run compiled, kept attached until the group's new list is in.
        var source: GroupSource?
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

    /// The lists to attach right now: empty when blocking is off, when the store is missing, and
    /// while the first compile after an install or a purge of Caches runs.
    static var activeRuleLists: [WebKitContentRuleList] { isEnabled ? compiled.map(\.list) : [] }

    /// The compiled lists attached now, by WebKit's identifier, with the lists each was made from,
    /// so a blocked page can name them (`PageBlocker`, C25).
    static var compiledLists: [PageBlocker.Compiled] {
        compiled.map { entry in
            PageBlocker.Compiled(
                identifier: entry.identifier, group: entry.group.name,
                listIDs: entry.source?.listIDs ?? entry.group.listIDs)
        }
    }

    // MARK: Sites with blocking off

    private static let offSitesKey = "blocking.offSites"

    /// Sites the user turned blocking off for ("Blocking on This Site") in normal tabs, in the
    /// profile's UserDefaults. A private tab's choices live in `PrivateSession` instead.
    private(set) static var offSites = storedOffSites()

    private static func storedOffSites() -> BlockingOffSites {
        ProfileStorage.current.defaults.storedList(forKey: offSitesKey) {
            ListJSON.decode(BlockingOffSites.self, from: $0)
        }
            ?? BlockingOffSites()
    }

    /// Another profile is active: its own list.
    static func reloadForProfile() { offSites = storedOffSites() }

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
            ProfileStorage.current.defaults.set(ListJSON.encode(offSites), forKey: offSitesKey)
        }
        NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
    }

    /// Clear History, and so Clear History & Website Data: the list names sites the user visited,
    /// and so do the advanced rules the guard stopped (`AdvancedBlocker.clearDisabled`).
    static func clearOffSites() {
        AdvancedBlocker.clearDisabled()
        offSites = BlockingOffSites()
        ProfileStorage.current.defaults.removeObject(forKey: offSitesKey)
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

    /// The update running now; the next one waits for it, so two never compile at once. WebKit
    /// runs every compile of the process on one queue anyway: six lists given at once, even to
    /// six store objects, took as long as one after another (14.6 against 16.1 s on a Mac).
    private static var running: Task<Update, Never>?

    /// What an update did: each wanted group's outcome, and for each profile (the active one
    /// first) the list of each group it uses from the store (`BlocklistSharing.Plan.chosen`),
    /// empty when the store cannot be listed.
    struct Update {
        var outcomes: [Outcome]
        var chosen: [[GroupSource?]]
    }

    /// Counts profile switches to another set of choices. An update started for the profile
    /// before stops at its next step, so the new profile's update does not wait behind compiles
    /// it has no use for (the compile WebKit is running finishes, and its list stays in the
    /// store for the profile that wants it).
    private static var generation = 0

    /// Another profile with other choices is active: the update for the old one stops.
    static func profileChanged() { generation += 1 }

    private static var backgroundTask = UIBackgroundTaskIdentifier.invalid

    private static func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// Brings the compiled groups to `plan`, the active profile's. A group with nothing attached
    /// first gets the list the last run compiled for it, if the store has one; then for each group
    /// the first candidate the store has, or that compiles, is used, groups with nothing attached
    /// and small ones first (`BlocklistPlan.compileOrder`); `json` reads a candidate's JSON (off
    /// the main thread). A group whose candidates all fail keeps what it had. Live web views take
    /// each group as it is ready, and at the end the store's lists of ours that neither this
    /// profile nor any of `others` (the other profiles' plans) uses go. After a switch to other
    /// choices (`switched`), a list of the old profile's that is not one of this profile's
    /// candidates is detached at once, so the old list that covers a compile is this profile's
    /// own when the store still has it.
    @discardableResult
    static func update(
        to plan: [BlocklistPlan.Entry], others: [[BlocklistPlan.Entry]], switched: Bool = false,
        json: @escaping @Sendable (GroupSource) async throws -> String
    ) async -> Update {
        let previous = running
        let task = Task { () -> Update in
            _ = await previous?.value
            return await apply(plan, others: others, switched: switched, json: json)
        }
        running = task
        return await task.value
    }

    /// Only the cleanup of `update`, for when nothing is attached (blocking is off) or a profile
    /// was deleted: the store keeps what some profile uses, and nothing compiles.
    static func collect(plan: [BlocklistPlan.Entry], others: [[BlocklistPlan.Entry]]) async -> [[GroupSource?]] {
        let previous = running
        let task = Task { () -> Update in
            _ = await previous?.value
            return Update(outcomes: [], chosen: await removeStale(plan: plan, others: others))
        }
        running = task
        return await task.value.chosen
    }

    private static func apply(
        _ plan: [BlocklistPlan.Entry], others: [[BlocklistPlan.Entry]], switched: Bool,
        json: @escaping @Sendable (GroupSource) async throws -> String
    ) async -> Update {
        guard let store else {
            Diagnostics.log(.engine, "Block lists not compiled: WebKit's content rule list store is missing")
            return Update(outcomes: plan.map { Outcome(group: $0.group, failure: .didNotCompile) }, chosen: [])
        }
        let started = generation
        // A group no longer wanted goes at once, not after the others compile; after a switch, so
        // does a list the new profile would not use.
        let kept = compiled.filter { group in
            plan.contains { entry in
                entry.group.name == group.group.name
                    && (!switched || entry.candidates.contains { $0.identifier == group.identifier })
            }
        }
        if kept.count != compiled.count {
            compiled = kept
            NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
        }
        // tvOS suspends the app soon after it leaves the front, and a compile stops with it; ask
        // for the time to go on in the background. When that time is up the app is suspended
        // (the handler ends the task, or tvOS would end the app), and the compile goes on when
        // the app is back in front.
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Block list compile") {
            ContentBlocker.endBackgroundTask()
        }
        defer { endBackgroundTask() }
        let footprintBefore = memoryFootprint()
        await attachPreviousLists(for: plan, others: others)
        var outcomes: [String: Outcome] = [:]
        let attached = Set(compiled.map(\.group.name))
        for entry in BlocklistPlan.compileOrder(plan, attached: attached) {
            guard generation == started else {
                Diagnostics.log(.engine, "Block list update stopped: another profile is active")
                return Update(outcomes: plan.compactMap { outcomes[$0.group.name] }, chosen: [])
            }
            if let current = compiled.first(where: { $0.group.name == entry.group.name }),
                let source = current.source, let candidate = entry.candidates.first,
                current.identifier == candidate.identifier
            {
                outcomes[entry.group.name] = Outcome(
                    group: entry.group, source: source, compileSeconds: current.compileSeconds)
                continue
            }
            guard !entry.candidates.isEmpty else {
                Diagnostics.log(
                    .engine,
                    "Block list \(entry.group.name): nothing to compile until its lists are converted "
                        + "(\(entry.group.listIDs.joined(separator: ", ")))")
                outcomes[entry.group.name] = Outcome(group: entry.group, failure: .notConverted)
                continue
            }
            var outcome = Outcome(group: entry.group, failure: .didNotCompile)
            for candidate in entry.candidates {
                guard let (list, seconds) = await load(candidate, store: store, json: json) else { continue }
                guard generation == started else { break }
                install(
                    CompiledGroup(
                        group: entry.group, identifier: candidate.identifier, source: candidate, list: list,
                        compileSeconds: seconds))
                outcome = Outcome(
                    group: entry.group, source: candidate, compileSeconds: seconds)
                break
            }
            outcomes[entry.group.name] = outcome
        }
        // Groups no longer wanted go; the rest keep the plan's order.
        let wanted = plan.map(\.group.name)
        let ordered = wanted.compactMap { name in compiled.first { $0.group.name == name } }
        if ordered.count != compiled.count || zip(ordered, compiled).contains(where: { $0.list !== $1.list }) {
            compiled = ordered
            NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
        }
        guard generation == started else { return Update(outcomes: [], chosen: []) }
        let chosen = await removeStale(plan: plan, others: others)
        let rules = compiled.compactMap(\.source?.rules).reduce(0, +)
        let previous = compiled.filter { $0.source == nil }.count
        Diagnostics.log(
            .memory,
            "Block lists ready: \(rules) rules in \(compiled.count - previous) lists"
                + (previous > 0 ? ", \(previous) kept from before" : "")
                + "; app footprint \(memoryFootprint()) MB, \(footprintBefore) MB before")
        return Update(outcomes: plan.compactMap { outcomes[$0.group.name] }, chosen: chosen)
    }

    /// Attaches, for each wanted group with nothing attached and no candidate in the store, the
    /// list the last run compiled for it (`BlocklistPlan.previousLists`), before anything
    /// compiles: this profile's own old list rather than one another profile uses, when the store
    /// has both. On a first install there is none, and the groups compile smallest first.
    private static func attachPreviousLists(for plan: [BlocklistPlan.Entry], others: [[BlocklistPlan.Entry]]) async {
        guard let cache else { return }
        let store = await storeContents(cache)
        let claimed = Set(
            BlocklistSharing.plan(profiles: [plan] + others, attached: [], store: store).chosen.dropFirst().joined()
                .compactMap { $0?.identifier })
        let previous = BlocklistPlan.previousLists(
            for: plan, attached: Set(compiled.map(\.group.name)), store: store, claimed: claimed)
        for entry in plan {
            guard let identifier = previous[entry.group.name], let list = await lookUp(identifier, in: cache) else {
                continue
            }
            install(CompiledGroup(group: entry.group, identifier: identifier, list: list))
            Diagnostics.log(
                .engine,
                "Block list \(entry.group.name): the previous list \(identifier) blocks until the new one is in")
        }
    }

    /// Every list in the store, with its file's date.
    private static func storeContents(_ cache: WebKitContentRuleListCache) async -> [(
        identifier: String, modified: Date?
    )] {
        let identifiers: [String] = await withCheckedContinuation { continuation in
            cache.getAvailableContentRuleListIdentifiers { continuation.resume(returning: $0 ?? []) }
        }
        return identifiers.map { identifier in
            (identifier: identifier, modified: storeURL.flatMap { modified(storeFile: identifier, in: $0) })
        }
    }

    /// The date of a compiled list's file in the store, to tell an older list of a group from a newer one.
    nonisolated private static func modified(storeFile identifier: String, in folder: URL) -> Date? {
        let url = folder.appendingPathComponent(RuleListIdentifier.compiledFilePrefix + identifier)
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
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
        let footprintBefore = memoryFootprint()
        let sampler = sample(from: footprintBefore)
        // WebKit calls back on the main thread, where this runs.
        let result: (WebKitContentRuleList?, NSError?) = await withCheckedContinuation { continuation in
            store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: text) { list, error in
                continuation.resume(returning: MainThreadValue((list, error as NSError?)))
            }
        }.value
        sampler.cancel()
        let sampled = await sampler.value
        let peak = max(sampled.peak, memoryFootprint())
        let elapsed = clock.now - start
        let seconds = Self.seconds(elapsed - sampled.suspended)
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
            "Block list \(source.group): compiled \(source.rules) rules in \(String(format: "%.1f", seconds)) s"
                + (sampled.suspended > .zero
                    ? " running (\(String(format: "%.1f", Self.seconds(elapsed))) s in all, the app was suspended for the rest)"
                    : "")
                + "; app footprint \(footprintBefore) MB before, \(peak) MB at most")
        return (list, seconds)
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    /// Samples the app's footprint every 100 ms until cancelled, and returns the highest seen and
    /// the time the app was suspended meanwhile (`SuspendedTime`).
    static func sample(from start: Int) -> Task<(peak: Int, suspended: Duration), Never> {
        Task {
            var peak = start
            var suspended = SuspendedTime()
            while !Task.isCancelled {
                suspended.tick(at: .now)
                peak = max(peak, memoryFootprint())
                try? await Task.sleep(for: .milliseconds(100))
            }
            // The gap before a cancel that came after a suspension.
            suspended.tick(at: .now)
            return (peak, suspended.total)
        }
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

    /// Removes our lists the store holds that no profile uses now, the legacy single list
    /// included (`BlocklistSharing.plan`), and returns what each profile uses from the store.
    private static func removeStale(plan: [BlocklistPlan.Entry], others: [[BlocklistPlan.Entry]]) async
        -> [[GroupSource?]]
    {
        guard let cache else { return [] }
        let sharing = BlocklistSharing.plan(
            profiles: [plan] + others, attached: Set(compiled.map(\.identifier)), store: await storeContents(cache))
        for identifier in sharing.remove {
            let error: NSError? = await withCheckedContinuation { continuation in
                cache.removeContentRuleList(forIdentifier: identifier) {
                    continuation.resume(returning: $0 as NSError?)
                }
            }
            Diagnostics.log(
                .engine,
                "Removed old block list \(identifier)" + (error.map { " (failed: \($0.domain) \($0.code))" } ?? ""))
        }
        return sharing.chosen
    }
}
