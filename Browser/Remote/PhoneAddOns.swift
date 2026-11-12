//
//  PhoneAddOns.swift
//  Browser
//
//  Add-ons on the phone (docs/remote.md, Add-ons on the phone): the active profile's userscripts,
//  extensions, site CSS and hidden elements, read by the phone as one list (answered to that phone
//  only, never in the broadcast state) and changed one at a time. What the remote makes hard
//  happens here: a pasted address, a file from Files, code typed in an editor, CSS.
//
//  Nothing installs here. An address, a file, New Userscript and an edit that changes what a script
//  may do (`UserscriptEdit.review`) all open the TV's install sheet (`InstallSheet`), the one review
//  path; the phone hears that the TV is waiting and, once the sheet closes, what it did. The owner
//  confirms there with the remote, or from the phone's screen list, which lists the sheet's buttons.
//  Only an edit whose permissions are unchanged is saved directly.
//
//  Guest installs nothing and keeps no site rules, so nothing here runs in it. The locks come
//  before this: a locked session never gets here (`SessionLocks`), nor does any phone while the
//  profile waits for its PIN (`PhoneRemote.perform`). New Userscript never takes a private tab's
//  site, and the site rules a private tab keeps in memory (`PrivateSession`) are never listed.
//
//  The diagnostics log gets counts and outcomes, never an address, a file's name or a site.
//

import BrowserCore
import BrowserRemote
import Foundation

final class PhoneAddOns {
    private typealias Notice = AddOnNotice

    /// Sends a message to one session.
    private let reply: ([String: any Sendable], Int) -> Void

    /// What each session's next upload is for (`begin`), and the profile it was meant for.
    private var uploads: [Int: (id: String, purpose: AddOnCommand.Purpose, profile: String?)] = [:]

    /// The editor's code goes to the phone in parts of this many characters, as a backup does.
    static let codePart = 256 * 1024

    init(reply: @escaping ([String: any Sendable], Int) -> Void) {
        self.reply = reply
    }

    /// A number that changes when the list does, for the state's `library`; it says nothing about
    /// what is in it.
    static func revision() -> Int {
        var hasher = Hasher()
        let scripts = UserscriptLibrary.shared
        for record in scripts.scripts {
            hasher.combine(record.id)
            hasher.combine(record.sha256)
            hasher.combine(record.version)
            hasher.combine(record.isEnabled)
            hasher.combine(record.runsInPrivateTabs)
            hasher.combine(record.edited)
        }
        hasher.combine(scripts.broken)
        hasher.combine(scripts.availableUpdates)
        let extensions = ExtensionLibrary.shared
        for record in extensions.extensions {
            hasher.combine(record.id)
            hasher.combine(record.sha256)
            hasher.combine(record.isEnabled)
            hasher.combine(record.runsInPrivateTabs)
        }
        hasher.combine(extensions.broken)
        hasher.combine(PageAddOns.siteRules.rules)
        return hasher.finalize() & 0x7FFF_FFFF
    }

