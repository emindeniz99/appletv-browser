//
//  InstalledExtension.swift
//  BrowserCore
//
//  An unpacked extension as the browser keeps it, and what its scripts post to the app.
//

import Foundation

public struct InstalledExtension: Codable, Equatable, Identifiable, Sendable {
    /// 32 letters a to p, as Chrome writes extension ids, from the address it came from
    /// (`ExtensionID.make`): the same address installs over the same extension.
    public var id: String
    public var name: String
    public var version: String
    public var sourceURL: String
    /// The digest of the downloaded file; the unpacked files are listed with theirs on disk.
    public var sha256: String
    public var bytes: Int
    public var isEnabled: Bool
    /// Off by default: a private tab gets no content script unless this is on.
    public var runsInPrivateTabs: Bool
    /// The name of the file it came from when it was installed from a file picked on the phone;
    /// `sourceURL` is then empty. Nil for one installed from an address.
    public var fileName: String?
    /// Restored with its file and waiting for the TV's Install (`RestoredAddOns`): the switch the
    /// backup had; the extension stays off until then. Nil for every extension installed here.
    public var held: Bool?
    /// The optional permissions and hosts (`optional_permissions`, `optional_host_permissions`) the
    /// person turned on in Settings, as the manifest names them; nil or empty for none. Nothing
    /// optional is held until then (docs/bugs/2026-11-15-extension-optional-permissions-granted.md).
    public var grantedPermissions: [String]?

    public init(
        id: String, name: String, version: String, sourceURL: String, sha256: String, bytes: Int, isEnabled: Bool,
        runsInPrivateTabs: Bool = false, fileName: String? = nil, held: Bool? = nil, grantedPermissions: [String]? = nil
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.sourceURL = sourceURL
        self.sha256 = sha256
        self.bytes = bytes
        self.isEnabled = isEnabled
        self.runsInPrivateTabs = runsInPrivateTabs
        self.fileName = fileName
        self.held = held
        self.grantedPermissions = grantedPermissions
    }

    /// `grantedPermissions` as a set, for `ExtensionPermissions`.
    public var granted: Set<String> { Set(grantedPermissions ?? []) }

    public func runs(isPrivateTab: Bool) -> Bool {
        isEnabled && (!isPrivateTab || runsInPrivateTabs)
    }
}

public enum ExtensionID {
    /// A Chrome-style id for `source`: the first 16 bytes of its SHA-256, each nibble as a to p.
    public static func make(from source: String) -> String {
        let digest = RuleListIdentifier.sha256(Data(source.utf8))
        return String(
            digest.prefix(32).map { character -> Character in
                let value = Int(String(character), radix: 16) ?? 0
                return Character(UnicodeScalar(UInt8(97 + value)))
            })
    }

    /// The id of an extension installed from a file picked on the phone: from its manifest's name,
    /// so a newer file of the same extension installs over it, as one from the same address does.
    public static func forFile(manifestName name: String) -> String { make(from: "file:" + name) }

    public static func isValid(_ id: String) -> Bool {
        id.count == 32 && id.allSatisfy { ("a"..."p").contains($0) }
    }
}

/// The addresses an extension installs from: a `.crx`, `.xpi` or `.zip` over https (or http on
/// the local network, for testing). Opening a `.crx` or `.xpi` shows the install sheet; a `.zip`
/// installs from Settings only, since a zip is rarely an extension.
public enum ExtensionAddress {
    public static func opensInstallSheet(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        let path = url.path.lowercased()
        return path.hasSuffix(".crx") || path.hasSuffix(".xpi") || isChromeWebStoreDownload(url)
    }

    /// The Chrome Web Store's download address,
    /// `https://clients2.google.com/service/update2/crx?response=redirect&…&x=id%3D<id>%26uc`. It
    /// redirects to a `.crx` under a temporary address; the sheet keeps this one, so installing again
    /// from it replaces the same extension and its record stays short.
    public static func isChromeWebStoreDownload(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host()?.lowercased() == "clients2.google.com"
            && url.path == "/service/update2/crx" && (url.query ?? "").contains("response=redirect")
    }
}

/// The tab and navigation events the app sends to an extension that listens for them.
public enum ExtensionEvents {
    /// Main-frame loads only: a tab's new document (`onCommitted`, `tabs.onUpdated` loading), its
    /// load ending (`onDOMContentLoaded` and `onCompleted` together, `tabs.onUpdated` complete), and
    /// a closed tab. Other events exist in the shim and never fire.
    public static let names: Set<String> = [
        "tabs.onUpdated", "tabs.onRemoved", "webNavigation.onCommitted", "webNavigation.onDOMContentLoaded",
        "webNavigation.onCompleted",
    ]
}

