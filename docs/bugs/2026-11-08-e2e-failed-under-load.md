# Three phone remote e2e checks failed once under load

Status: closed

A run of `scripts/remote/e2e.mts` (and the old `e2e.mjs`) on main
`f75edca`, Debug, in a fresh simulator, gave 50/53: "Menu opens the menu,
and the phone lists its controls in sections" (no focused control), "a
tap on a listed control presses it" and "Select presses the focused
control". The Mac was building and testing for three or four other agents
at the time. Not reproduced on `68e5b6c` with this branch: 53/53 five
times (Debug three times, Release once, and Release in a freshly erased
simulator). Suspected load: the three checks waited at most 8 s for focus
to land in a new screen, and printed nothing about what they saw. They now
wait up to 20 s and print, pass or fail, what the phone last saw: the
screen's id, its sections and controls, the focused control and the
elapsed time (`after 1218 ms: screen 3, 4 sections, 33 controls, focused
button …`). Open until a failing run's lines say more.

On 2026-11-10 the first press after pairing in `e2e-secure.mts` failed on
every run with a freshly installed app; its cause was the Remote Controls
Guide over the browser
([`2026-11-10-first-secure-press-guide.md`](2026-11-10-first-secure-press-guide.md)).
That is not this bug's cause: `e2e.mts` opens pages before its Menu check,
which closes the guide first.

## The cause found, 2026-11-14: a relaunch lost to the Home screen

Runs on `fix/open-bugs-1114` (`6c73c3f`, Debug, `WB-Pool-tv1`, slim), with
other agents building and testing:

- `e2e` in full, 5 runs at load averages of 31 to 195: four passed 97/97.
  The 5th, at 41 to 145, failed "an unused transfer secret expires" with
  every socket closed 1006 and then stopped on an exception. The three
  checks this file was opened for passed every time, focus landing in 1.0
  to 1.5 s (the wait is 20 s). Two more runs with the simulator's
  processes at background priority (`taskpolicy -b`) are not counted: the
  app could not serve its panel within 25 s at all.
- `e2e-secure --quick`, 4 runs at 15 to 85: one failed "the panel opens
  on its lock screen, with the pad" with "Can't reach the TV", after
  20 s. The merge gate of `feat/design-stage6c` failed the same check the
  same way on the same day (load average 106).

Both failures came right after a relaunch, and the app's log has the same
two lines in both: `App in front`, `Server listening`, then a second later
`App in the background` and `Server stopped`, and nothing after. tvOS's
log (PineBoard, `xcrun simctl spawn <udid> log show`) says why.
`simctl terminate` returns before tvOS has handled the old copy's end, and
tvOS then opens its Home screen (HeadBoard): "Request to launch kiosk app
(com.apple.HeadBoard) for reason: App died". In every passing relaunch
that request came before the script's `simctl launch`. In both failures
the launch came first (0.15 and 0.19 s before it), the new copy started,
and the Home screen opened over it 2 s later. In the background the app
stops its remote server, as it should, so whatever came next could not
reach it. The panel's loader has no deadline of its own: it keeps trying,
backing off to 10 s, and says "Can't reach the TV" after four failures.

This does not explain the failure of 2026-11-08: that run passed 50 of
53, so the app was reachable, and only the three focus checks failed.
They have not failed since their wait went from 8 s to 20 s (`be0f25d`):
the first two passed 26 times in the e2e logs kept on this Mac, with no
failure there, then 5 of 5 above; focus landed in 1.0 to 3.3 s.

Today's failures are a race in how the scripts restart the app, not in
the app. On a TV nobody ends the app and starts it again within a second
from outside, and a slow TV leaves the panel retrying until the app is in
front again. `simctl launch --terminate-running-process` loses the same
race every time (`testing.md`).

The fix: `scripts/sim/relaunch.mts` watches the simulator's log for that
Home screen request, ends the app, waits for the request (at most 10 s),
and only then launches. `e2e.mts`, `e2e-secure.mts` and `wb.mts` relaunch
through it; `scripts/sim/relaunch.test.mts` fails on the old order
(launch straight after terminate). Afterwards, 34 relaunches in 6
`e2e-secure --quick` and 3 `e2e` runs, at load averages of 13 to 755:
every launch came after the Home screen request, and no run lost the app
to it. Five of those runs failed other checks, below and in
[`2026-11-14-held-menu-rows-missing.md`](2026-11-14-held-menu-rows-missing.md).

Two more problems of the scripts showed in those runs:

- "a pin in the state opens the PIN sheet" waits 5 s for the sheet, in
  the panel's own page on the Mac, not on the TV. At load averages of 230
  to 700 it failed three times. It used to throw and end the run with no
  summary; now it fails as a check.
- "the panel opens on its lock screen" ended the run with an exception
  when it failed; the run now stops there with its summary.

The merge gate's other failure, "Profiles lists Guest, and a tap on it
switches the TV", involves no relaunch and is not explained. Its check
now prints how long each of its three waits took (`listed … after … ms,
TV on Guest … after … ms, panel followed … after … ms`).

Closed: no failure seen here was the app's. The 2026-11-08 checks pass
with the longer wait and print what the phone saw if they fail again;
the relaunch race is fixed in the scripts (`7a3d864`). A new failure
under load gets a file of its own.
