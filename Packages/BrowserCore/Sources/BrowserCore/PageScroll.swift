//
//  PageScroll.swift
//  BrowserCore
//
//  Scrolling what is under the pointer, as a desktop wheel does: a side panel with
//  `overflow: auto` (a station list beside a map), a chat log, a frame's own page. The remote's
//  scrolling used to move only the page's scroll view, so such a panel could not be scrolled at
//  all (owner, on the TV, 2026-11-08). The pointer's position is the anchor; the scrollable
//  elements under the anchor, nearest first, take each scroll, and what the last one cannot take
//  (it is at its edge) goes to the page. Like `PageFunctions`, each JavaScript function is the
//  source of one function expression, and the tests run them in JavaScriptCore.
//

import CoreGraphics
import Foundation

extension PageFunctions {
    /// `function(start, s) -> [{el, s, x, y}]`: the elements that can scroll, from `start` up to
    /// the page, nearest first. `s` is the scale of `start`'s frame in the top viewport
    /// (`deepElement`'s `s`): one CSS pixel of that frame is `s` pixels of the top viewport. Each
    /// entry says whether it scrolls sideways (`x`) and up and down (`y`): its overflow on that
    /// axis is `auto`, `scroll` or `overlay` and its content is larger than its box.
    ///
    /// The walk follows the flat tree: a slotted node goes to its slot, a shadow root to its host,
    /// and a same-origin frame's root to the frame element, dividing `s` by the frame's scale on
    /// the way out (as `deepElement` multiplies it on the way in). A frame's own document scrolls
    /// with its `scrollingElement`, so it is a candidate when it is taller or wider than the frame.
    /// The top document's root and body are not: the page's scroll view scrolls those. At most 32.
    public static let scrollChain = """
        function(start, s) {
          var out = [], node = start, scrollable = /^(auto|scroll|overlay)$/;
          function scale(frame, view) {
            var r = frame.getBoundingClientRect(), wide = 0;
            try {
              var st = frame.ownerDocument.defaultView.getComputedStyle(frame);
              wide = (parseFloat(st.borderLeftWidth) || 0) + (parseFloat(st.paddingLeft) || 0)
                + (parseFloat(st.borderRightWidth) || 0) + (parseFloat(st.paddingRight) || 0);
            } catch (err) {}
            var z = view && view.innerWidth > 0 && r.width > 0 ? r.width / (view.innerWidth + wide) : 1;
            return z > 0.05 && z < 20 ? z : 1;
          }
          for (var depth = 0; node && depth < 400 && out.length < 32; depth++) {
            var doc = node.ownerDocument, view = doc && doc.defaultView;
            if (!view) { break; }
            var isTop = view === view.top, root = doc.documentElement;
            if (node.nodeType === 1 && node !== root && node !== doc.body) {
              var st = view.getComputedStyle(node);
              var x = scrollable.test(st.overflowX) && node.scrollWidth > node.clientWidth + 1;
              var y = scrollable.test(st.overflowY) && node.scrollHeight > node.clientHeight + 1;
              if (x || y) { out.push({el: node, s: s, x: x, y: y}); }
            }
            if (node === root || !node.parentNode || node.parentNode.nodeType === 9) {
              if (isTop) { break; }
              var se = doc.scrollingElement || root;
              var rs = view.getComputedStyle(root);
              var fx = rs.overflowX !== 'hidden' && se.scrollWidth > se.clientWidth + 1;
              var fy = rs.overflowY !== 'hidden' && se.scrollHeight > se.clientHeight + 1;
              if (fx || fy) { out.push({el: se, s: s, x: fx, y: fy}); }
              var frame = null;
              try { frame = view.frameElement; } catch (err) { frame = null; }
              if (!frame) { break; }
              s = s / scale(frame, view);
              node = frame;
              continue;
            }
            var parent = node.assignedSlot || node.parentNode;
            node = parent && parent.nodeType === 11 && parent.host ? parent.host : parent;
          }
          return out;
        }
        """

