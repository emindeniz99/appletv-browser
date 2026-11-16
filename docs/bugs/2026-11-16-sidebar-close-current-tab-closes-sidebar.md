# Close Tab on the current tab's row closes the sidebar

Status: fixed (c4dd5759)

The focus audit on main `50b06fed` (tvOS 27.2 simulator, 2026-11-16)
held Select on the current tab's row in the sidebar and chose Close Tab:
the sidebar and the toolbar closed and focus went to the page, in 2 of 2
tries. DESIGN.md says that after a close focus goes to the next row and
the sidebar stays open, as it does for any other row.

Two things closed it. Closing the shown tab shows another, and
`BrowserViewController.displaySelectedTab` treats every newly shown tab
as a page chosen, which closes the sidebar. And when the tab shown next
is of the other kind (a page after a start page, or the other way),
`ToolbarMachine` handled the start page coming or going by leaving the
sidebar state.

The fix: a tab shown because the shown one closed with the sidebar open
is not a page chosen, and the machine keeps the sidebar open across the
start page coming or going. `SidebarTests.testCloseTabOnTheCurrentRowKeepsTheSidebarOpen`
fails before it; `ToolbarStateTests` checks the machine.
