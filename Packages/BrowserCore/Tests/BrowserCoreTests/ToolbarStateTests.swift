import BrowserCore
import Testing

/// When the toolbar shows (DESIGN.md, When the toolbar shows). The old menu covered the page with 46
/// buttons and a 10 s timer collapsed chrome that was being read; the owner's rules are that the
/// toolbar comes only on request, stays until it is left, and that the pill names the site when it
/// changes without ever sitting on a playing video.
@Suite struct ToolbarStateTests {
    private func page(loading: Bool = false) -> ToolbarMachine {
        var machine = ToolbarMachine()
        machine.handle(.startPage(false), now: 0)
        if loading { machine.handle(.loadStarted, now: 0) }
        return machine
    }

    @Test("Play/Pause raises the toolbar on the address; the next Play/Pause ends the cycle on the page")
    func playPauseCycleWithoutSidebar() {
        var machine = page()
        #expect(machine.handle(.playPause(focusInToolbar: false), now: 1) == .address)
        #expect(machine.state == .expanded)
        #expect(machine.raisedBy == .playPause)
        #expect(machine.handle(.playPause(focusInToolbar: true), now: 2) == .page)
        #expect(machine.state == .hidden)
    }

    @Test("With the sidebar (stage 6b) the cycle is page, toolbar, sidebar, page; Back steps the other way")
    func playPauseCycleWithSidebar() {
        var machine = ToolbarMachine(hasSidebar: true)
        machine.handle(.startPage(false), now: 0)
        #expect(machine.handle(.playPause(focusInToolbar: false), now: 1) == .address)
        #expect(machine.handle(.playPause(focusInToolbar: true), now: 2) == .sidebar)
        #expect(machine.state == .expandedWithSidebar)
        #expect(machine.handle(.back, now: 3) == .address)
        #expect(machine.state == .expanded)
        machine.handle(.playPause(focusInToolbar: true), now: 4)
        #expect(machine.handle(.playPause(focusInToolbar: true), now: 5) == .page)
        #expect(machine.state == .hidden)
    }

    @Test("The toolbar's Sidebar button opens the sidebar on the current tab and closes it again")
    func sidebarButton() {
        var machine = ToolbarMachine(hasSidebar: true)
        machine.handle(.startPage(false), now: 0)
        machine.handle(.playPause(focusInToolbar: false), now: 1)
        #expect(machine.handle(.sidebarButton, now: 2) == .sidebar)
        #expect(machine.state == .expandedWithSidebar)
        // Closed again from the button, focus stays on it in the toolbar.
        #expect(machine.handle(.sidebarButton, now: 3) == nil)
        #expect(machine.state == .expanded)
    }

    @Test(
        "Left at the page's leading edge opens the sidebar beside the toolbar; Back steps back to the toolbar, then the page"
    )
    func leftAtEdge() {
        var machine = ToolbarMachine(hasSidebar: true)
        machine.handle(.startPage(false), now: 0)
        #expect(machine.handle(.leftAtEdge, now: 1) == .sidebar)
        #expect(machine.state == .expandedWithSidebar)
        #expect(machine.raisedBy == .leftAtEdge)
        #expect(machine.handle(.back, now: 2) == .address)
        #expect(machine.handle(.back, now: 3) == .page)
        #expect(machine.state == .hidden)
        // Not while the toolbar is up (Left moves along it), and not on the start page.
        machine.handle(.playPause(focusInToolbar: false), now: 4)
        #expect(machine.handle(.leftAtEdge, now: 5) == nil)
        var start = ToolbarMachine(hasSidebar: true)
        start.handle(.startPage(true), now: 0)
        #expect(start.handle(.leftAtEdge, now: 1) == nil)
    }

    @Test("A tab chosen in the sidebar closes it: on a page with the toolbar, on the start page to the shelves")
    func tabChosenClosesSidebar() {
        var machine = ToolbarMachine(hasSidebar: true)
        machine.handle(.startPage(false), now: 0)
        machine.handle(.playPause(focusInToolbar: false), now: 1)
        machine.handle(.playPause(focusInToolbar: true), now: 2)
        #expect(machine.handle(.pageChosen, now: 3) == .page)
        #expect(machine.state == .hidden)
        var start = ToolbarMachine(hasSidebar: true)
        start.handle(.startPage(true), now: 0)
        start.handle(.playPause(focusInToolbar: true), now: 1)
        #expect(start.state == .expandedWithSidebar)
        #expect(start.handle(.pageChosen, now: 2) == .page)
        #expect(start.state == .expanded)
    }

    @Test("No timer: the expanded toolbar outlives any wait, and only Down, Back or the cycle end it")
    func noIdleCollapse() {
        var machine = page()
        machine.handle(.playPause(focusInToolbar: false), now: 0)
        machine.handle(.pillTimeout, now: 10_000)
        #expect(machine.state == .expanded)
        #expect(machine.handle(.down, now: 10_001) == .page)
        #expect(machine.state == .hidden)
        machine.handle(.upAtTop, now: 10_002)
        #expect(machine.handle(.back, now: 10_003) == .page)
        #expect(machine.state == .hidden)
    }

    @Test("On the start page the toolbar always shows: Down, Back and the cycle's end leave it up")
    func startPageKeepsToolbar() {
        var machine = ToolbarMachine()
        machine.handle(.startPage(true), now: 0)
        #expect(machine.state == .expanded)
        #expect(machine.raisedBy == .startPage)
        #expect(machine.handle(.down, now: 1) == nil)
        #expect(machine.handle(.back, now: 1) == nil)
        // Focus on a shelf: the first step only goes to the address; from there, back to the shelves.
        #expect(machine.handle(.playPause(focusInToolbar: false), now: 2) == .address)
        #expect(machine.handle(.playPause(focusInToolbar: true), now: 3) == .page)
        #expect(machine.state == .expanded)
        #expect(machine.handle(.upAtTop, now: 4) == nil)
    }

