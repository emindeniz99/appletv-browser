//
//  ExtensionRules.swift
//  Browser
//
//  Each extension's declarativeNetRequest rules as one WebKit content rule list: its enabled
//  static rulesets, the dynamic rules it stored and the session rules it set in this run,
//  converted by `DeclarativeNetRequest`. A list is named after the extension and a digest of its
//  JSON (`wb-extension-<id>-<digest>`) in a store of its own in Caches, apart from the block
//  lists' (`ContentBlocker`), so neither ever removes the other's lists. A launch looks the name
//  up and compiles only on a miss. Web views attach the lists of the extensions that run in them
//  (private tabs only those the user allowed there), whatever the ad blocking setting says.
//  Rules WebKit cannot express are logged once per extension, never applied loosely. Rules in
//  docs/engine.md (Extensions).
//

import BrowserCore
import BrowserStore
import Foundation

extension Notification.Name {
    /// Posted when an extension's network rules list arrives, changes or goes.
    static let extensionRulesDidChange = Notification.Name("ExtensionRulesDidChange")
}

/// A WebKit object handed from a completion handler back to the main actor. WebKit calls the
/// content rule list store's handlers on the main thread, so it never crosses threads.
private struct OnMain<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

enum ExtensionRules {
    private struct Compiled {
        var identifier: String
        /// A digest of what the list was made from, so an unchanged extension costs nothing.
        var inputs: String
        var list: WebKitContentRuleList?
    }

    private static var compiled: [String: Compiled] = [:]
    /// `updateSessionRules`: in memory, for this run.
    private static var sessionRules: [String: [[String: Any]]] = [:]
    /// What was logged about each extension's skipped rules, so the same report is written once.
    private static var logged: [String: String] = [:]
    private static var last: Task<Void, Never>?
    private static var started = false

    static let identifierPrefix = "wb-extension-"

    /// Where the extensions' dynamic rules and ruleset choices are kept (the store in Caches).
    static func owner(_ id: String) -> String { "extension-rules:" + id }

    /// The active profile's store (`ProfileStorage`), so one profile's clean-up of lists no
    /// extension uses never takes another profile's. Nil for Guest.
    private static var store: WebKitContentRuleListStore? {
        let folder = ProfileStorage.current.extensionRuleListsFolder
        if let made = madeStore, made.folder == folder { return made.store }
        let store = folder.flatMap { folder in WebKitRuntime.contentRuleListStore?.store(with: folder) }
        madeStore = (folder, store)
        return store
    }
    private static var madeStore: (folder: URL?, store: WebKitContentRuleListStore?)?

    /// Leaving a profile: what was compiled and kept for its extensions goes from memory.
    static func reset() {
        last?.cancel()
        last = nil
        compiled = [:]
        sessionRules = [:]
        logged = [:]
        started = false
        madeStore = nil
    }

    private static var cache: WebKitContentRuleListCache? {
        WebKitRuntime.canCacheRuleLists ? (store as AnyObject?) as? WebKitContentRuleListCache : nil
    }

    /// The lists a web view attaches: each extension's that runs in this kind of tab.
    static func ruleLists(isPrivate: Bool) -> [WebKitContentRuleList] {
        if !started {
            started = true
            refreshSoon()
        }
        return ExtensionLibrary.shared.extensions.compactMap { record in
            record.runs(isPrivateTab: isPrivate) ? compiled[record.id]?.list : nil
        }
    }

    /// The name of the extension whose compiled list `identifier` is, for the blocked page's
    /// screen (C25); nil for any other list.
    static func extensionName(forRuleList identifier: String) -> String? {
        guard identifier.hasPrefix(identifierPrefix),
            let id = compiled.first(where: { $0.value.identifier == identifier })?.key
        else { return nil }
        return ExtensionLibrary.shared.record(id)?.name
    }

    /// Brings the lists up to date after an install, a switch or a removal.
    static func refreshSoon() {
        Task { await refresh() }
    }

    /// Brings every extension's list up to date, one update at a time.
    static func refresh() async {
        let previous = last
        let task = Task {
            await previous?.value
            await apply()
        }
        last = task
        await task.value
    }

