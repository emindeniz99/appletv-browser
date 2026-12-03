import CryptoKit
import Foundation
import Testing

@testable import BrowserRemote

/// The secure transport opens a session only for a proof made with the secret, for this session's
/// challenge, over certificates that are the TV's own (docs/design/2026-11-16-loader-transport-security.md,
/// S5). Before, the token alone opened one, and Home mode sends that token in the clear. The TV then
/// proves the same key in its `hello`, over the phone's nonce (M2 of the 2026-12-03 review): before,
/// any host holding a certificate the page pinned could say hello.
@Suite struct SecureAuthTests {
    private let phone = RemotePairing(secret: Array(0..<32))!
    private let inUse = "ZMbBfsBdPwMyVhlxix7DZAvOmZ7QkpKLbDQ7MZQdYtg"
    private let next = "xsHJqchUPx5M2YAGTPFiXuthqQcDskZP_wOfIWglCLM"
    private let nonce = Array(200..<232).map(UInt8.init)
    private var own: Set<String> { [inUse, next] }

    private func proof(
        _ pairing: RemotePairing, _ challenge: [UInt8], certs: [String]? = nil, nonce: [UInt8]? = nil
    ) -> [String: Any] {
        let pinned = certs ?? [inUse, next]
        return [
            "t": "proof", "certs": pinned, "mac": SecureAuth.mac(pairing, challenge: challenge, certificates: pinned),
            "nonce": Base64URL.encode(nonce ?? self.nonce),
        ]
    }

    private func accepted(_ verdict: SecureAuth.Verdict) -> Bool {
        if case .accepted = verdict { true } else { false }
    }

