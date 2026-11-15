# The page sometimes keeps scrolling after the pointer leaves the edge

Status: open

The phone e2e check "moved away from the edge, the page stops"
(`scripts/remote/e2e.mts`, Scroll at Screen Edges) failed twice on
2026-11-15 in merge gates, on different branches:

| Gate | Before | 1.4 s later |
| --- | ---: | ---: |
| `feat/design-stage7b`, first run | 1179 | 1207 |
| `fix/subtitles-remove-replay` on main `30bba45` | 494 | 1015 |

It passed in every other gate that day. The check pushes the pointer past
the bottom edge from the phone (the page scrolls), moves the pointer 300
points up, waits 600 ms, reads the scroll position, waits 800 ms more and
expects the same position. Both failures kept scrolling in that window,
the second by 521 points, which is more than a glide coming to rest.

Neither branch touched edge scrolling. The second ran just after the old
input modes were removed (`30bba45`), which reworked scroll code nearby
(Scroll mode, its inertial swipe, `scrollAnchorPoint`); the first ran
before that, so the removal did not start it.

Next: reproduce with the check alone in a loop; log when edge scrolling
starts and stops (the edge timer and what ends it: a move away, a new
press, a release that never arrived); fix it with a test that fails first.
