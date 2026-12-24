//
//  LinkNavigation.swift
//  BrowserCore
//
//  Smart focus (Settings > Siri Remote > Pointer Mode > Smart Focus, candidate C1): the arrows and
//  swipes on the touch surface move a ring from one link, button, field or player of the page to
//  the next one in that direction, as tvOS moves focus and an Android TV's D-pad does; Select
//  clicks what the ring holds. The page reports what can be reached (`PageFunctions.linkTargets`)
//  in its top viewport's CSS pixels; these rules pick the next one, decide when the page should
//  scroll instead, and where the page scrolls to keep the ring in view.
//
//  The distance is the CSS Spatial Navigation draft's (W3C, "find the shortest distance"), with
//  the weights Chromium's spatial navigation uses: a candidate off to the side costs 30 times its
//  sideways distance when moving left or right (stay in the row) and twice when moving up or down
//  (lines of text drift sideways).
//

import CoreGraphics
import Foundation

/// An arrow, or a swipe that crossed `LinkSwipe.step`.
public enum LinkDirection: String, Sendable, CaseIterable {
    case up, down, left, right

    /// Whether the direction moves along the x axis.
    public var isHorizontal: Bool { self == .left || self == .right }
}

public enum LinkNavigation {
    /// What an arrow does in smart focus.
    public enum Step: Equatable, Sendable {
        /// Move the ring to candidate `index`.
        case focus(Int)
        /// Nothing worth reaching close by that way: jump the page, as the pointer's arrows do.
        case scroll
    }

    /// Sideways distance weights (see the file header).
    static let sidewaysWeightAcross: CGFloat = 30
    static let sidewaysWeightAlong: CGFloat = 2

    /// Left and Right reach no further up or down than this share of the screen's height (the gap
    /// between the two boxes): on a comments page Right at the end of a reply's header line went
    /// to the site's login link at the top, scrolling the page up to it (stage 6c trial,
    /// 2026-11-14). The next row's links stay in reach; a box half a screen away does not.
    public static let sideReach: CGFloat = 0.25

    /// A candidate further past the screen's edge than this share of the screen is not jumped to:
    /// the page scrolls instead, so text between links is shown on the way rather than skipped.
    public static let farShare: CGFloat = 0.5

    /// The next candidate from `origin` in `direction`, or `.scroll` when there is none, or the
    /// best one lies more than `farShare` of the viewport past its edge. All rectangles are in
    /// the same coordinates (the top viewport's CSS pixels); `viewport` is the visible part.
    /// `origin` is the ring's element, or a point (an empty rectangle) where the hidden pointer is.
    ///
    /// When nothing lies that way, a candidate nested with the origin (inside its box, or holding
    /// it) is next if its middle lies that way from the origin's middle (`nestedStep`): a modal's
    /// close button in the corner of the panel's one big link (owner's trial, 2026-11-14).
    ///
    /// `players` marks the candidates that are players (`LinkTargets.Item.isPlayer`). Up or Down
    /// from an element inside a player's box goes to the player before anything past the
    /// player's middle (`playerStep`): links at the top of a player's picture went straight to
    /// its progress bar under the picture, past the player (second trial, 2026-11-15).
    public static func step(
        from origin: CGRect, direction: LinkDirection, candidates: [CGRect], viewport: CGRect, skip: Int? = nil,
        players: [Bool] = []
    ) -> Step {
        var best: (index: Int, score: CGFloat)?
        let reach = sideReach * viewport.height
        for (index, rect) in candidates.enumerated() where index != skip {
            if direction.isHorizontal, max(rect.minY - origin.maxY, origin.minY - rect.maxY) > reach { continue }
            guard let score = distance(from: origin, to: rect, direction) else { continue }
            if score < best?.score ?? .infinity { best = (index, score) }
        }
        if let player = playerStep(
            from: origin, direction: direction, candidates: candidates, skip: skip, players: players,
            before: best.map { candidates[$0.index] })
        {
            return .focus(player)
        }
        guard let best else {
            return nestedStep(from: origin, direction: direction, candidates: candidates, skip: skip).map(Step.focus)
                ?? .scroll
        }
        let rect = candidates[best.index]
        if beyond(viewport, rect: rect, direction) > farShare * extent(of: viewport, direction) { return .scroll }
        return .focus(best.index)
    }

