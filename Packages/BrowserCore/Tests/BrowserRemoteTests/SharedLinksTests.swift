import BrowserRemote
import Foundation
import Testing

/// Open on TV (docs/design/open-on-tv.md): a phone shares a link, the TV opens it, or asks first
/// with one question at a time.
@Suite struct SharedLinksTests {
    private func link(_ text: String = "https://example.com/a?b=c#d", phone: String = "p", newTab: Bool = true)
        -> SharedLink
    {
        SharedLink(text, newTab: newTab, phone: phone)!
    }

    @Test("A share is an open with share: true, read with the phone it came from; newTab defaults to a new tab")
    func parses() {
        let message: [String: Any] = ["t": "open", "share": true, "text": "https://example.com/"]
        #expect(RemoteCommand(message, phone: "p") == .share(link("https://example.com/")))
        var sameTab = message
        sameTab["newTab"] = false
        #expect(RemoteCommand(sameTab, phone: "p") == .share(link("https://example.com/", newTab: false)))
        // The Type screen's Open stays what it was: an address or a search, in the tab on screen.
        #expect(RemoteCommand(["t": "open", "text": "cats"], phone: "p") == .open(text: "cats", newTab: false))
    }

    @Test("A share without a phone is refused: the server must say who shared it")
    func needsPhone() {
        #expect(RemoteCommand(["t": "open", "share": true, "text": "https://example.com/"]) == nil)
    }

    @Test("The TV opens only an http or https address with a host from a share, never a search or a script")
    func onlyAddresses() {
        for good in [
            "http://example.com", "https://example.com/path?q=1#f", "HTTPS://Example.com/", "https://192.168.1.2:8080/",
        ] {
            #expect(SharedLink.url(good) != nil, "\(good)")
        }
        let bad = [
            "", "example.com", "cats and dogs", "javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi",
            "https://", "https:///path", "https://example.com/a b", "https://example.com/\n",
            "ftp://example.com/", "https://example.com/" + String(repeating: "a", count: 2_048),
        ]
        for text in bad {
            #expect(SharedLink.url(text) == nil, "\(text.prefix(40))")
            #expect(RemoteCommand(["t": "open", "share": true, "text": text], phone: "p") == nil)
        }
        #expect(link("https://www.example.com/x").host == "www.example.com")
    }

    @Test("Each answer tells the phone what happened; Remove closes its session instead")
    func answers() {
        #expect(ShareAnswer.once.notice == "opened" && ShareAnswer.day.notice == "opened")
        #expect(ShareAnswer.reject.notice == "share-rejected")
        #expect(ShareAnswer.remove.notice == nil)
        #expect(ShareAnswer.allCases.filter(\.opens) == [.once, .day])
        // The codes are protocol: the phone's page shows a sentence for each.
        #expect(
            [ShareNotice.opened, ShareNotice.rejected, ShareNotice.timeout, ShareNotice.invalid]
                == ["opened", "share-rejected", "share-timeout", "share-invalid"])
    }

    @Test("One question at a time, oldest first; the next appears only after the one on screen is answered")
    func oneAtATime() {
        var queue = ShareQueue()
        #expect(queue.add(link("https://a.example/"), from: 1, at: 0) == .queued(1))
        #expect(queue.add(link("https://b.example/", phone: "q"), from: 2, at: 1) == .queued(2))
        #expect(queue.shown == nil, "nothing is on screen until the app shows it")
        #expect(queue.showNext(at: 2)?.id == 1)
        #expect(queue.showNext(at: 3) == nil, "a second question never covers the first")
        #expect(queue.shown?.id == 1)
        #expect(queue.take(1)?.link.url.absoluteString == "https://a.example/")
        #expect(queue.showNext(at: 4)?.id == 2)
        #expect(queue.take(1) == nil, "an answered question cannot be answered again")
    }

    @Test("The same link from the same phone joins the waiting request, so one answer serves both")
    func joins() {
        var queue = ShareQueue()
        #expect(queue.add(link(), from: 1, at: 0) == .queued(1))
        #expect(queue.add(link(), from: 7, at: 1) == .joined(1))
        #expect(queue.add(link(), from: 7, at: 2) == .joined(1))
        #expect(queue.requests.map(\.clients) == [[1, 7]])
        // Another phone, or the same link for the tab on screen, is a question of its own.
        #expect(queue.add(link(phone: "q"), from: 8, at: 3) == .queued(2))
        #expect(queue.add(link(newTab: false), from: 1, at: 4) == .queued(3))
    }

    @Test("At most four shares wait, the one on screen included; a fifth is turned away as busy")
    func capacity() {
        var queue = ShareQueue()
        for index in 0..<ShareQueue.capacity {
            #expect(queue.add(link("https://\(index).example/"), from: index, at: 0) == .queued(index + 1))
        }
        #expect(queue.add(link("https://late.example/"), from: 9, at: 0) == .full)
        // A repeat still joins: it adds no question.
        #expect(queue.add(link("https://0.example/"), from: 9, at: 0) == .joined(1))
    }

    @Test("The question on screen times out after 30 s; one waiting in line gives up after 60 s")
    func expiry() {
        var queue = ShareQueue()
        _ = queue.add(link("https://a.example/"), from: 1, at: 0)
        _ = queue.add(link("https://b.example/"), from: 2, at: 10)
        _ = queue.showNext(at: 20)
        #expect(queue.expired(at: 49.9).isEmpty)
        #expect(queue.expired(at: 50).map(\.id) == [1], "30 s after it appeared, not after it arrived")
        #expect(queue.expired(at: 69.9).isEmpty)
        #expect(queue.expired(at: 70).map(\.id) == [2], "60 s in line, never shown")
        #expect(queue.isEmpty)
    }

    @Test("Removing a phone drops its shares and keeps the others in order")
    func removePhone() {
        var queue = ShareQueue()
        _ = queue.add(link("https://a.example/"), from: 1, at: 0)
        _ = queue.add(link("https://b.example/", phone: "q"), from: 2, at: 0)
        _ = queue.add(link("https://c.example/"), from: 1, at: 0)
        _ = queue.showNext(at: 1)
        #expect(queue.removeAll(from: "p").map(\.id) == [1, 3])
        #expect(queue.requests.map(\.id) == [2])
        #expect(queue.shown == nil, "the next question is not on screen until the app shows it")
        #expect(queue.removeAll().map(\.id) == [2] && queue.isEmpty)
    }

    @Test("A test launch's time scale shortens the question's 30 s and the line's 60 s alike")
    func scaledExpiry() {
        var queue = ShareQueue(scale: 0.25)
        _ = queue.add(link("https://a.example/"), from: 1, at: 0)
        _ = queue.add(link("https://b.example/"), from: 2, at: 0)
        _ = queue.showNext(at: 0)
        #expect(queue.expired(at: 7.4).isEmpty)
        #expect(queue.expired(at: 7.5).map(\.id) == [1], "30 s at 0.25")
        #expect(queue.expired(at: 14.9).isEmpty)
        #expect(queue.expired(at: 15).map(\.id) == [2], "60 s at 0.25")
        #expect(ShareQueue().scale == 1)
    }
}
