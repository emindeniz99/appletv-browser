//
//  TapToClickInput.swift
//  Browser
//
//  Settings > Siri Remote > Tap to Click on every screen (owner, 2026-11-15): a light tap on the
//  clickpad does what a Select press does, on the page and on the system's focus-engine screens
//  (the toolbar, the sidebar, menus, alerts, panels, the PIN pad). Two recognizers on the app's
//  window feed one `TapToClick` rule: one takes the clickpad's touches and no presses, the other
//  every remote press and no touches. Neither ever recognizes, prevents or is prevented, so no
//  view or other recognizer loses a touch or a press (the same pattern as `PressLog`).
//
//  When a touch lifts as a tap, `TapToClick.action(on:)` says what it does on the screen found
//  then. On the page it is the browser's own Select (a click at the pointer, or the highlighted
//  element). Elsewhere the focused control is activated as the phone remote's Select activates it
//  (`PhoneScreen.select`): `accessibilityActivate`, which is how SwiftUI's buttons, toggles and
//  rows answer (the focus engine's items are not responders, so a made-up press reaches nothing),
//  a `UIControl`'s primary action, or a system alert's action (`SystemAlertPress`). SwiftUI makes
//  those accessibility elements only while the accessibility runtime runs, so it starts at launch
//  when Tap to Click is on (`AgentInspector.startAccessibilityAtLaunch`) and when it is turned on.
//
//  The simulator sends no clickpad touches, so agent access's `key tap` feeds one tap through the
//  same rule and the same dispatch (`testTap`), for UI tests.
//

import AVKit
import BrowserCore
import UIKit

@MainActor
enum TapToClickInput {
    private static var rule = TapToClick()
    private static var isStarted = false

    /// Starts the two observers on the app's window, once per launch.
    static func start(in window: UIWindow) {
        guard !isStarted else { return }
        isStarted = true
        window.addGestureRecognizer(TouchObserver())
        window.addGestureRecognizer(PressObserver())
    }

    /// The setting that applies now: the open profile's. Before any profile is open (the picker
    /// at launch), the profile whose PIN pad is on screen, else the default profile.
    static var isOn: Bool {
        if !ProfileContext.isActivated, let pad = PinPadModel.active {
            return ProfileContext.detached(pad.profileID).settings.tapToClick
        }
        return BrowserSettings.shared.tapToClick
    }

    /// Whether any profile has Tap to Click on. Read before the first view, when the profile that
    /// opens is not known yet: SwiftUI's controls answer `accessibilityActivate` only in hosting
    /// views made after the accessibility runtime started (`AgentInspector`).
    static var isOnInAnyProfile: Bool {
        Profiles.shared.list.profiles.contains {
            BrowserSettings.tapToClick(in: ProfileStorage(id: $0.id).defaults)
        }
    }

    // MARK: Feeding the rule

    fileprivate static func touchBegan(at time: Double) { rule.touchBegan(at: time) }
    fileprivate static func touchMoved(dx: Double, dy: Double) { rule.touchMoved(dx: dx, dy: dy) }
    fileprivate static func touchCancelled(at time: Double) { rule.touchCancelled(at: time) }
    fileprivate static func pressBegan(at time: Double) { rule.pressBegan(at: time) }
    fileprivate static func pressEnded(at time: Double) { rule.pressEnded(at: time) }

    fileprivate static func touchEnded(at time: Double) {
        let verdict = rule.touchEnded(at: time)
        PressLog.note("Touch lifted: \(verdict)")
        guard verdict == .tap, isOn else { return }
        _ = tap()
    }

    /// Agent access's `key tap`: one tap of 0.08 s, now, through the same rule and dispatch as the
    /// clickpad's, so the timing rule holds for it too. Nil when it did something, else why not.
    static func testTap() -> String? {
        let now = CACurrentMediaTime()
        rule.touchBegan(at: now)
        let verdict = rule.touchEnded(at: now + 0.08)
        guard verdict == .tap else { return "not a tap (\(verdict)): too soon after a press or a touch?" }
        guard isOn else { return "Tap to Click is off" }
        return tap()
    }

    // MARK: Acting

    /// Does what a tap does on the screen now. Nil when it did something, else why not.
    private static func tap() -> String? {
        // Turned on in this launch (Settings, the phone, a restored backup): screens made from now
        // on take taps; hosting views made before it may not (`AgentInspector.startAccessibility`).
        AgentInspector.startAccessibility()
        let browser = SceneDelegate.window?.rootViewController as? BrowserViewController
        let screen = screen(browser)
        let action = TapToClick.action(on: screen)
        PressLog.note("Tap to Click on \(screen): \(action)")
        switch action {
        case .pageSelect:
            browser?.handleSelectTap()
            return nil
        case .activateFocused:
            return PhoneScreen.select(in: browser)
        case .nothing:
            return "nothing to do on this screen (\(screen))"
        }
    }

    /// What is on screen, for `TapToClick.action(on:)`.
    private static func screen(_ browser: BrowserViewController?) -> TapToClick.Screen {
        guard let window = SceneDelegate.window else { return .focused }
        var top = window.rootViewController
        while let next = top?.presentedViewController { top = next }
        if top is AVPlayerViewController { return .nativePlayer }
        if let pad = PinPadModel.active, !pad.isFinished, pad.lock.kind == .pattern { return .patternPad }
        if let top, showsKeyboard(top) { return .keyboard }
        if let page = browser?.tapScreen { return page }
        return .focused
    }

    /// The search screen, a page field's text prompt, or the system keyboard over anything: a tap
    /// there would type a key or choose a result.
    private static func showsKeyboard(_ controller: UIViewController) -> Bool {
        if controller is UISearchContainerViewController || controller is UISearchController
            || controller is PageEntryViewController
        {
            return true
        }
        if String(describing: type(of: controller)).contains("Keyboard") { return true }
        return controller.children.contains(where: showsKeyboard)
    }
}

/// The clickpad's touches, anywhere in the window; no presses. It never recognizes, so it cancels
/// and delays nothing, and no other recognizer can end it early (`canBePrevented`).
private final class TouchObserver: UIGestureRecognizer {
    private var last: CGPoint?

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        allowedPressTypes = []
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        last = touch.location(in: view)
        TapToClickInput.touchBegan(at: touch.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let last else { return }
        let point = touch.location(in: view)
        self.last = point
        TapToClickInput.touchMoved(dx: Double(point.x - last.x), dy: Double(point.y - last.y))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        last = nil
        TapToClickInput.touchEnded(at: touches.first?.timestamp ?? CACurrentMediaTime())
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        last = nil
        TapToClickInput.touchCancelled(at: touches.first?.timestamp ?? CACurrentMediaTime())
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

/// Every remote press in the window, for the rule's "no press during the touch" and quiet time;
/// no touches. Never recognizes, like `TouchObserver`.
private final class PressObserver: UIGestureRecognizer {
    private var down = 0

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
            down += 1
            TapToClickInput.pressBegan(at: press.timestamp)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) { finish(presses) }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { finish(presses) }

    private func finish(_ presses: Set<UIPress>) {
        for press in presses {
            down = max(0, down - 1)
            TapToClickInput.pressEnded(at: press.timestamp)
        }
        // Back to `.possible` for the next press once none is down.
        if down == 0 { state = .failed }
    }

    override func reset() {
        super.reset()
        down = 0
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
