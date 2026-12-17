//
//  PageFunctions.swift
//  BrowserCore
//
//  JavaScript functions the app's page scripts are built from, kept here so tests can run them
//  in JavaScriptCore against stand-in elements. Each is the source of one function expression.
//

import Foundation

public enum PageFunctions {

    /// The selector for an element marked editable: `contenteditable` with no value, `true` or
    /// `plaintext-only` (any value but `false`, in any case). `[contenteditable=true]` missed the
    /// first and the last; `[contenteditable]` alone took `false` too
    /// (docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md, `lint:editable`). An element
    /// inside one is editable as well: a script that has the element asks `isContentEditable`.
    public static let editableSelector = "[contenteditable]:not([contenteditable=false i])"

    /// `function(element) -> bool`: whether a form field can take input. A field counts when
    /// it is enabled, writable and rendered: it has a layout box (`getClientRects`) and is not
    /// `visibility: hidden`. `offsetParent` is not used, because it is null for every
    /// `position: fixed` element, which is where sign-in dialogs usually sit.
    public static let isUsableField = """
        function(el) {
          if (!el || el.disabled || el.readOnly) { return false; }
          if (!el.getClientRects || el.getClientRects().length === 0) { return false; }
          var style = window.getComputedStyle ? window.getComputedStyle(el) : null;
          return !style || style.visibility !== 'hidden';
        }
        """

    /// `function(element) -> bool`: whether an element is drawn, so text in it can be seen. It
    /// has a layout box (`getClientRects`) and is not `visibility: hidden`. Like `isUsableField`
    /// it does not test `offsetParent`, which is null for `position: fixed` banners and dialogs
    /// whose text Find on Page must still reach.
    public static let isRendered = """
        function(el) {
          if (!el || !el.getClientRects || el.getClientRects().length === 0) { return false; }
          var style = window.getComputedStyle ? window.getComputedStyle(el) : null;
          return !style || style.visibility !== 'hidden';
        }
        """

    /// `function(field) -> string`: presses Enter in `field` the way a keyboard does. It sends
    /// keydown, keypress and keyup. If the page lets keydown and keypress through and the field
    /// is a single-line text `<input>` in a form, it follows the HTML rules for implicit
    /// submission: with a submit button, the first one (the form's default button) is clicked,
    /// unless it is disabled; without one, the form is submitted (with validation and its submit
    /// event, through `requestSubmit`) only when it has no other text field, since a form of
    /// several fields and no button is not submitted by Enter. Returns "submitted", or "sent"
    /// when only the key events went out.
    public static let pressEnter = """
        function(field) {
          var init = {bubbles: true, cancelable: true, key: 'Enter', code: 'Enter', keyCode: 13, which: 13};
          var proceed = field.dispatchEvent(new KeyboardEvent('keydown', init));
          if (proceed) { proceed = field.dispatchEvent(new KeyboardEvent('keypress', init)); }
          field.dispatchEvent(new KeyboardEvent('keyup', init));
          var form = field.form;
          // The input types whose fields block implicit submission when a form has several.
          var text = ['text','search','url','tel','email','password','date','month','week','time','datetime-local','number'];
          function tag(el) { return (el.tagName || '').toLowerCase(); }
          function type(el) { return (el.type || (tag(el) === 'button' ? 'submit' : 'text')).toLowerCase(); }
          if (!proceed || !form || tag(field) !== 'input' || text.indexOf(type(field)) < 0) { return 'sent'; }
          var elements = form.elements || [], button = null, fields = 0;
          for (var i = 0; i < elements.length; i++) {
            var el = elements[i], t = type(el);
            if (!button && (tag(el) === 'button' || tag(el) === 'input') && (t === 'submit' || t === 'image')) { button = el; }
            if (tag(el) === 'input' && text.indexOf(t) >= 0) { fields++; }
          }
          if (button) {
            if (button.disabled) { return 'sent'; }
            button.click();
            return 'submitted';
          }
          if (fields > 1) { return 'sent'; }
          if (form.requestSubmit) { form.requestSubmit(); } else { form.submit(); }
          return 'submitted';
        }
        """

    /// `function(document, field) -> string`: the text of the `<label for=...>` that names
    /// `field`, or ''. It compares each label's `htmlFor` with the field's id instead of building
    /// a `label[for="..."]` selector, which throws on an id holding a quote or a backslash.
    public static let labelText = """
        function(doc, field) {
          if (!field || !field.id) { return ''; }
          var labels = doc.getElementsByTagName('label');
          for (var i = 0; i < labels.length; i++) {
            if (labels[i].htmlFor === field.id) { return labels[i].innerText || ''; }
          }
          return '';
        }
        """

    /// `function(path, localID) -> string`: the id the main frame hands out for a video in a
    /// same-origin frame. `path` is the frame indices from the main frame down (`frames[i]`);
    /// the main frame's own videos keep their plain id.
    public static let videoID = """
        function(path, id) { return path.length ? path.join('.') + ':' + id : id; }
        """

    /// `function(enlarged)`: undoes the in-page full screen in one document. `enlarged` holds
    /// `[element, styleAttribute]` pairs from before; each element gets its style attribute
    /// back and the list ends empty. A video among them is paused: while a page video plays,
    /// the Apple TV hands the Siri Remote's Play/Pause to it and the browser never sees the
    /// press, so a video left playing would take the next hold. No `webkitendfullscreen` is
    /// fired: in tvOS 27.2, on the Apple TV and in the simulator, one dispatched from script
    /// makes WebKit stop drawing the video (blank in the page, black when enlarged again)
    /// until its source loads again.
    public static let restoreEnlarged = """
        function(enlarged) {
          while (enlarged.length) {
            var item = enlarged.pop(), el = item[0];
            if (item[1] === null) { el.removeAttribute('style'); } else { el.setAttribute('style', item[1]); }
            if (el.tagName === 'VIDEO') { try { el.pause(); } catch (err) {} }
          }
        }
        """

