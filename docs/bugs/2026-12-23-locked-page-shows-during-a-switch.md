# A locked profile's page shows while another profile opens

Status: fixed (05f3bd71)

Found by the review of 2026-12-23 (L7). In 0.9.0 and before.

A profile with a PIN had locked, with its picker over its page. Whoever chose
another card there, without the PIN, saw the locked page until the other profile
was open.

## What went wrong

The leave closes the screens over the page first and the tabs last. Between them
WebKit reads the session storage and the cookies. That takes a fraction of a
second, and up to 6 s when WebKit does not answer.

Seen in the simulator on `e4f5dc3a` (Release) with the leave held for 2.5 s: the
whole locked page was on screen after Guest had been chosen. An unlocked page came
back the same way, under the open sidebar, on every switch from the picker.

## Fix

A plain window covers the scene from the choice until the next profile's browser
is in place (`ProfileSwitch`, `SceneCover`), for every switch and for a restore.
It has the colour of the picker and of the start page, so the picker's cards go and
the next page comes, with no other page between.

Keeping the picker up instead was weighed. It would have to close after the tabs
do, in the frame before the browser is replaced, with an empty browser under it.
Until then it would hold focus and take Menu and a second choice. The cover is not the
key window and takes no focus and no press. A picture of the screen as the cover
was turned down: right after a return to the app the last frame drawn can be the
locked page itself.

Tests: `ProfileTests/testALockedPageStaysHiddenWhileAnotherProfileOpens` and
`testTheOldPageDoesNotComeBackWhileAnotherProfileOpens`, which look at the screen
while `-WBTestSlowSwitch` holds the leave.
