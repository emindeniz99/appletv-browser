//
//  AddOnCommand.swift
//  BrowserRemote
//
//  Add-ons on the phone (docs/remote.md, Add-ons on the phone): the userscripts, extensions, site
//  CSS and hidden elements of the active profile, read by the phone as one list (answered to that
//  phone only) and changed one at a time. Everything that installs or widens what a script may do
//  goes to the TV's install sheet, the one review path: the phone only asks the TV to show it.
//  Everything is checked here, as in `RemoteCommand`: ids have a shape, text has a length limit.
//  This library does not link BrowserCore, so a script's id is checked for its shape only; the TV
//  looks it up.
//
//  Phone to TV (`addons`, with `op`):
//  - `list`; `switch` with `kind` (`script`, `ext`), `id` and `on` or `priv`; `delete`, `update`
//    with `kind` and `id`; `page` with `id` and `page` (`options`, `popup`);
//  - `install` with `id` (the request's) and `url`: the TV's install sheet for that address;
//  - `code` with `id` (a script's): its code, sent back in parts; `template`: New Userscript's code;
//  - `begin` with `id` (an upload's) and `purpose`: `file` (with `name` and `base64`), `save` (with
//    `script`) or `new`, then the upload itself in parts, `{"t":"addon","id","seq","data","last"}`;
//  - `css` with `site` and `css`; `unhide` with `site` and `ids` or `all: true`.
//

import Foundation

public enum AddOnCommand: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        case script
        case ext
    }

    /// An extension's own pages, which open in a panel on the TV.
    public enum Page: String, Sendable, CaseIterable {
        case options, popup
    }

    /// What an upload from the phone is for.
    public enum Purpose: Sendable, Equatable {
        /// A file picked on the phone (`.user.js`, `.crx`, `.xpi`, `.zip`), by its name; binary
        /// files come as base64.
        case install(fileName: String, base64: Bool)
        /// The editor saved an installed script's code.
        case save(script: String)
        /// The editor saved a new script.
        case create
    }

    /// The add-ons and site rules (`list`).
    case list
    case setEnabled(Kind, id: String, on: Bool)
    case setPrivate(Kind, id: String, on: Bool)
    case delete(Kind, id: String)
    /// Check for Update: the TV's install sheet looks for a newer version (`request` names it).
    case checkUpdate(Kind, id: String, request: String)
    /// Open on the TV: an extension's options or popup page.
    case openPage(id: String, page: Page)
    /// The TV's install sheet for a typed or pasted address.
    case install(address: String, request: String)
    /// An installed userscript's code, for the editor.
    case code(id: String)
    /// New Userscript's code, with `@match` for the TV's site.
    case template
    /// The next upload `upload` from this phone is for `purpose`.
    case begin(upload: String, purpose: Purpose)
    /// A part of an upload. The server puts the parts together (`BookmarkUploads` with
    /// `AddOnUploads.kind`); the app gets only `file`.
    case part(BookmarkUploads.Part)
    /// A whole upload. Only the server makes it; no message parses to it.
    case file(id: String, text: String)
    /// A site's style sheet; empty removes it.
    case css(site: String, css: String)
    /// Shows hidden elements of a site again: those ids, or all of them when nil.
    case unhide(site: String, ids: [UUID]?)

    /// A site's style sheet from the phone, in UTF-8 bytes. The TV holds it to the site rules'
    /// share (`DefaultsBudget.siteRules`, about 400 characters a site) and says when it does not fit.
    public static let maxCSS = 8 * 1024
    /// A file's name: at most this many characters, one line.
    public static let maxFileName = 200
    /// The most hidden elements one Unhide names: the site rules' share holds 60 rules.
    public static let maxIDs = 60

    /// `addons` and `addon` messages.
    public init?(_ message: [String: Any]) {
        if message["t"] as? String == "addon" {
            guard let id = BookmarkUploads.id(message["id"]), let seq = Self.integer(message["seq"]), seq >= 0,
                let data = message["data"] as? String
            else { return nil }
            self = .part(BookmarkUploads.Part(id: id, seq: seq, data: data, last: Self.bool(message["last"]) == true))
            return
        }
        guard message["t"] as? String == "addons" else { return nil }
        let kind = (message["kind"] as? String).flatMap(Kind.init(rawValue:))
        let id = Self.addOnID(message["id"])
        switch message["op"] as? String {
        case "list": self = .list
        case "template": self = .template
        case "switch":
            guard let kind, let id else { return nil }
            if let on = Self.bool(message["on"]), message["priv"] == nil {
                self = .setEnabled(kind, id: id, on: on)
            } else if let on = Self.bool(message["priv"]), message["on"] == nil {
                self = .setPrivate(kind, id: id, on: on)
            } else {
                return nil
            }
        case "delete":
            guard let kind, let id else { return nil }
            self = .delete(kind, id: id)
        case "update":
            guard let kind, let id, let request = BookmarkUploads.id(message["request"]) else { return nil }
            self = .checkUpdate(kind, id: id, request: request)
        case "page":
            guard let id, let page = (message["page"] as? String).flatMap(Page.init(rawValue:)) else { return nil }
            self = .openPage(id: id, page: page)
        case "install":
            guard let request = BookmarkUploads.id(message["id"]), let address = RemoteCommand.text(message["url"])
            else { return nil }
            let clean = address.trimmingCharacters(in: .whitespaces)
            guard !clean.isEmpty, !clean.contains(where: \.isWhitespace) else { return nil }
            self = .install(address: clean, request: request)
        case "code":
            guard let id else { return nil }
            self = .code(id: id)
        case "begin":
            guard let upload = BookmarkUploads.id(message["id"]) else { return nil }
            switch message["purpose"] as? String {
            case "file":
                guard let name = message["name"] as? String, (1...Self.maxFileName).contains(name.count),
                    name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
                    let base64 = Self.bool(message["base64"])
                else { return nil }
                self = .begin(upload: upload, purpose: .install(fileName: name, base64: base64))
            case "save":
                guard let script = Self.addOnID(message["script"]) else { return nil }
                self = .begin(upload: upload, purpose: .save(script: script))
            case "new":
                self = .begin(upload: upload, purpose: .create)
            default:
                return nil
            }
        case "css":
            guard let site = Self.site(message["site"]), let css = message["css"] as? String,
                css.utf8.count <= Self.maxCSS
            else { return nil }
            self = .css(site: site, css: css)
        case "unhide":
            guard let site = Self.site(message["site"]) else { return nil }
            if message["all"] != nil {
                guard Self.bool(message["all"]) == true, message["ids"] == nil else { return nil }
                self = .unhide(site: site, ids: nil)
            } else {
                guard let list = message["ids"] as? [Any], (1...Self.maxIDs).contains(list.count) else { return nil }
                let ids = list.compactMap { ($0 as? String).flatMap(UUID.init(uuidString:)) }
                guard ids.count == list.count else { return nil }
                self = .unhide(site: site, ids: Array(Set(ids)).sorted { $0.uuidString < $1.uuidString })
            }
        default:
            return nil
        }
    }

    /// An add-on's id as the TV makes them: a UUID, `builtin.<name>` or an extension's 32 letters.
    static func addOnID(_ value: Any?) -> String? {
        guard let text = value as? String, (1...64).contains(text.count),
            text.unicodeScalars.allSatisfy({
                $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == ".")
            })
        else { return nil }
        return text
    }

    /// A host as the site rules keep it: lowercased, ASCII letters, digits, dots and hyphens.
    static func site(_ value: Any?) -> String? {
        guard let text = (value as? String)?.lowercased(), (1...253).contains(text.count),
            text.unicodeScalars.allSatisfy({
                ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-" || $0 == "_"
            })
        else { return nil }
        return text
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        guard double.isFinite, double == double.rounded(), abs(double) < 1e9 else { return nil }
        return Int(double)
    }

    /// A JSON boolean, not a number.
    private static func bool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }
}

