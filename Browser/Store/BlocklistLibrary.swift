//
//  BlocklistLibrary.swift
//  Browser
//
//  The block lists as the app sees them: every list in the catalogs, which ones are on, the
//  groups they make, and what ContentBlocker compiled from them. The JSON built into the app by
//  scripts/blocklists/build.sh (blocklist-manifest.json and blocklist-<group>.json) is the
//  floor: blocking works offline from the first launch, and a failed refresh never goes below it.
//
//  Refreshing runs at launch, when the app comes back to the front, and when a list is turned on
//  or off. tvOS's BGAppRefreshTask is not used: converting a group takes seconds and hundreds of
//  MB, more than a background task is given, and an app the system suspends mid-conversion only
//  starts over. A refresh fetches the lists past their interval, converts on the TV
//  (SafariListConverter, AdGuard's converter) every group with new text or a new set of lists,
//  and compiles the result under a new name; the old compiled list stays attached until the new
//  one is ready (after a relaunch too: ContentBlocker attaches the last run's list from the store
//  first), and any failure keeps the last good one.
//
//  Which lists are on is a profile's choice (`blocking.lists` in the profile's suite, within
//  `DefaultsBudget.blocklistChoices`; the default profile's suite is the standard one, so its key
//  did not move). Everything else is the device's, shared by every profile: the validators,
//  compile times and lists waiting for a conversion (`blocking.listState` in the standard suite,
//  within `DefaultsBudget.blocklistState`), and the catalogs, raw lists and converted JSON in
//  Library/Caches/Blocklists, which tvOS may empty at any time. A refresh fetches and converts
//  what any profile has on; only the active profile's groups are compiled and attached, and a
//  compiled list, a converted group or an advanced-rule engine goes only when no profile uses
//  it (`BlocklistSharing`), so profiles with the same choices share one set.
//

import BrowserBlocking
import BrowserCore
import BrowserStore
import Foundation
import Observation
import UIKit

@Observable
final class BlocklistLibrary {
    static let shared = BlocklistLibrary()

    /// Every list in the catalogs, the defaults first, then the active profile's lists added by
    /// address.
    private(set) var lists: [Blocklist] = BlocklistCatalog.defaults
    /// The catalogs' lists alone.
    @ObservationIgnored private(set) var catalogLists: [Blocklist] = BlocklistCatalog.defaults
    /// The active profile's choices.
    private(set) var choices: BlocklistChoices
    /// The active profile's lists added by address and My Filters (BlocklistLibrary+Filters.swift
    /// changes them).
    var custom = CustomBlocklists()
    var mine = MyFilters()
    /// Why My Filters' last save did not take effect, for Settings and the phone; nil once one
    /// converts. Memory only.
    var myFiltersFailure: MyFiltersFailure?
    /// My Filters are converting now.
    var isConvertingMyFilters = false
    /// The device's validators, compile times and lists waiting for a conversion.
    private(set) var state: BlocklistState
    /// What the build put into the app; nil in a build made without the lists.
    let manifest: BlocklistManifest?
    /// What became of each group at the last update.
    private(set) var outcomes: [ContentBlocker.Outcome] = []
    private(set) var isUpdating = false
    /// When the catalogs were last fetched (on the TV, or for the build).
    private(set) var catalogDate: Date?
    /// What the refresh is doing now, for Settings; nil when it is idle.
    private(set) var activity: Activity?
    /// Why each group's conversion stopped at the last refresh, by group name, for Settings. A
    /// failed group is picked again at every refresh until it converts, so this is current.
    /// Memory only: the diagnostics log keeps the history.
    private(set) var conversionFailures: [String: ConversionFailure] = [:]
    /// How many `trusted-` scriptlet rules each list added by address lost at its last conversion
    /// here, or has in its cached text (BlocklistLibrary+Filters.swift): what the TV asks about.
    /// Memory only; the answers live with the lists.
    @ObservationIgnored var trustedRuleCounts: [String: Int] = [:]

    enum Activity: Equatable {
        case fetching(String)
        /// A group, its place among the groups to convert, and their count.
        case converting(BlocklistGroup, Int, Int)
    }

    /// Turns a group's text into JSON on the TV.
    @ObservationIgnored var converter: (any ListConverter)? = SafariListConverter(library: AdvancedBlocker.library)

    /// The standard suite: the device's state, and the launch arguments.
    @ObservationIgnored private let device: UserDefaults
    /// The active profile's suite, where its choices live.
    @ObservationIgnored private(set) var profileDefaults: UserDefaults
    /// False until `reloadForProfile` has run once: before a profile is open (the picker at
    /// launch) nothing is compiled, since nothing would use it.
    @ObservationIgnored private var hasProfile = false
    /// The profile whose lists and advanced rules are in use: the one `apply` last ran for with
    /// blocking on.
    @ObservationIgnored private var attachedProfile: String?
    /// A list may be several MB on a slow network: the whole fetch may take 5 minutes.
    @ObservationIgnored private let session = URLSession(configuration: .browserEphemeral(resourceTimeout: 300))
    /// The lane the running refresh's downloads use: background unless the owner asked for it.
    @ObservationIgnored private var lane = RefreshLane()
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    /// A refresh was asked for while one ran (a list turned on or off): run again after it.
    @ObservationIgnored private var refreshAgain = false
    /// A conversion held back while the system prefers reduced resource usage.
    @ObservationIgnored private var heldConversion = ReducedResourceUse.DeferredWork()
    @ObservationIgnored private var groupsWanted: [BlocklistGroup] = []

