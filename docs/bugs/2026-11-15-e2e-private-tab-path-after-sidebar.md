# The phone e2e's private-tab checks fail since the sidebar merge

Status: fixed (4bdf029)

Since the sidebar branch merged (`48b9c2c`), the quick tier of
`scripts/remote/e2e.mts` fails three checks on main in every run: three of
three on 2026-11-15, on two pool simulators, on `5bfa770` and on two gate
runs of a later branch:

- a private tab's title and address are never sent to the phone (state,
  menu, tab grid)
- over a private tab the Page tab has no site name, and its choices are
  dimmed
- the private test tab is closed again

What we know: nothing private leaked. The test opens the old menu
(`openMenu()`), presses `menu.newPrivateTab` and loads `/secret` into the
current tab, but that tab is not private (`site.isPrivate` is false), so the
page's title reaches the phone as any normal page's would. The press stopped
opening a private tab after the Play/Pause cycle became toolbar, sidebar,
page. One e2e-secure run also ended "Menu raises the toolbar" with focus on
a sidebar tab row.

The sidebar branch's own gate passed both quick tiers once before the
merge, so the failure is not caught on every run of a branch.

Next: the branch that removes the old menu moves these paths to the
sidebar's Private side or the toolbar; both quick tiers then pass twice in
a row. Until then, gates on other branches run without `--e2e` and say so.

Fixed on 2026-11-15 by design stage 6d, which removed the old menu: the
test opens its private tab with New Tab's held item New Private Tab and
closes it with All Tabs' held item Close This Tab, pressed as the rows the
phone lists under each control (`pressHeldItem` in `e2e.mts`), and it
checks the toolbar, the sidebar and the tab grid for the private page.
Both quick tiers passed twice in a row on that branch (62/62 and 61/61,
after main's last merge).
The e2e-secure run that ended "Menu raises the toolbar" on a sidebar row
was not seen again in those runs; nothing was changed for it.
