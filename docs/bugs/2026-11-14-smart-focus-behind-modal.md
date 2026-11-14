# The ring walks behind a modal dialog and cannot reach its close button

Status: open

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
