# A held Play/Pause over playing media often never reaches the app

Status: closed

`FocusTransitions.testHoldPlayPauseOpensMenuWhileMediaPlays` fails in
many runs in the tvOS 27.2 simulator: the menu does not open and the
page's audio pauses, as if Play/Pause had been tapped. On one simulator
it failed 5 of 6 runs on `a576970` (before the profiles merge) and 2 of
8 on `03b54f4` (main after it); runs of `fix/comparison-bugs` fail and
pass the same way. It is a regression of neither.

What happens, from an `os_log` probe in `pressesBegan`, `pressesEnded`,
`pressesCancelled` and the hold recognizer (simulator, 2026-11-08): in a
passing run the app gets `pressesBegan` for Play/Pause, the hold
recognizer begins 0.6 s later and cancels the press, and the menu
opens on its end. In a failing run the app gets no Play/Pause event at
all: tvOS gives the whole press to the Now Playing player (WebKit's, for
the page's `<audio>`), which pauses. So nothing in the browser's own
press handling can fix it; opening the menu on the press's end instead
of its start did not change the failing runs.

On the Apple TV (owner, 2026-11-08, main after the comparison fixes):
while page media plays, holding Play/Pause never opens the menu, and
the video pauses when the button is let go. So the simulator's failing
runs are the device's behaviour. The phone's held Play/Pause
(`openMenuKeepingMedia`) does not depend on it.

Why, as far as can be found (no Apple document describes the routing):
while the app's Now Playing client is playing, tvOS sends Play/Pause to
it as a MediaRemote command instead of as a press. Developers report the
same pattern (Apple developer forums threads 24988, 106246, 768865; a
tvOS player's `RemotePlayPauseInput.swift` treats "a command while
playing, a press while paused" as one input). Here the Now Playing client
is WebKit's GPU process: `RemoteCommandListenerCocoa` registers the
commands there and `MediaSessionManagerCocoa` makes it Now Playing under
the app's bundle id. The app's own `MPRemoteCommandCenter` belongs to
another MediaRemote client, the app process, so it does not get them
either. The simulator's mixed results fit WebKit publishing its playing
state on a timer: a press before that reaches the app.

`-WBLogPresses YES` (2026-11-08) logs every press the window sees, the
Siri Remote's buttons as GameController reports them, and what the hold
and tap did ([`testing.md`](../testing.md), Launch flags), so a run on the
TV shows whether the press reaches the app at all. In the simulator,
while `/audio?autoplay=1` played, a run that reached the app logged:

```text
input Press playPause began (window)
input Play/Pause hold began, media playing: yes
input Menu opens
```

and a tap over paused media `Press playPause began`, `ended after
0.19 s`, `Play/Pause tap: menu`. A press that the menu took over ends
only when the next press comes, so its `ended after` time is then too
long. GameController reported nothing in the simulator, which has no
Siri Remote controller; on the TV it may.

**On the Apple TV (2026-11-08, main `5b6915e`, `-WBLogPresses YES`, the
owner pressing):** with nothing playing, every Play/Pause reached the app
through both the window and GameController and opened the menu. With page
media playing (`Page media playing` at 19:45:41), the owner's presses
paused it (19:46:11), played it again a second later (19:46:12) and
paused it again (19:46:40) with **no `input` line at all**: neither UIKit
nor GameController saw them. tvOS turned each into a MediaRemote command
for WebKit's Now Playing player. So a held Play/Pause over playing media
can never be seen by the app (design A, GameController, is ruled out),
and a second press right after a pause still goes to the paused player
(design B is ruled out too).

Decided (owner, 2026-11-08), for later: design C, a **double press**
while media plays. A client-world script registers `navigator.mediaSession`
play/pause handlers (wrapping any the page sets), so WebKit hands the
commands to the page instead of pausing the element; two commands within
about half a second open the menu, one pauses or plays as now. It needs a
way to blank metadata in PIN profiles other than turning the Media Session
API off, which Hide What's Playing does today. See ROADMAP, Later.

**Design C built (2026-11-15, `feat/remote-input-round2`).** Play/Pause
twice within half a second raises the toolbar while page media plays,
the media as it was
([`remote-controls.md`](../remote-controls.md#playpause-twice-over-page-media),
[`engine.md`](../engine.md#playpause-twice-over-page-media)). The browser
sets the page's media session play and pause handlers in its client world
and wraps any the page sets, so a press that tvOS turns into a command
still reaches the app. Pages with their own handlers broke the first
plan, which only set the browser's: theirs replaced it. In the simulator
the first press of a pair reached the browser's handler, and the page's
own through the wrap, in 2 of 6 launches; there the second press reached
the app. Hide What's Playing keeps the Media Session API off, so there a
press only pauses or plays; blanking Now Playing another way is still
open. The held press itself still never reaches the app over playing
media on the TV, so this stays open until the TV shows the double press
([`device-checklist.md`](../device-checklist.md), item 22e).

**On the TV (2026-12-22, tvOS 27.2.1, build `b6d8875b`, `-WBLogPresses YES`,
`/audio?autoplay=1&session=1`, presses from `atv.py`).** The double press
works, and the hold is measured:

- Held for 1 s over playing media: the log has no press at all, only `Media
  session pause (the browser's handler)`, and the audio pauses.
- Held for 5 s: the same single line, and the page paused at the release,
  about 5 s after the press began (the page reported its pause to the server
  at 18:40:53.56; the script ended 1.5 s later, after its closing waits). So
  tvOS sends one command when the button goes up, and nothing tells the app
  how long it was down. No code in the app can see the hold.
- Twice, 0.2 s apart: `Media session pause (the browser's handler)`, then
  the second press reaches the app (`Play/Pause twice over page media, the
  second to the app: the toolbar`), the toolbar is up and the audio plays on.
  The same with the page's own handlers (`&handlers=1`, `the page's
  handler`).
- With the audio paused, a single press reaches the app and raises the
  toolbar.

What this bug waited for, the double press on the TV, is seen. The hold
itself is tvOS's routing and stays as it is.
