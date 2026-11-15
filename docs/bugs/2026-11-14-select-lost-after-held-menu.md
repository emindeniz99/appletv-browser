# The first Select after a held menu closes does nothing

Status: open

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