    /// `function(chain, dx, dy, smooth) -> [restX, restY]`: scrolls the elements of `chain`
    /// (`scrollChain`) by (dx, dy) pixels of the top viewport, nearest first: each takes what it
    /// has room for on each axis, and the rest moves on to the next. What is left at the end is
    /// for the page. An element with less than half a pixel of room in that direction is at its
    /// edge and passes the whole step on, so a panel at its end hands the scroll to the page as a
    /// desktop wheel does.
    ///
    /// The room is read before the element moves and what it takes counts as taken, even when
    /// WebKit rounds the position to whole pixels or `smooth` animates it: a slow swipe gives
    /// steps under a pixel, and counting only what moved would have sent them to the page. The
    /// part rounding lost is kept on the entry (`owe`) and added to its next step. Scrolls are
    /// `instant` unless `smooth`, overriding a page's `scroll-behavior: smooth`, which would
    /// otherwise make each step wait for the last.
    public static let scrollAlong = """
        function(chain, dx, dy, smooth) {
          var rest = [dx, dy];
          for (var i = 0; i < chain.length; i++) {
            var c = chain[i], el = c.el, s = c.s > 0 ? c.s : 1;
            var take = [0, 0];
            for (var axis = 0; axis < 2; axis++) {
              var d = rest[axis];
              if (!d || !(axis === 0 ? c.x : c.y)) { continue; }
              var pos = axis === 0 ? el.scrollLeft : el.scrollTop;
              var end = axis === 0 ? el.scrollWidth - el.clientWidth : el.scrollHeight - el.clientHeight;
              var want = d / s, room = want > 0 ? end - pos : pos;
              if (room < 0.5) { continue; }
              var t = want > 0 ? Math.min(want, room) : -Math.min(-want, room);
              take[axis] = t;
              rest[axis] = d - t * s;
              if (Math.abs(rest[axis]) < 1e-6) { rest[axis] = 0; }
            }
            if (!take[0] && !take[1]) { continue; }
            var owe = c.owe || [0, 0], before = [el.scrollLeft, el.scrollTop];
            var go = [take[0] + owe[0], take[1] + owe[1]];
            el.scrollBy({left: go[0], top: go[1], behavior: smooth ? 'smooth' : 'instant'});
            c.owe = smooth ? [0, 0] : [go[0] - (el.scrollLeft - before[0]), go[1] - (el.scrollTop - before[1])];
            for (var k = 0; k < 2; k++) { if (Math.abs(c.owe[k]) >= 1) { c.owe[k] = 0; } }
          }
          return rest;
        }
        """

    /// `function(chain) -> boolean`: whether every element of `chain` (`scrollChain`) that scrolls
    /// up and down is at its top, so Up there has nothing left to scroll. Up at the top raises the
    /// toolbar (DESIGN.md, When the toolbar shows), and "the top" is the scroller under the pointer,
    /// not only the page: an inner area that can still scroll up must not raise it. Half a pixel
    /// counts as the top, as `scrollAlong` treats less than half a pixel of room as none.
    public static let scrollAtTop = """
        function(chain) {
          for (var i = 0; i < chain.length; i++) {
            if (chain[i].y && chain[i].el.scrollTop >= 0.5) { return false; }
          }
          return true;
        }
        """

    /// `function(chain, fx, fy) -> [dx, dy]`: a page jump (an arrow, Page Up or Page Down) as
    /// pixels of the top viewport for the first element of `chain` that scrolls on that axis: `fx`
    /// and `fy` are fractions of its box (0.6 is 60% of its height), as they are of the screen for
    /// the page. [0, 0] on an axis no element scrolls.
    public static let scrollJump = """
        function(chain, fx, fy) {
          var out = [0, 0];
          for (var axis = 0; axis < 2; axis++) {
            var f = axis === 0 ? fx : fy;
            if (!f) { continue; }
            for (var i = 0; i < chain.length; i++) {
              var c = chain[i];
              if (axis === 0 ? c.x : c.y) {
                out[axis] = f * (axis === 0 ? c.el.clientWidth : c.el.clientHeight) * (c.s > 0 ? c.s : 1);
                break;
              }
            }
          }
          return out;
        }
        """

    /// `function(window)`: puts the page's `position: fixed` elements back where they show. Once
    /// WebKit has clicked in a page (Trusted Clicks), a scroll the browser makes in one step leaves
    /// the page's layout viewport where it was (tvOS 27.2): the screen is right, but the page lays
    /// its fixed elements out where they were before the scroll, and a click on a fixed header or
    /// search field goes to what lies behind it
    /// (docs/bugs/2027-01-01-fixed-elements-missed-after-a-click.md). The visual viewport's offset
    /// from the layout viewport shows it: nothing here zooms the visual viewport, so at rest it is
    /// zero. Scrolling to where the page already is makes WebKit work the layout viewport out
    /// again; the page does not move and gets no `scroll` event. WebKit ignores that at the page's
    /// very top (`LocalDOMWindow::scrollTo` returns at 0, 0), so there it goes one pixel down and
    /// back in one turn, which costs the page one event. Run it only once the page rests
    /// (`ScrollSettle`), or for a click: it ends a scroll that still runs.
    public static let settleFixed = """
        function(w) {
          var v = w.visualViewport;
          if (!v || (Math.abs(v.offsetTop) < 1 && Math.abs(v.offsetLeft) < 1)) { return; }
          var x = w.scrollX, y = w.scrollY;
          if (x === 0 && y === 0) { w.scrollTo({left: 0, top: 1, behavior: 'instant'}); }
          w.scrollTo({left: x, top: y, behavior: 'instant'});
        }
        """
}

