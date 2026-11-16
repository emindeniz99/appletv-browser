# Right out of the sidebar returns to the start page's first tile

Status: fixed (772917b8)

The focus audit on main `50b06fed` (2026-11-16) opened the sidebar with
Left from a tile lower on the start page, then pressed Right from a
lower row: focus went to `start.first` and the page scrolled back up.
DESIGN.md says Right returns focus to the page where it was.

The cause: `BrowserViewController.focusShelves` always let the start
page take its default focus, the first tile. The fix keeps the tile a
Left came from, with its tab, and the shelves take focus there when the
sidebar closes onto that start page, with Right or with Back.
`SidebarTests.testRightReturnsToTheTileThatOpenedTheSidebar` fails
before it.
