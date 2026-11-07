//
//  PointerKeys.swift
//  BrowserCore
//
//  The pointer driven by arrow buttons: the Siri Remote's clickpad edges and a keyboard's arrow
//  keys. After TV Bro (truefedex/tv-bro, CursorDrawerDelegate.kt), where a held D-pad starts
//  slow and speeds up to a cap, and a tap moves a small step.
//

import CoreGraphics

public enum PointerKeys {
    /// The step a press moves at once, so a tap nudges the pointer onto a nearby link.
    public static let tapStep: Double = 18
    /// How long a press must last before the pointer starts gliding. A tap ends sooner.
    public static let holdDelay: Double = 0.18
    /// The glide's speed when it starts, in points per second.
    public static let startSpeed: Double = 320
    /// How fast the glide speeds up, in points per second per second.
    public static let acceleration: Double = 1_500
    /// The glide's top speed, in points per second. About a 1920-point screen in 1.3 s.
    public static let maxSpeed: Double = 1_500

    /// How far the pointer has moved, in points, `held` seconds after the press began. A tap
    /// moves `tapStep`; held past `holdDelay`, the pointer glides from `startSpeed`, gaining
    /// `acceleration`, up to `maxSpeed`. `scale` multiplies every distance and speed (Cursor
    /// Speed, with Normal as 1). The app moves the pointer each frame by the difference between
    /// two calls, so the motion does not depend on the frame rate.
    public static func distance(heldFor held: Double, scale: Double = 1) -> Double {
        let scale = scale.isFinite && scale > 0 ? scale : 1
        guard held.isFinite, held > holdDelay else { return tapStep * scale }
        let glide = held - holdDelay
        let rampTime = (maxSpeed - startSpeed) / acceleration
        let ramp = min(glide, rampTime)
        var travelled = startSpeed * ramp + 0.5 * acceleration * ramp * ramp
        if glide > rampTime { travelled += maxSpeed * (glide - rampTime) }
        return (tapStep + travelled) * scale
    }

    /// The direction of the arrows held together, as a unit vector (a diagonal is no faster than
    /// a straight line). Opposite arrows cancel out.
    public static func direction(up: Bool, down: Bool, left: Bool, right: Bool) -> CGVector {
        let dx: CGFloat = (right ? 1 : 0) - (left ? 1 : 0)
        let dy: CGFloat = (down ? 1 : 0) - (up ? 1 : 0)
        let length = hypot(dx, dy)
        guard length > 0 else { return .zero }
        return CGVector(dx: dx / length, dy: dy / length)
    }
}