    func perform(_ command: AddOnCommand, from client: Int, in browser: BrowserViewController) {
        guard !Profiles.shared.isGuest else { return notice(Notice.guest, to: client) }
        let scripts = UserscriptLibrary.shared
        let extensions = ExtensionLibrary.shared
        switch command {
        case .list:
            reply(Self.list(), client)

        case .setEnabled(.script, let id, let on):
            guard scripts.scripts.contains(where: { $0.id == id }) else { return notice(Notice.gone, to: client) }
            scripts.setEnabled(on, for: id)
        case .setPrivate(.script, let id, let on):
            guard scripts.scripts.contains(where: { $0.id == id }) else { return notice(Notice.gone, to: client) }
            scripts.setRunsInPrivateTabs(on, for: id)
        case .setEnabled(.ext, let id, let on):
            guard extensions.record(id) != nil else { return notice(Notice.gone, to: client) }
            extensions.setEnabled(on, for: id)
        case .setPrivate(.ext, let id, let on):
            guard extensions.record(id) != nil else { return notice(Notice.gone, to: client) }
            extensions.setRunsInPrivateTabs(on, for: id)

        case .delete(.script, let id):
            guard let record = scripts.scripts.first(where: { $0.id == id }) else {
                return notice(Notice.gone, to: client)
            }
            guard !record.isBuiltIn else { return notice(Notice.builtIn, to: client) }
            scripts.remove(id)
            Diagnostics.log(.remote, "A phone deleted a userscript")
        case .delete(.ext, let id):
            guard extensions.record(id) != nil else { return notice(Notice.gone, to: client) }
            extensions.remove(id)
            Diagnostics.log(.remote, "A phone deleted an extension")

        case .checkUpdate(.script, let id, let request):
            guard let record = scripts.scripts.first(where: { $0.id == id }) else {
                return notice(Notice.gone, to: client)
            }
            guard !record.isBuiltIn, let source = scripts.source(of: record),
                case .success(let metadata) = UserscriptMetadata.parse(source),
                let url = UserscriptAddress.updateCheckURL(metadata: metadata, installedFrom: record.sourceURL)
            else { return notice(record.isBuiltIn ? Notice.builtIn : Notice.noUpdate, to: client) }
            sheet(.update(record, url: url), request: request, client: client, in: browser)
        case .checkUpdate(.ext, let id, let request):
            // Extensions have no version check: the sheet reads the address again and shows the
            // version it finds against this one, as Settings' Install Again does.
            guard let record = extensions.record(id) else { return notice(Notice.gone, to: client) }
            guard let url = URL(string: record.sourceURL), Self.isWeb(url) else {
                return notice(Notice.noUpdate, to: client)
            }
            sheet(.address(url, extension: true), request: request, client: client, in: browser)

        case .openPage(let id, let page):
            guard extensions.record(id) != nil else { return notice(Notice.gone, to: client) }
            if !ExtensionPageController.present(extensionID: id, kind: page == .popup ? .popup : .options) {
                notice(Notice.noPage, to: client)
            }

        case .install(let address, let request):
            guard let url = Self.address(address) else { return notice(LibraryNotice.bookmarkInvalid, to: client) }
            let path = url.path.lowercased()
            let isExtension = [".crx", ".xpi", ".zip"].contains { path.hasSuffix($0) }
            sheet(.address(url, extension: isExtension), request: request, client: client, in: browser)

        case .code(let id):
            guard let record = scripts.scripts.first(where: { $0.id == id }) else {
                return notice(Notice.gone, to: client)
            }
            guard !record.isBuiltIn else { return notice(Notice.builtIn, to: client) }
            guard let source = scripts.source(of: record) else { return notice(Notice.gone, to: client) }
            sendCode(source, of: record, to: client)
        case .template:
            // The page on screen's site, never a private tab's: the phone does not know it.
            let tab = browser.currentTab
            let site = tab?.isPrivate == false ? BlockingOffSites.site(of: tab?.url) : nil
            let namespace = "phone." + UUID().uuidString.prefix(8).lowercased()
            reply(
                ["t": "addons", "op": "template", "source": UserscriptEdit.template(site: site, namespace: namespace)],
                client)

        case .begin(let id, let purpose):
            uploads[client] = (id, purpose, Profiles.shared.activeID)
        case .part:
            break
        case .file(let id, let text):
            guard let upload = uploads[client], upload.id == id, upload.profile == Profiles.shared.activeID else {
                return notice(Notice.uploadGone, to: client)
            }
            uploads[client] = nil
            received(text, for: upload.purpose, id: id, client: client, in: browser)

        case .css(let site, let css):
            let result = PageAddOns.siteRules.setCSS(css, for: site)
            switch result {
            case .saved: notice(Notice.cssSaved, to: client)
            case .removed: notice(Notice.cssRemoved, to: client)
            case .full: return notice(Notice.cssFull, to: client)
            case .invalid: return notice(LibraryNotice.siteGone, to: client)
            }
            Diagnostics.log(.remote, "A phone saved a site's CSS (\(css.utf8.count) bytes)")
            Self.applyNow(site: site, in: browser)
        case .unhide(let site, let ids):
            guard PageAddOns.siteRules.unhide(ids.map(Set.init), on: site) > 0 else {
                return notice(LibraryNotice.siteGone, to: client)
            }
            notice(Notice.unhidden, to: client)
            Diagnostics.log(.remote, "A phone showed hidden elements again")
            Self.applyNow(site: site, in: browser)
        }
    }

    // MARK: Uploads

