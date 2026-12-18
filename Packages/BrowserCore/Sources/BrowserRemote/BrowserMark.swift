//
//  BrowserMark.swift
//  BrowserRemote
//
//  A cookie that tells the TV a browser it has seen before (docs/remote.md, Pairing; bug
//  docs/bugs/2026-11-08-safari-drops-pairing.md). The TV's own page sets it on `GET /`: 16 random
//  bytes, `HttpOnly`, so neither the loader nor the panel can read it. The browser sends it back
//  with the WebSocket's handshake, and the TV keeps a digest of it beside the phone that enrolled
//  or connected with it.
//
//  Why a cookie: Safari may delete a site's script-written storage (`localStorage`, where the
//  loader keeps its pairing) after a stretch of Safari use without a tap on the site, but it keeps
//  cookies a server set. A browser that lost its pairing then scans the code again with the same
//  mark, and the TV replaces that phone's entry instead of listing it twice.
//
//  The mark is an identifier, never a credential: it travels in the clear over the home network,
//  so it opens nothing on its own. It only names which entry a pairing made with a valid code
//  replaces. The secure transport (WebTransport from the public page) carries no cookies.
//

import CryptoKit
import Foundation

public enum BrowserMark {
    /// The cookie's name.
    public static let name = "tvremote_browser"
    /// The cookie's value: base64url of 16 random bytes.
    static let valueLength = 22
    /// How long the browser keeps it: 400 days, the most RFC 6265bis lets a browser keep a cookie.
    /// Every load of the page sets it again, so a browser that uses the remote keeps it for good.
    public static let maxAge = 400 * 24 * 60 * 60

    /// A new value.
    public static func generate() -> String {
        Base64URL.encode(RemoteChannel.randomBytes(16))
    }

    /// The mark in a request's `Cookie` header, when it holds one of the right form.
    public static func value(in header: String?) -> String? {
        guard let header else { return nil }
        for pair in header.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == name else { continue }
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            if value.count == valueLength, Base64URL.decode(value)?.count == 16 { return value }
        }
        return nil
    }

    /// The `Set-Cookie` value for the loader's page: the browser's own mark again, or a new one.
    /// Host-only (no `Domain`), the whole site (`Path=/`), never visible to scripts (`HttpOnly`),
    /// and not sent with requests other sites start (`SameSite=Lax`; the server refuses those
    /// anyway). No `Secure`: the TV's page is plain HTTP.
    public static func setCookie(keeping header: String?) -> String {
        "\(name)=\(value(in: header) ?? generate()); Max-Age=\(maxAge); Path=/; HttpOnly; SameSite=Lax"
    }

    /// What the TV keeps of a mark: base64url of the first 16 bytes of SHA-256 over a label and the
    /// value. Not the value itself, so the TV's stored list does not hold the cookie.
    public static func digest(_ value: String) -> String {
        Base64URL.encode(Array(SHA256.hash(data: Array("tvremote/v2/mark\n\(value)".utf8)).prefix(16)))
    }

    /// The digest of the mark in a request's `Cookie` header, if it holds one.
    public static func digest(in header: String?) -> String? {
        value(in: header).map(digest)
    }
}