    /// The nearest candidate nested with `origin` (one box holds the other, to a pixel) whose
    /// middle lies `direction` from the origin's middle, scored as `distance` between the two
    /// middles. Only when nothing else lies that way (`step`), so on a grid of cards with links
    /// inside them Down still goes to the next card.
    static func nestedStep(from origin: CGRect, direction: LinkDirection, candidates: [CGRect], skip: Int?) -> Int? {
        guard !origin.isEmpty else { return nil }
        let middle = CGRect(x: origin.midX, y: origin.midY, width: 0, height: 0)
        var best: (index: Int, score: CGFloat)?
        for (index, rect) in candidates.enumerated() where index != skip {
            let nested =
                origin.insetBy(dx: -1, dy: -1).contains(rect) || rect.insetBy(dx: -1, dy: -1).contains(origin)
            guard nested,
                let score = distance(
                    from: middle, to: CGRect(x: rect.midX, y: rect.midY, width: 0, height: 0), direction)
            else { continue }
            if score < best?.score ?? .infinity { best = (index, score) }
        }
        return best?.index
    }

    /// The player whose box holds `origin` (not a player itself), whose middle lies `direction`
    /// from the origin's middle, nearest first, when `before` (the best candidate that way, if
    /// any) does not begin before that middle. Only Up and Down: Left and Right along a row of
    /// links over a picture still go to the next link. Cards are not players, so on a grid of
    /// cards with links inside them Down still goes to the next card.
    static func playerStep(
        from origin: CGRect, direction: LinkDirection, candidates: [CGRect], skip: Int?, players: [Bool],
        before: CGRect?
    ) -> Int? {
        guard !direction.isHorizontal, !origin.isEmpty, skip.map({ $0 < players.count && players[$0] }) != true
        else { return nil }
        let middle = CGRect(x: origin.midX, y: origin.midY, width: 0, height: 0)
        var found: (index: Int, score: CGFloat)?
        for (index, rect) in candidates.enumerated() where index != skip && index < players.count && players[index] {
            guard rect != origin, rect.insetBy(dx: -1, dy: -1).contains(origin),
                let score = distance(
                    from: middle, to: CGRect(x: rect.midX, y: rect.midY, width: 0, height: 0), direction)
            else { continue }
            if score < found?.score ?? .infinity { found = (index, score) }
        }
        guard let found else { return nil }
        let playerMiddle = candidates[found.index].midY
        if let before, direction == .down ? before.minY < playerMiddle : before.maxY > playerMiddle { return nil }
        return found.index
    }

    /// What took the place of an element that went away (`old`, in the candidates' coordinates):
    /// the candidate whose box overlaps it most, if they share at least half of their joint area.
    /// Select on a play poster that the page replaces with its player keeps the ring on the player
    /// (second trial, 2026-11-15); a small link that happens to lie where the poster was does not
    /// take its place.
    public static func replacement(of old: CGRect, candidates: [CGRect]) -> Int? {
        var best: (index: Int, share: CGFloat)?
        for (index, rect) in candidates.enumerated() {
            let common = old.intersection(rect)
            guard !common.isNull, !common.isEmpty else { continue }
            let shared = common.width * common.height
            let joint = old.width * old.height + rect.width * rect.height - shared
            let share = joint > 0 ? shared / joint : 0
            if share >= 0.5, share > best?.share ?? 0 { best = (index, share) }
        }
        return best?.index
    }

    /// What the page put under the spot Select clicked, when the clicked element went away and
    /// nothing took its place (`replacement`): the smallest candidate on screen whose box holds
    /// `old`'s middle, where the hidden pointer sat. A site that turns its search button into
    /// its search bar on a click left no highlight, and the next Select only brought it back
    /// (first-time walkthrough, 2026-12-16). Only what lies under that spot: a link elsewhere,
    /// however near, keeps the old rule, Select shows the highlight before it clicks anything.
    public static func successor(of old: CGRect, candidates: [CGRect], visible: [Bool]) -> Int? {
        let middle = CGPoint(x: old.midX, y: old.midY)
        var best: (index: Int, area: CGFloat)?
        for (index, rect) in candidates.enumerated() where index < visible.count && visible[index] {
            guard rect.insetBy(dx: -1, dy: -1).contains(middle) else { continue }
            let area = rect.width * rect.height
            if area < best?.area ?? .infinity { best = (index, area) }
        }
        return best?.index
    }

    /// The candidate on screen that has the page's focus (`focused`), when the clicked element
    /// went away and nothing took its place (`replacement`): the page said where typing goes
    /// next. YouTube's mobile site turns a click on its search box into a search bar at the top
    /// of the page and focuses the bar's field; nothing lay under the clicked box's middle, so
    /// `successor` found nothing and the highlight was gone until a second Select (new-user
    /// walkthrough, 2026-12-17). Asked before `successor`: what the page focused beats what
    /// happens to lie under the click, such as a backdrop.
    public static func focusTaken(focused: [Bool], visible: [Bool]) -> Int? {
        focused.indices.first { $0 < visible.count && visible[$0] && focused[$0] }
    }

    /// How long a highlight the page moved (after a click, `focusTaken`, `successor` or `replacement`) shows
    /// before Select acts on it. A Select that comes sooner leaves it where it is: the viewer
    /// may have pressed before seeing it move, and a click must land only on what they saw.
    public static let movedRingSettle: TimeInterval = 0.5

