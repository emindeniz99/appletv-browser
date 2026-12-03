//
//  RemoteLoader.swift
//  BrowserRemote
//
//  The loader (docs/remote.md): one small page, the same file on a public HTTPS host and on the
//  TV's own HTTP server, that connects to the TV and runs the panel the TV sends it. This file
//  holds what the TV needs to know about it: the pairing link the QR code carries, which loader
//  origins a secure session may come from, the CSP the TV serves its copy with, and the loader
//  protocol's messages and stream framing.
//
//  Protocol v2 (2026-11-08) differs from v1 in one thing: the code's secret only enrols. A session
//  opened with it gets `"enrol": true` in its hello, the loader answers `enrol` with a short name
//  for the phone, and the TV answers `enrolled` with the phone's own credential, which the loader
//  keeps in place of the code's secret. The framing, the derivation of the token and key, and
//  every command are v1's. The bundle has a version of its own (`LoaderProtocol.bundleVersion`).
//

import CryptoKit
import Foundation

/// The pairing link in the QR code. Its fragment, which a browser never sends to a server, holds
/// everything the loader needs: `v=2&a=<host>&w=<http port>[&p=<udp port>&c=<hash>,<hash>]&s=<secret>`.
public struct PairingLink: Sendable, Equatable {
    public static let version = 2

    /// The TV's `.local` name or IPv4 address.
    public var host: String
    /// The HTTP port: the TV's own copy of the loader and its WebSocket.
    public var webPort: UInt16
    /// The QUIC port of the secure transport, when it runs.
    public var securePort: UInt16?
    /// Base64url SHA-256 of the certificates the secure transport may present: the one in use,
    /// then the next one.
    public var certificates: [String]
    public var secret: [UInt8]

    public init(host: String, webPort: UInt16, securePort: UInt16?, certificates: [String], secret: [UInt8]) {
        self.host = host
        self.webPort = webPort
        self.securePort = securePort
        self.certificates = certificates
        self.secret = secret
    }

    /// The fragment; `secure` adds the secure transport's port and hashes, when known.
    public func fragment(secure: Bool) -> String {
        var parts = ["v=\(Self.version)", "a=\(Self.escape(host))", "w=\(webPort)"]
        if secure, let securePort, !certificates.isEmpty {
            parts += ["p=\(securePort)", "c=\(certificates.joined(separator: ","))"]
        }
        parts.append("s=\(Base64URL.encode(secret))")
        return parts.joined(separator: "&")
    }

    /// The TV's own copy of the loader (the Home network choice). It uses the TV's WebSocket, so
    /// the code leaves out the secure transport's fields and stays as small as it can.
    public var local: String { "http://\(Self.escape(host)):\(webPort)/#\(fragment(secure: false))" }

    /// The public copy at `loader` (the Shared network choice); any fragment `loader` had is dropped.
    public func hosted(at loader: String) -> String {
        let base = loader.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return "\(base)#\(fragment(secure: true))"
    }

    /// Letters, digits, `-`, `.` and `_` as they are; anything else percent-encoded.
    private static func escape(_ text: String) -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        allowed.insert(charactersIn: "-._")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}

/// Which pages may open a secure session: the `Origin` of the CONNECT must be exactly the origin
/// of a configured loader address.
public enum LoaderOrigin {
    /// `scheme://host[:port]` of `url` in lower case, without a default port; nil unless it is an
    /// http or https address with a host.
    public static func of(_ url: String) -> String? {
        guard let components = URLComponents(string: url), let scheme = components.scheme?.lowercased(),
            scheme == "https" || scheme == "http", let host = components.host?.lowercased(), !host.isEmpty
        else { return nil }
        let defaultPort = scheme == "https" ? 443 : 80
        guard let port = components.port, port != defaultPort else { return "\(scheme)://\(host)" }
        return "\(scheme)://\(host):\(port)"
    }

    /// Whether a request's `origin` header is one of `allowed`; a missing one never is.
    public static func accepts(_ origin: String?, allowed: Set<String>) -> Bool {
        guard let origin, let normalized = of(origin) else { return false }
        return normalized == origin.lowercased() && allowed.contains(normalized)
    }
}

