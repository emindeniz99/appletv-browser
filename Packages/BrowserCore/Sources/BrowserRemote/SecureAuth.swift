//
//  SecureAuth.swift
//  BrowserRemote
//
//  How a secure session proves it holds a secret (docs/remote.md, The secure transport;
//  docs/design/2026-11-16-loader-transport-security.md). The token alone used to open a session,
//  and Home mode sends that token in the clear, so one look at a home-network connection was
//  enough. Now the token only says which secret to check:
//
//  1. phone: `{"t":"auth","v":2,"token"}`
//  2. TV:    `{"t":"challenge","ch":<32 random bytes>}`, one per session
//  3. phone: `{"t":"proof","certs":[the hashes it pinned],"mac":HMAC-SHA-256(proofKey, message),
//     "nonce":<32 random bytes>}`, where message = "tvremote/v2/proof\n" ‖ challenge ‖ the hashes
//     joined by ","
//  4. TV:    `{"t":"hello",…,"certs":[its hashes],"mac":HMAC-SHA-256(proofKey, "tvremote/v2/hello\n" ‖
//     challenge ‖ nonce ‖ its hashes joined by ",")}`
//
//  The TV accepts the proof once, and only when every hash the phone pinned is one of its own
//  certificates, in use or retired. A fake TV that relays the real one's challenge gets a proof
//  that names the fake's certificate (the phone pinned it, from a crafted link), which the real TV
//  refuses: the job WebAuthn's client data does by naming the origin. The TV then proves the same
//  key in its hello, over the phone's nonce, so the loader opens nothing for a host that holds a
//  certificate it pinned but not the pairing's secret (docs/bugs/2026-12-03-loader-trusts-unproven-tv.md).
//

import CryptoKit
import Foundation

public enum SecureAuth {
    public static let challengeLength = 32
    /// The phone's nonce in its proof, which the TV's hello answers.
    public static let nonceLength = 32
    /// The most hashes a phone pins: the TV sends two (in use, next).
    public static let maxPinned = 4
    /// The most hashes a proof may name before it is not read at all. Between `maxPinned` and this a
    /// right proof is a foreign certificate (4409), so the phone keeps its pairing: a crafted link
    /// once made a phone pin five, and the TV's 4401 made the loader forget a pairing that was right.
    public static let maxNamed = 16
    static let label = Array("tvremote/v2/proof\n".utf8)
    static let helloLabel = Array("tvremote/v2/hello\n".utf8)

    public enum Verdict: Sendable, Equatable {
        /// The phone holds the key. The TV answers with a hello whose MAC (`helloMAC`) covers this
        /// session's challenge and the phone's nonce.
        case accepted(challenge: [UInt8], nonce: [UInt8])
        /// Not a proof, or a MAC the secret does not give: someone without the key.
        case wrongProof
        /// A right MAC over a certificate the TV never had: the phone's TLS may have ended at
        /// someone else.
        case foreignCertificate
    }

    /// One session's challenge: issued after `auth`, answered once.
    public struct Session: Sendable {
        public private(set) var challenge: [UInt8]?

        public init() {}

        /// A new random challenge for this session, replacing any unanswered one.
        public mutating func issue() -> [UInt8] {
            let bytes = RemoteChannel.randomBytes(SecureAuth.challengeLength)
            challenge = bytes
            return bytes
        }

        /// Checks `object` against the challenge and uses the challenge up, right or wrong: a
        /// second proof on the same session, a replay included, is refused. Without a challenge
        /// nothing is accepted.
        public mutating func answer(_ object: [String: Any], pairing: RemotePairing, own: Set<String>) -> Verdict {
            guard let bytes = challenge else { return .wrongProof }
            challenge = nil
            return SecureAuth.verify(object, pairing: pairing, challenge: bytes, own: own)
        }
    }

    /// What the phone signs.
    public static func message(challenge: [UInt8], certificates: [String]) -> [UInt8] {
        label + challenge + Array(certificates.joined(separator: ",").utf8)
    }

    /// The MAC, base64url: what the loader computes with WebCrypto.
    public static func mac(_ pairing: RemotePairing, challenge: [UInt8], certificates: [String]) -> String {
        let code = HMAC<SHA256>.authenticationCode(
            for: message(challenge: challenge, certificates: certificates),
            using: SymmetricKey(data: pairing.proofKey))
        return Base64URL.encode(Array(code))
    }

    /// The TV's MAC in its hello, base64url: what the loader checks before it opens the session or
    /// keeps the hashes the hello names. Its own label, so the phone's proof sent back is not it.
    public static func helloMAC(
        _ pairing: RemotePairing, challenge: [UInt8], nonce: [UInt8], certificates: [String]
    ) -> String {
        let message = helloLabel + challenge + nonce + Array(certificates.joined(separator: ",").utf8)
        let code = HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: pairing.proofKey))
        return Base64URL.encode(Array(code))
    }

    /// Checks a `proof` message for `challenge` against `pairing`'s secret. `own` holds the base64url
    /// SHA-256 of every certificate this TV made and still remembers.
    public static func verify(
        _ object: [String: Any], pairing: RemotePairing, challenge: [UInt8], own: Set<String>
    ) -> Verdict {
        guard object["t"] as? String == "proof", let certificates = object["certs"] as? [String],
            (1...maxNamed).contains(certificates.count),
            certificates.allSatisfy({ Base64URL.decode($0)?.count == 32 }),
            let sent = object["mac"] as? String,
            let nonce = (object["nonce"] as? String).flatMap(Base64URL.decode), nonce.count == nonceLength
        else { return .wrongProof }
        let expected = mac(pairing, challenge: challenge, certificates: certificates)
        guard SecretBox.equalInConstantTime(Array(sent.utf8), Array(expected.utf8)) else { return .wrongProof }
        guard certificates.count <= maxPinned, certificates.allSatisfy(own.contains) else {
            return .foreignCertificate
        }
        return .accepted(challenge: challenge, nonce: nonce)
    }
}
