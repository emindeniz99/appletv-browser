# Select clicks an element while no ring is on screen

Status: fixed (d4667e9)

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

## Cause and fix

`activateLink` clicked the ring's element whenever `linkFocus` held one,
and when the element was off screen it clicked at the hidden pointer's
old place, on whatever the scroll had brought there. The test reproduces
that: after two Downs with no link below, Select clicked a paragraph.

Fix: Select acts only when the ring is shown and its element is still on
screen; otherwise it shows the ring on the element nearest the hidden
pointer and clicks nothing. Chosen over the other option, keeping the
ring on its element after the scroll, because that is already the rule
(`refreshLinkRing` redraws it while its element is on screen); what was
missing was Select checking that a ring was there at all, and this rule
holds for every path that hides it.

Not reproduced: why, in the trial, the ring hid while the button stayed on
screen. The rule makes it harmless either way: that Select now only shows
the ring.

Test: `LinkModeTests.testSelectWithNoRingOnScreenDoesNotClick` on
`/links?kind=gap` (failed before: it clicked `para-8`).
