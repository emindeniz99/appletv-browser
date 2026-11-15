import BrowserCore
import Testing

/// "Hold Select to close a tab" is taught once, where it applies, and again at the sidebar: each
/// screen has its own turn, and a hint already shown never comes back.
@Suite struct TeachingHintsTests {
    @Test("A hint is due the first time and never again")
    func onlyOnce() {
        var seen = SeenHints()
        let first = seen.takeFirstTime(.holdToCloseInAllTabs)
        let second = seen.takeFirstTime(.holdToCloseInAllTabs)
        #expect(first)
        #expect(!second)
    }

    @Test("All Tabs and the sidebar each get their own first time")
    func eachScreenHasItsTurn() {
        var seen = SeenHints()
        let allTabs = seen.takeFirstTime(.holdToCloseInAllTabs)
        let sidebar = seen.takeFirstTime(.holdToCloseInSidebar)
        #expect(allTabs)
        #expect(sidebar)
    }

    @Test("What was kept comes back as shown: a later launch does not teach it again")
    func survivesAKeep() {
        var first = SeenHints()
        _ = first.takeFirstTime(.holdToCloseInAllTabs)
        var later = SeenHints(stored: first.stored)
        let again = later.takeFirstTime(.holdToCloseInAllTabs)
        let sidebar = later.takeFirstTime(.holdToCloseInSidebar)
        #expect(!again)
        #expect(sidebar)
    }

    @Test("Bookmarks' hint has its own first time, so its line shows once and not on every visit")
    func bookmarksHintOnce() {
        var seen = SeenHints()
        _ = seen.takeFirstTime(.holdToCloseInAllTabs)
        let first = seen.takeFirstTime(.holdForBookmarkOptions)
        let again = seen.takeFirstTime(.holdForBookmarkOptions)
        #expect(first)
        #expect(!again)
    }

    @Test("A name this build does not know is kept, not dropped")
    func unknownNamesStay() {
        let seen = SeenHints(stored: ["someFutureHint", TeachingHint.holdToCloseInAllTabs.rawValue])
        #expect(seen.stored.contains("someFutureHint"))
    }
}