/// What the server holds an add-on's upload to: a file picked on the phone or the editor's code.
public enum AddOnUploads {
    /// The largest file: what the TV downloads for an extension at most (`ExtensionArchive.
    /// maxFileBytes`, a test holds the two equal). Unpacked, the archive reader's own limits
    /// still hold (64 MB, 4,000 files); a userscript is held to 5 MB once it is read.
    public static let maxFileBytes = 32 * 1024 * 1024
    /// The same file as base64, which takes 4 characters for every 3 bytes.
    public static let maxTextBytes = (maxFileBytes + 2) / 3 * 4
    public static let kind = BookmarkUploads.Kind(
        maxBytes: maxTextBytes, tooLarge: AddOnNotice.tooLarge, broken: AddOnNotice.broken)
}

/// What the phone hears about its add-ons: `notice` codes, and the `code` of an upload that
/// failed. The done ones go with `warn: false`. Each has a sentence in the panel
/// (`PanelStringsTests`).
public enum AddOnNotice {
    /// Guest installs nothing and keeps no site rules.
    public static let guest = "guest-addons"
    /// No add-on has the id (any more): the TV or another phone changed the list first.
    public static let gone = "addon-gone"
    /// A built-in script can only be turned off.
    public static let builtIn = "addon-builtin"
    /// The add-ons' share of the TV's storage has no room for this script.
    public static let full = "addons-full"
    /// Done: the edit is saved; it runs from the next page load.
    public static let saved = "addon-saved"
    /// The code has no `// ==UserScript==` block, or the block no `@name`.
    public static let noHeader = "addon-no-header"
    public static let noName = "addon-no-name"
    /// The file is not a userscript or an extension by its name, or not text where text is needed,
    /// or its base64 does not read.
    public static let unknownFile = "addon-unknown-file"
    /// The script or extension names no address to look for an update at.
    public static let noUpdate = "addon-no-update"
    /// The TV shows an install sheet already.
    public static let sheetOpen = "addon-sheet-open"
    /// The extension is off or has no such page.
    public static let noPage = "addon-no-page"
    /// The upload: past the size limit, or a part missing, out of order or late.
    public static let tooLarge = "addon-too-large"
    public static let broken = "addon-upload-failed"
    /// The begin of an upload was not seen, or it is for another profile now.
    public static let uploadGone = "addon-upload-gone"
    /// A site's style sheet does not fit the site rules' share.
    public static let cssFull = "site-css-full"
    /// A site's style sheet loads an address (`url(`, `image-set(`, `@import`), which site CSS may
    /// not (docs/bugs/2026-12-03-site-css-loads-addresses.md). Nothing changed.
    public static let cssLoads = "site-css-loads"
    /// Done: the site's style sheet is saved, or removed.
    public static let cssSaved = "site-css-saved"
    public static let cssRemoved = "site-css-removed"
    /// Done: hidden elements show again.
    public static let unhidden = "unhidden"

    public static let done: Set<String> = [saved, cssSaved, cssRemoved, unhidden]
    public static let all = [
        guest, gone, builtIn, full, saved, noHeader, noName, unknownFile, noUpdate, sheetOpen, noPage, tooLarge,
        broken, uploadGone, cssFull, cssLoads, cssSaved, cssRemoved, unhidden,
    ]
}
