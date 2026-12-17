import Foundation
import Testing

@testable import BrowserRemote

/// The short code under the QR code: typed by a phone that cannot scan (owner, 2026-11-08), made
/// from a secret of its own with a slower schedule than the QR code's (C59).
@Suite struct ShortCodeTests {
    let code = RemotePairing(secret: Array(repeating: 5, count: 32))!

    @Test("Seven characters without look-alikes, the same for the same code, other for another")
    func made() {
        let short = ShortCode.of(code)
        #expect(short.count == 7 && short.allSatisfy(ShortCode.alphabet.contains))
        #expect(ShortCode.of(code) == short)
        #expect(ShortCode.of(RemotePairing.generate()) != short)
        for lookAlike in "01ILO" { #expect(!ShortCode.alphabet.contains(lookAlike)) }
        #expect(ShortCode.alphabet.count == 31, "31^7, about 2.75e10 codes (docs/remote.md)")
        #expect(ShortCode.display("K7Q4MZ8") == "K7Q-4MZ8")
    }

    @Test("What a phone types is read without case, spaces or the dash; anything else is refused")
    func typed() {
        #expect(ShortCode.normalized("k7q-4mz8") == "K7Q4MZ8")
        #expect(ShortCode.normalized(" K7Q 4MZ8 ") == "K7Q4MZ8")
        #expect(ShortCode.normalized("K7Q4MZ") == nil)
        #expect(ShortCode.normalized("K7Q4MZ80") == nil)
        #expect(ShortCode.normalized("K7Q4MZO") == nil, "O is not in the alphabet")
    }

    // The typed code used to be made from the QR code's secret and change with it, every minute: a
    // new user who read it, opened the TV's address on the phone and typed it took a little over a
    // minute and was refused (new-user walkthrough, 2026-12-17, finding 4; C59). It has its own
    // secret now, so the QR code's minute does not reach it.
    @Test("The typed code has a secret of its own: it pairs as typed, and the QR code's short code does not")
    func matches() throws {
        let typedSecret = RemotePairing.generate()
        var keys = RemoteKeys(code: code, typedCode: typedSecret)
        let typed = ShortCode.pairing(ShortCode.of(typedSecret))
        let match = try #require(keys.match(typed.token))
        #expect(match.holder == .typedCode && match.isShort && match.pairing == typed)
        #expect(keys.pairing(for: .typedCode) == typed)
        #expect(keys.match(code.token)?.holder == .code && keys.match(code.token)?.isShort == false)
        #expect(keys.match(typedSecret.token) == nil, "the typed code's own secret is never a token")
        #expect(keys.match(ShortCode.pairing(ShortCode.of(code)).token) == nil, "the QR code's short code pairs")
        // Each is used up on its own: the QR code's enrolment leaves the typed code, and the reverse.
        _ = keys.enrol()
        #expect(keys.holder(of: typed.token) == .typedCode, "using the QR code used the typed one")
        let enrolled = keys.enrol(with: .typedCode)
        let (_, _, used, shown) = try #require(enrolled)
        #expect(used == typedSecret && shown == keys.typedCode && shown != typedSecret)
        #expect(keys.holder(of: typed.token) == .usedCode, "a used typed code is refused as used")
        #expect(keys.enrol(with: .typedGraceCode) == nil, "no typed grace code to enrol with")
    }

    @Test("A typed rotation keeps the old typed code for its grace, and leaves the QR code alone")
    func typedRotation() throws {
        let first = RemotePairing.generate()
        var keys = RemoteKeys(code: code, typedCode: first)
        let second = RemotePairing.generate()
        keys.rotateTyped(to: second, graceUntil: 300)
        let old = ShortCode.pairing(ShortCode.of(first)).token
        let new = ShortCode.pairing(ShortCode.of(second)).token
        #expect(keys.holder(of: old) == .typedGraceCode && keys.holder(of: new) == .typedCode)
        #expect(keys.code == code && keys.graceCode == nil, "the QR code did not move")
        #expect(!keys.endGrace(at: 299.9) && keys.holder(of: old) == .typedGraceCode)
        #expect(keys.endGrace(at: 300) && keys.holder(of: old) == nil)
        // A QR rotation's grace and the typed one end on their own times.
        keys.rotate(to: RemotePairing.generate(), graceUntil: 315)
        keys.rotateTyped(to: RemotePairing.generate(), graceUntil: 420)
        #expect(keys.endGrace(at: 315) && keys.graceCode == nil && keys.typedGraceCode != nil)
        // Remove and Forget All replace both codes and end both graces.
        keys.replaceTypedCode(with: RemotePairing.generate())
        #expect(keys.typedGraceCode == nil && keys.holder(of: new) == nil)
    }

    @Test("A transfer secret pairs one more phone for the phone that asked, once, until it expires")
    func transfers() throws {
        var keys = RemoteKeys(code: code, phones: ["p": RemotePairing.generate()])
        #expect(keys.issueTransfer(for: "nobody", until: 10) == nil)
        let first = keys.issueTransfer(for: "p", until: 10)
        let (firstID, firstSecret) = try #require(first)
        let second = keys.issueTransfer(for: "p", until: 10)
        let (id, secret) = try #require(second)
        #expect(keys.holder(of: firstSecret.token) == nil && keys.transfers[firstID] == nil, "one per phone")
        #expect(keys.holder(of: secret.token) == .transfer(id))
        let enrolled = keys.enrol(with: .transfer(id))
        let (_, _, used, shown) = try #require(enrolled)
        #expect(used == secret && shown == code, "the code on screen stays")
        #expect(keys.holder(of: secret.token) == .usedCode && keys.phones.count == 2)
        // Expiry, and removing the phone that asked.
        _ = keys.issueTransfer(for: "p", until: 10)
        let early = keys.endTransfers(at: 9.9)
        #expect(!early && keys.transfers.count == 1)
        let ended = keys.endTransfers(at: 10)
        #expect(ended && keys.transfers.isEmpty)
        _ = keys.issueTransfer(for: "p", until: 10)
        keys.remove("p")
        #expect(keys.transfers.isEmpty)
    }
}