/// What the TV serves its own copy of the loader with.
public enum LoaderPage {
    /// The CSP for the TV's copy at `host`: the loader's own inline script and style (by hash),
    /// the panel's `blob:` script and style it makes from the TV's bundle, the TV's `nacl.js`
    /// fetched from the same origin, and the WebSocket. The page's own `<meta>` CSP still applies
    /// on top of this one.
    public static func contentSecurityPolicy(loader: [UInt8], host: String) -> String {
        let text = String(decoding: loader, as: UTF8.self)
        let scripts = inline("script", in: text).map { "'sha256-\(sha256($0))'" }.joined(separator: " ")
        let styles = inline("style", in: text).map { "'sha256-\(sha256($0))'" }.joined(separator: " ")
        return "default-src 'none'; script-src \(scripts) blob:; style-src \(styles) blob:; img-src data:; "
            + "connect-src 'self' ws://\(host); base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    }

    /// The text of every inline `<tag>…</tag>` in `html` (a tag with attributes too, `src` aside).
    public static func inline(_ tag: String, in html: String) -> [String] {
        var found: [String] = []
        var rest = html[...]
        while let open = rest.range(of: "<\(tag)") {
            guard let openEnd = rest[open.upperBound...].range(of: ">"),
                let close = rest[openEnd.upperBound...].range(of: "</\(tag)>")
            else { break }
            let attributes = rest[open.upperBound..<openEnd.lowerBound]
            if !attributes.contains("src=") { found.append(String(rest[openEnd.upperBound..<close.lowerBound])) }
            rest = rest[close.upperBound...]
        }
        return found
    }

    private static func sha256(_ text: String) -> String {
        Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString()
    }
}

/// The loader protocol (v2): the secure transport (WebTransport at `path`), and the messages both
/// transports share besides the commands and the state.
public enum LoaderProtocol {
    public static let version = PairingLink.version
    /// The endpoint keeps v1's name: what it serves did not change.
    public static let path = "/tvremote/v1"
    /// How long a session may take to send `auth`.
    public static let authTimeout = 10.0
    /// The most a phone's message may hold on the secure transport, as on the WebSocket.
    public static let maxIncoming = 16 * 1024

    /// The token in the phone's first message on a secure session,
    /// `{"t":"auth","v":2,"token":<token>}`; nil for anything else, a v1 loader's too. It only
    /// names the secret: the session opens with the `proof` that answers the TV's `challenge`.
    public static func authToken(_ object: [String: Any]) -> String? {
        guard object["t"] as? String == "auth", (object["v"] as? NSNumber)?.intValue == version else { return nil }
        return object["token"] as? String
    }

    /// The TV's answer to `auth` with a token it knows: the challenge the phone's `proof` must
    /// answer (`SecureAuth`).
    public static func challenge(_ bytes: [UInt8]) -> [String: any Sendable] {
        ["t": "challenge", "ch": Base64URL.encode(bytes)]
    }

    /// The TV's answer to an accepted `proof`: the certificates the phone should pin from now on,
    /// `enrol` when the token was the code's, and `mac`, the TV's own proof of the key
    /// (`SecureAuth.helloMAC`), without which the loader opens nothing.
    public static func hello(certificates: [String], enrol: Bool, mac: String) -> [String: any Sendable] {
        var hello: [String: any Sendable] = ["t": "hello", "v": version, "certs": certificates, "mac": mac]
        if enrol { hello["enrol"] = true }
        return hello
    }

    /// The TV's answer to `enrol`: the phone's own credential, which replaces the code's secret.
    public static func enrolled(_ credential: RemotePairing) -> [String: any Sendable] {
        ["t": "enrolled", "secret": Base64URL.encode(credential.secret)]
    }

    /// The answer to an `enrol` that carried the phone's X25519 public key `pk` (the TV's own copy
    /// of the loader, on the WebSocket): the credential sealed (`SecretBox`) under SHA-512 of a
    /// label and the X25519 secret of `pk` and a key the TV makes for this answer, whose public
    /// half goes with it. Someone who recorded the session and later guessed a typed code (whose
    /// key seals the session) still cannot read the credential. Nil for a key that is not one.
    public static func enrolled(_ credential: RemotePairing, to phoneKey: String) -> [String: any Sendable]? {
        guard let raw = Base64URL.decode(phoneKey), raw.count == 32,
            let phone = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: raw)
        else { return nil }
        let own = Curve25519.KeyAgreement.PrivateKey()
        guard let shared = try? own.sharedSecretFromKeyAgreement(with: phone) else { return nil }
        let key = enrolKey(shared.withUnsafeBytes { Array($0) })
        let nonce = RemoteChannel.randomBytes(SecretBox.nonceLength)
        return [
            "t": "enrolled", "pk": Base64URL.encode(Array(own.publicKey.rawRepresentation)),
            "box": Base64URL.encode(nonce + SecretBox.seal(credential.secret, nonce: nonce, key: key)),
        ]
    }

    /// The key that seals a boxed `enrolled`: the first 32 bytes of SHA-512(`tvremote/v2/enrol` ‖
    /// the X25519 output).
    public static func enrolKey(_ shared: [UInt8]) -> [UInt8] {
        Array(SHA512.hash(data: Array("tvremote/v2/enrol".utf8) + shared).prefix(32))
    }

