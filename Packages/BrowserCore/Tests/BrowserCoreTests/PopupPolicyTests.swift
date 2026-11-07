import BrowserCore
import Foundation
import Testing

/// A page could open windows without a click, and a flood of them filled the tab strip. A page now gets a window
/// only right after a click, one per click.
@Suite struct PopupPolicyTests {
    private let click = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("A window right after the browser's click is the user's")
    func afterClick() {
        #expect(PopupPolicy.allows(at: click.addingTimeInterval(0.2), lastClick: click))
    }

    @Test("Without a click, or once the click has used its window or grown old, the page gets none")
    func withoutClick() {
        #expect(!PopupPolicy.allows(at: click, lastClick: nil))
        #expect(
            !PopupPolicy.allows(at: click.addingTimeInterval(PopupPolicy.userActivationWindow + 0.1), lastClick: click))
        #expect(!PopupPolicy.allows(at: click.addingTimeInterval(-1), lastClick: click))
    }
}