    /// `function(o, name, part, shape, act, brand) -> bool`, made where it is written (it takes
    /// `Object.defineProperty`, `Reflect.apply` and `Proxy` then, so a script that holds it from
    /// document start calls none a page replaced later): how every script of the browser's in
    /// the page's world replaces a built-in, the method (`part` 'value') or getter ('get') `name` of
    /// prototype `o`. Every other way left a page a fixed text that names this browser
    /// (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md, "The source"):
    ///
    /// - What goes in is a `Proxy` of a method or getter of the object literal `shape`, which has
    ///   WebKit's name, `length`, no `prototype`, refuses `new`, and whose descriptor (enumerable,
    ///   configurable, writable for a method, no setter for a getter) is what WebKit gives. Through
    ///   any frame's `Function.prototype.toString` a page reads JavaScriptCore's text for every
    ///   proxy, `function ProxyObject() { [native code] }`, never the browser's source. It can
    ///   still tell the function is not WebKit's own.
    /// - A call runs `act(this, args)`, from the trap in tail position. All of it is strict, so a
    ///   page function `act` calls in tail position finds no frame of the browser's in a stack and
    ///   `caller` null; a call that forwards to WebKit's own does so in tail position, so an error it
    ///   throws has WebKit's frame, the proxy's unnamed native one, then the page's.
    /// - `brand`, a getter of WebKit's own that throws for a receiver of the wrong kind (a video's
    ///   `videoWidth`, an element's `tagName`): for such a receiver the call goes to WebKit's
    ///   own `name`, which throws its own error, as before the replacement. Without one, `act` gets
    ///   any receiver.
    ///
    /// Answers whether it replaced `name`. Shared by `fullscreenRequests`, `mediaSessionChain`,
    /// `iPhoneFullScreen` and `FetchedSubtitles.hook`; `PageWorldScriptsTests` fails on a page-world
    /// replacement whose source shows.
    public static let replaceBuiltIn = """
        (function() {
          'use strict';
          var describe = Object.getOwnPropertyDescriptor, define = Object.defineProperty, apply = Reflect.apply;
          var P = Proxy;
          return function(o, name, part, shape, act, brand) {
            var model = describe(shape, name), fn = model && model[part];
            if (!o || typeof fn !== 'function') { return false; }
            var had = describe(o, name), own = had && typeof had[part] === 'function' ? had[part] : fn;
            function branded(self) {
              if (typeof brand !== 'function') { return true; }
              try { apply(brand, self, []); return true; } catch (err) { return false; }
            }
            model[part] = new P(fn, {apply: function(target, self, args) {
              if (!branded(self)) { return apply(own, self, args); }
              return act(self, args);
            }});
            try { define(o, name, model); return true; } catch (err) { return false; }
          };
        })()
        """

    /// `function(documentProto)`: Full Screen Like an iPhone (docs/engine.md, Video), in the page's own
    /// world before the page's scripts. `document.fullscreenEnabled` and `webkitFullscreenEnabled`
    /// answer false, as on an iPhone, where only a video goes full screen
    /// (`webkitEnterFullscreen`). A player that adds its subtitles as a `<track>` only there then
    /// adds it, and the native player gets the track
    /// (docs/bugs/2026-12-13-script-drawn-subtitles-not-in-native-player.md). `requestFullscreen`
    /// stays WebKit's: a page that calls it without asking still goes full screen. The getters go
    /// in through `replaceBuiltIn`, with WebKit's own getter as the brand check.
    public static let iPhoneFullScreen = """
        function(dp) {
          'use strict';
          if (!dp) { return; }
          var replace = \(replaceBuiltIn), describe = Object.getOwnPropertyDescriptor;
          var shape = {get fullscreenEnabled() { return false; }, get webkitFullscreenEnabled() { return false; }};
          ['fullscreenEnabled', 'webkitFullscreenEnabled'].forEach(function(name) {
            if (!(name in dp)) { return; }
            var own = describe(dp, name);
            replace(dp, name, 'get', shape, function() { return false; }, own && own.get);
          });
        }
        """

    /// `function(video, begin) -> string`: tells the page its video entered or left full screen, as
    /// iPhone Safari does around its own player, while the native player shows the video with Full
    /// Screen Like an iPhone on. `webkitbeginfullscreen` is dispatched at the video: a page that
    /// shows its `<track>` then has done so when this returns ('video'). `webkitendfullscreen`
    /// cannot be: WebKit's `HTMLMediaElement::dispatchEvent` answers that type, on a video it holds
    /// in no full screen, with `exitVideoFullscreenForVideoElement`, and in tvOS 27.2 the video then
    /// stays undrawn until its media loads again (`restoreEnlarged`). So it is dispatched at the
    /// video's user agent shadow root, composed: the event reaches the page's listeners on the video
    /// as at its target (the shadow root's host), with the video as `target`, and the media element's
    /// own dispatch never runs ('shadow'). The bridge's world reads that root where WebKit gives it
    /// closed roots (tvOS 27). WebKit makes the root only for a video that has shown its controls;
    /// for one that never has, `controls` is set and put back at once, which makes it (the page can
    /// see the attribute change in a `MutationObserver`; nothing is drawn in between), and the
    /// event goes there ('controls'). Where neither gives a root, the page gets no end event
    /// ('none').
    public static let fullscreenEvent = """
        function(v, begin) {
          if (begin) {
            v.dispatchEvent(new Event('webkitbeginfullscreen'));
            return 'video';
          }
          var root = v.shadowRoot, how = 'shadow';
          if (!root) {
            var had = v.controls;
            v.controls = true;
            root = v.shadowRoot;
            v.controls = had;
            how = 'controls';
          }
          if (!root || typeof root.dispatchEvent !== 'function') { return 'none'; }
          root.dispatchEvent(new Event('webkitendfullscreen', {composed: true}));
          return how;
        }
        """

