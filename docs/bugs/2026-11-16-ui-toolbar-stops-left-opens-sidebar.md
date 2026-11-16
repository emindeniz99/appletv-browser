# The toolbar stop count test loses focus to the sidebar

Status: fixed (d0535f8b)

`FocusTransitions.testToolbarFitsTheSafeAreaWithAtMostTenStops` failed in
the milestone check on `603e148` with no focused `toolbar.` element, and
again on the first of five Release runs alone on main `d7da213f`
(2026-11-16, tvOS 27.2 simulator).

The cause is in the test. To reach the toolbar's leading end it sent twelve
Left presses at once, then read the focused control. Since `ed4cdb2d`
(2026-11-15) a Left from the toolbar's first control, Sidebar, opens the
sidebar beside the toolbar, as DESIGN.md asks. Whether one of the twelve
presses came after focus had reached Sidebar depended on how fast the
simulator took them. When one did, the sidebar opened with focus on the
current tab's row, which has no `toolbar.` identifier. The failing run's
UI tree shows that: the sidebar open, its "Find on Page" cell focused, and
the toolbar moved right beside it.

The app does what DESIGN.md says. The fix is in the test: it presses Left
one at a time and stops once Sidebar has focus.

Checked on 2026-11-16: five Release runs of the test alone in a row passed.
