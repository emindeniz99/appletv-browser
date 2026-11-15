//
//  TimedPressTap.swift
//  Browser
//
//  A press tap that also measures its press, from the press's own timestamps. Play/Pause's tap
//  waits for the hold to fail, and the hold decides from a main-thread timer that a busy launch
//  can make late; the tap's action then asks how long the press really lasted
//  (`PlayPauseHold.isHold`, docs/bugs/2026-11-15-held-play-pause-read-as-tap.md).
//

import UIKit

final class TimedPressTap: UITapGestureRecognizer {
    /// How long the last press lasted, in seconds, from its start to its end; nil when this
    /// recognizer did not see it start.
    private(set) var pressDuration: TimeInterval?
    private var pressBegan: TimeInterval?

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        if pressBegan == nil, let press = presses.first {
            pressBegan = press.timestamp
            pressDuration = nil
        }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        // Measured before super, which recognizes the tap and so sends its action.
        if let began = pressBegan, let press = presses.first {
            pressDuration = press.timestamp - began
        }
        super.pressesEnded(presses, with: event)
    }

    override func reset() {
        // `pressDuration` stays for the action, which UIKit sends before the reset.
        pressBegan = nil
        super.reset()
    }
}