    /// `function(element) -> ShadowRoot | null`: the shadow root a page gave `element`, when this
    /// world can read it. Open roots answer in every world; in the video bridge's world, made with
    /// `allowAccessingClosedShadowRoots` (tvOS 27), closed ones answer too, and so do the user
    /// agent's own roots inside `<video>`, `<input>` and the like, which hold no page content. So
    /// only a host a page may give a shadow root counts: a custom element (a name with a hyphen) or
    /// one of the elements `attachShadow` accepts, as `PagePointer.deepElement` decides.
    public static let pageShadowRoot = """
        function(el) {
          var root = el && el.shadowRoot;
          if (!root || !root.querySelectorAll) { return null; }
          var tag = (typeof el.tagName === 'string' ? el.tagName : '').toUpperCase();
          var hosts = /^(ARTICLE|ASIDE|BLOCKQUOTE|BODY|DIV|FOOTER|H[1-6]|HEADER|MAIN|NAV|P|SECTION|SPAN)$/;
          return tag.indexOf('-') > 0 || hosts.test(tag) ? root : null;
        }
        """

    /// `function(root) -> [ShadowRoot]`: every shadow root a page made under `root` (a document,
    /// a shadow root or an element, whose own root counts) that this world can read
    /// (`pageShadowRoot`), nested ones included, up to 16 deep. Frames are not entered: each
    /// frame's document is walked on its own. One `querySelectorAll('*')` per tree, so the cost
    /// grows with the page's elements; it runs when the browser asks (Play Video, a held
    /// Play/Pause, a Select) and after the browser's clicks, not on every change of the page.
    public static let shadowRoots = """
        function(root) {
          var shadow = \(pageShadowRoot), out = [];
          function walk(r, depth) {
            if (depth > 16) { return; }
            var all = r.querySelectorAll('*');
            for (var i = 0; i < all.length; i++) {
              var sr = shadow(all[i]);
              if (sr) { out.push(sr); walk(sr, depth + 1); }
            }
          }
          if (!root || !root.querySelectorAll) { return out; }
          var own = root.nodeType === 1 ? shadow(root) : null;
          if (own) { out.push(own); walk(own, 1); }
          walk(root, 0);
          return out;
        }
        """

    /// `function(root) -> [video]`: the `<video>` elements under `root`, then those in every
    /// shadow root under it (`shadowRoots`). A player built as a web component keeps its video in
    /// its own shadow root, where `querySelectorAll` from the document does not look: the
    /// Internet Archive's `<play-av>` holds a JW Player video so
    /// (docs/bugs/2026-12-06-play-video-misses-internet-archive-player.md). A video slotted
    /// into a shadow root from the light tree is found once, in the light tree.
    public static let deepVideos = """
        function(root) {
          if (!root || !root.querySelectorAll) { return []; }
          var out = Array.prototype.slice.call(root.querySelectorAll('video'));
          var roots = (\(shadowRoots))(root);
          for (var i = 0; i < roots.length; i++) {
            var list = roots[i].querySelectorAll('video');
            for (var j = 0; j < list.length; j++) { out.push(list[j]); }
          }
          return out;
        }
        """

    /// `function(node) -> element | null`: the element above `node`, stepping from the top of a
    /// shadow root to its host, so a walk up from a player's control inside a web component
    /// reaches the page around it.
    public static let composedParent = """
        function(n) {
          if (!n) { return null; }
          if (n.parentElement) { return n.parentElement; }
          var p = n.parentNode;
          return p && p.nodeType === 11 && p.host ? p.host : null;
        }
        """

    /// `function(element, lastDown, document) -> video | null`: the video a page's full-screen
    /// request means. Players ask for full screen on their container, not the video, so: the
    /// element itself when it is a video; else its only video; else, walking up from what the
    /// last pointerdown hit, the first ancestor that holds exactly one video (the tile of a grid
    /// of players whose shared container asked); else the element's first video; else the
    /// document's first. After Nebula's `videoForElement` and Eugene's `findVideoForFullscreen`.
    /// "Holds" looks into shadow roots (`deepVideos`) and the walk up steps out of them
    /// (`composedParent`), so a player built as a web component counts as its container.
    public static let fullscreenVideo = """
        function(el, last, doc) {
          if (!el) { return null; }
          if (el.tagName === 'VIDEO') { return el; }
          var deep = \(deepVideos), up = \(composedParent);
          var inside = deep(el);
          if (inside.length === 1) { return inside[0]; }
          for (var n = last; n; n = up(n)) {
            if (n.tagName === 'VIDEO') { return n; }
            var held = deep(n);
            if (held.length === 1) { return held[0]; }
            if (held.length > 1) { break; }
          }
          if (inside.length) { return inside[0]; }
          return deep(doc)[0] || null;
        }
        """

    /// The most frames one full-screen request names (`fullscreenFrames`).
    public static let maximumFullscreenFrames = 8

