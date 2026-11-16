# Back from the sidebar always lands on the toolbar's address

Status: fixed (44e30d14)

The focus audit on main `50b06fed` (2026-11-16) found that Back from the
sidebar always put focus on the toolbar's address, whatever opened the
sidebar: `ToolbarMachine` returned `.address` for every sidebar Back, and
the toolbar's focus target was only ever the address. DESIGN.md's focus
table says a layer closes onto the control that opened it. After a Left
at a page's leading edge, which opens the sidebar with the toolbar down,
one Left took two Backs to undo.

The fix: the machine records what opened the sidebar (`SidebarOpener`).
Back returns to the Sidebar button when it, or a Left from it, opened the
sidebar; to the page, toolbar down, after a Left at its edge; to the tile
after a Left from a start page tile; and to the address after Play/Pause,
one step back along the cycle. `SidebarTests.testBackReturnsToWhatOpenedTheSidebar`
fails before it.