    /// Whether Select clicks the highlight, which the page moved at `movedAt` (nil when an arrow
    /// or a swipe put it there), at `now`, on the same clock.
    public static func selectActs(movedAt: TimeInterval?, now: TimeInterval) -> Bool {
        guard let movedAt else { return true }
        return now - movedAt >= movedRingSettle
    }

    /// The candidates inside `rect` (to a pixel), other than `skip`: what an element holds.
    public static func contained(in rect: CGRect, candidates: [CGRect], skip: Int?) -> [Int] {
        let box = rect.insetBy(dx: -1, dy: -1)
        return candidates.indices.filter { $0 != skip && candidates[$0] != rect && box.contains(candidates[$0]) }
    }

    /// The boxes of `now` that match none of `before` (to 2 points): what an element holds that it
    /// did not when the ring came onto it, such as the controls a player showed after a click.
    /// Both are in the same coordinates (the page's, so a scroll between does not count).
    public static func added(_ now: [CGRect], since before: [CGRect]) -> [Int] {
        now.indices.filter { index in
            !before.contains { old in
                abs(old.minX - now[index].minX) <= 2 && abs(old.minY - now[index].minY) <= 2
                    && abs(old.maxX - now[index].maxX) <= 2 && abs(old.maxY - now[index].maxY) <= 2
            }
        }
    }

    /// Where the ring goes in a modal that came up over it: the element with `autofocus` or the
    /// page's focus, else the first one (the scan's order is the document's), both on screen.
    public static func modalStart(autofocus: [Bool], visible: [Bool]) -> Int? {
        let shown = visible.indices.filter { visible[$0] }
        return shown.first { $0 < autofocus.count && autofocus[$0] } ?? shown.first
    }

    /// Where Select presses the ring's element, `rect` on screen: its middle, where a player keeps its
    /// play button, also when part of the element is off the screen; the middle of the part on screen
    /// when the element's own middle is not on it. Nil for an element off the screen altogether.
    /// Aimed at the middle of what showed of a video that ran past the screen's foot, Select missed
    /// the play button and only hid the controls
    /// (docs/bugs/2026-12-24-select-misses-a-videos-play-button.md).
    public static func aim(at rect: CGRect, screen: CGRect) -> CGPoint? {
        let visible = rect.intersection(screen)
        guard !visible.isNull, !visible.isEmpty else { return nil }
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        return screen.contains(middle) ? middle : CGPoint(x: visible.midX, y: visible.midY)
    }