    /// `function(el, framePath) -> [path]`: the frames a full-screen request on `el` means when
    /// `el` holds no video of its own: `el` itself when it is a frame, else the `<iframe>` and
    /// `<frame>` elements under it, shadow roots included, largest first, each as its path in the
    /// frame tree (`framePath`), at most `maximumFullscreenFrames`. A page that wraps another
    /// site's player frame asks full screen for the wrapper, and the video is out of this
    /// document's reach: the browser asks those frames for their video instead
    /// (`FullScreenRequest.framePaths`). After TV Bro's `e0a6bcc`, which tells such frames by
    /// `postMessage`. Empty when `el` is or holds a video, so `fullscreenVideo` decides, and for
    /// a frame whose place cannot be found (a path with -1).
    public static let fullscreenFrames = """
        function(el, framePath) {
          if (!el || el.tagName === 'VIDEO' || !el.querySelectorAll) { return []; }
          if ((\(deepVideos))(el).length) { return []; }
          var list = el.tagName === 'IFRAME' || el.tagName === 'FRAME' ? [el]
            : Array.prototype.slice.call(el.querySelectorAll('iframe, frame'));
          var roots = (\(shadowRoots))(el);
          for (var i = 0; i < roots.length; i++) {
            var inner = roots[i].querySelectorAll('iframe, frame');
            for (var j = 0; j < inner.length; j++) { list.push(inner[j]); }
          }
          var found = [], seen = {};
          for (var k = 0; k < list.length; k++) {
            var w = list[k].contentWindow, path = w ? framePath(w) : '';
            if (!path || seen[path] || ('.' + path + '.').indexOf('.-1.') >= 0) { continue; }
            seen[path] = true;
            var r = list[k].getBoundingClientRect();
            found.push({path: path, area: Math.max(0, r.width) * Math.max(0, r.height), at: k});
          }
          found.sort(function(a, b) { return b.area - a.area || a.at - b.at; });
          return found.slice(0, \(maximumFullscreenFrames)).map(function(f) { return f.path; });
        }
        """

    /// `function(videoProto, elementProto, documentProto, tell)`: the video shim's full-screen entry
    /// points, run in the page's own world, since a page's own calls can only be caught there.
    /// `tell(target, kind)` hands `target` to the video bridge in the browser's world
    /// (`videoRequests`) and answers whether the bridge took it: 'video' from a video's
    /// `webkitEnterFullscreen`, 'element' from `requestFullscreen` and its webkit names, 'native'
    /// when the page asks whether a video shows in the native player (`webkitDisplayingFullscreen`,
    /// and `webkitPresentationMode`, which then answers 'fullscreen' and otherwise WebKit's own).
    /// The browser decides what opens (`FullScreenRequest`, `FullScreenPlayer`). With element full
    /// screen (the real `requestFullscreen` exists) the element always goes full screen in WebKit and
    /// the request is told as well, so Site's Player needs nothing from the page. Without element
    /// full screen, the stand-ins after Nebula's `BrowserFakeFullscreenScript`: `fullscreenEnabled`
    /// true, `fullscreenElement` null, a no-op exit, and a request that only tells, resolving when
    /// the bridge found a video. `webkitSupportsFullscreen` is true even before a video has data,
    /// where WebKit says false (measured 2026-12-01), so players show their full-screen button.
    ///
    /// Each replacement goes in through `replaceBuiltIn`: a proxy of an object literal's method or
    /// getter, whose name, length, missing `prototype`, `new` and attributes answer as WebKit's do,
    /// and whose text through `Function.prototype.toString` is JavaScriptCore's for any proxy, not
    /// the browser's source (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md). A video's
    /// methods and getters take only a video (the brand check is `videoWidth`), an element's
    /// requests only an element (`tagName`); anything else goes to WebKit's own, which throws as
    /// before. WebKit's own Picture in Picture is off in the web view's configuration
    /// (`allowsPictureInPictureMediaPlayback`); where a WebKit has the standard API,
    /// `requestPictureInPicture` rejects and `pictureInPictureEnabled` is false.
    public static let fullscreenRequests = """
        function(vp, ep, dp, tell) {
          'use strict';
          var apply = Reflect.apply, P = Promise, resolve = P.resolve, reject = P.reject, TE = TypeError;
          var DE = typeof DOMException === 'function' ? DOMException : TE;
          var replace = \(replaceBuiltIn), describe = Object.getOwnPropertyDescriptor;
          function getter(o, name) { var d = o && describe(o, name); return d && d.get; }
          var mode = getter(vp, 'webkitPresentationMode'), isVideo = getter(vp, 'videoWidth'), isElement = getter(ep, 'tagName');
          var video = {
            webkitEnterFullscreen() {}, webkitEnterFullScreen() {}, requestPictureInPicture() {},
            get webkitSupportsFullscreen() { return true; }, get webkitDisplayingFullscreen() { return false; },
            get webkitPresentationMode() { return ''; }
          };
          function enter(self) { tell(self, 'video'); }
          if (vp) {
            ['webkitEnterFullscreen', 'webkitEnterFullScreen'].forEach(function(name) {
              if (name in vp) { replace(vp, name, 'value', video, enter, isVideo); }
            });
            if ('requestPictureInPicture' in vp) {
              replace(vp, 'requestPictureInPicture', 'value', video, function() {
                return apply(reject, P, [new DE('Picture in Picture is not available', 'NotSupportedError')]);
              }, isVideo);
            }
            replace(vp, 'webkitSupportsFullscreen', 'get', video, function() { return true; }, isVideo);
            replace(vp, 'webkitDisplayingFullscreen', 'get', video, function(self) { return tell(self, 'native'); }, isVideo);
            if (mode) {
              replace(vp, 'webkitPresentationMode', 'get', video, function(self) {
                return tell(self, 'native') ? 'fullscreen' : apply(mode, self, []);
              }, isVideo);
            }
          }
          if (dp && 'pictureInPictureEnabled' in dp) {
            replace(dp, 'pictureInPictureEnabled', 'get', {get pictureInPictureEnabled() { return false; }},
              function() { return false; }, getter(dp, 'pictureInPictureEnabled'));
          }
          if (!ep) { return; }
          var names = ['requestFullscreen', 'webkitRequestFullscreen', 'webkitRequestFullScreen'];
          var real = {requestFullscreen: ep.requestFullscreen, webkitRequestFullscreen: ep.webkitRequestFullscreen,
                      webkitRequestFullScreen: ep.webkitRequestFullScreen};
          var requests = {requestFullscreen() {}, webkitRequestFullscreen() {}, webkitRequestFullScreen() {}};
          if (real.requestFullscreen) {
            names.forEach(function(name) {
              if (!real[name]) { return; }
              replace(ep, name, 'value', requests, function(self, args) {
                var done = apply(real[name], self, args);
                tell(self, 'element');
                return done;
              }, isElement);
            });
            return;
          }
          var stand = {
            get fullscreenEnabled() { return true; }, get webkitFullscreenEnabled() { return true; },
            get fullscreenElement() { return null; }, get webkitFullscreenElement() { return null; },
            get webkitCurrentFullScreenElement() { return null; },
            exitFullscreen() {}, webkitExitFullscreen() {}, webkitCancelFullScreen() {}
          };
          replace(ep, 'requestFullscreen', 'value', requests, function(self) {
            return tell(self, 'element') ? apply(resolve, P, []) : apply(reject, P, [new TE('No video to show full screen')]);
          }, isElement);
          ['webkitRequestFullscreen', 'webkitRequestFullScreen'].forEach(function(name) {
            replace(ep, name, 'value', requests, function(self) { tell(self, 'element'); }, isElement);
          });
          if (dp) {
            ['fullscreenEnabled', 'webkitFullscreenEnabled'].forEach(function(name) {
              replace(dp, name, 'get', stand, function() { return true; });
            });
            ['fullscreenElement', 'webkitFullscreenElement', 'webkitCurrentFullScreenElement'].forEach(function(name) {
              replace(dp, name, 'get', stand, function() { return null; });
            });
            replace(dp, 'exitFullscreen', 'value', stand, function() { return apply(resolve, P, []); });
            ['webkitExitFullscreen', 'webkitCancelFullScreen'].forEach(function(name) {
              replace(dp, name, 'value', stand, function() {});
            });
          }
        }
        """

