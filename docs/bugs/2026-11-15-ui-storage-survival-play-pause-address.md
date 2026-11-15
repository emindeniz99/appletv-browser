# StorageSurvivalTests: Play/Pause does not put focus on the address

Status: open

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
