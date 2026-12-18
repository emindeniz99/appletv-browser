//
//  RemoteVisualizer.swift
//  BrowserCore
//
//  Settings > Advanced > Show Remote Presses (C52): for screen recordings and demos, a
//  see-through Siri Remote in the screen's corner lights up each button as it is pressed, so a
//  viewer of the recording sees what was pressed. The app draws it in a window of its own
//  (`RemoteVisualizerWindow`), fed by observers on the app's windows that never recognize, as
//  `PressLog` and Tap to Click are fed: it never takes a press or focus.
//
//  Here: which drawn button a press lights, how long it stays lit, when it counts as held, and
//  where the clickpad's touch dot is. A quick tap lasts a frame or two on screen, too short to
//  see in a recording, so a button stays lit a moment after it comes up (`afterglow`).
//
//  The app sees Select, the clickpad's directions, Back and Play/Pause as presses, and the
//  clickpad's touches. tvOS keeps the TV button, Siri, the power button, volume and mute for
//  itself: those buttons are drawn, so the remote reads as the one in the viewer's hand, but
//  never light (docs/remote-controls.md).
//

import Foundation

/// A button drawn on the visualizer's remote.
public enum RemoteButton: String, CaseIterable, Sendable {
    case up, down, left, right, select, menu, playPause
    /// Drawn only: tvOS does not hand these presses to apps.
    case tv, volumeUp, volumeDown, mute, siri, power

    /// The button a `UIPress.PressType` raw value lights (UIKit's values, stable since tvOS 9,
    /// as `RemotePressLog` names them), or nil for one the Siri Remote does not have (the page
    /// buttons and colour buttons of other remotes).
    public static func lit(byPressType raw: Int) -> RemoteButton? {
        switch raw {
        case 0: .up
        case 1: .down
        case 2: .left
        case 3: .right
        case 4: .select
        case 5: .menu
        case 6: .playPause
        default: nil
        }
    }

    /// Whether a press of it ever reaches the app, so it can light.
    public var canLight: Bool { pressType != nil }

    /// UIKit's raw press type for it, where it has one: the inverse of `lit(byPressType:)`.
    public var pressType: Int? {
        switch self {
        case .up: 0
        case .down: 1
        case .left: 2
        case .right: 3
        case .select: 4
        case .menu: 5
        case .playPause: 6
        case .tv, .volumeUp, .volumeDown, .mute, .siri, .power: nil
        }
    }
}

/// What the visualizer shows: the buttons down or just let go, the one held, the clickpad's touch
/// and the last press. Times are seconds on any clock that only goes forward (the presses'
/// `timestamp`, `CACurrentMediaTime`).
public struct RemoteVisualizer: Equatable, Sendable {
    /// How long a button stays lit after it comes up: a tap of 50 ms would be a frame or two of a
    /// recording; a quarter of a second reads, and two presses a second still read apart.
    public static let afterglow: TimeInterval = 0.25
    /// When a press counts as held: Select's hold in the browser fires at 0.55 s, and the drawing
    /// should change when the hold does.
    public static let holdAfter: TimeInterval = 0.55

    /// How a button is drawn.
    public enum Light: Equatable, Sendable {
        /// Down, or let go less than `afterglow` ago.
        case pressed
        /// Down for `holdAfter` or longer.
        case held
    }

    private struct Down: Equatable, Sendable {
        var id: Int
        var button: RemoteButton
        var since: TimeInterval
    }

    private var down: [Down] = []
    /// Buttons let go, and when.
    private var released: [RemoteButton: TimeInterval] = [:]
    /// The clickpad's touch, where it is: (0, 0) the middle, 1 the edge.
    public var touch: (x: Double, y: Double)? { touchPoint.map { ($0.x, $0.y) } }
    private var touchPoint: Point?
    private struct Point: Equatable, Sendable {
        var x: Double
        var y: Double
    }

    /// The last press, for the accessibility value UI tests read: "select", "down held".
    public private(set) var lastPress = ""

    public init() {}

    /// A press `id` (the press object's identity) of `pressType` went down at `time`. A press type
    /// the remote does not have changes nothing. The same button down again before its release
    /// arrived lost that release: the newer press replaces it.
    public mutating func pressBegan(id: Int, pressType: Int, at time: TimeInterval) {
        guard let button = RemoteButton.lit(byPressType: pressType), !down.contains(where: { $0.id == id }) else {
            return
        }
        down.removeAll { $0.button == button }
        down.append(Down(id: id, button: button, since: time))
        released[button] = nil
        lastPress = button.rawValue
    }

    /// Press `id` came up (or was cancelled) at `time`.
    public mutating func pressEnded(id: Int, at time: TimeInterval) {
        guard let index = down.firstIndex(where: { $0.id == id }) else { return }
        let press = down.remove(at: index)
        released[press.button] = time
        lastPress = press.button.rawValue + (time - press.since >= Self.holdAfter ? " held" : "")
    }

    /// The buttons lit at `time`, and how.
    public func lights(at time: TimeInterval) -> [RemoteButton: Light] {
        var lights: [RemoteButton: Light] = [:]
        for (button, when) in released where time - when < Self.afterglow {
            lights[button] = .pressed
        }
        for press in down {
            lights[press.button] = time - press.since >= Self.holdAfter ? .held : .pressed
        }
        return lights
    }

    /// When the drawing next changes by itself (a hold starts or a glow ends), or nil when only a
    /// new press or touch changes it.
    public func nextChange(after time: TimeInterval) -> TimeInterval? {
        let holds = down.map { $0.since + Self.holdAfter }.filter { $0 > time }
        let glows = released.values.map { $0 + Self.afterglow }.filter { $0 > time }
        return (holds + glows).min()
    }

    // MARK: The clickpad's touch

    /// How far a finger's move, in the touch's own points, moves the dot, in the pad's radius: the
    /// clickpad reports about 1,000 points across its width, so a swipe across moves the dot from
    /// one edge to the other.
    public static let touchScale = 1.0 / 500

    /// A finger landed on the clickpad: the dot starts in the middle. Touches report movement, not
    /// where on the pad the finger is, so the dot shows the finger's path from the middle.
    public mutating func touchBegan() {
        touchPoint = Point(x: 0, y: 0)
    }

    /// The finger moved by `dx`, `dy` points; the dot stays on the pad.
    public mutating func touchMoved(dx: Double, dy: Double) {
        guard var point = touchPoint else { return }
        point.x += dx * Self.touchScale
        point.y += dy * Self.touchScale
        let length = (point.x * point.x + point.y * point.y).squareRoot()
        if length > 1 {
            point.x /= length
            point.y /= length
        }
        touchPoint = point
    }

    public mutating func touchEnded() {
        touchPoint = nil
    }
}
