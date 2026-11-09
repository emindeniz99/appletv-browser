//
//  ModeCycle.swift
//  BrowserCore
//
//  What a held Select on a page switches to. The owner wanted one quick gesture across the ways
//  the touch surface can act, instead of Settings for most of them: the pointer moves with the
//  thumb, then the arrows and swipes jump between links (link mode, 2026-11-09), then the surface
//  only clicks, then it scrolls the page, then back to the pointer. Link mode sits right after the
//  pointer because it is the other everyday way to browse: one hold reaches it from the default,
//  and one more leaves it for the arrow-driven pointer.
//

public enum ModeCycle: Equatable, Sendable {
    /// The pointer shows, and a swipe moves it (Touch Surface: Move Pointer).
    case pointer
    /// No pointer: arrows and swipes move a ring between links (Touch Surface: Links).
    case links
    /// The pointer shows, a swipe leaves it, a click still clicks (Touch Surface: Clicks Only).
    case clicksOnly
    /// Scroll mode: no pointer, a swipe scrolls the page.
    case scroll

    /// Where the page is now: Scroll mode, else what Touch Surface says (`surface`). Drag mode
    /// counts as its touch surface.
    public static func current(isScrolling: Bool, surface: ModeCycle) -> ModeCycle {
        isScrolling ? .scroll : surface
    }

    public var next: ModeCycle {
        switch self {
        case .pointer: .links
        case .links: .clicksOnly
        case .clicksOnly: .scroll
        case .scroll: .pointer
        }
    }

    /// The next step while VoiceOver runs: the pointer means nothing to someone who cannot see
    /// it, so the cycle is link mode and Scroll mode only.
    public func next(voiceOver: Bool) -> ModeCycle {
        guard voiceOver else { return next }
        return self == .scroll ? .links : .scroll
    }
}
