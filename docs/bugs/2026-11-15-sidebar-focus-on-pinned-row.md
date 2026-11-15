# SidebarTests fail with focus on the current tab's row

Status: fixed (88e2477, 8e2502c)

The milestone check on main `359cc04` (Release, tvOS 27.2 simulator, each
UI class on a fresh install, 2026-11-15) failed 2 of 13 SidebarTests, both
in `openSidebar` (SidebarTests.swift:344):

- `testOpensOnTheCurrentTabRow`: "Focus is wrong on the sidebar: |Start
  Page holds it".
- `testPinnedRowsOpenTheirScreens`: "Focus is wrong on the sidebar: |Find
  on Page holds it".

The same class passed 13 of 13 on `915b0a7` earlier that day.

## What the app did

Nothing wrong. The accessibility tree each failure printed has focus on the
current tab's row, as DESIGN.md asks: the "Start Page" cell (the new tab,
second row, marked selected) and the "Find on Page" cell (the only tab).
The empty identifier before the `|` is the test's own reading failing, not
focus being elsewhere. No app code that the sidebar's focus depends on
changed between `915b0a7` and `359cc04`, and SidebarTests and ToolbarPath
did not change either, so there was nothing to bisect.

## Cause

The test's focus reading, since the sidebar's rows became system list rows
(`ab89f0f`). `expectFocus` polls for five seconds, and each look asked
several queries in turn: the focused element, the focused cell, then, with
no focused cell, the first focused element that has an identifier, through
`snapshot()`. Each query takes a snapshot of its own. A look taken in the
moment after Play/Pause, while focus was on its way from the toolbar to
the sidebar, found no focused cell and no focused element with an
identifier (the page under the sidebar reports its elements as focused,
without one). A `snapshot()` that matches nothing retries before it gives
up, and under load that took all the time the poll had:

| Run | Play/Pause | First look finds no cell | Lookup gave up | Result |
| --- | ---: | ---: | ---: | --- |
| `359cc04`, `testOpensOnTheCurrentTabRow` | 15.11 s | 17.29 s | 21.24 s | failed, one look in 5 s |
| `359cc04`, `testPinnedRowsOpenTheirScreens` | 9.82 s | 10.15 s | 15.10 s | failed, one look in 5 s |
| current main, `testPlayPauseCycleAndBack` | 8.58 s | 8.86 s | 11.79 s | passed, second look at 12.09 s |

The loop's deadline had passed when the one look ended, so it never looked
again, and the message carried that look's empty identifier with the label
read a moment later. The last row is the same race on current main
(`50b71b5`, load average 45 to 55): it passed with 1.5 s to spare.

## Fix

`88e2477`: `readFocus` in SidebarTests takes one snapshot of the app per look and
answers both questions from it: the focused cell and the `sidebar.` button
inside it, else the first focused element with an identifier, and the
label for the message. A look then costs one snapshot, with no retry when
nothing has focus, and what it reports is one moment's tree. The timeout
and what the tests expect are unchanged.

The other classes' `expectFocus` had a smaller race of the same kind; see
[The class](#the-class) below.

## Runs

`mise run ui:only -- --sim <udid> --release SidebarTests`, Release as in the
milestone check, on one pool Apple TV simulator (tvOS 27.2), 2026-11-15:

| Build | Load average | Result |
| --- | ---: | --- |
| main `50b71b5`, before the fix | 45 to 55 | 13/13, with the near miss in the table above |
| the fix | 28 to 48 | 13/13, no lookup retried, one look about 0.2 s |
| the fix, again | 29 to 43 | 13/13, no lookup retried |

The failure was not seen again on main, so the runs show the fix does no
harm and that the retrying lookup is gone; that it removes the failure
rests on the timings above. Not checked: the Debug UI tests, the TV.

## The class

Seven classes and ToolbarPath each had their own copy of `expectFocus` and
of the arrow walks' "where is focus now". Each copy found the focused
element, then read its identifier, label or frame one property at a time.
Every property read resolves the query again, so focus could move in
between, and reading an element that had just lost focus failed the test.

`8e2502c` puts one reader in `BrowserUITests/FocusLook.swift`. A read asks
`exists`, then takes one snapshot of the first match and reads every
attribute from it, so a read where nothing matches answers at once. Every
class's copies use it now; timeouts and expected focus are unchanged.

It reads through queries again, not through one snapshot of the whole app
as `88e2477` did. On 2026-11-15 `app.snapshot()` disagreed with the
queries twice. With focus on a sidebar segment it marked every element of
the web page beside it as focused, so `testPrivateSide` and
`testRightFromALowerRowClosesIt` walked Left from the page. On the paired
phones screen it listed nothing as focused while the query found the row,
so `testRenamePairedPhone` and `testRemoveOnePairedPhone` stopped walking.

Runs of `8e2502c`, Release, one pool simulator, each class once, load
average 16 to 76:

| Class | Result |
| --- | --- |
| SidebarTests | 13/13 |
| TabHistoryTests | 8/8 |
| ProfileTests | 9/9 |
| StorageSurvivalTests | 2/2 |
| PlayerAndSignIn | 5/5 |
| PlaybackHardening | 26/28 |
| LinkModeTests | 19/19 |
| FocusTransitions | 65/65 |

The two PlaybackHardening failures are the page not taking a Select
pressed after launch, and neither involves a focus read.
`testStartedVideoPlaysInThePageByDefault` passed in both reruns.
`testInvisibleCatcherLetsTheClickThrough` ("the click did not reach the
page") failed 1 of 3 runs on main `b740e06` too and passed 3 of 3 on the
branch, so it fails now and then whatever reads focus. It is not filed yet.
