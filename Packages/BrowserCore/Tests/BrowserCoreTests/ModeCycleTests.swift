import BrowserCore
import Testing

@Suite struct ModeCycleTests {
    @Test("A held Select walks pointer, link mode, clicks only, scroll and back to the pointer")
    func cycleVisitsAllFour() {
        var state = ModeCycle.pointer
        var seen: [ModeCycle] = []
        for _ in 0..<4 {
            state = state.next
            seen.append(state)
        }
        #expect(seen == [.links, .clicksOnly, .scroll, .pointer])
    }

    @Test("Scroll mode wins over the touch setting: the page scrolls whatever that says")
    func currentState() {
        #expect(ModeCycle.current(isScrolling: true, surface: .clicksOnly) == .scroll)
        #expect(ModeCycle.current(isScrolling: true, surface: .links) == .scroll)
        #expect(ModeCycle.current(isScrolling: false, surface: .pointer) == .pointer)
        #expect(ModeCycle.current(isScrolling: false, surface: .links) == .links)
    }

    @Test("Under VoiceOver the pointer, which nobody sees, is left out: link mode and Scroll mode only")
    func voiceOver() {
        #expect(ModeCycle.links.next(voiceOver: true) == .scroll)
        #expect(ModeCycle.scroll.next(voiceOver: true) == .links)
        #expect(ModeCycle.pointer.next(voiceOver: true) == .scroll)
        #expect(ModeCycle.links.next(voiceOver: false) == .clicksOnly)
    }
}
