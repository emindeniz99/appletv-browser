//
//  ArrowPress.swift
//  BrowserCore
//
//  What an arrow (a clickpad edge click) does on a page (owner, 2026-11-08). With the touch
//  surface moving the pointer, the arrows moving it too was pointless: they scroll instead, what
//  is under the pointer first, then the page (`ScrollRouting`). With Clicks Only the arrows are
//  the only way to move the pointer, so they keep moving it. In smart focus they move the ring to
//  the next link (`LinkNavigation`). Drag mode moves the grab (or scrolls with Arrow Buttons set
//  to Scroll Page), as before.
//

public enum ArrowPress: Equatable, Sendable {
    /// Move the pointer, or the grab in Drag mode (`PointerKeys`).
    case movePointer
    /// Jump what scrolls under the pointer, else the page.
    case scroll
    /// Move the link ring that way (smart focus).
    case moveRing
    /// Send the page that arrow key (Keyboard mode, `PageKey`).
    case sendKey

    /// `arrowsMovePointer` is Settings > Arrow Buttons; `touchMovesPointer` is Settings > Touch
    /// Surface set to Move Pointer, `smartFocus` set to Links (or VoiceOver running). Arrow
    /// Buttons does not apply in smart focus: there the arrows are what moves the ring. In Arrow
    /// Keys (`keyMode`) every arrow is the page's.
    public static func action(
        isDragging: Bool, arrowsMovePointer: Bool, touchMovesPointer: Bool, smartFocus: Bool = false,
        keyMode: Bool = false
    ) -> ArrowPress {
        if isDragging { return arrowsMovePointer ? .movePointer : .scroll }
        if keyMode { return .sendKey }
        if smartFocus { return .moveRing }
        return arrowsMovePointer && !touchMovesPointer ? .movePointer : .scroll
    }
}
