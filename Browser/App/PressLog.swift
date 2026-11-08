//
//  PressLog.swift
//  Browser
//
//  `-WBLogPresses YES`: every remote press the app's window sees, and what the browser made of
//  Play/Pause, go to the diagnostics log (`RemotePressLog` in BrowserCore). Built to find out on
//  the Apple TV whether a held Play/Pause over playing page media reaches the app at all: in the
//  simulator, while page media played, tvOS often gave the whole press to the Now Playing player
//  (WebKit's), and the app saw nothing (docs/bugs, the held Play/Pause bug). The lines carry
//  buttons, phases and times only, no page data. Off unless the launch argument is given.
//
//  Two observers, neither of which changes what a press does:
//  - a gesture recognizer on the window that never recognizes, so it sees each press that UIKit
//    delivers anywhere in the window, with its duration;
//  - the GameController framework's view of the Siri Remote (Play/Pause is the micro gamepad's
//    button X, Select its button A), which reports the button's state from the controller and
//    may see a press that never became a UIPress.
//

import BrowserCore
import GameController
import UIKit

enum PressLog {
    /// Starts both observers for `window`, once per launch with the flag.
    static func start(in window: UIWindow) {
        guard TestMode.logPresses, !isStarted else { return }
        isStarted = true
        window.addGestureRecognizer(PressObserver())
        Diagnostics.log(.input, "Press log on (window and game controller)")
        GameControllerWatch.start()
    }

    private static var isStarted = false

    /// A line about what the browser did with a press (the hold fired, the menu opened), only
    /// with the flag.
    static func note(_ message: String) {
        guard TestMode.logPresses else { return }
        Diagnostics.log(.input, message)
    }
}

/// Sees every press delivered in its window and never recognizes, so no other recognizer or
/// responder loses one: it cancels nothing and delays nothing.
private final class PressObserver: UIGestureRecognizer {
    private var began: [ObjectIdentifier: TimeInterval] = [:]

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = []
        // A plain recognizer takes only Select by default; this one takes every remote button.
        let types: [UIPress.PressType] = [
            .upArrow, .downArrow, .leftArrow, .rightArrow, .select, .menu, .playPause, .pageUp, .pageDown,
            .tvRemoteOneTwoThree, .tvRemoteFourColors,
        ]
        allowedPressTypes = types.map { NSNumber(value: $0.rawValue) }
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        for press in presses {
            began[ObjectIdentifier(press)] = press.timestamp
            log(press, .began, heldFor: nil)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        finish(presses, .ended)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        finish(presses, .cancelled)
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    private func finish(_ presses: Set<UIPress>, _ phase: RemotePressLog.Phase) {
        for press in presses {
            let start = began.removeValue(forKey: ObjectIdentifier(press))
            log(press, phase, heldFor: start.map { press.timestamp - $0 })
        }
        // Back to `.possible` for the next press once none is down.
        if began.isEmpty { state = .failed }
    }

    private func log(_ press: UIPress, _ phase: RemotePressLog.Phase, heldFor: TimeInterval?) {
        Diagnostics.log(
            .input,
            RemotePressLog.line(pressType: press.type.rawValue, phase: phase, heldFor: heldFor, source: "window"))
    }
}

/// The Siri Remote as GameController reports it. Handlers only log; they consume nothing.
private enum GameControllerWatch {
    static func start() {
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { _ in
            Task { @MainActor in GameControllerWatch.scan() }
        }
        scan()
    }

    static func scan() {
        for controller in GCController.controllers() {
            guard let pad = controller.microGamepad else { continue }
            pad.buttonX.pressedChangedHandler = handler(pressType: UIPress.PressType.playPause.rawValue)
            pad.buttonA.pressedChangedHandler = handler(pressType: UIPress.PressType.select.rawValue)
        }
    }

    /// Made outside the main actor: GameController calls it on its handler queue (`docs/crash-audit.md`).
    nonisolated private static func handler(pressType: Int) -> GCControllerButtonValueChangedHandler {
        { _, _, pressed in
            let line = RemotePressLog.line(
                pressType: pressType, phase: pressed ? .began : .ended, heldFor: nil, source: "game controller")
            Task { @MainActor in Diagnostics.log(.input, line) }
        }
    }
}
