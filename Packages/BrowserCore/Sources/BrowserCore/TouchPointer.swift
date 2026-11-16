//
//  TouchPointer.swift
//  BrowserCore
//
//  How a swipe on the Siri Remote's touch surface moves the pointer. The owner found the old
//  curve (gain 1 to 2.6 with speed) too sensitive: small corrections overshot a link. Slow
//  swipes now get a precision zone (after Eugene's BrowserCursorSpeedScale, which scales small
//  steps by 0.2 to 0.5), fast flicks a softer boost, and the first few points after the thumb
//  lands are ignored, so pressing the clickpad does not nudge the pointer off its target.
//

import CoreGraphics

public struct TouchPointer: Sendable {
    /// Below this speed (touch points per second) the pointer moves at `precisionGain`.
    public static let precisionSpeed: Double = 200
    /// The speed at which the gain reaches 1.
    public static let normalSpeed: Double = 900
    /// The speed at which the fast-flick boost is complete.
    public static let fastSpeed: Double = 3_900
    public static let precisionGain: Double = 0.35
    public static let maxGain: Double = 1.7
    /// How far the thumb must travel after it lands before the pointer moves, in touch points.
    public static let deadZone: Double = 8

    private var travelled: Double = 0
    private var isLive = false
    private var smoothedSpeed: Double = 0

    public init() {}

    /// The gain for a swipe at `speed` touch points per second: `precisionGain` when slow,
    /// rising to 1 at `normalSpeed`, then to `maxGain` at `fastSpeed`, linear between and
    /// never falling as speed grows.
    public static func gain(speed: Double) -> Double {
        guard speed.isFinite, speed > precisionSpeed else { return precisionGain }
        if speed < normalSpeed {
            return precisionGain + (1 - precisionGain) * (speed - precisionSpeed) / (normalSpeed - precisionSpeed)
        }
        let boost = min(1, (speed - normalSpeed) / (fastSpeed - normalSpeed))
        return 1 + (maxGain - 1) * boost
    }

    /// The thumb landed: the dead zone starts again.
    public mutating func begin() {
        travelled = 0
        isLive = false
        smoothedSpeed = 0
    }

    /// The pointer's move for one touch step of (`dx`, `dy`) touch points over `dt` seconds,
    /// with `multiplier` the Pointer Speed setting. Zero until the thumb has left the dead zone;
    /// the dead zone's own travel is dropped. The speed is smoothed over a few steps, so one
    /// uneven event does not jolt the gain.
    public mutating func move(dx: Double, dy: Double, dt: Double, multiplier: Double) -> CGVector {
        let length = hypot(dx, dy)
        if !isLive {
            travelled += length
            guard travelled > Self.deadZone else { return .zero }
            isLive = true
            return .zero
        }
        let instant = length / max(dt, 1.0 / 240)
        smoothedSpeed = smoothedSpeed == 0 ? instant : smoothedSpeed * 0.5 + instant * 0.5
        let factor = Self.gain(speed: smoothedSpeed) * multiplier
        return CGVector(dx: dx * factor, dy: dy * factor)
    }
}
