# Right closes the sidebar

The owner asked on 2026-11-15 for Right in the sidebar to close it and
return to the page, as the TV app's sidebar does. Before, focus stayed on
the row: nothing to the right of those rows could take focus.
Done on `feat/sidebar-swipe-right-closes`. The rule is in
[`DESIGN.md`](../../../DESIGN.md) (The sidebar, the focus table and the
remote table), the mechanism in [`engine.md`](../../engine.md) (The
sidebar), and the inputs in
[`remote-controls.md`](../../remote-controls.md).

- **Right from a row below the top one** (New Tab, a tab row, Bookmarks,
  History, Settings), pressed or swiped, on either side of the switch,
  closes the sidebar and the toolbar raised with it. Focus goes back to
  the page, where the highlight was. On the start page the toolbar stays
  and focus goes to the shelves. A 2 pt strip along the panel's trailing
  edge takes the focus move (`SidebarRightCatcher`), and the browser hands
  `ToolbarEvent.rightFromSidebar` to `ToolbarMachine`.
- **Right from the top row** (the switch's Private segment, or the profile
  row from the second profile on) still goes into the toolbar, and the
  sidebar stays. The strip takes focus only while the focused row's
  middle lies below the toolbar's foot.
- **Arrows in the sidebar leave the page alone.** Found on the way: every
  arrow pressed in the sidebar also reached the browser's press handling
  and walked the page's highlight under it, so Right would have returned
  to a highlight somewhere else. While the sidebar is open the browser
  leaves arrows to the focus engine.

Tests: `SidebarTests.testRightFromALowerRowClosesIt` (failed before each
change: first focus stayed on the tab row, then the highlight had moved
from Item 1 to Item 2), `testRightFromTheTopRowGoesToTheToolbar`
(the profile row, and the switch under it), and
`ToolbarStateTests.rightFromSidebar`. Not checked: the switch as the top
row (the pool simulators keep a second profile), and the swipe itself,
since XCUIRemote cannot swipe. The swipe reaches the same focus engine
search as the press; it has not been tried on the TV or with the iPhone's
remote.

Commits: `ddd8f78` (the change and its tests), and the docs commit after it.
