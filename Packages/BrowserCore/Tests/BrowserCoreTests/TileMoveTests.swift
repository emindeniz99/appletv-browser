import BrowserCore
import Foundation
import Testing

/// Move on the start page's Favorites and in Bookmarks (DESIGN.md, Edit in place). The owner asked
/// for the Apple TV Home Screen's feel: the arrows carry the held tile one cell across the grid and
/// its rows, and nothing moves at an edge. The grid here is the start page's: six to a row.
@Suite struct TileMoveTests {
    private func target(_ position: Int, _ heading: TileMove.Heading, columns: Int = 6, count: Int = 10) -> Int? {
        TileMove.target(from: position, heading: heading, columns: columns, count: count)
    }

    @Test("Left and Right move one cell within the row")
    func sideways() {
        #expect(target(2, .left) == 1)
        #expect(target(2, .right) == 3)
        #expect(target(7, .left) == 6)
        #expect(target(7, .right) == 8)
    }

    @Test("Left and Right stop at the row's ends, as focus does; they never wrap to the next row")
    func rowEdges() {
        #expect(target(0, .left) == nil)
        #expect(target(5, .right) == nil, "the last column of the first row does not wrap to the second")
        #expect(target(6, .left) == nil, "the first column of the second row does not wrap to the first")
        #expect(target(9, .right) == nil, "the last tile of a short row has nothing to its right")
    }

    @Test("Up and Down move a whole row, across rows")
    func acrossRows() {
        #expect(target(1, .down) == 7)
        #expect(target(7, .up) == 1)
        #expect(target(3, .down) == 9)
    }

    @Test("Down onto a shorter last row lands on its last tile; past the top or the last row nothing moves")
    func rowsEdges() {
        // Ten tiles: the second row holds four (6 to 9), so column 5 has nothing straight below.
        #expect(target(5, .down) == 9)
        #expect(target(4, .down) == 9)
        #expect(target(2, .up) == nil)
        #expect(target(8, .down) == nil)
        #expect(target(4, .down, count: 6) == nil, "one row: Down has nowhere to go")
    }

    @Test("The accessibility sizes' four columns are a different grid, not six squeezed")
    func fourColumns() {
        #expect(target(3, .right, columns: 4) == nil)
        #expect(target(3, .down, columns: 4) == 7)
        #expect(target(9, .up, columns: 4) == 5)
    }

    @Test("A lone tile or a place outside the grid moves nowhere")
    func nothingToMove() {
        #expect(target(0, .right, count: 1) == nil)
        #expect(target(12, .left) == nil)
        #expect(target(-1, .right) == nil)
        #expect(TileMove.target(from: 0, heading: .right, columns: 0, count: 4) == nil)
    }

    @Test("VoiceOver's Move Left and Move Right step through reading order, across rows, and stop at the ends")
    func readingOrderSteps() {
        #expect(
            TileMove.step(from: 6, by: -1, count: 10) == 5, "the second row's first tile goes to the first row's end")
        #expect(TileMove.step(from: 5, by: 1, count: 10) == 6)
        #expect(TileMove.step(from: 0, by: -1, count: 10) == nil)
        #expect(TileMove.step(from: 9, by: 1, count: 10) == nil)
    }

    @Test("A carry, then its way back, leaves the tile where it was lifted: the origin is kept to say so")
    func backToTheOrigin() throws {
        let move = TileMove(id: UUID(), origin: 7)
        let there = try #require(target(move.origin, .up))
        let back = try #require(target(there, .down))
        #expect(back == move.origin)
    }
}

/// The jiggle (DESIGN.md, Edit in place): small, quick and out of step between tiles, and still
/// under Reduce Motion.
@Suite struct TileJiggleTests {
    @Test("It turns about 2 degrees either way and shakes 1 point, no more")
    func amplitude() {
        var largest = 0.0
        for step in 0..<1000 {
            let pose = TileJiggle.pose(at: Double(step) / 1000, phase: 0, reduceMotion: false)
            largest = max(largest, abs(pose.angle))
            #expect(abs(pose.x) <= 1 && abs(pose.y) <= 1)
        }
        #expect(abs(largest * 180 / .pi - 2.02) < 0.05)
    }

    @Test("A cycle is a quarter of a second and repeats")
    func period() {
        for time in [0.0, 0.03, 0.11, 0.2] {
            let first = TileJiggle.pose(at: time, phase: 0, reduceMotion: false)
            let next = TileJiggle.pose(at: time + TileJiggle.period, phase: 0, reduceMotion: false)
            #expect(abs(first.angle - next.angle) < 1e-9 && abs(first.x - next.x) < 1e-9)
        }
        #expect(TileJiggle.pose(at: 0.125, phase: 0, reduceMotion: false).angle > 0)
        #expect(TileJiggle.pose(at: 0, phase: 0, reduceMotion: false).angle < 0)
    }

    @Test("Tiles start at their own point in the cycle, fixed per tile, so they do not move in step")
    func phases() {
        let ids = (0..<40).map { _ in UUID() }
        let phases = ids.map(TileJiggle.phase(for:))
        #expect(phases.allSatisfy { (0...0.24).contains($0) })
        #expect(Set(phases).count > 5)
        #expect(ids.map(TileJiggle.phase(for:)) == phases, "a redraw must not restart a tile's cycle")
    }

    @Test("Under Reduce Motion nothing turns or shakes")
    func reduceMotion() {
        for time in [0.0, 0.07, 0.19] {
            let pose = TileJiggle.pose(at: time, phase: 0.1, reduceMotion: true)
            #expect(pose.angle == 0 && pose.x == 0 && pose.y == 0)
        }
    }
}