    /// `function(window, channel, post, find, native)`: the video bridge's side of the shim
    /// (`fullscreenRequests`, `mediaSessionChain` has its own listener in `mediaState`), in the
    /// browser's world. The shim tells by dispatching an event of type `channel` + kind at the
    /// video or the element, composed and cancelable. This listens for each kind on `window`,
    /// capturing, from document start, so it runs before any listener of the page's, and stops the
    /// event there: the page never hears it. `channel` is made at random per main-frame navigation
    /// (`PageWorldNames.channel`), so a page cannot send such an event itself and see it vanish
    /// (with a known type it could, measured 2026-12-01). A page that read it in a frame it
    /// prepared can send these events: each asks no more than the call it stands for, which the
    /// page can make anyway. The node is the first of the event's composed path, so a video in a
    /// shadow root counts where this world may read the root.
    /// 'video' posts the video with `post(video, 'video')`; 'element' first lets `framed(element)`
    /// post the frames the request means when the element holds no video but holds frames
    /// (`fullscreenFrames`; it answers whether it posted), else posts the video the request means
    /// (`find(element)`, `fullscreenVideo`) as 'element', and answers whether either did;
    /// 'native' answers whether `native`, the WeakSet of videos the native player shows, holds it.
    /// 'subtitle' is told at `window` with the address of a subtitle file the page's script read
    /// as its `detail` (`FetchedSubtitles.hook`), handed to `fetched(detail)`; a page that forges
    /// one only adds a file to its own video's list, as a `<track>` of its own would.
    public static let videoRequests = """
        function(win, channel, post, find, native, framed, fetched) {
          function on(kind, act) {
            win.addEventListener(channel + kind, function(e) {
              e.stopImmediatePropagation();
              var path = e.composedPath ? e.composedPath() : [], node = path[0] || e.target;
              if (node && act(node)) { e.preventDefault(); }
            }, true);
          }
          on('video', function(v) {
            if (v.tagName === 'VIDEO') { post(v, 'video'); }
            return false;
          });
          on('element', function(el) {
            if (framed && framed(el)) { return true; }
            var v = find(el);
            if (v) { post(v, 'element'); }
            return !!v;
          });
          on('native', function(v) { return native.has(v); });
          if (fetched) {
            win.addEventListener(channel + 'subtitle', function(e) {
              e.stopImmediatePropagation();
              if (typeof e.detail === 'string') { fetched(e.detail); }
            }, true);
          }
        }
        """

