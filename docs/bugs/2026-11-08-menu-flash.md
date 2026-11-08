# Menu buttons flashed white as focus moved

Status: fixed (1a02c47)

On the owner's TV (build 24aca9d), moving focus in the Play/Pause menu
made other buttons turn white for a moment, seemingly at random.

Reproduced in a simulator (tvOS 27.2, Release) by filming the menu with
`simctl io recordVideo` and reading every frame. Two glitches:

- **A whole row lit up.** On the first press after a pause, or on Up or
  Down into or out of a row, every other button of the row turned white
  with its white label on it, then faded out. Seen on PAGE,
  LIBRARY and THIS SITE (from Find to Reader, PAGE's other four buttons
  went white), in 7 to 13 frames of every run. Two things cause it: the
  `GlassEffectContainer` around each row, and `.glassProminent` with a
  clear tint (commit 5dd978a made every menu button one). On PAGE sweeps,
  taking out either was enough (none in two runs each); Up through the
  rows still lit rows with either one left, and stopped only with both
  gone (none in three runs). A darker backdrop, a container spacing of 0
  and no focus sections changed nothing.
- **The button focus left went blank white.** `ChromeButtonLabel` turns
  its label white when `isFocused` goes false, at once; the glass behind it
  stays white for one to two frames, and once 0.4 s. With `.glass`, which
  fades instead, a plain switch would have made it 4 to 6 frames.

Fixed in the commit that adds `scripts/ui/menu-flash.py`: the menu's rows
are plain stacks; `ChromeButton` and This Site's quick buttons use
`.glass`, tinted with the accent while a switch is on (`chrome(isOn:)`,
still one style type, so a switch stays one button); and the label turns
dark at once on focus and fades back to white over 0.35 s, as the glass
does (a fade in as well left the button gaining focus blank for two frames
on a move down a row). Screenshots look the same as before.
`mise run menu-flash -- <sim-udid>`
([`testing.md`](../testing.md#menu-buttons-flashing-white)) films the presses
that showed both and fails on more than two light buttons in a frame or a
white button with no label: before the fix, 43 frames with a row lit and
115 blank buttons; after it, none in three runs. Not checked on the TV.
