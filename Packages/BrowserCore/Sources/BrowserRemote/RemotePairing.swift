//
//  RemotePairing.swift
//  BrowserRemote
//
//  A 32-byte secret and what is derived from it: the code's secret, which the QR code carries in
//  its URL fragment (which a browser never sends to a server), or a phone's own credential
//  (`RemoteKeys`). The loader derives the same two values from either: the token that opens a
//  session, and the key that seals every WebSocket message. Both are SHA-512 of a label and the
//  secret, which tweetnacl-js (`nacl.hash`), `crypto.subtle` and CryptoKit all compute.
//

import CryptoKit
import Foundation

public struct RemotePairing: Sendable, Equatable {
    public static let secretLength = 32
    /// What the WebSocket offers as its protocol, besides the token: the loader protocol's version.
    public static let protocolName = "tvremote.v2"
    /// The prefix of the token's protocol entry: `tvremote.token.<token>`.
    public static let tokenProtocolPrefix = "tvremote.token."

    public let secret: [UInt8]

    public init?(secret: [UInt8]) {
        guard secret.count == Self.secretLength else { return nil }
        self.secret = secret
    }

    /// A new random secret.
    public static func generate() -> RemotePairing {
        var generator = SystemRandomNumberGenerator()
        return RemotePairing(
            secret: (0..<secretLength).map { _ in UInt8.random(in: .min ... .max, using: &generator) })!
    }

    /// The key every message is sealed with (`SecretBox`).
    public var key: [UInt8] { Array(Self.derive("tvremote/v1/key", secret)[0..<32]) }

    /// What the panel shows the server to open the WebSocket: 18 bytes, 24 base64url characters.
    /// On the secure transport it only names the secret; the session opens with a proof
    /// (`SecureAuth`), so a token seen on a Home-mode WebSocket opens nothing there.
    public var token: String { Base64URL.encode(Array(Self.derive("tvremote/v1/token", secret)[0..<18])) }

    /// The HMAC key of the secure transport's proof (`SecureAuth`): never sent, never the
    /// WebSocket's key.
    public var proofKey: [UInt8] { Array(Self.derive("tvremote/v2/auth", secret)[0..<32]) }

    private static func derive(_ label: String, _ secret: [UInt8]) -> [UInt8] {
        Array(SHA512.hash(data: Array(label.utf8) + secret))
    }
}

/// Base64 with `-` and `_` and no padding, which fits a URL fragment and a WebSocket protocol name.
public enum Base64URL {
    public static func encode(_ bytes: [UInt8]) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func decode(_ text: String) -> [UInt8]? {
        guard text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else {
            return nil
        }
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        return Data(base64Encoded: base64).map(Array.init)
    }
}
