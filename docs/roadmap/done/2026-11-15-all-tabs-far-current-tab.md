# All Tabs opens on a far current tab; the phone lists every card

Fixes [the held-menu bug](../../bugs/2026-11-14-held-menu-rows-missing.md),
on 2026-11-15, branch `fix/all-tabs-far-current`. Described in
[`engine.md`](../../engine.md) (All Tabs), [`remote.md`](../../remote.md)
(The screen list) and [`testing.md`](../../testing.md) (the tabs a run
leaves open).

- **Focus opens on the current tab's card however many tabs there are,** on
  the normal and the private side. The grid lays out every card
  (`CardGrid`); the lazy grid made only 12, so past 12 tabs focus opened on
  the first card.
- **Cards scrolled up no longer cover the header.** The grid's scroll view is
  masked at its top; the focused card's lift still draws past the sides.
- **The phone lists every card,** with its held-menu rows, including the
  cards scrolled out of view: the screen list now keeps what is scrolled out
  of a scroll view on screen, in reading order with that scroll view's
  content. Up to 200 rows, about 48 cards.
- **The e2e scripts close the tabs they open.** e2e.mts lost its test page's
  close to a relaunch in every run; the held-menu check left its tab when it
  failed; e2e-secure never closed `?base`. The exit handlers now close any
  tab that was not there at the start.
- **`-WBTestTabs <n>`** opens tabs at launch for UI tests of long lists.

For the sidebar's sibling bug (focus on the switch when the current tab is
far down the list, filed on `feat/design-stage7b`): `CardGrid` is a grid and
does not fit the sidebar's `List`; what carries over is the cause, a lazy
container with no view for the current row, and the screen list change,
which lists the rows of any scroll view once they are laid out.

Tests: `AllTabsTests` (two, red against the lazy grid, green now),
`RemoteScreenTests` (three new), `e2e-tabs.test.mts`, and the e2e held-menu
check with 20 tabs. `mise run e2e:quick` passed twice in a row (62/62 and
61/61), the full `e2e` 101/101 after its stale Sidebar check was fixed
(`28004d0`). The full `e2e-secure` failed three add-ons checks
([bug](../../bugs/2026-11-15-e2e-addons-hide-element-toolbar-stays.md));
the same screen state shows on the base build.

Not checked: the Apple TV; Light; a very long list's cost to open (the
pictures were in memory already, the views were not measured).

Commits: `be979dd`, `731eb75`, `554593b`, `5ff86fb`, `28004d0` and the docs
commit that adds this file.
