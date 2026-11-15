import BrowserCore
import CoreGraphics
import Testing

/// Whether Select's hover stops Select (`LinkHover.opened`). Stopping on nothing would make every
/// Select in smart focus take two presses; not stopping on an opened menu clicks its trigger and
/// leaves the menu out of reach, the trap the rule was made for.
@Suite struct LinkHoverTests {
    private let screen = CGSize(width: 1000, height: 600)

    @Test("A target that appeared on screen opened something: Select stops")
    func menuOpened() {
        let items = [
            LinkTargets.Item(rect: CGRect(x: 100, y: 10, width: 120, height: 40)),
            LinkTargets.Item(rect: CGRect(x: 100, y: 50, width: 200, height: 50), appeared: true),
        ]
        #expect(LinkHover.opened(items, in: screen))
    }

    @Test("Nothing appeared, or only off screen or under a bar: Select clicks")
    func nothingToEnter() {
        let before = LinkTargets.Item(rect: CGRect(x: 100, y: 10, width: 120, height: 40))
        #expect(!LinkHover.opened([before], in: screen), "a hover that changed no target")
        #expect(!LinkHover.opened([], in: screen))
        let below = LinkTargets.Item(
            rect: CGRect(x: 100, y: 900, width: 200, height: 50), isHidden: true, appeared: true)
        #expect(!LinkHover.opened([before, below], in: screen), "the page loaded more below the screen")
        let underBar = LinkTargets.Item(
            rect: CGRect(x: 100, y: 20, width: 200, height: 50), isHidden: true, appeared: true)
        #expect(!LinkHover.opened([before, underBar], in: screen), "under a fixed bar, out of the ring's reach")
    }
}
