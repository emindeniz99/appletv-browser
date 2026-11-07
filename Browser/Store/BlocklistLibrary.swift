//
//  BlocklistLibrary.swift
//  Browser
//
//  The block lists as the app sees them: every list in the catalogs, which ones are on, the
//  groups they make, and what ContentBlocker compiled from them. The JSON built into the app by
//  scripts/blocklists/build.sh (blocklist-manifest.json and blocklist-<group>.json) is the
//  floor: blocking works offline from the first launch, and a failed refresh never goes below it.
//
//  Refreshing runs at launch and when the app comes back to the front. The catalogs refresh on
//  their own. The lists themselves refresh only with a `ListConverter` to turn new text into
//  JSON on the TV, and the app has none yet (owner's decision pending, 2026-11-07): until then
//  the bundled groups are what blocks, and a list switched on that the build did not convert
//  waits.
//
//  Small state (choices, validators, compile times) goes to UserDefaults within
//  `DefaultsBudget.blocklistState`; the catalogs, raw lists and converted JSON go to
//  Library/Caches/Blocklists, which tvOS may empty at any time.
//

import BrowserCore
import Foundation
import Observation
import UIKit

@Observable
final class BlocklistLibrary {
    static let shared = BlocklistLibrary()

    /// Every list in the catalogs, the defaults first.
    private(set) var lists: [Blocklist] = BlocklistCatalog.defaults
    private(set) var choices: BlocklistChoices
    /// What the build put into the app; nil in a build made without the lists.
    let manifest: BlocklistManifest?
    /// What became of each group at the last update.
    private(set) var outcomes: [ContentBlocker.Outcome] = []
    private(set) var isUpdating = false
    /// When the catalogs were last fetched (on the TV, or for the build).
    private(set) var catalogDate: Date?

    /// Turns a group's text into JSON on the TV. None yet: the engine is the owner's call.
    @ObservationIgnored var converter: (any ListConverter)?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let session = URLSession(configuration: .browserEphemeral)
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var groupsWanted: [BlocklistGroup] = []

    private static let choicesKey = "blocking.lists"
    /// Days between catalog fetches: they change when lists are added or retired.
    private static let catalogInterval: TimeInterval = 7 * 86_400
    private static let catalogStates = [
        BlocklistCatalog.uBlockCatalogURL: "catalog:ublock", BlocklistCatalog.adGuardCatalogURL: "catalog:adguard",
    ]

    /// `Library/Caches/Blocklists`.
    nonisolated static let folder: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appending(path: "Blocklists", directoryHint: .isDirectory)

