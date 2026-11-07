//
//  DoublePress.swift
//  BrowserCore
//
//  Tells a double press of a button from a single one, for Play/Pause on a page: a single press
//  opens the menu, a double press switches the touch surface between Move Pointer and Clicks
//  Only. The single press has to wait until a second one is ruled out, so the window is as
//  short as a quick double press allows; it runs from the first press's release to the second
//  press going down, which is the shortest gap in a double press (the press itself, about 0.1 s,
//  is not counted). A held second press stays a hold: the caller resets on a hold.
//

public struct DoublePress: Sendable {
    /// How long after the first press comes up the second must go down; also what a single press
    /// waits. XCUIRemote's double press left 0.17 to 0.20 s between them (simulator, 2026-11-07),
    /// and 0.2 s missed one in four.
    public static let window: Double = 0.25
    /// The second press must come up within this time of going down to count as a press; longer
    /// is a hold (Play/Pause's hold starts at 0.6 s).
    public static let pressLimit: Double = 0.6

    public enum Tap: Equatable, Sendable {
        /// The first press: run the single action after `window`, unless a second press begins.
        case first
        /// The second press of a double: run the double action now.
        case double
    }

    private enum State: Equatable, Sendable {
        case idle
        case waiting(releasedAt: Double)
        case second(beganAt: Double)
    }

    private var state = State.idle

    public init() {}

    /// A press went down at `time`. Returns true when it is the second press of a double: the
    /// caller drops the first press's pending single action.
    public mutating func pressBegan(at time: Double) -> Bool {
        if case .waiting(let released) = state, time >= released, time - released <= Self.window {
            state = .second(beganAt: time)
            return true
        }
        state = .idle
        return false
    }

    /// A press came up as a tap (not a hold) at `time`.
    public mutating func tapped(at time: Double) -> Tap {
        if case .second(let began) = state, time >= began, time - began <= Self.pressLimit {
            state = .idle
            return .double
        }
        state = .waiting(releasedAt: time)
        return .first
    }

    /// A hold, a screen change or anything else that ends the sequence.
    public mutating func reset() {
        state = .idle
    }
}
