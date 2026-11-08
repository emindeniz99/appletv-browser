# A thumb brushing the touch surface moves the pointer

Status: fixed (4dbe5af)

Pressing the edges of the Siri Remote's clickpad to move the pointer step
by step, the thumb also touches the touch surface, and the pointer slides
away from where the arrows put it.

- Fixed in code, waiting for the owner's thumb: an arrow press
  undoes the touch moves of the 0.15 s before it, touch moves nothing while
  an arrow is held, and for 0.5 s after one it needs 60 touch points of
  travel instead of 8 (`ArrowTouchGuard`, [`engine.md`](../engine.md#moving-the-pointer)).
  Settings > Siri Remote > Touch Surface > Clicks Only stops touch moving
  the pointer at all.
- On the Apple TV (2026-11-07, pyatv, `/heavy`): five `key:right` taps
  moved the pointer about 90 points in a straight line; a 150-unit swipe
  still moved it about 500 points; a 20-unit swipe sent right after
  `key:down` moved nothing, and the same swipe a second later moved it
  about 23 points.
- pyatv cannot brush the surface the way a thumb does, so this stays open
  until the owner has run this on the TV:
  1. Open a page with small links close together (a news site's list).
     Settings > Siri Remote: Arrow Buttons Move Pointer, Touch Surface
     Move Pointer.
  2. Tap the clickpad's right edge ten times, the way you did when the
     pointer slid. The pointer should move in even 18-point steps, in a
     straight line, and not drift up or down between taps.
  3. Hold the right edge for a second with the thumb resting on the
     surface. The pointer should glide straight, and stop where you let go.
  4. Right after letting go, brush the surface lightly: the pointer should
     stay. Then swipe on purpose: it should move as usual.
  5. Set Touch Surface to Clicks Only. Swipe: the pointer stays. Click a
     link: it opens. Hold Select on empty page space: Scroll mode starts,
     and a swipe scrolls the page.
  6. Say which steps failed; for a drift, say whether it came at the press,
     during the hold or after.

The owner tried it on the TV on 2026-11-07 (main with `7a8b67e`, the stuck
arrow fix): taps step evenly and the pointer stops. Closed.