    init(defaults: UserDefaults = .standard, bundle: Bundle = .main) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.choicesKey),
            let stored = try? JSONDecoder().decode(BlocklistChoices.self, from: data)
        {
            choices = stored
        } else {
            choices = BlocklistChoices()
        }
        manifest = bundle.url(forResource: "blocklist-manifest", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? BlocklistManifest.decoder.decode(BlocklistManifest.self, from: $0) }
        catalogDate = manifest?.catalogs.map(\.fetched).min()
        reloadCatalogs(bundle: bundle)
    }

    /// At launch: clears what an interrupted compile left, compiles or looks up the lists while
    /// blocking is on, and refreshes what is due now and whenever the app comes back.
    func start() {
        guard ContentBlocker.isSupported else { return }
        ContentBlocker.sweepOrphans()
        if ContentBlocker.isEnabled { apply() }
        refreshIfDue()
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { BlocklistLibrary.shared.refreshIfDue() }
        }
    }

    // MARK: Lists and choices

    func isEnabled(_ list: Blocklist) -> Bool { choices.isEnabled(list) }

    var enabledLists: [Blocklist] { lists.filter(choices.isEnabled) }

    func setEnabled(_ enabled: Bool, for list: Blocklist) {
        choices.set(enabled, for: list)
        saveChoices()
        apply()
    }

    /// WebKit rules the list makes on its own, as measured when the app was built.
    func ruleCount(for list: Blocklist) -> Int? {
        manifest?.lists.first { $0.id == list.id }?.convertedRules
    }

    /// When the list in use was fetched: on the TV, or for the build.
    func lastUpdate(for list: Blocklist) -> Date? {
        choices.fetchStates[list.id]?.lastSuccess ?? manifest?.lists.first { $0.id == list.id }?.fetched
    }

    /// Whether the app can block with the list now: it is in the build, or was converted here.
    func isConverted(_ list: Blocklist) -> Bool {
        outcomes.contains { $0.source?.listIDs.contains(list.id) == true }
    }

    /// The groups the lists that are on make, with their expected rule counts.
    var plannedGroups: [BlocklistGroup] {
        BlocklistGrouping.groups(for: enabledLists.map { ($0, ruleCount(for: $0) ?? 0) })
    }

    /// The last compile time of each group on this TV.
    var compileSeconds: [String: Double] { choices.compileSeconds }

    // MARK: Compiling

    /// Compiles (or finds in the store) what the lists that are on need, and attaches it.
    func apply() {
        guard ContentBlocker.isSupported, ContentBlocker.isEnabled else { return }
        let wanted = plannedGroups
        groupsWanted = wanted
        let plan = BlocklistPlan.entries(wanted: wanted, updated: updatedSources(), bundled: bundledSources)
        isUpdating = true
        Task {
            let outcomes = await ContentBlocker.update(to: plan, json: Self.readJSON)
            guard wanted == groupsWanted else { return }
            self.outcomes = outcomes
            isUpdating = false
            for outcome in outcomes {
                if let seconds = outcome.compileSeconds { choices.compileSeconds[outcome.group.name] = seconds }
            }
            saveChoices()
        }
    }

    private var bundledSources: [GroupSource] {
        manifest?.groups.map {
            GroupSource(group: $0.name, listIDs: $0.listIDs, sha256: $0.sha256, rules: $0.rules, origin: .bundled)
        } ?? []
    }

    /// The groups converted on the TV, as `UpdatedGroups` keeps them in Caches.
    private func updatedSources() -> [GroupSource] {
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
        return try await Task.detached(priority: .utility) {
            let data = try Data(contentsOf: url)
            guard RuleListIdentifier.sha256(data) == source.sha256 else { throw CocoaError(.fileReadCorruptFile) }
            return String(decoding: data, as: UTF8.self)
        }.value
    }

    // MARK: Refreshing

    /// Fetches what is past its interval: the catalogs, and the lists once there is a converter.
    /// `WBBlocklistExpiry` (a launch argument, in seconds) shortens every interval for testing.
    func refreshIfDue() {
        guard refreshTask == nil else { return }
        refreshTask = Task {
            await refreshCatalogs()
            if converter != nil { await refreshLists() }
            refreshTask = nil
        }
    }

    private var expiryOverride: TimeInterval? {
        let seconds = defaults.double(forKey: "WBBlocklistExpiry")
        return seconds > 0 ? seconds : nil
    }

    private func refreshCatalogs() async {
        guard let folder = Self.folder else { return }
        var changed = false
        for (url, stateKey) in Self.catalogStates.sorted(by: { $0.value < $1.value }) {
            let file = folder.appending(path: Self.catalogFile(url))
            let hasCopy = FileManager.default.fileExists(atPath: file.path)
            let decision = BlocklistRefresh.decide(
                choices.fetchStates[stateKey], baseline: manifest?.generated, hasCachedText: hasCopy,
                catalogInterval: Self.catalogInterval, override: expiryOverride, now: Date())
            guard case .fetch(let etag, let modified) = decision else { continue }
            let response = await fetch(
                url, ifNoneMatch: etag, ifModifiedSince: modified, maxBytes: BlocklistRefresh.maxCatalogBytes)
            var state = choices.fetchStates[stateKey] ?? ListFetchState()
            state.lastAttempt = Date()
            switch response {
            case .notModified where hasCopy:
                state.lastSuccess = Date()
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
                    state.etag = newTag
                    state.lastModified = newModified
                    state.lastSuccess = Date()
                    changed = true
                } catch {
                    Diagnostics.log(.storage, "Saving the block list catalog failed: \(error)")
                }
            default:
                Diagnostics.log(
                    .storage, "Fetching the block list catalog \(url.host() ?? "") failed; kept the old one")
            }
            choices.fetchStates[stateKey] = state
        }
        saveChoices()
        if changed {
            catalogDate = Date()
            reloadCatalogs(bundle: .main)
        }
    }

    /// Fetches each enabled list past its interval, converts every group with a changed list,
    /// and compiles the result under its new name. Any failure keeps the last good JSON.
    private func refreshLists() async {
        guard let converter, let folder = Self.folder else { return }
        let listsFolder = folder.appending(path: "lists", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: listsFolder, withIntermediateDirectories: true)
        var changedLists: Set<String> = []
        for list in enabledLists {
            let file = listsFolder.appending(path: "\(list.id).txt")
            let cached = try? Data(contentsOf: file)
            let baseline = manifest?.lists.first { $0.id == list.id }?.fetched
            // A list with includes is fetched whole: its own validators say nothing about them.
            let hasIncludes = cached.map { String(decoding: $0, as: UTF8.self).contains("\n!#include ") } ?? false
            let decision = BlocklistRefresh.decide(
                choices.fetchStates[list.id], baseline: baseline, hasCachedText: cached != nil && !hasIncludes,
                catalogInterval: list.updateInterval, override: expiryOverride, now: Date())
            guard case .fetch(let etag, let modified) = decision else { continue }
            let response = await fetch(
                list.url, ifNoneMatch: etag, ifModifiedSince: modified, maxBytes: BlocklistRefresh.maxListBytes)
            let (state, result) = BlocklistRefresh.apply(
                response, to: choices.fetchStates[list.id], cachedDigest: cached.map(RuleListIdentifier.sha256),
                now: Date())
            choices.fetchStates[list.id] = state
            guard case .changed(let text) = result else { continue }
            // The raw text is kept; includes are fetched again at each conversion.
            if (try? Data(text.utf8).write(to: file, options: .atomic)) != nil { changedLists.insert(list.id) }
        }
        saveChoices()
        let groups = plannedGroups
        let current = updatedSources()
        var converted: [GroupSource] = []
        for group in groups {
            let isFresh = current.contains { $0.group == group.name && $0.listIDs == group.listIDs }
            guard !isFresh || !changedLists.isDisjoint(with: group.listIDs) else { continue }
            guard let source = await convert(group, listsFolder: listsFolder, into: folder, with: converter) else {
                continue
            }
            converted.append(source)
        }
        guard !converted.isEmpty else { return }
        UpdatedGroups.save(
            current.filter { old in !converted.contains { $0.group == old.group } } + converted, in: folder)
        apply()
    }

    /// Converts one group from the cached raw lists (fetching any that are missing) and writes its
    /// JSON to Caches. Nil on any failure.
    private func convert(
        _ group: BlocklistGroup, listsFolder: URL, into folder: URL, with converter: any ListConverter
    ) async -> GroupSource? {
        var texts: [String] = []
        for id in group.listIDs {
            guard let list = lists.first(where: { $0.id == id }) else { return nil }
            let file = listsFolder.appending(path: "\(id).txt")
            var raw = (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) }
            if raw == nil, case .ok(let body, _, _) = await fetch(list.url, maxBytes: BlocklistRefresh.maxListBytes) {
                raw = String(data: body, encoding: .utf8)
                if let raw { try? Data(raw.utf8).write(to: file, options: .atomic) }
            }
            guard let raw, BlocklistRefresh.looksLikeFilterList(raw) else { return nil }
            do {
                texts.append(
                    try await FilterListText.expand(raw, base: list.url) { url in
                        guard case .ok(let body, _, _) = await self.fetch(url, maxBytes: BlocklistRefresh.maxListBytes),
                            let text = String(data: body, encoding: .utf8)
                        else { throw URLError(.badServerResponse) }
                        return text
                    })
            } catch {
                Diagnostics.log(.storage, "Block list \(id): an include failed; kept the last good group")
                return nil
            }
        }
        do {
            let result = try await converter.convert(texts.joined(separator: "\n"))
            guard result.rules <= BlocklistGrouping.ruleLimit else { return nil }
            let data = Data(result.json.utf8)
            try FileManager.default.createDirectory(
                at: folder.appending(path: "groups", directoryHint: .isDirectory), withIntermediateDirectories: true)
            let source = GroupSource(
                group: group.name, listIDs: group.listIDs, sha256: RuleListIdentifier.sha256(data), rules: result.rules,
                origin: .updated)
            try data.write(to: UpdatedGroups.file(for: source, in: folder), options: .atomic)
            return source
        } catch {
            Diagnostics.log(.storage, "Converting block list group \(group.name) failed: \(error)")
            return nil
        }
    }

    /// One GET over the app's ephemeral session (no cookies, no cache, no credentials), refused
    /// past `maxBytes` while it streams.
    private func fetch(
        _ url: URL, ifNoneMatch: String? = nil, ifModifiedSince: String? = nil, maxBytes: Int
    ) async -> BlocklistRefresh.Response {
        var request = URLRequest(url: url, timeoutInterval: 30)
        if let ifNoneMatch { request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match") }
        if let ifModifiedSince { request.setValue(ifModifiedSince, forHTTPHeaderField: "If-Modified-Since") }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, url.scheme == "https" else { return .failed }
            if http.statusCode == 304 { return .notModified }
            guard http.statusCode == 200, http.expectedContentLength <= Int64(maxBytes) else { return .failed }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes { return .failed }
            }
            return .ok(
                body: data, etag: http.value(forHTTPHeaderField: "ETag"),
                lastModified: http.value(forHTTPHeaderField: "Last-Modified"))
        } catch {
            return .failed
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
        lists = BlocklistCatalog.lists(
            uBlock: data(BlocklistCatalog.uBlockCatalogURL), adGuard: data(BlocklistCatalog.adGuardCatalogURL))
    }

    private func saveChoices() {
        choices = choices.fitted(enabled: Set(enabledLists.map(\.id)))
        defaults.set(try? JSONEncoder().encode(choices), forKey: Self.choicesKey)
    }
}

