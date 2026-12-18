//
//  GamepadBridge.swift
//  BrowserCore
//
//  Gamepad API for page games (C46, docs/engine.md, Gamepad API). WebKit on tvOS has the API but
//  hands a controller's input only to the web view whose content view is the window's first
//  responder (WebKit's `UIGamepadProviderIOS.mm`), and this app never makes it one: presses go to
//  the browser, clicks are scripted. So `navigator.getGamepads()` stays empty here, as luna-atv
//  reports for its own WKWebView. This bridge gives the page the paired controller the browser
//  reads through GameController, in the W3C standard mapping
//  (https://w3c.github.io/gamepad/#remapping), from the page's world.
//

extension PageFunctions {
    /// `function(navigatorProto, win, tell, listen, later, now, installNow)`: the bridge, in the
    /// page's world at document start (`PageWorldScripts.videoShim`). Nothing is replaced until it
    /// installs: at once with `installNow` (a controller was in use when the page started),
    /// else when the browser's world says 'pad-hook' (one was used later). A page in a tvOS
    /// where nobody used one finds `getGamepads` WebKit's own, as everywhere else.
    ///
    /// Installed, `getGamepads` goes in through `replaceBuiltIn` (WebKit's `userAgent` getter as
    /// the brand check). Each call tells the browser's world 'pad-read', at most every 200 ms
    /// (`GamepadOwner`), and answers WebKit's own list with the bridge's pad in its first free
    /// slot, once the pad has been shown: from the first state with a button down, as WebKit
    /// shows a pad only after a press. Where WebKit's list already holds a standard pad (its own
    /// path worked), the bridge adds none. A button pressed and let go between two reads reads as
    /// pressed once, so a quick tap is not lost between a game's frames.
    ///
    /// The browser's world sends the state with 'pad-state' (`listen` hands over the event's
    /// detail, a `GamepadState.pageJSON` text, or `{"c":0}` when the pad goes). The pad is an object
    /// whose prototype is the page's `Gamepad.prototype`, with `id`, `index`, `connected`,
    /// `timestamp`, `mapping` 'standard', `axes` and `buttons` as its own values. `gamepadconnected`
    /// and `gamepaddisconnected` go to the window from a microtask (`later`), with the page's
    /// listeners called in tail position, so no frame of the browser's is in their stack. Strict
    /// Security turns the Gamepad API off; with no `getGamepads` the bridge does nothing.
    public static let gamepadBridge = """
        function(np, win, tell, listen, later, now, installNow) {
          'use strict';
          var describe = Object.getOwnPropertyDescriptor, define = Object.defineProperty, create = Object.create;
          var freeze = Object.freeze, setProto = Object.setPrototypeOf, apply = Reflect.apply, parse = JSON.parse;
          var own = np && describe(np, 'getGamepads'), webkit = own && own.value;
          var G = win.Gamepad, B = win.GamepadButton, GE = win.GamepadEvent, E = win.Event, nav = win.navigator;
          var ua = np && describe(np, 'userAgent');
          var dispatch = win.EventTarget && win.EventTarget.prototype.dispatchEvent;
          if (typeof webkit !== 'function' || !G || !E || !dispatch) { return; }
          var replace = \(replaceBuiltIn), installed = false;
          var state = null, shown = false, index = 0, sinceRead = [], lastTell = -Infinity;
          function put(o, name, value) { define(o, name, {value: value, enumerable: true, configurable: true}); }
          function list(self, args) {
            var l = apply(webkit, self, args);
            return l && typeof l.length === 'number' ? l : [];
          }
          function slot(l) {
            for (var i = 0; i < l.length; i++) { if (!l[i]) { return i; } }
            return l.length;
          }
          function make(s, at) {
            var pad = create(G.prototype), buttons = [], axes = [];
            for (var i = 0; i < s.b.length; i++) {
              var v = +s.b[i] || 0, held = sinceRead[i] === true && v < 0.5;
              var b = create(B ? B.prototype : Object.prototype);
              put(b, 'pressed', v >= 0.5 || held);
              put(b, 'touched', v > 0 || held);
              put(b, 'value', held ? 1 : v);
              buttons[i] = freeze(b);
            }
            for (var j = 0; j < s.a.length; j++) { axes[j] = +s.a[j] || 0; }
            put(pad, 'id', '' + s.id);
            put(pad, 'index', at);
            put(pad, 'connected', true);
            put(pad, 'timestamp', s.t);
            put(pad, 'mapping', 'standard');
            put(pad, 'axes', freeze(axes));
            put(pad, 'buttons', freeze(buttons));
            return freeze(pad);
          }
          function fire(type, pad) {
            var e = new E(type);
            if (GE) { setProto(e, GE.prototype); }
            put(e, 'gamepad', pad);
            later(function() { return apply(dispatch, win, [e]); });
          }
          function install() {
            if (installed) { return; }
            installed = true;
            replace(np, 'getGamepads', 'value', {getGamepads() {}}, function(self, args) {
              var t = now();
              if (!(t - lastTell < 200)) { lastTell = t; tell(win, 'pad-read'); }
              var l = list(self, args), out = [], standard = false;
              for (var i = 0; i < l.length; i++) {
                out[i] = l[i];
                if (l[i] && l[i].mapping === 'standard') { standard = true; }
              }
              if (shown && state && !standard) {
                var at = out[index] ? slot(out) : index;
                out[at] = make(state, at);
              }
              sinceRead = [];
              return out;
            }, ua && ua.get);
            listen('pad-state', function(detail) {
              var s = null;
              try { s = typeof detail === 'string' ? parse(detail) : null; } catch (err) { s = null; }
              if (!s) { return; }
              if (!s.c) {
                var gone = shown && state ? make(state, index) : null;
                state = null;
                shown = false;
                sinceRead = [];
                if (gone) { fire('gamepaddisconnected', gone); }
                return;
              }
              if (!s.b || !s.a) { return; }
              s.t = now();
              var pressed = false;
              for (var i = 0; i < s.b.length; i++) {
                if (s.b[i] >= 0.5) { sinceRead[i] = true; pressed = true; }
              }
              state = s;
              if (!shown && pressed) {
                shown = true;
                index = slot(list(nav, []));
                fire('gamepadconnected', make(s, index));
              }
            });
          }
          if (installNow) { install(); } else { listen('pad-hook', install); }
        }
        """
}
