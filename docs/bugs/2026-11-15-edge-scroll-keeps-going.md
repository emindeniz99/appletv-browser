# The page sometimes keeps scrolling after the pointer leaves the edge

Status: fixed (725ecb2)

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

Cause: the TV adds up the phone's moves that queue while its main thread
is busy (`RemoteServer.enqueue`). Edge scrolling ends on a move away from
the edge (`EdgePush`), but the last pushes past the bottom edge (+25 each)
and the move 300 points up came as one move of +75: a push. The pointer
stayed at the edge and the page scrolled on for `EdgePush.holdTime`
(0.3 s), about 500 CSS pixels at the default speed and page zoom, the
size of the second failure. The pointer's clamp at the screen's edge makes
any such sum across a turn wrong. Both gates ran the e2e beside builds and
package tests, which is when the main thread falls behind.

Found with the check alone in a loop and temporary log lines for each
phone move and for edge scrolling's start and stop. Without a stall it
passed 50 rounds, 25 of them under CPU load (moves were never merged).
With the main thread held for 0.6 s before the move away (a temporary
hook), 6 of 6 rounds failed (603 then 905), each with one move of +75 in
the log and the pointer left at the edge.

Fixed: `RemoteCommand.merged` adds up two moves, or two scrolls, only when
they go the same way on both axes (`CommandMergeTests`, which failed
before the fix). With the same hook, 6 of 6 rounds passed: the pushes
came as +375 and the move away as -300, and scrolling stopped there. The
log lines and the hook were removed.