    /// `function(sessionProto, window, tell, listen, later)`: the media session chain, run in the
    /// page's own world in every frame before the page's scripts. WebKit gives a Play/Pause press to
    /// the media session's `play` or `pause` handler, and the browser's own handlers for those two
    /// stay WebKit's (`mediaState`, in the browser's world): a press reaches the app only through
    /// a function of the browser's world that WebKit called. A page that sets its own `play` or
    /// `pause` handler gets it kept here instead, and the browser's world is told it has one
    /// ('session.set.<action>', 'session.unset.<action>' when it removes it); on a press that world
    /// asks for it to run ('session.run.<action>', heard through `listen(kind, then)`), and it runs
    /// after a microtask (`later`), once the event is over. Run at once, the page's handler read the
    /// event's type, the channel, from `window.event` (measured in tvOS 27.2,
    /// docs/research/2026-12-03-prepared-frame-fix). A page that sends these events itself, having
    /// read the channel in a frame it prepared, only runs or drops its own handler: nothing here
    /// tells the app of a press (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md; until
    /// 2026-12-04 the wrapper in the slot told 'session.play', and the app took a page's own
    /// event for the user's press). A call from another frame's session, or with a handler that is
    /// neither a function nor null, goes to WebKit's own `setActionHandler` as it is. A page's own
    /// `seekforward`, `seekbackward` or `seekto` handler is set as it is (it replaces the browser's,
    /// C18); one the page removes brings the browser's back ('session.reset.<action>').
    /// `tell(window, kind)` dispatches as `fullscreenRequests` says. The replacement goes in through
    /// `replaceBuiltIn`, so its name, length, `new` and `toString` answer as for any proxy of a
    /// WebKit method, and the page's handler runs in tail position from strict code: it finds no
    /// frame of the browser's in its stack and `caller` null (before 2026-12-18 its `caller` was
    /// the chain's own function, whose source a page could read). Anything WebKit would refuse, and
    /// a call on another session than this frame's, goes to WebKit's own first, in tail position.
    /// Does nothing where the Media Session API is off (Hide What's Playing).
    public static let mediaSessionChain = """
        function(proto, win, tell, listen, later) {
          'use strict';
          var original = proto && proto.setActionHandler;
          if (typeof original !== 'function') { return; }
          var apply = Reflect.apply, session = win.navigator && win.navigator.mediaSession;
          var pages = {play: null, pause: null}, replace = \(replaceBuiltIn);
          function seek(action) { return action === 'seekforward' || action === 'seekbackward' || action === 'seekto'; }
          ['play', 'pause'].forEach(function(action) {
            listen('session.run.' + action, function() {
              var page = pages[action];
              if (page) { later(function() { return apply(page, undefined, [{action: action}]); }); }
            });
          });
          replace(proto, 'setActionHandler', 'value', {setActionHandler(action, handler) {}}, function(self, args) {
            var action = args[0], handler = args[1];
            var none = handler === null || handler === undefined;
            if (self !== session || args.length < 2 || (!none && typeof handler !== 'function')) {
              return apply(original, self, args);
            }
            if (seek(action) && none) {
              var removed = apply(original, self, args);
              tell(win, 'session.reset.' + action);
              return removed;
            }
            if (action !== 'play' && action !== 'pause') { return apply(original, self, args); }
            pages[action] = none ? null : handler;
            tell(win, (none ? 'session.unset.' : 'session.set.') + action);
          });
        }
        """

    /// `function(document, idOf, isAd, isNative, send)`: reports each video of `document` that starts
    /// playing, for When You Start a Video (`StartedVideo`, `NativeOnPlay`). On `play` (as soon
    /// as the page asks) and again on `playing` (once data came, when a player that set a `blob:`
    /// source may have loaded a stream the browser could capture by then), `send` gets
    /// `{via: 'play', id, event, width, height, muted, loop, ad, duration, live}`: the size is the
    /// video's box in CSS pixels, `ad` is `isAd(video)`, `duration` the length in seconds or null
    /// while it is unknown, `live` true for a live stream (an infinite length). Only that much: the source and tracks are asked for
    /// only when the browser opens the video. A video the native player shows (`isNative(video)`)
    /// is not reported; audio is not either.
    ///
    /// Media events are not composed: one fired at a video inside a shadow root stops at that
    /// root and never reaches the document. So this returns `watch(root)`, which listens on a
    /// shadow root the same way, once per root; the video bridge hands it each root it finds
    /// (`shadowRoots`). A video slotted into a shadow root from the light tree passes through that
    /// root on its way to the document and is reported only there.
    public static let startedVideos = """
        function(doc, idOf, isAd, isNative, send) {
          var watched = new WeakSet();
          function watch(root) {
            if (!root || !root.addEventListener || watched.has(root)) { return; }
            watched.add(root);
            ['play', 'playing'].forEach(function(type) {
              root.addEventListener(type, function(e) {
                var v = e.target;
                if (!v || v.tagName !== 'VIDEO' || isNative(v)) { return; }
                if (root !== doc && v.getRootNode && v.getRootNode() !== root) { return; }
                var r = v.getBoundingClientRect();
                var d = v.duration;
                send({via: 'play', id: idOf(v), event: type, width: r.width, height: r.height,
                      muted: !!(v.muted || v.volume === 0), loop: !!v.loop, ad: !!isAd(v),
                      duration: d > 0 && isFinite(d) ? d : null, live: d === Infinity});
              }, true);
            });
          }
          watch(doc);
          return watch;
        }
        """

    /// `function(doc, types, report) -> watch(root)`: hears the media events `types` of every
    /// `<video>` and `<audio>` in `doc`, and `report(element, type)` gets each, for Now Playing's
    /// media report (`PageScripts.mediaState`). Listens on `doc`, capturing, since media events do
    /// not bubble; they are not composed either, so one at a video in a shadow root never reaches
    /// the document. `watch(root)` listens on a shadow root the same way, once per root: the video
    /// bridge hands it each root its sweeps find (`shadowRoots`, the native player's finder), so
    /// Now Playing hears the videos the native player finds. A video slotted into a shadow root
    /// from the light tree passes through that root on its way to the document and is reported
    /// only there, as `startedVideos` does.
    public static let mediaEvents = """
        function(doc, types, report) {
          var watched = new WeakSet();
          function watch(root) {
            if (!root || !root.addEventListener || watched.has(root)) { return; }
            watched.add(root);
            types.forEach(function(type) {
              root.addEventListener(type, function(e) {
                var m = e.target;
                if (!m || (m.tagName !== 'VIDEO' && m.tagName !== 'AUDIO')) { return; }
                if (root !== doc && m.getRootNode && m.getRootNode() !== root) { return; }
                report(m, type);
              }, true);
            });
          }
          watch(doc);
          return watch;
        }
        """

