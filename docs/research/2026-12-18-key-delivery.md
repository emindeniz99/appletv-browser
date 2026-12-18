# Delivering the remote's keys to a page (C7)

Pointer Mode > Keyboard sends the remote's arrows and Select to a page as
keys. There are two ways to deliver them, and this note measures both:
whether the page sees them as trusted, and what WebKit does with them.
The choice is in
[`c07-key-mode-site.md`](../roadmap/candidates/c07-key-mode-site.md).

## The two routes

- **Script** (`KeyDelivery.script`, `PageFunctions.sendKey`). The pointer
  world's script builds a `KeyboardEvent` (key, code, keyCode, which,
  repeat, bubbles, cancelable, composed) and dispatches it at the focused
  element, followed into open shadow roots and same-origin frames, else
  at the body. A keyboard's sequence: keydown, `keypress` for Enter, a
  keydown with `repeat` per repeat, keyup at the release.
- **WebKit** (`KeyDelivery.webKit`, `BrowserWebView.pressKeyAsUser`).
  `-[WKWebView _performInteraction:completionHandler:]` with a
  `_WKTextExtractionInteraction` of the key press action (4) and the text
  "Up", "Down", "Left", "Right" or "Return". WebKit's `TextExtraction.cpp`
  maps those names to the keys and sends a keydown and a keyup through
  `EventHandler::keyEvent`, the path a hardware key takes. Any other text
  is typed letter by letter, so the app sends only those five. It is the
  same private entry the trusted clicks use
  ([`2026-11-09-trusted-click.md`](2026-11-09-trusted-click.md)).

## Measured

tvOS 27.2 simulator, 2026-12-18, test page 52 (`/keys`), This Site >
Pointer Mode > Keyboard. Trusted Clicks on picks WebKit, off picks the
script. The probe is
[`2026-12-18-key-delivery-probe/KeyDeliveryMeasure.swift`](2026-12-18-key-delivery-probe/KeyDeliveryMeasure.swift);
`KeyboardModeTests` keeps the findings as assertions.

| Case | Script | WebKit |
| --- | --- | --- |
| Down twice, nothing focused | keydown and keyup at BODY, keyCode 40, `isTrusted` false | the same, `isTrusted` true |
| The page scrolls | no (scrollY 0) | no (scrollY 0) |
| Right, then Select, in a focused field | keydown, keyup of ArrowRight (39) at the field; keydown, keypress, keyup of Enter (13) | the same, trusted |
| Select on a focused button | keydown, keypress, keyup of Enter; the button clicks | the same, trusted; the button clicks |
| A held Down | keydowns with `repeat` true, one keyup (`KeyboardModeTests.testHeldArrowRepeats`) | not measured; by the code a keydown and a keyup per repeat (`KeyDelivery.events`) |

What this shows:

- **Trust is the only difference a page can read on one press.** Both
  routes give the same keys, codes, targets and order. A page that checks
  `isTrusted` (some players and game layouts ignore synthetic input)
  reacts only to WebKit's.
- **A button's Enter clicks on both.** WebKit runs the button's default
  handler for an untrusted Enter as well. The pointer was over the button
  in the field case and nothing clicked, so the click is Enter's.
- **Neither route scrolls the page.** A TV layout moves its own focus on
  keydown; a plain page in Keyboard does not scroll with the arrows. That
  is what Keyboard is for, and plain pages keep the other modes.
- **A held key differs.** WebKit's press is a whole keydown and keyup, so
  a repeat there is a new press. A page that tracks keys held down (a
  game) sees taps; one that moves on keydown, as TV layouts do, sees the
  same steps.

## Choice

WebKit when Trusted Clicks is on and this WebKit answers the private
call, else the script; a WebKit press that fails goes by script
(`KeyDelivery.route`, `BrowserTab.sendKey`). Trusted Clicks is on by
default and already means "let the page see the remote as real input",
so one switch covers clicks and keys. Not measured: a real site's TV
layout, and how the repeat timing feels; both are TV checks (device
checklist 102).
