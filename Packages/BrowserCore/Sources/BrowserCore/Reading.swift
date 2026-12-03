//
//  Reading.swift
//  BrowserCore
//
//  Settings > Reading and This Site's reading rows: text that is hard to read from the couch.
//  Minimum Font Size and Text Size resize the page's text without touching its layout's widths,
//  Bolder Text thickens light text and darkens faint grey text, Hide Sticky Bars unpins the bars a
//  page fixes to the top and bottom of the screen. WebKit draws the minimum font size itself where
//  the app can turn its text autosizing off; one script does the rest, and the minimum where
//  WebKit cannot, in WebKit's default client world (`ReadingScript`). WebKit's text zoom and
//  `text-size-adjust` do nothing on tvOS 27.2 (see docs/engine.md, Reading).
//

import Foundation

/// The lists the reading choices are picked from: the one source for Settings, This Site, the
/// phone remote's Page tab (the TV sends it these values) and the checks on what a phone or an
/// older build stored. The ends are the owner's: the app is not the limit on how big text gets
/// (2026-11-08).
public enum ReadingScale {
    /// Minimum Font Size's choices in CSS pixels, 0 being Off. A desktop page on the TV is about
    /// 1,920 CSS pixels wide, so 12-pixel text is 1/90 of the screen's height.
    public static let minimumFontSizes = [0, 12, 14, 16, 18, 20, 22, 24, 28, 32, 36, 40, 48, 56, 64, 72, 96]
    /// Text Size's choices, in percent. Below 100 is for sites made for a TV whose type is too
    /// big (Nebula goes from 50 to 200, research note 2026-11-07, item 5).
    public static let textSizes = [50, 75, 90, 100, 110, 125, 150, 175, 200, 250, 300, 400, 500, 600, 800]

    /// The choice in `choices` closest to `value` (the lower one on a tie): what a value saved
    /// by a build with other lists becomes, so a row never shows blank.
    public static func nearest(_ value: Int, in choices: [Int]) -> Int {
        choices.min { abs($0 - value) < abs($1 - value) } ?? value
    }
}

/// The four reading choices as they apply to one page.
public struct ReadingOptions: Equatable, Hashable, Sendable {
    /// CSS pixels; 0 is Off. Text drawn smaller grows to this size.
    public var minimumFontSize: Int
    /// Percent of the page's own text size; 100 leaves it.
    public var textSize: Int
    /// Text lighter than regular weight is drawn regular, and faint text gets more contrast.
    public var boldText: Bool
    /// Bars fixed to the top of the screen scroll away with the page; those at the bottom go.
    public var hideStickyBars: Bool

    public init(minimumFontSize: Int = 0, textSize: Int = 100, boldText: Bool = false, hideStickyBars: Bool = false) {
        self.minimumFontSize = minimumFontSize
        self.textSize = textSize
        self.boldText = boldText
        self.hideStickyBars = hideStickyBars
    }

    /// Settings' defaults: every choice off.
    public static let standard = ReadingOptions()

    /// Nothing to do: the page gets no script.
    public var isStandard: Bool { !resizesText && !boldText && !hideStickyBars }

    /// Whether the text's size changes.
    public var resizesText: Bool { minimumFontSize > 0 || textSize != 100 }

    /// The minimum to give WebKit when it draws the minimum itself and the script scales the
    /// text after it: the minimum divided by Text Size, so the script's scaling lands text at
    /// `max(size × Text Size, minimum)`, as it would where the script did both. 0 for Off.
    public var engineMinimumFontSize: Double {
        guard minimumFontSize > 0 else { return 0 }
        return Double(minimumFontSize) * 100 / Double(max(textSize, 50))
    }
}

extension SitePreferences {
    /// What applies to the page: each of the site's choices, else Settings'.
    public func reading(settings: ReadingOptions) -> ReadingOptions {
        ReadingOptions(
            minimumFontSize: minimumFontSize ?? settings.minimumFontSize, textSize: textSize ?? settings.textSize,
            boldText: boldText ?? settings.boldText, hideStickyBars: hideStickyBars ?? settings.hideStickyBars)
    }
}

