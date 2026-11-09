import BrowserCore
import Testing

/// With the thumb moving the pointer, arrows that move it too were pointless (owner, 2026-11-08);
/// with Clicks Only they are the only way to move it, so taking them away would strand the pointer.
@Suite struct ArrowPressTests {
    @Test("Move Pointer on the touch surface: the arrows scroll")
    func touchMovesPointer() {
        #expect(
            ArrowPress.action(isScrollMode: false, isDragging: false, arrowsMovePointer: true, touchMovesPointer: true)
                == .scroll)
    }

    @Test("Clicks Only: the arrows still move the pointer, the only way left to move it")
    func clicksOnly() {
        #expect(
            ArrowPress.action(isScrollMode: false, isDragging: false, arrowsMovePointer: true, touchMovesPointer: false)
                == .movePointer)
        // Arrow Buttons > Scroll Page still scrolls.
        #expect(
            ArrowPress.action(
                isScrollMode: false, isDragging: false, arrowsMovePointer: false, touchMovesPointer: false)
                == .scroll)
    }

    @Test("Scroll mode scrolls and Drag mode moves the grab, whatever the touch surface does")
    func modes() {
        for touch in [true, false] {
            #expect(
                ArrowPress.action(
                    isScrollMode: true, isDragging: false, arrowsMovePointer: true, touchMovesPointer: touch)
                    == .scroll)
            #expect(
                ArrowPress.action(
                    isScrollMode: false, isDragging: true, arrowsMovePointer: true, touchMovesPointer: touch)
                    == .movePointer)
        }
        // Drag mode with Arrow Buttons > Scroll Page scrolled before, and still does.
        #expect(
            ArrowPress.action(isScrollMode: false, isDragging: true, arrowsMovePointer: false, touchMovesPointer: true)
                == .scroll)
    }

    @Test("Link mode: the arrows move the ring, whatever Arrow Buttons says; Scroll and Drag mode keep theirs")
    func linkMode() {
        for arrows in [true, false] {
            #expect(
                ArrowPress.action(
                    isScrollMode: false, isDragging: false, arrowsMovePointer: arrows, touchMovesPointer: false,
                    linkMode: true) == .moveRing)
        }
        #expect(
            ArrowPress.action(
                isScrollMode: true, isDragging: false, arrowsMovePointer: true, touchMovesPointer: false, linkMode: true
            )
                == .scroll)
        #expect(
            ArrowPress.action(
                isScrollMode: false, isDragging: true, arrowsMovePointer: true, touchMovesPointer: false, linkMode: true
            )
                == .movePointer)
    }
}