    @Test("Leaving the start page for a page puts focus on the page and shows the pill while it loads")
    func leavingStartPage() {
        var machine = ToolbarMachine()
        machine.handle(.startPage(true), now: 0)
        machine.handle(.loadStarted, now: 1)
        #expect(machine.state == .expanded, "no pill over the start page")
        #expect(machine.handle(.startPage(false), now: 1) == .page)
        #expect(machine.state == .pill)
    }

    @Test("The pill shows while loading and for 4 s after the load, then goes; an early timer does nothing")
    func pillAfterLoad() {
        var machine = page(loading: true)
        #expect(machine.state == .pill)
        machine.handle(.pillTimeout, now: 100)
        #expect(machine.state == .pill, "a page still loading keeps its pill")
        machine.handle(.loadFinished, now: 10)
        #expect(machine.pillDeadline == 10 + ToolbarMachine.pillVisible)
        machine.handle(.pillTimeout, now: 12)
        #expect(machine.state == .pill)
        machine.handle(.pillTimeout, now: 14)
        #expect(machine.state == .hidden)
        #expect(ToolbarMachine.pillVisible == 4)
    }

    @Test("A site change shows the pill for 4 s, but never over a playing video or page full screen")
    func pillOnSiteChange() {
        var machine = page()
        machine.handle(.siteChanged, now: 0)
        #expect(machine.state == .pill)
        machine.handle(.videoPlaying(true), now: 1)
        #expect(machine.state == .hidden, "a video starting takes the pill away")
        machine.handle(.siteChanged, now: 2)
        machine.handle(.loadStarted, now: 2)
        #expect(machine.state == .hidden)
        machine.handle(.videoPlaying(false), now: 3)
        machine.handle(.fullScreen(true), now: 3)
        machine.handle(.siteChanged, now: 3)
        #expect(machine.state == .hidden)
    }

    @Test("Over a playing video the toolbar still comes when asked for: Up and Play/Pause's hold reach it")
    func explicitRaiseOverVideo() {
        var machine = page()
        machine.handle(.videoPlaying(true), now: 0)
        #expect(machine.handle(.upAtTop, now: 1) == .address)
        #expect(machine.state == .expanded)
        // Collapsing over the video leaves nothing, not the pill, even inside the 4 s.
        machine.handle(.siteChanged, now: 1)
        machine.handle(.down, now: 2)
        #expect(machine.state == .hidden)
    }

    @Test("Collapsing inside a load or its 4 s goes back to the pill, not to nothing")
    func collapseToPill() {
        var machine = page(loading: true)
        machine.handle(.playPause(focusInToolbar: false), now: 0)
        #expect(machine.state == .expanded)
        machine.handle(.down, now: 1)
        #expect(machine.state == .pill)
        machine.handle(.loadFinished, now: 2)
        machine.handle(.playPause(focusInToolbar: false), now: 3)
        machine.handle(.pageChosen, now: 7)
        #expect(machine.state == .hidden, "4 s after the load ended there is no pill to go back to")
    }

    @Test("Back on a first page raises the toolbar and remembers it, for the next Back to leave the app")
    func backRaises() {
        var machine = page()
        #expect(machine.handle(.backOnFirstPage, now: 0) == .address)
        #expect(machine.raisedBy == .back)
        machine.handle(.down, now: 1)
        #expect(machine.raisedBy == nil)
    }
}

/// Up at the top raises the toolbar only for a fresh swipe (owner, 2026-11-13): scrolling up to the
/// top must stop there, or every long scroll up would end in the toolbar.
@Suite struct UpSwipeTests {
    @Test("A swipe up that begins at the top raises the toolbar once it has travelled far enough")
    func freshSwipeAtTop() {
        var swipe = UpSwipe()
        swipe.began(atTop: nil)
        let r1 = swipe.answered(atTop: true)
        #expect(!r1)
        let r2 = swipe.moved(dy: -60)
        #expect(!r2)
        let r3 = swipe.moved(dy: -70)
        #expect(r3)
        let r4 = swipe.moved(dy: -70)
        #expect(!r4, "it raises once per swipe")
    }

    @Test("The page's answer may come after the travel")
    func lateAnswer() {
        var swipe = UpSwipe()
        swipe.began(atTop: nil)
        let r5 = swipe.moved(dy: -200)
        #expect(!r5)
        let r6 = swipe.answered(atTop: true)
        #expect(r6)
    }

    @Test("A swipe that began away from the top raises nothing, even when it reaches the top")
    func scrollingToTheTopStopsThere() {
        var swipe = UpSwipe()
        swipe.began(atTop: false)
        let r7 = swipe.moved(dy: -500)
        #expect(!r7)
        var inner = UpSwipe()
        inner.began(atTop: nil)
        let r8 = inner.answered(atTop: false)
        #expect(!r8, "an inner area that can still scroll up")
        let r9 = inner.moved(dy: -500)
        #expect(!r9)
    }

    @Test("A swipe down first, or a touch that ended, is no swipe up")
    func downOrEnded() {
        var swipe = UpSwipe()
        swipe.began(atTop: true)
        let r10 = swipe.moved(dy: UpSwipe.slack + 1)
        #expect(!r10)
        let r11 = swipe.moved(dy: -500)
        #expect(!r11)
        var ended = UpSwipe()
        ended.began(atTop: nil)
        _ = ended.moved(dy: -500)
        ended.ended()
        let r12 = ended.answered(atTop: true)
        #expect(!r12)
    }
}