/// The groups converted on the TV: their sources in `groups.json` and their JSON next to it,
/// named by identifier, in Library/Caches/Blocklists/groups.
enum UpdatedGroups {
    private struct Stored: Codable {
        var group: String
        var listIDs: [String]
        var sha256: String
        var rules: Int
    }

    nonisolated static func file(for source: GroupSource, in folder: URL) -> URL {
        folder.appending(path: "groups/\(source.identifier).json")
    }

    static func load() -> [GroupSource] {
        guard let folder = BlocklistLibrary.folder,
            let data = try? Data(contentsOf: folder.appending(path: "groups/groups.json")),
            let stored = try? JSONDecoder().decode([Stored].self, from: data)
        else { return [] }
        return stored.map {
            GroupSource(group: $0.group, listIDs: $0.listIDs, sha256: $0.sha256, rules: $0.rules, origin: .updated)
        }
    }

    /// Writes the index and deletes the JSON of groups no longer in it.
    static func save(_ sources: [GroupSource], in folder: URL) {
        let groups = folder.appending(path: "groups", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: groups, withIntermediateDirectories: true)
        let stored = sources.map { Stored(group: $0.group, listIDs: $0.listIDs, sha256: $0.sha256, rules: $0.rules) }
        try? JSONEncoder().encode(stored).write(to: groups.appending(path: "groups.json"), options: .atomic)
        let keep = Set(sources.map { "\($0.identifier).json" } + ["groups.json"])
        for name in (try? FileManager.default.contentsOfDirectory(atPath: groups.path)) ?? [] where !keep.contains(name)
        {
            try? FileManager.default.removeItem(at: groups.appending(path: name))
        }
    }
}
