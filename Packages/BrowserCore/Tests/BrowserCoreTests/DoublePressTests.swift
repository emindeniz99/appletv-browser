import Testing

@testable import BrowserCore

/// The owner wants to switch the touch surface between Move Pointer and Clicks Only without
/// opening Settings: a double press of Play/Pause on a page does it. A single press still opens
/// the menu, the most used button in the app, so it may only wait the short window, and a held
/// Play/Pause must still play the page's video.
@Suite struct DoublePressTests {
    @Test("A quick double press is a double, decided when the second press comes up")
    func double() {
        var press = DoublePress()
        let result1 = press.pressBegan(at: 10.0)
        #expect(!result1)
        let result2 = press.tapped(at: 10.1)
        #expect(result2 == .first)
        let result3 = press.pressBegan(at: 10.22)
        #expect(result3, "0.12 s after the first came up")
        let result4 = press.tapped(at: 10.3)
        #expect(result4 == .double)
    }

    @Test("A press after the window is a new single press")
    func slowSecondPress() {
        var press = DoublePress()
        _ = press.pressBegan(at: 10.0)
        let result5 = press.tapped(at: 10.1)
        #expect(result5 == .first)
        let result6 = press.pressBegan(at: 10.1 + DoublePress.window + 0.05)
        #expect(!result6)
        let result7 = press.tapped(at: 10.5)
        #expect(result7 == .first, "it opens the menu like any single press")
    }

    @Test("The single press waits no longer than the window, a fraction of a second")
    func shortWait() {
        #expect(DoublePress.window <= 0.25)
        #expect(DoublePress.window >= 0.2, "XCUIRemote's quick double press left up to 0.2 s between presses")
    }

    @Test("A second press that turns into a hold is not a double")
    func secondPressHeld() {
        var press = DoublePress()
        _ = press.pressBegan(at: 10.0)
        _ = press.tapped(at: 10.1)
        let result8 = press.pressBegan(at: 10.2)
        #expect(result8)
        press.reset()  // the hold recognizer fired: the video plays
        let result9 = press.tapped(at: 11.0)
        #expect(result9 == .first, "the next press starts afresh")
    }

    @Test("A lost second press does not turn a later press into a double")
    func lostSecondPress() {
        var press = DoublePress()
        _ = press.pressBegan(at: 10.0)
        _ = press.tapped(at: 10.1)
        let result10 = press.pressBegan(at: 10.2)
        #expect(result10)
        // That press never came up as a tap; much later, a new press:
        let result11 = press.pressBegan(at: 14.0)
        #expect(!result11)
        let result12 = press.tapped(at: 14.1)
        #expect(result12 == .first)
    }

    @Test("Three quick presses: a double, then a new first press")
    func triple() {
        var press = DoublePress()
        _ = press.pressBegan(at: 10.0)
        _ = press.tapped(at: 10.1)
        _ = press.pressBegan(at: 10.2)
        let result13 = press.tapped(at: 10.3)
        #expect(result13 == .double)
        let result14 = press.pressBegan(at: 10.4)
        #expect(!result14)
        let result15 = press.tapped(at: 10.5)
        #expect(result15 == .first)
    }
}
