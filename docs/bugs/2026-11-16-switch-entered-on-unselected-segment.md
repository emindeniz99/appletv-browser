# Up from New Private Tab lands on the unselected segment

Status: fixed (c0756e63)

The focus audit on main `50b06fed` (2026-11-16) pressed Up from New
Private Tab on a sidebar opened on the Private side: focus landed on the
"Tabs" segment, which is not selected, so a stray Select switched sides.
tvOS enters a segmented control on its selected segment.

The cause: `SegmentSwitch` left the choice to the focus engine, which
took the nearer segment. It now tracks which segment has focus and makes
the selected one its default with `userInitiated` priority, so a press
into the switch lands there. When focus was on a segment just before,
tvOS went back to that one, so the test opens the sidebar on the Private
side without visiting the switch:
`SidebarTests.testUpFromNewPrivateTabLandsOnTheSelectedSegment` fails
before the fix.
