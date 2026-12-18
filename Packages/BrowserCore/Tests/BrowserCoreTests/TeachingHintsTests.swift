import BrowserCore
import Testing

/// "Hold Select to close a tab" is taught once, where it applies, and again at the sidebar: each
/// screen has its own turn, and a hint already shown never comes back.
@Suite struct TeachingHintsTests {
    @Test("A hint is due the first time and never again")
    func onlyOnce() {
        var seen = SeenHints()
        let first = seen.takeFirstTime(.holdToCloseInAllTabs, hintsOn: true)
        let second = seen.takeFirstTime(.holdToCloseInAllTabs, hintsOn: true)
        #expect(first)
        #expect(!second)
    }

    @Test("All Tabs and the sidebar each get their own first time")
    func eachScreenHasItsTurn() {
        var seen = SeenHints()
        let allTabs = seen.takeFirstTime(.holdToCloseInAllTabs, hintsOn: true)
        let sidebar = seen.takeFirstTime(.holdToCloseInSidebar, hintsOn: true)
        #expect(allTabs)
        #expect(sidebar)
    }

    @Test("What was kept comes back as shown: a later launch does not teach it again")
    func survivesAKeep() {
        var first = SeenHints()
        _ = first.takeFirstTime(.holdToCloseInAllTabs, hintsOn: true)
        var later = SeenHints(stored: first.stored)
        let again = later.takeFirstTime(.holdToCloseInAllTabs, hintsOn: true)
        let sidebar = later.takeFirstTime(.holdToCloseInSidebar, hintsOn: true)
        #expect(!again)
        #expect(sidebar)
    }

    @Test("Bookmarks' hint has its own first time, so its line shows once and not on every visit")
    func bookmarksHintOnce() {
        var seen = SeenHints()
        _ = seen.takeFirstTime(.holdToCloseInAllTabs, hintsOn: true)
        let first = seen.takeFirstTime(.holdForBookmarkOptions, hintsOn: true)
        let again = seen.takeFirstTime(.holdForBookmarkOptions, hintsOn: true)
        #expect(first)
        #expect(!again)
    }

    /// The setting is "the first-run hints", not one of them: the UI tests and the README
    /// screenshots turn it off, and the sidebar's hint showed in the screenshots anyway (2026-11-16).
    @Test("With hints off no hint is due, and none is used up for when they are turned on")
    func hintsOffTeachNothing() {
        var seen = SeenHints()
        for hint in TeachingHint.allCases {
            let shown = seen.takeFirstTime(hint, hintsOn: false)
            #expect(!shown, "\(hint) showed with hints off")
        }
        #expect(seen.stored.isEmpty)
        for hint in TeachingHint.allCases {
            let shown = seen.takeFirstTime(hint, hintsOn: true)
            #expect(shown, "\(hint) was used up while hints were off")
        }
    }

    @Test("A name this build does not know is kept, not dropped")
    func unknownNamesStay() {
        let seen = SeenHints(stored: ["someFutureHint", TeachingHint.holdToCloseInAllTabs.rawValue])
        #expect(seen.stored.contains("someFutureHint"))
    }

    /// The Remote Controls Guide no longer opens at a first launch (stage 6d); one line on the first
    /// page says the one press a new owner needs, and only where it can be seen and acted on.
    @Test("The Play/Pause hint shows over a loaded page only, never in Guest or behind the lock")
    func firstPageHint() {
        func mayShow(
            page: Bool = true, covered: Bool = false, on: Bool = true, guest: Bool = false, locked: Bool = false
        )
            -> Bool
        {
            FirstPageHint.mayShow(isWebPage: page, isCovered: covered, hintsOn: on, isGuest: guest, isLocked: locked)
        }
        #expect(mayShow())
        // The start page is not a page load; a screen over the page would hide the toast under it.
        #expect(!mayShow(page: false))
        #expect(!mayShow(covered: true))
        // The UI tests turn the first-run hints off; Guest would see it at every launch.
        #expect(!mayShow(on: false))
        #expect(!mayShow(guest: true))
        #expect(!mayShow(locked: true))
    }

    @Test("The Play/Pause hint has its own first time")
    func playPauseHintIsSeparate() {
        var seen = SeenHints(stored: [
            TeachingHint.holdToCloseInAllTabs.rawValue, TeachingHint.holdToCloseInSidebar.rawValue,
        ])
        let first = seen.takeFirstTime(.playPauseForToolbar, hintsOn: true)
        let again = seen.takeFirstTime(.playPauseForToolbar, hintsOn: true)
        #expect(first)
        #expect(!again)
    }

    /// C9: Back on a single-page site walks its views one by one. The hint names the one-press way
    /// out only where it saves presses: two Backs to leave are no worse than the step.
    @Test(
        "Leave This Site is taught on a Back with three or more Backs to leave, never in Guest or locked",
        arguments: [
            (Int?.none, false, false, false),
            (2, false, false, false),
            (3, false, false, true),
            (9, false, false, true),
            (9, true, false, false),
            (9, false, true, false),
        ])
    func leaveSiteHint(backs: Int?, isGuest: Bool, isLocked: Bool, shows: Bool) {
        #expect(LeaveSiteHint.mayShow(backsToLeave: backs, isGuest: isGuest, isLocked: isLocked) == shows)
    }
}
