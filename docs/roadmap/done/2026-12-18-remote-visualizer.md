# Show Remote Presses, a remote drawn for screen recordings

Candidate C52
([`c52-remote-visualizer.md`](../candidates/c52-remote-visualizer.md)),
rank 23 of the
[2026-12-17 ranking](../../research/2026-12-17-candidate-ranking.md). The
candidate file says why the remote has a window of its own and why the
switch is in Advanced.

- **Settings > Advanced > Show Remote Presses**, off by default, per
  profile. It draws a see-through Siri Remote in the bottom-right corner:
  the clickpad's four directions around Select, Back, TV, Play/Pause, the
  volume rocker, mute, power and Siri, in plain shapes.
- Each press lights its button in the profile's accent from the moment it
  starts until a quarter second after it ends. A press held half a second
  or longer gets a thicker outline while held. A finger on the clickpad
  shows as a dot that follows it. TV, Siri, volume, mute and power stay
  dark: tvOS never hands those presses to an app.
- The remote has its own window over the app's, shown and never key, with
  touches off. Recognizers that never recognize read the presses on the
  key window only, so a press shows once, and focus and presses go where
  they went before. It stays over Settings, sheets and the native player.
  The privacy cover goes over it; page snapshots and tab thumbnails never
  hold it.
- The phone's panel leaves the switch out, and backups carry it.
- Four new strings on the TV, in all twelve languages.

## Checked

- `RemoteVisualizerTests` (9) in BrowserCore: each press type lights its
  button and only that one, the afterglow and its end, a hold and the last
  press's name, two buttons at once, a press whose end never came, a press
  reported twice, and the touch dot held inside the clickpad. With the
  full package run (`mise run test`).
- `RemoteVisualizerTests.testShowRemotePressesLightsEachPress` in the
  tvOS 27.2 simulator: off by default, Settings > Advanced turns it on,
  then Up in Settings, Back, a held Select and Play/Pause each show, and
  Up and Back still move focus and pages as before.
- `mise run lint` and a Debug `build:sim`.

Not checked: the drawing's look and the touch dot on the TV (the simulator
sends no clickpad touches), and a recording made with it (device checklist
111).

Commits:

- `38af849f` feat(remote): draw the Siri Remote and light each press for recordings
