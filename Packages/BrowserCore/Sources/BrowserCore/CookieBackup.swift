//
//  CookieBackup.swift
//  BrowserCore
//
//  Apple's tvOS guidance promises only UserDefaults and the Keychain survive while the app is
//  not running, so the logins of normal tabs are copied to the Keychain as well as living in
//  WebKit's cookie file. This file holds the rules: which cookies are worth keeping, how they
//  are split into Keychain items, and which ones a launch puts back. The app does the Keychain
//  and WebKit calls (CookieVault).
//

import Foundation

/// One cookie as the backup stores it.
public struct BackedUpCookie: Codable, Equatable, Sendable {
    public var name: String
    public var value: String
    public var domain: String
    public var path: String
    public var expires: Date
    public var isSecure: Bool
    public var isHTTPOnly: Bool
    /// `HTTPCookieStringPolicy` raw value ("lax", "strict"), nil when the cookie set none.
    public var sameSite: String?

    public init(
        name: String, value: String, domain: String, path: String, expires: Date, isSecure: Bool = false,
        isHTTPOnly: Bool = false, sameSite: String? = nil
    ) {
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
        self.expires = expires
        self.isSecure = isSecure
        self.isHTTPOnly = isHTTPOnly
        self.sameSite = sameSite
    }

    /// A cookie is the same cookie when name, domain and path match (RFC 6265 section 5.3).
    public var identity: String { Self.identity(name: name, domain: domain, path: path) }

    /// The identity of any cookie WebKit holds, session cookies included.
    public static func identity(of cookie: HTTPCookie) -> String {
        identity(name: cookie.name, domain: cookie.domain, path: cookie.path)
    }

    private static func identity(name: String, domain: String, path: String) -> String {
        "\(domain.lowercased())|\(path)|\(name)"
    }

    /// The persistent cookie WebKit holds, or nil for a session cookie: those end with the app
    /// by design, and copying them would make them outlive it.
    public init?(_ cookie: HTTPCookie) {
        guard !cookie.isSessionOnly, let expires = cookie.expiresDate else { return nil }
        self.init(
            name: cookie.name, value: cookie.value, domain: cookie.domain, path: cookie.path, expires: expires,
            isSecure: cookie.isSecure, isHTTPOnly: cookie.isHTTPOnly, sameSite: cookie.sameSitePolicy?.rawValue)
    }

    /// The cookie to hand back to WebKit.
    public var httpCookie: HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name, .value: value, .domain: domain, .path: path, .expires: expires,
        ]
        if isSecure { properties[.secure] = "TRUE" }
        // Foundation has no constant for it, but reads this key (CFHTTPCookie's "HttpOnly").
        if isHTTPOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if let sameSite { properties[.sameSitePolicy] = sameSite }
        return HTTPCookie(properties: properties)
    }
}

/// When a backup may run. Until the launch restore has finished, WebKit's store may hold only
/// part of the logins: a backup then would overwrite the Keychain copy with that part and lose
/// the rest for good. A backup asked for meanwhile runs once the restore is done.
public struct CookieBackupGate: Sendable {
    public private(set) var isRestoring = true
    private var backupWaiting = false

    public init() {}

    /// A backup is due. True when it may run now; otherwise it waits for the restore.
    public mutating func requestBackup() -> Bool {
        if isRestoring { backupWaiting = true }
        return !isRestoring
    }

    /// The launch restore is over. True when a backup asked for meanwhile should run now.
    public mutating func restoreFinished() -> Bool {
        isRestoring = false
        defer { backupWaiting = false }
        return backupWaiting
    }
}

public enum CookieBackup {
    /// The most the default profile's backup takes in the Keychain. A few dozen signed-in sites
    /// fit easily; past this the cookies that expire soonest are left out.
    public static let maxBytes = 256 * 1024
    /// The most each other profile's backup takes, so four more profiles add 512 KB to the
    /// Keychain, not 1 MB (docs/design/profiles.md, Keychain).
    public static let otherProfileMaxBytes = 128 * 1024

    /// The cap of profile `id`'s backup.
    public static func cap(forProfile id: String) -> Int {
        id == Profile.defaultID ? maxBytes : otherProfileMaxBytes
    }

    /// Each Keychain item holds at most this much of the backup.
    public static let chunkBytes = 16 * 1024
    /// Browsers store cookies up to 4 KB of name and value; anything larger is not a login.
    public static let maxCookieBytes = 8 * 1024

