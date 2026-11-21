# The native player's watchdog test sometimes loses the page's reports

Status: open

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

Next: run the test ten times in a row on a quiet Mac to see whether it
fails there at all, and make the failure say what the page last
reported and when, so a run under load names the part that stalled.
