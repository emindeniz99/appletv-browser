import CoreGraphics
import Testing

@testable import BrowserCore

/// Top and Bottom in the menu jump a long page to its ends. The top must show the page under the
/// TV's safe-area inset, not tuck its first line under it, and the bottom must stop at the last
/// line rather than scroll past the content.
@Suite struct PageScrollTests {
    let bounds = CGSize(width: 1920, height: 1080)
    let inset: (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) = (60, 80, 60, 80)

    @Test("Top rests at the top inset and Bottom where the content's end meets the view's bottom")
    func topAndBottomOfALongPage() {
        let current = CGPoint(x: 40, y: 3_000)
        let content = CGSize(width: 1920, height: 10_000)
        #expect(
            PageGeometry.offset(
                scrolledTo: .top, current: current, contentSize: content, boundsSize: bounds, inset: inset)
                == CGPoint(x: 40, y: -60))
        #expect(
            PageGeometry.offset(
                scrolledTo: .bottom, current: current, contentSize: content, boundsSize: bounds, inset: inset)
                == CGPoint(x: 40, y: 10_000 - 1_080 + 60))
    }

    @Test("A page shorter than the screen has its bottom at its top")
    func shortPage() {
        let content = CGSize(width: 1920, height: 600)
        #expect(
            PageGeometry.offset(
                scrolledTo: .bottom, current: .zero, contentSize: content, boundsSize: bounds, inset: inset)
                == CGPoint(x: 0, y: -60))
    }

    @Test("The scroll range starts at the negative insets on both axes")
    func scrollRange() {
        let range = PageGeometry.scrollRange(
            contentSize: CGSize(width: 2_500, height: 5_000), boundsSize: bounds, inset: inset)
        #expect(range.min == CGPoint(x: -80, y: -60))
        #expect(range.max == CGPoint(x: 2_500 - 1_920 + 80, y: 5_000 - 1_080 + 60))
    }
}
