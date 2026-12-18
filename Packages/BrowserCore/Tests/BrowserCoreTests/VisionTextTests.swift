import BrowserCore
import CoreGraphics
import Foundation
import Testing

/// Text in Pictures (`VisionText`): Vision reads labels off a snapshot of the page, and smart
/// focus offers them as targets. A box mapped the wrong way puts the highlight and the click on
/// the wrong place; a line kept that the page already offers, or a sentence, adds a stop that
/// does nothing; a reading kept after the page moved clicks where the text no longer is.
@Suite struct VisionTextTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private func line(
        _ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 120, _ h: CGFloat = 40, conf: Float = 1
    )
        -> VisionText.Line
    {
        VisionText.Line(text: text, rect: CGRect(x: x, y: y, width: w, height: h), confidence: conf)
    }

    @Test("Vision's boxes, shares of the image from its bottom left, land on the view from its top left")
    func viewRect() {
        let rect = VisionText.viewRect(normalized: CGRect(x: 0.1, y: 0.8, width: 0.2, height: 0.1), in: screen)
        #expect(rect.minX.isApproximately(192))
        #expect(rect.minY.isApproximately(108), "a box near the image's top is near the screen's top")
        #expect(rect.width.isApproximately(384))
        #expect(rect.height.isApproximately(108))
        // The measured canvas page: "Play" clicked at the middle of its mapped box (2026-11-16).
        let offset = VisionText.viewRect(
            normalized: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
            in: CGRect(x: 100, y: 50, width: 800, height: 400))
        #expect(offset == CGRect(x: 500, y: 250, width: 400, height: 200))
    }

    @Test("Labels drawn in a picture become targets, in reading order, with room for the highlight")
    func keepsLabels() {
        let canvas = CGRect(x: 100, y: 200, width: 900, height: 700)
        let kept = VisionText.targets(
            [line("Options", 200, 500), line("Play", 200, 400), line(" Quit ", 600, 400)], pictures: [canvas],
            reachable: [], screen: screen)
        #expect(kept.map(\.text) == ["Play", "Quit", "Options"], "row by row, left to right; spaces trimmed")
        #expect(kept[0].rect == CGRect(x: 190, y: 394, width: 140, height: 52))
    }

    @Test("Text outside the pictures, text a target already holds, sentences and noise are left out")
    func dropsTheRest() {
        let canvas = CGRect(x: 100, y: 200, width: 900, height: 700)
        let link = CGRect(x: 500, y: 600, width: 300, height: 60)
        let kept = VisionText.targets(
            [
                line("Vision", 100, 50),  // the page's heading, not in a picture
                line("All test pages", 520, 610),  // inside a link the page lists
                line("A paragraph of plain text with no links in it, so", 120, 700, 800),  // a sentence
                line("x", 300, 300, 8, 6),  // too small to be a label at a TV's distance
                line("Maybe", 300, 800, conf: 0.1),  // a guess
                line("Below", 300, 1100),  // off screen
                line("Play", 200, 400),
            ], pictures: [canvas], reachable: [link], screen: screen)
        #expect(kept.map(\.text) == ["Play"])
    }

    @Test("A reading holds only while the screen shows what was read, for ten seconds")
    func reading() {
        let tab = UUID()
        let url = URL(string: "https://example.com/game")
        var reading = VisionText.Reading(
            tab: tab, url: url, offset: CGPoint(x: 0, y: 300), zoom: 1.5, time: 100, lines: [line("Play", 1, 1)])
        #expect(reading.holds(tab: tab, url: url, offset: CGPoint(x: 0, y: 300.4), zoom: 1.5, time: 105))
        #expect(!reading.holds(tab: tab, url: url, offset: CGPoint(x: 0, y: 420), zoom: 1.5, time: 105), "scrolled")
        #expect(!reading.holds(tab: tab, url: url, offset: CGPoint(x: 0, y: 300), zoom: 1.75, time: 105), "zoomed")
        #expect(!reading.holds(tab: UUID(), url: url, offset: CGPoint(x: 0, y: 300), zoom: 1.5, time: 105))
        #expect(!reading.holds(tab: tab, url: nil, offset: CGPoint(x: 0, y: 300), zoom: 1.5, time: 105))
        // A page that writes its place into the fragment is still the page that was read; a new
        // path or query is another page.
        let fragment = URL(string: "https://example.com/game#level-2")
        #expect(reading.holds(tab: tab, url: fragment, offset: CGPoint(x: 0, y: 300), zoom: 1.5, time: 105))
        let query = URL(string: "https://example.com/game?level=2")
        #expect(!reading.holds(tab: tab, url: query, offset: CGPoint(x: 0, y: 300), zoom: 1.5, time: 105), "query")
        #expect(!reading.holds(tab: tab, url: url, offset: CGPoint(x: 0, y: 300), zoom: 1.5, time: 111), "too old")
        // After a click the next move reads again, while the highlight still clicks where it is.
        reading.expire()
        #expect(!reading.holds(tab: tab, url: url, offset: CGPoint(x: 0, y: 300), zoom: 1.5, time: 101))
        #expect(reading.shows(tab: tab, url: url, offset: CGPoint(x: 0, y: 300), zoom: 1.5))
    }

    @Test("A reading is paid for only when a picture of its own lies the way the arrow points")
    func worthReading() {
        let origin = CGRect(x: 100, y: 500, width: 200, height: 40)
        let canvas = CGRect(x: 50, y: 50, width: 600, height: 300)
        #expect(VisionText.worthReading(pictures: [canvas], reachable: [], from: origin, direction: .up))
        #expect(!VisionText.worthReading(pictures: [canvas], reachable: [], from: origin, direction: .down))
        #expect(!VisionText.worthReading(pictures: [], reachable: [], from: origin, direction: .up), "a page of text")
        // A photo inside its own link: smart focus reaches it already.
        let link = CGRect(x: 40, y: 40, width: 620, height: 340)
        #expect(!VisionText.worthReading(pictures: [canvas], reachable: [link], from: origin, direction: .up))
        // A small link over a corner of a game's canvas does not make the canvas the link's.
        let corner = CGRect(x: 50, y: 50, width: 100, height: 40)
        #expect(VisionText.worthReading(pictures: [canvas], reachable: [corner], from: origin, direction: .up))
        // On a drawn label, a move within its picture.
        let onLabel = CGRect(x: 100, y: 100, width: 100, height: 40)
        #expect(VisionText.worthReading(pictures: [canvas], reachable: [], from: onLabel, direction: .down))
        // A player's picture between the highlight and the link under the player comes first; a
        // picture beyond the next link waits until the link is passed.
        let top = CGRect(x: 100, y: 0, width: 200, height: 40)
        let under = CGRect(x: 100, y: 400, width: 200, height: 40)
        #expect(VisionText.worthReading(pictures: [canvas], reachable: [], from: top, direction: .down, before: under))
        let between = CGRect(x: 100, y: 45, width: 200, height: 4)
        #expect(
            !VisionText.worthReading(pictures: [canvas], reachable: [], from: top, direction: .down, before: between))
        // Select with no highlight: any picture of its own on screen.
        #expect(VisionText.worthReading(pictures: [canvas], reachable: [], from: .zero, direction: nil))
        #expect(!VisionText.worthReading(pictures: [canvas], reachable: [link], from: .zero, direction: nil))
    }

    @Test("The agent's report says what the run cost and what it read, in reading order")
    func report() {
        let report = VisionText.Report(
            level: "accurate", pixels: CGSize(width: 1920, height: 1080), snapshotSeconds: 0.0124,
            recognizeSeconds: 0.8126, footprintBefore: 90, footprintPeak: 167, footprintAfter: 91,
            lines: [line("Options", 260, 739), line("Play", 254, 575, 123, 75)])
        #expect(
            report.text == """
                vision accurate: 1920x1080 px, snapshot 12 ms, recognize 813 ms, footprint 90 MB, peak 167 MB, \
                after 91 MB, 2 lines
                  "Play" @254,575 123x75 conf 1.00
                  "Options" @260,739 120x40 conf 1.00
                """)
    }
}

extension CGFloat {
    fileprivate func isApproximately(_ other: CGFloat) -> Bool { abs(self - other) < 0.001 }
}
