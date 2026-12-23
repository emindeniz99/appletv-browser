import BrowserCore
import CoreGraphics
import Testing

/// Smart focus's rules: which element the ring moves to, when the page scrolls instead, where it
/// scrolls to, and how swipes become moves. A wrong pick here is the ring jumping somewhere the
/// user did not point, which on a TV means pressing back and forth to undo it.
@Suite struct LinkNavigationTests {
    private let screen = CGRect(x: 0, y: 0, width: 960, height: 540)

    /// A 3 × 3 grid of 100 × 40 boxes, 20 apart, row-major: index = row × 3 + column.
    private var grid: [CGRect] {
        (0..<3).flatMap { row in
            (0..<3).map { column in CGRect(x: 100 + column * 120, y: 100 + row * 60, width: 100, height: 40) }
        }
    }

    private func step(_ from: CGRect, _ direction: LinkDirection, _ candidates: [CGRect], skip: Int? = nil)
        -> LinkNavigation.Step
    {
        LinkNavigation.step(from: from, direction: direction, candidates: candidates, viewport: screen, skip: skip)
    }

    @Test("A target inside the ring's element is reached by the arrow toward it, when nothing outside lies that way")
    func nestedTarget() {
        // A modal's panel is one big link with a small close button in its top-right corner, inside
        // the link's box (owner's trial, 2026-11-14): no arrow ever reached the button.
        let panel = CGRect(x: 160, y: 90, width: 636, height: 360)
        let close = CGRect(x: 760, y: 95, width: 23, height: 23)
        #expect(step(panel, .up, [panel, close], skip: 0) == .focus(1))
        #expect(step(panel, .right, [panel, close], skip: 0) == .focus(1))
        #expect(step(panel, .down, [panel, close], skip: 0) == .scroll, "the button is not below the panel's middle")
        #expect(step(panel, .left, [panel, close], skip: 0) == .scroll)
        // And back: the panel lies down and left of the button's middle.
        #expect(step(close, .down, [panel, close], skip: 1) == .focus(0))
        #expect(step(close, .left, [panel, close], skip: 1) == .focus(0))
        // Something outside the panel that way still comes first: on a grid of cards with links
        // inside them, Down goes to the next card, not into this one.
        let below = CGRect(x: 160, y: 470, width: 300, height: 60)
        let inner = CGRect(x: 200, y: 400, width: 100, height: 30)
        #expect(step(panel, .down, [panel, inner, below], skip: 0) == .focus(2))
    }

