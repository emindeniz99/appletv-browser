# Two ProfileTests fail on main: the sidebar's profile button and the PIN lock

Status: open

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