    /// Sent to every open secure session when the next certificate is made, before the TV uses it.
    public static func certificates(_ hashes: [String]) -> [String: any Sendable] {
        ["t": "certs", "certs": hashes]
    }

    /// The last message of a secure session the TV ends: 4401 when the pairing is unknown or was
    /// forgotten (the loader then forgets it too), 4429 when no more phones can be paired, as the
    /// WebSocket's close code says, and 4409 when the phone pinned a certificate that is not the
    /// TV's (the loader keeps its pairing and asks for a new scan).
    public static func closing(_ code: Int) -> [String: any Sendable] {
        ["t": "close", "code": code]
    }

    /// The bundle's format. Version 2 (2026-12-03) carries one language's table beside the panel,
    /// where version 1's script held all of them; there is no version 1 any more
    /// (docs/design/2026-12-03-panel-language-tables.md).
    public static let bundleVersion = 2
    /// The table a request that names no language the TV has gets.
    public static let fallbackLanguage = "en"

    /// The panel the loader runs, without its strings, with the Open on TV Shortcut's iCloud link
    /// when the build names one (`shortcut`, not a secret: the Shortcut holds none until a phone
    /// adds it). `bundle(_:request:tables:)` adds the table a request asks for.
    public static func bundle(
        markup: [UInt8], style: [UInt8], script: [UInt8], shortcut: String? = nil
    ) -> [String: any Sendable] {
        var bundle: [String: any Sendable] = [
            "t": "bundle", "v": bundleVersion, "html": String(decoding: markup, as: UTF8.self),
            "css": String(decoding: style, as: UTF8.self), "js": String(decoding: script, as: UTF8.self),
        ]
        if let shortcut = ShortcutLink.of(shortcut) { bundle["shortcut"] = shortcut }
        return bundle
    }

    /// The answer to `{"t":"bundle","lang":<language>}` over either transport: `panel` with the
    /// table of the language the loader names (`strings`, the JSON text the build wrote, which the
    /// loader checks against its pin for that language) and its name (`lang`). A language the TV has
    /// no table for, or a request that names none, gets English's: the loader names only languages
    /// it holds a pin for, so that happens only when the page and the TV are different builds, and
    /// the loader then refuses it.
    public static func bundle(
        _ panel: [String: any Sendable], request: [String: Any], tables: [String: String]
    ) -> [String: any Sendable] {
        let asked = request["lang"] as? String
        let language = asked.flatMap { tables[$0] == nil ? nil : $0 } ?? fallbackLanguage
        var bundle = panel
        bundle["lang"] = language
        bundle["strings"] = tables[language] ?? ""
        return bundle
    }
}

/// The Open on TV Shortcut's iCloud link, as the build names it (docs/design/open-on-tv.md): only an
/// `https` address, so the panel never opens anything else from it.
public enum ShortcutLink {
    public static func of(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty, text.count <= 512,
            let url = URL(string: text), url.scheme?.lowercased() == "https", url.host() != nil
        else { return nil }
        return text
    }
}

/// The secure transport's messages on its one stream: a 4-byte big-endian length, then that many
/// bytes of a JSON object in UTF-8.
public enum StreamMessages {
    public static func encode(_ object: [String: any Sendable]) -> [UInt8] {
        let json = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        let length = UInt32(json.count)
        return [UInt8(length >> 24), UInt8(length >> 16 & 0xff), UInt8(length >> 8 & 0xff), UInt8(length & 0xff)]
            + Array(json)
    }

    public enum Failure: Error, Equatable {
        /// A length over the limit, refused before its bytes arrive.
        case tooLarge
        /// Not a JSON object.
        case notJSON
    }

    /// Reads messages from a stream's bytes as they arrive.
    public struct Reader {
        private var buffer: [UInt8] = []
        private let maxLength: Int

        public init(maxLength: Int = LoaderProtocol.maxIncoming) {
            self.maxLength = maxLength
        }

        /// The whole messages `bytes` completes; an error ends the stream.
        public mutating func push(_ bytes: [UInt8]) -> Result<[[String: Any]], Failure> {
            buffer += bytes
            var messages: [[String: Any]] = []
            while buffer.count >= 4 {
                let length = Int(buffer[0]) << 24 | Int(buffer[1]) << 16 | Int(buffer[2]) << 8 | Int(buffer[3])
                guard length <= maxLength else { return .failure(.tooLarge) }
                guard buffer.count >= 4 + length else { break }
                let body = Data(buffer[4..<4 + length])
                buffer.removeFirst(4 + length)
                guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else {
                    return .failure(.notJSON)
                }
                messages.append(object)
            }
            return .success(messages)
        }
    }
}