/// The script behind the reading choices. It runs in WebKit's default client world, in the main
/// frame: at document start for each page (`PageAddOns`), and again whenever a choice changes for
/// the page on screen, so it reads its options each time and undoes what they no longer ask for.
/// It changes the page only through `data-wb-*` attributes on its elements and one style sheet
/// (`#__wb-reading`); the page's own scripts never see its state.
public enum ReadingScript {
    /// The id of the script's style sheet.
    public static let styleID = "__wb-reading"

    /// The script for `options`. Standard options remove everything an earlier run added.
    public static func source(for options: ReadingOptions) -> String {
        let scale = Double(max(options.textSize, 50)) / 100
        let config = """
            {min: \(max(options.minimumFontSize, 0)), scale: \(scale), bold: \(options.boldText), \
            bars: \(options.hideStickyBars)}
            """
        return "(\(body))(\(config));"
    }

    /// `function(element) -> bool`: whether a bar fixed at the screen's edge must stay as it is,
    /// because the user needs it: a dialog or one with a modal inside, a consent banner (by its
    /// id, class or first 600 characters: `consentWords`), anything with a video or audio player
    /// or a player's frame, a bar with the focused field in it, and the browser's own elements.
    public static let mustKeep = #"""
        function(el) {
          var doc = el.ownerDocument;
          if ((el.id || '').indexOf('__wb') === 0) { return true; }
          if (/^(dialog|alertdialog)$/i.test(el.getAttribute('role') || '') || el.getAttribute('aria-modal') === 'true'
              || el.tagName === 'DIALOG') { return true; }
          if (el.querySelector('dialog,[role=dialog],[role=alertdialog],[aria-modal=true],video,audio')) { return true; }
          var frames = el.querySelectorAll('iframe');
          for (var i = 0; i < frames.length; i++) {
            if (/youtube|vimeo|dailymotion|twitch|jwplayer|player|video/i.test(frames[i].src || '')) { return true; }
          }
          var words = /__WORDS__/i;
          var name = (el.id || '') + ' ' + (typeof el.className === 'string' ? el.className : '');
          if (words.test(name) || words.test((el.textContent || '').slice(0, 600))) { return true; }
          var active = doc && doc.activeElement;
          if (active && active !== doc.body && el.contains(active)) { return true; }
          if (doc && doc.fullscreenElement && (el.contains(doc.fullscreenElement) || doc.fullscreenElement.contains(el))) {
            return true;
          }
          return false;
        }
        """#.replacingOccurrences(of: "__WORDS__", with: consentWords.map(regexEscaped).joined(separator: "|"))

    /// What marks a consent banner, inside its id, class or text: the names of consent platforms
    /// and privacy laws, which sites use in ids and classes whatever their language ("cerez" is
    /// Turkish "çerez" as a class name writes it), then every language's words for cookies,
    /// consent and privacy (`PageWords.privacyWords`: a page's language is not the app's).
    static let consentWords =
        [
            "gdpr", "ccpa", "onetrust", "didomi", "cookiebot", "usercentrics", "truste", "quantcast", "sp_message",
            "cmp", "cerez", "kvkk",
        ] + PageWords.union(\.privacyWords).map { $0.lowercased() }

    /// `word` as a JavaScript regular expression that matches it literally.
    private static func regexEscaped(_ word: String) -> String {
        var out = ""
        for character in word {
            if "\\^$.*+?()[]{}|/".contains(character) { out.append("\\") }
            out.append(character)
        }
        return out
    }

    /// `function(rect, viewWidth, viewHeight) -> string`: what a fixed or sticky element with
    /// `rect` is: "top" or "bottom" for a bar along that edge of the screen (at least half its
    /// width, at most 30% of its height), else "" (a dialog, a side panel, a small button).
    public static let barEdge = """
        function(r, w, h) {
          if (r.width < w * 0.5 || r.height <= 0 || r.height > h * 0.3) { return ''; }
          if (r.top <= h * 0.15 && r.bottom > 0) { return 'top'; }
          if (r.bottom >= h * 0.85 && r.top < h) { return 'bottom'; }
          return '';
        }
        """

    /// `function(size, lineHeight, min, scale) -> {size, line} | null`: the new font size for
    /// text drawn at `size` CSS pixels, its line height scaled with it when the page set one in
    /// pixels (`lineHeight` as computed: "normal" or "27px"), or null when it stays.
    public static let resized = """
        function(size, lineHeight, min, scale) {
          if (!(size >= 1)) { return null; }
          var target = Math.max(size * scale, min);
          if (Math.abs(target - size) < 0.5) { return null; }
          target = Math.round(target * 10) / 10;
          var line = null;
          if (/px$/.test(lineHeight || '')) { line = Math.round(parseFloat(lineHeight) * target / size * 10) / 10; }
          return {size: target, line: line};
        }
        """

    /// `function(text, background) -> [r, g, b] | null`: a colour for text in `text` (an
    /// [r, g, b, a] list) over `background` ([r, g, b]) whose contrast reaches 4.5 to 1 (WCAG AA),
    /// moved towards black on a light background and towards white on a dark one, as little as
    /// that takes. Null when the text already reaches it.
    public static let strongerColor = """
        function(text, bg) {
          function lum(c) {
            var v = c.slice(0, 3).map(function(x) { x /= 255; return x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4); });
            return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
          }
          function ratio(a, b) { var x = lum(a), y = lum(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); }
          var a = text.length > 3 ? text[3] : 1;
          var c = [0, 1, 2].map(function(i) { return text[i] * a + bg[i] * (1 - a); });
          if (ratio(c, bg) >= 4.5) { return null; }
          var to = lum(bg) > 0.18 ? 0 : 255;
          for (var t = 0.1; t <= 1.0001; t += 0.1) {
            var m = c.map(function(x) { return Math.round(x + (to - x) * t); });
            if (ratio(m, bg) >= 4.5) { return m; }
          }
          return [to, to, to];
        }
        """

    private static let body = #"""
        function(o) {
          var W = window, D = document, R = W.__wbReading;
          var sizeOn = o.min > 0 || o.scale !== 1;
          var any = sizeOn || o.bold || o.bars;
          if (!R) {
            if (!any) { return 'off'; }
            R = W.__wbReading = {rules: {}, count: 0, pending: [], timer: 0, done: new WeakSet(), observer: null};
          }
          var resized = (__RESIZED__), stronger = (__STRONGER__), mustKeep = (__KEEP__), barEdge = (__EDGE__);
          var attrs = ['data-wb-fs', 'data-wb-bold', 'data-wb-c', 'data-wb-bar'];

          function sheet() {
            var s = D.getElementById('__STYLE__');
            if (!s && D.documentElement) {
              s = D.createElement('style');
              s.id = '__STYLE__';
              (D.head || D.documentElement).appendChild(s);
            }
            return s;
          }
          function writeSheet() {
            var s = sheet(); if (!s) { return; }
            var text = '[data-wb-bar=top]{position:absolute!important}' +
              '[data-wb-bar=sticky]{position:relative!important;top:auto!important}' +
              '[data-wb-bar=bottom]{visibility:hidden!important}' +
              '[data-wb-bold]{font-weight:400!important}';
            for (var k in R.rules) { text += R.rules[k]; }
            if (s.textContent !== text) { s.textContent = text; }
          }
          function rule(key, css) {
            if (R.rules[key]) { return true; }
            if (R.count >= 400) { return false; }
            R.rules[key] = css; R.count++;
            return true;
          }
          function clear() {
            var marked = D.querySelectorAll('[data-wb-fs],[data-wb-bold],[data-wb-c],[data-wb-bar]');
            for (var i = 0; i < marked.length; i++) {
              for (var j = 0; j < attrs.length; j++) { marked[i].removeAttribute(attrs[j]); }
            }
            R.rules = {}; R.count = 0; R.done = new WeakSet(); R.pending = [];
          }
          function rgba(c) {
            var m = (c || '').match(/[\d.]+/g);
            if (!m || m.length < 3) { return null; }
            return [+m[0], +m[1], +m[2], m.length > 3 ? +m[3] : 1];
          }
          // The colour behind `el`: the first solid background up its ancestors (white at the
          // root), or null over an image, where no colour can be trusted.
          function background(el) {
            for (var e = el; e && e.nodeType === 1; e = e.parentElement) {
              var s = getComputedStyle(e);
              if (s.backgroundImage && s.backgroundImage !== 'none') { return null; }
              var c = rgba(s.backgroundColor);
              if (c && c[3] > 0.9) { return c.slice(0, 3); }
            }
            return [255, 255, 255];
          }
          // Every element under `root` that draws text of its own, or is a field.
          function textElements(root, into) {
            if (root.nodeType === 3) { root = root.parentElement; }
            if (!root || root.nodeType !== 1) { return; }
            var skip = {SCRIPT: 1, STYLE: 1, NOSCRIPT: 1, TEMPLATE: 1, HEAD: 1, TITLE: 1};
            var walker = D.createTreeWalker(root, NodeFilter.SHOW_TEXT, null);
            var n, p;
            if (/^(INPUT|SELECT|TEXTAREA|BUTTON)$/.test(root.tagName)) { into.add(root); }
            while ((n = walker.nextNode())) {
              p = n.parentElement;
              if (p && !skip[p.tagName] && !R.done.has(p) && /\S/.test(n.nodeValue)) { into.add(p); }
            }
            if (root.querySelectorAll) {
              var fields = root.querySelectorAll('input,select,textarea,button');
              for (var i = 0; i < fields.length; i++) { if (!R.done.has(fields[i])) { into.add(fields[i]); } }
            }
          }
          // Measures every new text element with the sheet off, so each one is read as the page
          // draws it, then marks the ones a choice changes.
          function scanText(roots) {
            if (!sizeOn && !o.bold) { return 0; }
            var found = new Set();
            roots.forEach(function(r) { if (r && (r === D || D.documentElement.contains(r))) { textElements(r === D ? D.documentElement : r, found); } });
            if (!found.size) { return 0; }
            var s = sheet();
            if (s) { s.disabled = true; }
            var plans = [];
            found.forEach(function(el) {
              R.done.add(el);
              var cs = getComputedStyle(el);
              var plan = {el: el};
              if (sizeOn) { plan.size = resized(parseFloat(cs.fontSize), cs.lineHeight, o.min, o.scale); }
              if (o.bold) {
                plan.light = (parseInt(cs.fontWeight, 10) || 400) < 400;
                var t = rgba(cs.color), bg = t && background(el);
                plan.color = bg ? stronger(t, bg) : null;
              }
              plans.push(plan);
            });
            if (s) { s.disabled = false; }
            plans.forEach(function(p) {
              if (p.size) {
                var key = String(p.size.size) + (p.size.line ? '_' + p.size.line : '');
                var css = 'font-size:' + p.size.size + 'px!important' + (p.size.line ? ';line-height:' + p.size.line + 'px!important' : '');
                if (rule('fs' + key, '[data-wb-fs="' + key + '"]{' + css + '}')) { p.el.setAttribute('data-wb-fs', key); }
              }
              if (p.light) { p.el.setAttribute('data-wb-bold', ''); }
              if (p.color) {
                var c = p.color.join('_');
                if (rule('c' + c, '[data-wb-c="' + c + '"]{color:rgb(' + p.color.join(',') + ')!important}')) {
                  p.el.setAttribute('data-wb-c', c);
                }
              }
            });
            writeSheet();
            return plans.length;
          }
          // The bars along the top and bottom of the screen now: the outermost fixed or sticky
          // ancestor of what is drawn at a few points along each edge.
          function scanBars() {
            if (!o.bars || !D.body) { return 0; }
            var w = innerWidth, h = innerHeight, seen = new Set(), positions = new Map(), found = 0;
            function position(e) {
              var p = positions.get(e);
              if (p === undefined) { p = getComputedStyle(e).position; positions.set(e, p); }
              return p;
            }
            var xs = [0.1, 0.3, 0.5, 0.7, 0.9], ys = [2, 40, h - 40, h - 2];
            for (var yi = 0; yi < ys.length; yi++) {
              for (var xi = 0; xi < xs.length; xi++) {
                var hits = D.elementsFromPoint(w * xs[xi], ys[yi]);
                for (var i = 0; i < hits.length; i++) {
                  var bar = null, pos = '';
                  for (var e = hits[i]; e && e !== D.body && e !== D.documentElement; e = e.parentElement) {
                    var p = position(e);
                    if (p === 'fixed' || p === 'sticky') { bar = e; pos = p; }
                  }
                  if (!bar || seen.has(bar)) { continue; }
                  seen.add(bar);
                  if (bar.hasAttribute('data-wb-bar')) { continue; }
                  var edge = barEdge(bar.getBoundingClientRect(), w, h);
                  if (!edge || mustKeep(bar)) { continue; }
                  bar.setAttribute('data-wb-bar', edge === 'bottom' ? 'bottom' : (pos === 'sticky' ? 'sticky' : 'top'));
                  found++;
                }
              }
            }
            return found;
          }
          // Runs what is pending. Many new nodes at once (a page building itself) are one scan of
          // the whole document, which skips what was measured already.
          function run() {
            R.timer = 0;
            var roots = R.pending.length > 200 || R.pending.indexOf(D) >= 0 ? [D] : R.pending;
            R.pending = [];
            var started = Date.now();
            var count = scanText(roots), bars = scanBars();
            R.ms = Date.now() - started;
            R.last = 'text ' + count + ', bars ' + bars + ', ' + R.ms + ' ms';
            return R.last;
          }
          // The observer and the listeners outlive this run, so they call the newest run through R.
          R.run = run;
          R.later = function() { if (!R.timer) { R.timer = setTimeout(function() { R.run(); }, 400); } };

          // A new run with new options starts over from the page as it draws itself.
          clear();
          if (!any) {
            var old = D.getElementById('__STYLE__');
            if (old) { old.parentNode.removeChild(old); }
            if (R.observer) { R.observer.disconnect(); R.observer = null; }
            R.later = function() {};
            return 'off';
          }
          writeSheet();
          function observe() {
            if (R.observer || !W.MutationObserver) { return; }
            R.observer = new MutationObserver(function(list) {
              for (var i = 0; i < list.length; i++) {
                var added = list[i].addedNodes;
                for (var j = 0; j < added.length; j++) { R.pending.push(added[j]); }
              }
              if (R.pending.length) { R.later(); }
            });
            R.observer.observe(D, {childList: true, subtree: true});
          }
          if (!R.listening) {
            R.listening = true;
            addEventListener('scroll', function() { if (R.o && R.o.bars) { R.later(); } }, {passive: true});
            addEventListener('resize', function() { R.later(); });
            addEventListener('load', function() { R.later(); });
          }
          R.o = o;
          if (D.readyState === 'loading') {
            // What the parser adds before then is in the first scan; watching it would only queue
            // every node of the page.
            D.addEventListener('DOMContentLoaded', function() { observe(); R.pending.push(D); R.run(); });
            return 'waiting';
          }
          observe();
          R.pending = [D];
          return run();
        }
        """#
        .replacingOccurrences(of: "__RESIZED__", with: resized)
        .replacingOccurrences(of: "__STRONGER__", with: strongerColor)
        .replacingOccurrences(of: "__KEEP__", with: mustKeep)
        .replacingOccurrences(of: "__EDGE__", with: barEdge)
        .replacingOccurrences(of: "__STYLE__", with: styleID)
}
