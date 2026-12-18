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
        // Back from a sidebar the button opened returns to the button, not to the address.
        machine.handle(.sidebarButton, now: 4)
        #expect(machine.handle(.back, now: 5) == .sidebarButton)
        #expect(machine.state == .expanded)
    }

    @Test(
        "Left at the page's leading edge opens the sidebar beside the toolbar; one Back returns to the page, the toolbar never up"
    )
    func leftAtEdge() {
        var machine = ToolbarMachine(hasSidebar: true)
        machine.handle(.startPage(false), now: 0)
        #expect(machine.handle(.leftAtEdge, now: 1) == .sidebar)
        #expect(machine.state == .expandedWithSidebar)
        #expect(machine.raisedBy == .leftAtEdge)
        #expect(machine.handle(.back, now: 2) == .page)
        #expect(machine.state == .hidden)
        #expect(machine.raisedBy == nil)
        // Not while the toolbar is up over a page (Left moves along it).
        machine.handle(.playPause(focusInToolbar: false), now: 4)
        #expect(machine.handle(.leftAtEdge, now: 5) == nil)
    }

    @Test(
        "On the start page Left from a shelf's first item opens the sidebar beside the toolbar, which stays; Back returns to the tile"
    )
    func leftAtEdgeOnTheStartPage() {
        var start = ToolbarMachine(hasSidebar: true)
        start.handle(.startPage(true), now: 0)
        #expect(start.handle(.leftAtEdge, now: 1) == .sidebar)
        #expect(start.state == .expandedWithSidebar)
        #expect(start.raisedBy == .startPage, "the toolbar was up already; it stays when the sidebar goes")
        // A second Left in the open sidebar opens nothing more.
        #expect(start.handle(.leftAtEdge, now: 2) == nil)
        #expect(start.handle(.back, now: 3) == .page)
        #expect(start.state == .expanded)
        // Without a sidebar there is nothing to open.
        var plain = ToolbarMachine(hasSidebar: false)
        plain.handle(.startPage(true), now: 0)
        #expect(plain.handle(.leftAtEdge, now: 1) == nil)
    }

    @Test(
        "Left from the toolbar's leading control opens the sidebar beside it, over a page and on the start page; Back returns to the Sidebar button"
    )
    func leftAtToolbarStart() {
        var machine = ToolbarMachine(hasSidebar: true)
        machine.handle(.startPage(false), now: 0)
        // Only from the expanded toolbar: hidden, there is no toolbar control to press Left on.
        #expect(machine.handle(.leftAtToolbarStart, now: 1) == nil)
        #expect(machine.state == .hidden)
        machine.handle(.playPause(focusInToolbar: false), now: 2)
        #expect(machine.handle(.leftAtToolbarStart, now: 3) == .sidebar)
        #expect(machine.state == .expandedWithSidebar)
        #expect(machine.raisedBy == .playPause, "what raised the toolbar still says how Back closes it")
        // In the open sidebar there is nothing more to open.
        #expect(machine.handle(.leftAtToolbarStart, now: 4) == nil)
        #expect(machine.handle(.back, now: 5) == .sidebarButton)
        #expect(machine.state == .expanded)
        var start = ToolbarMachine(hasSidebar: true)
        start.handle(.startPage(true), now: 0)
        #expect(start.handle(.leftAtToolbarStart, now: 1) == .sidebar)
        #expect(start.state == .expandedWithSidebar)
        #expect(start.handle(.back, now: 2) == .sidebarButton)
        #expect(start.state == .expanded)
        // Without a sidebar there is nothing to open.
        var plain = ToolbarMachine(hasSidebar: false)
        plain.handle(.startPage(true), now: 0)
        #expect(plain.handle(.leftAtToolbarStart, now: 1) == nil)
        #expect(plain.state == .expanded)
    }

    @Test("Closing the current tab from the sidebar keeps it open, whichever kind of tab is shown next")
    func closingTheCurrentTabKeepsTheSidebar() {
        // The start page's tab closed, a page's tab shown: the sidebar and its toolbar stay.
        var start = ToolbarMachine(hasSidebar: true)
        start.handle(.startPage(true), now: 0)
        start.handle(.sidebarButton, now: 1)
        #expect(start.handle(.startPage(false), now: 2) == nil)
        #expect(start.state == .expandedWithSidebar)
        // A page's tab closed, a start page shown.
        var page = ToolbarMachine(hasSidebar: true)
        page.handle(.startPage(false), now: 0)
        page.handle(.playPause(focusInToolbar: false), now: 1)
        page.handle(.playPause(focusInToolbar: true), now: 2)
        #expect(page.handle(.startPage(true), now: 3) == nil)
        #expect(page.state == .expandedWithSidebar)
        // Closed later, the sidebar's last step leaves the toolbar up on the start page.
        #expect(page.handle(.playPause(focusInToolbar: false), now: 4) == .page)
        #expect(page.state == .expanded)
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

    @Test(
        "Right from a lower sidebar row closes the sidebar and the toolbar raised with it; on the start page the toolbar stays"
    )
    func rightFromSidebar() {
        var machine = ToolbarMachine(hasSidebar: true)
        machine.handle(.startPage(false), now: 0)
        machine.handle(.leftAtEdge, now: 1)
        #expect(machine.handle(.rightFromSidebar, now: 2) == .page)
        #expect(machine.state == .hidden)
        #expect(machine.raisedBy == nil)
        // Only the open sidebar closes this way: Right in the toolbar alone moves along it.
        machine.handle(.playPause(focusInToolbar: false), now: 3)
        #expect(machine.handle(.rightFromSidebar, now: 4) == nil)
        #expect(machine.state == .expanded)
        var start = ToolbarMachine(hasSidebar: true)
        start.handle(.startPage(true), now: 0)
        start.handle(.playPause(focusInToolbar: true), now: 1)
        #expect(start.handle(.rightFromSidebar, now: 2) == .page)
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

    // MARK: Favourites as web apps (C32)

    /// A favourite opened as an app fills the screen: the pill would put the browser back over it at
    /// every load, which is the chrome the viewer asked to be rid of.
    @Test("Over a web app no pill comes, neither while it loads nor when it changes site or page")
    func webAppHasNoPill() {
        var machine = page(loading: true)
        #expect(machine.state == .pill)
        machine.handle(.webApp(true), now: 0)
        #expect(machine.state == .hidden, "the app's first load takes the pill away at once")
        machine.handle(.loadFinished, now: 1)
        machine.handle(.siteChanged, now: 1)
        machine.handle(.loadStarted, now: 2)
        #expect(machine.state == .hidden)
        // The tab leaves the app's site: the pill is back, so another site never looks like the app.
        machine.handle(.webApp(false), now: 3)
        machine.handle(.loadFinished, now: 3)
        #expect(machine.state == .pill)
    }

    /// Back on the first page and Play/Pause stay the ways to the toolbar (DESIGN.md's rules), and a
    /// second Back after the first still leaves the app. Up at the top and Left at the edge do not
    /// raise anything: a web app's own menus sit at those edges.
    @Test("A web app raises the toolbar on Play/Pause and Back, never on Up at the top or Left at the edge")
    func webAppRaises() {
        var machine = ToolbarMachine(hasSidebar: true)
        machine.handle(.startPage(false), now: 0)
        machine.handle(.webApp(true), now: 0)
        #expect(machine.handle(.upAtTop, now: 1) == nil)
        #expect(machine.handle(.leftAtEdge, now: 1) == nil)
        #expect(machine.state == .hidden)
        #expect(machine.handle(.backOnFirstPage, now: 2) == .address)
        #expect(machine.raisedBy == .back)
        #expect(machine.handle(.down, now: 3) == .page)
        #expect(machine.state == .hidden, "back to the app, with no pill")
        #expect(machine.handle(.playPause(focusInToolbar: false), now: 4) == .address)
        // Inside the raised toolbar the sidebar still opens: only the page's own edges are the app's.
        #expect(machine.handle(.leftAtToolbarStart, now: 5) == .sidebar)
    }
}
