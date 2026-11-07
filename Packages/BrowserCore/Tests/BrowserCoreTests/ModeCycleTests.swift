import BrowserCore
import Testing

@Suite struct ModeCycleTests {
    @Test("A double Play/Pause walks pointer, clicks only, scroll and back to the pointer")
    func cycleVisitsAllThree() {
        var state = ModeCycle.pointer
        var seen: [ModeCycle] = []
        for _ in 0..<3 {
            state = state.next
            seen.append(state)
        }
        #expect(seen == [.clicksOnly, .scroll, .pointer])
    }

    @Test("Scroll mode wins over the touch setting: the page scrolls whatever that says")
    func currentState() {
        #expect(ModeCycle.current(isScrolling: true, touchMovesPointer: false) == .scroll)
        #expect(ModeCycle.current(isScrolling: false, touchMovesPointer: true) == .pointer)
        #expect(ModeCycle.current(isScrolling: false, touchMovesPointer: false) == .clicksOnly)
    }
}