    /// The candidate to start from when there is no ring yet: the one on screen nearest `point`.
    /// `visible` says which candidates are on screen and not under a bar.
    public static func nearest(to point: CGPoint, candidates: [CGRect], visible: [Bool]) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (index, rect) in candidates.enumerated() where index < visible.count && visible[index] {
            let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
            let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
            let distance = hypot(dx, dy)
            if distance < best?.distance ?? .infinity { best = (index, distance) }
        }
        return best?.index
    }

    /// The score of `candidate` seen from `origin` moving in `direction`; lower is nearer. Nil when
    /// the candidate does not lie that way: its near edge must be past the origin's far edge, less
    /// a tolerance of 30% of the smaller of the two (inline links on one line differ by a pixel
    /// or two, and a link must not count as "below" its neighbour on the same line), and its
    /// middle past the origin's middle.
    public static func distance(from origin: CGRect, to candidate: CGRect, _ direction: LinkDirection) -> CGFloat? {
        let along: CGFloat
        let sideways: CGFloat
        let overlap: CGFloat
        if direction.isHorizontal {
            let tolerance = 0.3 * min(origin.width, candidate.width)
            let ahead =
                direction == .right
                ? candidate.minX >= origin.maxX - tolerance && candidate.midX > origin.midX
                : candidate.maxX <= origin.minX + tolerance && candidate.midX < origin.midX
            guard ahead else { return nil }
            along = max(0, direction == .right ? candidate.minX - origin.maxX : origin.minX - candidate.maxX)
            sideways = max(0, candidate.minY - origin.maxY, origin.minY - candidate.maxY)
            overlap = max(0, min(origin.maxY, candidate.maxY) - max(origin.minY, candidate.minY))
        } else {
            let tolerance = 0.3 * min(origin.height, candidate.height)
            let ahead =
                direction == .down
                ? candidate.minY >= origin.maxY - tolerance && candidate.midY > origin.midY
                : candidate.maxY <= origin.minY + tolerance && candidate.midY < origin.midY
            guard ahead else { return nil }
            along = max(0, direction == .down ? candidate.minY - origin.maxY : origin.minY - candidate.maxY)
            sideways = max(0, candidate.minX - origin.maxX, origin.minX - candidate.maxX)
            overlap = max(0, min(origin.maxX, candidate.maxX) - max(origin.minX, candidate.minX))
        }
        let weight = direction.isHorizontal ? sidewaysWeightAcross : sidewaysWeightAlong
        return hypot(along, sideways) + along + sideways * weight - overlap.squareRoot()
    }

    /// How far past `viewport`'s edge in `direction` the rectangle's near edge lies; 0 or less
    /// when some of it is on screen that way.
    static func beyond(_ viewport: CGRect, rect: CGRect, _ direction: LinkDirection) -> CGFloat {
        switch direction {
        case .down: rect.minY - viewport.maxY
        case .up: viewport.minY - rect.maxY
        case .right: rect.minX - viewport.maxX
        case .left: viewport.minX - rect.maxX
        }
    }

    static func extent(of viewport: CGRect, _ direction: LinkDirection) -> CGFloat {
        direction.isHorizontal ? viewport.width : viewport.height
    }

    /// The part of the screen the ring is kept in: a fifth of the height off the top and the
    /// bottom, so a sticky header or a cookie bar does not cover it, and a little off each side.
    /// A list then scrolls under a ring that stays in the middle band, as tvOS lists do.
    public static func safeArea(in bounds: CGRect) -> CGRect {
        bounds.insetBy(dx: bounds.width * 0.06, dy: bounds.height * 0.2)
    }

    /// How far the page must scroll (positive: content moves up, as a content offset grows) to
    /// bring `rect` inside `safe`: nothing when it is inside; to the nearest edge otherwise; its
    /// top (or leading) edge when it is taller (or wider) than `safe`.
    public static func revealDelta(rect: CGRect, safe: CGRect) -> CGPoint {
        CGPoint(
            x: axisDelta(low: rect.minX, high: rect.maxX, safeLow: safe.minX, safeHigh: safe.maxX),
            y: axisDelta(low: rect.minY, high: rect.maxY, safeLow: safe.minY, safeHigh: safe.maxY))
    }

    /// The share of the screen a move with nothing that way scrolls: 0.6 of its height up or
    /// down, half its width sideways, the same jump as the pointer's arrows (`jumpScroll`), so
    /// text between distant links is shown on the way rather than skipped.
    public static func scrollShare(_ direction: LinkDirection) -> CGPoint {
        switch direction {
        case .up: CGPoint(x: 0, y: -0.6)
        case .down: CGPoint(x: 0, y: 0.6)
        case .left: CGPoint(x: -0.5, y: 0)
        case .right: CGPoint(x: 0.5, y: 0)
        }
    }

    /// The highlight's corner radius, in screen points, around an element `size` big on screen
    /// whose own corner is `share` of its shorter side (`PageFunctions.linkCorner`): the element's
    /// corner grown by the room the ring leaves round it (`padding`), so the ring is concentric
    /// with the element's shape (owner, 2026-11-14: "takes its shape"). A square link gets a
    /// ring as round as the room; a pill-shaped button a pill. Nil `share`, a page that gave no
    /// shape, keeps `fallback`.
    public static func ringCorner(share: CGFloat?, size: CGSize, padding: CGFloat, fallback: CGFloat) -> CGFloat {
        guard let share, share.isFinite, share >= 0 else { return fallback }
        let side = max(0, min(size.width, size.height))
        return min(share, 0.5) * side + padding
    }

    private static func axisDelta(low: CGFloat, high: CGFloat, safeLow: CGFloat, safeHigh: CGFloat) -> CGFloat {
        if low < safeLow { return low - safeLow }
        if high > safeHigh { return min(high - safeHigh, low - safeLow) }
        return 0
    }
}

/// Swipes on the touch surface in smart focus: each `step` touch points of travel along one axis
/// is one move, so a long swipe moves the ring several times, as tvOS's focus does. The other
/// axis must not be more than half as long, so a diagonal brush moves nothing.
public struct LinkSwipe: Sendable {
    /// About a fifth of the touch surface's width.
    public static let step: Double = 260

    private var x: Double = 0
    private var y: Double = 0

    public init() {}

    /// A new touch: start counting from zero.
    public mutating func begin() {
        x = 0
        y = 0
    }

    /// Adds a touch move; returns the direction once the travel along one axis reaches `step`.
    public mutating func move(dx: Double, dy: Double) -> LinkDirection? {
        x += dx
        y += dy
        if abs(x) >= Self.step, abs(x) >= 2 * abs(y) {
            let direction: LinkDirection = x > 0 ? .right : .left
            x -= x > 0 ? Self.step : -Self.step
            y = 0
            return direction
        }
        if abs(y) >= Self.step, abs(y) >= 2 * abs(x) {
            let direction: LinkDirection = y > 0 ? .down : .up
            y -= y > 0 ? Self.step : -Self.step
            x = 0
            return direction
        }
        return nil
    }
}
