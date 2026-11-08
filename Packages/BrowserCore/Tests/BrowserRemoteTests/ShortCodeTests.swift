import Foundation
import Testing

@testable import BrowserRemote

/// The short code under the QR code: typed by a phone that cannot scan, rotating and used up with
/// the QR code it is made from (owner, 2026-11-08).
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

    @Test("A typed code opens the same kind of session as its QR code, and is used up with it")
    func matches() throws {
        var keys = RemoteKeys(code: code)
        let typed = ShortCode.pairing(ShortCode.of(code))
        #expect(typed != code)
        let match = try #require(keys.match(typed.token))
        #expect(match.holder == .code && match.isShort && match.pairing == typed)
        #expect(keys.pairing(for: .code, short: true) == typed)
        #expect(keys.match(code.token)?.isShort == false)
        _ = keys.enrol()
        #expect(keys.holder(of: typed.token) == .usedCode, "using the QR code used the typed one too")
        // Rotated: the typed code of the replaced code pairs during its grace.
        let next = keys.code
        keys.rotate(to: RemotePairing.generate(), graceUntil: 15)
        #expect(keys.match(ShortCode.pairing(ShortCode.of(next)).token)?.holder == .graceCode)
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
