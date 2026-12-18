//
//  GamepadInput.swift
//  Browser
//
//  A paired game controller (C2, C46; docs/remote-controls.md, Game controllers). The browser
//  reads the extended gamepad (Xbox, DualSense, MFi) once a frame (`read`), so nothing is set on
//  the controller's elements: WebKit sets its own handlers on them in this process once a page
//  uses the Gamepad API, and each would undo the other's. What the input does is
//  `GamepadDriver`'s, in BrowserCore. The Siri Remote is a micro gamepad and is left alone.
//
//  `-WBTestGamepad <script>` (`GamepadScript`) stands in for a controller in tests: the simulator
//  passes none on, and no controller is paired with the test machines (docs/testing.md).
//

import BrowserCore
import GameController
import UIKit

@MainActor
final class GamepadInput {
    /// Whether a controller is there now (or the test script stands in for one): the browser reads
    /// it each frame only then.
    private(set) static var isConnected = TestMode.gamepadScript != nil

    /// Whether the controller has been used since it connected (`GamepadState.isUsed`; the test
    /// script counts from the launch): the page-world bridge is ready at document start only then
    /// (`PageWorldScripts.videoShim`), so a page finds `getGamepads` WebKit's own until someone
    /// holds the pad. Connected alone is not enough: the tvOS simulator reports a controller
    /// nobody holds, and every page there found the bridge (the gate's PageIsolationTests,
    /// 2026-12-18).
    private(set) static var isInUse = TestMode.gamepadScript != nil

    /// Called when the controller is first used (true) or goes away after it was (false).
    var inUseChanged: ((Bool) -> Void)?

    private var controller: GCController?
    private let script: GamepadScript?
    private var scriptStart: CFTimeInterval?
    private var observations: [NotificationObservation] = []

    init(script: GamepadScript?) {
        self.script = script
        guard script == nil else {
            Self.isConnected = true
            return
        }
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            observations.append(
                NotificationObservation(name) { [weak self] _ in
                    Task { @MainActor in self?.scan() }
                })
        }
        scan()
    }

    /// The test script starts now; before this it reads as a pad at rest.
    func startScript(at now: CFTimeInterval) {
        guard script != nil, scriptStart == nil else { return }
        scriptStart = now
        Diagnostics.log(.input, "Test game controller: script started")
    }

    var isScriptWaiting: Bool { script != nil && scriptStart == nil }

    /// The controller's input now, or a pad at rest without one.
    func read(at now: CFTimeInterval) -> GamepadState {
        if let script {
            guard let start = scriptStart else { return .rest }
            return script.state(at: now - start)
        }
        guard let controller, let pad = controller.extendedGamepad else { return .rest }
        var state = GamepadState(
            vendor: controller.vendorName ?? "", leftX: Double(pad.leftThumbstick.xAxis.value),
            leftY: Double(pad.leftThumbstick.yAxis.value), rightX: Double(pad.rightThumbstick.xAxis.value),
            rightY: Double(pad.rightThumbstick.yAxis.value))
        let buttons: [(GamepadButton, GCControllerButtonInput?)] = [
            (.a, pad.buttonA), (.b, pad.buttonB), (.x, pad.buttonX), (.y, pad.buttonY),
            (.leftShoulder, pad.leftShoulder), (.rightShoulder, pad.rightShoulder),
            (.leftTrigger, pad.leftTrigger), (.rightTrigger, pad.rightTrigger), (.options, pad.buttonOptions),
            (.menu, pad.buttonMenu), (.leftStick, pad.leftThumbstickButton), (.rightStick, pad.rightThumbstickButton),
            (.up, pad.dpad.up), (.down, pad.dpad.down), (.left, pad.dpad.left), (.right, pad.dpad.right),
            (.home, pad.buttonHome),
        ]
        for (button, input) in buttons {
            guard let input else { continue }
            let value = Double(input.value)
            state[button] = value.isFinite ? value : 0
        }
        if !Self.isInUse, state.isUsed { markInUse() }
        return state
    }

    private func markInUse() {
        Self.isInUse = true
        Diagnostics.log(.input, "Game controller in use: pages get it through getGamepads()")
        inUseChanged?(true)
    }

    /// Takes the first extended gamepad, the one most recently used when there are several.
    private func scan() {
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        let next = GCController.current.flatMap { current in pads.first { $0 === current } } ?? pads.first
        guard next !== controller else { return }
        controller = next
        Self.isConnected = next != nil
        if let next {
            Diagnostics.log(
                .input,
                "Game controller connected (\(next.productCategory), \(next.vendorName ?? "no name")); "
                    + "WebKit's own Gamepad API path: \(Self.webKitPath)")
        } else {
            Diagnostics.log(.input, "Game controller gone")
            if Self.isInUse {
                Self.isInUse = false
                inUseChanged?(false)
            }
        }
    }

    /// WebKit gives a controller's input only to the web view whose content view is the key
    /// window's first responder (`UIGamepadProviderIOS.mm`). Logged on connection, so a TV run
    /// shows whether that path could ever work here (docs/engine.md, Gamepad API).
    private static var webKitPath: String {
        FirstResponder.find().map { String(describing: type(of: $0)).contains("WKContentView") } == true
            ? "open (a content view is first responder)" : "closed (no content view is first responder)"
    }
}

/// The first responder, found through the responder chain's own routing: an action sent to nil
/// goes to it first.
@MainActor
private enum FirstResponder {
    private static var found: UIResponder?

    static func find() -> UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.wbNoteFirstResponder(_:)), to: nil, from: nil, for: nil)
        defer { found = nil }
        return found
    }

    fileprivate static func note(_ responder: UIResponder) { found = responder }
}

extension UIResponder {
    @objc fileprivate func wbNoteFirstResponder(_ sender: Any?) {
        FirstResponder.note(self)
    }
}
