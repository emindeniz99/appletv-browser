# Move favourites and bookmarks as the Home Screen moves apps

Asked for by the owner on 2026-11-15, branch
`feat/rearrange-like-home-screen`: rearranging should feel like the Apple TV
Home Screen. The tiles jiggle, you carry one with swipes and arrows, and a
press stops it. Until then the TV offered only Move to Front, and only the
phone reordered freely. The rules are in [`DESIGN.md`](../../../DESIGN.md)
(The start page: Edit in place; Teaching: Bookmarks; The sidebar), the
mechanism in [`engine.md`](../../engine.md#move-on-a-grid-of-tiles), the
order as stored in [`storage.md`](../../storage.md).

- **Move in the held menu** of a start page favourite and of a tile in
  Bookmarks, in place of Move to Front. The held tile lifts and shows
  arrows and jiggles, and Left, Right, Up and Down carry it one cell
  across the grid and its rows. Left and Right stop at a row's ends; Down
  onto a shorter last row lands on its last tile. Select drops it. Back
  drops it where it is. Play/Pause does nothing special. Each step is saved
  through `LibraryStore.moveFavorite` (or `moveBookmark` for Bookmarks' own
  section), so iCloud's copy and the phone see the new order. Code:
  `TileMove`, `TileJiggle` (BrowserCore), `TileCarry`, `TileCarryHost`.
- **Left from the start page's leading edge opens the sidebar** (the owner's
  addition the same day), as Left at a page's leading edge does. A carried
  tile takes that Left instead. Code: `ToolbarMachine` (`.leftAtEdge` on
  the start page), `StartPageLeftCatcher`.

## Where it differs from the Home Screen

What tvOS does was looked up, not measured: holding Select on an app in
the tvOS 27.2 simulator's Home Screen, through `axe`, never opened its menu,
so nothing there could be watched.

- **Which tiles jiggle.** Apple's guide says the app being moved jiggles,
  and only the carried tile jiggles here (owner, 2026-11-15). The first
  version jiggled the whole grid, from the owner's first words.
- **The numbers.** tvOS publishes none. The jiggle uses iOS SpringBoard's as
  published from reverse engineering (a Stack Overflow answer that calls
  them Apple's original): ±0.03525565 rad, a 1 pt shake over five
  keyframes, a 0.25 s cycle.
- **Back.** No source says whether Back puts the app back. The Home Screen
  has no undo for its layout, and Back keeps the tile where it was carried.
  The owner made that the rule everywhere (2026-11-15): the sidebar's Move
  of a tab row, which put the row back on Back, now keeps it where it is
  too.
- **Entering.** tvOS 17 and later open a held menu with Edit Home Screen and
  Move to; here the menu says Move.
- **Reduce Motion.** Apple documents nothing for the Home Screen's jiggle.
  Here nothing jiggles, and the arrows on the held tile say it is lifted.

## Tests

- Package: `TileMoveTests` (8: within a row, row ends, across rows, a
  shorter last row, four columns, nothing to move, reading-order steps,
  back to the origin), `TileJiggleTests` (3: amplitude, period, Reduce
  Motion), `FavoriteOrderTests.otherBookmarks`,
  `ToolbarStateTests.leftAtEdgeOnTheStartPage`.
- UI: `RearrangeTests` (a favourite carried Right and Down survives a
  relaunch; Back drops where it is and Left in a move never opens the
  sidebar; a bookmark carried in its section survives a relaunch, the
  favourites untouched), `SidebarTests.testLeftFromTheStartPageOpensTheSidebar`
  and `SidebarTests.testBackDropsACarriedRowWhereItIs`. XCUIRemote cannot
  open a held menu, so `-WBTestMove` lifts the first tile (or, with
  `sidebar`, the current tab's row).
- Remote: `AgentAccessTests.typeNames` reads a panel's name through the
  carry host.

Run on the branch (tvOS 27.2 simulator, Debug): the package suites
`TileMoveTests`, `TileJiggleTests`, `FavoriteOrderTests`,
`ToolbarStateTests`, `SidebarTests`, `BookmarkBatchTests` and the other
LibraryEdits suites, 54 tests, all passed; UI `RearrangeTests` 3 of 3,
`SidebarTests` 14 of 14, and `FocusTransitions`
`testNewTabOpensTheStartPageOnItsFirstItem` and `testStartPageRows`.

After the merge gate's e2e failure and the owner's two decisions (merged
with main at `c0c2e240`): package tests 48 in 7 suites, UI `RearrangeTests`
3 of 3 and `SidebarTests` `testBackDropsACarriedRowWhereItIs`,
`testLeftFromTheStartPageOpensTheSidebar`,
`testLeftAtTheLeadingEdgeOpensTheSidebar` and
`testPinnedRowsOpenTheirScreens`, and `mise run e2e:quick` twice in a row
in full (e2e 62 of 62, e2e-secure 66 of 66, each time). Rebuilt onto main
at `36df94e8`: package tests 49 in 7 suites, UI `RearrangeTests` 3 of 3 and
the whole `SidebarTests` class, 15 of 15, and `mise run e2e:quick` once
(62 of 62, 66 of 66).

## The merge gate's e2e failure

The gate's quick tier failed "press by identifier opens All Tabs": the
screen read `BrowserViewController > TileCarryHost`. Every panel is shown
in `TileCarryHost`, and the screen's name came from its controller's
type, from which `AgentSnapshot.shortTypeName` took off only
`UIHostingController<`. The phone's Back had the same trap: it used a
panel's own dismiss only for a type named `UIHostingController<`. Both
now see through the host.

## Commits

- `51d2486f` feat(library): add the rules for carrying a tile across a grid
- `1ea143ca` feat(start-page): open the sidebar with Left from a shelf's first item
- `1d349264` feat(start-page): move favourites and bookmarks as the Home Screen does
- `231d398a` fix(remote): name a panel's screen through the carry host
- `13ff176a` feat(start-page): jiggle only the carried tile, as tvOS does
- `627eb95f` feat(tabs): keep a carried tab row where it is on Back

## Not verified

- A swipe on a real Siri Remote. XCUIRemote and `axe` only press. A swipe
  takes the focus engine's path (`shouldUpdateFocus` with a heading), so at
  a shorter last row it may find no tile below and not move, where a press
  does.
- VoiceOver on the TV: the announcements and Move Left and Move Right were
  not heard or used.
- The Apple TV itself: not installed there, as asked.
- The first Select after a held menu closes is still lost
  ([`2026-11-14-select-lost-after-held-menu.md`](../../bugs/2026-11-14-select-lost-after-held-menu.md)):
  after Move from the menu, the first Select did not drop the tile in the
  simulator. Back drops it either way.
