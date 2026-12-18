# Magnifier, a lens beside the pointer (C6)

Small targets are hard to hit from the sofa, and page zoom moves the
whole layout to make them bigger. The ways in and the drawing methods
compared are in [`c06-magnifier.md`](../candidates/c06-magnifier.md).

- The page menu's Magnifier row, under Pointer Mode, turns a lens on and
  off. No hold was free on a page with the pointer.
- The lens is 480 by 300 points and shows the page around the pointer at
  2×, with a ring in its middle where Select clicks. It sits above that
  area, below it near the screen's top, inside the safe area, and never
  over the target (`Magnifier`).
- It copies the region with `resizableSnapshotView` when the pointer
  moves and ten times a second besides (`MagnifierView`). The diagnostics
  log's "Magnifier off" line gives the copies' count, average and slowest
  time.
- While it shows, the pointer moves at half speed (swipes, arrows, the
  phone), Snap to Links waits and the pointer does not fade.
- Back ends it before anything else Back does; so do the row, another
  tab, and the page leaving the pointer. The toolbar, a panel or Drag
  mode hide it until they close.
- In smart focus and Keyboard the row switches the page to the pointer,
  as a held Select does. Under VoiceOver the row is dimmed.

## Checked

- `MagnifierTests` (8) in BrowserCore: the area is centred on the
  pointer; the lens goes above, below near the top, beside on a short
  screen, clamps at the sides, and over a grid of every reachable point
  stays inside the safe area and off the area it shows; half speed
  halves Click Only's step. `MenuLayoutTests`, `MenuActionsTests` and
  `ReaderTests` for the twelfth row.
- `MagnifierUITests` (2) on test page `/small-targets` (53) in the tvOS
  27.2 simulator: three half-speed steps reach the next 14-point button
  and Select clicks it, the lens is above it, Back closes the lens and
  full speed returns; from smart focus the row brings the pointer and
  turns the lens off.
- The full `mise run test`, `mise run test:scripts`, `mise run lint` and
  a Debug `build:sim`.

Not checked: sharpness at 3 m, the feel of half speed, and copy times on
an Apple TV ([device checklist](../../device-checklist.md) item 114).

Commits:

- `16a99fc0` feat(input): add a magnifier lens beside the pointer from the page menu
- `b85a004a` docs(device): add a Magnifier checklist item
