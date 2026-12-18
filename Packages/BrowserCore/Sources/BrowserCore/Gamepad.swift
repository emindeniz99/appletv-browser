//
//  Gamepad.swift
//  BrowserCore
//
//  A paired game controller on a page (C2, docs/remote-controls.md, Game controllers). tvOS turns
//  a controller's A, B and d-pad into the Siri Remote's Select, Back and arrow presses, and its X
//  or Y into Play/Pause, so on every screen they already do what the remote's buttons do. The
//  browser reads the rest from GameController on the page only: the left stick moves the pointer,
//  the right stick scrolls what is under it, and X, Y, the bumpers and the triggers open a tab,
//  History, the tab beside and zoom (`GamepadDriver`). tvOS also makes arrow presses of the left
//  stick and Play/Pause of X or Y; those copies are dropped (`GamepadPresses`), as
//  shishiv30/tvOSBrowser found on a TV (docs/SOURCES.md).
//
//  A page game that reads the pad (C46) gets it instead: while the page polls
//  `navigator.getGamepads()` (`GamepadOwner`), the browser leaves the pad alone and drops the
//  presses tvOS makes of it, so B does not leave the game. The page sees the pad through the
//  standard-mapping bridge (`PageFunctions.gamepadBridge`), since WebKit gives this app's pages
//  none (docs/engine.md, Gamepad API).
//
//  Everything here takes the state and the times from the caller, so tests drive it with
//  made-up input (`GamepadScript`).
//

import CoreGraphics
import Foundation

/// A controller's buttons in the W3C standard mapping's order (`rawValue` is the index a page
/// reads): https://w3c.github.io/gamepad/#remapping.
public enum GamepadButton: Int, CaseIterable, Sendable {
    case a, b, x, y, leftShoulder, rightShoulder, leftTrigger, rightTrigger, options, menu, leftStick, rightStick
    case up, down, left, right, home

    /// The names `GamepadScript` takes.
    public var scriptName: String {
        switch self {
        case .a: "a"
        case .b: "b"
        case .x: "x"
        case .y: "y"
        case .leftShoulder: "lb"
        case .rightShoulder: "rb"
        case .leftTrigger: "lt"
        case .rightTrigger: "rt"
        case .options: "options"
        case .menu: "menu"
        case .leftStick: "ls"
        case .rightStick: "rs"
        case .up: "up"
        case .down: "down"
        case .left: "left"
        case .right: "right"
        case .home: "home"
        }
    }
}

/// One reading of an extended gamepad. Stick axes are GameController's: -1 to 1, up positive.
public struct GamepadState: Equatable, Sendable {
    /// The controller's vendor name, for the page's `id` as WebKit writes it.
    public var vendor: String
    /// Each button's value, 0 to 1, by `GamepadButton.rawValue`.
    public var values: [Double]
    public var leftX: Double
    public var leftY: Double
    public var rightX: Double
    public var rightY: Double

    public init(
        vendor: String = "", values: [Double] = [], leftX: Double = 0, leftY: Double = 0, rightX: Double = 0,
        rightY: Double = 0
    ) {
        self.vendor = vendor
        var all = Array(values.prefix(GamepadButton.allCases.count))
        all += Array(repeating: 0, count: GamepadButton.allCases.count - all.count)
        self.values = all
        self.leftX = leftX
        self.leftY = leftY
        self.rightX = rightX
        self.rightY = rightY
    }

    /// No button down, both sticks centred.
    public static let rest = GamepadState()

    public subscript(button: GamepadButton) -> Double {
        get { values[button.rawValue] }
        set { values[button.rawValue] = newValue }
    }

    /// A button counts as down from half its travel, as the standard mapping's `pressed` does for
    /// an analogue trigger.
    public func isPressed(_ button: GamepadButton) -> Bool { self[button] >= 0.5 }

    /// Someone is using the pad: a button down or a stick out of its dead zone. A controller that
    /// is only connected says nothing: the tvOS simulator reports an MFi extended gamepad that
    /// nobody holds (2026-12-18), and a paired pad can sit idle beside a TV for days.
    public var isUsed: Bool {
        GamepadButton.allCases.contains(where: isPressed)
            || GamepadStick.isPushed(x: leftX, y: leftY) || GamepadStick.isPushed(x: rightX, y: rightY)
    }

