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
        let (id, credential, _, _) = try #require(enrolled)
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
            guard let (_, credential, _, _) = keys.enrol() else { break }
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
        let (first, firstCredential, _, _) = try #require(one)
        let (second, secondCredential, _, _) = try #require(two)
        keys.remove(first)
        #expect(keys.holder(of: firstCredential.token) == nil)
        #expect(keys.holder(of: secondCredential.token) == .phone(second))
        let shown = keys.code
        keys.replaceCode(with: RemotePairing.generate())
        #expect(keys.holder(of: shown.token) == nil, "a replaced code no longer enrols, and was never used")
        #expect(keys.holder(of: secondCredential.token) == .phone(second))
    }

    @Test("Each enrolment uses up the code: a new one replaces it, and the old one is known as used")
    func oneTime() throws {
        var keys = RemoteKeys(code: code)
        let first = keys.enrol()
        let (_, _, used, next) = try #require(first)
        #expect(used == code)
        #expect(keys.code == next && next != code)
        #expect(keys.holder(of: code.token) == .usedCode)
        #expect(keys.holder(of: next.token) == .code)
        #expect(keys.pairing(for: .usedCode) == nil)
        // Only the last few are remembered; an older one is just unknown.
        for _ in 0..<RemoteKeys.maxUsedCodes {
            // Removed again at once, so the phone limit does not stop the enrolments.
            if let (id, _, _, _) = keys.enrol() { keys.remove(id) }
        }
        #expect(keys.usedCodes.count == RemoteKeys.maxUsedCodes)
        #expect(keys.holder(of: code.token) == nil)
        // A refused enrolment (every place taken) keeps the code.
        var full = RemoteKeys(
            code: code, phones: Dictionary(uniqueKeysWithValues: (0..<8).map { ("\($0)", RemotePairing.generate()) }))
        #expect(full.enrol() == nil && full.code == code)
    }

    @Test("A rotated code still pairs one phone within its grace, then nothing; the code on screen stays")
    func rotationGrace() throws {
        var keys = RemoteKeys(code: code)
        let next = RemotePairing.generate()
        keys.rotate(to: next, graceUntil: 15)
        #expect(keys.holder(of: code.token) == .graceCode && keys.holder(of: next.token) == .code)
        #expect(keys.pairing(for: .graceCode) == code)
        let early = keys.endGrace(at: 14.9)
        #expect(!early)
        let enrolled = keys.enrol(with: .graceCode)
        let (_, _, used, shown) = try #require(enrolled)
        #expect(used == code && shown == next, "the grace code is used up; the code on screen stays")
        #expect(keys.holder(of: code.token) == .usedCode && keys.graceCode == nil)
        let again = keys.enrol(with: .graceCode)
        #expect(again == nil, "a grace code pairs one phone")
    }

    @Test("Past its grace a rotated code is unknown, not used; the code on screen pairing keeps the grace")
    func graceEnds() {
        var keys = RemoteKeys(code: code)
        let next = RemotePairing.generate()
        keys.rotate(to: next, graceUntil: 15)
        _ = keys.enrol(with: .code)
        #expect(keys.holder(of: code.token) == .graceCode, "pairing with the new code leaves the old one's grace")
        let ended = keys.endGrace(at: 15)
        #expect(ended)
        #expect(keys.holder(of: code.token) == nil)
        let endedAgain = keys.endGrace(at: 16)
        #expect(!endedAgain)
        // Remove, Forget All and the expiry end a grace at once.
        keys.rotate(to: RemotePairing.generate(), graceUntil: 100)
        keys.replaceCode(with: RemotePairing.generate())
        #expect(keys.graceCode == nil)
    }

    @Test("A phone's name is cleaned: no control characters, single spaces, at most 40 characters")
    func names() {
        #expect(RemoteKeys.name("iPhone · Safari") == "iPhone · Safari")
        #expect(RemoteKeys.name(" iPad\n\u{0}·\t Chrome ") == "iPad · Chrome")
        #expect(RemoteKeys.name(String(repeating: "x", count: 100)).count == RemoteKeys.maxNameLength)
        #expect(RemoteKeys.name(5) == "" && RemoteKeys.name(nil) == "")
    }

    @Test("The TV's list keeps as many phones as the server pairs, and eight longest records fit its share")
    func listMatchesTheServer() throws {
        #expect(DefaultsBudget.pairedPhones.maxItems == RemoteKeys.maxPhones)
        #expect(PairedPhone.Transport.secure.rawValue == RemoteTransport.secure.rawValue)
        #expect(PairedPhone.Transport.home.rawValue == RemoteTransport.home.rawValue)
        #expect(PairedPhoneList.maxNameLength == RemoteKeys.maxNameLength)
        // The longest of everything a phone can send, in four-byte characters where they are kept.
        let id = try #require(RemoteKeys(code: code).enrolCopy())
        let long = String(repeating: "😀", count: 100)
        let details = PhoneDetails(
            [
                "name": long, "os": long + "iOS 27.2 " + long, "browser": String(repeating: "Safari", count: 9),
                "home": true,
            ],
            address: "192.168.100.200")
        #expect(details.os == "iOS 27.2" && details.browser.count == PhoneDetails.maxDetailLength)
        let phones = (0..<RemoteKeys.maxPhones).map { _ in
            var phone = PairedPhone(
                id: id, name: details.name, paired: Date(), transport: .secure, os: details.os,
                browser: details.browser, homeScreen: true, address: details.address,
                mark: BrowserMark.digest(BrowserMark.generate()))
            // Accept for a Day on every one of them (Open on TV).
            phone.sharesUntil = Int(Date().timeIntervalSince1970) + 86_400
            return phone
        }
        #expect(PairedPhoneList(phones).phones.count == RemoteKeys.maxPhones, "eight longest records fit 3 KB")
    }

    @Test("A phone keeps the mark of the browser it paired from; one mark names one phone at most")
    func marks() throws {
        var keys = RemoteKeys(
            code: code, phones: ["a": .generate(), "b": .generate()], marks: ["a": "M1", "gone": "M9"])
        #expect(keys.marks == ["a": "M1"], "a mark for a phone the TV does not hold is dropped")
        #expect(keys.phone(marked: "M1") == "a" && keys.phone(marked: "M2") == nil)
        let addedPhone = keys.addPhone(mark: "M2")
        let added = try #require(addedPhone)
        #expect(keys.phone(marked: "M2") == added.id)
        // The same browser connects as phone b (it holds b's pairing now): the mark moves.
        let moved = keys.setMark("M1", for: "b")
        #expect(moved && keys.phone(marked: "M1") == "b" && keys.marks["a"] == nil)
        let again = keys.setMark("M1", for: "b")
        #expect(!again, "no change, no news")
        let unknown = keys.setMark("M3", for: "nobody")
        #expect(!unknown)
        keys.remove("b")
        #expect(keys.phone(marked: "M1") == nil, "a removed phone's mark goes with it")
        let unmarked = keys.addPhone()
        #expect(unmarked != nil && keys.marks.count == 1, "a session without the cookie adds no mark")
    }

    @Test("The mark is read only from a well-formed cookie, and the TV keeps a digest, not the value")
    func browserMarkCookie() {
        let value = BrowserMark.generate()
        #expect(value.count == 22 && BrowserMark.generate() != value)
        #expect(BrowserMark.value(in: "a=1; \(BrowserMark.name)=\(value); b=2") == value)
        #expect(BrowserMark.value(in: "\(BrowserMark.name)=\(value)") == value)
        for header in [
            nil, "", "\(BrowserMark.name)=", "\(BrowserMark.name)=short", "x\(BrowserMark.name)=\(value)",
            "\(BrowserMark.name)=\(value)AA", "\(BrowserMark.name)=\(value.dropLast())*",
        ] {
            #expect(BrowserMark.value(in: header) == nil, "\(header ?? "nil")")
        }
        let digest = BrowserMark.digest(value)
        #expect(digest.count == 22 && digest != value && BrowserMark.digest(value) == digest)
        #expect(BrowserMark.digest(BrowserMark.generate()) != digest)
        #expect(
            BrowserMark.setCookie(keeping: "\(BrowserMark.name)=\(value)").hasPrefix("\(BrowserMark.name)=\(value);"))
        let fresh = BrowserMark.setCookie(keeping: nil)
        #expect(fresh.contains("HttpOnly") && fresh.contains("SameSite=Lax") && !fresh.contains("Secure"))
    }

    @Test("What a phone says about itself is cleaned, and only a home-network IPv4 address is kept")
    func details() {
        let details = PhoneDetails(
            ["name": "Kitchen\niPhone", "os": "iOS 27.2<script>", "browser": "Safari", "home": true],
            address: "192.168.1.23")
        #expect(details.name == "Kitchen iPhone" && details.os == "iOS 27.2script" && details.browser == "Safari")
        #expect(details.homeScreen && details.address == "192.168.1.23")
        for address in ["10.0.0.5", "172.16.0.1", "172.31.255.255", "169.254.3.4", "192.168.0.1"] {
            #expect(PhoneDetails.lanAddress(address) == address, "\(address)")
        }
        for address in ["8.8.8.8", "172.32.0.1", "127.0.0.1", "fe80::1", "192.168.1", "192.168.1.300", "?"] {
            #expect(PhoneDetails.lanAddress(address) == nil, "\(address)")
        }
        #expect(PhoneDetails([:], address: nil) == PhoneDetails(name: ""))
    }
}

extension RemoteKeys {
    /// The id one enrolment would get.
    fileprivate func enrolCopy() -> String? {
        var copy = self
        return copy.enrol()?.id
    }
}
