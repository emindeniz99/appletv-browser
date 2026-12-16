//
//  InstalledUserscript.swift
//  BrowserCore
//
//  A userscript as the browser keeps it: a small record in UserDefaults (inside its share of the
//  defaults budget) and the code itself in files, each pinned by its SHA-256. Nothing is fetched
//  after the install the user confirmed, except by Check for Updates, which shows the sheet again.
//

import Foundation

/// A file fetched at install (`@require`), pinned by its digest.
public struct PinnedFile: Codable, Equatable, Hashable, Sendable {
    public var url: String
    public var sha256: String
    public var bytes: Int

    public init(url: String, sha256: String, bytes: Int) {
        self.url = url
        self.sha256 = sha256
        self.bytes = bytes
    }
}

/// A `@resource` fetched at install, pinned like a `@require`, with the name the script asks
/// for it by and the type its server gave. The list sits in a manifest beside the files, since a
/// script can name dozens (AC-baidu: 22) and the record must stay within its 1 KB; the record
/// pins the manifest.
public struct PinnedResource: Codable, Equatable, Hashable, Sendable {
    public var name: String
    public var file: PinnedFile
    public var mimeType: String

    public init(name: String, file: PinnedFile, mimeType: String) {
        self.name = name
        self.file = file
        self.mimeType = mimeType
    }
}

public struct InstalledUserscript: Codable, Equatable, Identifiable, Sendable {
    /// A UUID for a script the user installed; `builtin.<name>` for one that ships with the app.
    public var id: String
    public var name: String
    public var namespace: String
    public var version: String
    /// Where it was installed from; nil for a built-in script.
    public var sourceURL: String?
    /// The digest of the script's own file; it is not run when the file no longer matches.
    public var sha256: String
    public var bytes: Int
    public var requires: [PinnedFile]
    /// The SHA-256 of its `@resource` manifest (`[PinnedResource]` as JSON), nil when it has none.
    public var resourcesSHA256: String?
    /// The bytes its `@resource` files take, nil when it has none.
    public var resourceBytes: Int?
    public var isEnabled: Bool
    /// Off by default: a private tab runs no userscript unless this is on.
    public var runsInPrivateTabs: Bool
    public var isBuiltIn: Bool
    /// The name of the file it came from when it was installed from a file picked on the phone
    /// (`sourceURL` is then nil); nil otherwise. A script with neither was written on the phone.
    public var fileName: String?
    /// True once its code was edited on the phone: Check for Updates then asks before replacing
    /// the edits. Nil (not written) for code as it was installed.
    public var edited: Bool?
    /// Restored from a backup or copied from another profile, with its code, and waiting for the
    /// TV's Install (`RestoredAddOns`): the switch the backup had. The script stays off
    /// (`isEnabled` false) until then. Nil for every script the user installed here.
    public var held: Bool?
    /// The user's switch "Run among the page's scripts" (`UserscriptRuntime.runsInPageWorld`), set
    /// only on the TV and only for a script that offers it. Kept here, apart from the code, so no
    /// version of the code can turn it on. Nil (not written) for off. A record from a backup, another
    /// profile or iCloud arrives with it off (`RestoredAddOns.hold`, `ProfileBackup`).
    public var runsAmongPageScripts: Bool?

    public init(
        id: String, name: String, namespace: String, version: String, sourceURL: String?, sha256: String, bytes: Int,
        requires: [PinnedFile], resourcesSHA256: String? = nil, resourceBytes: Int? = nil, isEnabled: Bool,
        runsInPrivateTabs: Bool = false, isBuiltIn: Bool = false, fileName: String? = nil, edited: Bool? = nil,
        held: Bool? = nil, runsAmongPageScripts: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.namespace = namespace
        self.version = version
        self.sourceURL = sourceURL
        self.sha256 = sha256
        self.bytes = bytes
        self.requires = requires
        self.resourcesSHA256 = resourcesSHA256
        self.resourceBytes = resourceBytes
        self.isEnabled = isEnabled
        self.runsInPrivateTabs = runsInPrivateTabs
        self.isBuiltIn = isBuiltIn
        self.fileName = fileName
        self.edited = edited
        self.held = held
        self.runsAmongPageScripts = runsAmongPageScripts
    }

    /// Whether the user put it among the page's scripts.
    public var isAmongPageScripts: Bool { runsAmongPageScripts == true }

    /// Its code was edited on the phone since it was installed.
    public var isEdited: Bool { edited == true }

    /// Two scripts are the same script, for an update, when name and namespace match, as in
    /// Greasemonkey.
    public func isSameScript(as metadata: UserscriptMetadata) -> Bool {
        name == metadata.name && namespace == metadata.namespace
    }

