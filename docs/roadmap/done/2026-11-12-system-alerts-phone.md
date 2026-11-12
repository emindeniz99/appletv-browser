# System alerts again, pressed from the phone

Branch `feat/system-alerts-phone`, 2026-11-12. Owner's decision, option C:
dialogs are Apple's own alerts and look exactly like Safari's, and a phone
still presses their buttons, through a private UIKit method checked at run
time. Follows [the phone's dead alert buttons](../../bugs/2026-11-10-phone-alert-buttons-do-nothing.md)
and [its first fix](2026-11-12-phone-alert-buttons.md), which had replaced
every alert with the app's own `TVDialog`.

## What changed

Every dialog is what it was before `0a3e469`: a `UIAlertController`, or
SwiftUI's `.alert` or `.confirmationDialog`, with the same texts, roles and
identifiers as before that merge. A phone's tap on a listed button chooses
its action through `-[UIAlertController _dismissAnimated:triggeringAction:]`,
UIKit's own path for a pressed action: the alert closes, then the handler
runs (`SystemAlertTrigger` in BrowserRemote; `SystemAlertPress` in the app).
The phone's Select chooses the focused button and its Back the alert's
Cancel, or the only action of an alert that has one (a page's `alert`). A
tap on an alert's text field opens the TV's keyboard.

The method is reached by selector after two checks: the alert answers it,
and it still takes a `BOOL` and an object and returns nothing. When either
fails nothing is called, the phone shows "Answer on the TV" (notice
`answer-on-tv`, in the panel's English and Turkish strings), and the
diagnostics log names what was missing, once per launch.

The screen list finds each button's action by its title (the n-th button
reading a title is the n-th action with it) and gives the button an
identifier made from the title, `alert.<words>`, with `.destructive` for a
destructive action (`AgentSnapshot.identifyAlertButtons`, which replaces
`markAlertDestructive`). A `<select>`'s options are the page's words: the
app marks those alerts (`SystemAlertPress.markPageWords`) and their options
get no identifier, so a phone does not list them while a private tab is on
screen. Agent access (`wb press`) presses an alert's button the same way.

`TVDialog` and `DialogLayout` stay, unused, as the fallback design for a
tvOS without the private method; `DialogLayoutTests` still run. The
questions only the Siri Remote may answer ("Allow a new phone?", "Allow
Trusted Rules?") stay SwiftUI views with `tvOnly.` identifiers.

## The class

`mise run lint:alerts` no longer forbids system alerts. It fails on what
would let the screen list mishandle one: a system alert in a file with
`tvOnly.` identifiers (a system alert's buttons never get them, so a phone
could answer a question meant for the Siri Remote), and a `UIAlertAction`
whose title is not the app's own words (a localized string or a plain
literal) in a function without `markPageWords`. `test_alerts.py` checks
both, and that removing the app's two marks makes the lint fail.

## Measured

Step 1, in the tvOS 27.2 simulator before any app code changed (lldb,
`class_copyIvarList` and `class_copyMethodList`): `UIAlertAction` holds
`_handler`, `_simpleHandler` and `_shouldDismissHandler`;
`UIAlertController` has `_dismissAnimated:triggeringAction:` (`v28@0:8B16@20`),
`_dismissWithAction:`, `_invokeHandlersForAction:` and
`_dismissWithCancelOrEmptyAction`. Calling the first on a page's `prompt`
with text set in its field returned that text to the page; on SwiftUI's
`PlatformAlertController` (a `UIAlertController` subclass) for a search
engine's choices, Make Default made it the default, Change Keyword… opened
its sheet, and the dialog opened again afterwards, so its binding had
turned false.

By hand from the phone channel (a script sending the panel's `ctl` and
`btn` messages over agent access's connection), tvOS 27.2 simulator: a
page's `confirm` (OK returned `true`; Cancel, Back `false`; Select on the
focused OK `true`), `alert` (OK, Back), `prompt` (the field opened the TV's
keyboard from the phone, text typed there came back to the page with OK),
a `<select>` (its options listed without identifiers, Cancel as
`alert.cancel`; Gamma chosen), Settings' Clear Cache (Clear reloaded the
page; Back and Cancel closed it, and it opened again), and a search
engine's confirmation dialog through the private call. Delete Profile from
the phone: the e2e check below.

Tests: `SystemAlertTriggerTests` (3: fires; missing method and changed
signature are unavailable and call nothing), `RemoteScreenTests` (20, three
new on alert identifiers, page words and duplicate titles), every package
test once (`mise run test`, 1,612; `benchmark` and `writeGolden` skipped as
always), `test_alerts.py` (7) and the rest of `mise run test:scripts`,
`mise run lint`, the Debug simulator build, the UI tests that drive alerts
(`ProfileTests` 2, `FocusTransitions` `testPageDialog`,
`testRemoveOnePairedPhone`, `testThisSiteChoicesAndReset`,
`PlayerAndSignIn` 3: 8 of 8), `mise run e2e` (93 of 93) and
`mise run e2e-secure` (186 of 186), which press Delete Profile and Hide
This Element? from the phone's list. A first `e2e` run failed its 16
profile checks in a simulator whose `axe` arrows were being dropped (Edit
Profile never opened, as on the first fix's branch); all 93 passed in a
freshly erased simulator.

Not checked: "Answer on the TV" on a real tvOS without the method (the
guards are unit-tested with stand-ins only), the phone's Back on an alert
with several actions and no Cancel (it closes the alert unanswered, as
before), a `<select>` in a private tab (the listing rule is unit-tested),
Delete Profile by hand outside the e2e check, and anything on the Apple TV.
A system alert's text field is listed on the phone with an empty label
(TVDialog listed it by its placeholder); the phone types into it only
through the TV's keyboard, as before `0a3e469`.

## Commits

- `06c60b5` docs(remote): describe system alerts the phone presses again
- `43e6865` feat(remote): show tvOS's own alerts again, pressed from the phone
- `c456643` chore(lint): check system alerts for what the phone's list needs
