# Siri's skip and seek over page media (C18)

Candidate C18 of the
[comparison](../../research/2026-11-08-comparison.md#candidates). Done on
`feat/siri-seek-page`. How it works:
[`engine.md`](../../engine.md#siris-skip-and-seek-over-page-media).

- **Before:** Siri's "skip forward 30 seconds", "go back 10 seconds" and
  "skip to 5 minutes", and Control Center's skip buttons, did nothing to a
  page's media. They reach WebKit's Now Playing player, which hands them to
  the page's media session; since Play/Pause twice (2026-11-15) the browser
  sets play and pause handlers on every page, and with those set and none
  for `seekforward`, `seekbackward` or `seekto`, tvOS 27.2's WebKit drops
  the command. Measured in the simulator: the commands arrived, nothing
  moved; with the Media Session API off (Hide What's Playing) WebKit's own
  default moved the audio.
- **Now:** the browser also sets those three handlers, in the client
  world. The app seeks the element by the same rule as Left and Right in
  full screen (`MediaSeek.target`, now with `MediaSeek.RemoteSeek`) and
  shows the same position toast. A command that names no interval skips
  15 s, the interval WebKit offers the TV. A page's own handler for one of
  these actions wins; one it removes brings the browser's back.
- **The app's own `MPRemoteCommandCenter`** gets nothing: the app is not a
  player. `MPSkipIntervalCommand` and `changePlaybackPositionCommand`
  would only matter for a player of the app's own, which the Control
  Center bug's trials showed cannot become the now playing app while
  WebKit plays the sound.
- **A tool to send the commands:** `scripts/sim/media-command.py` sends
  MediaRemote commands in a simulator, to WebKit's player or to the now
  playing app, and lists the commands WebKit's player supports
  ([`testing.md`](../../testing.md#media-commands)). `/audio?seeks=1`
  reports each seek; `seekhandler=own|removed` sets the page's own
  `seekforward` handler.

Tests: `MediaSeekTests` (15, two new: reading the handler's details, and
where each command lands, live streams included). No UI test: the UI test
runner cannot send MediaRemote commands (they need an entitlement it does
not have). Checked by hand in the simulator with the tool above: skip
forward and back, seek to a time, past the end and before 0, the app in
front and in the background, a page with its own `seekforward` handler and
one that removed it, and Play and Pause commands still reaching the
browser's handlers.

Not checked: the Apple TV. The simulator showed that the commands work
once they reach WebKit's player, and that a command sent to "the now
playing app" from the test tool was dropped, while PineBoard's own
Play/Pause was resolved to WebKit's player. Whether Siri's commands reach
it is item 73 of [`device-checklist.md`](../../device-checklist.md). Not
built: a toast for a seek the page's own handler made.

Commits: `256e537e` (the simulator tool and the test page's seek reports),
`d91278bf` (the seek handlers, `MediaSeek.RemoteSeek` and its tests), and
the docs commit after them.