    /// The state as the page-world bridge reads it (`PageFunctions.gamepadBridge`): `id` as
    /// WebKit names a GameController pad ("<vendor> Extended Gamepad"), `b` the 17 button values,
    /// `a` the four axes with down and right positive, as the standard mapping has them. Values
    /// are rounded to 1/1000, so a stick resting on the same spot sends the same text.
    public var pageJSON: String {
        func number(_ value: Double) -> String {
            let rounded = (max(-1, min(1, value.isFinite ? value : 0)) * 1000).rounded() / 1000
            return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        }
        let id = JavaScript.stringLiteral(vendor.isEmpty ? "Extended Gamepad" : vendor + " Extended Gamepad")
        let buttons = values.map(number).joined(separator: ",")
        let axes = [leftX, -leftY, rightX, -rightY].map(number).joined(separator: ",")
        return "{\"c\":1,\"id\":\(id),\"b\":[\(buttons)],\"a\":[\(axes)]}"
    }

    /// What the bridge is told when the pad goes away.
    public static let disconnectedJSON = "{\"c\":0}"
}

/// A stick's round dead zone and squared response (C2): inside `deadZone` of the centre nothing
/// moves, which absorbs a worn stick's drift; past it the push is scaled to 0...1 and squared, so
/// a small push is fine control and a full one crosses the screen. Measured from the centre, not
/// per axis, so a diagonal is as easy as a straight line.
public enum GamepadStick {
    public static let deadZone: Double = 0.2

    /// The response to a stick at (`x`, `y`) in GameController's axes, turned to the screen's
    /// (down positive): zero inside the dead zone, otherwise length `n²` along the push, `n` being
    /// how far past the dead zone it is, 0 to 1.
    public static func response(x: Double, y: Double) -> CGVector {
        let length = hypot(x, y)
        guard length.isFinite, length > deadZone else { return .zero }
        let past = min(1, (length - deadZone) / (1 - deadZone))
        let scale = past * past / length
        return CGVector(dx: x * scale, dy: -y * scale)
    }

    /// Whether the stick is pushed past the dead zone.
    public static func isPushed(x: Double, y: Double) -> Bool { response(x: x, y: y) != .zero }
}

/// What the controller does on a page, frame by frame (C2).
public struct GamepadDriver: Sendable {
    /// What a button of the browser's own does.
    public enum Action: Equatable, Sendable {
        case newTab, history, previousTab, nextTab, zoomOut, zoomIn
    }

    /// The browser's buttons on a page. A, B, the d-pad and Menu are tvOS's (`GamepadDriver`'s
    /// file comment); Options and the sticks' clicks are left free.
    public static let actions: [GamepadButton: Action] = [
        .x: .newTab, .y: .history, .leftShoulder: .previousTab, .rightShoulder: .nextTab,
        .leftTrigger: .zoomOut, .rightTrigger: .zoomIn,
    ]

    /// Points a second at full tilt with Pointer Speed Normal: the width of a 1080p screen in
    /// about 1.3 s.
    public static let pointerSpeed: Double = 1_500
    /// Points a second the right stick scrolls at full tilt with Scroll Speed 1.
    public static let scrollSpeed: Double = 2_400
    /// How far the left stick must lean to count as an arrow in Keyboard mode, and below which it
    /// lets go (the gap keeps a stick on the line from sending a stream of presses).
    public static let stepPush: Double = 0.5
    public static let stepRelease: Double = 0.3

    /// What one frame of input does.
    public struct Output: Equatable, Sendable {
        /// Pointer move in points.
        public var pointer: CGVector = .zero
        /// Scroll in points, down and right positive.
        public var scroll: CGVector = .zero
        /// Arrow keys to send, in Keyboard mode.
        public var keys: [LinkDirection] = []
        /// Buttons of the browser's own that went down this frame.
        public var actions: [Action] = []

        public init() {}
    }

