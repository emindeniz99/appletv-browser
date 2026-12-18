# Desktop mouse mode in the panel (C39)

- On a computer (the page's main pointer hovers and is precise), a hover
  over the trackpad moves the TV's pointer, a click clicks however long
  it is held, and the wheel scrolls.
- Capture Mouse takes the mouse with Pointer Lock until Esc; a browser
  that refuses gets a toast and keeps hovering.
- Moves and scrolls keep to 100 messages a second in the panel, under the
  TV's 120; what does not fit adds up for a later frame.
- Not built: the row's phone gesture for the alternative click.

The approaches compared are in
[`2026-12-18-desktop-mouse-mode.md`](../../research/2026-12-18-desktop-mouse-mode.md).

Checks: `scripts/remote/motion.test.mts` (the budget against the TV's
limit), e2e-secure's "mouse mode on a computer" in the quick tier
(`e2e-mouse.mts`), and device checklist item 109a to c.

Commit: `8f5354fe`.