    private static func apply() async {
        guard let store else { return }
        let library = ExtensionLibrary.shared
        var changed = false
        var keep: Set<String> = []
        for record in library.extensions where record.isEnabled {
            guard let loaded = library.load(record.id), let inputs = inputs(loaded) else {
                if compiled.removeValue(forKey: record.id) != nil { changed = true }
                continue
            }
            if let current = compiled[record.id], current.inputs == inputs.digest {
                keep.insert(current.identifier)
                continue
            }
            let made = await compile(loaded, rules: inputs.rules, store: store)
            compiled[record.id] = Compiled(identifier: made?.identifier ?? "", inputs: inputs.digest, list: made?.list)
            if let made { keep.insert(made.identifier) }
            changed = true
        }
        let installed = Set(library.extensions.filter(\.isEnabled).map(\.id))
        for id in compiled.keys where !installed.contains(id) {
            compiled[id] = nil
            changed = true
        }
        sessionRules = sessionRules.filter { library.record($0.key) != nil }
        if changed { NotificationCenter.default.post(name: .extensionRulesDidChange, object: nil) }
        await removeStale(keeping: keep)
    }

    /// The extension's rules and a digest of everything they came from; nil when it has none.
    private static func inputs(_ loaded: ExtensionLibrary.Loaded) -> (rules: [[String: Any]], digest: String)? {
        let id = loaded.record.id
        var rules: [[String: Any]] = []
        var source = Data()
        for rulesetID in enabledRulesets(loaded) {
            guard let ruleset = loaded.manifest.rulesets.first(where: { $0.id == rulesetID }) else { continue }
            guard let data = loaded.files[ruleset.path], let parsed = DeclarativeNetRequest.rules(in: data) else {
                logOnce(id, "Extension \(loaded.record.name): network ruleset \(rulesetID) is missing or not JSON")
                continue
            }
            rules += parsed
            source.append(data)
        }
        let dynamic = dynamicRules(id)
        rules += dynamic.rules
        source.append(Data(dynamic.json.utf8))
        if let session = sessionRules[id], !session.isEmpty,
            let data = try? JSONSerialization.data(withJSONObject: session, options: [.sortedKeys])
        {
            rules += session
            source.append(data)
        }
        guard !rules.isEmpty else { return nil }
        return (rules, RuleListIdentifier.sha256(source))
    }

    /// Converts and compiles the extension's rules, or finds the list in the store.
    private static func compile(
        _ loaded: ExtensionLibrary.Loaded, rules: [[String: Any]], store: WebKitContentRuleListStore
    ) async -> (identifier: String, list: WebKitContentRuleList)? {
        let id = loaded.record.id
        let conversion = DeclarativeNetRequest.convert(rules)
        report(loaded, conversion)
        guard let json = conversion.json else { return nil }
        let identifier = identifierPrefix + id + "-" + String(RuleListIdentifier.sha256(Data(json.utf8)).prefix(16))
        if let cache, let list = await lookUp(identifier, in: cache) { return (identifier, list) }
        let result: (WebKitContentRuleList?, NSError?) = await withCheckedContinuation { continuation in
            store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { list, error in
                continuation.resume(returning: OnMain((list, error as NSError?)))
            }
        }.value
        if let list = result.0 {
            Diagnostics.log(
                .engine, "Extension \(loaded.record.name): \(conversion.converted) network rules compiled")
            return (identifier, list)
        }
        let error = result.1
        Diagnostics.log(
            .engine,
            "Extension \(loaded.record.name): its network rules did not compile (\(error?.domain ?? "?") \(error?.code ?? 0) \(error?.userInfo[NSLocalizedDescriptionKey] ?? ""))"
        )
        return nil
    }

    /// Logs the rules left out, grouped by reason, once per extension and report.
    private static func report(_ loaded: ExtensionLibrary.Loaded, _ conversion: DeclarativeNetRequest.Conversion) {
        guard !conversion.skipped.isEmpty else { return }
        var counts: [String: Int] = [:]
        for skipped in conversion.skipped { counts[skipped.reason, default: 0] += 1 }
        let reasons = counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { "\($0.key) (\($0.value))" }.joined(separator: ", ")
        logOnce(
            loaded.record.id,
            "Extension \(loaded.record.name): \(conversion.skipped.count) network rules not supported here: \(reasons)")
    }

    private static func logOnce(_ id: String, _ line: String) {
        guard logged[id] != line else { return }
        logged[id] = line
        Diagnostics.log(.engine, line)
    }

    private static func lookUp(_ identifier: String, in cache: WebKitContentRuleListCache) async
        -> WebKitContentRuleList?
    {
        await withCheckedContinuation { continuation in
            cache.lookUpContentRuleList(forIdentifier: identifier) { list, _ in
                continuation.resume(returning: OnMain(list))
            }
        }.value
    }

    /// Removes the store's lists no extension uses now (an old version, a deleted extension).
    private static func removeStale(keeping keep: Set<String>) async {
        guard let cache else { return }
        let identifiers: [String] = await withCheckedContinuation { continuation in
            cache.getAvailableContentRuleListIdentifiers { continuation.resume(returning: $0 ?? []) }
        }
        for identifier in identifiers where identifier.hasPrefix(identifierPrefix) && !keep.contains(identifier) {
            _ = await withCheckedContinuation { continuation in
                cache.removeContentRuleList(forIdentifier: identifier) { continuation.resume(returning: $0 == nil) }
            }
        }
    }

