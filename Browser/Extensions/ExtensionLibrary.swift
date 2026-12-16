//
//  ExtensionLibrary.swift
//  Browser
//
//  The installed extensions. Each one's record lives in UserDefaults within the add-ons' share;
//  the downloaded file itself is kept in `Library/Caches/AddOns/Extensions/<id>.bin`,
//  pinned by its SHA-256, and unpacked in memory when the extension is first needed in a launch:
//  a file that no longer matches is not run. Rules in docs/engine.md (Extensions).
//

import BrowserCore
import BrowserStore
import Foundation
import Observation

/// An extension fetched for the install sheet; nothing of it has run.
struct PreparedExtension {
    /// The address it was fetched from; nil for a file picked on the phone (`fileName`).
    let sourceURL: URL?
    let fileName: String?
    /// The id it installs under: from its address, or from its manifest's name for a file.
    let id: String
    let data: Data
    let archive: ExtensionArchive
    let manifest: ExtensionManifest
    /// The namespaces its code calls that the host does not provide.
    let missingNamespaces: [String]
    /// Its enabled static network rules: how many, and how many WebKit cannot express.
    let networkRules: (total: Int, skipped: Int)
    let replaces: InstalledExtension?
    var sha256: String { RuleListIdentifier.sha256(data) }
    var unpackedBytes: Int { archive.files.values.reduce(0) { $0 + $1.count } }
}

@MainActor @Observable
final class ExtensionLibrary {
    /// The active profile's (`ProfileContext`).
    static var shared: ExtensionLibrary { ProfileContext.current.extensions }

    private(set) var extensions: [InstalledExtension] = []
    /// Extensions whose file is missing or changed on disk; they do not run.
    private(set) var broken: Set<String> = []

    @ObservationIgnored let launchToken = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()

    struct Loaded {
        /// The record as it is now: `load` fills in the current one, so a switch or a grant
        /// changed since the files were read counts at once.
        var record: InstalledExtension
        let manifest: ExtensionManifest
        /// manifest.json with its messages filled in, for `runtime.getManifest`.
        let manifestJSON: String
        let messages: ExtensionMessages
        let files: [String: Data]
    }

    @ObservationIgnored private var loaded: [String: Loaded] = [:]
    /// Extensions installed in this launch that have not yet had `runtime.onInstalled`: its
    /// details, `install`, or `update` with the version replaced (Chrome fires both, and
    /// extensions make their menu items and rules in either).
    @ObservationIgnored var pendingInstallEvents: [String: [String: String]] = [:]

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "extensions.installed"

    /// The profile's `Library/Caches/AddOns/Extensions` (`ProfileStorage`): on the Apple TV an app
    /// can write only in Caches (writing under Application Support failed there), so tvOS may
    /// empty it; a missing file is then reported, never fetched again without the install sheet.
    /// Nil for Guest, which installs nothing.
    private let folder: URL?

