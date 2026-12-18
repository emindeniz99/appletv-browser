# Pointer Mode Keyboard for a site (C7)

A site built for a TV remote or a keyboard reads the arrow keys and
Enter, and the pointer or the highlight got in its way. The options and
the two ways of delivering keys are in
[`c07-key-mode-site.md`](../candidates/c07-key-mode-site.md) and
[`2026-12-18-key-delivery.md`](../../research/2026-12-18-key-delivery.md).

- This Site, the page menu and the phone's This Site offer Pointer Mode >
  Keyboard (`PointerMode.keys`). The profile's Pointer Mode does not
  (`PointerMode.profileChoices`); a stored profile value of `keys` reads
  as Smart Focus.
- The arrows send ArrowUp, ArrowDown, ArrowLeft and ArrowRight (keyCode
  38, 40, 37, 39), held ones repeating from 0.4 s every 0.1 s
  (`KeyRepeat`); a swipe sends one arrow per 260 touch points; Select and
  Tap to Click send Enter (13). No pointer, no highlight, no hover or
  snap.
- Play/Pause, Back, Page Up and Page Down stay the browser's. A held
  Select or the phone's touchpad switches the page to the pointer. A
  toast on entering Keyboard says "The arrows and Select go to the page.
  Hold Select for the pointer."
- Keys go by WebKit's own key press with Trusted Clicks on (trusted
  events), else by the pointer world's script (`KeyDelivery`,
  `BrowserTab.sendKey`, `PageFunctions.sendKey`). Strokes go in order,
  and a repeat that comes while the page is still busy is dropped.
- Test page 52 (`/keys`) lists every key it gets with `isTrusted`.

## Checked

- `KeyModeTests` (9) and `SendKeyScriptTests` (4) in BrowserCore: the key
  names and codes, each route's events, the route choice, the repeat
  timing, the way out (`HeldSelect`, `ArrowPress`, `MediaSeek`), and
  `sendKey` in JavaScriptCore through a shadow root, a same-origin frame
  and a frame it cannot read.
- `KeyboardModeTests` (4) in the tvOS 27.2 simulator: trusted arrows and
  an Enter that clicks the focused button with Trusted Clicks on; the
  same keys untrusted with it off; a held Down repeating with one keyup;
  Play/Pause and Back staying the browser's, and a held Select ending
  Keyboard for the page.
- `mise run lint`, a Debug `build:sim`, `mise run e2e:quick` for the
  phone's This Site.

Not checked: the TV itself (device checklist 102): repeat timing, swipe
travel, and a real site's TV layout.

Commits:

- `4dec86ba` feat(input): add a Keyboard pointer mode for sites with their own layout
