//
//  PagePointer.swift
//  BrowserCore
//
//  JavaScript functions for what the pointer touches on a page: finding the element under it,
//  through same-origin frames and open shadow roots. Like `PageFunctions`, each is the source of
//  one function expression, and the tests run them in JavaScriptCore.
//

import Foundation

extension PageFunctions {
    /// `function(document, x, y) -> {el, x, y} | null`: the element under viewport point (x, y)
    /// of `document`, looking into open shadow roots and same-origin frames (after Nebula's
    /// `resolvedElementScriptForPoint`, BrowserDOMInteractionService.m). `x` and `y` come back in
    /// the viewport of the element's own frame, which is what its events' `clientX`/`clientY`
    /// need.
    ///
    /// A shadow root's `elementFromPoint` takes the same viewport coordinates as its document, so
    /// nothing is subtracted there; only stepping into a frame subtracts the frame's offset (its
    /// box, border and padding). A frame from another origin has no `contentDocument` (or throws),
    /// so the walk stops at the frame element, as a closed shadow root stops at its host.
    public static let deepElement = """
        function(doc, x, y) {
          var el = doc.elementFromPoint(x, y);
          for (var depth = 0; el && depth < 16; depth++) {
            var root = el.shadowRoot;
            if (root && root.elementFromPoint) {
              var inner = root.elementFromPoint(x, y);
              if (inner && inner !== el) { el = inner; continue; }
            }
            var tag = (el.tagName || '').toUpperCase();
            if (tag !== 'IFRAME' && tag !== 'FRAME') { break; }
            var sub = null;
            try { sub = el.contentDocument; } catch (err) { sub = null; }
            if (!sub || !sub.elementFromPoint) { break; }
            var r = el.getBoundingClientRect(), padLeft = 0, padTop = 0;
            try {
              var style = el.ownerDocument.defaultView.getComputedStyle(el);
              padLeft = parseFloat(style.paddingLeft) || 0;
              padTop = parseFloat(style.paddingTop) || 0;
            } catch (err) {}
            var nx = x - r.left - (el.clientLeft || 0) - padLeft, ny = y - r.top - (el.clientTop || 0) - padTop;
            var hit = sub.elementFromPoint(nx, ny);
            if (!hit) { break; }
            el = hit;
            x = nx;
            y = ny;
          }
          return el ? {el: el, x: x, y: y} : null;
        }
        """
}
