# The phone's screen list showed a TV-only sheet's buttons for a moment

Status: fixed (09d2ec26, a8f44eb7, 96e9a2f7)

`phoneCannotAnswer` in `scripts/remote/e2e-addons.mts` ("a paired phone
neither lists the sheet's buttons nor presses them", in `e2e-secure`)
failed once on 2026-12-04, on the phone panel's dependency update, and
passed on a rerun of the same build (219 of 219). The phone's Select and
the agent's press were both refused, as they must be; what failed was the
first part: the phone's screen list (`state.screen.sections`, which the
TV builds from its own accessibility tree) named one of the install
sheet's buttons, Install, Save Changes or Cancel. The load was rising at
the time. It was the first sheet of the group, Install from an address,
opened over the test page, where the pointer is up and the phone has no
list at all.

Impact: low. A paired phone could see, for a moment, the labels of a
question only the Siri Remote may answer. It cannot press them.

## How the list is made and sent

`PhoneScreen.capture` reads the screen as agent access does
(`AgentInspector.capture`, from the topmost presented controller's view)
and filters it with `RemoteScreen.listing`, which leaves out each control
whose identifier starts with `tvOnly.`. It reads again 0.25 s after a
focus move, 0.4 s after a remote button, 0.3 s after the controller on top
changes (checked twice a second) and after each phone command, and keeps
the list only when it differs from the last one. `PhoneRemote.publish`
sends `screen.current` with the next state: 0.15 s after the list
changes, and twice a second anyway.

Until this fix nothing in that path asked whether a TV-only question was
up. The rule was the prefix alone, so two paths could name the sheet's
buttons:

1. A read while the sheet came up that saw Install and Cancel without
   their identifiers (SwiftUI building the form's rows). The TV sends a
   list only when it changes, so such a list stays the phone's list until
   the next read changes it; the check read the last state, and the
   failure fits that.
2. A list read before the sheet came up, sent after it. Over the test page
   there was no such list to send, so this path does not explain the
   failure, but nothing prevented it either.

## Cause

Not caught in the act. A probe opened the install sheet from a paired
phone 55 times on the unfixed build, starting from the test page as the
check does, and recorded every state the TV sent: no list named a sheet
button and no list sent while the sheet was up named any control, at
one-minute loads from 5 to 137 (20 of the rounds with 10 busy processes
added). What is known: the filter depended on each control's identifier
being read with it, and path 1 is the only one that fits a failure over a
page with no list.

## Fix

While a question only the Siri Remote answers is up (`PhoneRemote.isAsking`:
"Allow a new phone?", "Open a link from…?", the TV's own questions and the
install sheets), the TV sends its list with no control at all, decided by
the question being up, not by the controls' identifiers:

- `RemoteScreen.listing(…, tvOnlyQuestionUp:)` reads nothing while it is
  up, so `PhoneScreen` keeps no control to press either.
- `RemoteScreen.sent(_:tvOnlyQuestionUp:)` blanks the last list read when
  it is sent, so a list read before the question came up never goes out
  after it did. (The phones' commands answer `busy` meanwhile anyway; a
  press that got past would answer `screen-changed`.)

The panel shows "Nothing to press on this screen" meanwhile. An install
sheet counts as up while its marker view (`.tvOnlyQuestion()`) is in a
window; the marker is drawn with the sheet's first, loading frame, before
the form and its buttons exist.

The class: `mise run lint:tv-only` (`scripts/lint/tv-only.py`, with its
tests) fails on any `tvOnly.` identifier in a view `isAsking` does not
see: not marked `.tvOnlyQuestion()`, not presented by
`TVQuestions.present(…, tvOnly: true)`, and not held in `PhoneRemote`'s
`approvalQuestions` or `sharePrompt`. Every TV-only surface the app has
passes: the approval and share questions, Allow Trusted Rules (both
kinds), Install Restored Add-ons and the userscript and extension install
sheets. One lone control is listed in `scripts/lint/tv-only.allow`: Run
Among the Page's Scripts on an installed userscript's page, a switch on a
page whose other rows a phone may press.

The e2e checks now read every list the TV sent while the question was up
(`recordScreens` in `scripts/remote/channel.mts`), not only the last
state: the install sheet's two checks, Allow Trusted Rules and "Allow a
new phone?". Each fails on a list that names a control while the question
is up, so a list there for a moment no longer slips past.

## Verified

- `RemoteScreenTests` (`mise run test:only -- RemoteScreenTests`, 26
  tests): the install sheet read without its identifiers lists Install
  and Cancel by the prefix rule and nothing with the question up; a list
  read before the question is sent with no control while it is up, and
  whole after. These are written against the new API, so they did not run
  before the fix; the first expectation shows the old, prefix-only result.
- `test_tv_only.py` (9 tests) and `mise run lint`.
- On the fixed Debug build in a tvOS simulator, 2026-12-05: `mise run e2e`
  105 of 105 and `mise run e2e-secure` 219 of 219. The install sheet's two
  checks, Allow Trusted Rules and "Allow a new phone?" saw no list with a
  control while their question was up.
