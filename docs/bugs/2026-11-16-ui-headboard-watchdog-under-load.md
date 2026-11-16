# Two FocusTransitions tests died to "Critical process HeadBoard crashed"

Status: closed

In the milestone check on `603e148` (2026-11-16, Release, tvOS 27.2
simulator), `FocusTransitions.testDoublePlayPauseKeepsThePagesOwnMediaHandlers`
and `FocusTransitions.testLongReadingListsScrollToTheirLastChoice` failed
with `Critical process HeadBoard crashed in <unknown>`, eight minutes apart.
HeadBoard is the simulator's Home screen, not part of the app.

**The crash reports** (on the Mac, `~/Library/Logs/DiagnosticReports/Retired/HeadBoard-2026-11-16-000728.ips`
and `…-001514.ips`, one per failure, at the failures' times) say the same thing:

- `EXC_CRASH (SIGKILL)`, termination namespace `FRONTBOARD`, code
  `0x8BADF00D`: "scene-update watchdog transgression: … exhausted real
  (wall clock) time allowance of 10.00 seconds". FrontBoard killed
  HeadBoard because it took more than 10 s to answer a scene update.
- HeadBoard itself used 0.26 s and 0.02 s of CPU in that time, while the
  report's elapsed total CPU was 99 to 100 %. It was not busy; it was not
  given the time.
- The kernel's triage lines: "Fault was interrupted", "Waiting on busy page
  was interrupted", "mach_vm_allocate_kernel failed within call to
  vm_map_enter". Memory was short.
- Its main thread was in ordinary work: a trait change in one, an
  app-did-become-active notification in the other.
- Both came as the test terminated the app and launched it again. The
  first test had just relaunched (`Setting up automation session`), the
  second was in its setup's launch. The scene update was HeadBoard's part
  of that hand-over.

An earlier report, `HeadBoard-2026-11-14-222716.ips`, has the same
watchdog with HeadBoard in an image decode.

**Cause:** the Mac, not the app or the tests. A starved, memory-short
simulator could not answer FrontBoard in time when the app relaunched.
The milestone check runs while other agents build and test, and every UI
test relaunches the app, so any test can meet it. Nothing the app does
reaches HeadBoard; the tests only terminate and launch the app, as every
other test does.

**Checked on 2026-11-16** on main `a3d3b4b2` (Release, a fresh install,
`WB-Pool-tv2`): the two tests, with
`testToolbarFitsTheSafeAreaWithAtMostTenStops`, passed (3 of 3,
`mise run ui:only -- --sim <udid> --build --release FocusTransitions/<test> …`).
The same check's third FocusTransitions failure, the missing toolbar focus
at `FocusTransitions.swift:911`, was the test's own and is fixed:
`docs/bugs/2026-11-16-ui-toolbar-stops-left-opens-sidebar.md`.

A failure that says "Critical process HeadBoard crashed" is this flake:
look for a `HeadBoard-<time>.ips` with `0x8BADF00D` at the failure's
time, then run the test again on a quieter Mac before reading anything
into it.
