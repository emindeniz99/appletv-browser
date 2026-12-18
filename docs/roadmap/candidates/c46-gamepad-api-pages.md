# C46: Gamepad API for pages

Area: Other. Row C46 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as the bridge
([`2026-12-18-gamepad-api-for-pages.md`](../done/2026-12-18-gamepad-api-for-pages.md)).

**The question.** Does a paired controller reach `navigator.getGamepads()`
in a WKWebView on tvOS 27?

**The finding, from WebKit's source** (main, read 2026-12-18; details in
[`engine.md`, Gamepad API](../../engine.md#gamepad-api)):

- The API is built (`ENABLE_GAMEPAD` 1 on Cocoa but watchOS,
  `Source/WTF/wtf/PlatformEnableCocoa.h`) and on by default
  (`GamepadsEnabled`, `UnifiedWebPreferences.yaml`), off in Lockdown Mode.
  A web view needs no preference.
- The UI process passes a controller's input only to the web view whose
  `WKContentView` is the key window's first responder
  (`UIGamepadProviderIOS.mm`, `platformWebPageProxyForGamepadInput`), and
  without one it does not watch controllers at all. This app's content
  views are never first responder: the browser's surface takes the
  remote's presses. So pages see an empty list, as luna-atv's README
  reports for its own WKWebView.
- Making the content view first responder would hand it the remote's
  presses too, the clickpad included, which the browser's pointer needs.
  The TV run logs whether WebKit's path is open (device checklist 116).

**Options.**

1. A bridge: `GCController` read by the browser, given to the page's
   `getGamepads()` in the W3C standard mapping. Taken.
2. Make the content view first responder while a page polls. WebKit would
   then do it all, but the remote's presses would go to WebKit, and when
   to switch has no signal before the page reads.
3. Nothing: page games stay without a controller.

**The bridge** (`PageFunctions.gamepadBridge`): in the page world, only
once a controller has been used since it connected (one used after a page
started readies that page's main frame when it is on screen, its other
frames at their next load). Connected alone is not enough: the tvOS
simulator reports an MFi controller with none attached, and with the
bridge tied to the connection every page there found `getGamepads`
replaced (the merge gate's PageIsolationTests, 2026-12-18). It
replaces `Navigator.prototype.getGamepads` through `replaceBuiltIn`, so
the page reads native code, and builds pads from WebKit's own `Gamepad`
and `GamepadButton` prototypes. The pad shows after its first button
press, named as WebKit names one; a quick tap between two frames still
reads once as pressed. A standard pad in WebKit's own list wins. The page
world tells the browser's world of reads at most every 0.2 s; that is how
the browser knows a game polls (C2, option 4) and which frames to send
the state to.