    init(defaults: UserDefaults, folder: URL?) {
        self.defaults = defaults
        self.folder = folder
        extensions =
            defaults.storedList(forKey: Self.key) { try? JSONDecoder().decode([InstalledExtension].self, from: $0) }
            ?? []
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(extensions), forKey: Self.key)
        NotificationCenter.default.post(name: .addOnsDidChange, object: nil)
        ExtensionRules.refreshSoon()
    }

    /// The add-ons' share holds userscripts and extensions together.
    func hasRoom(for record: InstalledExtension) -> Bool {
        let others = extensions.filter { $0.id != record.id }
        guard let scripts = try? JSONEncoder().encode(UserscriptLibrary.shared.scripts),
            let mine = try? JSONEncoder().encode(others + [record])
        else { return false }
        return scripts.count + mine.count <= DefaultsBudget.addOns.maxBytes
            && UserscriptLibrary.shared.scripts.count + others.count + 1 <= DefaultsBudget.addOns.maxItems
    }

    private func file(for id: String) -> URL? { folder?.appending(path: id + ".bin") }

    static func owner(_ id: String) -> String { "extension:" + id }
    /// What the host keeps for the extension besides its storage: registered content scripts and
    /// menu items.
    static func hostOwner(_ id: String) -> String { AddOnPaths.hostOwner(extension: id) }

    // MARK: Registered content scripts and menus

    @ObservationIgnored private var registered: [String: [RegisteredContentScript]] = [:]
    @ObservationIgnored private var menus: [String: ExtensionMenus] = [:]
    // The backup carries these two keys (`AddOnPaths.hostKeys`).
    private static let registeredKey = AddOnPaths.registeredScriptsKey
    private static let menusKey = AddOnPaths.menusKey

    /// `scripting.registerContentScripts`' scripts: those kept across launches from the store, and
    /// those of this launch.
    func registeredScripts(_ id: String) -> [RegisteredContentScript] {
        if let cached = registered[id] { return cached }
        let json = BrowserStore.shared.scriptValues(owner: Self.hostOwner(id))[Self.registeredKey] ?? "[]"
        let list = (try? JSONDecoder().decode([RegisteredContentScript].self, from: Data(json.utf8))) ?? []
        registered[id] = list
        return list
    }

    /// Replaces the registered scripts; those that persist are stored. A list too large for the
    /// store is kept for this launch only, and the log says so. The web views hear of it: their
    /// CSS is a style sheet each one holds (`styleSheets`), not a script of the next load.
    func setRegisteredScripts(_ id: String, _ list: [RegisteredContentScript]) {
        registered[id] = list
        defer { NotificationCenter.default.post(name: .addOnsDidChange, object: nil) }
        let kept = list.filter(\.persistAcrossSessions)
        let json = (try? JSONEncoder().encode(kept)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        if !BrowserStore.shared.setScriptValue(json, forKey: Self.registeredKey, owner: Self.hostOwner(id)) {
            BrowserStore.shared.removeScriptValue(forKey: Self.registeredKey, owner: Self.hostOwner(id))
            Diagnostics.log(
                .storage,
                "Extension \(record(id)?.name ?? id): registered content scripts too large to keep (\(json.utf8.count) bytes); kept for this launch"
            )
        }
    }

    /// The extension's menu items (`contextMenus`), kept across launches as Chrome keeps them.
    func menuItems(_ id: String) -> ExtensionMenus {
        if let cached = menus[id] { return cached }
        let json = BrowserStore.shared.scriptValues(owner: Self.hostOwner(id))[Self.menusKey] ?? "{}"
        let value = (try? JSONDecoder().decode(ExtensionMenus.self, from: Data(json.utf8))) ?? ExtensionMenus()
        menus[id] = value
        return value
    }

    func setMenuItems(_ id: String, _ value: ExtensionMenus) {
        menus[id] = value
        let json = (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        BrowserStore.shared.setScriptValue(json, forKey: Self.menusKey, owner: Self.hostOwner(id))
    }

    /// The background page started again: its menu items may be made again without an error.
    func backgroundStarted(_ id: String) {
        var value = menuItems(id)
        value.madeThisLaunch = []
        menus[id] = value
    }

    // MARK: Loading

    func record(_ id: String) -> InstalledExtension? { extensions.first { $0.id == id } }

    /// The extension's files and manifest, read once per launch, or nil when it cannot run.
    func load(_ id: String) -> Loaded? {
        if var cached = loaded[id] {
            if let current = record(id) { cached.record = current }
            return cached
        }
        guard let record = record(id), !broken.contains(id) else { return nil }
        func fail(_ why: String) -> Loaded? {
            broken.insert(id)
            Diagnostics.log(.engine, "Extension \(record.name): \(why); not run")
            return nil
        }
        guard let url = file(for: id), let data = try? Data(contentsOf: url) else { return fail("its file is missing") }
        guard RuleListIdentifier.sha256(data) == record.sha256 else {
            return fail("its file no longer matches its digest")
        }
        guard let archive = try? ExtensionArchive(data: data), let manifestData = archive.files["manifest.json"]
        else { return fail("its file does not unpack") }
        let messages = ExtensionMessages(
            files: archive.files, preferred: Locale.preferredLanguages,
            defaultLocale: ExtensionManifest.defaultLocale(in: manifestData))
        guard case .success(let manifest) = ExtensionManifest.parse(manifestData, messages: messages) else {
            return fail("its manifest does not read")
        }
        let result = Loaded(
            record: record, manifest: manifest,
            manifestJSON: ExtensionManifest.localizedJSON(manifestData, messages: messages),
            messages: messages, files: archive.files)
        loaded[id] = result
        return result
    }

    // MARK: Pages

    static func worldName(_ id: String) -> String { "wb-extension-" + id }
    func handlerName(_ id: String) -> String { ExtensionHost.handlerPrefix + launchToken + "_" + id }
    func replyName(_ id: String) -> String { "__wbExtReply_" + launchToken + "_" + id }

    /// The shim a content script of `loaded` gets.
    func contentShim(_ loaded: Loaded, isPrivate: Bool) -> String {
        ExtensionRuntime.shim(
            ExtensionRuntime.Context(
                id: loaded.record.id, manifestJSON: loaded.manifestJSON, messages: loaded.messages,
                uiLanguage: Locale.preferredLanguages.first ?? "en", handlerName: handlerName(loaded.record.id),
                replyName: replyName(loaded.record.id), isBackground: false,
                isFirefoxBuild: loaded.manifest.isFirefoxBuild, isPrivateTab: isPrivate,
                acceptLanguages: LanguageSettings.shared.acceptLanguages))
    }

    /// An extension's content script entries: the manifest's first, then those registered at run
    /// time, each narrowed to the hosts the extension holds
    /// (docs/bugs/2026-11-15-extension-optional-permissions-granted.md).
    func contentEntries(_ loaded: Loaded) -> [ExtensionManifest.ContentScript] {
        let hosts = ExtensionPermissions.hosts(in: loaded.manifest, granted: loaded.record.granted)
        return loaded.manifest.contentScripts
            + registeredScripts(loaded.record.id).compactMap { $0.contentScript(within: hosts) }
    }

    /// The content scripts' CSS of every extension that runs in this kind of tab, as user style
    /// sheets each web view holds: WebKit gives each to the documents its patterns match, from
    /// their start, and the page can neither read nor remove it. Entries whose patterns WebKit
    /// cannot hold go in at commit instead (`ExtensionStyles`).
    func styleSheets(isPrivate: Bool) -> [PageStyleSheet] {
        guard WebKitRuntime.canHostExtensions else { return [] }
        var sheets: [PageStyleSheet] = []
        for record in extensions where record.runs(isPrivateTab: isPrivate) {
            guard let loaded = load(record.id) else { continue }
            for entry in contentEntries(loaded) {
                sheets += ExtensionStyleSheets.contentSheets(entry) { path in
                    loaded.files[path].map { String(decoding: $0, as: UTF8.self) }
                }
            }
        }
        return sheets
    }

    /// The content scripts of every extension that runs on `page`: the shim, then each entry's
    /// files, in the extension's own world (or the page's for `world: "MAIN"`), the manifest's
    /// entries first (`contentEntries`). Their CSS is no script (`styleSheets`).
    func pageScripts(for page: URL, isPrivate: Bool) -> [PageScript] {
        guard WebKitRuntime.canHostExtensions else { return [] }
        var scripts: [PageScript] = []
        for record in extensions where record.runs(isPrivateTab: isPrivate) {
            guard let loaded = load(record.id) else { continue }
            let entries = contentEntries(loaded)
            guard entries.contains(where: { $0.allFrames || $0.matcher.matches(page) }) else { continue }
            let world = PageScript.World.named(Self.worldName(record.id))
            let anyAllFrames = entries.contains(where: \.allFrames)
            scripts.append(
                PageScript(
                    source: contentShim(loaded, isPrivate: isPrivate), injectionTime: 0, mainFrameOnly: !anyAllFrames,
                    world: world,
                    handlerName: handlerName(record.id)))
            for entry in entries {
                guard entry.allFrames || entry.matcher.matches(page) else { continue }
                let entryWorld: PageScript.World = entry.mainWorld ? .page : world
                for path in entry.js {
                    guard let code = loaded.files[path] else {
                        Diagnostics.log(.engine, "Extension \(record.name): content script \(path) is not in its file")
                        continue
                    }
                    scripts.append(
                        PageScript(
                            source: ExtensionRuntime.contentFile(
                                String(decoding: code, as: UTF8.self), matcher: entry.matcher,
                                allFrames: entry.allFrames),
                            injectionTime: entry.runAt == .documentStart ? 0 : 1, mainFrameOnly: !entry.allFrames,
                            world: entryWorld))
                }
            }
        }
        return scripts
    }

    // MARK: Changes

    enum InstallError: Error {
        case full
        /// It has no address to fetch it from again, and the add-on copy has no room for it.
        case noCopyRoom
        case files(String)
    }

    /// Installs `prepared`, or replaces the extension from the same address, keeping its switches
    /// and stored data.
    @discardableResult
    func install(_ prepared: PreparedExtension) throws -> InstalledExtension {
        let id = prepared.id
        let existing = record(id)
        let record = InstalledExtension(
            id: id, name: prepared.manifest.name, version: prepared.manifest.version,
            sourceURL: prepared.sourceURL?.absoluteString ?? "", sha256: prepared.sha256, bytes: prepared.data.count,
            isEnabled: existing?.isEnabled ?? true, runsInPrivateTabs: existing?.runsInPrivateTabs ?? false,
            fileName: prepared.fileName.map { String($0.prefix(UserscriptEdit.maxFileName)) },
            // As in Chrome, what the person allowed stays across an update, within what it still declares.
            grantedPermissions: existing?.grantedPermissions?.filter(
                ExtensionPermissions.optional(in: prepared.manifest).contains))
        guard hasRoom(for: record) else { throw InstallError.full }
        // From a file picked on the phone, the copy in UserDefaults is all there is after a purge.
        guard record.canBeFetchedAgain || AddOnCopy.fits(extension: id, data: prepared.data) else {
            throw InstallError.noCopyRoom
        }
        guard let url = file(for: id) else { throw InstallError.files("no Caches folder") }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try prepared.data.write(to: url, options: .atomic)
        } catch {
            Diagnostics.log(.storage, "Saving an add-on's files failed: \(error)")
            throw InstallError.files(String(describing: error))
        }
        ExtensionHost.stopBackground(id)
        loaded[id] = nil
        broken.remove(id)
        extensions.removeAll { $0.id == id }
        extensions.insert(record, at: 0)
        pendingInstallEvents[id] =
            existing.map { ["reason": "update", "previousVersion": $0.version] } ?? ["reason": "install"]
        // As in Chrome, an update drops the registered content scripts and menu items: the
        // extension makes them again in `onInstalled`, and they would fail as duplicates.
        BrowserStore.shared.removeScriptValues(owner: Self.hostOwner(id))
        registered[id] = nil
        menus[id] = nil
        save()
        Diagnostics.log(.engine, "Extension \(record.name) \(record.version) installed (\(record.bytes) bytes)")
        // Its background runs now, for `runtime.onInstalled`: what it sets up there (menu items,
        // registered scripts, rules) must not wait for a content script's first message.
        if let loaded = load(id), loaded.manifest.background != .none { _ = ExtensionHost.background(for: loaded) }
        return record
    }

    /// Whether the extension's file is in Caches (a purge takes it).
    func hasFile(_ record: InstalledExtension) -> Bool {
        file(for: record.id).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// Puts back the file of `record`, which a purge took, from `data`, fetched again from its
    /// address: only when it matches the record's digest. The record, its switches and its stored
    /// data stay as they are. False changes nothing; the caller shows the sheet.
    func restoreFile(_ record: InstalledExtension, data: Data) -> Bool {
        guard RuleListIdentifier.sha256(data) == record.sha256, let url = file(for: record.id) else { return false }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            return false
        }
        loaded[record.id] = nil
        broken.remove(record.id)
        NotificationCenter.default.post(name: .addOnsDidChange, object: nil)
        return true
    }

    func remove(_ id: String) {
        ExtensionHost.stopBackground(id)
        extensions.removeAll { $0.id == id }
        loaded[id] = nil
        broken.remove(id)
        if let url = file(for: id) { try? FileManager.default.removeItem(at: url) }
        BrowserStore.shared.removeScriptValues(owner: Self.owner(id))
        BrowserStore.shared.removeScriptValues(owner: ExtensionRules.owner(id))
        BrowserStore.shared.removeScriptValues(owner: Self.hostOwner(id))
        registered[id] = nil
        menus[id] = nil
        save()
    }

    func setEnabled(_ on: Bool, for id: String) {
        guard let index = extensions.firstIndex(where: { $0.id == id }) else { return }
        // Restored code waits for the TV's Install (`RestoredAddOns`), whoever turns it on.
        guard RestoredAddOns.allowsSwitch(to: on, held: extensions[index].held) else {
            Diagnostics.log(.storage, "A restored extension was not turned on: it waits for the TV's Install")
            return
        }
        extensions[index].isEnabled = on
        if !on { ExtensionHost.stopBackground(id) }
        save()
    }

    /// Turns one optional permission or host on or off (Settings > General > Extensions > the extension).
    func setGranted(_ item: String, _ on: Bool, for id: String) {
        guard let record = record(id) else { return }
        var granted = record.granted
        if on { granted.insert(item) } else { granted.remove(item) }
        setGranted(granted, for: id)
    }

    /// The optional permissions and hosts the extension holds; pages take it from their next load.
    func setGranted(_ granted: Set<String>, for id: String) {
        guard let index = extensions.firstIndex(where: { $0.id == id }) else { return }
        let ordered =
            load(id).map { ExtensionPermissions.optional(in: $0.manifest).filter(granted.contains) }
            ?? granted.sorted()
        extensions[index].grantedPermissions = ordered.isEmpty ? nil : ordered
        Diagnostics.log(.engine, "Extension \(extensions[index].name): optional access now \(ordered.count) items")
        save()
    }

    func setRunsInPrivateTabs(_ on: Bool, for id: String) {
        guard let index = extensions.firstIndex(where: { $0.id == id }) else { return }
        extensions[index].runsInPrivateTabs = on
        save()
    }

    /// Held extensions whose file is here, waiting for the TV's Install: a restore's, or one from
    /// iCloud once its file was fetched again (docs/storage.md, Add-ons from iCloud).
    var heldExtensions: [InstalledExtension] { extensions.filter { $0.held != nil && hasFile($0) } }

    /// Install on the TV: each extension the question listed gets the switch the backup or the
    /// other TV had. Only those: a file that arrived while the question was up was not shown.
    func releaseHeld(_ ids: Set<String>) {
        guard extensions.contains(where: { ids.contains($0.id) && $0.held != nil }) else { return }
        extensions = extensions.map { ids.contains($0.id) ? RestoredAddOns.release($0) : $0 }
        save()
    }
}