    @Test("Down from links over a player's picture reaches the player before its controls below the middle")
    func playerHoldingLinks() {
        // A video page (second trial, 2026-11-15): a player box with two links at its top left and
        // a progress bar in its control row under the picture, all inside the box.
        let player = CGRect(x: 100, y: 50, width: 700, height: 470)
        let channel = CGRect(x: 120, y: 60, width: 90, height: 24)
        let title = CGRect(x: 230, y: 60, width: 160, height: 24)
        let bar = CGRect(x: 110, y: 470, width: 680, height: 20)
        let candidates = [player, channel, title, bar]
        let players = [true, false, false, false]
        func step(_ from: Int, _ direction: LinkDirection, players: [Bool]) -> LinkNavigation.Step {
            LinkNavigation.step(
                from: candidates[from], direction: direction, candidates: candidates, viewport: screen, skip: from,
                players: players)
        }
        #expect(step(1, .down, players: players) == .focus(0), "Down skipped the player for its progress bar")
        #expect(step(1, .down, players: [false, false, false, false]) == .focus(3), "before: the bar")
        #expect(step(0, .down, players: players) == .focus(3), "and on from the player, its bar")
        #expect(step(3, .up, players: players) == .focus(0), "Up from the bar reaches the player, as before")
        // Left and Right stay in the row of links.
        #expect(step(1, .right, players: players) == .focus(2))
        // A link between the origin and the player's middle comes first.
        let second = CGRect(x: 120, y: 120, width: 90, height: 24)
        #expect(
            LinkNavigation.step(
                from: channel, direction: .down, candidates: [player, channel, second], viewport: screen, skip: 1,
                players: [true, false, false]) == .focus(2))
        // A video inside a player box: Down from the video goes on to the bar, not out to the box.
        let video = CGRect(x: 100, y: 50, width: 700, height: 400)
        #expect(
            LinkNavigation.step(
                from: video, direction: .down, candidates: [player, video, bar], viewport: screen, skip: 1,
                players: [true, true, false]) == .focus(2))
    }

    @Test("A card is no player: Down from a link inside it still goes to the next card")
    func cardIsNoPlayer() {
        let card = CGRect(x: 100, y: 100, width: 300, height: 200)
        let link = CGRect(x: 120, y: 120, width: 60, height: 20)
        let more = CGRect(x: 120, y: 260, width: 60, height: 20)
        let next = CGRect(x: 100, y: 320, width: 300, height: 200)
        #expect(
            LinkNavigation.step(
                from: link, direction: .down, candidates: [card, link, more, next], viewport: screen, skip: 1,
                players: [false, false, false, false]) == .focus(2), "the card's own lower link comes next")
    }

    @Test("What took an element's place overlaps it by half their joint area; a small link where it was does not")
    func replacement() {
        let poster = CGRect(x: 70, y: 40, width: 1000, height: 560)
        let player = CGRect(x: 70, y: 42, width: 1000, height: 562)
        let corner = CGRect(x: 80, y: 50, width: 100, height: 30)
        #expect(LinkNavigation.replacement(of: poster, candidates: [corner, player]) == 1)
        #expect(LinkNavigation.replacement(of: poster, candidates: [corner]) == nil)
        #expect(LinkNavigation.replacement(of: poster, candidates: []) == nil)
    }

    /// The walkthrough's YouTube search: Select on the search button, the site put its search bar
    /// there, and the highlight was gone until a second Select. The bar is far wider than the
    /// button, so `replacement`'s half of the joint area never matched it.
    @Test("After the clicked element went away, the highlight goes to what lies under the click")
    func successorUnderTheClick() {
        let button = CGRect(x: 1700, y: 20, width: 60, height: 60)
        let bar = CGRect(x: 120, y: 20, width: 1680, height: 60)
        let clear = CGRect(x: 1720, y: 30, width: 40, height: 40)
        let nearby = CGRect(x: 1600, y: 100, width: 80, height: 40)
        #expect(LinkNavigation.replacement(of: button, candidates: [bar]) == nil, "the old rule found nothing")
        #expect(LinkNavigation.successor(of: button, candidates: [nearby, bar], visible: [true, true]) == 1)
        #expect(
            LinkNavigation.successor(of: button, candidates: [bar, clear], visible: [true, true]) == 1,
            "the smallest under the spot: the bar's own clear button")
        #expect(
            LinkNavigation.successor(of: button, candidates: [nearby], visible: [true]) == nil,
            "a link beside the spot is not where the click went")
        #expect(LinkNavigation.successor(of: button, candidates: [bar], visible: [false]) == nil, "not one hidden")
    }

    /// The new-user walkthrough's YouTube search (2026-12-17): Select on the search box, the site
    /// hid it and opened a search bar at the top of the page with its field focused. Nothing lay
    /// under the box's middle any more, so the highlight was gone and two more Selects reached
    /// the prompt.
    @Test("After the clicked element went away, the highlight goes to the field the page focused")
    func focusTakenAfterTheClick() {
        let box = CGRect(x: 130, y: 170, width: 700, height: 40)
        let bar = CGRect(x: 110, y: 5, width: 730, height: 32)
        let back = CGRect(x: 80, y: 5, width: 25, height: 32)
        #expect(LinkNavigation.successor(of: box, candidates: [back, bar], visible: [true, true]) == nil)
        #expect(LinkNavigation.focusTaken(focused: [false, true], visible: [true, true]) == 1)
        #expect(LinkNavigation.focusTaken(focused: [false, false], visible: [true, true]) == nil, "no focus moved")
        #expect(LinkNavigation.focusTaken(focused: [false, true], visible: [true, false]) == nil, "not one hidden")
    }

    /// YouTube's mobile home page as the simulator measured it (2026-12-17, CSS pixels of a
    /// 1097 × 617 viewport): Explore, the wide search box and the microphone in one row under the
    /// site's logo. The walkthrough saw Right from Explore ring the microphone; one Right moves one
    /// step, and only a Right held past `linkRepeatDelay` walks on to the microphone
    /// (docs/bugs/2026-12-17-youtube-right-skips-search-box.md).
    @Test("In a row of a small button, a wide field and a small button each arrow moves one step")
    func youTubeSearchRow() {
        let view = CGRect(x: 0, y: 0, width: 1097, height: 617)
        let home = CGRect(x: 80, y: 0, width: 117, height: 48)
        let explore = CGRect(x: 103, y: 195, width: 40, height: 40)
        let box = CGRect(x: 151, y: 195, width: 795, height: 40)
        let voice = CGRect(x: 954, y: 195, width: 40, height: 40)
        let row = [home, explore, box, voice]
        func step(_ from: Int, _ direction: LinkDirection) -> LinkNavigation.Step {
            LinkNavigation.step(from: row[from], direction: direction, candidates: row, viewport: view, skip: from)
        }
        #expect(step(1, .right) == .focus(2), "Right from Explore skipped the search box")
        #expect(step(2, .right) == .focus(3))
        #expect(step(3, .left) == .focus(2))
        #expect(step(2, .left) == .focus(1))
        // Down from the logo lands in the row, on Explore or the box (their scores differ by less
        // than a pixel), never on the microphone.
        #expect([.focus(1), .focus(2)].contains(step(0, .down)))
    }

    @Test("A highlight the page moved takes Select only once it has shown for half a second")
    func movedRingSettles() {
        #expect(LinkNavigation.selectActs(movedAt: nil, now: 10))
        #expect(!LinkNavigation.selectActs(movedAt: 10, now: 10.2), "pressed before the move could be seen")
        #expect(LinkNavigation.selectActs(movedAt: 10, now: 10.5))
    }

    @Test("What an element holds, and where the ring starts in a modal")
    func containedAndModalStart() {
        let player = CGRect(x: 0, y: 0, width: 600, height: 340)
        let play = CGRect(x: 270, y: 140, width: 60, height: 60)
        let outside = CGRect(x: 0, y: 400, width: 60, height: 30)
        #expect(LinkNavigation.contained(in: player, candidates: [player, play, outside], skip: 0) == [1])
        // What the player holds now that it did not before: Play, not its video, nor a box that
        // moved by a point.
        let video = CGRect(x: 0, y: 0, width: 600, height: 300)
        #expect(LinkNavigation.added([video, play], since: [video.offsetBy(dx: 1, dy: 0)]) == [1])
        #expect(LinkNavigation.added([video], since: [video]).isEmpty)
        #expect(LinkNavigation.modalStart(autofocus: [false, true, false], visible: [true, true, true]) == 1)
        #expect(LinkNavigation.modalStart(autofocus: [false, false], visible: [false, true]) == 1, "the first shown")
        #expect(LinkNavigation.modalStart(autofocus: [true, false], visible: [false, true]) == 1, "not one hidden")
        #expect(LinkNavigation.modalStart(autofocus: [], visible: []) == nil)
    }

    @Test("In a grid each arrow goes to the neighbour on that side")
    func gridNeighbours() {
        let cells = grid
        #expect(step(cells[4], .right, cells, skip: 4) == .focus(5))
        #expect(step(cells[4], .left, cells, skip: 4) == .focus(3))
        #expect(step(cells[4], .up, cells, skip: 4) == .focus(1))
        #expect(step(cells[4], .down, cells, skip: 4) == .focus(7))
        #expect(step(cells[0], .down, cells, skip: 0) == .focus(3))
    }

    @Test("Past the grid's edge there is nothing that way: the page scrolls")
    func gridEdge() {
        let cells = grid
        #expect(step(cells[2], .right, cells, skip: 2) == .scroll)
        #expect(step(cells[6], .down, cells, skip: 6) == .scroll)
    }

    @Test("Inline links on one line a pixel or two apart are neighbours, not the line below")
    func sameLine() {
        let a = CGRect(x: 100, y: 200, width: 80, height: 20)
        let b = CGRect(x: 190, y: 202, width: 80, height: 20)
        let below = CGRect(x: 100, y: 240, width: 80, height: 20)
        #expect(step(a, .down, [b, below]) == .focus(1))
        #expect(step(a, .right, [b, below]) == .focus(0))
    }

    @Test("Right keeps to the row even when a box in the next row is nearer")
    func rightStaysInRow() {
        let origin = CGRect(x: 0, y: 100, width: 100, height: 40)
        let sameRowFar = CGRect(x: 400, y: 100, width: 100, height: 40)
        let nextRowNear = CGRect(x: 120, y: 160, width: 100, height: 40)
        #expect(step(origin, .right, [nextRowNear, sameRowFar]) == .focus(1))
    }

    @Test("Right at the end of a line goes to the next row, never to a link half a screen up")
    func sidewaysReach() {
        // A reply's header line low on a 540-high screen, the site's login link at the top right.
        let collapse = CGRect(x: 500, y: 400, width: 30, height: 16)
        let login = CGRect(x: 900, y: 10, width: 50, height: 16)
        #expect(step(collapse, .right, [login]) == .scroll, "Right scrolled the page up to the login link")
        // A link in the row just below is still in reach.
        let nextRow = CGRect(x: 600, y: 430, width: 80, height: 16)
        #expect(step(collapse, .right, [login, nextRow]) == .focus(1))
        // A quarter of the screen (135) is the reach: a gap of 130 is in, 140 out.
        let tall = CGRect(x: 500, y: 0, width: 30, height: 270)
        #expect(step(tall, .right, [CGRect(x: 600, y: 400, width: 80, height: 16)]) == .focus(0))
        let far = CGRect(x: 600, y: 410, width: 80, height: 16)
        #expect(step(tall, .right, [far]) == .scroll)
    }

    @Test("Down prefers the box straight below over one beside it at the same height")
    func downPrefersStraight() {
        let origin = CGRect(x: 100, y: 100, width: 100, height: 40)
        let straight = CGRect(x: 100, y: 160, width: 100, height: 40)
        let beside = CGRect(x: 260, y: 160, width: 100, height: 40)
        #expect(step(origin, .down, [beside, straight]) == .focus(1))
    }

    @Test("A card that holds the ring's link is not 'below' it; it is reached only when nothing else is that way")
    func containerIsNotBelow() {
        let link = CGRect(x: 120, y: 120, width: 60, height: 20)
        let card = CGRect(x: 100, y: 100, width: 300, height: 200)
        #expect(LinkNavigation.distance(from: link, to: card, .down) == nil)
        let next = CGRect(x: 100, y: 320, width: 300, height: 200)
        #expect(step(link, .down, [card, next]) == .focus(1), "Down went into the card, not to the next one")
        // Nothing else below: the card's middle lies below the link's (`nestedStep`), and Up from
        // the card's middle does not lead back into it.
        #expect(step(link, .down, [card]) == .focus(0))
        #expect(step(link, .up, [card]) == .scroll)
    }

    @Test("From the hidden pointer's point (no ring yet) the arrows still find the nearest box that way")
    func fromPoint() {
        let point = CGRect(x: 300, y: 270, width: 0, height: 0)
        let above = CGRect(x: 280, y: 100, width: 100, height: 40)
        let below = CGRect(x: 280, y: 400, width: 100, height: 40)
        #expect(step(point, .down, [above, below]) == .focus(1))
        #expect(step(point, .up, [above, below]) == .focus(0))
    }

    @Test("A link just past the bottom edge is reached; one far below makes the page scroll first")
    func farCandidates() {
        let origin = CGRect(x: 100, y: 480, width: 100, height: 40)
        let justBelow = CGRect(x: 100, y: 560, width: 100, height: 40)
        let farBelow = CGRect(x: 100, y: 540 + 300, width: 100, height: 40)
        #expect(step(origin, .down, [justBelow]) == .focus(0))
        // 300 points past a 540-point screen's edge is more than half a screen: show the text between.
        #expect(step(origin, .down, [farBelow]) == .scroll)
    }

    /// A player keeps its play button in its own middle. A video that ran past the screen's foot was
    /// pressed in the middle of what showed of it, beside the button, and stayed paused.
    @Test("Select aims at an element's own middle, and at the part on screen only without it")
    func aim() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let video = CGRect(x: 145, y: 270, width: 1600, height: 900)
        #expect(LinkNavigation.aim(at: video, screen: screen) == CGPoint(x: 945, y: 720))
        // Its middle is under the foot too: the part that shows.
        let low = CGRect(x: 145, y: 880, width: 1600, height: 900)
        #expect(LinkNavigation.aim(at: low, screen: screen) == CGPoint(x: 945, y: 980))
        #expect(LinkNavigation.aim(at: video.offsetBy(dx: 0, dy: 900), screen: screen) == nil)
    }

    @Test("The start is the visible candidate nearest the pointer; ones off screen or under a bar are skipped")
    func nearest() {
        let rects = [
            CGRect(x: 0, y: 0, width: 50, height: 20), CGRect(x: 400, y: 260, width: 50, height: 20),
            CGRect(x: 420, y: 250, width: 50, height: 20),
        ]
        #expect(
            LinkNavigation.nearest(to: CGPoint(x: 430, y: 265), candidates: rects, visible: [true, true, true]) == 1)
        #expect(
            LinkNavigation.nearest(to: CGPoint(x: 430, y: 265), candidates: rects, visible: [true, false, false]) == 0)
        #expect(LinkNavigation.nearest(to: .zero, candidates: rects, visible: [false, false, false]) == nil)
    }

    @Test("The ring is kept in the middle band: a fifth of the height off the top and bottom")
    func safeArea() {
        let safe = LinkNavigation.safeArea(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(safe.minY == 216 && safe.maxY == 864)
        #expect(abs(safe.minX - 115.2) < 0.001)
    }

    @Test("The page scrolls only as far as needed, and a box taller than the band shows its top")
    func revealDelta() {
        let safe = CGRect(x: 100, y: 200, width: 1700, height: 600)
        #expect(LinkNavigation.revealDelta(rect: CGRect(x: 300, y: 300, width: 100, height: 40), safe: safe) == .zero)
        #expect(
            LinkNavigation.revealDelta(rect: CGRect(x: 300, y: 900, width: 100, height: 40), safe: safe)
                == CGPoint(x: 0, y: 140))
        #expect(
            LinkNavigation.revealDelta(rect: CGRect(x: 300, y: 50, width: 100, height: 40), safe: safe)
                == CGPoint(x: 0, y: -150))
        // 900 tall: its top goes to the band's top, not its bottom to the band's bottom.
        #expect(
            LinkNavigation.revealDelta(rect: CGRect(x: 300, y: 700, width: 100, height: 900), safe: safe)
                == CGPoint(x: 0, y: 500))
    }
}

