# The ring starts behind a popup that appears after the page loads

Status: fixed (cc3e48b)

Found in the second round of the owner's site trial (2026-11-15, tvOS 27.2
simulator, main `0187620`). A page opens a modal popup a moment after it
loads. The ring has already landed on the site's logo, which the popup's
backdrop now covers. The first arrow moves the ring into the popup and the
popup rule then holds it there (the fix of
`docs/bugs/2026-11-14-smart-focus-behind-modal.md` works), but until that
arrow the ring sits on a covered element, and a Select there would hit the
backdrop.

Next: when a modal appears and the ring's element is outside it, move the
ring into the modal (its `autofocus` element, else its first target). A
fixture whose modal appears 1 s after load, and a test that the ring is
inside it without any arrow.

## Fix

The page's `changed` message already made the browser check where the
ring's element is (`refreshLinkRing`). That check now also asks whether a
modal is on screen that does not hold the element
(`PageFunctions.linkOutsideModal`, using the scanner's modal rule, now
shared as `PageFunctions.linkModal`). If so, the ring moves into the
modal: onto its `autofocus` element or the page's focus, else its first
target (`LinkNavigation.modalStart`; the scanner marks `af`). Select makes
the same check and moves the ring instead of clicking the backdrop.

Tests: `LinkModeTests.testLatePopupTakesTheRing` on
`/links?kind=late-modal` (a modal 1 s after load; the ring is on Accept,
its autofocus button, with no arrow; `&autofocus=0`: on Decline, the
first), failed before (the ring stayed on Logo).
`LinkTargetsSecondTrialTests` `outsideModal` and `playersAndAutofocus`,
`LinkNavigationTests.containedAndModalStart`. A ring inside a frame from
another origin is not checked against a modal of the main page. Not
checked on the trial's site.
