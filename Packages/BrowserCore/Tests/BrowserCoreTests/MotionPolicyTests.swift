import BrowserCore
import Testing

/// Tab History grew a focused dot to 1.32 times and the profile picker its circle to 1.14 with Reduce
/// Motion on, and closing a card slid the grid (stage 7 audit, M1 and M3). DESIGN.md says that under
/// Reduce Motion nothing grows, nudges or slides; these hold the app's hand-made motion to that.
@Suite struct MotionPolicyTests {
    private let normal = MotionPolicy(reduceMotion: false)
    private let reduced = MotionPolicy(reduceMotion: true)

    @Test func focusGrowsOnlyWithoutReduceMotion() {
        #expect(normal.focusScale(1.32, isFocused: true) == 1.32)
        #expect(normal.focusScale(1.32, isFocused: false) == 1)
        // The focused look stays (its highlight), but at its own size.
        #expect(reduced.focusScale(1.32, isFocused: true) == 1)
        #expect(reduced.focusScale(1.14, isFocused: true) == 1)
    }

    @Test func noNudgeUnderReduceMotion() {
        #expect(normal.nudge(10) == 10)
        #expect(reduced.nudge(10) == 0)
    }

    @Test func itemsSlideOnlyWithoutReduceMotion() {
        #expect(normal.slides)
        #expect(!reduced.slides)
    }
}
