import BrowserCore
import Foundation
import Testing

/// The menu's buttons never move (owner, 2026-11-07): what changes sits in a fixed context slot and four
/// tab thumbnails, so these rules decide what those show.
@Suite struct MenuLayoutTests {
    @Test("A field being typed into offers Send Enter, even on a page with a video")
    func fieldWins() {
        #expect(MenuContext.pick(hasActiveField: true, hasVideo: true) == .sendEnter)
        #expect(MenuContext.pick(hasActiveField: true, hasVideo: false) == .sendEnter)
    }

    @Test("A page with a video offers Play Video; a page with neither leaves the slot empty")
    func videoOrNothing() {
        #expect(MenuContext.pick(hasActiveField: false, hasVideo: true) == .playVideo)
        #expect(MenuContext.pick(hasActiveField: false, hasVideo: false) == nil)
    }

    @Test("The current tab comes first, then the most recently used ones")
    func currentThenRecent() {
        let picked = RecentTabs.pick(current: 3, used: [3, 1, 5], all: [1, 2, 3, 4, 5, 6])
        #expect(picked == [3, 1, 5, 6])
    }

    @Test("Tabs not used yet fill the row newest first, and closed tabs are skipped")
    func fillsWithNewest() {
        let picked = RecentTabs.pick(current: 1, used: [9, 1], all: [1, 2, 3])
        #expect(picked == [1, 3, 2])
    }

    @Test("Never more than four, never one twice")
    func limit() {
        let picked = RecentTabs.pick(current: 2, used: [2, 2, 7, 6], all: Array(1...8))
        #expect(picked == [2, 7, 6, 8])
        #expect(RecentTabs.pick(current: nil, used: [], all: [Int]()).isEmpty)
    }

    @Test("Mobile is on for the iPad and iPhone agents and switches between them and Desktop")
    func mobileSwitch() {
        #expect(UserAgentMode.iPad.isMobile && UserAgentMode.iPhone.isMobile)
        #expect(!UserAgentMode.desktop.isMobile && !UserAgentMode.appleTV.isMobile)
        #expect(UserAgentMode.desktop.toggledMobile == .iPad)
        #expect(UserAgentMode.appleTV.toggledMobile == .iPad)
        #expect(UserAgentMode.iPhone.toggledMobile == .desktop)
        #expect(UserAgentMode.iPad.toggledMobile == .desktop)
    }
}