    /// Where the left stick goes: the pointer, or arrow keys (Keyboard mode, C7, where the page
    /// has no pointer and wants keys).
    public enum Stick: Sendable {
        case pointer, keys
    }

    private var previous = GamepadState.rest
    private var heldStep: LinkDirection?
    private var nextStep: Double = 0

    public init() {}

    /// Forgets what was down, so the next frame finds every held button new: after the page had
    /// the pad, or a screen covered the page, a button still held does not fire on its return.
    /// `held` is the state now.
    public mutating func reset(held: GamepadState) {
        previous = held
        heldStep = nil
    }

    /// One frame: the input `state` at time `now`, `dt` seconds after the last. `pointerScale` is
    /// Pointer Speed against Normal, `scrollScale` Scroll Speed.
    public mutating func step(
        _ state: GamepadState, now: Double, dt: Double, stick: Stick, pointerScale: Double, scrollScale: Double
    ) -> Output {
        var out = Output()
        let dt = max(0, min(dt, 0.1))
        switch stick {
        case .pointer:
            heldStep = nil
            let push = GamepadStick.response(x: state.leftX, y: state.leftY)
            let speed = Self.pointerSpeed * pointerScale * dt
            out.pointer = CGVector(dx: push.dx * speed, dy: push.dy * speed)
        case .keys:
            if let key = keyStep(state, now: now) { out.keys = [key] }
        }
        let scroll = GamepadStick.response(x: state.rightX, y: state.rightY)
        let scrollSpeed = Self.scrollSpeed * scrollScale * dt
        out.scroll = CGVector(dx: scroll.dx * scrollSpeed, dy: scroll.dy * scrollSpeed)
        for button in GamepadButton.allCases where state.isPressed(button) && !previous.isPressed(button) {
            if let action = Self.actions[button] { out.actions.append(action) }
        }
        previous = state
        return out
    }

    /// Keyboard mode: the left stick leaned past `stepPush` is that arrow once, then again after
    /// `KeyRepeat.delay` and every `KeyRepeat.interval`, as a held arrow on the remote.
    private mutating func keyStep(_ state: GamepadState, now: Double) -> LinkDirection? {
        let x = state.leftX
        let y = state.leftY
        let lean = max(abs(x), abs(y))
        guard lean >= (heldStep == nil ? Self.stepPush : Self.stepRelease) else {
            heldStep = nil
            return nil
        }
        let direction: LinkDirection = abs(x) > abs(y) ? (x > 0 ? .right : .left) : (y > 0 ? .up : .down)
        if direction != heldStep {
            heldStep = direction
            nextStep = now + KeyRepeat.delay
            return direction
        }
        guard now >= nextStep else { return nil }
        nextStep = max(nextStep + KeyRepeat.interval, now)
        return direction
    }
}

/// The presses tvOS makes of a controller's input, and which of them the browser drops (C2, C46).
/// tvOS turns A into Select, B into Back, the d-pad and the left stick into arrows, and X or Y
/// into Play/Pause. The browser takes the left stick, X and Y itself, so their copies go; while a
/// page owns the pad, every copy goes, so B does not leave a game. A press counts as the pad's
/// when the button behind it was down within `window` seconds; the remote's own presses never
/// match, since nothing on the pad moved.
public struct GamepadPresses: Sendable {
    public enum Press: Equatable, Sendable {
        case select, back, arrow, playPause
    }

    /// How long after the pad's button a press still counts as its copy.
    public static let window: Double = 0.3
    /// Play/Pause is a tap the remote's gesture sees on release, later than the button went down.
    public static let playPauseWindow: Double = 0.6

    private var lastA = -Double.infinity
    private var lastB = -Double.infinity
    private var lastXY = -Double.infinity
    private var lastPad = -Double.infinity
    private var lastStick = -Double.infinity

    public init() {}

    /// Notes what is down at `now`.
    public mutating func note(_ state: GamepadState, at now: Double) {
        if state.isPressed(.a) { lastA = now }
        if state.isPressed(.b) { lastB = now }
        if state.isPressed(.x) || state.isPressed(.y) { lastXY = now }
        if state.isPressed(.up) || state.isPressed(.down) || state.isPressed(.left) || state.isPressed(.right) {
            lastPad = now
        }
        if GamepadStick.isPushed(x: state.leftX, y: state.leftY) { lastStick = now }
    }