enum ExtensionInstaller {
    /// The most a downloaded extension, or one sent from the phone, may weigh.
    static let maxBytes = ExtensionArchive.maxFileBytes

    /// Fetches and reads the extension at `url` for the install sheet.
    static func prepare(from url: URL) async throws -> PreparedExtension {
        let (data, response) = try await UserscriptInstaller.data(from: url, maxBytes: maxBytes)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UserscriptFetchError.badResponse(url, http.statusCode)
        }
        return try prepare(data: data, sourceURL: url, fileName: nil)
    }

    /// Reads a downloaded file, or one picked on the phone (`fileName`, no address), for the sheet.
    static func prepare(data: Data, sourceURL: URL?, fileName: String?) throws -> PreparedExtension {
        let archive = try ExtensionArchive(data: data)
        guard let manifestData = archive.files["manifest.json"] else { throw ExtensionPrepareError.noManifest }
        let messages = ExtensionMessages(
            files: archive.files, preferred: Locale.preferredLanguages,
            defaultLocale: ExtensionManifest.defaultLocale(in: manifestData))
        let manifest: ExtensionManifest
        switch ExtensionManifest.parse(manifestData, messages: messages) {
        case .success(let parsed): manifest = parsed
        case .failure(let error): throw ExtensionPrepareError.manifest(error)
        }
        let code = archive.files.filter { $0.key.hasSuffix(".js") }.values.map { String(decoding: $0, as: UTF8.self) }
            .joined(separator: "\n")
        let id =
            sourceURL.map { ExtensionID.make(from: $0.absoluteString) }
            ?? ExtensionID.forFile(manifestName: manifest.name)
        let rules = manifest.rulesets.filter(\.enabled).flatMap { ruleset in
            archive.files[ruleset.path].flatMap(DeclarativeNetRequest.rules(in:)) ?? []
        }
        let conversion = DeclarativeNetRequest.convert(rules)
        return PreparedExtension(
            sourceURL: sourceURL, fileName: fileName, id: id, data: data, archive: archive, manifest: manifest,
            missingNamespaces: ExtensionManifest.missingNamespaces(in: code),
            networkRules: (rules.count, conversion.skipped.count),
            replaces: ExtensionLibrary.shared.record(id))
    }
}

enum ExtensionPrepareError: LocalizedError {
    case noManifest
    case manifest(ExtensionManifest.ParseError)

    var errorDescription: String? {
        switch self {
        case .noManifest: String(localized: "This file has no manifest.json, so it is not an extension.")
        case .manifest(.unsupportedVersion(let version)):
            String(localized: "Manifest version \(version) is not supported.")
        case .manifest: String(localized: "Its manifest.json could not be read.")
        }
    }
}

extension ExtensionInstaller {
    /// What the install sheet says when the file could not be read.
    static func message(for error: any Error) -> String {
        guard let archive = error as? ExtensionArchiveError else { return error.localizedDescription }
        switch archive {
        case .notAnArchive: return String(localized: "This file is not a .crx, .xpi or .zip extension.")
        case .unsafePath(let path): return String(localized: "It contains a file outside its folder (\(path)).")
        case .tooLarge, .tooManyFiles: return String(localized: "It is too large to unpack.")
        case .checksum(let path): return String(localized: "\(path) is damaged.")
        default: return String(localized: "It could not be unpacked.")
        }
    }
}
