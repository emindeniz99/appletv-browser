import Foundation
import Testing

@testable import BrowserRemote

/// A backup waiting for Restore is up to 24 MB of decoded JSON in the app's memory. Before these
/// bounds a paired phone that uploaded, reconnected and uploaded again left one per session for
/// ten minutes, enough to have the app killed for memory (second security review, finding 7).
@Suite struct PendingPreviewsTests {
    @Test("A session's new file replaces its old one, and only the file it previewed is applied")
    func onePerSession() {
        var pending = PendingPreviews<String>(lifetime: 600)
        pending.put("first", id: "a", for: 1, now: 0)
        pending.put("second", id: "b", for: 1, now: 1)
        #expect(pending.count == 1)
        #expect(pending.take("a", for: 1, now: 2) == nil, "the replaced file was applied")
        #expect(pending.take("b", for: 2, now: 2) == nil, "another session applied it")
        #expect(pending.take("b", for: 1, now: 2) == "second")
        #expect(pending.take("b", for: 1, now: 2) == nil, "applied twice")
    }

    @Test("Sessions that reconnect in a loop never hold more than maxCount files; the newest wait")
    func capped() {
        var pending = PendingPreviews<Int>(lifetime: 600, maxCount: 2)
        for session in 1...50 { pending.put(session, id: "f\(session)", for: session, now: Double(session)) }
        #expect(pending.count == 2)
        #expect(pending.take("f50", for: 50, now: 51) == 50)
        #expect(pending.take("f49", for: 49, now: 51) == 49)
        #expect(pending.take("f1", for: 1, now: 51) == nil)
    }

    @Test("A preview goes when its session ends, when it is cancelled, past its lifetime, or on a profile switch")
    func dropped() {
        var pending = PendingPreviews<Int>(lifetime: 600)
        pending.put(1, id: "a", for: 1, now: 0)
        pending.drop(session: 1)
        #expect(pending.take("a", for: 1, now: 1) == nil, "kept after its session ended")

        pending.put(2, id: "b", for: 2, now: 0)
        pending.cancel("other", for: 2)
        #expect(pending.count == 1, "a cancel of another file dropped it")
        pending.cancel("b", for: 2)
        #expect(pending.count == 0)

        pending.put(3, id: "c", for: 3, now: 0)
        #expect(pending.take("c", for: 3, now: 600) == nil, "kept past its lifetime")

        pending.put(4, id: "d", for: 4, now: 0)
        pending.removeAll()
        #expect(pending.count == 0)
    }
}
