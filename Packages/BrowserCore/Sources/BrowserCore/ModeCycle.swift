//
//  ModeCycle.swift
//  BrowserCore
//
//  What a double Play/Pause on a page switches to. The owner wanted one quick gesture across
//  the three ways the touch surface can act, instead of Settings for two of them and a held
//  Select for the third: the pointer moves with the thumb, then the surface only clicks, then
//  it scrolls the page, then back to the pointer.
//

public enum ModeCycle: Equatable, Sendable {
    /// The pointer shows, and a swipe moves it (Touch Surface: Move Pointer).
    case pointer
    /// The pointer shows, a swipe leaves it, a click still clicks (Touch Surface: Clicks Only).
    case clicksOnly
    /// Scroll mode: no pointer, a swipe scrolls the page.
    case scroll

    /// Where the page is now. Drag mode counts as the pointer, so the next step is Clicks Only.
    public static func current(isScrolling: Bool, touchMovesPointer: Bool) -> ModeCycle {
        if isScrolling { return .scroll }
        return touchMovesPointer ? .pointer : .clicksOnly
    }

    public var next: ModeCycle {
        switch self {
        case .pointer: .clicksOnly
        case .clicksOnly: .scroll
        case .scroll: .pointer
        }
    }
}
