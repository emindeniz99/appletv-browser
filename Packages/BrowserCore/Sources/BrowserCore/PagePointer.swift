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
    /// `function(document, x, y) -> {el, x, y, s, ox, oy} | null`: the element under viewport
    /// point (x, y) of `document`, looking into open shadow roots and same-origin frames (after
    /// Nebula's `resolvedElementScriptForPoint`, BrowserDOMInteractionService.m). `x` and `y` come
    /// back in the viewport of the element's own frame, which is what its events' `clientX` and
    /// `clientY` need; a point (lx, ly) of that frame is (ox + lx × s, oy + ly × s) in `document`'s
    /// viewport.
    ///
    /// A shadow root's `elementFromPoint` takes the same viewport coordinates as its document, so
    /// nothing is subtracted there. Stepping into a frame subtracts the frame's offset, border and
    /// padding, and divides by the frame's scale: with the browser's page zoom (CSS `zoom` on the
    /// root), the parent's boxes are zoomed while the frame's document keeps its own unzoomed
    /// pixels (measured on tvOS 27.2 at 150%). The scale is the frame element's box width over
    /// its CSS width (`innerWidth` plus border and padding). A frame from another origin has no
    /// `contentDocument` (or throws), so the walk stops at the frame element, as a closed shadow
    /// root stops at its host.
    ///
    /// Run in a world made with `allowAccessingClosedShadowRoots` (tvOS 27), `shadowRoot` also
    /// answers for closed roots, so the walk reaches them, and for the user agent's own roots
    /// inside `<input>`, `<textarea>`, `<video>` and the like, where it must not go: the field's
    /// inner text box is not the field, and a click there opened no keyboard (simulator, tvOS
    /// 27.2). So only a host that a page may give a shadow root is entered: a custom element (a
    /// name with a hyphen) or one of the elements `attachShadow` accepts.
    public static let deepElement = """
        function(doc, x, y) {
          var el = doc.elementFromPoint(x, y), s = 1, ox = 0, oy = 0;
          var hosts = /^(ARTICLE|ASIDE|BLOCKQUOTE|BODY|DIV|FOOTER|H[1-6]|HEADER|MAIN|NAV|P|SECTION|SPAN)$/;
          for (var depth = 0; el && depth < 16; depth++) {
            var tag = (el.tagName || '').toUpperCase();
            var root = el.shadowRoot;
            if (root && root.elementFromPoint && (tag.indexOf('-') > 0 || hosts.test(tag))) {
              var inner = root.elementFromPoint(x, y);
              if (inner && inner !== el) { el = inner; continue; }
            }
            if (tag !== 'IFRAME' && tag !== 'FRAME') { break; }
            var sub = null;
            try { sub = el.contentDocument; } catch (err) { sub = null; }
            if (!sub || !sub.elementFromPoint) { break; }
            var r = el.getBoundingClientRect(), left = 0, top = 0, wide = 0;
            try {
              var st = el.ownerDocument.defaultView.getComputedStyle(el);
              left = (parseFloat(st.borderLeftWidth) || 0) + (parseFloat(st.paddingLeft) || 0);
              top = (parseFloat(st.borderTopWidth) || 0) + (parseFloat(st.paddingTop) || 0);
              wide = left + (parseFloat(st.borderRightWidth) || 0) + (parseFloat(st.paddingRight) || 0);
            } catch (err) {}
            var view = sub.defaultView, z = 1;
            if (view && view.innerWidth > 0 && r.width > 0) { z = r.width / (view.innerWidth + wide); }
            if (!(z > 0.05 && z < 20)) { z = 1; }
            var nx = (x - r.left) / z - left, ny = (y - r.top) / z - top;
            var hit = sub.elementFromPoint(nx, ny);
            if (!hit) { break; }
            ox += s * (r.left + left * z);
            oy += s * (r.top + top * z);
            s *= z;
            el = hit;
            x = nx;
            y = ny;
          }
          return el ? {el: el, x: x, y: y, s: s, ox: ox, oy: oy} : null;
        }
        """

    /// `function(deepElement, document, x, y, r, selector) -> [{l, t, r, b}]`: the boxes, in the
    /// main viewport's coordinates, of the clickable elements (`selector`) seen around viewport
    /// point (x, y): at the point itself and at 8 directions at `r / 2` and `r`. Sampling with
    /// `deepElement` finds only what is drawn on top, frames and shadow roots included; an element
    /// in a frame has its box mapped back through the frame's offset and scale. A wrapped inline link gives one
    /// box per line. For Snap to Links (`PointerMagnet`), which picks the target.
    public static let clickableBoxes = """
        function(deep, doc, x, y, r, selector) {
          var seen = [], out = [];
          var points = [[x, y]];
          for (var i = 0; i < 8; i++) {
            var a = i * Math.PI / 4;
            points.push([x + Math.cos(a) * r / 2, y + Math.sin(a) * r / 2], [x + Math.cos(a) * r, y + Math.sin(a) * r]);
          }
          for (var p = 0; p < points.length; p++) {
            var hit = deep(doc, points[p][0], points[p][1]);
            if (!hit || !hit.el.closest) { continue; }
            var el = hit.el.closest(selector);
            if (!el || seen.indexOf(el) >= 0) { continue; }
            seen.push(el);
            var rects = el.getClientRects ? el.getClientRects() : [];
            for (var k = 0; k < rects.length && k < 8; k++) {
              var b = rects[k];
              if (b.width > 0 && b.height > 0) {
                out.push({l: hit.ox + b.left * hit.s, t: hit.oy + b.top * hit.s,
                          r: hit.ox + b.right * hit.s, b: hit.oy + b.bottom * hit.s});
              }
            }
          }
          return out;
        }
        """

    /// `function(send, setTimer, clearTimer, now, quiet, most) -> function()`: a notifier for
    /// page changes. Each call (a DOM mutation, a scroll) restarts a `quiet`-millisecond wait,
    /// and `send` runs when the wait ends, so a burst of changes sends once. A page that never
    /// goes quiet still sends at most `most` milliseconds after the burst began. The browser then
    /// checks the hover state again under a pointer that has not moved.
    public static let changeNotifier = """
        function(send, setTimer, clearTimer, now, quiet, most) {
          var timer = null, first = 0;
          return function() {
            var t = now();
            if (timer === null) { first = t; } else { clearTimer(timer); }
            var wait = Math.max(0, Math.min(quiet, first + most - t));
            timer = setTimer(function() { timer = null; send(); }, wait);
          };
        }
        """

    /// `function(element, view, x, y, detail)`: a mouse click on `element` at viewport point
    /// (x, y) of its frame, as a real mouse sends it (after Eugene's AppleTVBrowser): pointerover,
    /// mouseover, pointermove, mousemove, pointerdown, mousedown, focus, pointerup, mouseup, then a
    /// `click` MouseEvent with the coordinates, instead of `element.click()`. Seek bars and sliders
    /// read where the click landed, and some sites set a link's `href` in a mousemove handler.
    /// `buttons` is 1 on the down events and 0 on the rest; `detail` (1, or 2 for the second click
    /// of a double click) goes on mousedown, mouseup and click, and a second click ends with a
    /// `dblclick`. Pointer events are mouse-type and primary. The events come from the frame's
    /// own constructors (`view`), compose out of shadow roots, and are untrusted (`isTrusted`
    /// false), so a site that checks for that ignores them.
    public static let mouseClick = """
        function(el, view, x, y, detail) {
          var Mouse = (view && view.MouseEvent) || MouseEvent;
          var Pointer = (view && view.PointerEvent) || (typeof PointerEvent !== 'undefined' ? PointerEvent : null);
          function init(buttons, count) {
            return {bubbles: true, cancelable: true, composed: true, view: view, clientX: x, clientY: y,
                    screenX: x, screenY: y, button: 0, buttons: buttons, detail: count,
                    pointerId: 1, pointerType: 'mouse', isPrimary: true, width: 1, height: 1, pressure: buttons ? 0.5 : 0};
          }
          function pointer(type, buttons) { if (Pointer) { el.dispatchEvent(new Pointer(type, init(buttons, 0))); } }
          function mouse(type, buttons, count) { el.dispatchEvent(new Mouse(type, init(buttons, count))); }
          pointer('pointerover', 0);
          mouse('mouseover', 0, 0);
          pointer('pointermove', 0);
          mouse('mousemove', 0, 0);
          pointer('pointerdown', 1);
          mouse('mousedown', 1, detail);
          try { if (el.focus) { el.focus(); } } catch (err) {}
          pointer('pointerup', 0);
          mouse('mouseup', 0, detail);
          mouse('click', 0, detail);
          if (detail === 2) { mouse('dblclick', 0, 2); }
        }
        """

    /// `function(element, view) -> string`: what kind of thing a click-and-hold on `element` can
    /// grab, or '' for none (then the hold switches to Scroll mode). Listeners cannot be read from
    /// a page, so it goes by what is usually dragged: a range input, a `role=slider`, a
    /// `draggable=true` element, a canvas, a map container (Leaflet, Google Maps, Mapbox,
    /// OpenLayers), an SVG, or anything whose cursor is `grab`, `grabbing` or `move`.
    public static let grabKind = """
        function(el, view) {
          if (!el || !el.closest) { return ''; }
          if (el.closest('input[type=range]')) { return 'range'; }
          if (el.closest('[role=slider]')) { return 'slider'; }
          if (el.closest('[draggable=true]')) { return 'draggable'; }
          if (el.closest('canvas')) { return 'canvas'; }
          if (el.closest('.leaflet-container,.gm-style,.mapboxgl-canvas,.mapboxgl-map,.ol-viewport')) { return 'map'; }
          if (el.closest('svg')) { return 'svg'; }
          try {
            var cursor = view.getComputedStyle(el).cursor;
            if (cursor === 'grab' || cursor === 'grabbing' || cursor === 'move') { return 'cursor'; }
          } catch (err) {}
          return '';
        }
        """

    /// `function(input, x) -> number`: the value of range input `input` for viewport x `x` of its
    /// frame: where x falls along the input's box, between its `min` (0 by default) and `max`
    /// (100), on its `step` (1; `any` for none), as the browser's own slider would set it.
    public static let rangeValue = """
        function(input, x) {
          var r = input.getBoundingClientRect();
          var min = parseFloat(input.min), max = parseFloat(input.max);
          if (isNaN(min)) { min = 0; }
          if (isNaN(max)) { max = 100; }
          if (max < min) { max = min; }
          var f = r.width > 0 ? (x - r.left) / r.width : 0;
          f = Math.max(0, Math.min(1, f));
          var v = min + f * (max - min);
          var step = String(input.step).toLowerCase() === 'any' ? 0 : parseFloat(input.step);
          if (isNaN(step)) { step = 1; }
          if (step > 0) { v = min + Math.round((v - min) / step) * step; }
          return Math.max(min, Math.min(max, v));
        }
        """

    /// `function(rangeValue, grab, phase, target, x, y)`: one step of a drag (`down`, `move` or
    /// `up`) at viewport point (x, y) of the grabbed element's frame. `grab` is `{el, view, kind}`.
    /// It sends pointerdown and mousedown, pointermove and mousemove, or pointerup and mouseup to
    /// `target`, with `buttons` 1 while the button is held and 0 on release. A range input also
    /// gets its value from the point (`rangeValue`), with an `input` event, and `change` on
    /// release: untrusted mouse events do not move a native slider.
    public static let dragStep = """
        function(rangeValue, g, phase, target, x, y) {
          var view = g.view || window;
          var Mouse = view.MouseEvent || MouseEvent;
          var Pointer = view.PointerEvent || (typeof PointerEvent !== 'undefined' ? PointerEvent : null);
          var buttons = phase === 'up' ? 0 : 1;
          var init = {bubbles: true, cancelable: true, composed: true, view: view, clientX: x, clientY: y, screenX: x,
                      screenY: y, button: 0, buttons: buttons, detail: phase === 'move' ? 0 : 1, pointerId: 1,
                      pointerType: 'mouse', isPrimary: true, width: 1, height: 1, pressure: buttons ? 0.5 : 0};
          var names = phase === 'down' ? ['pointerdown', 'mousedown'] : phase === 'up' ? ['pointerup', 'mouseup'] : ['pointermove', 'mousemove'];
          if (Pointer) { target.dispatchEvent(new Pointer(names[0], init)); }
          target.dispatchEvent(new Mouse(names[1], init));
          if (g.kind === 'range') {
            var el = g.el, value = String(rangeValue(el, x));
            if (String(el.value) !== value) {
              var proto = view.HTMLInputElement && view.HTMLInputElement.prototype;
              var setter = proto && Object.getOwnPropertyDescriptor(proto, 'value');
              if (setter && setter.set) { setter.set.call(el, value); } else { el.value = value; }
              el.dispatchEvent(new (view.Event || Event)('input', {bubbles: true}));
            }
            if (phase === 'up') { el.dispatchEvent(new (view.Event || Event)('change', {bubbles: true})); }
          }
        }
        """
}
