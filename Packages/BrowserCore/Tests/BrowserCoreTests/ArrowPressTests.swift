import BrowserCore
import Testing

/// With the thumb moving the pointer, arrows that move it too were pointless (owner, 2026-11-08);
/// with Clicks Only they are the only way to move it, so taking them away would strand the pointer.
@Suite struct ArrowPressTests {
    @Test("Move Pointer on the touch surface: the arrows scroll")
    func touchMovesPointer() {
        #expect(
            ArrowPress.action(isDragging: false, arrowsMovePointer: true, touchMovesPointer: true)
                == .scroll)
    }

    @Test("Clicks Only: the arrows still move the pointer, the only way left to move it")
    func clicksOnly() {
        #expect(
            ArrowPress.action(isDragging: false, arrowsMovePointer: true, touchMovesPointer: false)
                == .movePointer)
        // Arrow Buttons > Scroll Page still scrolls.
        #expect(
            ArrowPress.action(
                isDragging: false, arrowsMovePointer: false, touchMovesPointer: false)
                == .scroll)
    }

    @Test("Drag mode moves the grab, whatever the touch surface does")
    func drag() {
        for touch in [true, false] {
            #expect(
                ArrowPress.action(
                    isDragging: true, arrowsMovePointer: true, touchMovesPointer: touch)
                    == .movePointer)
        }
        // Drag mode with Arrow Buttons > Scroll Page scrolled before, and still does.
        #expect(
            ArrowPress.action(isDragging: true, arrowsMovePointer: false, touchMovesPointer: true)
                == .scroll)
    }

    @Test("Smart focus: the arrows move the ring, whatever Arrow Buttons says; Drag mode keeps its own")
    func smartFocus() {
        for arrows in [true, false] {
            #expect(
                ArrowPress.action(
                    isDragging: false, arrowsMovePointer: arrows, touchMovesPointer: false,
                    smartFocus: true) == .moveRing)
        }
        #expect(
            ArrowPress.action(
                isDragging: true, arrowsMovePointer: true, touchMovesPointer: false, smartFocus: true
            )
                == .movePointer)
    }
}
