# StorageSurvivalTests: Play/Pause does not put focus on the address

Status: fixed (90708db)

Found by the milestone check on main at `12c9ce0` (2026-11-15, Release,
tvOS 27.2 simulator `WB-Pool-tv1`), in a class the check does not run
itself. `testTabsAndHistorySurviveEmptiedCaches`
(StorageSurvivalTests.swift:53) failed with "Play/Pause did not put focus
on the toolbar's address", and failed again alone on a fresh install.
The other test in the class passed.

The merge gate's e2e checks had to open a page before pressing Play/Pause
(their result depended on the app's state). This test may press it on a
state where Play/Pause now does something else, such as the start page
or a just-relaunched app with no page.

Next: find which state the test is in when it presses Play/Pause, decide
whether the app or the test has the behaviour wrong, and fix that one.

Cause: the test's timing, not the app. The test closes the page menu
with Back and at once calls `ToolbarPath.raise`. The menu was still on
screen, closing, so `raise` found no toolbar control with focus and
pressed Play/Pause 0.3 s after Back. A print of the accessibility tree
after each press showed what followed: that press was lost, focus came
back to the toolbar's Page Menu button as DESIGN.md asks (a menu closes
back to its button), the second press, from the toolbar, opened the
sidebar, and the third closed it to the page. The address never had
focus, so `raise` failed. With 2 s between Back and Play/Pause, pressed
by hand with `axe` on the same build, Play/Pause from the Page Menu
button opened the sidebar as it should.

Not fixed in the app: a Play/Pause within about 0.3 s of Back, while
the page menu is still closing, is lost. A person is unlikely to press
that fast; it is noted here in case it shows up on the TV.

Fixed in `90708db`: `raise` first waits, up to 3 s, until no page menu
or Share row is on screen, so every test that raises the toolbar right
after one of those menus starts from the same place. The class passed
(2 of 2) alone on a fresh install, Release, tvOS 27.2 simulator.
