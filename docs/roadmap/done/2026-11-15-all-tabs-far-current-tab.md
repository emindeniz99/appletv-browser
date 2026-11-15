# All Tabs opens on a far current tab; the phone lists every card

Fixes [the held-menu bug](../../bugs/2026-11-14-held-menu-rows-missing.md),
on 2026-11-15, branch `fix/all-tabs-far-current`. Described in
[`engine.md`](../../engine.md) (All Tabs), [`remote.md`](../../remote.md)
(The screen list) and [`testing.md`](../../testing.md) (the tabs a run
leaves open).

- **Focus opens on the current tab's card however many tabs there are,** on
  the normal and the private side: the lazy grid scrolls to it first, then
  focuses it. A grid that laid out every card was built first and dropped
  after measuring 20, 50 and 100 tabs: at 100 it cost up to 0.3 s more and
  43 to 57 MB of footprint against 18 to 21 MB
  ([`engine.md`](../../engine.md#all-tabs)).
- **Cards scrolled up no longer cover the header.** The grid's scroll view is
  masked at its top; the focused card's lift still draws past the sides.
- **The phone lists the cards the grid has made,** with their held-menu rows,
  those scrolled just out of view too: the screen list now keeps what is
  scrolled out of a scroll view on screen, in reading order with that content.
  The current tab's card is always among them.
- **The e2e scripts close the tabs they open.** e2e.mts lost its test page's
  close to a relaunch in every run; the held-menu check left its tab when it
  failed; e2e-secure never closed `?base`. The exit handlers now close any
  tab that was not there at the start.
- **`-WBTestTabs <n>`** opens tabs at launch for UI tests of long lists;
  `-WBTestTabPages icons|pictures` gives them pages and pictures for measuring.

For the sidebar's sibling bug (focus on the switch when the current tab is
far down the list, filed on `feat/design-stage7b`): the cause is the same kind,
a lazy container with no view yet for the current row, and so is the fix: a
`ScrollViewReader` `scrollTo` on appear, then focus on the next turn of the
main loop. The screen list change lists the sidebar's made rows the same way.

Tests: `AllTabsTests` (two, red before the fix, green now),
`RemoteScreenTests` (three new), `e2e-tabs.test.mts`, and the e2e held-menu
check with 20 tabs. `mise run e2e:quick` passed twice in a row (62/62 and
61/61) on the lazy grid, twice from a simulator with only a start page and
twice from one with a page. Before the agent-access section opened a page of
its own, a start page alone failed "key playpause raises the toolbar" and
"again opens the sidebar" in four runs
([bug](../../bugs/2026-11-15-e2e-fails-under-heavy-load.md), row 2). The full `e2e` passed 101/101 on the eager grid after its stale
Sidebar check was fixed (`28004d0`). The full `e2e-secure` failed three add-ons checks
([bug](../../bugs/2026-11-15-e2e-addons-hide-element-toolbar-stays.md));
the same screen state shows on the base build.

Not checked: the Apple TV, where the times and memory would be larger; Light.

Commits: `be979dd`, `731eb75`, `554593b`, `5ff86fb`, `28004d0`, `b22d676`
and the docs commit that adds this file.