/// The parts of a `tabs.query` filter the host reads; the rest match every tab.
public struct TabsQuery: Equatable, Sendable {
    public var active: Bool?
    public var currentWindow: Bool?
    /// Match patterns the tab's address must match one of.
    public var url: [String]

    public init(_ object: [String: Any]) {
        active = object["active"] as? Bool
        currentWindow = (object["currentWindow"] as? Bool) ?? (object["lastFocusedWindow"] as? Bool)
        if let one = object["url"] as? String {
            url = [one]
        } else {
            url = (object["url"] as? [Any])?.compactMap { $0 as? String } ?? []
        }
    }

    /// Whether a tab at `address`, active or not, passes the filter. There is one window.
    public func matches(address: URL?, isActive: Bool) -> Bool {
        if let active, active != isActive { return false }
        if currentWindow == false { return false }
        guard !url.isEmpty else { return true }
        guard let address else { return false }
        return ScriptMatcher(matches: url, excludeMatches: [], includeGlobs: [], excludeGlobs: []).matches(address)
    }
}

/// What an extension's shim posts (`ExtensionRuntime.shim`).
public struct ExtensionMessage: Sendable {
    public enum Kind: Sendable, Equatable {
        /// A content script's frame started.
        case hello
        /// The background page finished loading.
        case ready
        case storage(area: String, action: String, items: [String: String], keys: [String])
        case sendMessage(text: String)
        /// A listener answered message `reply`; nil text for no answer.
        case respond(reply: Int, text: String?)
        case tabs(action: String, query: TabsQuery, tabId: Int?, text: String?, frameId: Int?, documentId: String?)
        case fetch(url: URL, method: String, headers: [String: String], body: String?)
        case reload
        /// `runtime.connect` (to the background, or the extension's pages from the background) or,
        /// with a tab, `tabs.connect` (to that tab's top frame, or `frameId`).
        case connect(port: String, name: String, tabId: Int?, frameId: Int?)
        case portMessage(port: String, text: String)
        /// `noListener`: the receiving end had no `onConnect` listener, so the opener gets Chrome's error.
        case portDisconnect(port: String, noListener: Bool)
        /// A `declarativeNetRequest` call: `rules` is a JSON array for the update actions.
        case netRules(action: String, rules: String?, removeIds: [Int], enable: [String], disable: [String])
        case openOptionsPage
        /// The first call of an API the host lacks (`ignored` false) or provides as a call that does
        /// nothing (`ignored` true), for the diagnostics log.
        case unsupported(name: String, ignored: Bool)
        /// One of the calls added for scripting, menus, notifications, permissions, windows and the
        /// newer tabs calls: `args` is their JSON.
        case api(namespace: String, action: String, args: String)
        /// The settled value of a promise an injected function returned (`ExtensionScripting`).
        case injected(call: Int, text: String)
        /// A listener was added to `event` (`tabs.onUpdated`, `webNavigation.onCommitted`…), so the
        /// app sends it that event, starting the background for it.
        case listen(event: String)

        public static func == (lhs: Kind, rhs: Kind) -> Bool {
            switch (lhs, rhs) {
            case (.hello, .hello), (.ready, .ready), (.reload, .reload), (.openOptionsPage, .openOptionsPage): true
            case (.connect(let a, let b, let c, let d), .connect(let e, let f, let g, let h)):
                a == e && b == f && c == g && d == h
            case (.portMessage(let a, let b), .portMessage(let c, let d)): a == c && b == d
            case (.portDisconnect(let a, let b), .portDisconnect(let c, let d)): a == c && b == d
            case (.netRules(let a, let b, let c, let d, let e), .netRules(let f, let g, let h, let i, let j)):
                a == f && b == g && c == h && d == i && e == j
            case (.storage(let a, let b, let c, let d), .storage(let e, let f, let g, let h)):
                a == e && b == f && c == g && d == h
            case (.sendMessage(let a), .sendMessage(let b)): a == b
            case (.unsupported(let a, let b), .unsupported(let c, let d)): a == c && b == d
            case (.api(let a, let b, let c), .api(let d, let e, let f)): a == d && b == e && c == f
            case (.injected(let a, let b), .injected(let c, let d)): a == c && b == d
            case (.listen(let a), .listen(let b)): a == b
            case (.respond(let a, let b), .respond(let c, let d)): a == c && b == d
            case (.fetch(let a, let b, let c, let d), .fetch(let e, let f, let g, let h)):
                a == e && b == f && c == g && d == h
            case (.tabs(let a, let b, let c, let d, let e, let f), .tabs(let g, let h, let i, let j, let k, let l)):
                a == g && b == h && c == i && d == j && e == k && f == l
            default: false
            }
        }
    }