    private static let choicesKey = "blocking.lists"
    private static let stateKey = "blocking.listState"
    /// Days between catalog fetches: they change when lists are added or retired.
    private static let catalogInterval: TimeInterval = 7 * 86_400
    private static let catalogStates = [
        BlocklistCatalog.uBlockCatalogURL: "catalog:ublock", BlocklistCatalog.adGuardCatalogURL: "catalog:adguard",
    ]

    /// `Library/Caches/Blocklists`.
    nonisolated static let folder: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appending(path: "Blocklists", directoryHint: .isDirectory)

    init(device: UserDefaults = ProfileStorage.device, bundle: Bundle = .main) {
        self.device = device
        profileDefaults = ProfileStorage.current.defaults
        choices = Self.choices(in: ProfileStorage.current.defaults)
        custom = Self.profile(in: ProfileStorage.current.defaults).custom
        mine = Self.profile(in: ProfileStorage.current.defaults).mine
        // Builds before profiles kept choices and state together in the standard suite's
        // `blocking.lists`; the app is unreleased, so that key is dropped, not moved (owner,
        // 2026-11-08). The device's state starts again; the bundled lists are the floor.
        device.removeObject(forKey: Self.choicesKey)
        state =
            device.storedList(forKey: Self.stateKey) { try? JSONDecoder().decode(BlocklistState.self, from: $0) }
            ?? BlocklistState()
        manifest = bundle.url(forResource: "blocklist-manifest", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? BlocklistManifest.decoder.decode(BlocklistManifest.self, from: $0) }
        catalogDate = manifest?.catalogs.map(\.fetched).min()
        reloadCatalogs(bundle: bundle)
    }

