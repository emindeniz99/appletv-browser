# Smart focus never lands on a video player

Status: open

Found in the owner's site trial (2026-11-14, tvOS 27.2 simulator, main
`2648f83`), on three sites. A full-width 16:9 player is never a ring
target: Down from the content above jumps past it to what is below, and Up
from below finds nothing.

Seen in three shapes:

- A click-to-play poster over the player area (about 1780 × 1000 CSS pixels
  in a 1920 × 1080 viewport) that loads a player frame from another origin.
  Select with no ring on screen happened to start it, by luck (see
  `docs/bugs/2026-11-14-select-clicks-hidden-ring.md`).
- A player whose play button lives inside a frame from another origin.
- A page `<video>` under its own transparent controls layer: the control
  bar under the picture gets the ring, the picture does not.

Suspected cause: the scanner leaves out weak and pointer-cursor elements
that cover more than 60% of the screen, a rule meant for page wrappers with
a click handler (`PageLinks.swift`, `linkTargets`). Inside a frame from
another origin the frame's own viewport is the screen, so a full-frame
overlay covers 100% of it.

Next: a big element should count as a wrapper only when it holds other
targets; a big element with none (a play surface) is a target. Test the
three shapes, and make Select on the player start it.
