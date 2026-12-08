import BrowserCore
import Testing

/// Only four tabs may keep a web view. A tab past the limit that was loading kept its web view but was dropped
/// from the order, so it was never suspended again and the limit leaked one web view per such tab.
@Suite struct LiveEnginesTests {
    private func engines(_ ids: [String]) -> LiveEngines<String> {
        var engines = LiveEngines<String>(limit: 2)
        for id in ids.reversed() { engines.use(id) }
        return engines
    }

    @Test("Tabs past the limit give up their web views and leave the order")
    func trimsSurplus() {
        var live = engines(["a", "b", "c", "d"])
        var suspended: [String] = []
        live.trim {
            suspended.append($0)
            return true
        }
        #expect(suspended == ["c", "d"])
        #expect(live.order == ["a", "b"])
    }

    @Test("A busy tab past the limit stays tracked and is suspended on a later pass")
    func busyTabStaysTracked() {
        var live = engines(["a", "b", "c", "d"])
        live.trim { $0 != "c" }
        #expect(live.order == ["a", "b", "c"])
        var later: [String] = []
        live.trim {
            later.append($0)
            return true
        }
        #expect(later == ["c"])
        #expect(live.order == ["a", "b"])
    }

    /// The cap took the web view of the native player's tab, of a half-filled form and of media left
    /// playing, which the idle rule keeps (docs/bugs/2026-12-07-engine-cap-drops-kept-tabs.md).
    @Test("A tab the keep rule keeps stays past the limit with its web view, and the others past it go")
    func keptTabStaysPastTheLimit() {
        var live = engines(["a", "b", "c", "d"])
        var suspended: [String] = []
        live.trim(
            keeping: { $0 == "c" },
            suspending: {
                suspended.append($0)
                return true
            })
        #expect(suspended == ["d"])
        #expect(live.order == ["a", "b", "c"])
    }

    @Test("A kept tab inside the limit takes one of its places, so it adds no web view")
    func keptTabInsideTheLimitCounts() {
        var live = engines(["a", "b", "c"])
        var suspended: [String] = []
        live.trim(
            keeping: { $0 == "a" },
            suspending: {
                suspended.append($0)
                return true
            })
        #expect(suspended == ["c"])
        #expect(live.order == ["a", "b"])
    }

    @Test("A tab no longer kept gives up its web view on the next pass")
    func keptTabGoesOnceReleased() {
        var live = engines(["a", "b", "c"])
        live.trim(keeping: { $0 == "c" }, suspending: { _ in true })
        #expect(live.order == ["a", "b", "c"])
        live.trim { _ in true }
        #expect(live.order == ["a", "b"])
    }

    @Test("Using a tab moves it to the front, and a closed tab leaves the order")
    func useAndRemove() {
        var live = engines(["a", "b", "c"])
        live.use("c")
        #expect(live.order == ["c", "a", "b"])
        live.remove("a")
        #expect(live.order == ["c", "b"])
    }
}