    /// `function(element, looksLikePlay) -> {v, how} | null`: the video a Select on `element`
    /// means, for opening it at once (`SelectedVideo`, `NativeOnPlay.opensAtSelect`). The
    /// element or one of its three nearest ancestors is the video (`how` 'video'), or is a play
    /// control (`looksLikePlay`, `looksLikePlayControl`) whose nearest container with a video
    /// holds exactly one, within four levels (`how` 'control'). Anything else, a bare overlay
    /// over the video included, is not clear enough: null, and the page gets the click. Ancestors
    /// and containers reach through shadow roots (`composedParent`, `deepVideos`).
    public static let selectedVideo = """
        function(el, looksLikePlay) {
          var parent = \(composedParent), deep = \(deepVideos);
          for (var n = el, depth = 0; n && n.nodeType === 1 && depth < 4; n = parent(n), depth++) {
            if (n.tagName === 'VIDEO') { return {v: n, how: 'video'}; }
            if (!looksLikePlay(n)) { continue; }
            for (var up = parent(n), level = 0; up && level < 4; up = parent(up), level++) {
              var videos = deep(up);
              if (videos.length === 1) { return {v: videos[0], how: 'control'}; }
              if (videos.length > 1) { return null; }
            }
            return null;
          }
          return null;
        }
        """

    /// `function(video) -> bool`: whether a video plays an ad, judged by names alone: the video
    /// or one of its five nearest ancestors below the body has an id or class word that is `ad`, `ads`,
    /// `advert`, `preroll`, `midroll`, `postroll`, `vast` or `ima` on its own or between dashes
    /// and underscores (`ad-container`, `vjs-ad-playing`, `jw-flag-ads`, `ima-ad-container`).
    /// Cheap, and only as good as the player's naming: an ad in a player that names nothing,
    /// or one that plays in the film's own element under unmarked classes, is not seen. "Header",
    /// "load" and "shadow" do not count, since the word must stand alone. The body and the root
    /// are not read: sites mark them for their ads (`has-ads`, `no-ads`) whatever plays. The walk
    /// up steps from a shadow root to its host (`composedParent`).
    public static let looksLikeAdVideo = """
        function(v) {
          var word = /(^|[-_])(ad|ads|advert|advertisement|preroll|midroll|postroll|vast|ima)([-_]|$)/;
          var parent = \(composedParent);
          for (var el = v, depth = 0; el && el.nodeType === 1 && el.tagName !== 'BODY' && el.tagName !== 'HTML' && depth < 6;
               el = parent(el), depth++) {
            var cls = typeof el.className === 'string' ? el.className : (el.getAttribute && el.getAttribute('class')) || '';
            var names = ((el.id || '') + ' ' + cls).toLowerCase().split(/\\s+/);
            for (var i = 0; i < names.length; i++) { if (names[i] && word.test(names[i])) { return true; } }
          }
          return false;
        }
        """

    /// `function(videos, x, y) -> index`: which of several videos the user means when none is
    /// under the pointer. `videos` are `{l, t, r, b, paused, muted, loop}` (viewport rectangles);
    /// `x`, `y` the pointer, or null without one. Videos under 200 by 112 points and muted
    /// looping ones (hover previews, background loops) are left out while another remains. A
    /// playing video comes before a paused one; then the nearest to the pointer by the distance
    /// to its edges, so a control bar under a video counts as that video; without a pointer, the
    /// largest. -1 for none. After Nebula's `BrowserMediaBridgeScript` and
    /// `BrowserDOMInteractionService`.
    public static let chooseVideo = """
        function(list, x, y) {
          function big(c) { return c.r - c.l >= 200 && c.b - c.t >= 112 && !(c.muted && c.loop); }
          var pool = [];
          for (var i = 0; i < list.length; i++) { if (big(list[i])) { pool.push(i); } }
          if (!pool.length) { for (var j = 0; j < list.length; j++) { pool.push(j); } }
          var best = -1, bestPlaying = false, bestScore = 0;
          pool.forEach(function(k) {
            var c = list[k], playing = !c.paused, score;
            if (x === null || y === null) {
              score = -(c.r - c.l) * (c.b - c.t);
            } else {
              var dx = Math.max(c.l - x, 0, x - c.r), dy = Math.max(c.t - y, 0, y - c.b);
              score = Math.sqrt(dx * dx + dy * dy);
            }
            if (best < 0 || (playing && !bestPlaying) || (playing === bestPlaying && score < bestScore)) {
              best = k; bestPlaying = playing; bestScore = score;
            }
          });
          return best;
        }
        """

    /// `function(element) -> bool`: whether an element looks like a player's play control, by its
    /// id, class, `aria-label` and `title`: the word play, watch or resume on its own ("Play
    /// video", `vjs-big-play-button`), or a usual play-button class (`ytp-large-play-button`,
    /// `playbutton`). "player", "playlist", "autoplay" and "display" do not count, nor does a
    /// close or dismiss control. In another language a label or title counts when it is, whole,
    /// a player's word for Play ("Wiedergabe", "再生"), and an element whose label or title is its
    /// word for Pause or Close never does (`PageWords.playLabels`, `notPlayLabels`, every language:
    /// the page's language is not the app's). The English words stay here because ids and
    /// classes are English whatever the page's language. After Nebula's `browserMatchesVideoIntent`.
    public static let looksLikePlayControl = """
        (function() {
          var fold = \(PageWords.foldScript);
          var play = \(PageWords.jsonArray(PageWords.union(\.playLabels).map(PageWords.fold)));
          var notPlay = \(PageWords.jsonArray(PageWords.union(\.notPlayLabels).map(PageWords.fold)));
          return function(el) {
            if (!el || !el.getAttribute) { return false; }
            var cls = typeof el.className === 'string' ? el.className : (el.getAttribute('class') || '');
            var labels = [fold(el.getAttribute('aria-label')), fold(el.getAttribute('title'))].filter(Boolean);
            var text = [el.id || '', cls, el.getAttribute('aria-label') || '', el.getAttribute('title') || '']
              .join(' ').toLowerCase();
            if (!text.trim()) { return false; }
            if (labels.some(function(l) { return notPlay.indexOf(l) >= 0; })) { return false; }
            if (/(^|[^a-z])(close|dismiss|cancel|pause|stop)([^a-z]|$)/.test(text)) { return false; }
            if (labels.some(function(l) { return play.indexOf(l) >= 0; })) { return true; }
            if (/(^|[^a-z])(play|watch|resume)([^a-z]|$)/.test(text)) { return true; }
            return /play-?(button|btn|icon)|large-play|big-play/.test(text);
          };
        })()
        """

