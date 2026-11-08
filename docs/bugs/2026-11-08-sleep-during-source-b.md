# The TV could sleep while source B's film played

Status: fixed (d118412)

Found while tracing source A in the simulator: source B's video played in
the page, yet the log said `Page media stopped (WebKit: paused)` a second
after Play and never said "playing" again. The screen-awake flag and the
audio session follow that state, so the TV could have gone to sleep, and
background audio would have stopped, during the film.

Cause: the app trusted WebKit's own playback state over the page's reports,
and WebKit answered "paused" for this video (an HLS stream that starts
loading on Play) from its first frames on: twelve requests a second apart,
all "paused", while the time advanced. After `playing` the page sends no
more reports, so nothing corrected it. Fixed (`d118412`): WebKit's state
still wins when it says the page has no media or its media is suspended,
but not "paused"; a real pause reaches the reports as a `pause` event
(`PageMediaSession.confirmed`, test `webKitPausedIsNotTrusted`). After the
fix the same steps logged `Page media playing after play (WebKit:
playing)` and nothing else while the film played.
