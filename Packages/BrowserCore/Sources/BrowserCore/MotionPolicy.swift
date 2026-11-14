//
//  MotionPolicy.swift
//  BrowserCore
//
//  What the app's own motion does under Reduce Motion (DESIGN.md, Accessibility): nothing grows,
//  nudges or slides; focus changes to its highlighted look in place, and a change to a list or a
//  grid happens at once. The system's focus effects follow the setting by themselves; this is for
//  the motion the app draws by hand (Tab History's dots, the profile picker's circles, a card that
//  closes).
//

public struct MotionPolicy: Equatable, Sendable {
    public let reduceMotion: Bool

    public init(reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
    }

    /// The scale of a hand-made focus growth: `grown` while focused, 1 otherwise and always under
    /// Reduce Motion.
    public func focusScale(_ grown: Double, isFocused: Bool) -> Double {
        isFocused && !reduceMotion ? grown : 1
    }

    /// A nudge against an edge that cannot be passed, points: none under Reduce Motion.
    public func nudge(_ distance: Double) -> Double {
        reduceMotion ? 0 : distance
    }

    /// Whether items that move because another came or went (a closed tab's neighbours, a camera
    /// that follows focus) slide to their places. Under Reduce Motion they are put there at once.
    public var slides: Bool { !reduceMotion }
}
