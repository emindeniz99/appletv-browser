//
//  UserscriptLibrary.swift
//  Browser
//
//  The installed userscripts. The list (name, version, where from, digests, switches) lives in
//  UserDefaults within the add-ons' share of the defaults budget; each script's code lives in
//  `Library/Caches/AddOns/Userscripts/<id>/`, pinned by SHA-256: a file that no longer
//  matches is not run, and the script asks to be installed again. Built-in scripts come from the
//  app's bundle and only their switches are stored. Values the scripts store (`GM_setValue`) live
//  in the store in Caches and may be lost. Rules in docs/engine.md (Userscripts).
//

import BrowserCore
import BrowserStore
import Foundation
import Observation

extension Notification.Name {
    /// A userscript, an extension or a site rule was installed, removed or switched: pages pick
    /// it up from their next load.
    static let addOnsDidChange = Notification.Name("WBAddOnsDidChange")
}

/// A script that ships with the app: its file in the bundle, the digest it was reviewed at.
struct BuiltInUserscript {
    let id: String
    let resource: String
    /// What the switch in Settings says about it.
    let summary: LocalizedStringResource

    static let all: [BuiltInUserscript] = [
        BuiltInUserscript(
            id: "builtin.popup-blocker", resource: "popupblocker.user",
            summary: "AdGuard's pop-up blocker: stops pages from opening windows and new tabs you did not ask for.")
    ]
}

@MainActor @Observable
final class UserscriptLibrary {
    static let shared = UserscriptLibrary()

    /// Installed scripts, built-in ones first, then newest first.
    private(set) var scripts: [InstalledUserscript] = []

    /// A random value for this launch: handler names built from it cannot be guessed by a page.
    @ObservationIgnored let launchToken = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()

    struct Loaded {
        let metadata: UserscriptMetadata
        let matcher: ScriptMatcher
        let block: String
        /// The `@require` files in order, then the script itself.
        let code: [String]
    }

    @ObservationIgnored private var loaded: [String: Loaded] = [:]
    /// Scripts whose files are missing or no longer match their digest; they do not run.
    private(set) var broken: Set<String> = []
    /// Handler name to script id, for the scripts handed to pages this launch.
    @ObservationIgnored private var handlers: [String: String] = [:]

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "userscripts.installed"

