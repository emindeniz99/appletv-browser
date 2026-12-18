//
//  PointerIdle.swift
//  BrowserCore
//
//  Settings > Siri Remote > Hide Pointer When Idle (C3, docs/remote-controls.md, Pointer
//  auto-hide). The pointer fades once nothing has moved it for `delay` seconds, so no arrow sits
//  over an in-page video or a page being read. A move brings it back. The first Select after it
//  faded only brings it back and clicks nothing: the viewer cannot see where that click would
//  land. TV Bro and tvOSofaBrowse do the same, with 5 s and a press that only reveals
//  (docs/research/2026-11-08-comparison.md).
//
//  It fades only where the pointer is the way to use the page: Pointer and Click Only. Never in
//  Drag mode, where the pointer holds what it grabbed, nor while something covers the page. Times
//  are the caller's clock (`CACurrentMediaTime` in the app), so tests feed them in.
//

public struct PointerIdle: Equatable, Sendable {
    /// Seconds without a move before the pointer fades.
    public static let delay: Double = 5

    /// The seconds this one waits: `delay`, or a test's shorter wait (`-WBPointerIdleSeconds`).
    public let wait: Double
    /// True while the pointer is faded.
    public private(set) var isHidden = false
    private var lastActivity: Double

    public init(now: Double, wait: Double = PointerIdle.delay) {
        self.wait = wait
        lastActivity = now
    }

    /// The pointer moved (the thumb, the arrows, the phone, a snap) or the page scrolled under it:
    /// it shows and the wait starts again. True when it was faded, so the caller fades it in.
    @discardableResult
    public mutating func moved(at now: Double) -> Bool {
        lastActivity = now
        let wasHidden = isHidden
        isHidden = false
        return wasHidden
    }

    /// A Select on the page (a press, a hold, Tap to Click, the phone's Select). True when the
    /// pointer was faded: the press only brings it back, and the caller clicks nothing.
    public mutating func select(at now: Double) -> Bool {
        moved(at: now)
    }

    /// Called on every frame. `canHide` is false where the pointer must stay (the setting off,
    /// smart focus, Drag mode, a screen or the toolbar over the page): it shows again and the wait
    /// starts over, so coming back from a screen never finds it already faded. True when it
    /// fades now.
    public mutating func tick(at now: Double, canHide: Bool) -> Bool {
        guard canHide else {
            moved(at: now)
            return false
        }
        guard !isHidden, now - lastActivity >= wait else { return false }
        isHidden = true
        return true
    }
}