    @Test("The proof is the loader's: the same bytes as WebCrypto's HMAC over the same vector")
    func interop() {
        // The same vector is in scripts/remote/loader-pairing.test.mts, computed there with
        // crypto.subtle, so a change on either side fails one of them.
        let challenge = Array(100..<132).map(UInt8.init)
        #expect(Base64URL.encode(challenge) == "ZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXp7fH1-f4CBgoM")
        #expect(
            SecureAuth.mac(phone, challenge: challenge, certificates: [inUse, next])
                == "w6L5f2CzC4Gm8o4LS-YldMv6W5rXxJwrUfu5cOkhVe0")
        // The TV's answer: computed with Node's crypto for this vector, and checked by the loader
        // with crypto.subtle in loader-pairing.test.mts.
        #expect(Base64URL.encode(nonce) == "yMnKy8zNzs_Q0dLT1NXW19jZ2tvc3d7f4OHi4-Tl5uc")
        #expect(
            SecureAuth.helloMAC(phone, challenge: challenge, nonce: nonce, certificates: [inUse, next])
                == "m93YYLdBuh4p87PPnNnspGc2MB4e_3SDWHH70bx4eSI")
    }

    @Test("The TV proves the key in its hello, over the phone's nonce: a fake TV without the secret cannot")
    func tvProvesTheKey() {
        var session = SecureAuth.Session()
        let challenge = session.issue()
        let verdict = session.answer(proof(phone, challenge), pairing: phone, own: own)
        #expect(verdict == .accepted(challenge: challenge, nonce: nonce))
        let hello = SecureAuth.helloMAC(phone, challenge: challenge, nonce: nonce, certificates: [inUse, next])
        // Its own label: the phone's proof sent back is not the TV's.
        #expect(hello != SecureAuth.mac(phone, challenge: challenge, certificates: [inUse, next]))
        // Another secret, another nonce, another challenge or other hashes give another MAC.
        let other = RemotePairing(secret: Array(repeating: 7, count: 32))!
        for changed in [
            SecureAuth.helloMAC(other, challenge: challenge, nonce: nonce, certificates: [inUse, next]),
            SecureAuth.helloMAC(
                phone, challenge: challenge, nonce: Array(repeating: 1, count: 32), certificates: [inUse, next]),
            SecureAuth.helloMAC(
                phone, challenge: Array(repeating: 2, count: 32), nonce: nonce, certificates: [inUse, next]),
            SecureAuth.helloMAC(phone, challenge: challenge, nonce: nonce, certificates: [inUse]),
        ] {
            #expect(changed != hello)
        }
    }

    @Test("A proof without the phone's 32-byte nonce is refused: the TV's answer must be fresh for the phone too")
    func nonceRequired() {
        for bad in [nil, "", "short", Base64URL.encode(Array(repeating: 1, count: 16))] as [String?] {
            var session = SecureAuth.Session()
            let challenge = session.issue()
            var object = proof(phone, challenge)
            object["nonce"] = bad
            #expect(session.answer(object, pairing: phone, own: own) == .wrongProof, "\(bad ?? "nil")")
        }
    }

    @Test("A token seen on a Home-mode WebSocket opens no secure session: without the secret there is no proof")
    func homeTokenIsNotEnough() {
        var session = SecureAuth.Session()
        let challenge = session.issue()
        // What someone on the network learns from Home mode is the token (a WebSocket protocol
        // name). Neither it nor anything else that is not the secret gives the proof.
        var guesses: [[String: Any]] = [
            ["t": "proof", "certs": [inUse, next], "mac": phone.token],
            ["t": "auth", "v": 2, "token": phone.token],
            ["t": "proof", "certs": [inUse, next]],
        ]
        let tokenAsKey = Array(
            HMAC<SHA256>.authenticationCode(
                for: SecureAuth.message(challenge: challenge, certificates: [inUse, next]),
                using: SymmetricKey(data: Array(phone.token.utf8))))
        guesses.append(["t": "proof", "certs": [inUse, next], "mac": Base64URL.encode(tokenAsKey)])
        for guess in guesses {
            var attempt = SecureAuth.Session()
            _ = attempt.issue()
            #expect(attempt.answer(guess, pairing: phone, own: own) == .wrongProof)
        }
        // The WebSocket's own key (which never travels) is not the proof's key either.
        #expect(phone.proofKey != phone.key)
        // The phone itself, with its secret, gets in.
        #expect(accepted(session.answer(proof(phone, challenge), pairing: phone, own: own)))
    }

    @Test("A proof made with another secret is refused")
    func wrongKey() {
        var session = SecureAuth.Session()
        let challenge = session.issue()
        let other = RemotePairing(secret: Array(repeating: 7, count: 32))!
        #expect(session.answer(proof(other, challenge), pairing: phone, own: own) == .wrongProof)
    }

    @Test("A recorded proof is refused on a new challenge, and a challenge answers only once")
    func replay() {
        var first = SecureAuth.Session()
        let recorded = proof(phone, first.issue())
        #expect(accepted(first.answer(recorded, pairing: phone, own: own)))
        // The same proof again on the same session: the challenge is used up.
        #expect(first.answer(recorded, pairing: phone, own: own) == .wrongProof)
        // On a new session, with a new challenge.
        var second = SecureAuth.Session()
        _ = second.issue()
        #expect(second.answer(recorded, pairing: phone, own: own) == .wrongProof)
        // A session that never sent a challenge accepts nothing.
        var none = SecureAuth.Session()
        #expect(none.answer(recorded, pairing: phone, own: own) == .wrongProof)
    }

    @Test("A right proof over a certificate the TV never had is refused: the phone's TLS may have ended at a fake TV")
    func foreignCertificate() {
        // A crafted link pins the attacker's certificate next to the TV's; a fake TV relays the
        // real TV's challenge. The proof names what the phone pinned, so the TV sees the stranger.
        let fake = Base64URL.encode(Array(SHA256.hash(data: Data("fake TV".utf8))))
        var relayed = SecureAuth.Session()
        let challenge = relayed.issue()
        #expect(
            relayed.answer(proof(phone, challenge, certs: [inUse, fake]), pairing: phone, own: own)
                == .foreignCertificate)
        // Dropping the stranger from the list breaks the MAC.
        var stripped = SecureAuth.Session()
        let other = stripped.issue()
        var tampered = proof(phone, other, certs: [inUse, fake])
        tampered["certs"] = [inUse]
        #expect(stripped.answer(tampered, pairing: phone, own: own) == .wrongProof)
        // A retired certificate the TV remembers is its own.
        let retired = Base64URL.encode(Array(SHA256.hash(data: Data("last month".utf8))))
        var old = SecureAuth.Session()
        let oldChallenge = old.issue()
        #expect(
            accepted(
                old.answer(
                    proof(phone, oldChallenge, certs: [retired, inUse]), pairing: phone, own: own.union([retired]))))
    }

    @Test("Pinned lists that are empty, absurdly long or not hashes are refused as wrong proofs")
    func malformedPins() {
        let notHash = "not-a-hash"
        for certs in [[], Array(repeating: inUse, count: SecureAuth.maxNamed + 1), [notHash]] {
            var session = SecureAuth.Session()
            let challenge = session.issue()
            #expect(session.answer(proof(phone, challenge, certs: certs), pairing: phone, own: own) == .wrongProof)
        }
    }

    /// A crafted link once made a phone pin five hashes. The TV took that for a wrong proof, answered
    /// 4401, and the loader forgot a pairing that was right (L1 of the 2026-12-03 review).
    @Test("A right proof over more hashes than a phone pins is a foreign certificate (4409), not a wrong key (4401)")
    func tooManyPins() {
        var session = SecureAuth.Session()
        let challenge = session.issue()
        let five = [inUse, next, inUse, next, inUse]
        #expect(session.answer(proof(phone, challenge, certs: five), pairing: phone, own: own) == .foreignCertificate)
        // With a wrong MAC it stays a wrong proof.
        var other = SecureAuth.Session()
        _ = other.issue()
        #expect(other.answer(proof(phone, challenge, certs: five), pairing: phone, own: own) == .wrongProof)
    }
}
