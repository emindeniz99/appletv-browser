# Open as App looks like a command and says nothing when pressed

Status: fixed (dae7a6a5, 4c7e2679)

Found on 2026-12-23 in the [0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2 simulator. The held menu of a
favourite's tile had a row "Open as App". Select on it opened nothing, said
nothing, and the tile looked the same. It is a switch: from then on the tile
opens full screen, as an app.

**Cause.** A command's name on a setting. The only sign was a check mark in
the menu, which closes with the press.

**Fix.** The row is "Always Open as App", still with its check mark while on,
and a toast says what the press changed: "Example now opens full screen, as
an app." or "Example now opens as a page again." The phone's editor and
Settings > Tabs > On Launch use the same name.

Considered: opening the site as the switch goes on. It would then do two
things, and turning it off would have to open nothing.

`WebAppTests/testTheHeldMenusSwitchSaysWhatItChanged` presses the row twice
and reads both toasts.
