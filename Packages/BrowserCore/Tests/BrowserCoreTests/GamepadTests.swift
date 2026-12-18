//
//  GamepadTests.swift
//  BrowserCoreTests
//
//  A game controller on a page (C2) and a page game that reads it (C46), driven with made-up
//  input: no controller is paired with the machine that runs these.
//

import CoreGraphics
import Foundation
import Testing

@testable import BrowserCore

@Suite struct GamepadTests {
    // MARK: The sticks

    @Test("Inside the round dead zone nothing moves, so a worn stick's drift leaves the pointer alone")
    func deadZone() {
        #expect(GamepadStick.response(x: 0.15, y: 0.1) == .zero)
        // 0.19 on both axes is 0.27 from the centre: outside a round zone, though each axis is inside.
        #expect(GamepadStick.response(x: 0.19, y: 0.19) != .zero)
        #expect(!GamepadStick.isPushed(x: 0.2, y: 0))
    }

    @Test("The response is squared past the dead zone: a half push is fine control, a full one full speed")
    func squaredResponse() {
        let full = GamepadStick.response(x: 1, y: 0)
        #expect(abs(full.dx - 1) < 1e-9 && full.dy == 0)
        // Halfway between the dead zone and the edge gives a quarter, not a half.
        let half = GamepadStick.response(x: 0.6, y: 0)
        #expect(abs(half.dx - 0.25) < 1e-9)
        // GameController's up is the screen's up: negative y on screen.
        #expect(GamepadStick.response(x: 0, y: 1).dy < 0)
    }

    @Test("The left stick moves the pointer by speed and time, scaled by Pointer Speed")
    func pointerMoves() {
        var driver = GamepadDriver()
        let out = driver.step(
            GamepadState(leftX: 1), now: 1, dt: 0.05, stick: .pointer, pointerScale: 2, scrollScale: 1)
        #expect(abs(out.pointer.dx - GamepadDriver.pointerSpeed * 0.1) < 1e-6, "\(out.pointer)")
        #expect(out.scroll == .zero)
        // A frame that took long (the app was busy) does not throw the pointer across the screen.
        let late = driver.step(
            GamepadState(leftX: 1), now: 3, dt: 2, stick: .pointer, pointerScale: 1, scrollScale: 1)
        #expect(abs(late.pointer.dx - GamepadDriver.pointerSpeed * 0.1) < 1e-6)
    }

    @Test("The right stick scrolls down when pushed down, scaled by Scroll Speed")
    func rightStickScrolls() {
        var driver = GamepadDriver()
        let out = driver.step(
            GamepadState(rightY: -1), now: 1, dt: 0.1, stick: .pointer, pointerScale: 1, scrollScale: 0.5)
        #expect(abs(out.scroll.dy - GamepadDriver.scrollSpeed * 0.05) < 1e-6, "\(out.scroll)")
        #expect(out.pointer == .zero)
    }

    @Test("In Keyboard mode the left stick is an arrow once, then repeats as a held remote arrow")
    func keyboardModeSteps() {
        var driver = GamepadDriver()
        func keys(_ x: Double, _ y: Double, at now: Double) -> [LinkDirection] {
            driver.step(
                GamepadState(leftX: x, leftY: y), now: now, dt: 1 / 60, stick: .keys, pointerScale: 1,
                scrollScale: 1
            ).keys
        }
        #expect(keys(0.4, 0, at: 0) == [], "a lean below the step's push sent a key")
        #expect(keys(0.9, 0, at: 0.1) == [.right])
        #expect(keys(0.9, 0, at: 0.3) == [], "it repeated before the remote's delay")
        #expect(keys(0.9, 0, at: 0.1 + KeyRepeat.delay) == [.right])
        // Easing back to 0.35 still holds it (`stepRelease`), so no new first press.
        #expect(keys(0.35, 0, at: 0.55) == [])
        #expect(keys(0, 0, at: 0.6) == [])
        #expect(keys(0, 1, at: 0.7) == [.up])
    }

    // MARK: Buttons

