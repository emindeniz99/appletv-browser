# Open in Infuse through a local stream proxy

Research, 2026-11-15. The question: can Open in Infuse play a stream whose
host answers only requests that carry the page's Referer, Origin and
cookies, by handing Infuse a `http://127.0.0.1:<port>/…` address that the
browser serves and forwards with those headers? Infuse's play link takes no
headers (`url`, `position`, `filename`, `sub` only), and the owner confirmed
that the browser's own native player plays the film in question, so the
headers are the cause.

## Verdict

Not workable as a contained change. Put it on the Later list.

- **A tvOS app gets no CPU time in the background beyond a background
  task, and a task lasts about 30 s.** Once Infuse is in front, the
  browser is in the background, and RunningBoard suspends it about 31 s
  after it left the screen. A suspended app answers no connection, so
  Infuse would play its first buffer and then stall. Measured in the
  simulator (below), from RunningBoard's own decisions.
- **The simulator hides this.** RunningBoard there logs "Ignoring suspend
  because this process is simulated and has background audio
  capabilities" (the app has `UIBackgroundModes` `audio` for page media
  and Picture in Picture) and lets the app run. A proxy tested only in
  the simulator would look as if it worked.
- **Nothing honest keeps the app running.** tvOS has four background
  modes: `audio`, `fetch`, `remote-notification` and `processing`
  (Apple, "Configuring background execution modes"). None is for a
  server, and Apple's DTS says running a network server in the background
  is "not supported" (developer forums, thread 798468). `audio` keeps an
  app alive only while it plays sound; the browser plays nothing while
  Infuse plays, so holding the session open with silence would be the
  pretending the owner ruled out. `fetch` and `processing` run when the
  system chooses, for minutes at most. A second `beginBackgroundTask`
  does not add time (measured: the same 31 s).

## Measured

A throwaway probe in the app (not kept): with a launch argument the app
listened on `127.0.0.1:47890` with `NWListener` and answered each request
with its uptime, a count from a 1 s timer on its own queue, the
application state and `backgroundTimeRemaining`. From the Mac, `curl`
asked every second while `simctl launch` put the tvOS Settings app in
front, which is what Infuse coming in front does. The simulator shares the
Mac's loopback, so this reaches the app's port. tvOS 27.2 simulator,
Apple TV 4K (2nd generation), Debug build, no debugger attached (a
debugger stops suspension too).

| Run | Left the screen | RunningBoard: `running-suspended` | Simulator |
| --- | --- | --- | --- |
| The app's own background task only (its cookie backup) | 20:44:47.6 | 20:45:19.4 (+31.8 s) | kept answering |
| Plus a `beginBackgroundTask` of the probe's own | 20:48:20.0 | 20:48:51.4 (+31.4 s) | kept answering |

`backgroundTimeRemaining` read 29.9 s a second after the move to the
background (first run) and counted down to 0 by +32 s; the probe's own
task expired at +26 s (second run). The
app's timers kept firing and every `curl` was answered after that only
because the simulator skipped the suspension.

Not measured: the same on the Apple TV (the device suspends; how close its
limit is to the simulator's 30 s is not known), and whether tvOS lets one
app connect to another app's loopback port at all. Both would need a TV
build and Infuse, which this round did not use.

## What it would take

The proxy as designed is small: a loopback-only listener separate from
the phone remote's server (which listens on every interface, runs only
while the app is in front and has a gate built for phones), a per-stream
token, requests forwarded with `MediaRequest`'s Referer and cookies, and
HLS playlists rewritten so each URI goes through it. The design is not the
problem; the 30 s are.

Ways around them, none of them good:

- **Playlists only.** A player most likely reads the master and media
  playlists of a video on demand at the start, inside the 30 s (not
  checked for Infuse). A proxy that rewrote only the
  playlists and left the segment and key addresses pointing at the host
  would work for a host that checks headers on the playlist alone. The
  host here refuses segments without the headers too, and nothing on the
  test server says what real hosts do. Fragile, and unverified.
- **A proxy somewhere else** (a Mac or a home server): the browser would
  send the site's cookies off the TV to another machine. A new service and
  a new privacy surface, not a browser change.
- **Download first, then play.** Infuse cannot read the browser's files:
  tvOS has no Files app and no container shared between apps of different
  developers, so the file would still need a server.
- **Silent audio to stay alive.** Rejected: it pretends to play, and App
  Review allows background modes only for their purpose.

What works today: the browser's own native player plays these streams,
with the headers. Open in Infuse keeps its current text, "Without the
site's sign-in", which stays true.

## Revisit when

- tvOS gains a background mode or an extension point for serving media to
  another app, or Infuse's play link takes headers or cookies.
- The owner wants the playlist-only variant tried on the TV against the
  film site, accepting that it plays only where segments carry no header
  check.

## Sources

- Apple, Configuring background execution modes:
  <https://developer.apple.com/documentation/xcode/configuring-background-execution-modes>
- Apple developer forums, a background HTTP service (DTS reply):
  <https://developer.apple.com/forums/thread/798468>
- Apple, Extending your app's background execution time:
  <https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time>
- Infuse's play link: support.firecore.com, article 215090997 (as in
  [`engine.md`](../engine.md), Video).
