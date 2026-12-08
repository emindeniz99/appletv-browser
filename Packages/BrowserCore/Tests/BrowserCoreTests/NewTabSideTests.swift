import BrowserCore
import Testing

/// A new tab must not take the viewer out of private browsing unless they pick the normal side: New
/// Tab on the toolbar of a private tab opened a normal tab, and the next pages went into history
/// (docs/bugs/2026-12-08-new-tab-from-private-opens-normal.md).
@Suite struct NewTabSideTests {
    @Test("New Tab, a link and a page from outside open on the side of the tab they come from")
    func followsTheTab() {
        for opener in [NewTabSide.Opener.newTab, .link, .outside] {
            #expect(NewTabSide.side(for: opener, from: .private) == .private)
            #expect(NewTabSide.side(for: opener, from: .normal) == .normal)
            #expect(NewTabSide.side(for: opener, from: nil) == .normal)
        }
    }

    @Test("A side the viewer picked wins over the tab on screen")
    func pickedSideWins() {
        #expect(NewTabSide.side(for: .picked(.normal), from: .private) == .normal)
        #expect(NewTabSide.side(for: .picked(.private), from: .normal) == .private)
    }

    /// Recently Closed holds normal tabs only, and an extension must never get a private tab.
    @Test("Reopen Closed Tab and an extension open a normal tab, even from a private one")
    func alwaysNormal() {
        #expect(NewTabSide.side(for: .reopen, from: .private) == .normal)
        #expect(NewTabSide.side(for: .extension, from: .private) == .normal)
    }
}
