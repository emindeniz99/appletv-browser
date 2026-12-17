# AdGuard Popup Blocker's notice ignores the remote: no button does anything

Status: open

Found on 2026-12-17 while checking tracked-source idea 4
([`research/2026-12-17-tracked-sources.md`](../research/2026-12-17-tracked-sources.md),
from wBlock `f9090fb`), in the simulator and on the Apple TV (tvOS
27.2.1, build `69fdd60a`). Results: device checklist item 90.

## What happened

With Settings > General > Userscripts > AdGuard Popup Blocker on, test
page 21 (`/popups?hijack=1`) shows the blocker's notice at the top right
when its click is stopped. The notice has a close button, a pin (the
shield that stays once it folds away), a Continue Blocking button and an
Options menu (a `<select>`) with four choices: Allow popups for
`<host>`, Don't show this message on `<host>`, Manage preferences...,
and Show `<address>`.

Every control can be reached. Smart focus rings the pin, Continue
Blocking and Options (the notice is a same-origin frame, which smart
focus walks), and the pointer reaches them all. Options opens the
browser's own list of choices. None of them does anything:

- Continue Blocking, close and the pin: the notice stays as it was.
  On the TV, Select on Continue Blocking turned it green (Hover) and it
  was still there 8 s later.
- Allow popups: the menu then reads "Allow popups for…", but no "Settings
  saved" toast, the notice stays, and after a reload the next click on
  the page is blocked again (`popups-hijack-returned=object`).
- Show: the menu reads "Show http://…", and the server never got the
  address.
- Don't show this message and Manage preferences: the same code path as
  Allow (one `change` handler), not tried one by one.

So whether a site is remembered across a reload and a relaunch could not
be checked: nothing is stored in the first place.

## Cause

Popup Blocker 2.5.117 wraps every handler of its notice in a function
that drops any event whose `isTrusted` is false (in the minified script:
`function Ze(e,s){return a=>{a&&!a.isTrusted||(e.call(s,a),…)}}`, used
for `onClose`, `onPinClick`, `onContinueBlocking`, `onOptionChange` and
the mouse handlers). Our events are not trusted:

- **Buttons.** The default click is the click script's own events
  (`PageFunctions.mouseClick`, docs/engine.md, Clicks), which a page sees
  with `isTrusted` false. With Settings > Siri Remote > Trusted Clicks
  on, WebKit sends the click and the three buttons work: in the
  simulator, close folded the notice to the pin, the pin opened it again
  and Continue Blocking removed it; on the TV, Select on Continue
  Blocking removed it. This is the first time Trusted Clicks was seen
  working on an Apple TV.
- **The Options menu.** The browser's list sets `selectedIndex` and
  dispatches `new Event('change')` (`PageScripts.selectOption`), which is
  never trusted, Trusted Clicks or not. So no menu choice works in any
  setting.

## What a fix could be

Not built; each part needs a decision or a measurement.

- **The menu.** WebKit has a trusted route for a `<select>`:
  `_WKTextExtractionInteraction` with the select-menu-item action (2, the
  same private interface Trusted Clicks and Hover use). In WebKit's
  `TextExtraction.cpp` it matches the option by label or value, then calls
  `HTMLSelectElement::optionSelectedByUser` under a
  `UserGestureIndicator`, so `input` and `change` arrive trusted and the
  handler may open a window. It needs the select's node identifier from a
  text extraction; unlike click and hover it has no location branch
  ("Missing nodeIdentifier"). Not tried on tvOS.
- **The buttons.** Trusted Clicks is off by default on purpose (private
  API, new in tvOS 27). Turning it on, or using WebKit's click for
  buttons inside an add-on's own frame, is the owner's call.
- **After that, still unchecked:** Show and Manage preferences call
  `window.open` from the `change` handler. Our pop-up rule lets a window
  through within 2 s of a click (docs/engine.md, Pop-ups and tab-unders);
  a choice made in the browser's list can come later than that. wBlock's
  `f9090fb` also says Popup Blocker's own patch of `window.open` catches
  its Show call.

## Also seen

- The notice folds to the pin 10 s after it shows and goes 10 s later,
  unless the mouse is over it (Hover's `mouseenter` stops the timer, so a
  resting pointer keeps it). Smart focus hovers nothing until Select. On
  the TV, a held Select (back to smart focus), Up, Right and Down reached
  Continue Blocking within the 10 s.
- Until this is fixed, the only way to let a site's windows through is to
  turn Popup Blocker off; This Site > Pop-ups is the browser's own rule
  and does not reach the add-on. Opening its options page by address was
  not tried.
