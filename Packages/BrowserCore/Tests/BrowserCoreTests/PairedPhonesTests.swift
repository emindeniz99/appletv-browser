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
}
