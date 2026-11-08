import Foundation
import Testing

@testable import BrowserCore

/// Settings > Phone Remote lists every phone that can connect, so each can be removed alone.
@Suite struct PairedPhonesTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func phone(_ id: String, _ name: String = "iPhone · Safari") -> PairedPhone {
        PairedPhone(id: id, name: name, paired: start, transport: .home)
    }

    @Test("A new phone goes first; seen moves its time and transport; remove takes only that one")
    func changes() {
        var list = PairedPhoneList([phone("a")])
        list.add(phone("b"))
        #expect(list.phones.map(\.id) == ["b", "a"])
        list.seen("a", at: start.addingTimeInterval(90), over: .secure)
        #expect(list.phones[1].seenDate == start.addingTimeInterval(90) && list.phones[1].transport == .secure)
        #expect(list.phones[1].pairedDate == start)
        list.remove("b")
        #expect(list.phones.map(\.id) == ["a"])
    }

    @Test("A phone can be renamed on the TV: trimmed, at most 40 characters, never empty")
    func rename() {
        var list = PairedPhoneList([phone("a"), phone("b", "iPad · Safari")])
        let renamed = list.rename("a", to: "  Kitchen iPhone  ")
        #expect(renamed && list.phones.map(\.name) == ["Kitchen iPhone", "iPad · Safari"], "only that phone")
        let blank = list.rename("a", to: "   ")
        #expect(!blank && list.phones[0].name == "Kitchen iPhone")
        let long = list.rename("a", to: String(repeating: "x", count: 60))
        #expect(long && list.phones[0].name.count == 40)
        let unknown = list.rename("nobody", to: "Name")
        #expect(!unknown)
        // It survives the round trip through UserDefaults' data.
        #expect(PairedPhoneList.decoded(list.encoded()).phones[0].name.count == 40)
    }

    @Test("Seen from a home-network address, it keeps the address; details round-trip with one-letter keys")
    func detailsAndAddress() {
        var list = PairedPhoneList([
            PairedPhone(
                id: "a", name: "iPhone · Safari", paired: start, transport: .home, os: "iOS 27.2", browser: "Safari",
                homeScreen: true, address: "192.168.1.20")
        ])
        list.seen("a", at: start.addingTimeInterval(60), over: .secure, from: "192.168.1.21")
        list.seen("a", at: start.addingTimeInterval(90), over: .secure)
        #expect(list.phones[0].address == "192.168.1.21", "an unknown address does not erase the last one")
        let text = String(decoding: list.encoded(), as: UTF8.self)
        #expect(text.contains("\"o\":\"iOS 27.2\"") && text.contains("\"h\":true") && text.contains("\"a\":"))
        #expect(PairedPhoneList.decoded(list.encoded()) == list)
        #expect(list.encoded().count < 180, "\(list.encoded().count) bytes")
    }

    @Test("The list follows the credentials: none without one, and one for a credential without a record")
    func matching() {
        let list = PairedPhoneList([phone("a"), phone("gone")]).matching(["a", "lost"], now: start)
        #expect(list.phones.map(\.id) == ["a", "lost"])
        #expect(list.phones[1].name.isEmpty, "listed without a name, so it can still be removed")
    }

    @Test("It round-trips with one-letter keys and whole seconds, about 90 bytes a phone")
    func encoding() throws {
        let list = PairedPhoneList([phone("Qm9vYmFyYmF6", "iPhone · Safari")])
        let data = list.encoded()
        #expect(PairedPhoneList.decoded(data) == list)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"i\":") && text.contains("\"t\":\"home\"") && !text.contains("."))
        #expect(data.count < 100, "\(data.count) bytes")
        #expect(PairedPhoneList.decoded(nil).phones.isEmpty && PairedPhoneList.decoded(Data("x".utf8)).phones.isEmpty)
    }

    @Test("Accept for a Day trusts that phone's shared links for 24 hours, and only that phone's")
    func trustForADay() {
        var list = PairedPhoneList([phone("a"), phone("b")])
        #expect(!list.trustsShares("a", at: start), "a phone asks until someone accepts for a day")
        let trusted = list.trustShares("a", from: start)
        #expect(trusted)
        #expect(list.trustsShares("a", at: start.addingTimeInterval(24 * 3600 - 1)))
        #expect(!list.trustsShares("a", at: start.addingTimeInterval(24 * 3600)), "a day, not longer")
        #expect(!list.trustsShares("b", at: start), "another phone still asks")
        #expect(list.phones[0].sharesWithoutAsking(at: start) == start.addingTimeInterval(24 * 3600))
        #expect(list.phones[0].sharesWithoutAsking(at: start.addingTimeInterval(24 * 3600)) == nil)
        let unknown = list.trustShares("nobody", from: start)
        #expect(!unknown)
        // It survives the round trip through UserDefaults' data, as whole seconds under "u".
        let text = String(decoding: list.encoded(), as: UTF8.self)
        #expect(text.contains("\"u\":\(Int(start.timeIntervalSince1970) + 24 * 3600)"))
        #expect(PairedPhoneList.decoded(list.encoded()).trustsShares("a", at: start))
    }

    @Test("Ask Again ends the day for one phone, or for every phone when the setting is turned off")
    func askAgain() {
        var list = PairedPhoneList([phone("a"), phone("b")])
        list.trustShares("a", from: start)
        list.trustShares("b", from: start)
        list.askAgain("a")
        #expect(!list.trustsShares("a", at: start) && list.trustsShares("b", at: start))
        list.askAgain()
        #expect(!list.trustsShares("b", at: start))
        #expect(!String(decoding: list.encoded(), as: UTF8.self).contains("\"u\""), "nothing kept once it asks")
    }
}
