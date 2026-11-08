import BrowserCore
import Foundation
import Testing

/// `-WBLogPresses YES` must show, on the Apple TV, which presses reach the app and for how long,
/// to tell a held Play/Pause the app never saw from one it mishandled; the lines name buttons
/// and times only, so they are safe to keep for any tab.
@Suite struct RemotePressLogTests {
    @Test(
        "UIKit's press types read as the remote's buttons",
        arguments: [(6, "playPause"), (4, "select"), (5, "menu"), (0, "up"), (3, "right"), (31, "pageDown")])
    func names(raw: Int, name: String) {
        #expect(RemotePressLog.name(ofPressType: raw) == name)
    }

    @Test("A press type the list does not know keeps its number, so a new button still shows")
    func unknownType() {
        #expect(RemotePressLog.name(ofPressType: 99) == "type 99")
    }

    @Test("An end says how long the button was down: a hold and a tap read apart")
    func endHasDuration() {
        #expect(
            RemotePressLog.line(pressType: 6, phase: .ended, heldFor: 1.234, source: "window")
                == "Press playPause ended after 1.23 s (window)")
        #expect(
            RemotePressLog.line(pressType: 6, phase: .cancelled, heldFor: 0.61, source: "window")
                == "Press playPause cancelled after 0.61 s (window)")
    }

    @Test("A beginning has no duration")
    func beganHasNone() {
        #expect(
            RemotePressLog.line(pressType: 6, phase: .began, heldFor: 3, source: "game controller")
                == "Press playPause began (game controller)")
    }

    @Test("A hold's states read as words: began is when the hold fires, ended when it is let go")
    func gestureStates() {
        #expect(RemotePressLog.gestureStateName(1) == "began")
        #expect(RemotePressLog.gestureStateName(3) == "ended")
        #expect(RemotePressLog.gestureStateName(4) == "cancelled")
        #expect(RemotePressLog.gestureStateName(9) == "state 9")
    }
}
