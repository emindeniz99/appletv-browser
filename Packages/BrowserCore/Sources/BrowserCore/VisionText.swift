//
//  VisionText.swift
//  BrowserCore
//
//  Text that Apple's Vision framework read off a snapshot of the page (`PageTextRecognizer` in the
//  app), for the research item "Vision fallback" (DESIGN.md, Smart focus and the pointer;
//  docs/research/2026-11-16-vision-smart-focus.md). Vision answers boxes as shares of the image
//  with the origin at the bottom left; the browser draws and clicks in points from the top left.
//  The rules that map one to the other and report a run are here, so they are tested without
//  Vision or UIKit.
//

import CoreGraphics
import Foundation

public enum VisionText {
    /// One line of text Vision found, its box in the snapshot's view (points, origin top left).
    public struct Line: Equatable, Sendable {
        public var text: String
        public var rect: CGRect
        public var confidence: Float

        public init(text: String, rect: CGRect, confidence: Float) {
            self.text = text
            self.rect = rect
            self.confidence = confidence
        }
    }

    /// Vision's `normalized` box (shares of the image, origin bottom left) in `bounds`, the view the
    /// snapshot was taken of (origin top left). The snapshot is the whole view, scaled to whatever
    /// width it was taken at, so shares of the image are shares of the view.
    public static func viewRect(normalized: CGRect, in bounds: CGRect) -> CGRect {
        CGRect(
            x: bounds.minX + normalized.minX * bounds.width,
            y: bounds.minY + (1 - normalized.maxY) * bounds.height,
            width: normalized.width * bounds.width,
            height: normalized.height * bounds.height)
    }

    /// A line longer than this is a sentence, not a control's label: the measured pages' longest
    /// label was "Level 3 Score 12 400" (20), their sentences 80 and more.
    public static let maxCharacters = 32
    /// Lines shorter than this, in points, are noise at a TV's distance (the third-size menu's
    /// labels measured 21 to 25 pt).
    public static let minHeight: CGFloat = 10
    /// Fast recognition reports 0.5 for everything it finds and accurate 1.0 for clear text; a
    /// line below this was a guess.
    public static let minConfidence: Float = 0.3
    /// How far the highlight stands off the text's own box, which hugs the letters.
    public static let ringPadding = CGSize(width: 10, height: 6)

    /// The lines smart focus may offer as targets, in reading order, each with its box grown by
    /// `ringPadding` for the highlight. All boxes are in the same coordinates (screen points).
    /// A line is kept when it reads as a label (`maxCharacters`, `minHeight`, `minConfidence`),
    /// its middle lies on `screen` and inside one of `pictures` (the page's drawn surfaces:
    /// text there has no element smart focus could reach), and not inside one of `reachable` (the
    /// targets the page lists: a link's text, a frame's buttons). Headings and other text drawn in
    /// a picture are kept too: nothing in the picture says which words click.
    public static func targets(_ lines: [Line], pictures: [CGRect], reachable: [CGRect], screen: CGRect) -> [Line] {
        let kept = lines.filter { line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let middle = CGPoint(x: line.rect.midX, y: line.rect.midY)
            return !text.isEmpty && text.count <= maxCharacters && line.rect.height >= minHeight
                && line.confidence >= minConfidence && screen.contains(middle)
                && pictures.contains { $0.insetBy(dx: -2, dy: -2).contains(middle) }
                && !reachable.contains { $0.insetBy(dx: -2, dy: -2).contains(middle) }
        }
        return kept.sorted(by: readsBefore).map { line in
            var ring = line
            ring.text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            ring.rect = line.rect.insetBy(dx: -ringPadding.width, dy: -ringPadding.height)
            return ring
        }
    }

    /// A picture this much inside one target is that target's (a photo inside its link): smart
    /// focus already reaches it, and its text is not read.
    public static let coveredShare: CGFloat = 0.8

    /// Whether reading the screen could find something for a move: a picture no single target
    /// covers (`coveredShare`) lies `direction` from `origin` (`LinkNavigation.distance`) or holds
    /// its middle, and is nearer than `next`, the target the page's own list would move to (a
    /// player's drawn controls come before the link under the player); with no direction (Select
    /// with no highlight), any such picture. A reading costs about a second, so a page of photos
    /// inside links, or of text, never pays for one. All boxes are in the same coordinates (the
    /// scan's viewport pixels).
    public static func worthReading(
        pictures: [CGRect], reachable: [CGRect], from origin: CGRect, direction: LinkDirection?,
        before next: CGRect? = nil
    ) -> Bool {
        let middle = CGPoint(x: origin.midX, y: origin.midY)
        return pictures.contains { picture in
            let area = picture.width * picture.height
            guard area > 0 else { return false }
            let covered = reachable.contains { target in
                let inside = picture.intersection(target)
                return !inside.isNull && inside.width * inside.height >= area * coveredShare
            }
            guard !covered else { return false }
            guard let direction else { return true }
            if picture.contains(middle) { return true }
            guard let near = LinkNavigation.distance(from: origin, to: picture, direction) else { return false }
            guard let next, let target = LinkNavigation.distance(from: origin, to: next, direction) else { return true }
            return near < target
        }
    }

