# Real hover on tvOS 27.2

Can the app make WebKit hover where the browser's pointer is, so that a page
updates `:hover` and gets trusted `mouseover`, `mouseenter`, `mousemove` and
`mouseout` as under a desktop mouse? Measured on 2026-11-09 in the tvOS 27.2
simulator (Apple TV 4K, 2nd generation, pool simulator `WB-Pool-tv2`, runtime
24K150), Debug build, branch `feat/pointer-hover`. Not tried on an Apple TV.

## Answer

Yes, through the private method Trusted Clicks already use:
`-[WKWebView _performInteraction:completionHandler:]` with a
`_WKTextExtractionInteraction` whose action is hover (7) and whose location
is the pointer. WebKit runs its own mouse move there
(`EventHandler::handleMouseMoveEvent` with no button down), so `:hover`,
pointer and mouse events and their enter and leave chains are WebKit's, with
`isTrusted` true, in frames from another origin too. A move to a point outside
the web view hovers nothing, which makes a clean leave. 358 of 358 moves in a
stress run completed without an error or a crash, in 17 ms (median).

No synthetic fallback was built: the real route did everything the fallback
would have imitated, and better (trusted events, `:hover` in cross-origin
sheets and frames). tvOS 26 has no hover action, so there pages get no hover,
as before.

## Where the route comes from

WebKit's open source, `_WKTextExtraction.h`: the actions are click 0,
select text 1, select menu item 2, text input 3, key press 4, highlight text 5,
scroll 6 (alias scroll by), and hover 7, the last two marked available from
iOS, macOS and visionOS 27.0. `TextExtraction.cpp` handles hover with a
location as:

```cpp
frame.eventHandler().handleMouseMoveEvent({ location, location,
    std::unexpected { MouseButtonState::None }, PlatformEvent::Type::MouseMoved, … });
```

The same file's click first sends a mouse move to the point, so a Trusted
Click already leaves the page hovered where it clicked. The interaction class,
its `action`, `location` and `setLocation:`, and the result's `error` are in
the tvOS 27.2 simulator's shared cache (`strings` over
`dyld_sim_shared_cache_arm64`).

## Other candidates looked at

| Candidate | In the tvOS 27.2 WebKit? | Notes |
| --- | --- | --- |
| `_performInteraction:` with hover (7) | **yes** | the route used |
| `WKMouseInteraction`, `WKMouseGestureRecognizer`, `-[WKContentView mouseGestureRecognizerChanged:]`, `_hoverGestureRecognizerChanged:` | no | the iPad pointer path; compiled out on tvOS (no `UIKIT_WITH_MOUSE_SUPPORT`) |
| `UIHoverGestureRecognizer` on WebKit's content view | no WebKit handler | nothing in `WKContentView` takes hover; only `_didHandleTapAsHover`, the iOS two-phase tap |
| `WKWebView (WKTesting)` / `(WKTestingIOS)` SPI | no mouse move | `_doAfterProcessingAllPendingMouseEvents:` exists, but nothing that sends one; no `_simulateMouseMove` |
| `_WKAutomationSession`, `Automation.performMouseInteraction` | present | WebDriver's route; would put the page under automation (`navigator.webdriver`) and needs its own session plumbing. Not tried once the interaction worked |

## The test page

`/hover` on the test server ([`test-pages.md`](../test-pages.md), row 18h): a
CSS `:hover` menu, a `mouseenter` menu, a tooltip on `mouseover`, a navigation
link with a `:hover` list of links, a player whose controls each `mousemove`
shows and 2 s without one hides, and a frame from the server's other name
(another origin) with a CSS and a `mouseenter` menu. Each frame reports to
`/hover/report` what is open, whether its trigger and its root match `:hover`,
and the last events per trigger with T or f for `isTrusted`.
`mise run wb -- hover-check` walks the pointer over all of them.

## Results

| Check | Result |
| --- | --- |
| CSS menu, `mouseenter` menu, tooltip, navigation link | open while the pointer is on them, close when it leaves; `:hover` true on the trigger, false after |
| Events | `pointerover`, `mouseover`, `pointerenter`, `mouseenter`, `pointermove`, `mousemove` on arrival; `pointerout`, `mouseout`, `pointerleave`, `mouseleave` on leaving; every one `T` |
| Frame from another origin | both menus open and close; the frame's events `T`. The browser does nothing special: WebKit's hit test enters the frame |
| Player | controls show on arrival, hide 2 s after the pointer stops on it (no move is sent while it rests), show again on the next move |
| Leave | a move to (-10, -10) in the web view, outside it: the root and every element lose `:hover`, the hovered element gets its out and leave events |
| A click in an open menu | moving down into the CSS menu's list and clicking its second item went to `#b`, the menu staying open on the way |
| Link mode | the ring on the navigation link opened its menu (the hidden pointer sits in the ring's middle), and Down moved the ring into the menu's first link, drawn in its own `:hover` colour |
| With Hover off (`-settings.pageHover NO`) | nothing opens; `hover-check` fails at the CSS menu |
| Timing | first call 457 ms (first interaction of the page), then 0 to 22 ms; median 17 ms, 95th percentile 22 ms, maximum 511 ms over 358 calls |
| Stability | 120 long moves across the screen (358 hover calls at the 20-a-second pace): no error, no crash, the page kept answering |

## Notes

- The location is in the web view's own coordinates, as for the click; the
  app converts the pointer the same way and keeps it inside the view, except
  for a leave. Page zoom and a scrolled page were checked for the click
  ([trusted click research](2026-11-09-trusted-click.md)), not separately for
  hover.
- WebKit logs a `TextExtraction` "Performing Hover" line per call to the
  system log.
- The completion handler always ran; a failed call would carry an `error`,
  which the app logs once per launch.
- Another tvOS browser crashed on tvOS 27 from a hover check made
  synchronously on every touch. Here each call is asynchronous, one at a time,
  at most 20 a second (`HoverPacer`).

## What was built

[`done/2026-11-09-pointer-hover.md`](../roadmap/done/2026-11-09-pointer-hover.md)
and [`engine.md`](../engine.md#hover): Settings > Siri Remote > Hover, on by
default. The switch exists because the route is private, new in tvOS 27 and
untried on the TV, and because a page that opens a big menu under a resting
pointer now does so, as it would under a mouse.
