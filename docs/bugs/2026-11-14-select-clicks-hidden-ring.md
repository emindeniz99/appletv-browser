# Select clicks an element while no ring is on screen

Status: open

Found in the owner's site trial (2026-11-14, tvOS 27.2 simulator, main
`2648f83`). The ring was on a button under a video player. Up found nothing
to land on, so the page scrolled a little and the ring disappeared. The
button stayed on screen. The next Select clicked that button and opened an
unrelated page, with no ring drawn anywhere.

What we know: an arrow with no target in its direction scrolls the page and
hides the ring, but `linkFocus` keeps the old element, and `activateLink`
(`Browser/Browser/BrowserViewController.swift`) clicks it. Its comment says
that with no ring yet Select only shows the ring; a hidden ring does not get
that treatment.

Next: Select must never act on something the viewer cannot see
highlighted. Either keep the ring on the element while it is still on
screen after the scroll, or make Select with no visible ring only show the
ring. Test it.
