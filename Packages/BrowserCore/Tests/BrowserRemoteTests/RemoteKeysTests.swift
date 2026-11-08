import BrowserCore
import Foundation
import Testing

@testable import BrowserRemote

/// The code's secret only enrols; each phone then has its own credential, so one can be revoked
/// without the others (owner, 2026-11-08).
@Suite struct RemoteKeysTests {
    let code = RemotePairing(secret: Array(repeating: 7, count: 32))!

    @Test("A token is the code's, a phone's or nobody's")
    func holders() throws {
        var keys = RemoteKeys(code: code)
        #expect(keys.holder(of: code.token) == .code)
        let enrolled = keys.enrol()
        let (id, credential) = try #require(enrolled)
        #expect(keys.holder(of: credential.token) == .phone(id))
        #expect(keys.pairing(for: .phone(id)) == credential)
        #expect(keys.holder(of: RemotePairing.generate().token) == nil)
        #expect(keys.holder(of: "") == nil)
    }

    @Test("Each enrolment gets a new id and credential, up to the most phones; then none")
    func enrolUpToTheLimit() {
        var keys = RemoteKeys(code: code)
        var credentials: Set<[UInt8]> = []
        for _ in 0..<RemoteKeys.maxPhones {
            guard let (_, credential) = keys.enrol() else { break }
            credentials.insert(credential.secret)
        }
        #expect(keys.phones.count == RemoteKeys.maxPhones && credentials.count == RemoteKeys.maxPhones)
        #expect(!credentials.contains(code.secret))
        #expect(keys.enrol() == nil, "a ninth phone")
    }

    @Test("Removing one phone leaves the others; a new code stops the old one, not the phones")
    func revoke() throws {
        var keys = RemoteKeys(code: code)
        let one = keys.enrol()
        let two = keys.enrol()
        let (first, firstCredential) = try #require(one)
        let (second, secondCredential) = try #require(two)
        keys.remove(first)
        #expect(keys.holder(of: firstCredential.token) == nil)
        #expect(keys.holder(of: secondCredential.token) == .phone(second))
        keys.replaceCode(with: RemotePairing.generate())
        #expect(keys.holder(of: code.token) == nil, "the old code no longer enrols")
        #expect(keys.holder(of: secondCredential.token) == .phone(second))
    }

    @Test("A phone's name is cleaned: no control characters, single spaces, at most 40 characters")
    func names() {
        #expect(RemoteKeys.name("iPhone · Safari") == "iPhone · Safari")
        #expect(RemoteKeys.name(" iPad\n\u{0}·\t Chrome ") == "iPad · Chrome")
        #expect(RemoteKeys.name(String(repeating: "x", count: 100)).count == RemoteKeys.maxNameLength)
        #expect(RemoteKeys.name(5) == "" && RemoteKeys.name(nil) == "")
    }

    @Test("The TV's list keeps as many phones as the server pairs, and a longest name fits its record")
    func listMatchesTheServer() throws {
        #expect(DefaultsBudget.pairedPhones.maxItems == RemoteKeys.maxPhones)
        #expect(PairedPhone.Transport.secure.rawValue == RemoteTransport.secure.rawValue)
        #expect(PairedPhone.Transport.home.rawValue == RemoteTransport.home.rawValue)
        // The longest name the server keeps, in four-byte characters, with an id the server makes.
        let id = try #require(RemoteKeys(code: code).enrolCopy())
        let name = RemoteKeys.name(String(repeating: "😀", count: 100))
        let phones = (0..<RemoteKeys.maxPhones).map { _ in
            PairedPhone(id: id, name: name, paired: Date(), transport: .secure)
        }
        #expect(PairedPhoneList(phones).phones.count == RemoteKeys.maxPhones, "eight longest records fit 2 KB")
    }
}

extension RemoteKeys {
    /// The id one enrolment would get.
    fileprivate func enrolCopy() -> String? {
        var copy = self
        return copy.enrol()?.id
    }
}
