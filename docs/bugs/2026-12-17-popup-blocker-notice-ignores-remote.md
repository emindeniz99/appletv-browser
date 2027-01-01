# AdGuard Popup Blocker's notice ignores the remote: no button does anything

Status: fixed (c55d5479)

The buttons work since Trusted Clicks became the default (2026-12-17),
and the Options menu since Popup Blocker 2.5.120 (2027-01-01), which makes
it of buttons instead of a `<select>` ([below](#fixed-by-popup-blocker-25120-2027-01-01)).
A `<select>` on any other page that wants a trusted `change` still waits
for a newer WebKit.

Found on 2026-12-17 while checking tracked-source idea 4
([`research/2026-12-17-tracked-sources.md`](../research/2026-12-17-tracked-sources.md),
from wBlock `f9090fb`), in the simulator and on the Apple TV (tvOS
27.2.1, build `69fdd60a`). Results: device checklist item 92.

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

## Fixes

- **The buttons: fixed.** The owner turned Trusted Clicks on by default
  for every profile on 2026-12-17 (docs/engine.md, Trusted clicks).
  `TrustedClickTests.testClicksAreTrustedByDefault` fails without that.
- **The menu: not possible on tvOS 27.2.** WebKit has a route for a
  `<select>`: `_WKTextExtractionInteraction` with the select-menu-item
  action (2, the private interface Trusted Clicks and Hover use), aimed at
  the node identifier a text extraction gives
  (`-[WKWebView _extractDebugTextWithConfiguration:completionHandler:]`,
  interactive nodes, a 4-point rect at the pointer). Tried in the tvOS
  27.2 simulator on test page `/trusted-select`, whose `change` handler
  acts only on a trusted event:
  - The extraction works and names the select (`select uid=371 …
    id=target`).
  - Asked for the option's label ("First"), the interaction failed with
    "'First' not found inside the target node", and the browser's script
    choice followed (`trusted=false`).
  - Asked for the option's value ("first"), it reported success and the
    select showed First, but the page got no `change` at all.

  That matches WebKit's history: until `328554@main` (2026-12-03, "Make
  the `selectMenuItem` text extraction action more lenient") the action
  called `HTMLSelectElement::setValue()`, which matches only `value`,
  sends no `input` or `change`, and on no match clears the selection and
  falls back to a click searching for the text. Since that commit it
  matches the label too and calls `optionSelectedByUser` under a
  `UserGestureIndicator`, so `input` and `change` arrive trusted. tvOS
  27.2 has the old code, so nothing was shipped: a value-only route would
  change the menu without telling the page. Retry on a tvOS whose WebKit
  has `328554@main`, with `/trusted-select` as the test.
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

## On the TV with the new default (2026-12-22)

tvOS 27.2.1, main `70ccaf23` plus the mute flag, a private tab in a test
profile, Trusted Clicks untouched (on). With the pointer on Continue
Blocking, Select on the remote removed the notice at once. Reaching it
through a held Select and arrows took a script longer than the 10 s the
notice stays; a resting pointer keeps it. `/trusted-select`: choosing First
in the browser's list set the menu, and the page got `trusted=false`, so the
Options menu still does nothing on tvOS 27.2.1. The bug stays open for that
menu.

## Fixed by Popup Blocker 2.5.120 (2027-01-01)

Upstream replaced the menu's `<select>` with a list of buttons, because
pages could close a native menu by taking the focus (their issue 348). A
button takes the trusted click that the other controls take.

Checked in the tvOS 27.2 simulator on `/popups?hijack=1`, with Trusted
Clicks at its default and the pointer clicking through the agent channel:

- Options opens the list.
- Show opened the blocked window in a new tab.
- Manage preferences opened AdGuard's options page in a new tab.
- Allow popups for the host: the next click opened its tab, and so did a
  click after a relaunch.
- Don't show this message: the next click was blocked with no notice.

Not checked on the Apple TV (device checklist item 92 c to e), nor with
smart focus.
