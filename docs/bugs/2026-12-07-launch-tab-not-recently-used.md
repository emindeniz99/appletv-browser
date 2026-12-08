# Back on a new tab after launch shows the wrong tab

Status: fixed (8233307b)

Found in the Webby audit
([`research/2026-12-07-webby-audit-core.md`](../research/2026-12-07-webby-audit-core.md),
finding 3). Read from the code, then reproduced in the simulator (below).

## What happens

After a launch that restores the tabs, open New Tab from the sidebar, then
press Back on its start page. The new tab closes, and the browser shows the
tab next to it in the list instead of the tab you were on. With tabs X, Y,
A (shown) and Z, the new tab goes last, and Back shows Z.

The tab shown at launch also stays outside the four live engines until the
idle timer frees it, five minutes later.

## Cause

`TabManager.restoreSession` sets `selectedID` (`TabManager.swift:123`, from
Webby) without `touch(_:)`, so `LiveEngines.order`, and with it
`recentlyUsedIDs`, starts without the tab on screen. Only `select(_:)` adds
a tab. The sidebar's New Tab has no opener
(`BrowserViewController+Sidebar.swift:96-98`), so `BackPress` answers
`.closeTab`, and `closeReturningToPrevious` (`TabManager.swift:356-360`)
finds no earlier tab. `close(_:)` then shows the tab at the closed one's
index.

## Fix

Call `touch(_:)` for the selected tab at the end of `restoreSession`. A test
should restore a session with the shown tab not last, open a tab without an
opener and check which tab Back shows.

## Fixed

`restoreSession` touches the tab it shows, as `select(_:)` does.
`IdleTabsTests/testBackOnANewTabAfterARelaunchShowsTheTabThatWasShown`
relaunches with tabs a, b (shown) and c, opens New Tab from the sidebar and
presses Back on its start page. Before the fix it failed in the tvOS 27.2
simulator: Back showed c, whose page the test server saw load. With the fix
b shows and no page loads (2026-12-08).