@Suite struct LinkSwipeTests {
    @Test("A swipe of a fifth of the surface is one move; a long one is several")
    func steps() {
        var swipe = LinkSwipe()
        swipe.begin()
        #expect(swipe.move(dx: 0, dy: 200) == nil)
        #expect(swipe.move(dx: 0, dy: 70) == .down)
        var moves: [LinkDirection] = []
        for _ in 0..<12 { if let move = swipe.move(dx: -50, dy: 0) { moves.append(move) } }
        #expect(moves == [.left, .left])
    }

    @Test("A diagonal brush moves nothing, and a new touch starts from zero")
    func diagonalAndReset() {
        var swipe = LinkSwipe()
        #expect(swipe.move(dx: 200, dy: 200) == nil)
        #expect(swipe.move(dx: 100, dy: 100) == nil)
        swipe.begin()
        #expect(swipe.move(dx: 0, dy: -259) == nil)
        #expect(swipe.move(dx: 0, dy: -1) == .up)
    }
}

@Suite struct LinkTargetsTests {
    @Test("The page's answer is read, items of no size dropped and the ring's index kept on its element")
    func parse() throws {
        let json = """
            {"vw":980,"vh":551,"sx":0,"sy":1200,"cur":2,
             "items":[{"l":10,"t":20,"r":110,"b":60,"k":"l"},{"l":5,"t":5,"r":5,"b":9},
                      {"l":10,"t":600,"r":110,"b":640,"o":1,"k":"f"}],
             "frames":[{"path":"0","l":300,"t":100,"w":600,"h":300},{"path":"0);alert(1","l":0,"t":0,"w":10,"h":10}]}
            """
        let targets = try #require(LinkTargets(json: json))
        #expect(targets.viewport == CGSize(width: 980, height: 551))
        #expect(targets.scroll == CGPoint(x: 0, y: 1200))
        #expect(targets.items.count == 2)
        #expect(
            targets.items[1]
                == LinkTargets.Item(rect: CGRect(x: 10, y: 600, width: 100, height: 40), isHidden: true, kind: "f"))
        // Item 2 of the answer is item 1 here, since the empty one went.
        #expect(targets.current == 1)
        // A frame path is pasted into the frame's script, so only a real path passes.
        #expect(targets.frames == [LinkTargets.Frame(path: "0", box: CGRect(x: 300, y: 100, width: 600, height: 300))])
        #expect(LinkTargets(json: #"{"kind":"wrongFrame"}"#) == nil)
        #expect(LinkTargets(json: nil) == nil)
        // Drawn surfaces come with the answer; one of no size is dropped, and an answer without
        // them (an older frame script) has none.
        let drawn = try #require(
            LinkTargets(
                json:
                    #"{"vw":980,"vh":551,"items":[],"pics":[{"l":10,"t":20,"r":410,"b":220},{"l":5,"t":5,"r":5,"b":9}]}"#
            ))
        #expect(drawn.pictures == [CGRect(x: 10, y: 20, width: 400, height: 200)])
        #expect(targets.pictures.isEmpty)
    }

    @Test("Select's hover marks are read: the targets that appeared, and the trigger kept on its element")
    func hoverMarks() throws {
        let json = """
            {"vw":980,"vh":551,"cur":0,"trig":2,
             "items":[{"l":5,"t":5,"r":5,"b":9},{"l":10,"t":20,"r":110,"b":60},
                      {"l":10,"t":60,"r":110,"b":100},{"l":10,"t":100,"r":110,"b":140,"a":1}]}
            """
        let targets = try #require(LinkTargets(json: json))
        #expect(targets.items.map(\.appeared) == [false, false, true])
        // Item 2 of the answer is item 1 here, since the empty one went; -1 or none is no trigger.
        #expect(targets.trigger == 1)
        #expect(LinkTargets(json: #"{"vw":980,"vh":551,"trig":-1,"items":[]}"#)?.trigger == nil)
    }

    @Test("Players, the page's autofocus and focus, and a modal over the ring's element are read")
    func playerAndModalFlags() throws {
        let targets = try #require(
            LinkTargets(
                json:
                    #"{"vw":980,"vh":551,"items":[{"l":0,"t":0,"r":9,"b":9,"k":"m"},{"l":0,"t":0,"r":9,"b":9,"af":1,"fo":1}]}"#
            ))
        #expect(targets.items.map(\.isPlayer) == [true, false])
        #expect(targets.items.map(\.isAutofocus) == [false, true])
        #expect(targets.items.map(\.isFocused) == [false, true])
        let reveal = try #require(LinkReveal(json: #"{"l":1,"t":2,"r":11,"b":22,"n":"","m":1,"out":1}"#))
        #expect(reveal.isPlayer && reveal.isOutsideModal)
        let plain = try #require(LinkReveal(json: #"{"l":1,"t":2,"r":11,"b":22,"n":"Row"}"#))
        #expect(!plain.isPlayer && !plain.isOutsideModal)
    }

    @Test("A frame's boxes map into the page through the frame's box and its scale")
    func mapThroughFrame() {
        // A frame 400 CSS pixels wide shown 600 wide (page zoom 150%) at (300, 100).
        let mapped = LinkTargets.map(
            CGRect(x: 20, y: 40, width: 100, height: 20), fromFrameOf: 400,
            into: CGRect(x: 300, y: 100, width: 600, height: 300))
        #expect(mapped == CGRect(x: 330, y: 160, width: 150, height: 30))
    }

    @Test("The reveal answer gives the box, scroll and name; an empty answer means the element is gone")
    func reveal() throws {
        let reveal = try #require(
            LinkReveal(json: #"{"l":1,"t":2,"r":11,"b":22,"sx":0,"sy":300,"vw":980,"n":"Row 2"}"#))
        #expect(reveal.rect == CGRect(x: 1, y: 2, width: 10, height: 20))
        #expect(reveal.scroll.y == 300 && reveal.viewportWidth == 980 && reveal.name == "Row 2")
        #expect(LinkReveal(json: "") == nil)
    }

    @Test("The answer carries the element's corner as a share of its side; none, or nonsense, is nil")
    func revealCorner() throws {
        let rounded = try #require(LinkReveal(json: #"{"l":0,"t":0,"r":100,"b":40,"n":"Go","rr":0.25}"#))
        #expect(rounded.cornerShare == 0.25)
        // An older script's answer has no shape: the ring keeps its own corner.
        let plain = try #require(LinkReveal(json: #"{"l":0,"t":0,"r":100,"b":40,"n":"Go"}"#))
        #expect(plain.cornerShare == nil)
        let huge = try #require(LinkReveal(json: #"{"l":0,"t":0,"r":100,"b":40,"rr":9}"#))
        #expect(huge.cornerShare == 0.5, "a corner is never more than half the side, a pill")
        let negative = try #require(LinkReveal(json: #"{"l":0,"t":0,"r":100,"b":40,"rr":-1}"#))
        #expect(negative.cornerShare == nil)
    }

    @Test("The highlight is concentric with its element: the element's corner plus the room round it")
    func ringCorner() {
        // A square link: the ring is as round as the room it leaves, no rounder.
        #expect(
            LinkNavigation.ringCorner(share: 0, size: CGSize(width: 200, height: 40), padding: 6, fallback: 12) == 6)
        // A pill button 40 high: its corner is 20, the ring's 26, a pill around a pill.
        #expect(
            LinkNavigation.ringCorner(share: 0.5, size: CGSize(width: 200, height: 40), padding: 6, fallback: 12) == 26)
        // A card with a corner of a tenth of its 300-point side, shown at the page's zoom.
        #expect(
            LinkNavigation.ringCorner(share: 0.1, size: CGSize(width: 400, height: 300), padding: 6, fallback: 12) == 36
        )
        #expect(
            LinkNavigation.ringCorner(share: nil, size: CGSize(width: 200, height: 40), padding: 6, fallback: 12) == 12,
            "no shape from the page keeps the ring's own corner")
    }

    @Test("Nothing that way scrolls the page by the arrows' jump: most of a screen down, half across")
    func scrollShareWhenNothingThatWay() {
        #expect(LinkNavigation.scrollShare(.down) == CGPoint(x: 0, y: 0.6))
        #expect(LinkNavigation.scrollShare(.up) == CGPoint(x: 0, y: -0.6))
        #expect(LinkNavigation.scrollShare(.left) == CGPoint(x: -0.5, y: 0))
        #expect(LinkNavigation.scrollShare(.right) == CGPoint(x: 0.5, y: 0))
        // Less than a screen, so a line of text between two distant links is on screen once.
        for direction in LinkDirection.allCases {
            let share = LinkNavigation.scrollShare(direction)
            #expect(abs(share.x) < 1 && abs(share.y) < 1)
        }
    }
}
