# The Remote Controls Guide describes controls that have changed

Status: open

Found by the UI audit for the design pass (2026-11-12, main at `9005b28`).
The guide (`ControlsGuideView` in `Browser/UI/SettingsView.swift`, shown on
a profile's first launch and from the menu's Help) no longer matches
[`remote-controls.md`](../remote-controls.md):

- **Hold Play / Pause** reads "Play the video under the pointer full
  screen". While page media plays, the hold opens the menu instead, and on
  the Apple TV a press over playing media often never reaches the app
  (docs/bugs/2026-11-08-held-play-pause-missed.md).
- **Click & Hold** reads "Drag a slider, map or canvas, or switch to
  Scroll mode". Since 2026-11-09 the hold steps through four: the pointer,
  Links mode, Clicks Only, Scroll mode. The guide never mentions Links
  mode.
- **The button says "Start Browsing"** when the guide was opened from
  Help, over a page the person was already browsing. It should say Done
  there.

Nothing checks the guide against the code: its eight rows are literal
strings.

To fix, with the class: the rows come from the same table the remote
handling uses (`ModeCycle` for the hold's steps, the Play/Pause hold's two
cases), or a test compares the guide's rows with it, so the next change to
an input fails a test until the guide follows. The button's title depends
on who opened the guide. The design pass rewrites the guide once more when
the toolbar replaces the menu
([`design/2026-11-12-safari-for-tvos.md`](../design/2026-11-12-safari-for-tvos.md#stage-6-the-toolbar-and-the-sidebar-replace-the-menu));
this bug is about what it says today.
