# The first Select after a held menu closes does nothing

Status: closed

Found while building the sidebar (design stage 6b, 2026-11-14, tvOS 27.2
simulator, presses sent with `axe`: held Select is `axe key 40 --duration
1.2`, Select is `axe key 40`). After a held Select's menu (`contextMenu`)
closes, the next Select is lost; the one after it works.

Seen in two places:

- **The sidebar** (`SidebarView`, branch `feat/design-stage6b`). Hold Select
  on a tab row, choose Move: the row lifts. The first Select, which should
  drop it, does nothing; the second drops it. The same with no carry in
  between, and after the menu was closed with Back instead of an item: the
  first Select on the row did not open its tab, the second did.
- **All Tabs on main** (`TabSwitcherView`, the card's held menu). Hold
  Select on a card, close the menu with Back, press Select: nothing; the
  card does not open.

What we know:

- The press is lost whether the menu ended with an item or with Back, and
  whether focus moved afterwards or not.
- Presses inside the open menu work: the first Select there chooses the
  item.
- It does not depend on how the row is drawn. The sidebar's rows were drawn
  by the app at first; made the system's own list rows (the design check of
  2026-11-14), they lose the press the same way: Move, then Select, did not
  drop the row, the second Select did; Back out of a held menu, then Select,
  did not open the tab.
- The cause is not known. It may be the simulator's keyboard path (`axe`
  sends a key, not a Siri Remote press) rather than the app or tvOS.

Next: check on the Apple TV with the Siri Remote, in All Tabs and in the
sidebar. If the remote loses the press too, write a test that reproduces
it before any fix; if it does not, close this as a simulator effect and
say so here.

Possibly seen again on 2026-11-15, in one `e2e:quick` run on
`feat/phone-edit-address`: New Tab's held item New Private Tab opened no
private tab, so the three private-tab checks after it failed too. The
full `e2e` passed those checks afterwards. Not confirmed as this bug.

Checked again on 2026-11-16 (`fix/held-select-round`, main at
`7a3bf0d5`, tvOS 27.2 simulator `WB-Pool-tv2`):

- **With Siri Remote presses it does not happen.** UI tests press through
  `XCUIRemote`, the simulator's remote rather than its keyboard: hold
  Select, Back, wait until the menu is gone and focus is back, wait 1 s,
  Select. The first Select acted every time, on a fresh install each run:
  `HeldMenuTests.testSelectAfterACardMenuOpensTheTab` (All Tabs opened the
  tab), `testSelectAfterASidebarRowMenuOpensTheTab` (the sidebar closed
  on the tab) and `SmartFocusTests.testSelectAfterTheLinkMenuClosesFollowsTheLink`
  (the link menu's Back, then Select followed the link). These stay as
  guards. (`XCUIRemote`'s long press does open the held menus; their rows
  are `_UIContextMenuCell`s, which `app.buttons` does not find.)
- **With `axe` key presses it does, but not always.** All Tabs' card:
  hold (`axe key 40 --duration 1.2`), Back (`axe key 41 --duration
  0.15`), 2 s, Select (`axe key 40`) lost the Select in 9 of 9 tries
  within about a minute of a fresh launch, with or without
  `-WBLogPresses YES`, and in none of 12 tries, 1 to 3 s after Back, in a
  launch that had run longer (the sidebar's row and its Move once each,
  All Tabs ten times). The press reached the window each time (`Press select
  began (window)`). A second Select then worked.
- **Any screen loses a Select pressed while it closes.** Within about
  0.6 s of Back, a Select was lost after the link menu (a
  `UIAlertController`) as well as after All Tabs' held menu. That is the
  close animation, not this bug; the UI tests wait it out.

So the loss is seen only on the simulator's keyboard path, as suspected
above, and the app has no state that holds a press: Select is not one of
the presses `BrowserViewController` consumes, and the held menus are
SwiftUI's own `contextMenu`. No fix was made.

Next: the TV check above, with the Siri Remote, in All Tabs, the sidebar
and the link menu (now in `device-checklist.md`, item 22f). If the remote
keeps the press, close this as a simulator effect.


New evidence from the focus audit (2026-11-16, main `50b06fed`, tvOS 27.2
simulator, `axe` presses): one loss in about six tries. The toolbar's All
Tabs held menu, Close This Tab, then Play/Pause, four Rights, and Select
on All Tabs did nothing, about 10 s and five presses after the menu
closed. So the loss is not only a timing window right after a held menu
closes: presses in between worked, and a later Select was lost.

A cause found the same day may be part of it: on the first launch after
an install the block-list refresh kept the main thread busy for a few
hundred milliseconds at a time, and a held Select then acted as a click
([`2026-11-16-first-launch-hold-acts-as-click.md`](2026-11-16-first-launch-hold-acts-as-click.md),
fixed). Every `axe` loss above came within about a minute of a fresh
launch, when that refresh runs; whether the audit's loss did is not
known. A busy main thread explains a press handled late, not a press
lost, so this stays open.

Next, besides the TV check: repeat the `axe` tries above within a minute
of a fresh install on a build with that fix. If no Select is lost, close
this with it.

**On the Apple TV it does not happen (2026-12-22, tvOS 27.2.1, build
`b6d8875b`, device checklist 22f).** Hold Select for 1 s, Back, wait, Select,
sent with `atv.py`, starting within a minute of a fresh launch in Guest. The
log shows each press arriving from GameController and from the window, as the
Siri Remote's do. The first Select acted in 18 of 18 tries:

- All Tabs: 8 of 8 opened the card's tab, four of them 1 s after Back.
- The sidebar: 3 of 3 opened the row's tab 1 s after Back. After Move, the
  first Select dropped the row in 2 of 2, once at once and once after a Down.
- The link menu: 4 of 4 followed the link 1 s after Back, and Open in New
  Private Tab opened on its first Select (1 of 1).

So this is an effect of the simulator's keyboard path (`axe`), as suspected,
not of the app or tvOS. Closed; the three UI tests above stay as guards.