    /// A whole upload: a file to install, or the editor's code.
    private func received(
        _ text: String, for purpose: AddOnCommand.Purpose, id: String, client: Int, in browser: BrowserViewController
    ) {
        let scripts = UserscriptLibrary.shared
        switch purpose {
        case .install(let name, let base64):
            let lower = name.lowercased()
            let data = base64 ? Data(base64Encoded: text) : Data(text.utf8)
            guard let data else { return notice(Notice.unknownFile, to: client) }
            if lower.hasSuffix(".user.js") {
                guard data.count <= UserscriptEdit.maxBytes else { return notice(Notice.tooLarge, to: client) }
                guard let source = String(data: data, encoding: .utf8) else {
                    return notice(Notice.unknownFile, to: client)
                }
                guard let metadata = parsed(source, client: client) else { return }
                let replacing = scripts.scripts.first { !$0.isBuiltIn && $0.isSameScript(as: metadata) }
                sheet(
                    .code(source: source, origin: .file(name), replacing: replacing), request: id, client: client,
                    in: browser)
            } else if [".crx", ".xpi", ".zip"].contains(where: lower.hasSuffix) {
                guard data.count <= ExtensionArchive.maxFileBytes else {
                    return notice(Notice.tooLarge, to: client)
                }
                sheet(.extensionFile(name: name, data: data), request: id, client: client, in: browser)
            } else {
                notice(Notice.unknownFile, to: client)
            }
        case .create:
            guard text.utf8.count <= UserscriptEdit.maxBytes else { return notice(Notice.tooLarge, to: client) }
            guard let metadata = parsed(text, client: client) else { return }
            let replacing = scripts.scripts.first { !$0.isBuiltIn && $0.isSameScript(as: metadata) }
            sheet(.code(source: text, origin: .written, replacing: replacing), request: id, client: client, in: browser)
        case .save(let scriptID):
            guard let record = scripts.scripts.first(where: { $0.id == scriptID }) else {
                return notice(Notice.gone, to: client)
            }
            guard !record.isBuiltIn else { return notice(Notice.builtIn, to: client) }
            guard text.utf8.count <= UserscriptEdit.maxBytes else { return notice(Notice.tooLarge, to: client) }
            switch UserscriptEdit.review(text, installed: scripts.source(of: record)) {
            case .failure(let error):
                notice(error == .noName ? Notice.noName : Notice.noHeader, to: client)
            case .success(.save(let metadata)):
                do {
                    try scripts.saveEdit(scriptID, source: text, metadata: metadata)
                    reply(["t": "addons", "op": "saved", "id": id, "script": scriptID], client)
                    notice(Notice.saved, to: client)
                } catch UserscriptLibrary.InstallError.full {
                    notice(Notice.full, to: client)
                } catch UserscriptLibrary.InstallError.noCopyRoom {
                    // Edited code has no address to come back from: refused, as for no room.
                    Diagnostics.log(.storage, "A phone's edit of \(scriptID) does not fit the add-on copy; not saved")
                    notice(Notice.full, to: client)
                } catch {
                    notice(Notice.gone, to: client)
                }
            case .success(.approve(_, let changed)):
                Diagnostics.log(
                    .remote, "A phone's edit changes \(changed.map(\.rawValue).joined(separator: ", ")): the sheet asks"
                )
                sheet(.code(source: text, origin: .edit, replacing: record), request: id, client: client, in: browser)
            }
        }
    }

    private func parsed(_ source: String, client: Int) -> UserscriptMetadata? {
        switch UserscriptMetadata.parse(source) {
        case .success(let metadata): return metadata
        case .failure(let error):
            notice(error == .noName ? Notice.noName : Notice.noHeader, to: client)
            return nil
        }
    }

    // MARK: The sheet

    /// Shows the install sheet and tells the phone that the TV waits for it, then what it did.
    private func sheet(_ sheet: InstallSheet, request: String, client: Int, in browser: BrowserViewController) {
        let shown = browser.presentInstallSheet(sheet) { [weak self] installed in
            var message: [String: any Sendable] = ["t": "addons", "op": "sheet", "id": request, "open": false]
            if let installed { message["installed"] = installed }
            self?.reply(message, client)
            Diagnostics.log(
                .remote, "The install sheet a phone asked for closed: \(installed == nil ? "nothing" : "installed")")
        }
        guard shown else { return notice(Notice.sheetOpen, to: client) }
        reply(["t": "addons", "op": "sheet", "id": request, "open": true], client)
    }

