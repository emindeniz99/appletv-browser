# The native player's watchdog test sometimes loses the page's reports

Status: fixed (a7f5f5f9)

`PlayerAndSignIn.testWatchdogStaysPausedUnderTheNativePlayer` failed three
times in five runs on 2026-11-21 and 2026-11-22 (tvOS 27.2 simulator,
`ui:only`, a fresh install each run), on main and on a branch alike:

| Code | Load average (1, 5, 15 min) | Result |
| --- | --- | --- |
| `feat/rule-guard-asks` | 100 to 130 | failed: the page's first report said its video was at 0.0 s |
| `feat/rule-guard-asks` | 100 to 130 | failed: the app got no process within 66 s |
| main `1f8fad5` | 17, 88, 121 | failed at PlayerAndSignIn.swift:48, "the page stopped reporting" |
| main `1f8fad5` | 19, 40, 82 | passed (20 s) |
| `feat/rule-guard-asks` | 19, 34, 74, then 15, 29, 69 | passed twice (20 s, 22 s) |

Each failure comes before the native player opens: the `/watchdog` page
either does not play or stops posting its reports to the test server
while the Mac is busy or just was. So it is a flake of the test under
load, not of the branch that found it, but nothing shows yet which part
stalls: the page's video, its report timer, or the test server.

## Cause, found on 2026-12-03

Three failures, three causes, none of them the app's.

**"The page stopped reporting": WebKit suspends the page under the
player.** The page now reports its number, its own clock and
`visibilityState`, and the server keeps every report. In runs at load
averages of 370 to 650 the page went `hidden` 1.4 to 1.6 s after the Select
press. WebKit's log (`log show` in the simulator, `ProcessThrottler`) says
why: when the player takes the browser's view out of its window, "View is
visible" ends, WebKit sends the page's process `PrepareToSuspend`, and
0.16 s later "Updating process assertion to allow suspension". From then
on the page runs only when an IPC message wakes it: here 9 a second
(`WebPage_ContentsToRootViewRect`) while XCUITest looked for focus, then
none. The page's timer and its fetches stall meanwhile. In one run a report
made 5.7 s after the press reached the server at 14.5 s, and the next was
made at 14.5 s; in another no report came for the 30 s the test waited,
until the player closed. The old test asked twice, 3 s and 5.5 s after the
player had focus, for a report under 3 s old. It passed only when a wakeup
happened to fall in time, which on a quiet Mac it often did.

**"The first report said 0.0 s"**: the test took the first report that said
playing, and one can say playing at 0.0 s while the video starts.

**"No process"**: reproduced at a load of 650 (`Application … does not
have a process ID`, after 92 s). The simulator's log shows the app
launched 25 s after the test asked (`running-active` at 22:36:09, the open
transition done at 22:36:14) and running on, while XCUITest never learned
its process. That is XCUITest's launch handshake starved by the load, in the
launch every UI test makes, as with
[`2026-11-16-ui-headboard-watchdog-under-load.md`](2026-11-16-ui-headboard-watchdog-under-load.md);
nothing in this test can change it.

## Fix

The page reports at once on the pause and on its watchdog's result, 300 ms
later, while it is still in the window, besides every second, and the
server keeps the last 120 reports (`watchdog-log`). The test no longer asks
for a fresh report. It waits for the page's report of its watchdog's try,
closes the player, and then judges every report the page made, by its own
clock, while the player was up, whenever it arrived: all paused at one
time, no restart, and the watchdog's try refused (`blocked`). That try is
what the protection is about: before the fix of
[`2026-11-08-watchdog-replay-under-player.md`](2026-11-08-watchdog-replay-under-player.md)
it succeeded and the video played on. The first playing report must have a
time past 0. A failure prints every report with the server's time, the
page's clock and its visibility, so the next one names the part that
stalled.

## Checked, 2026-12-04

On `fix/test-flakes` with main `d8b9f696` merged, a Debug build, a fresh
install for each run (`ui:only`), WB-Pool-tv3:

- With the media suspension off (`TEST_RUNNER_WB_LAUNCH_ARGS='-WBScriptMediaPause
  YES'`, as on a WebKit without it) the test failed, as it must: "the page's
  video plays under the native player (watchdog restarts: 1)", at a load of
  15 to 32.
- Then it passed five times in a row, in 15.9 to 16.9 s, at loads of 2.5
  to 5.6. In each run the page reported its pause at once, its watchdog's
  try refused 0.3 s later (`blocked` 1), went `hidden` 0.7 s after Select,
  and its reports then stalled for up to 2.2 s while suspended.

The final version was not run under load: the coordinator kept the Mac
free of extra load while other branches ran. It no longer needs the page
to report after its try, which is all a busy Mac took away in the runs
above. The "no process" failure can still happen to any UI test on a Mac
that busy.