    // MARK: The API

    private static let dynamicKey = "dynamic"
    private static let rulesetsKey = "rulesets"

    private static func dynamicRules(_ id: String) -> (rules: [[String: Any]], json: String) {
        let json = BrowserStore.shared.scriptValues(owner: owner(id))[dynamicKey] ?? "[]"
        return (DeclarativeNetRequest.rules(in: Data(json.utf8)) ?? [], json)
    }

    /// The rulesets `updateEnabledRulesets` turned on and off, kept with the dynamic rules.
    private static func rulesetChoices(_ id: String) -> (enabled: Set<String>, disabled: Set<String>) {
        guard let json = BrowserStore.shared.scriptValues(owner: owner(id))[rulesetsKey],
            let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: [String]]
        else { return ([], []) }
        return (Set(object["enabled"] ?? []), Set(object["disabled"] ?? []))
    }

    private static func enabledRulesets(_ loaded: ExtensionLibrary.Loaded) -> [String] {
        let choices = rulesetChoices(loaded.record.id)
        return DeclarativeNetRequest.enabledRulesets(
            loaded.manifest.rulesets, enabled: choices.enabled, disabled: choices.disabled)
    }

    /// One `declarativeNetRequest` call from the background or an extension page; the answer for
    /// the shim. Updates answer once the new list is attached.
    static func handle(
        _ loaded: ExtensionLibrary.Loaded, action: String, rules: String?, removeIds: [Int], enable: [String],
        disable: [String]
    ) async -> [String: Any] {
        let id = loaded.record.id
        switch action {
        case "getDynamic":
            return ["rules": dynamicRules(id).json]
        case "getSession":
            let session = sessionRules[id] ?? []
            let data = (try? JSONSerialization.data(withJSONObject: session)) ?? Data("[]".utf8)
            return ["rules": String(decoding: data, as: UTF8.self)]
        case "updateDynamic", "updateSession":
            guard let added = DeclarativeNetRequest.rules(in: Data((rules ?? "[]").utf8)) else {
                return ["error": "The rules are not a list of rules."]
            }
            let existing = action == "updateDynamic" ? dynamicRules(id).rules : sessionRules[id] ?? []
            switch DeclarativeNetRequest.update(existing, add: added, removeIds: removeIds) {
            case .failure(let error):
                return ["error": error.message]
            case .success(let updated):
                if action == "updateSession" {
                    sessionRules[id] = updated
                } else {
                    guard let data = try? JSONSerialization.data(withJSONObject: updated),
                        BrowserStore.shared.setScriptValue(
                            String(decoding: data, as: UTF8.self), forKey: dynamicKey, owner: owner(id))
                    else { return ["error": "The dynamic rules are too large to keep."] }
                }
            }
            await refresh()
            return [:]
        case "updateEnabled":
            let known = Set(loaded.manifest.rulesets.map(\.id))
            if let unknown = (enable + disable).first(where: { !known.contains($0) }) {
                return ["error": "Invalid ruleset id: \(unknown)."]
            }
            var choices = rulesetChoices(id)
            for ruleset in disable {
                choices.enabled.remove(ruleset)
                choices.disabled.insert(ruleset)
            }
            for ruleset in enable {
                choices.disabled.remove(ruleset)
                choices.enabled.insert(ruleset)
            }
            let object = ["enabled": choices.enabled.sorted(), "disabled": choices.disabled.sorted()]
            guard let data = try? JSONSerialization.data(withJSONObject: object),
                BrowserStore.shared.setScriptValue(
                    String(decoding: data, as: UTF8.self), forKey: rulesetsKey, owner: owner(id))
            else { return ["error": "The ruleset choices could not be kept."] }
            await refresh()
            return [:]
        case "getEnabled":
            return ["ids": enabledRulesets(loaded)]
        case "getAvailable":
            let used = enabledRulesets(loaded).compactMap { rulesetID in
                loaded.manifest.rulesets.first { $0.id == rulesetID }.flatMap { loaded.files[$0.path] }
                    .flatMap(DeclarativeNetRequest.rules(in:))?.count
            }.reduce(0, +)
            return ["count": max(0, DeclarativeNetRequest.maxStaticRules - used)]
        case "isRegex":
            return DeclarativeNetRequest.regexProblem(rules ?? "").map { ["problem": $0] } ?? [:]
        default:
            return ["error": "declarativeNetRequest.\(action) is not supported by this browser"]
        }
    }
}