    /// One reading of a page's drawn text (`targets`, in screen points), kept in memory only and
    /// only while the page shows what was read: the same tab, page, scroll position and zoom, for
    /// `lifetime` seconds. A picture redraws without telling the page's document (a game's next
    /// menu, a player hiding its controls), so a reading also ages out, and a click drops it.
    public struct Reading: Equatable, Sendable {
        public var tab: UUID
        public var url: URL?
        public var offset: CGPoint
        public var zoom: CGFloat
        public var time: Double
        public var lines: [Line]

        public static let lifetime: Double = 10

        public init(tab: UUID, url: URL?, offset: CGPoint, zoom: CGFloat, time: Double, lines: [Line]) {
            self.tab = tab
            self.url = url
            self.offset = offset
            self.zoom = zoom
            self.time = time
            self.lines = lines
        }

        /// Whether the boxes are still where the text was on screen: the same tab, page, scroll
        /// position and zoom. The ring on a drawn label stays and clicks while this holds. The page
        /// is the ring's rule (`BrowserViewController.samePage`): a new fragment is the same page,
        /// so a page that writes its place into the fragment keeps its reading; a scroll it causes
        /// still ends it through the offset.
        public func shows(tab: UUID, url: URL?, offset: CGPoint, zoom: CGFloat) -> Bool {
            tab == self.tab && (url == self.url || PopupGuard.sameAddress(url, self.url))
                && abs(offset.x - self.offset.x) < 1 && abs(offset.y - self.offset.y) < 1
                && abs(zoom - self.zoom) < 0.001
        }

        /// Whether a move may use the reading instead of reading again: it `shows` and is younger
        /// than `lifetime`. `expire` ends that, after a click that may have redrawn the picture.
        public func holds(tab: UUID, url: URL?, offset: CGPoint, zoom: CGFloat, time now: Double) -> Bool {
            shows(tab: tab, url: url, offset: offset, zoom: zoom) && now >= time && now - time < Self.lifetime
        }

        public mutating func expire() { time = -.infinity }
    }

    /// Top to bottom, then left to right for lines on the same row (their middles less than half
    /// the shorter line's height apart).
    static func readsBefore(_ a: Line, _ b: Line) -> Bool {
        abs(a.rect.midY - b.rect.midY) > min(a.rect.height, b.rect.height) / 2
            ? a.rect.midY < b.rect.midY : a.rect.minX < b.rect.minX
    }

    /// What one run cost, for agent access's `vision` request (docs/remote.md, Agent access).
    public struct Report: Equatable, Sendable {
        /// Fast or accurate recognition.
        public var level: String
        /// The snapshot's size in pixels.
        public var pixels: CGSize
        /// `WKWebView.takeSnapshot` and the recognition, in seconds.
        public var snapshotSeconds: Double
        public var recognizeSeconds: Double
        /// The app's physical footprint (as jetsam counts it), in MB: before the snapshot, the
        /// highest seen while recognition ran, and just after it.
        public var footprintBefore: Int
        public var footprintPeak: Int
        public var footprintAfter: Int
        public var lines: [Line]

        public init(
            level: String, pixels: CGSize, snapshotSeconds: Double, recognizeSeconds: Double, footprintBefore: Int,
            footprintPeak: Int, footprintAfter: Int, lines: [Line]
        ) {
            self.level = level
            self.pixels = pixels
            self.snapshotSeconds = snapshotSeconds
            self.recognizeSeconds = recognizeSeconds
            self.footprintBefore = footprintBefore
            self.footprintPeak = footprintPeak
            self.footprintAfter = footprintAfter
            self.lines = lines
        }

        /// The report as text: a summary line, then one line per text found, in reading order
        /// (top to bottom, then left to right), with its box in screen points.
        public var text: String {
            let ms = { (seconds: Double) in String(Int((seconds * 1000).rounded())) }
            var out =
                "vision \(level): \(Int(pixels.width))x\(Int(pixels.height)) px, snapshot \(ms(snapshotSeconds)) ms, "
                + "recognize \(ms(recognizeSeconds)) ms, footprint \(footprintBefore) MB, peak \(footprintPeak) MB, "
                + "after \(footprintAfter) MB, \(lines.count) lines"
            for line in lines.sorted(by: VisionText.readsBefore) {
                let r = line.rect
                out +=
                    "\n  \"\(line.text)\" @\(Int(r.minX.rounded())),\(Int(r.minY.rounded())) "
                    + "\(Int(r.width.rounded()))x\(Int(r.height.rounded())) conf \(String(format: "%.2f", line.confidence))"
            }
            return out
        }
    }
}
