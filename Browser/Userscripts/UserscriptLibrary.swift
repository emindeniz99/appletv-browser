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
    /// The active profile's (`ProfileContext`).
    static var shared: UserscriptLibrary { ProfileContext.current.userscripts }

    /// Installed scripts, built-in ones first, then newest first.
    private(set) var scripts: [InstalledUserscript] = []

    /// Keys each handler's name (`UserscriptRuntime.handlerName`), so a page that read one load's
    /// token cannot work out the name a script would have. It never leaves the app.
    @ObservationIgnored private let handlerKey = UserscriptLibrary.random()
    /// Each script's hook and secret for this launch, made when first needed: random for each
    /// script, and no page sees them (`UserscriptChannel`,
    /// docs/bugs/2026-11-16-userscript-hook-name-links-sites.md). The handler's name and the
    /// page-value helper's event are each main-frame navigation's own (`PageWorldNames`): a page
    /// reads them in a frame it prepared before its first document
    /// (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
    @ObservationIgnored private var channels: [String: UserscriptChannel] = [:]

    private static func random() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

    /// The script's hook and secret for this launch, which the app's answers carry
    /// (`UserscriptRuntime.deliver`). Its handler's name is a navigation's
    /// (`channel(for:token:)`), so it is empty here.
    func channel(for id: String) -> UserscriptChannel {
        if let channel = channels[id] { return channel }
        let channel = UserscriptChannel(handlerName: "", hookName: "__wbUSHook" + Self.random(), secret: Self.random())
        channels[id] = channel
        return channel
    }

    /// The script's channel in the main-frame navigation whose userscript token is `token`
    /// (`PageWorldNames.userscripts`): that navigation's handler name, this launch's hook and secret.
    func channel(for id: String, token: String) -> UserscriptChannel {
        var channel = channel(for: id)
        channel.handlerName = UserscriptRuntime.handlerName(scriptID: id, token: token, key: handlerKey)
        return channel
    }

    struct Loaded {
        let metadata: UserscriptMetadata
        let matcher: ScriptMatcher
        let block: String
        /// The `@require` files in order, then the script itself.
        let code: [String]
        /// The `@resource` files by name.
        let resources: [String: UserscriptResource]
        /// The domains its own patterns name, which its requests may reach (`ConnectPolicy`).
        let ownHosts: [String]
    }

    @ObservationIgnored private var loaded: [String: Loaded] = [:]
    /// Scripts whose files are missing or no longer match their digest; they do not run.
    private(set) var broken: Set<String> = []

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "userscripts.installed"

    /// The profile's `Library/Caches/AddOns/Userscripts` (`ProfileStorage`): on the Apple TV an app
    /// can write only in Caches (writing under Application Support failed there), so tvOS may
    /// empty it; a missing file is then reported, never fetched again without the install sheet.
    /// Nil for Guest, which installs nothing.
    @ObservationIgnored private let folder: URL?

    init(defaults: UserDefaults, folder: URL?) {
        self.defaults = defaults
        self.folder = folder
        let stored =
            defaults.storedList(forKey: Self.key) { try? JSONDecoder().decode([InstalledUserscript].self, from: $0) }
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
        folder?.appending(path: id, directoryHint: .isDirectory)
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
        var resources: [String: UserscriptResource] = [:]
        if let digest = record.resourcesSHA256 {
            guard let url = directory(for: record.id)?.appending(path: "resources.json"),
                let manifest = try? Data(contentsOf: url), RuleListIdentifier.sha256(manifest) == digest,
                let pins = try? JSONDecoder().decode([PinnedResource].self, from: manifest)
            else { return fail("its @resource list is missing or changed") }
            for (index, resource) in pins.enumerated() {
                guard let url = directory(for: record.id)?.appending(path: "resource-\(index)"),
                    let data = try? Data(contentsOf: url)
                else { return fail("@resource \(resource.name) is missing") }
                guard RuleListIdentifier.sha256(data) == resource.file.sha256 else {
                    return fail("@resource \(resource.name) no longer matches its digest")
                }
                resources[resource.name] = UserscriptResource(mimeType: resource.mimeType, data: data)
            }
        }
        guard case .success(let metadata) = UserscriptMetadata.parse(source) else { return fail("no metadata") }
        code.append(source)
        let result = Loaded(
            metadata: metadata, matcher: ScriptMatcher(userscript: metadata),
            block: UserscriptMetadata.block(in: source).map(String.init) ?? "", code: code, resources: resources,
            ownHosts: ConnectPolicy.ownHosts(of: metadata))
        loaded[record.id] = result
        return result
    }

    // MARK: Pages

    /// What a page gets: one injection per enabled script that may run on it, and before it, for a
    /// page-world script that goes in at document end, its binding at document start. A script
    /// with `@noframes` that does not match the page is left out; one that may run in frames goes
    /// in and each frame checks its own address. `names` are the main-frame navigation's
    /// (`PageWorldNames`): the handlers' names and the page-value helper's event come from them.
    func injections(
        for page: URL, isPrivate: Bool, names: PageWorldNames
    ) -> [(id: String, injection: UserscriptInjection)] {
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
            guard
                let injection = UserscriptRuntime.injection(
                    metadata: script.metadata, matcher: script.matcher, id: record.id,
                    channel: channel(for: record.id, token: names.userscripts), code: script.code, values: values,
                    resources: script.resources, metadataBlock: script.block,
                    amongPageScripts: record.isAmongPageScripts, pageValues: names.pageValues)
            else { continue }
            if let binding = UserscriptRuntime.bindingInjection(for: injection) { result.append((record.id, binding)) }
            result.append((record.id, injection))
        }
        // One helper in the page's world for the scripts whose `unsafeWindow` reads page values, at
        // document start and before the page's scripts; in frames when one of them runs there.
        let readers = result.filter { $0.1.readsPageValues }
        if !readers.isEmpty {
            result.append(
                (
                    "page-values",
                    UserscriptRuntime.pageValueInjection(
                        event: names.pageValues, mainFrameOnly: readers.allSatisfy { $0.1.mainFrameOnly })
                ))
        }
        return result
    }

    /// The world a script's answers go to: nil for the page's, else its own world's name. The same
    /// rule as its injection, the user's switch included.
    func world(of record: InstalledUserscript, _ loaded: Loaded) -> String? {
        switch UserscriptRuntime.world(loaded.metadata, id: record.id, amongPageScripts: record.isAmongPageScripts) {
        case .page: nil
        case .isolated(let name): name
        }
    }

    /// The store owner of a script's values.
    static func owner(_ id: String) -> String { "userscript:" + id }

    /// The store owner of the hosts the user let a script reach, or not (`ConnectPolicy`).
    static func connectOwner(_ id: String) -> String { "userscript-connect:" + id }

    /// The script a handler belongs to: the one whose name for the handler's navigation it is
    /// (`UserscriptRuntime.scriptID(ofHandler:)`).
    func script(forHandler name: String) -> (record: InstalledUserscript, loaded: Loaded)? {
        guard let id = UserscriptRuntime.scriptID(ofHandler: name, among: scripts.map(\.id), key: handlerKey)
        else { return nil }
        return script(id: id)
    }

    /// An enabled script that loads.
    func script(id: String) -> (record: InstalledUserscript, loaded: Loaded)? {
        guard let record = scripts.first(where: { $0.id == id }), record.isEnabled, let script = load(record)
        else { return nil }
        return (record, script)
    }

    // MARK: Changes

    enum InstallError: Error {
        case full
        /// It has no address to fetch it from again, and the add-on copy has no room for it.
        case noCopyRoom
        case files(String)
    }

    /// Installs `prepared`, or replaces the script with the same name and namespace (an update),
    /// keeping its switches and stored values. The files are written first; the list changes
    /// only when they are on disk.
    /// What "Run among the page's scripts" starts as on the install sheet for `prepared`: off for a
    /// new script, else what the install would keep (`InstalledUserscript.keepsRunningAmongPageScripts`).
    func startsAmongPageScripts(_ prepared: PreparedUserscript) -> Bool {
        let existing =
            prepared.replaces.flatMap { old in scripts.first { $0.id == old.id && !$0.isBuiltIn } }
            ?? scripts.first { !$0.isBuiltIn && $0.isSameScript(as: prepared.metadata) }
        let carry =
            prepared.changesSource
            ? .nothing
            : InstalledUserscript.carryOver(from: existing, to: prepared.origin, isItsUpdate: prepared.replaces != nil)
        return InstalledUserscript.keepsRunningAmongPageScripts(
            existing, carry: carry, old: existing.flatMap(installedMetadata), new: prepared.metadata)
    }

    /// The metadata of the code installed now, for Settings; nil when its file is gone.
    func metadata(of record: InstalledUserscript) -> UserscriptMetadata? { installedMetadata(record) }

    /// The metadata of the code installed now, read from its file.
    private func installedMetadata(_ record: InstalledUserscript) -> UserscriptMetadata? {
        load(record)?.metadata
    }

    /// `amongPageScripts` is the install sheet's "Run among the page's scripts", which the user saw
    /// with its warning; it counts only for a script that offers it.
    @discardableResult
    func install(_ prepared: PreparedUserscript, amongPageScripts: Bool = false) throws -> InstalledUserscript {
        // The script the sheet said it replaces (an update or an edit keeps its id even when its
        // name changed), else one with the same name and namespace.
        let existing =
            prepared.replaces.flatMap { old in scripts.first { $0.id == old.id && !$0.isBuiltIn } }
            ?? scripts.first { !$0.isBuiltIn && $0.isSameScript(as: prepared.metadata) }
        // A script that takes another's place by name alone, from somewhere else, starts afresh:
        // without the old one's stored values, the hosts the user let it reach, and off in
        // private tabs (`InstalledUserscript.carryOver`).
        let carry =
            prepared.changesSource
            ? .nothing
            : InstalledUserscript.carryOver(from: existing, to: prepared.origin, isItsUpdate: prepared.replaces != nil)
        let provenance = InstalledUserscript.provenance(of: prepared.origin, replacing: existing)
        let pins = prepared.resources.map { PinnedResource(name: $0.name, file: $0.file.pin, mimeType: $0.mimeType) }
        let manifest = pins.isEmpty ? nil : try? JSONEncoder().encode(pins)
        let id = existing?.id ?? UUID().uuidString
        let record = InstalledUserscript(
            id: id, name: prepared.metadata.name, namespace: prepared.metadata.namespace,
            version: prepared.metadata.version, sourceURL: provenance.sourceURL,
            sha256: RuleListIdentifier.sha256(Data(prepared.source.utf8)), bytes: prepared.source.utf8.count,
            requires: prepared.requires.map(\.pin),
            resourcesSHA256: manifest.map(RuleListIdentifier.sha256),
            resourceBytes: pins.isEmpty ? nil : pins.reduce(0) { $0 + $1.file.bytes },
            isEnabled: existing?.isEnabled ?? true,
            runsInPrivateTabs: carry.privateTabs ? existing?.runsInPrivateTabs ?? false : false,
            fileName: provenance.fileName,
            edited: provenance.edited,
            runsAmongPageScripts: amongPageScripts && UserscriptRuntime.offersPageWorldChoice(prepared.metadata)
                ? true : nil)
        guard hasRoom(for: record) else { throw InstallError.full }
        let contents = Self.files(of: prepared, manifest: manifest)
        // With no address, the copy in UserDefaults is all there is after a purge.
        guard record.canBeFetchedAgain || AddOnCopy.fits(userscript: id, files: contents.map(\.data)) else {
            throw InstallError.noCopyRoom
        }
        try write(contents, id: id)
        if let existing, carry != .everything {
            if !carry.connectAnswers {
                BrowserStore.shared.removeScriptValues(owner: Self.connectOwner(existing.id))
                UserscriptHost.forgetAnswers(existing.id)
            }
            if !carry.values {
                BrowserStore.shared.removeScriptValues(owner: Self.owner(existing.id))
                UserscriptHost.forgetValues(existing.id)
            }
            Diagnostics.log(
                .engine,
                "Userscript \(record.name) came from somewhere else; its stored values and the hosts it was let reach are forgotten"
            )
        }
        loaded[id] = nil
        broken.remove(id)
        scripts.removeAll { $0.id == id }
        let builtInCount = scripts.prefix { $0.isBuiltIn }.count
        scripts.insert(record, at: builtInCount)
        availableUpdates[id] = nil
        save()
        Diagnostics.log(.engine, "Userscript \(record.name) \(record.version) installed (\(record.totalBytes) bytes)")
        return record
    }

    /// The files of a script as its folder holds them.
    private static func files(of prepared: PreparedUserscript, manifest: Data?) -> [(name: String, data: Data)] {
        var files = [(name: "script.user.js", data: Data(prepared.source.utf8))]
        for (index, file) in prepared.requires.enumerated() { files.append(("require-\(index).js", file.data)) }
        for (index, resource) in prepared.resources.enumerated() {
            files.append(("resource-\(index)", resource.file.data))
        }
        if let manifest { files.append(("resources.json", manifest)) }
        return files
    }

    /// Writes a script's folder whole: into a staging folder first, which then takes its place.
    private func write(_ contents: [(name: String, data: Data)], id: String) throws {
        guard let folder = directory(for: id) else { throw InstallError.files("no Caches folder") }
        let files = FileManager.default
        let staging = folder.deletingLastPathComponent().appending(path: id + ".new", directoryHint: .isDirectory)
        do {
            try? files.removeItem(at: staging)
            try files.createDirectory(at: staging, withIntermediateDirectories: true)
            for file in contents { try file.data.write(to: staging.appending(path: file.name)) }
            try? files.removeItem(at: folder)
            try files.moveItem(at: staging, to: folder)
        } catch {
            try? files.removeItem(at: staging)
            Diagnostics.log(.storage, "Saving an add-on's files failed: \(error)")
            throw InstallError.files(String(describing: error))
        }
    }

    /// Whether the script's own file is in Caches (a purge takes it).
    func hasFiles(_ record: InstalledUserscript) -> Bool {
        guard let url = directory(for: record.id)?.appending(path: "script.user.js") else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Puts back the files of `record`, which a purge took, from `prepared`, fetched again from its
    /// address: only when the script, each `@require` and the `@resource` list match the record's
    /// digests (docs/storage.md, Add-on code). False changes nothing; the caller shows the sheet.
    func restoreFiles(_ record: InstalledUserscript, from prepared: PreparedUserscript) -> Bool {
        let pins = prepared.resources.map { PinnedResource(name: $0.name, file: $0.file.pin, mimeType: $0.mimeType) }
        let manifest = pins.isEmpty ? nil : try? JSONEncoder().encode(pins)
        guard RuleListIdentifier.sha256(Data(prepared.source.utf8)) == record.sha256,
            prepared.requires.map(\.pin) == record.requires,
            manifest.map(RuleListIdentifier.sha256) == record.resourcesSHA256,
            (try? write(Self.files(of: prepared, manifest: manifest), id: record.id)) != nil
        else { return false }
        loaded[record.id] = nil
        broken.remove(record.id)
        NotificationCenter.default.post(name: .addOnsDidChange, object: nil)
        return true
    }

    func remove(_ id: String) {
        guard let record = scripts.first(where: { $0.id == id }), !record.isBuiltIn else { return }
        scripts.removeAll { $0.id == id }
        loaded[id] = nil
        broken.remove(id)
        if let folder = directory(for: id) { try? FileManager.default.removeItem(at: folder) }
        BrowserStore.shared.removeScriptValues(owner: Self.owner(id))
        BrowserStore.shared.removeScriptValues(owner: Self.connectOwner(id))
        UserscriptHost.forget(id)
        availableUpdates[id] = nil
        save()
    }

    func setEnabled(_ on: Bool, for id: String) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        // Restored code waits for the TV's Install (`RestoredAddOns`), whoever turns it on.
        guard RestoredAddOns.allowsSwitch(to: on, held: scripts[index].held) else {
            Diagnostics.log(.storage, "A restored userscript was not turned on: it waits for the TV's Install")
            return
        }
        scripts[index].isEnabled = on
        save()
    }

    /// Held scripts whose code is here, waiting for the TV's Install: a restore's, or one from
    /// iCloud once its code was fetched again. A held record without its code is not asked about
    /// until the code comes (docs/storage.md, Add-ons from iCloud).
    var heldScripts: [InstalledUserscript] { scripts.filter { $0.held != nil && hasFiles($0) } }

    /// Install on the TV: each script the question listed gets the switch the backup or the
    /// other TV had. Only those: code that arrived while the question was up was not shown.
    func releaseHeld(_ ids: Set<String>) {
        guard scripts.contains(where: { ids.contains($0.id) && $0.held != nil }) else { return }
        scripts = scripts.map { ids.contains($0.id) ? RestoredAddOns.release($0) : $0 }
        save()
    }

    /// "Run among the page's scripts", from the script's settings on the TV only (its control is
    /// `tvOnly.`, so a paired phone cannot flip it). Only for a script that offers it.
    func setRunsAmongPageScripts(_ on: Bool, for id: String) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        if on {
            guard let metadata = installedMetadata(scripts[index]), UserscriptRuntime.offersPageWorldChoice(metadata)
            else { return }
        }
        scripts[index].runsAmongPageScripts = on ? true : nil
        Diagnostics.log(.engine, "Userscript \(scripts[index].name): run among the page's scripts \(on ? "on" : "off")")
        save()
    }

    func setRunsInPrivateTabs(_ on: Bool, for id: String) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[index].runsInPrivateTabs = on
        save()
    }

    // MARK: Update checks

    /// Newer versions the daily check found, by script id. Settings marks them; the update itself
    /// still goes through the install sheet. Kept in the store in Caches, beside the time of the
    /// last check (`updatesOwner`).
    private(set) var availableUpdates: [String: String] = [:] {
        didSet { if availableUpdates != oldValue { saveUpdates() } }
    }
    private static let updatesOwner = "userscripts:updates"
    private static let lastCheckKey = "@lastCheck"
    /// How often the check runs on its own.
    static let updateInterval: TimeInterval = 24 * 60 * 60
    @ObservationIgnored private var updatesLoaded = false

    private func loadUpdates() {
        guard !updatesLoaded else { return }
        updatesLoaded = true
        var stored = BrowserStore.shared.scriptValues(owner: Self.updatesOwner)
        stored[Self.lastCheckKey] = nil
        availableUpdates = stored.filter { id, _ in scripts.contains { $0.id == id } }
    }

    private func saveUpdates() {
        let stored = BrowserStore.shared.scriptValues(owner: Self.updatesOwner)
        for (key, _) in stored where key != Self.lastCheckKey && availableUpdates[key] == nil {
            BrowserStore.shared.removeScriptValue(forKey: key, owner: Self.updatesOwner)
        }
        for (id, version) in availableUpdates where stored[id] != version {
            _ = BrowserStore.shared.setScriptValue(version, forKey: id, owner: Self.updatesOwner)
        }
    }

    /// At launch: when the last check is a day old, reads each installed script's update address
    /// and notes a newer version. Nothing is installed; returns how many scripts have an update
    /// now, or nil when the check was not due.
    func checkForUpdatesIfDue(now: Date = Date()) async -> Int? {
        loadUpdates()
        let stored = BrowserStore.shared.scriptValues(owner: Self.updatesOwner)[Self.lastCheckKey]
        if let last = stored.flatMap(Double.init), now.timeIntervalSince1970 - last < Self.updateInterval {
            return nil
        }
        _ = BrowserStore.shared.setScriptValue(
            String(now.timeIntervalSince1970), forKey: Self.lastCheckKey, owner: Self.updatesOwner)
        var found = 0
        // A script from a file or the phone may still name an update address (`@updateURL`).
        for record in scripts where !record.isBuiltIn {
            do {
                if case .available(let version) = try await UserscriptInstaller.checkVersion(record) {
                    availableUpdates[record.id] = version
                    found += 1
                } else {
                    availableUpdates[record.id] = nil
                }
            } catch {
                Diagnostics.log(
                    .engine, "Userscript \(record.name): the update check failed (\(error.localizedDescription))")
            }
        }
        Diagnostics.log(
            .engine,
            "Userscript update check: \(found) of \(scripts.filter { !$0.isBuiltIn }.count) have a newer version")
        return availableUpdates.count
    }

    /// The bytes a script's stored values take.
    func storedBytes(_ id: String) -> Int {
        BrowserStore.shared.scriptValueBytes(owner: Self.owner(id))
    }
}
