# A held Play/Pause over playing media often never reaches the app

Status: open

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

Open: whether the Apple TV routes the press the same way (the owner
asked for this hold on 2026-11-08, so it worked there at least once),
and what makes tvOS choose. The phone's held Play/Pause
(`openMenuKeepingMedia`) does not depend on it.
