# Two ProfileTests fail on main: the sidebar's profile button and the PIN lock

Status: fixed (cfb166f)

Found by the milestone check on main at `12c9ce0` (2026-11-15, Release,
tvOS 27.2 simulator `WB-Pool-tv1`). ProfileTests passed 4 of 6. Both
failures came back when each test ran alone on a fresh install, so they
do not depend on the order:

- `testPickerSwitchesProfiles` (ProfileTests.swift:78): "could not move
  focus to 'sidebar.profile' Button".
- `testPINLocksAndUnlocks` (ProfileTests.swift:195): "Focus is wrong on
  the page after Settings: |Settings holds it".

What changed under them since the class last passed: the sidebar of stage
6b, Right closing the sidebar (`ddd8f78`), arrows staying in the sidebar,
and the removal of the old input modes (`30bba45`). The path the tests
walk to the profile button, or the way they leave Settings, may no longer
match the app.

Next: read which focus path each test expects, compare it with the
sidebar's current rows and Right/Left handling, and fix the test or the
app, whichever is wrong. When the PIN test fails, it leaves a PIN-locked
profile behind; see
`docs/bugs/2026-11-15-ui-failed-pin-test-locks-later-classes.md`.

Cause: both tests were stale; the app does what DESIGN.md asks.

- `testPickerSwitchesProfiles`: from the current tab's row, Up goes to
  New Tab, then to the "N Tabs | Private N" switch, then to the profile
  row above it (DESIGN.md, The sidebar: the profile row is the top row
  from the second profile on, the switch under it). The switch is no list
  row, and `ToolbarPath.chooseInSidebar` followed focus only through list
  rows (`focusedCell`), so it stopped on the switch after two presses.
- `testPINLocksAndUnlocks`: since stage 6b, a screen opened from the
  sidebar's Bookmarks, History or Settings closes back to the sidebar
  (DESIGN.md, The sidebar; `docs/roadmap/done/2026-11-15-design-stage-6b-sidebar.md`).
  The test still expected the page after Back on Settings' first page,
  and found the sidebar's Settings row. FocusTransitions' Settings tests
  had been changed to expect the sidebar; this one was not.

Fixed in `cfb166f`: `chooseInSidebar` also follows focus on a switch
segment (`focusedSwitchSegment`), and the PIN test waits for the sidebar
after Settings, then presses Play/Pause, the cycle's last step, to reach
the page. Both tests passed alone on a fresh install, Release, tvOS 27.2
simulator (`WB-Pool-tv1`), and the whole class passed (6 of 6) with
the other fixes of this branch. The PIN test now also removes its PIN
in its teardown (`3d92328`,
`docs/bugs/2026-11-15-ui-failed-pin-test-locks-later-classes.md`).
