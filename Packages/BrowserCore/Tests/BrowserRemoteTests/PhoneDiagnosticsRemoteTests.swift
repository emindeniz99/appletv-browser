import BrowserCore
import BrowserRemote
import Foundation
import Testing

/// Send to Phone and Diagnostics on the phone over the wire (docs/remote.md).
@Suite struct PhoneDiagnosticsRemoteTests {
    @Test("The panel's diag messages are understood; anything else is refused")
    func diagnosticsCommands() {
        #expect(RemoteCommand(["t": "diag", "op": "get", "id": "a1b2"]) == .diagnostics(.get(id: "a1b2")))
        #expect(RemoteCommand(["t": "diag", "op": "clear"]) == .diagnostics(.clear))
        for bad: [String: Any] in [
            ["t": "diag"], ["t": "diag", "op": "get"], ["t": "diag", "op": "get", "id": "../x"],
            ["t": "diag", "op": "get", "id": String(repeating: "a", count: 33)], ["t": "diag", "op": "delete"],
        ] {
            #expect(RemoteCommand(bad) == nil, "\(bad)")
        }
    }

    @Test("A session locked to a PIN reads no log and clears nothing")
    func lockedSession() {
        #expect(SessionLocks.gate(.diagnostics(.get(id: "a"))) == nil)
        #expect(SessionLocks.gate(.diagnostics(.clear)) == nil)
    }

    @Test("Send to Phone hands a phone only an address it can open: http or https with a host")
    func sentPageAddresses() throws {
        let page = try #require(
            SentPage.message(url: URL(string: "https://a.example/x?q=1#top")!, title: "  A  page\n", isPrivate: false))
        #expect(page["t"] as? String == "sent")
        #expect(page["url"] as? String == "https://a.example/x?q=1#top")
        #expect(page["title"] as? String == "A page")
        #expect(page["private"] as? Bool == false)
        // An empty title becomes the site, so the phone's card always names something.
        #expect(
            SentPage.message(url: URL(string: "http://b.example/")!, title: "", isPrivate: true)?["title"]
                as? String == "b.example")
        for address in [
            "javascript:alert(1)", "file:///etc/passwd", "data:text/html,x", "about:blank", "blob:https://a.example/1",
            "https:///nohost", "https://a.example/" + String(repeating: "x", count: SentPage.maxAddress),
        ] {
            let url = try #require(URL(string: address), "\(address)")
            #expect(SentPage.message(url: url, title: "x", isPrivate: false) == nil, "\(address)")
        }
    }

    @Test("The panel has a sentence for each diagnostics notice")
    func notices() {
        #expect(Set(DiagnosticsNotice.all).count == DiagnosticsNotice.all.count)
    }
}
