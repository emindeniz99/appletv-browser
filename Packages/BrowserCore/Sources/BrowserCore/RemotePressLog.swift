//
//  RemotePressLog.swift
//  BrowserCore
//
//  The diagnostics lines `-WBLogPresses YES` writes for remote presses (docs/testing.md,
//  "Launch flags"). They answer one question on the Apple TV: does the app get a press at all?
//  While page media plays, tvOS can hand Play/Pause to the Now Playing player instead of the
//  app (docs/bugs, the held Play/Pause bug), and only a line for each phase the app saw tells
//  the two apart. A line names the button, the phase and how long it was held; nothing of the
//  page, so a private tab's presses log the same as a normal tab's.
//

import Foundation

public enum RemotePressLog {
    /// A press's phase as UIKit reports it.
    public enum Phase: String, Sendable {
        case began, ended, cancelled
    }

    /// The name of a `UIPress.PressType` raw value (UIKit's values, stable since tvOS 9), or
    /// `type <n>` for one this list does not know.
    public static func name(ofPressType raw: Int) -> String {
        switch raw {
        case 0: "up"
        case 1: "down"
        case 2: "left"
        case 3: "right"
        case 4: "select"
        case 5: "menu"
        case 6: "playPause"
        case 30: "pageUp"
        case 31: "pageDown"
        case 32: "tvRemoteOneTwoThree"
        case 33: "tvRemoteFourColors"
        default: "type \(raw)"
        }
    }

    /// A `UIGestureRecognizer.State` raw value as a word (`began` is when a hold fires).
    public static func gestureStateName(_ raw: Int) -> String {
        switch raw {
        case 0: "possible"
        case 1: "began"
        case 2: "changed"
        case 3: "ended"
        case 4: "cancelled"
        case 5: "failed"
        default: "state \(raw)"
        }
    }

    /// `Press playPause ended after 1.24 s (window)`. `heldFor` is the time since the press
    /// began, for an end or a cancel; `source` says which observer saw it.
    public static func line(pressType raw: Int, phase: Phase, heldFor: TimeInterval?, source: String) -> String {
        var text = "Press \(name(ofPressType: raw)) \(phase.rawValue)"
        if let heldFor, phase != .began {
            text += " after " + String(format: "%.2f", max(0, heldFor)) + " s"
        }
        return text + " (\(source))"
    }
}
