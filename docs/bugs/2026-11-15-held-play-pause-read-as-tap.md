# A held Play/Pause over a paused video sometimes acts as a tap

Status: open

`PlayerAndSignIn.testAgentReadsTheScreenUnderTheNativePlayer` holds
Play/Pause for 1.2 s on `/video` (nothing playing) and expects the native
player. It failed once in a class run on `feat/remote-input-round2`
(2026-11-15, Debug, tvOS 27.2 simulator): the toolbar came up with focus
on the address, and no player.

It is not that branch. Run alone with `-WBLogPresses YES`, each run on a
fresh install, alternating builds on one simulator (`WB-Pool-tv2`, load
average 13 to 89): the branch passed 5 of 5; main before it (`8cbcf92a`)
passed 3 of 5 and failed twice the same way. The branch's media session
handlers logged no command in any run.

What the failing runs log:

```text
input Press playPause began (window)
input Press playPause ended after 1.19 s (window)
input Play/Pause tap: toolbar
```

A passing run logs `Play/Pause hold began, media playing: no` about 0.6 s
after the press began, then opens the player. In the failures the press
lasted twice `playPauseHold`'s `minimumPressDuration` (0.6 s), yet the
hold never began, so the tap recognizer, which waits for the hold to
fail, took the press. The press reached the app, so this is not
[the held Play/Pause bug](2026-11-08-held-play-pause-missed.md), where
tvOS gives the press to the page's player.

Likely cause, not proven: the hold's timer fired late. Every run was a
first launch after install, and both failures came while the app
converted and compiled its block lists (the log's `Block list` lines
run through the press). If the main thread was late, the press's end
arrived before the hold's 0.6 s were seen, and UIKit failed the hold.

Next: time the main thread during the press (a signpost or a run-loop
observer in the press log), and if it is late, decide the hold from the
press's own duration too: a Play/Pause that lasted 0.6 s or more is a
hold, whatever the recognizer did.