    // MARK: Reading

    private static func list() -> [String: any Sendable] {
        let scripts = UserscriptLibrary.shared
        let extensions = ExtensionLibrary.shared
        return [
            "t": "addons", "op": "list",
            "scripts": scripts.scripts.map { record -> [String: any Sendable] in
                var item: [String: any Sendable] = [
                    "id": record.id, "name": record.name, "version": record.version, "on": record.isEnabled,
                    "priv": record.runsInPrivateTabs, "builtin": record.isBuiltIn, "edited": record.isEdited,
                    "broken": scripts.broken.contains(record.id), "bytes": record.totalBytes,
                    "from": from(sourceURL: record.sourceURL, fileName: record.fileName, builtIn: record.isBuiltIn),
                ]
                if let version = scripts.availableUpdates[record.id] { item["update"] = version }
                return item
            },
            "extensions": extensions.extensions.map { record -> [String: any Sendable] in
                let broken = extensions.broken.contains(record.id)
                // Its pages need its files read; only an extension that runs has them to open.
                let manifest = record.isEnabled && !broken ? extensions.load(record.id)?.manifest : nil
                return [
                    "id": record.id, "name": record.name, "version": record.version, "on": record.isEnabled,
                    "priv": record.runsInPrivateTabs, "broken": broken, "bytes": record.bytes,
                    "from": from(sourceURL: record.sourceURL, fileName: record.fileName, builtIn: false),
                    "options": manifest?.optionsPage != nil, "popup": manifest?.popupPage != nil,
                ]
            },
            "sites": PageAddOns.siteRules.sites.map { site -> [String: any Sendable] in
                [
                    "site": site.site, "css": site.css,
                    "hidden": site.hidden.map { ["id": $0.id.uuidString, "sel": $0.text] as [String: any Sendable] },
                ]
            },
        ]
    }

    /// Where an add-on came from: `k` is `builtin`, `address` (with its host), `file` (with its
    /// name) or `phone` (written there).
    private static func from(sourceURL: String?, fileName: String?, builtIn: Bool) -> [String: any Sendable] {
        if builtIn { return ["k": "builtin"] }
        if let fileName { return ["k": "file", "v": fileName] }
        if let sourceURL, let url = URL(string: sourceURL), let host = url.host() {
            return ["k": "address", "v": host]
        }
        return ["k": "phone"]
    }

    /// An installed script's code for the editor, in parts.
    private func sendCode(_ source: String, of record: InstalledUserscript, to client: Int) {
        var start = source.startIndex
        var seq = 0
        repeat {
            let end = source.index(start, offsetBy: Self.codePart, limitedBy: source.endIndex) ?? source.endIndex
            reply(
                [
                    "t": "addons", "op": "code", "id": record.id, "seq": seq, "data": String(source[start..<end]),
                    "last": end == source.endIndex, "edited": record.isEdited,
                ], client)
            start = end
            seq += 1
        } while start < source.endIndex
    }

    // MARK: Pages

    /// The open tabs on `site` (or its subdomains) take its rules at once, private ones included:
    /// the saved rules apply there too, with what the private tabs hid themselves.
    private static func applyNow(site: String, in browser: BrowserViewController) {
        let probe = SiteStyleRule(site: site, kind: .hide, text: "*")
        for tab in browser.tabManager.tabs where probe.applies(to: tab.url) {
            tab.runIsolated(SiteStyleRules.liveScript(rules: PageAddOns.rules(for: tab.url, isPrivate: tab.isPrivate)))
        }
    }

    // MARK: Helpers

    private static func isWeb(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && url.host() != nil
    }

    /// A typed or pasted address as Settings reads one: `https` when it names no scheme.
    private static func address(_ text: String) -> URL? {
        let url = URL(string: text.contains("://") ? text : "https://" + text)
        return url.flatMap { isWeb($0) ? $0 : nil }
    }

    private func notice(_ code: String, to client: Int) {
        reply(["t": "notice", "code": code, "warn": !Notice.done.contains(code)], client)
    }
}
