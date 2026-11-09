# Trusted clicks on tvOS 27.2

Can the app make WebKit take a click as the user's own: `event.isTrusted`
true, user activation for `window.open`, full screen and media, and clicks
inside frames from another origin? Comparison candidate C4
([`2026-11-08-comparison.md`](2026-11-08-comparison.md#candidates)).
Measured on 2026-11-09 in the tvOS 27.2 simulator (Apple TV 4K, 2nd
generation, pool simulator `WB-Pool-tv1`), Debug build, branch
`spike/trusted-click`. Not tried on an Apple TV.

## Answer

Yes, through a private WebKit method:
`-[WKWebView _performInteraction:completionHandler:]` with a
`_WKTextExtractionInteraction` whose action is click (0) and whose location
is the pointer. WebKit hit-tests the point itself, enters frames from
other origins, and sends `pointerdown`, `mousedown`, `mouseup` and `click`
with `isTrusted` true and the user's activation. 20 of 20 clicks in a row
landed, half of them in a frame from another origin, with no failure in
the log and no crash. It is built as Settings > Siri Remote > Trusted
Clicks, off by default, until the owner tries it on the TV.

The synthesized `UITouch` that jacknjill's `contrib/04-native-click`
builds does not run on tvOS 27.2 at all: `UITouch` has no
`setLocation:inView:` and `UIEvent` has no `_addTouch:forDelayedDelivery:`
(only `UITouchesEvent` has), so its availability check fails and every
click falls back to its script.

A second finding changes the known limit in [`engine.md`](../engine.md):
the script click already carries user activation. WebKit runs
`evaluateJavaScript` with a user gesture, so in the page and in a frame
from another origin the script's click had `navigator.userActivation.isActive`
true, WebKit let `window.open` through and `requestFullscreen` resolved.
Only `isTrusted` was false.

## The test page

`/trusted-click` on the test server ([`test-pages.md`](../test-pages.md)):
a button in the page at (160, 240, 640 × 420) and a frame from the
server's other name at (980, 240, 780 × 420) holding a button that fills
it. Each button reports to `/trusted-click/report` (read back with
`/trusted-click/state`, `?reset=1` empties it):

- `trusted`: the click event's `isTrusted`.
- `active`: `navigator.userActivation.isActive` in the click handler.
- `events`: each of `touchstart`, `touchend`, `pointerdown`, `mousedown`,
  `mouseup` and `click` seen on the button, with T or f for `isTrusted`.
- `open`: a `window.open` to `/trusted-click/popup` through WebKit's own
  `window.open` (the page uses a hidden `about:blank` frame's, because the
  browser's bootstrap replaces the main frame's). WebKit asks the browser
  for a window only after a user gesture, so a `popup` entry in the state
  means WebKit allowed it; the call itself always returns null, since the
  browser opens the window as a tab.
- `fs` with `?fs=1`: what `requestFullscreen()` did.
- `sy` and `x`, `y`: the page's scroll and where the click landed.
  `?tall=1` scrolls the page down 400 points after the load; the buttons
  stay where they are.

## Results

| Route | `isTrusted` | User activation, `window.open`, full screen | Frame from another origin | Side effects | Stability |
| --- | --- | --- | --- | --- | --- |
| Script click, today (`PageFunctions.mouseClick` through `evaluateJavaScript`) | false | yes, yes, yes | yes, through the frame routing (`FrameClickTarget`) | none | as shipped |
| `UITouch` with private setters, jacknjill's code as written | not run | not run | not run | none: it falls back to the script | its check fails on 27.2 (two selectors missing) |
| `UITouch` built by hand, no HID event, `UIApplication.sendEvent` | none | none | none | **crash**: `EXC_BAD_ACCESS` in `IOHIDEventGetType` from `UIPanGestureRecognizer` on the web view's scroll view. Not an Objective-C exception, so `@try` does not catch it | crashes |
| `UITouch` with an `IOHIDEvent` digitizer event attached | trusted `pointerdown`, `touchstart`, `touchend` reached the page; no click | not reached | not tried | only after widening `allowedTouchTypes` on WebKit's own gesture recognizers, which on tvOS accept no touches at all (empty `allowedTouchTypes`, Select press only); tried from lldb with the app stopped, so the tap timing was wrong | not tried in the app |
| `-[WKContentView _attemptSyntheticClickAtLocation:modifierFlags:]` | none | none | none | **crash**: a release assert in WebKit (`WKContentViewInteraction.mm`, line 4165): it reads the layer tree transaction of the last touch start, and on tvOS there never is one | crashes |
| `-[WKWebView _simulateClickOverFirstMatchingTextInViewportWithUserInteraction:completionHandler:]` | true (`mousedown`, `mouseup`, `click`) | active true | not tried | clicks the first match of a text, not a point | ran |
| **`-[WKWebView _performInteraction:completionHandler:]`, click at a location** | **true** (`pointerdown`, `mousedown`, `mouseup`, `click`, all T) | **yes, yes, yes** | **yes**: WebKit hit-tests into it; the button reported (114, 54), the point under the pointer | no keyboard and no focus change on a field in such a frame; the app's focus stays on its remote surface; a link whose address a `mousemove` handler sets still opens | 20 of 20, no errors, no crash |

Notes on the winning route:

- The location is in the web view's own coordinates, as on screen. On a
  page scrolled down 400 points, the point (300, 300) clicked the button
  at (300, 300) of the viewport. At 150% page zoom (`_viewScale` 1.5) the
  screen point (450, 450) clicked CSS (300, 300) in the page and (1650, 450)
  clicked (114, 54) in the frame, so converting the pointer into the web
  view is all the app does.
- The click has `detail` 1 and no `dblclick`, so the second click of a
  double click stays the script's.
- Type encodings read at run time: `_performInteraction:completionHandler:`
  `v32@0:8@16@?24`, `initWithAction:` `@24@0:8q16`, `setLocation:`
  `v32@0:8{CGPoint=dd}16`. The completion gets a
  `_WKTextExtractionInteractionResult` whose `error` is nil on success.
- WebKit adds these for its text extraction (the interactions it offers to
  agents). They are private and new; a tvOS release may change or drop
  them, which the bridge check turns into the script click.

Not measured: `UIPress` Select through the focus system (WebKit's tap
recognizers on tvOS take Select presses, but the press carries no point
under the app's pointer), key events through `handleKeyWebEvent:`, and
HID events queued with `_enqueueHIDEvent:`. They were left once the
interaction route worked, since each needs more private API for the same
click.

## What was built

[`done/2026-11-09-trusted-clicks.md`](../roadmap/done/2026-11-09-trusted-clicks.md)
and [`engine.md`](../engine.md#trusted-clicks). In short: with the setting
on, the click script runs without dispatching, and when it found a button,
link, checkbox or a frame from another origin, the app asks WebKit to click
at the pointer. Fields, sign-in forms and `<select>` keep the browser's
prompt; a double click's second click and any WebKit that lacks the
methods use the script. The three classes are optional bridge parts, so a
WebKit without them hides the setting.

## Recommendation

Keep the setting off by default and have the owner try it on the TV with
`/trusted-click` and a site that ignores today's clicks. Turn it on by
default only after that, and after a release of tvOS has kept the methods.
The `UITouch` route is not worth pursuing: on tvOS 27.2 it either crashes
the app or needs WebKit's gesture recognizers changed, for less than the
interaction click gives.

Since the script click already has user activation, the comment that
justifies `mediaTypesRequiringUserActionForPlayback = 0` in
`BrowserWebView` ("clicks carry no user gesture") is out of date. Whether
autoplay rules could now be left to WebKit is a separate question and was
not measured.