    /// The UserDefaults key the app sets once the first launch after an install has cleared the
    /// Keychain. Deleting the app deletes its defaults, but Keychain items can outlive the delete
    /// (they do on iOS; tvOS is unverified), so a missing marker means the backup there, if any,
    /// belongs to a deleted copy of the app, whose logins must not come back.
    public static let installMarkerKey = "install.marker"

    /// The Keychain services whose items a first launch after an install deletes: every
    /// profile's cookie copy (`<bundle id>.cookie-backup` and `<bundle id>.cookie-backup.<id>`)
    /// and every PIN (`<bundle id>.profile-pin`). They belong to profiles of a deleted copy of
    /// the app, whose list went with its defaults. Nothing else matches: the phone remote's
    /// pairing stays, whatever its service is called.
    public static func servicesFromEarlierInstall(_ services: [String], bundleID: String) -> Set<String> {
        // Every profile's service is this one followed by `.<id>`; this one alone is the copy of
        // builds before profiles.
        let cookies = ProfilePaths.oldCookieBackupService(bundleID: bundleID)
        let pin = ProfilePaths.pinService(bundleID: bundleID)
        return Set(services.filter { $0 == cookies || $0.hasPrefix(cookies + ".") || $0 == pin })
    }

    /// What the launch restore works from. With the marker set, the Keychain items as they are.
    /// Without it (a fresh install), nothing: the app deletes the items (`wipe`), then sets the
    /// marker.
    public static func launchBackup(chunks: [Data], installMarked: Bool) -> (wipe: Bool, chunks: [Data]) {
        installMarked ? (false, chunks) : (true, [])
    }

    /// The cookies to back up: unexpired ones, longest-lived first, within `maxBytes` as encoded.
    public static func selection(_ cookies: [BackedUpCookie], now: Date, maxBytes: Int = CookieBackup.maxBytes)
        -> [BackedUpCookie]
    {
        let encoder = JSONEncoder()
        var kept: [BackedUpCookie] = []
        var bytes = 2
        for cookie in cookies.filter({ $0.expires > now }).sorted(by: { $0.expires > $1.expires }) {
            guard let size = try? encoder.encode(cookie).count, size <= maxCookieBytes else { continue }
            guard bytes + size + 1 <= maxBytes else { continue }
            kept.append(cookie)
            bytes += size + 1
        }
        return kept
    }

    /// The backup as Keychain item payloads, in order. An empty selection gives no items.
    public static func chunks(of cookies: [BackedUpCookie]) -> [Data] {
        guard !cookies.isEmpty, let data = try? JSONEncoder().encode(cookies) else { return [] }
        return stride(from: 0, to: data.count, by: chunkBytes).map { start in
            data.subdata(in: start..<min(start + chunkBytes, data.count))
        }
    }

    /// The cookies in the items `chunks` made, or nil when they do not form a whole backup (a
    /// write cut short, say), so a damaged backup restores nothing rather than half a login.
    public static func cookies(fromChunks chunks: [Data]) -> [BackedUpCookie]? {
        guard !chunks.isEmpty else { return [] }
        return try? JSONDecoder().decode([BackedUpCookie].self, from: chunks.reduce(Data(), +))
    }

    /// The backed-up cookies that are unexpired and missing from WebKit's store.
    public static func missing(_ backup: [BackedUpCookie], present: Set<String>, now: Date) -> [BackedUpCookie] {
        backup.filter { $0.expires > now && !present.contains($0.identity) }
    }

    /// Whether WebKit's store looks purged: fewer than a quarter of the unexpired backed-up
    /// cookies are still in it. A purge takes WebKit's whole cookie file. A site that signed
    /// the user out removes only its own few cookies, and the backup may still hold them if
    /// the app died before its next backup; those must not come back.
    public static func looksPurged(_ backup: [BackedUpCookie], present: Set<String>, now: Date) -> Bool {
        let live = backup.filter { $0.expires > now }
        guard !live.isEmpty else { return false }
        let kept = live.filter { present.contains($0.identity) }.count
        return kept * 4 < live.count
    }

    /// The backed-up cookies a launch puts back: the missing ones, and only when the store
    /// looks purged. A cookie WebKit still has stays as WebKit has it, since that copy is newer.
    public static func toRestore(_ backup: [BackedUpCookie], present: Set<String>, now: Date) -> [BackedUpCookie] {
        guard looksPurged(backup, present: present, now: now) else { return [] }
        return missing(backup, present: present, now: now)
    }
}