    /// Whether `press`, arriving at `now`, is tvOS's copy of the pad's input that the browser
    /// drops. `pageOwnsPad` is `GamepadOwner.pageOwns`.
    public func drops(_ press: Press, pageOwnsPad: Bool, at now: Double) -> Bool {
        func recent(_ time: Double, _ window: Double = Self.window) -> Bool { now - time <= window }
        switch press {
        case .playPause:
            return recent(lastXY, Self.playPauseWindow)
        case .arrow:
            // The d-pad's arrows are the remote's arrows on the browser's pages.
            if pageOwnsPad { return recent(lastStick) || recent(lastPad) }
            return recent(lastStick) && !recent(lastPad)
        case .select:
            return pageOwnsPad && recent(lastA)
        case .back:
            return pageOwnsPad && recent(lastB)
        }
    }
}

/// Whether the page on screen owns the pad (C46): it is polling `navigator.getGamepads()`, as a
/// game does each frame. The page-world bridge tells each read, at most every 0.2 s
/// (`PageFunctions.gamepadBridge`); two within `window` seconds is polling. One read is not: a
/// script that looks once (to detect the feature, or to fingerprint) must not freeze the
/// pointer.
public struct GamepadOwner: Equatable, Sendable {
    public static let window: Double = 1

    private var last: Double?
    private var beforeLast: Double?

    public init() {}

    public mutating func read(at now: Double) {
        beforeLast = last
        last = now
    }

    /// The page went away (another page, another tab): its reads end with it.
    public mutating func reset() {
        last = nil
        beforeLast = nil
    }

    public func pageOwns(at now: Double) -> Bool {
        guard let last, let beforeLast else { return false }
        return now - last <= Self.window && last - beforeLast <= Self.window
    }
}

/// Made-up controller input for tests (`-WBTestGamepad`, docs/testing.md): steps
/// `"<seconds> <name>=<value> …"` separated by `;`, each holding from its time until a later step
/// changes it. Names: `lx`, `ly`, `rx`, `ry` (GameController's axes, up positive) and the buttons'
/// `GamepadButton.scriptName`. For example `"0.5 lx=1; 1.5 lx=0; 2 a=1; 2.2 a=0"`.
public struct GamepadScript: Equatable, Sendable {
    public struct Step: Equatable, Sendable {
        public var time: Double
        public var changes: [String: Double]
    }

    public let steps: [Step]

    /// Nil when any part does not parse, so a mistyped test fails at once rather than pressing
    /// nothing.
    public init?(_ text: String) {
        var steps: [Step] = []
        let names = Set(["lx", "ly", "rx", "ry"] + GamepadButton.allCases.map(\.scriptName))
        for part in text.split(separator: ";") {
            let words = part.split(separator: " ")
            guard let first = words.first, let time = Double(first), time >= 0 else { return nil }
            var changes: [String: Double] = [:]
            for word in words.dropFirst() {
                let pair = word.split(separator: "=", maxSplits: 1)
                guard pair.count == 2, names.contains(String(pair[0])), let value = Double(pair[1]) else { return nil }
                changes[String(pair[0])] = value
            }
            steps.append(Step(time: time, changes: changes))
        }
        guard !steps.isEmpty else { return nil }
        self.steps = steps.sorted { $0.time < $1.time }
    }

    /// The input `elapsed` seconds after the script started.
    public func state(at elapsed: Double, vendor: String = "Test") -> GamepadState {
        var state = GamepadState(vendor: vendor)
        for step in steps where step.time <= elapsed {
            for (name, value) in step.changes {
                switch name {
                case "lx": state.leftX = value
                case "ly": state.leftY = value
                case "rx": state.rightX = value
                case "ry": state.rightY = value
                default:
                    if let button = GamepadButton.allCases.first(where: { $0.scriptName == name }) {
                        state[button] = value
                    }
                }
            }
        }
        return state
    }

    /// When the last step happens.
    public var duration: Double { steps.last?.time ?? 0 }
}
