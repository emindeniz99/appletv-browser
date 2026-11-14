# The ring walks behind a modal dialog and cannot reach its close button

Status: fixed (7fa95f0, 7a070c4)

Found in the owner's site trial (2026-11-14, tvOS 27.2 simulator, main
`2648f83`). The site opens a modal on load: a fixed full-screen dim
backdrop, a centred panel of about 1272 × 721 pixels that is one large
image link, and a small close button (`<button aria-label=…>` with
`autofocus`) in the panel's top-right corner, inside the link's box.

- The ring starts on the large link. Down and Up then move it to cards on
  the page behind the modal. Select there clicks the modal's link under
  that point and opens the advertised page.
- No arrow reaches the close button, because it lies inside the current
  target's box and the direction search only looks past the box's edges.
  With smart focus alone the viewer cannot close the modal.

`PageLinks.swift` says a full-screen dialog's backdrop covers the page so
the ring stays in the dialog. Why it did not here is unknown: the modal may
appear after the scan with no new scan, or its backdrop may let hits
through (`pointer-events: none`).

Next: a fixture with this shape; targets under a modal are left out, and an
arrow reaches a target inside the current target's box in the direction of
its position.

## Cause and fix

Not the scan's timing: the page is scanned on every move. Two holes, both
reproduced in a fixture:

- The hit test only checks elements on screen. Cards below the screen were
  listed as "off screen, a scroll brings them out", so Down went to them
  and the page scrolled them under the fixed modal. With a backdrop that
  lets clicks through (`pointer-events: none`), the cards on screen also
  passed the hit test.
- The close button lay inside the big link's box, where the direction
  search never looks.

Fix (`7fa95f0`): the scan finds the modal by the element at the screen's
middle (an open modal `<dialog>`, else the nearest fixed element round it
covering 85% of the screen, or a third of it clear of every edge) and
lists only what the modal holds, frames included. A fixed layer that holds
no target (a page's background) is no modal, and a sheet fixed to the
bottom edge is not one either. Fix (`7a070c4`): with nothing else that
way, a target nested with the ring's element is next when its middle lies
that way from the element's middle.

Tests: `LinkTargetsTrialTests` `modal` (failed before) and
`fixedBackground`; `LinkNavigationTests.nestedTarget` (failed before);
`LinkModeTests.testRingStaysInAModalAndReachesItsCloseButton` on
`/links?kind=modal` (failed before: the ring went to five cards). Not
checked on the trial's site.
