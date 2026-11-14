# Smart focus never lands on a video player

Status: fixed (7fa95f0)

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

## Cause and fix

Confirmed for all three shapes in fixtures. The poster and the frame's
play layer were dropped by the 60% rule; inside the frame the rule
measured against the frame's own viewport. The video was dropped as
covered: its controls layer, a sibling, was what the hit test found at
its middle.

Now an element larger than 60% of the screen stays out only when it
holds other targets or a frame (a page wrapper); one that holds none is a
target, and the ring is drawn round it, the player's frame. A `<video>`
whose cover lies within its own box is not covered, and Select clicks its
middle, which reaches the layer that starts it. An element with
`pointer-events: none` is no target, except a video (sites often set it
on the video under the layer).

Tests: `LinkTargetsTrialTests` `playSurface` and `videoUnderControls`
(both failed before); `LinkModeTests.testPlayersAreTargetsAndSelectStartsThem`
on `/links?kind=player`: Down and Up reach each player and Select reaches
each one's play handler (failed before). Not checked on the trial's sites.