    /// At launch: clears what an interrupted compile left, and refreshes what is due now and
    /// whenever the app comes back. The lists are compiled or looked up when a profile opens
    /// (`reloadForProfile`).
    func start() {
        guard ContentBlocker.isSupported else { return }
        ContentBlocker.sweepOrphans()
        refreshIfDue()
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { BlocklistLibrary.shared.refreshIfDue() }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { BlocklistLibrary.shared.noteLeftFront() }
        }
    }

    /// A refresh does not ask for background time: tvOS suspends it with the app, and it goes on
    /// when the app is back. The line says why a conversion's start has no end for a while.
    private func noteLeftFront() {
        switch activity {
        case .converting(let group, let index, let count):
            Diagnostics.log(
                .storage,
                "The app left the front while converting block list group \(group.name) (\(index) of \(count)); "
                    + "it goes on when the app is back")
        case .fetching(let title):
            Diagnostics.log(.storage, "The app left the front while fetching block list \(title)")
        case nil:
            break
        }
    }

    // MARK: Profiles

    /// A profile was opened (`ProfileContext.activate`, at launch and at every switch): its
    /// choices, its groups attached (from the store when any profile compiled them), and a
    /// refresh. Call after `ContentBlocker.isEnabled` holds the profile's own switch.
    func reloadForProfile() {
        profileDefaults = ProfileStorage.current.defaults
        let profile = Self.profile(in: profileDefaults)
        choices = profile.choices
        custom = profile.custom
        mine = profile.mine
        myFiltersFailure = nil
        countTrustedRulesInCache()
        rebuildLists()
        hasProfile = true
        apply()
        refreshIfDue()
        // A restore or a purge may have left the rules unconverted.
        Task { await convertMyFiltersIfMissing() }
    }

    /// After a profile is deleted (`Profiles.delete`) or restored: the compiled lists, converted
    /// groups and advanced-rule engines only a deleted profile used go, and what a restored one
    /// uses is made again. Caches only: a restored profile's choices are in its own suite.
    func profilesChanged() {
        pruneConvertedGroups()
        apply()
    }

    /// A profile's choices, from its suite.
    private static func choices(in defaults: UserDefaults) -> BlocklistChoices {
        defaults.storedList(forKey: choicesKey) { try? JSONDecoder().decode(BlocklistChoices.self, from: $0) }
            ?? BlocklistChoices()
    }

    /// Everything a profile's suite says about blocking: its choices, its lists added by address
    /// (each checked as an add checks it) and My Filters.
    static func profile(in defaults: UserDefaults) -> ProfileBlocklists {
        func read<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
            defaults.storedList(forKey: key) { try? JSONDecoder().decode(T.self, from: $0) }
        }
        return ProfileBlocklists(
            choices: choices(in: defaults), custom: read(CustomBlocklists.key, CustomBlocklists.self) ?? .init(),
            mine: read(MyFilters.key, MyFilters.self).flatMap { $0.fits() ? $0 : nil } ?? .init())
    }

    /// The active profile's, as `profile(in:)` reads it.
    var activeProfile: ProfileBlocklists { ProfileBlocklists(choices: choices, custom: custom, mine: mine) }

    /// Every other profile's, read from its suite. Guest is never another profile: it is not in
    /// the list, and leaves nothing.
    private func otherProfiles() -> [ProfileBlocklists] {
        Profiles.shared.list.profiles.filter { $0.id != ProfileStorage.current.id }.compactMap { profile in
            // Read from its keep suite's stored values without opening it.
            let suite = ProfilePaths(id: profile.id).keepSuiteName(bundleID: ProfileStorage.bundleID)
            let values = VolatileDefaults()
            for (key, value) in KeepDefaults.storedValues(inSuite: suite) { values.set(value, forKey: key) }
            return Self.profile(in: values)
        }
    }

    /// The catalogs' lists and every profile's lists added by address: what a group of any
    /// profile can name.
    private func knownLists(_ others: [ProfileBlocklists]) -> [Blocklist] {
        var result = lists
        for list in others.flatMap(\.custom.lists) where !result.contains(where: { $0.id == list.id }) {
            result.append(list.blocklist)
        }
        return result
    }

    /// The lists: the catalogs', then the active profile's added by address.
    func rebuildLists() {
        lists =
            catalogLists + custom.lists.map(\.blocklist).filter { list in !catalogLists.contains { $0.id == list.id } }
    }

    /// The groups a profile's lists and My Filters make. My Filters' expected count stays 0: the
    /// compile order goes by the converted JSON's count, and the group is small anyway.
    private func groups(for profile: ProfileBlocklists, among known: [Blocklist]? = nil) -> [BlocklistGroup] {
        profile.groups(from: known ?? lists, rules: { self.ruleCount(for: $0) ?? 0 })
    }

    /// Each other profile's groups.
    private func otherGroups() -> [[BlocklistGroup]] {
        let others = otherProfiles()
        let known = knownLists(others)
        return others.map { groups(for: $0, among: known) }
    }

    /// The exceptions My Filters of a profile hand the other groups: those of its converted group,
    /// when Caches still holds it.
    private func tail(for groups: [BlocklistGroup], updated: [GroupSource]) -> ExceptionTail? {
        guard let group = groups.first(where: { $0.name == MyFilters.groupName }) else { return nil }
        return updated.first { $0.matches(group) }?.exceptions
    }

    /// The groups any profile wants, each once: what the device converts and keeps.
    private func everyProfilesGroups() -> [BlocklistGroup] {
        ([plannedGroups] + otherGroups()).joined().reduce(into: [BlocklistGroup]()) {
            if !$0.contains($1) { $0.append($1) }
        }
    }

    /// The lists any profile has on: what the device fetches.
    private func everyProfilesLists() -> [Blocklist] {
        let others = otherProfiles()
        let all = [activeProfile] + others
        return knownLists(others).filter { list in all.contains { $0.isEnabled(list) } }
    }

    // MARK: Lists and choices

    func isEnabled(_ list: Blocklist) -> Bool { activeProfile.isEnabled(list) }

    var enabledLists: [Blocklist] { lists.filter(activeProfile.isEnabled) }

    /// Turns a list on or off for the active profile. The groups it changes compile at once from
    /// the closest JSON there is, and the refresh converts their new set of lists. A change past
    /// the profile's share is refused (nothing is trimmed from the choices).
    func setEnabled(_ enabled: Bool, for list: Blocklist) {
        if list.kind == .custom {
            setCustomList(list.id, enabled: enabled)
            return
        }
        var changed = choices
        changed.set(enabled, for: list)
        guard changed.fits() else {
            Diagnostics.log(.storage, "Block list \(list.id) was not turned \(enabled ? "on" : "off"): no room left")
            return
        }
        choices = changed
        profileDefaults.set(try? JSONEncoder().encode(choices), forKey: Self.choicesKey)
        apply()
        refreshIfDue(startedBy: .owner)
    }

    /// WebKit rules the list makes on its own, as measured when the app was built.
    func ruleCount(for list: Blocklist) -> Int? {
        manifest?.lists.first { $0.id == list.id }?.convertedRules
    }

    /// When the list in use was fetched: on the TV, or for the build.
    func lastUpdate(for list: Blocklist) -> Date? {
        state.fetchStates[list.id]?.lastSuccess ?? manifest?.lists.first { $0.id == list.id }?.fetched
    }

    /// Whether the app can block with the list now: it is in the build, or was converted here.
    func isConverted(_ list: Blocklist) -> Bool {
        outcomes.contains { $0.source?.listIDs.contains(list.id) == true }
    }

    /// The groups the lists that are on make, with their expected rule counts.
    var plannedGroups: [BlocklistGroup] { groups(for: activeProfile) }

    /// The last compile time of each group on this TV.
    var compileSeconds: [String: Double] { state.compileSeconds }

    // MARK: Compiling

    /// Compiles (or finds in the store) what the active profile's lists need, and attaches it;
    /// then removes from the store what no profile uses. With blocking off for this profile,
    /// only the removal runs: the lists stay compiled for when it is turned on again.
    func apply() {
        guard hasProfile, ContentBlocker.isSupported else { return }
        let wanted = plannedGroups
        groupsWanted = wanted
        let updated = updatedSources()
        // My Filters' exceptions go after every other group's rules, for each profile its own.
        let (plan, skipped) = ExceptionTail.apply(
            tail(for: wanted, updated: updated),
            to: BlocklistPlan.entries(wanted: wanted, updated: updated, bundled: bundledSources))
        if !skipped.isEmpty {
            Diagnostics.log(
                .engine,
                "My Filters' exceptions left out of \(skipped.joined(separator: ", ")): the group would pass "
                    + "WebKit's limit with them")
        }
        let others = otherGroups().map {
            ExceptionTail.apply(
                tail(for: $0, updated: updated),
                to: BlocklistPlan.entries(wanted: $0, updated: updated, bundled: bundledSources)
            ).entries
        }
        guard ContentBlocker.isEnabled else {
            Task {
                let chosen = await ContentBlocker.collect(plan: plan, others: others)
                AdvancedBlocker.removeUnused(keeping: Set(chosen.compactMap(AdvancedBlocker.key(chosen:))))
            }
            return
        }
        // Another profile's lists and advanced rules are in use: its update stops, and its
        // engine with it. The advanced rules need no compile, so this profile's engine (loaded in
        // a fraction of a second when a profile with the same choices built it) takes over at
        // once, from the JSON each group will use; the lists follow as the store hands them over.
        let switched = attachedProfile.map { $0 != ProfileStorage.current.id } ?? false
        attachedProfile = ProfileStorage.current.id
        if switched {
            ContentBlocker.profileChanged()
            AdvancedBlocker.update(
                sources: plan.compactMap(\.candidates.first), keeping: nil, dropping: true, text: Self.readAdvanced)
        }
        isUpdating = true
        Task {
            let update = await ContentBlocker.update(to: plan, others: others, switched: switched, json: Self.readJSON)
            let outcomes = update.outcomes
            guard wanted == groupsWanted else {
                Diagnostics.log(
                    .engine,
                    "Block lists compiled for \(wanted.map(\.name).joined(separator: ", ")) were not shown: "
                        + "the lists changed meanwhile, and a newer update follows")
                return
            }
            self.outcomes = outcomes
            isUpdating = false
            for outcome in outcomes {
                if let seconds = outcome.compileSeconds { state.compileSeconds[outcome.group.name] = seconds }
            }
            saveState()
            AdvancedBlocker.update(
                sources: outcomes.compactMap(\.source),
                keeping: Set(update.chosen.compactMap(AdvancedBlocker.key(chosen:))), text: Self.readAdvanced)
        }
    }

    private var bundledSources: [GroupSource] {
        guard let groups = manifest?.groups else { return [] }
        let all = groups.map { (name: $0.name, listIDs: $0.listIDs) }
        return groups.map {
            GroupSource(
                group: $0.name, listIDs: $0.listIDs, sha256: $0.sha256, rules: $0.rules, origin: .bundled,
                advancedSHA256: $0.advancedSHA256,
                prunedAgainst: BlocklistGrouping.prunedAgainst(group: $0.name, listIDs: $0.listIDs, among: all))
        }
    }

    /// The groups converted on the TV, as `UpdatedGroups` keeps them in Caches.
    func updatedSources() -> [GroupSource] {
        UpdatedGroups.load().filter { source in
            Self.folder.map { FileManager.default.fileExists(atPath: UpdatedGroups.file(for: source, in: $0).path) }
                ?? false
        }
    }

    /// A group's JSON: from the bundle, or from Caches for one converted here. Read off the main
    /// thread, and refused when its digest is not the one its name promises.
    nonisolated private static func readJSON(_ source: GroupSource) async throws -> String {
        let url: URL?
        switch source.origin {
        case .bundled:
            url = Bundle.main.url(
                forResource: (BlocklistManifest.fileName(group: source.group) as NSString).deletingPathExtension,
                withExtension: "json")
        case .updated:
            url = folder.map { UpdatedGroups.file(for: source, in: $0) }
        }
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let json = try await read(url, sha256: source.sha256)
        // My Filters' exceptions, after the group's own rules.
        guard let tail = source.tail else { return json }
        guard let file = folder?.appending(path: "groups/\(tail.fileName)") else { throw CocoaError(.fileNoSuchFile) }
        return ExceptionTail.append(try await read(file, sha256: tail.sha256), to: json)
    }

    /// A group's advanced rules, from the bundle or from Caches, checked as `readJSON` checks.
    nonisolated private static func readAdvanced(_ source: GroupSource) async throws -> String {
        guard let digest = source.advancedSHA256 else { return "" }
        let url: URL?
        switch source.origin {
        case .bundled:
            url = Bundle.main.url(
                forResource: (BlocklistManifest.advancedFileName(group: source.group) as NSString)
                    .deletingPathExtension,
                withExtension: "txt")
        case .updated:
            url = folder.map { UpdatedGroups.advancedFile(for: source, in: $0) }
        }
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        return try await read(url, sha256: digest)
    }

    nonisolated private static func read(_ url: URL, sha256: String) async throws -> String {
        try await Task.detached(priority: .utility) {
            let data = try Data(contentsOf: url)
            guard RuleListIdentifier.sha256(data) == sha256 else { throw CocoaError(.fileReadCorruptFile) }
            return String(decoding: data, as: UTF8.self)
        }.value
    }

    // MARK: Refreshing

    /// Fetches what is past its interval: the catalogs, and the lists once there is a converter.
    /// `WBBlocklistExpiry` (a launch argument, in seconds) shortens every interval for testing.
    ///
    /// The downloads of a refresh the app starts by itself go in the background lane
    /// (`networkServiceType = .background`), so they give way to a page the owner is loading; one
    /// the owner starts (`.owner`: a list turned on or added, from Settings or the phone) keeps the
    /// default lane. An owner's request that joins a running refresh lifts the rest of it
    /// (`RefreshLane`).
    func refreshIfDue(startedBy starter: RefreshStarter = .app) {
        lane.requested(by: starter)
        guard refreshTask == nil else {
            refreshAgain = true
            return
        }
        refreshTask = Task {
            repeat {
                refreshAgain = false
                await refreshCatalogs()
                if converter != nil { await refreshLists() }
            } while refreshAgain
            activity = nil
            lane.finished()
            refreshTask = nil
        }
    }

    /// The system's preference for reduced resource usage changed (`SystemResources`): a
    /// conversion held back for it runs now.
    func resourcePreferenceChanged() {
        guard heldConversion.preferenceChanged(reduced: SystemResources.prefersReduced) else { return }
        Diagnostics.log(.storage, "Block list conversion held back for reduced resource usage runs now")
        refreshIfDue()
    }

    private var expiryOverride: TimeInterval? {
        let seconds = LaunchArguments.current.double("WBBlocklistExpiry")
        return seconds > 0 ? seconds : nil
    }

    private func refreshCatalogs() async {
        guard let folder = Self.folder else { return }
        var changed = false
        for (url, stateKey) in Self.catalogStates.sorted(by: { $0.value < $1.value }) {
            let file = folder.appending(path: Self.catalogFile(url))
            let hasCopy = FileManager.default.fileExists(atPath: file.path)
            let decision = BlocklistRefresh.decide(
                state.fetchStates[stateKey], baseline: manifest?.generated, hasCachedText: hasCopy,
                catalogInterval: Self.catalogInterval, override: expiryOverride, now: Date())
            guard case .fetch(let etag, let modified) = decision else { continue }
            let response = await fetch(
                url, ifNoneMatch: etag, ifModifiedSince: modified, maxBytes: BlocklistRefresh.maxCatalogBytes)
            var fetchState = state.fetchStates[stateKey] ?? ListFetchState()
            fetchState.lastAttempt = Date()
            switch response {
            case .notModified where hasCopy:
                fetchState.lastSuccess = Date()
            case .ok(let body, let newTag, let newModified):
                let parsed =
                    url == BlocklistCatalog.uBlockCatalogURL
                    ? BlocklistCatalog.parseUBlock(body) : BlocklistCatalog.parseAdGuard(body)
                guard !parsed.isEmpty else {
                    Diagnostics.log(.storage, "Block list catalog \(url.host() ?? "") was unreadable; kept the old one")
                    break
                }
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try body.write(to: file, options: .atomic)
                    fetchState.etag = newTag
                    fetchState.lastModified = newModified
                    fetchState.lastSuccess = Date()
                    changed = true
                } catch {
                    Diagnostics.log(.storage, "Saving the block list catalog failed: \(error)")
                }
            case .notModified:
                Diagnostics.log(
                    .storage,
                    "Block list catalog \(url.host() ?? "") answered 304 with no cached copy; kept the old one")
            case .failed(let reason):
                Diagnostics.log(
                    .storage, "Fetching the block list catalog \(url.host() ?? "") failed: \(reason); kept the old one")
            case .oldTLS:
                Diagnostics.log(
                    .storage,
                    "Fetching the block list catalog \(url.host() ?? "") failed: \(TLSFloor.reason); kept the old one")
            }
            state.fetchStates[stateKey] = fetchState
        }
        saveState()
        if changed {
            catalogDate = Date()
            reloadCatalogs(bundle: .main)
        }
    }

    /// Fetches each list any profile has on past its interval, converts every group any profile
    /// wants with new text or a new set of lists, and compiles the active profile's under their
    /// new names (another profile's compile when it is next opened). Any failure keeps the last good
    /// JSON, and a list whose new text did not convert is tried again at the next refresh. Every
    /// way this ends short of a compile writes a diagnostics line.
    private func refreshLists() async {
        guard let converter else { return }
        guard let folder = Self.folder else {
            Diagnostics.log(.storage, "Block lists not refreshed: the app has no Caches folder")
            return
        }
        let listsFolder = folder.appending(path: "lists", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: listsFolder, withIntermediateDirectories: true)
        } catch {
            Diagnostics.log(.storage, "Block lists not refreshed: creating their folder in Caches failed: \(error)")
            return
        }
        let clock = ContinuousClock()
        for list in everyProfilesLists() {
            let file = listsFolder.appending(path: "\(list.id).txt")
            let cached = try? Data(contentsOf: file)
            let baseline = manifest?.lists.first { $0.id == list.id }?.fetched
            // A list with includes is fetched whole: its own validators say nothing about them.
            let hasIncludes = cached.map { String(decoding: $0, as: UTF8.self).contains("\n!#include ") } ?? false
            let decision = BlocklistRefresh.decide(
                state.fetchStates[list.id], baseline: baseline, hasCachedText: cached != nil && !hasIncludes,
                catalogInterval: list.updateInterval, override: expiryOverride, now: Date())
            guard case .fetch(let etag, let modified) = decision else { continue }
            activity = .fetching(list.title)
            let start = clock.now
            let response = await fetch(
                list.url, ifNoneMatch: etag, ifModifiedSince: modified, maxBytes: BlocklistRefresh.maxListBytes,
                isCustom: list.kind == .custom)
            // Off the main actor: `apply` reads the whole text (its rules, its header), a few
            // hundred milliseconds for a list of megabytes. On the main actor that held up the
            // remote's presses on the first launch, when every list is new: a held Select acted as
            // a click (docs/bugs/2026-11-16-first-launch-hold-acts-as-click.md).
            let prior = state.fetchStates[list.id]
            let (fetchState, result) = await Task.detached(priority: .utility) {
                BlocklistRefresh.apply(
                    response, to: prior, cachedDigest: cached.map(RuleListIdentifier.sha256), now: Date())
            }.value
            state.fetchStates[list.id] = fetchState
            Diagnostics.log(
                .storage, "Block list \(list.id): \(Self.describe(result)) in \(Self.seconds(clock.now - start)) s")
            guard case .changed(let text) = result else { continue }
            // The raw text is kept; includes are fetched again at each conversion.
            do {
                try Data(text.utf8).write(to: file, options: .atomic)
                state.unconvertedLists.insert(list.id)
            } catch {
                Diagnostics.log(.storage, "Block list \(list.id): saving its new text failed: \(error)")
            }
        }
        saveState()
        let current = updatedSources()
        let unconverted = state.unconvertedLists
        // My Filters convert when they are saved (BlocklistLibrary+Filters.swift), not here.
        let picked = everyProfilesGroups().filter { $0.name != MyFilters.groupName }.compactMap { group in
            BlocklistPlan.conversionReason(group, updated: current, bundled: bundledSources, unconverted: unconverted)
                .map { (group: group, reason: $0) }
        }
        // While the system prefers reduced resource usage the new text waits in
        // `unconvertedLists`, and converting and compiling run once the preference ends
        // (`resourcePreferenceChanged`).
        guard picked.isEmpty || heldConversion.wantsToRun(reduced: SystemResources.prefersReduced) else {
            Diagnostics.log(
                .storage,
                "Block list groups to convert left for later: the system prefers reduced resource usage ("
                    + picked.map(\.group.name).joined(separator: ", ") + ")")
            return
        }
        if !picked.isEmpty {
            Diagnostics.log(
                .storage,
                "Block list groups to convert: "
                    + picked.map { "\($0.group.name) (\($0.reason))" }.joined(separator: "; "))
        }
        var converted: [GroupSource] = []
        var failedLists: Set<String> = []
        var failures: [String: ConversionFailure] = [:]
        for (index, group) in picked.map(\.group).enumerated() {
            activity = .converting(group, index + 1, picked.count)
            do {
                converted.append(try await convert(group, listsFolder: listsFolder, into: folder, with: converter))
            } catch {
                Diagnostics.log(.storage, error.message(group: group.name))
                failures[group.name] = error
                failedLists.formUnion(group.listIDs)
            }
        }
        activity = nil
        conversionFailures = failures
        await convertMyFiltersIfMissing()
        if !converted.isEmpty {
            do {
                // A group of other lists (another profile's) keeps its JSON: only the same group
                // converted again replaces it.
                let replaced = { (old: GroupSource) in
                    converted.contains {
                        $0.group == old.group && $0.listIDs == old.listIDs && $0.prunedAgainst == old.prunedAgainst
                            && $0.trustedLists == old.trustedLists
                    }
                }
                try UpdatedGroups.save(current.filter { !replaced($0) } + converted, in: folder)
            } catch {
                Diagnostics.log(
                    .storage,
                    "Saving the index of converted block list groups failed: \(error); "
                        + "\(converted.map(\.group).joined(separator: ", ")) wait for the next refresh")
                failedLists.formUnion(converted.flatMap(\.listIDs))
                converted = []
            }
        }
        // A list stays waiting only while a group it is in failed to convert.
        state.unconvertedLists = unconverted.intersection(failedLists)
        saveState()
        pruneConvertedGroups()
        guard !converted.isEmpty else { return }
        apply()
    }

    /// Removes the groups converted here that no profile wants any more (a list turned off, a
    /// profile deleted): their JSON is megabytes in Caches.
    func pruneConvertedGroups() {
        guard let folder = Self.folder else { return }
        let current = UpdatedGroups.load()
        let wanted = everyProfilesGroups()
        let kept = current.filter { source in wanted.contains { source.matches($0) } }
        guard kept.count != current.count else { return }
        do {
            try UpdatedGroups.save(kept, in: folder)
            Diagnostics.log(
                .storage, "Removed \(current.count - kept.count) converted block list groups no profile uses")
        } catch {
            Diagnostics.log(.storage, "Removing converted block list groups no profile uses failed: \(error)")
        }
    }

    private static func describe(_ result: BlocklistRefresh.Result) -> String {
        switch result {
        case .unchanged: "unchanged"
        case .changed(let text): "new text, \(text.utf8.count / 1024) KB"
        case .failed(let reason): "fetch failed, \(reason)"
        }
    }

    private static func seconds(_ duration: Duration) -> String {
        String(format: "%.1f", Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18)
    }

    /// Converts one group from the cached raw lists (fetching any that are missing) and writes its
    /// JSON to Caches. Throws why it stopped; the caller logs it.
    private func convert(
        _ group: BlocklistGroup, listsFolder: URL, into folder: URL, with converter: any ListConverter
    ) async throws(ConversionFailure) -> GroupSource {
        var raws: [(list: Blocklist, raw: String)] = []
        for list in try GroupConversion.lists(for: group, in: knownLists(otherProfiles())) {
            raws.append((list, try await rawText(of: list, in: listsFolder)))
        }
        // Lists added by address may be on the device's loopback over plain HTTP, and their
        // includes with them (`CustomBlocklists.isSecure`).
        let isCustom = BlocklistGrouping.isCustom(group.name)
        let covered =
            raws.contains { $0.list.group == HostPruning.group }
            ? await coveredHosts(by: group.prunedAgainst, listsFolder: listsFolder) : []
        let (text, dropped) = try await GroupConversion.prepare(raws, covered: covered) { url in
            switch await self.fetch(url, maxBytes: BlocklistRefresh.maxListBytes, isCustom: isCustom) {
            case .ok(let body, _, _):
                guard let text = String(data: body, encoding: .utf8) else { throw FetchFailure("not UTF-8") }
                return text
            case .notModified: throw FetchFailure("304 with no cached copy")
            case .failed(let reason): throw FetchFailure(reason)
            case .oldTLS: throw FetchFailure(TLSFloor.reason)
            }
        }
        if isCustom { noteTrustedRules(in: group, dropped: dropped) }
        Diagnostics.log(
            .storage,
            "Converting block list group \(group.name): lists \(group.listIDs.joined(separator: ", ")); "
                + "\(text.utf8.count / 1024) KB of filters")
        let clock = ContinuousClock()
        let start = clock.now
        let footprintBefore = ContentBlocker.memoryFootprint()
        // The converter runs on its own thread; the footprint is sampled here meanwhile.
        let sampler = ContentBlocker.sample(from: footprintBefore)
        defer { sampler.cancel() }
        let result: ConvertedRules
        do {
            result = try await converter.convert(text)
        } catch {
            throw .converterFailed("\(error)")
        }
        sampler.cancel()
        let sampled = await sampler.value
        let peak = max(sampled.peak, ContentBlocker.memoryFootprint())
        Diagnostics.log(
            .memory,
            "Converted block list group \(group.name) (\(text.utf8.count / 1024) KB of filters, \(result.rules) rules, "
                + "\(result.errors) not convertible) in \(Self.seconds(clock.now - start)) s"
                + (sampled.suspended > .zero
                    ? " (the app was suspended for \(Self.seconds(sampled.suspended)) s of it)" : "")
                + "; app footprint \(footprintBefore) MB before, \(peak) MB at most")
        try GroupConversion.check(result)
        let data = Data(result.json.utf8)
        let advanced = Data(result.advanced.utf8)
        let source = GroupSource(
            group: group.name, listIDs: group.listIDs, sha256: RuleListIdentifier.sha256(data), rules: result.rules,
            origin: .updated, advancedSHA256: advanced.isEmpty ? nil : RuleListIdentifier.sha256(advanced),
            prunedAgainst: group.prunedAgainst, trustedLists: group.trustedLists)
        do {
            try FileManager.default.createDirectory(
                at: folder.appending(path: "groups", directoryHint: .isDirectory), withIntermediateDirectories: true)
            try data.write(to: UpdatedGroups.file(for: source, in: folder), options: .atomic)
            if !advanced.isEmpty {
                try advanced.write(to: UpdatedGroups.advancedFile(for: source, in: folder), options: .atomic)
            }
        } catch {
            throw .saveFailed("\(error)")
        }
        return source
    }

    /// A list's raw text: the cached copy, else fetched now and cached.
    private func rawText(of list: Blocklist, in listsFolder: URL) async throws(ConversionFailure) -> String {
        let file = listsFolder.appending(path: "\(list.id).txt")
        if let data = try? Data(contentsOf: file) { return String(decoding: data, as: UTF8.self) }
        switch await fetch(list.url, maxBytes: BlocklistRefresh.maxListBytes, isCustom: list.kind == .custom) {
        case .ok(let body, _, _):
            guard let raw = String(data: body, encoding: .utf8) else {
                throw .noText(list: list.id, reason: "its text is not UTF-8")
            }
            do {
                try Data(raw.utf8).write(to: file, options: .atomic)
            } catch {
                Diagnostics.log(.storage, "Block list \(list.id): caching its text failed: \(error)")
            }
            return raw
        case .notModified:
            throw .noText(list: list.id, reason: "its server answered 304 to a plain request")
        case .failed(let reason):
            throw .noText(list: list.id, reason: "fetching it failed, \(reason)")
        case .oldTLS:
            throw .noText(list: list.id, reason: "fetching it failed, \(TLSFloor.reason)")
        }
    }

    /// The hosts the lists `ids` (the other groups of the profile the hosts group is for) block
    /// outright, from their raw text: cached, else fetched and cached now. A list never fetched
    /// here (its group came bundled) would otherwise prune nothing: in the simulator the hosts
    /// group came out at 144,349 rules instead of 33,942, near WebKit's limit. A list that cannot
    /// be fetched prunes nothing; the group only keeps more duplicates. The build reads them with
    /// their includes; the difference is only how many duplicates go.
    private func coveredHosts(by ids: [String], listsFolder: URL) async -> Set<String> {
        var hosts: Set<String> = []
        let known = knownLists(otherProfiles())
        for id in ids {
            guard let list = known.first(where: { $0.id == id }),
                let text = try? await rawText(of: list, in: listsFolder)
            else { continue }
            hosts.formUnion(HostPruning.coveredHosts(in: text))
        }
        return hosts
    }
    /// One GET over the app's ephemeral session (no cookies, no cache, no credentials), stopped
    /// at `maxBytes` (`CappedFetch`, which reads the network's chunks: an async byte sequence read
    /// one byte at a time took 39 s for EasyList's 2 MB on the TV). HTTPS only, but for a list
    /// added by address (`isCustom`), which may also be plain HTTP to the device's own loopback
    /// (`CustomBlocklists.isSecure`).
    private func fetch(
        _ url: URL, ifNoneMatch: String? = nil, ifModifiedSince: String? = nil, maxBytes: Int,
        isCustom: Bool = false
    ) async -> BlocklistRefresh.Response {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.networkServiceType = lane.networkServiceType
        if let ifNoneMatch { request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match") }
        if let ifModifiedSince { request.setValue(ifModifiedSince, forHTTPHeaderField: "If-Modified-Since") }
        do {
            let (body, response) = try await CappedFetch.data(for: request, session: session, maxBytes: maxBytes)
            guard let http = response as? HTTPURLResponse,
                url.scheme == "https" || (isCustom && CustomBlocklists.isSecure(url))
            else {
                return .failed(isCustom ? "not an HTTPS or loopback HTTP response" : "not an HTTPS response")
            }
            if http.statusCode == 304 { return .notModified }
            guard http.statusCode == 200 else { return .failed("HTTP \(http.statusCode)") }
            return .ok(
                body: body, etag: http.value(forHTTPHeaderField: "ETag"),
                lastModified: http.value(forHTTPHeaderField: "Last-Modified"))
        } catch CappedFetch.Failure.tooLarge {
            return .failed("over the \(maxBytes / 1024) KB cap")
        } catch let error as URLError {
            // URLSession's text for it says only "A TLS error caused the secure connection to fail."
            if TLSFloor.isServerTooOld(error) { return .oldTLS }
            return .failed("URL error \(error.code.rawValue) (\(error.localizedDescription))")
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    // MARK: Storage

    private static func catalogFile(_ url: URL) -> String {
        url == BlocklistCatalog.uBlockCatalogURL ? "blocklist-catalog-ublock.json" : "blocklist-catalog-adguard.json"
    }

    /// The catalogs: the refreshed copies in Caches, else the ones built into the app.
    private func reloadCatalogs(bundle: Bundle) {
        func data(_ url: URL) -> Data? {
            let name = Self.catalogFile(url)
            if let folder = Self.folder, let data = try? Data(contentsOf: folder.appending(path: name)) { return data }
            return bundle.url(forResource: (name as NSString).deletingPathExtension, withExtension: "json")
                .flatMap { try? Data(contentsOf: $0) }
        }
        catalogLists = BlocklistCatalog.lists(
            uBlock: data(BlocklistCatalog.uBlockCatalogURL), adGuard: data(BlocklistCatalog.adGuardCatalogURL))
        rebuildLists()
    }

    func saveState() {
        state = state.fitted(enabled: Set(everyProfilesLists().map(\.id)))
        device.set(try? JSONEncoder().encode(state), forKey: Self.stateKey)
    }
}

/// The groups converted on the TV: their sources in an index and their JSON and advanced rules
/// next to it, named by identifier, in Library/Caches/Blocklists/groups. The index is named after
/// the converter's output format, so groups an older converter made are not used after an update
/// (the bundled ones are, until the next conversion replaces the files).
enum UpdatedGroups {
    private static let index = "groups-\(SafariListConverter.outputFormat).json"

    private struct Stored: Codable {
        var group: String
        var listIDs: [String]
        var sha256: String
        var rules: Int
        var advancedSHA256: String?
        /// Nil in an index written before a hosts group's pruning was kept: read as none, so such
        /// a hosts group matches no wanted one (it is pruned against the other groups) and is
        /// converted again.
        var prunedAgainst: [String]?
        /// The custom group's lists whose trusted rules were kept (`BlocklistGroup.trustedLists`);
        /// nil for none.
        var trustedLists: [String]?
        /// My Filters' group only: the exceptions it hands the others, in `exceptions-<digest>.json`.
        var exceptions: ExceptionTail?
    }

    /// Named after the JSON alone: a source with My Filters' exceptions after it reads the same file.
    nonisolated static func file(for source: GroupSource, in folder: URL) -> URL {
        folder.appending(path: "groups/\(source.baseIdentifier).json")
    }

    nonisolated static func advancedFile(for source: GroupSource, in folder: URL) -> URL {
        folder.appending(path: "groups/\(source.baseIdentifier).advanced.txt")
    }

    nonisolated static func exceptionsFile(_ tail: ExceptionTail, in folder: URL) -> URL {
        folder.appending(path: "groups/\(tail.fileName)")
    }

    static func load() -> [GroupSource] {
        guard let folder = BlocklistLibrary.folder,
            let data = try? Data(contentsOf: folder.appending(path: "groups/\(index)")),
            let stored = try? JSONDecoder().decode([Stored].self, from: data)
        else { return [] }
        return stored.map {
            GroupSource(
                group: $0.group, listIDs: $0.listIDs, sha256: $0.sha256, rules: $0.rules, origin: .updated,
                advancedSHA256: $0.advancedSHA256,
                prunedAgainst: $0.prunedAgainst ?? [], trustedLists: $0.trustedLists ?? [], exceptions: $0.exceptions)
        }
    }

    /// Writes the index and deletes the JSON of groups no longer in it.
    static func save(_ sources: [GroupSource], in folder: URL) throws {
        let groups = folder.appending(path: "groups", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: groups, withIntermediateDirectories: true)
        let stored = sources.map {
            Stored(
                group: $0.group, listIDs: $0.listIDs, sha256: $0.sha256, rules: $0.rules,
                advancedSHA256: $0.advancedSHA256, prunedAgainst: $0.prunedAgainst,
                trustedLists: $0.trustedLists.isEmpty ? nil : $0.trustedLists, exceptions: $0.exceptions)
        }
        try JSONEncoder().encode(stored).write(to: groups.appending(path: index), options: .atomic)
        let keep = Set(
            sources.map { "\($0.baseIdentifier).json" } + sources.map { "\($0.baseIdentifier).advanced.txt" }
                + sources.compactMap(\.exceptions?.fileName) + [index])
        for name in (try? FileManager.default.contentsOfDirectory(atPath: groups.path)) ?? [] where !keep.contains(name)
        {
            try? FileManager.default.removeItem(at: groups.appending(path: name))
        }
    }
}

/// Why an include could not be fetched, for `ConversionFailure.includeFailed`.
nonisolated private struct FetchFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
