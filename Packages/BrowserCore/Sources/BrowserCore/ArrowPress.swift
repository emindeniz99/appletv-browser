//
//  ArrowPress.swift
//  BrowserCore
//
//  What an arrow (a clickpad edge click) does on a page (owner, 2026-11-08). With the touch
//  surface moving the pointer, the arrows moving it too was pointless: they scroll instead, what
//  is under the pointer first, then the page (`ScrollRouting`). With Clicks Only the arrows are
//  the only way to move the pointer, so they keep moving it. In link mode they move the ring to
//  the next link (`LinkNavigation`). Scroll mode scrolls and Drag mode moves the grab (or
//  scrolls with Arrow Buttons set to Scroll Page), as before.
//

public enum ArrowPress: Equatable, Sendable {
    /// Move the pointer, or the grab in Drag mode (`PointerKeys`).
    case movePointer
    /// Jump what scrolls under the pointer, else the page.
    case scroll
    /// Move the link ring that way (link mode).
    case moveRing

    /// `arrowsMovePointer` is Settings > Arrow Buttons; `touchMovesPointer` is Settings > Touch
    /// Surface set to Move Pointer, `linkMode` set to Links (or VoiceOver running). Arrow
    /// Buttons does not apply in link mode: there the arrows are what moves the ring.
    public static func action(
        isScrollMode: Bool, isDragging: Bool, arrowsMovePointer: Bool, touchMovesPointer: Bool,
        linkMode: Bool = false
    ) -> ArrowPress {
        if isScrollMode { return .scroll }
        if isDragging { return arrowsMovePointer ? .movePointer : .scroll }
        if linkMode { return .moveRing }
        return arrowsMovePointer && !touchMovesPointer ? .movePointer : .scroll
    }
}
