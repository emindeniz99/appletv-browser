import BrowserCore
import Foundation
import Testing

/// Show Remote Presses (C52) draws a remote that lights each press for a screen recording. A
/// viewer of the recording reads what was pressed from it, so each press must light the button
/// it is, once, long enough to be seen, and a hold must read as a hold.
@Suite struct RemoteVisualizerTests {
    @Test(
        "Each press the app sees lights the button it comes from",
        arguments: [
            (0, RemoteButton.up), (1, .down), (2, .left), (3, .right), (4, .select), (5, .menu), (6, .playPause),
        ])
    func pressLightsItsButton(raw: Int, button: RemoteButton) {
        #expect(RemoteButton.lit(byPressType: raw) == button)
        #expect(button.pressType == raw, "the drawing and the mapping disagree about \(button)")
        var visualizer = RemoteVisualizer()
        visualizer.pressBegan(id: 1, pressType: raw, at: 10)
        #expect(visualizer.lights(at: 10.1) == [button: .pressed])
    }

    @Test("Another remote's page and colour buttons are not on the Siri Remote: nothing lights")
    func otherRemotesButtons() {
        var visualizer = RemoteVisualizer()
        for raw in [30, 31, 32, 33, 99] {
            visualizer.pressBegan(id: raw, pressType: raw, at: 1)
            #expect(RemoteButton.lit(byPressType: raw) == nil)
        }
        #expect(visualizer.lights(at: 1).isEmpty)
        #expect(visualizer.lastPress.isEmpty)
    }

    @Test("tvOS keeps TV, Siri, power, volume and mute: they are drawn and never lit")
    func systemButtonsNeverLight() {
        let systemOnly: Set<RemoteButton> = [.tv, .volumeUp, .volumeDown, .mute, .siri, .power]
        for button in RemoteButton.allCases {
            #expect(button.canLight == !systemOnly.contains(button), "\(button)")
        }
    }

    @Test("A quick tap stays lit a quarter second after it comes up, long enough to see in a recording")
    func afterglow() {
        var visualizer = RemoteVisualizer()
        // Times in sixteenths of a second, which add up exactly.
        visualizer.pressBegan(id: 1, pressType: 4, at: 5)
        visualizer.pressEnded(id: 1, at: 5.0625)
        #expect(visualizer.lights(at: 5.25) == [.select: .pressed])
        #expect(visualizer.lights(at: 5.0625 + RemoteVisualizer.afterglow).isEmpty)
        #expect(visualizer.nextChange(after: 5.125) == 5.0625 + RemoteVisualizer.afterglow)
    }

    @Test("A press held past Select's hold reads as held, and says so once let go")
    func hold() {
        var visualizer = RemoteVisualizer()
        visualizer.pressBegan(id: 7, pressType: 6, at: 0)
        #expect(visualizer.lights(at: 0.3) == [.playPause: .pressed])
        #expect(visualizer.nextChange(after: 0.3) == RemoteVisualizer.holdAfter)
        #expect(visualizer.lights(at: 1) == [.playPause: .held])
        visualizer.pressEnded(id: 7, at: 1.2)
        #expect(visualizer.lastPress == "playPause held")
        visualizer.pressBegan(id: 8, pressType: 1, at: 2)
        visualizer.pressEnded(id: 8, at: 2.1)
        #expect(visualizer.lastPress == "down", "a tap after a hold must not read as held")
    }

    @Test("Two buttons down together both light, each on its own")
    func twoAtOnce() {
        var visualizer = RemoteVisualizer()
        visualizer.pressBegan(id: 1, pressType: 4, at: 0)
        visualizer.pressBegan(id: 2, pressType: 6, at: 0.7)
        #expect(visualizer.lights(at: 0.8) == [.select: .held, .playPause: .pressed])
        visualizer.pressEnded(id: 2, at: 0.9)
        #expect(visualizer.lights(at: 1) == [.select: .held, .playPause: .pressed])
    }

    @Test("A release that never came leaves no button lit for good: the next press of it replaces it")
    func lostRelease() {
        var visualizer = RemoteVisualizer()
        visualizer.pressBegan(id: 1, pressType: 2, at: 0)
        visualizer.pressBegan(id: 2, pressType: 2, at: 3)
        visualizer.pressEnded(id: 2, at: 3.1)
        #expect(visualizer.lights(at: 4).isEmpty)
    }

    @Test("The same press reported twice is one press, and an unknown release changes nothing")
    func eachPressOnce() {
        var visualizer = RemoteVisualizer()
        visualizer.pressBegan(id: 1, pressType: 0, at: 0)
        visualizer.pressBegan(id: 1, pressType: 0, at: 0.6)
        #expect(visualizer.lights(at: 0.6) == [.up: .held], "the second report restarted the press")
        visualizer.pressEnded(id: 9, at: 0.7)
        #expect(visualizer.lights(at: 0.7) == [.up: .held])
    }

    @Test("The touch dot starts in the middle, follows the finger and stays on the pad")
    func touchDot() throws {
        var visualizer = RemoteVisualizer()
        #expect(visualizer.touch == nil)
        visualizer.touchMoved(dx: 100, dy: 0)
        #expect(visualizer.touch == nil, "a move with no finger down drew a dot")
        visualizer.touchBegan()
        #expect(visualizer.touch?.x == 0 && visualizer.touch?.y == 0)
        visualizer.touchMoved(dx: 250, dy: 0)
        #expect(try #require(visualizer.touch?.x) == 0.5)
        visualizer.touchMoved(dx: 5_000, dy: 5_000)
        let dot = try #require(visualizer.touch)
        #expect(abs((dot.x * dot.x + dot.y * dot.y).squareRoot() - 1) < 1e-9, "the dot left the pad: \(dot)")
        visualizer.touchEnded()
        #expect(visualizer.touch == nil)
    }
}
