# The pointer glided on after quick taps on the clickpad's edge

Status: fixed (7a8b67e)

The owner tapped the clickpad's right edge about ten times quickly on a
page (Arrow Buttons: Move Pointer, Touch Surface: Move Pointer, build
`4498349`), and the pointer then glided on by itself, as if the edge were
still held.

- Cause, from the code: the browser kept the held arrows as a set of
  button types, filled when a press began and emptied only when its
  release reached `BrowserViewController`. A release that went elsewhere
  (a screen presented during the press, a press set whose first press was
  another button, which `pressesBegan` and `pressesEnded` looked past) left
  the arrow held for good, and `tick` glides the pointer while any arrow is
  held. A held arrow also stops touch from moving the pointer
  (`ArrowTouchGuard`), so the touch surface could not stop it either.
- Not reproduced: in the simulator, 30 quick `axe` taps moved the pointer
  18 points each and nothing glided; on the Apple TV, three rounds of ten
  pyatv `key:right` taps (old build) moved it about 180 points each and it
  stayed put. pyatv and `axe` send one press and its release at a time, so
  they cannot overlap presses the way a fast thumb can.
- Fix: held arrows are kept per press (`HeldPresses`). A new press of an
  arrow drops an older press of the same arrow (a button cannot go down
  twice without coming up); every frame, a held press that UIKit reports
  as ended or cancelled is dropped; a screen over the page lets go of every
  arrow; and every press in a set is handled, not only the first. A
  dropped press is logged (`An arrow's release never arrived; let go of
  it`), so the diagnostics log shows whether this happens on the TV
  (`7a8b67e`).
- With the fix on the Apple TV (`4b0b459`, the same pyatv taps): 180
  points per round of ten, no glide, and no `release never arrived` line.
- To check on the TV: tap the clickpad's right edge ten times as fast as
  you can, then let go. The pointer stops within a frame; if it glides,
  copy the diagnostics log.
