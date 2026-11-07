import BrowserCore
import Foundation
import Testing

/// A page could open windows without a click, and a flood of them closed the user's own tabs one by one once
/// the tab strip was full. A page now gets a window only right after a click, and never at the cost of a tab.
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

@Suite struct TabOpeningTests {
    @Test("Below the cap every request opens a tab")
    func belowCap() {
        for requester in [TabOpening.Requester.user, .page, .outside] {
            #expect(TabOpening.decide(openTabs: 23, maxTabs: 24, requester: requester) == .open)
        }
    }

    @Test("At the cap a page's window and an outside link close nothing and open nothing")
    func capRefusesOthers() {
        #expect(TabOpening.decide(openTabs: 24, maxTabs: 24, requester: .page) == .refuse)
        #expect(TabOpening.decide(openTabs: 24, maxTabs: 24, requester: .outside) == .refuse)
    }

    @Test("At the cap the user's own New Tab still makes room by closing the oldest")
    func capUser() {
        #expect(TabOpening.decide(openTabs: 24, maxTabs: 24, requester: .user) == .closeOldestFirst)
    }
}