    /// The whole size: the script, its `@require` files and its `@resource` files.
    public var totalBytes: Int { bytes + requires.reduce(0) { $0 + $1.bytes } + (resourceBytes ?? 0) }

    /// Whether the script runs in a tab.
    public func runs(isPrivateTab: Bool) -> Bool {
        isEnabled && (!isPrivateTab || runsInPrivateTabs)
    }
}

/// Subresource integrity on a `@require` address, as Tampermonkey reads it: a fragment
/// `#sha256=<hex>` or `#sha256-<base64>` that the fetched file must match.
public enum RequireIntegrity {
    /// The SHA-256 the address asks for, as lowercase hex; nil when it names none.
    public static func expectedSHA256(of address: String) -> String? {
        guard let hash = address.firstIndex(of: "#") else { return nil }
        let fragment = address[address.index(after: hash)...]
        for entry in fragment.split(whereSeparator: { $0 == "," || $0 == ";" }) {
            let text = String(entry)
            if text.hasPrefix("sha256=") {
                let value = String(text.dropFirst(7))
                if value.count == 64, value.allSatisfy(\.isHexDigit) { return value.lowercased() }
                if let data = Data(base64Encoded: value), data.count == 32 { return hex(data) }
            } else if text.hasPrefix("sha256-"), let data = Data(base64Encoded: String(text.dropFirst(7))),
                data.count == 32
            {
                return hex(data)
            }
        }
        return nil
    }

    /// Whether `data` fetched from `address` matches what the address asks for; true when it
    /// asks for nothing.
    public static func check(_ data: Data, from address: String) -> Bool {
        guard let expected = expectedSHA256(of: address) else { return true }
        return RuleListIdentifier.sha256(data) == expected
    }

    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
}

/// The addresses a userscript can be installed from: a `.user.js` file over https (or http on
/// the local network, for testing). Opening one shows the install sheet instead of the file.
public enum UserscriptAddress {
    public static func isInstallable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return url.path.lowercased().hasSuffix(".user.js")
    }

    /// Where Check for Updates looks: `@updateURL`, else `@downloadURL`, else the install address.
    public static func updateCheckURL(metadata: UserscriptMetadata, installedFrom: String?) -> URL? {
        for candidate in [metadata.updateURL, metadata.downloadURL, installedFrom] {
            if let text = candidate, let url = URL(string: text), let scheme = url.scheme?.lowercased(),
                scheme == "https" || scheme == "http"
            {
                return url
            }
        }
        return nil
    }

    /// Where the new version's code comes from once the check found one: `@downloadURL`, else an
    /// `@updateURL` that is itself a `.user.js`, else the install address.
    public static func downloadURL(metadata: UserscriptMetadata, installedFrom: String?) -> URL? {
        var candidates = [metadata.downloadURL]
        if let update = metadata.updateURL, update.lowercased().hasSuffix(".user.js") { candidates.append(update) }
        candidates.append(installedFrom)
        for candidate in candidates {
            if let text = candidate, let url = URL(string: text), let scheme = url.scheme?.lowercased(),
                scheme == "https" || scheme == "http"
            {
                return url
            }
        }
        return nil
    }
}

/// Where a script's `@require` and `@resource` files may come from: https, or plain http on the
/// script's own host when the script has an address (a local test server). The rule holds for
/// every redirect too (`CappedFetch.data(onlyTo:)`): the address alone used to be checked, and the
/// fetch followed a redirect to plain http (docs/bugs/2026-12-17-https-rule-first-address-only.md).
public enum UserscriptDependency {
    /// `address` made absolute against `script`, nil when the rule refuses it.
    public static func url(_ address: String, of script: URL?) -> URL? {
        guard let url = URL(string: address, relativeTo: script)?.absoluteURL, allows(url, script: script) else {
            return nil
        }
        return url
    }

    /// Whether a file of the script at `script` may come from `url`.
    public static func allows(_ url: URL, script: URL?) -> Bool {
        switch url.scheme?.lowercased() {
        case "https": true
        case "http": script != nil && url.host() != nil && url.host() == script?.host()
        default: false
        }
    }
}

extension InstalledUserscript {
    /// Whether its code can be fetched again from where it came: installed from an address and not
    /// edited since. One that cannot (written or edited on the phone, from a file) has only the
    /// copy in UserDefaults after a purge (docs/storage.md, Add-on code).
    public var canBeFetchedAgain: Bool { !isBuiltIn && sourceURL != nil && edited != true }
}
