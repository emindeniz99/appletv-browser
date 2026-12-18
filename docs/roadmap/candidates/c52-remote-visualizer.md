# C52: remote visualizer

Area: Other. Row C52 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as Show Remote Presses in Settings > Advanced
([`2026-12-18-remote-visualizer.md`](../done/2026-12-18-remote-visualizer.md)).

## The choice (2026-12-18)

**Where the switch lives.** Settings > Advanced, off by default, per
profile. You turn it on to record the screen and off again; nobody browses
with it on. DESIGN.md keeps Advanced for engine and diagnostic switches,
and Check Video Streams already sits there. The phone's panel leaves it
out (`SettingsCatalog.leftOutKeys`): only a recording of the TV's own
screen needs it.

**How it is drawn.** Options compared:

1. A view inside the browser's window, over the page.
2. A window of its own over the app's, shown and never made key.

Chosen: option 2. A view in the browser's window sits under the sheets,
Settings and the native player, which open their own windows or cover the
browser, so the recording would lose the remote exactly where presses
matter. A view in the hierarchy can also take focus or a touch if a later
change forgets to turn that off. A window that never becomes key and has
touches off cannot. The privacy cover finds the highest window and goes
over it, so a private tab's cover still hides everything.

**Which presses.** tvOS hands an app Up, Down, Left, Right, Select, Back
(Menu) and Play/Pause. The TV button, Siri, volume, mute and power go to
the system. The drawing shows those five buttons dark, so the picture is
still a whole remote. A press that starts and ends within a frame still
lights for a quarter second, and a press held half a second gets a thicker
outline: Select hold opens link actions, and a recording should show it.

**Orbrisa's visualizer** (its `BrowserRemoteVisualizer.m`) gave the idea.
Orbrisa has no licence, so the drawing and code here are new and use no
Apple artwork.