    /// The players in frames from another origin that take a pause command by `postMessage`, for
    /// when WebKit's `pauseAllMediaPlayback` is missing: YouTube's embed (which listens only when
    /// the page loaded it with `enablejsapi=1`) and Vimeo's. As JSON for `pauseEverything`: each
    /// rule has the frame hosts, the path the embed's address starts with, and the message.
    public static let embedPauseRules = """
        [{"hosts": ["www.youtube.com", "youtube.com", "m.youtube.com", "www.youtube-nocookie.com", "youtube-nocookie.com"],
          "path": "/embed/", "message": "{\\"event\\":\\"command\\",\\"func\\":\\"pauseVideo\\",\\"args\\":\\"\\"}"},
         {"hosts": ["player.vimeo.com"], "path": "/video/", "message": "{\\"method\\":\\"pause\\"}"}]
        """

    /// `function(document, rules) -> "media,embeds"`: pauses every `<video>` and `<audio>` in
    /// `document` and its same-origin frames, and sends each frame from another origin that
    /// matches one of `rules` (`embedPauseRules`) its pause command, addressed to that frame's
    /// origin only. Returns how many of each it reached. The fallback when WebKit's
    /// `pauseAllMediaPlayback` is missing, which otherwise leaves cross-origin players playing.
    public static let pauseEverything = """
        function(doc, rules) {
          var media = 0, embeds = 0;
          function command(src) {
            var m = /^(https?:)\\/\\/([^\\/?#:]+)(:\\d+)?(\\/[^?#]*)?/i.exec(src || '');
            if (!m) { return null; }
            var host = m[2].toLowerCase(), path = m[4] || '/';
            for (var i = 0; i < rules.length; i++) {
              if (rules[i].hosts.indexOf(host) >= 0 && path.indexOf(rules[i].path) === 0) {
                return {origin: m[1].toLowerCase() + '//' + host + (m[3] || ''), message: rules[i].message};
              }
            }
            return null;
          }
          (function walk(d, depth) {
            var list = d.querySelectorAll('video, audio');
            for (var i = 0; i < list.length; i++) { try { list[i].pause(); media++; } catch (err) {} }
            var frames = d.querySelectorAll('iframe');
            for (var j = 0; j < frames.length; j++) {
              var f = frames[j], cmd = command(f.src);
              if (cmd) {
                try { f.contentWindow.postMessage(cmd.message, cmd.origin); embeds++; } catch (err) {}
                continue;
              }
              if (depth >= 3) { continue; }
              var sub = null;
              try { sub = f.contentDocument; } catch (err) { sub = null; }
              if (sub && sub.querySelectorAll) { walk(sub, depth + 1); }
            }
          })(doc, 0);
          return media + ',' + embeds;
        }
        """

    /// `function(window, id) -> {win, id} | null`: finds the frame window that owns a video id
    /// made by `videoID`, walking `frames[i]` from `window`, and the id within that frame. Null
    /// when a frame on the way is gone or cannot be reached (another origin now).
    public static let videoRoute = """
        function(win, id) {
          var colon = id.indexOf(':');
          if (colon < 0) { return {win: win, id: id}; }
          var steps = id.slice(0, colon).split('.');
          try {
            for (var i = 0; i < steps.length; i++) {
              var n = parseInt(steps[i], 10);
              if (!(n >= 0) || !win.frames || n >= win.frames.length) { return null; }
              win = win.frames[n];
              if (!win || !win.__wbVideo) { return null; }
            }
          } catch (err) { return null; }
          return {win: win, id: id.slice(colon + 1)};
        }
        """

    /// `function(doc, key, keyCode, type, repeat) -> string`: Keyboard mode's script route
    /// (`KeyDelivery.script`). Dispatches a `KeyboardEvent` of `type` (keydown, keypress or keyup)
    /// at the element that has focus, followed into open shadow roots and same-origin frames, else
    /// at the body; it bubbles and can be cancelled, as a keyboard's does. `keyCode` and `which`
    /// are set too, which TV layouts read: through the constructor where it takes them, else as
    /// properties of the event. Returns the target's id or tag name, for the log.
    public static let sendKey = """
        function(doc, key, keyCode, type, repeat) {
          var el = doc.activeElement;
          for (var depth = 0; el && depth < 8; depth++) {
            var next = null;
            if (el.shadowRoot && el.shadowRoot.activeElement) { next = el.shadowRoot.activeElement; }
            else {
              var inner = null;
              try { inner = el.contentDocument; } catch (err) { inner = null; }
              if (inner && inner.activeElement) { doc = inner; next = inner.activeElement; }
            }
            if (!next) { break; }
            el = next;
          }
          var target = el || doc.body || doc.documentElement;
          if (!target) { return ''; }
          var view = (target.ownerDocument && target.ownerDocument.defaultView) || window;
          var Make = view.KeyboardEvent || KeyboardEvent;
          var init = {key: key, code: key, keyCode: keyCode, which: keyCode, charCode: type === 'keypress' ? keyCode : 0,
                      repeat: repeat, bubbles: true, cancelable: true, composed: true};
          var ev = new Make(type, init);
          if (ev.keyCode !== keyCode) {
            try {
              Object.defineProperty(ev, 'keyCode', {get: function() { return keyCode; }});
              Object.defineProperty(ev, 'which', {get: function() { return keyCode; }});
            } catch (err) {}
          }
          target.dispatchEvent(ev);
          return target.id || target.nodeName || '';
        }
        """
}