    @Test("X, Y, the bumpers and the triggers act once, when they go down")
    func buttonsActOnPress() {
        var driver = GamepadDriver()
        func actions(_ buttons: [GamepadButton], at now: Double) -> [GamepadDriver.Action] {
            var state = GamepadState()
            for button in buttons { state[button] = 1 }
            return driver.step(state, now: now, dt: 1 / 60, stick: .pointer, pointerScale: 1, scrollScale: 1).actions
        }
        #expect(actions([.x], at: 0) == [.newTab])
        #expect(actions([.x], at: 0.1) == [], "a held X opened another tab")
        #expect(actions([], at: 0.2) == [])
        #expect(Set(actions([.y, .leftShoulder, .rightShoulder], at: 0.3)) == [.history, .previousTab, .nextTab])
        #expect(Set(actions([.leftTrigger, .rightTrigger], at: 0.4)) == [.zoomOut, .zoomIn])
        // A, B and the d-pad are tvOS's Select, Back and arrows: the driver leaves them.
        #expect(actions([.a, .b, .up, .menu], at: 0.5) == [])
    }

    @Test("A trigger counts from half its travel")
    func triggerThreshold() {
        var driver = GamepadDriver()
        var state = GamepadState()
        state[.rightTrigger] = 0.4
        #expect(driver.step(state, now: 0, dt: 0, stick: .pointer, pointerScale: 1, scrollScale: 1).actions == [])
        state[.rightTrigger] = 0.6
        #expect(
            driver.step(state, now: 0.1, dt: 0, stick: .pointer, pointerScale: 1, scrollScale: 1).actions == [.zoomIn])
    }

    @Test("After a reset, a button still held when the page comes back does not fire")
    func resetSwallowsHeld() {
        var driver = GamepadDriver()
        var state = GamepadState()
        state[.x] = 1
        driver.reset(held: state)
        #expect(driver.step(state, now: 0, dt: 0, stick: .pointer, pointerScale: 1, scrollScale: 1).actions == [])
    }

    // MARK: The presses tvOS makes of the pad

    @Test("The stick's arrow copies are dropped while it leans, the d-pad's arrows are kept")
    func stickArrowsDropped() {
        var presses = GamepadPresses()
        presses.note(GamepadState(leftX: 0.9), at: 1)
        #expect(presses.drops(.arrow, pageOwnsPad: false, at: 1.05))
        #expect(!presses.drops(.arrow, pageOwnsPad: false, at: 1.5), "a remote arrow after the stick was dropped")
        var dpad = GamepadState()
        dpad[.right] = 1
        presses.note(dpad, at: 2)
        #expect(!presses.drops(.arrow, pageOwnsPad: false, at: 2.05), "the d-pad's arrow was dropped")
        // Select and Back stay tvOS's on the browser's pages: they are the remote's buttons.
        var ab = GamepadState()
        ab[.a] = 1
        ab[.b] = 1
        presses.note(ab, at: 3)
        #expect(!presses.drops(.select, pageOwnsPad: false, at: 3.05))
        #expect(!presses.drops(.back, pageOwnsPad: false, at: 3.05))
    }

    @Test("X and Y's Play/Pause copy is dropped, so X opens a tab without raising the toolbar")
    func playPauseCopyDropped() {
        var presses = GamepadPresses()
        var state = GamepadState()
        state[.x] = 1
        presses.note(state, at: 1)
        #expect(presses.drops(.playPause, pageOwnsPad: false, at: 1.4))
        #expect(!presses.drops(.playPause, pageOwnsPad: false, at: 2), "the remote's Play/Pause was dropped")
    }

    @Test("While a game owns the pad, B does not leave it and A does not click, but the remote still works")
    func gameOwnsEveryCopy() {
        var presses = GamepadPresses()
        var state = GamepadState()
        state[.a] = 1
        state[.b] = 1
        state[.down] = 1
        presses.note(state, at: 1)
        #expect(presses.drops(.back, pageOwnsPad: true, at: 1.1))
        #expect(presses.drops(.select, pageOwnsPad: true, at: 1.1))
        #expect(presses.drops(.arrow, pageOwnsPad: true, at: 1.1))
        #expect(!presses.drops(.back, pageOwnsPad: true, at: 2), "the remote's Back was dropped during a game")
        #expect(!presses.drops(.select, pageOwnsPad: true, at: 2))
    }

    // MARK: Who owns the pad

    @Test("A page polling getGamepads owns the pad; one read, or reads that stopped, do not")
    func pageOwnsWhilePolling() {
        var owner = GamepadOwner()
        owner.read(at: 1)
        #expect(!owner.pageOwns(at: 1.1), "a single look took the pad")
        owner.read(at: 1.2)
        #expect(owner.pageOwns(at: 1.3))
        #expect(!owner.pageOwns(at: 2.5), "the pad stayed the page's after it stopped reading")
        owner.read(at: 10)
        #expect(!owner.pageOwns(at: 10.1), "a read long after the last one counts as polling")
        owner.read(at: 10.2)
        owner.reset()
        #expect(!owner.pageOwns(at: 10.3), "the reads outlived their page")
    }

    // MARK: The test script

    @Test("A script holds each value from its step on")
    func script() throws {
        let script = try #require(GamepadScript("0.5 lx=1 a=1; 1.5 lx=0; 0.2 ry=-1"))
        #expect(script.state(at: 0.1) == GamepadState(vendor: "Test"))
        #expect(script.state(at: 0.3).rightY == -1)
        let mid = script.state(at: 1)
        #expect(mid.leftX == 1 && mid.isPressed(.a) && mid.rightY == -1)
        #expect(script.state(at: 2).leftX == 0 && script.state(at: 2).isPressed(.a))
        #expect(script.duration == 1.5)
    }

    @Test(
        "A mistyped script is refused rather than pressing nothing",
        arguments: ["", "x lx=1", "1 lz=1", "1 a", "-1 a=1"])
    func badScript(text: String) {
        #expect(GamepadScript(text) == nil)
    }

    @Test("A pad counts as used only once a button is down or a stick is out of its dead zone")
    func isUsed() {
        #expect(!GamepadState.rest.isUsed)
        #expect(!GamepadState(leftX: 0.1, rightY: -0.15).isUsed, "a resting stick's noise woke the bridge")
        #expect(GamepadState(rightX: 0.9).isUsed)
        var trigger = GamepadState()
        trigger[.leftTrigger] = 0.3
        #expect(!trigger.isUsed, "a trigger brushed below half its travel woke the bridge")
        trigger[.leftTrigger] = 0.6
        #expect(trigger.isUsed)
    }

    // MARK: Tabs

    @Test("The bumpers go round the tabs of the current side only")
    func tabNeighbours() {
        let a = UUID()
        let b = UUID()
        let p = UUID()
        let c = UUID()
        let order = TabOrder([(a, false), (p, true), (b, false), (c, false)])
        #expect(order.neighbor(of: a, step: 1) == b)
        #expect(order.neighbor(of: c, step: 1) == a)
        #expect(order.neighbor(of: a, step: -1) == c)
        #expect(order.neighbor(of: p, step: 1) == nil, "a lone private tab switched to a normal one")
    }

    // MARK: What the page reads

    @Test("The page's state names the pad as WebKit would and flips the y axes to the standard mapping's")
    func pageJSON() {
        var state = GamepadState(vendor: "Pad \"Maker\"", leftY: 1, rightX: 0.12345)
        state[.rightTrigger] = 0.5
        let json = state.pageJSON
        #expect(json.contains("\"id\":\"Pad \\\"Maker\\\" Extended Gamepad\""), "\(json)")
        #expect(json.contains("\"a\":[0,-1,0.123,0]"), "\(json)")
        #expect(json.contains("\"b\":[0,0,0,0,0,0,0,0.5,0,0,0,0,0,0,0,0,0]"), "\(json)")
        let parsed = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        #expect((parsed?["b"] as? [Double])?.count == GamepadButton.allCases.count)
    }
}
