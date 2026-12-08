import BrowserCore
import Testing

/// Only four tabs may keep a web view. A tab past the limit that was loading kept its web view but was dropped
/// from the order, so it was never suspended again and the limit leaked one web view per such tab.
@Suite struct LiveEnginesTests {
    private func engines(_ ids: [String], limit: Int = 2, extra: Int = 2) -> LiveEngines<String> {
        var engines = LiveEngines<String>(limit: limit, extra: extra)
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
            keeping: { $0 == "c" ? .kept : .no },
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
            keeping: { $0 == "a" ? .kept : .no },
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
        live.trim(keeping: { $0 == "c" ? .kept : .no }, suspending: { _ in true })
        #expect(live.order == ["a", "b", "c"])
        live.trim { _ in true }
        #expect(live.order == ["a", "b"])
    }

    /// Every video tab left playing kept an engine, so watching one after another grew the engines
    /// until a memory warning dropped them all; the TV warned with two to four tabs open.
    @Test("Seven kept tabs keep six web views: the four and two past them, the oldest kept one goes")
    func keptTabsStopAtTheCeiling() {
        let ids = ["a", "b", "c", "d", "e", "f", "g"]
        var live = engines(ids, limit: 4)
        var suspended: [String] = []
        live.trim(
            keeping: { _ in .kept },
            suspending: {
                suspended.append($0)
                return true
            })
        #expect(suspended == ["g"])
        #expect(live.order == ["a", "b", "c", "d", "e", "f"])
    }

    @Test("The native player's tab keeps its web view even as the oldest; the oldest kept one goes")
    func nativePlayerSurvivesTheCeiling() {
        let ids = ["a", "b", "c", "d", "e", "f", "player"]
        var live = engines(ids, limit: 4)
        var suspended: [String] = []
        live.trim(
            keeping: { $0 == "player" ? .always : .kept },
            suspending: {
                suspended.append($0)
                return true
            })
        #expect(suspended == ["f"])
        #expect(live.order == ["a", "b", "c", "d", "e", "player"])
    }

    @Test("Tabs that are not kept go first; kept ones past the limit stay while there is room")
    func freeTabsGoBeforeKeptOnes() {
        var live = engines(["a", "b", "c", "d", "e", "f"], limit: 2)
        var suspended: [String] = []
        live.trim(
            keeping: { ["d", "f"].contains($0) ? .kept : .no },
            suspending: {
                suspended.append($0)
                return true
            })
        #expect(suspended == ["c", "e"])
        #expect(live.order == ["a", "b", "d", "f"])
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
