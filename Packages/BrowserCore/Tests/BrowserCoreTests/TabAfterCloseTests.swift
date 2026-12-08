import BrowserCore
import Foundation
import Testing

/// Closing the tab on screen shows another, and that one must be on the same side of the switch
/// while the side has a tab: a private tab that closed and left a normal tab on screen sent the next
/// pages into history without asking (docs/bugs/2026-12-07-close-tab-switches-side.md). Webby showed
/// the tab that took the closed one's place in the list, private or not, and Close All Tabs showed
/// the first tab left, which was on the other side.
@Suite struct TabAfterCloseTests {
    private let n1 = UUID()
    private let n2 = UUID()
    private let n3 = UUID()
    private let p1 = UUID()
    private let p2 = UUID()

    private func next(
        closing: [UUID], _ tabs: [(UUID, Bool)], shown: UUID?, recentlyUsed: [UUID] = [], wholeSide: Bool = false
    ) -> TabAfterClose.Next? {
        TabAfterClose.next(
            closing: Set(closing), order: TabOrder(tabs.map { (id: $0.0, isPrivate: $0.1) }), shown: shown,
            recentlyUsed: recentlyUsed, wholeSide: wholeSide)
    }

    @Test("Closing a private tab shows the private tab left, not the normal tab after it in the list")
    func privateCloseStaysPrivate() {
        // The bug file's case: N1, P1, P2 (shown), N2.
        let tabs = [(n1, false), (p1, true), (p2, true), (n2, false)]
        #expect(next(closing: [p2], tabs, shown: p2, recentlyUsed: [p2, n2]) == .tab(p1))
    }

    @Test("The tab after the closed one on its side comes first, past tabs of the other side")
    func nextOnTheSameSide() {
        let tabs = [(n1, false), (n2, false), (p1, true), (n3, false)]
        #expect(next(closing: [n2], tabs, shown: n2, recentlyUsed: [n2, n1, p1]) == .tab(n3))
    }

    @Test("With no tab after it on its side, the side's most recently used tab shows")
    func recentOnTheSameSide() {
        let tabs = [(n1, false), (n2, false), (n3, false)]
        #expect(next(closing: [n3], tabs, shown: n3, recentlyUsed: [n3, n1, n2]) == .tab(n1))
    }

    @Test("A tab of the other side used more recently does not win over the side's own tab before it")
    func sameSideBeforeRecentOtherSide() {
        let tabs = [(n1, false), (n2, false), (n3, false), (p1, true)]
        #expect(next(closing: [n3], tabs, shown: n3, recentlyUsed: [n3, p1]) == .tab(n2))
    }

    @Test("The last private tab closing shows the most recently used normal tab")
    func lastPrivateGoesToRecentNormal() {
        let tabs = [(n1, false), (n2, false), (p1, true)]
        #expect(next(closing: [p1], tabs, shown: p1, recentlyUsed: [p1, n1, n2]) == .tab(n1))
    }

    @Test("With no tab of the other side used since launch, its first tab shows")
    func otherSideFirstWithoutRecent() {
        let tabs = [(n1, false), (n2, false), (p1, true)]
        #expect(next(closing: [p1], tabs, shown: p1, recentlyUsed: [p1]) == .tab(n1))
    }

    @Test("Close All Tabs on the normal side opens a new normal tab rather than showing a private one")
    func closeAllNormalStaysNormal() {
        let tabs = [(p1, true), (n1, false), (n2, false), (p2, true)]
        #expect(
            next(closing: [n1, n2], tabs, shown: n2, recentlyUsed: [n2, p1, n1], wholeSide: true) == .newTab)
    }

    /// Closing every private tab is the viewer leaving private browsing, which leaks nothing.
    @Test("Close All Tabs on the private side shows the most recently used normal tab, or a new normal one")
    func closeAllPrivateLeavesPrivate() {
        let tabs = [(n1, false), (p1, true), (n2, false), (p2, true)]
        #expect(next(closing: [p1, p2], tabs, shown: p1, recentlyUsed: [p1, n2, n1], wholeSide: true) == .tab(n2))
        #expect(
            next(closing: [p1, p2], [(p1, true), (p2, true)], shown: p2, recentlyUsed: [p2], wholeSide: true)
                == .newTab)
    }

    @Test("Close All Tabs on the side not on screen leaves the shown tab")
    func closeAllOtherSideKeepsTheShownTab() {
        let tabs = [(n1, false), (p1, true), (p2, true)]
        #expect(next(closing: [p1, p2], tabs, shown: n1, recentlyUsed: [n1, p1], wholeSide: true) == nil)
    }

    @Test("Closing a tab that is not on screen changes nothing")
    func backgroundCloseKeepsTheShownTab() {
        let tabs = [(n1, false), (n2, false), (p1, true)]
        #expect(next(closing: [n2], tabs, shown: n1, recentlyUsed: [n1, n2]) == nil)
    }

    @Test("Closing the only tab opens a new normal tab")
    func noTabLeft() {
        #expect(next(closing: [p1], [(p1, true)], shown: p1, recentlyUsed: [p1]) == .newTab)
        #expect(next(closing: [n1], [(n1, false)], shown: n1, recentlyUsed: [n1]) == .newTab)
    }
}