    /// `Library/Caches/AddOns/Userscripts`: on the Apple TV an app can write only in Caches (writing
    /// under Application Support failed there), so tvOS may empty it; a missing file is then
    /// reported, never fetched again without the install sheet.
    static let folder: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appending(path: "AddOns/Userscripts", directoryHint: .isDirectory)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored =
            defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([InstalledUserscript].self, from: $0) }
            ?? []
        var list = stored.filter { record in
            !record.isBuiltIn || BuiltInUserscript.all.contains { $0.id == record.id }
        }
        for builtIn in BuiltInUserscript.all.reversed() where !list.contains(where: { $0.id == builtIn.id }) {
            guard let record = Self.builtInRecord(builtIn) else { continue }
            list.insert(record, at: 0)
        }
        // A built-in script's file changes with the app; keep its switches, take the rest anew.
        list = list.map { record in
            guard record.isBuiltIn, let builtIn = BuiltInUserscript.all.first(where: { $0.id == record.id }),
                var fresh = Self.builtInRecord(builtIn)
            else { return record }
            fresh.isEnabled = record.isEnabled
            fresh.runsInPrivateTabs = record.runsInPrivateTabs
            return fresh
        }
        scripts = list
    }

    private static func builtInRecord(_ builtIn: BuiltInUserscript) -> InstalledUserscript? {
        guard let url = Bundle.main.url(forResource: builtIn.resource, withExtension: "js"),
            let data = try? Data(contentsOf: url), let source = String(data: data, encoding: .utf8),
            case .success(let metadata) = UserscriptMetadata.parse(source)
        else { return nil }
        return InstalledUserscript(
            id: builtIn.id, name: metadata.name, namespace: metadata.namespace, version: metadata.version,
            sourceURL: nil, sha256: RuleListIdentifier.sha256(data), bytes: data.count, requires: [],
            isEnabled: false, isBuiltIn: true)
    }

    // MARK: Saving

    private func save() {
        let kept = DefaultsBudget.trimmed(scripts, to: DefaultsBudget.addOns)
        if kept.count < scripts.count {
            Diagnostics.log(.storage, "Userscripts list over its share; \(scripts.count - kept.count) left out")
        }
        defaults.set(try? JSONEncoder().encode(kept), forKey: Self.key)
        NotificationCenter.default.post(name: .addOnsDidChange, object: nil)
    }

    /// Whether one more script fits the add-ons' share, which extensions use too.
    func hasRoom(for record: InstalledUserscript) -> Bool {
        let others = scripts.filter { $0.id != record.id }
        let extensions = ExtensionLibrary.shared.extensions
        guard let mine = try? JSONEncoder().encode(others + [record]),
            let theirs = try? JSONEncoder().encode(extensions), let item = try? JSONEncoder().encode(record),
            item.count <= DefaultsBudget.addOns.maxItemBytes
        else { return false }
        return mine.count + theirs.count <= DefaultsBudget.addOns.maxBytes
            && others.count + extensions.count + 1 <= DefaultsBudget.addOns.maxItems
    }

    // MARK: Files

    private func directory(for id: String) -> URL? {
        Self.folder?.appending(path: id, directoryHint: .isDirectory)
    }

    /// The script's own source, as installed.
    func source(of record: InstalledUserscript) -> String? {
        if record.isBuiltIn {
            guard let builtIn = BuiltInUserscript.all.first(where: { $0.id == record.id }),
                let url = Bundle.main.url(forResource: builtIn.resource, withExtension: "js")
            else { return nil }
            return try? String(contentsOf: url, encoding: .utf8)
        }
        guard let url = directory(for: record.id)?.appending(path: "script.user.js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Reads and checks the script's files once per launch (and after an install).
    func load(_ record: InstalledUserscript) -> Loaded? {
        if let cached = loaded[record.id] { return cached }
        guard !broken.contains(record.id) else { return nil }
        func fail(_ why: String) -> Loaded? {
            broken.insert(record.id)
            Diagnostics.log(.engine, "Userscript \(record.name): \(why); not run")
            return nil
        }
        guard let source = source(of: record) else { return fail("its file is missing") }
        guard RuleListIdentifier.sha256(Data(source.utf8)) == record.sha256 else {
            return fail("its file no longer matches its digest")
        }
        var code: [String] = []
        for (index, pin) in record.requires.enumerated() {
            guard let url = directory(for: record.id)?.appending(path: "require-\(index).js"),
                let data = try? Data(contentsOf: url)
            else { return fail("@require \(pin.url) is missing") }
            guard RuleListIdentifier.sha256(data) == pin.sha256 else {
                return fail("@require \(pin.url) no longer matches its digest")
            }
            code.append(String(decoding: data, as: UTF8.self))
        }
        guard case .success(let metadata) = UserscriptMetadata.parse(source) else { return fail("no metadata") }
        code.append(source)
        let result = Loaded(
            metadata: metadata, matcher: ScriptMatcher(userscript: metadata),
            block: UserscriptMetadata.block(in: source).map(String.init) ?? "", code: code)
        loaded[record.id] = result
        return result
    }

    // MARK: Pages

    /// What a page gets: one injection per enabled script that may run on it. A script with
    /// `@noframes` that does not match the page is left out; one that may run in frames goes in
    /// and each frame checks its own address.
    func injections(for page: URL, isPrivate: Bool) -> [(id: String, injection: UserscriptInjection)] {
        var result: [(String, UserscriptInjection)] = []
        for record in scripts where record.runs(isPrivateTab: isPrivate && !TestMode.privateTabs) {
            guard let script = load(record) else { continue }
            let matchesPage = script.matcher.matches(page)
            if script.metadata.noframes, !matchesPage { continue }
            if script.matcher.matchesNothing { continue }
            let values =
                UserscriptRuntime.needsBridge(script.metadata)
                    || script.metadata.grantedFunctions.contains("GM_getValue")
                ? UserscriptHost.values(
                    BrowserStore.shared.scriptValues(owner: Self.owner(record.id)), owner: Self.owner(record.id),
                    isPrivate: isPrivate) : [:]
            let token = launchToken + "_" + record.id.filter { $0.isLetter || $0.isNumber }
            guard
                let injection = UserscriptRuntime.injection(
                    metadata: script.metadata, matcher: script.matcher, id: record.id, token: token, code: script.code,
                    values: values, metadataBlock: script.block)
            else { continue }
            if let handler = injection.handlerName { handlers[handler] = record.id }
            result.append((record.id, injection))
        }
        return result
    }

    /// The store owner of a script's values.
    static func owner(_ id: String) -> String { "userscript:" + id }

    /// The script a handler belongs to.
    func script(forHandler name: String) -> (record: InstalledUserscript, loaded: Loaded)? {
        guard let id = handlers[name], let record = scripts.first(where: { $0.id == id }), record.isEnabled,
            let script = load(record)
        else { return nil }
        return (record, script)
    }

    // MARK: Changes

    enum InstallError: Error {
        case full
        case files(String)
    }

    /// Installs `prepared`, or replaces the script with the same name and namespace (an update),
    /// keeping its switches and stored values. The files are written first; the list changes
    /// only when they are on disk.
    @discardableResult
    func install(_ prepared: PreparedUserscript) throws -> InstalledUserscript {
        let existing = scripts.first { !$0.isBuiltIn && $0.isSameScript(as: prepared.metadata) }
        let id = existing?.id ?? UUID().uuidString
        let record = InstalledUserscript(
            id: id, name: prepared.metadata.name, namespace: prepared.metadata.namespace,
            version: prepared.metadata.version, sourceURL: prepared.sourceURL.absoluteString,
            sha256: RuleListIdentifier.sha256(Data(prepared.source.utf8)), bytes: prepared.source.utf8.count,
            requires: prepared.requires.map(\.pin), isEnabled: existing?.isEnabled ?? true,
            runsInPrivateTabs: existing?.runsInPrivateTabs ?? false)
        guard hasRoom(for: record) else { throw InstallError.full }
        guard let folder = directory(for: id) else { throw InstallError.files("no Caches folder") }
        let files = FileManager.default
        let staging = folder.deletingLastPathComponent().appending(path: id + ".new", directoryHint: .isDirectory)
        do {
            try? files.removeItem(at: staging)
            try files.createDirectory(at: staging, withIntermediateDirectories: true)
            try Data(prepared.source.utf8).write(to: staging.appending(path: "script.user.js"))
            for (index, file) in prepared.requires.enumerated() {
                try file.data.write(to: staging.appending(path: "require-\(index).js"))
            }
            try? files.removeItem(at: folder)
            try files.moveItem(at: staging, to: folder)
        } catch {
            try? files.removeItem(at: staging)
            Diagnostics.log(.storage, "Saving an add-on's files failed: \(error)")
            throw InstallError.files(String(describing: error))
        }
        loaded[id] = nil
        broken.remove(id)
        scripts.removeAll { $0.id == id }
        let builtInCount = scripts.prefix { $0.isBuiltIn }.count
        scripts.insert(record, at: builtInCount)
        save()
        Diagnostics.log(.engine, "Userscript \(record.name) \(record.version) installed (\(record.totalBytes) bytes)")
        return record
    }

    func remove(_ id: String) {
        guard let record = scripts.first(where: { $0.id == id }), !record.isBuiltIn else { return }
        scripts.removeAll { $0.id == id }
        loaded[id] = nil
        broken.remove(id)
        if let folder = directory(for: id) { try? FileManager.default.removeItem(at: folder) }
        BrowserStore.shared.removeScriptValues(owner: Self.owner(id))
        UserscriptHost.privateValues[Self.owner(id)] = nil
        save()
    }

    func setEnabled(_ on: Bool, for id: String) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[index].isEnabled = on
        save()
    }

    func setRunsInPrivateTabs(_ on: Bool, for id: String) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[index].runsInPrivateTabs = on
        save()
    }

    /// The bytes a script's stored values take.
    func storedBytes(_ id: String) -> Int {
        BrowserStore.shared.scriptValueBytes(owner: Self.owner(id))
    }
}