    public var kind: Kind
    /// The call's id, for the reply; 0 when it needs none.
    public var id: Int
    /// The frame's random token (the shim's `frame`), which is also its `documentId`.
    public var frame: String
    /// The frame's address.
    public var url: URL?
    public var isTopFrame: Bool

    /// The storage areas an extension has. `session` lives in memory; `managed` is always empty.
    public static let areas: Set<String> = ["local", "sync", "session", "managed"]

    public init?(body: Any) {
        guard let message = body as? [String: Any], let op = message["op"] as? String,
            let frame = message["frame"] as? String
        else { return nil }
        id = (message["id"] as? NSNumber)?.intValue ?? 0
        self.frame = String(frame.prefix(64))
        url = (message["frameUrl"] as? String).flatMap(URL.init(string:))
        isTopFrame = message["top"] as? Bool ?? false
        switch op {
        case "hello": kind = .hello
        case "ready": kind = .ready
        case "reload": kind = .reload
        case "storage":
            guard let area = message["area"] as? String, Self.areas.contains(area),
                let action = message["action"] as? String
            else { return nil }
            let items = (message["items"] as? [String: Any])?.compactMapValues { $0 as? String } ?? [:]
            let keys = (message["keys"] as? [Any])?.compactMap { $0 as? String } ?? []
            kind = .storage(area: area, action: action, items: items, keys: keys)
        case "sendMessage":
            guard let text = message["message"] as? String else { return nil }
            kind = .sendMessage(text: text)
        case "respond":
            guard let reply = (message["reply"] as? NSNumber)?.intValue else { return nil }
            kind = .respond(reply: reply, text: message["text"] as? String)
        case "tabs":
            guard let action = message["action"] as? String else { return nil }
            kind = .tabs(
                action: action, query: TabsQuery(message["query"] as? [String: Any] ?? [:]),
                tabId: (message["tabId"] as? NSNumber)?.intValue, text: message["message"] as? String,
                frameId: (message["frameId"] as? NSNumber)?.intValue, documentId: message["documentId"] as? String)
        case "fetch":
            guard let address = message["url"] as? String, let target = URL(string: address),
                let scheme = target.scheme?.lowercased(), scheme == "http" || scheme == "https"
            else { return nil }
            let headers = (message["headers"] as? [String: Any])?.compactMapValues { $0 as? String } ?? [:]
            kind = .fetch(
                url: target, method: ((message["method"] as? String) ?? "GET").uppercased(), headers: headers,
                body: message["body"] as? String)
        case "connect":
            guard let port = message["port"] as? String, !port.isEmpty, port.count <= 100 else { return nil }
            kind = .connect(
                port: port, name: String((message["name"] as? String ?? "").prefix(1000)),
                tabId: (message["tabId"] as? NSNumber)?.intValue, frameId: (message["frameId"] as? NSNumber)?.intValue)
        case "portMessage":
            guard let port = message["port"] as? String, let text = message["text"] as? String else { return nil }
            kind = .portMessage(port: port, text: text)
        case "portDisconnect":
            guard let port = message["port"] as? String else { return nil }
            kind = .portDisconnect(port: port, noListener: message["noListener"] as? Bool ?? false)
        case "dnr":
            guard let action = message["action"] as? String else { return nil }
            let strings = { (key: String) in (message[key] as? [Any])?.compactMap { $0 as? String } ?? [] }
            kind = .netRules(
                action: action, rules: message["rules"] as? String,
                removeIds: (message["removeIds"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? [],
                enable: strings("enable"), disable: strings("disable"))
        case "openOptionsPage":
            kind = .openOptionsPage
        case "api":
            guard let namespace = message["ns"] as? String, let action = message["action"] as? String else {
                return nil
            }
            kind = .api(namespace: namespace, action: action, args: message["args"] as? String ?? "null")
        case "injected":
            guard let call = (message["call"] as? NSNumber)?.intValue, let text = message["text"] as? String else {
                return nil
            }
            kind = .injected(call: call, text: text)
        case "listen":
            guard let event = message["event"] as? String, ExtensionEvents.names.contains(event) else { return nil }
            kind = .listen(event: event)
        case "unsupported":
            guard let name = message["name"] as? String, !name.isEmpty else { return nil }
            kind = .unsupported(name: String(name.prefix(120)), ignored: message["ignored"] as? Bool ?? false)
        default:
            return nil
        }
    }
}

extension InstalledExtension {
    /// Whether its file can be fetched again from where it came: installed from an address, not
    /// from a file picked on the phone (docs/storage.md, Add-on code).
    public var canBeFetchedAgain: Bool { !sourceURL.isEmpty && fileName == nil }
}