/// What the scrollable element under the scroll anchor is, as the anchor script reports it
/// (`PageScripts.scrollAnchor`): nothing (the page scrolls), elements in the main frame or its
/// same-origin frames, or a frame from another origin, which the browser then asks in that frame
/// (`FrameClickTarget`, as a click does).
public enum ScrollAnchorTarget: Equatable, Sendable {
    case page
    case elements(count: Int)
    case frame(FrameClickTarget, scale: Double)

    /// The anchor script's answer: `{"kind":"page"}`, `{"kind":"elements","count":n}`, or a frame
    /// target (`{"kind":"frame","path","x","y","w","h"}`, `FrameClickTarget`) with the frame's
    /// scale in the top viewport (`"s"`, 1 when missing). Anything else is the page.
    public init(answer json: String?) {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            self = .page
            return
        }
        switch object["kind"] as? String {
        case "elements":
            let count = (object["count"] as? NSNumber)?.intValue ?? 0
            self = count > 0 ? .elements(count: count) : .page
        case "frame":
            guard let target = FrameClickTarget(clickResult: json) else {
                self = .page
                return
            }
            let scale = (object["s"] as? NSNumber)?.doubleValue ?? 1
            self = .frame(target, scale: scale.isFinite && scale > 0.05 && scale < 20 ? scale : 1)
        default:
            self = .page
        }
    }
}

/// Where a scroll goes, the part of it that is the browser's to decide: when the anchor is looked
/// up again, and what the page's scroll view gets. The page script decides how
/// much each element takes (`PageFunctions.scrollAlong`).
public enum ScrollRouting {
    /// Whether the element under `anchor` must be looked up again before the next scroll: the
    /// anchor moved (by more than 2 points), the page changed since the last lookup, or the page
    /// lost what it found (`stale`: the step script found no chain).
    public static func needsLookup(
        anchor: CGPoint, lookedUpAt: CGPoint?, pageChanged: Bool, stale: Bool
    ) -> Bool {
        guard let lookedUpAt, !pageChanged, !stale else { return true }
        return abs(anchor.x - lookedUpAt.x) > 2 || abs(anchor.y - lookedUpAt.y) > 2
    }

    /// The step script's answer: what the elements left, in pixels of the top viewport, as the
    /// page's scroll view moves it (points: times the scroll view's zoom scale). Nil when the
    /// answer is not two numbers (`none`: the elements are gone, look up again).
    public static func rest(answer: String?, zoomScale: Double) -> (x: Double, y: Double)? {
        guard let parts = answer?.split(separator: ","), parts.count == 2,
            let x = Double(parts[0]), let y = Double(parts[1]), x.isFinite, y.isFinite
        else { return nil }
        let scale = zoomScale.isFinite && zoomScale > 0 ? zoomScale : 1
        return (x * scale, y * scale)
    }
}

/// When the page has come to rest after a scroll, so `PageFunctions.settleFixed` may run. It looks
/// at the scroll view's offset each frame, so every scroll counts, whoever made it: the remote, the
/// phone, Find on Page, the offset put back after Back.
public struct ScrollSettle: Sendable, Equatable {
    /// How long the offset must stay as it is. An arrow's jump sets the offset at once and then
    /// animates for 0.35 s, and the ring looks at the page again 0.45 s after it.
    public static let rest: TimeInterval = 0.4

    private var offset: CGPoint?
    private var movedAt: TimeInterval?

    public init() {}

    /// The page scrolled and `settleFixed` has not run since.
    public var isPending: Bool { movedAt != nil }

    /// A frame at `now` with the page at `offset`: true once, when the page has rested.
    public mutating func rested(at offset: CGPoint, now: TimeInterval) -> Bool {
        if let last = self.offset, last != offset { movedAt = now }
        self.offset = offset
        guard let movedAt, now - movedAt >= Self.rest else { return false }
        self.movedAt = nil
        return true
    }

    /// `settleFixed` runs now, before the page has rested: a click came.
    public mutating func settled() { movedAt = nil }
}
