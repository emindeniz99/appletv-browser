# Back in a pushed Settings page closes all of Settings

Status: open

Found by the UI audit for the design pass (2026-11-12, main at `9005b28`,
tvOS 27.2 simulator): in a Settings page opened with a `NavigationLink`
(Search Engines, Ad Blocking, Userscripts, Edit Profile), Back closes
Settings and shows what was under it. It should go back one page, to the
row that opened it. The audit pressed Back in those four; Extensions and
Website Settings are pushed the same way and were not pressed.

What we know:

- `SettingsView` puts `.onExitCommand(perform: dismiss)` around its
  `NavigationStack` (`Browser/UI/SettingsView.swift`, the `body`). The
  pushed pages set no exit command of their own.
- A choice row's list had the same fault in This Site and was fixed by
  giving the list its own exit command that goes back
  (docs/bugs/2026-11-08-choice-list-menu-closes-panel.md, `ChoiceList`).
  The `NavigationLink` pages did not get it.

The cause is likely the outer exit command taking Back before the
navigation stack pops; nobody has proved it, and the earlier bug could
not say why Settings and This Site differed.

To fix, test first: a focus UI test that opens Settings > Search Engines,
presses Back and expects Settings with focus on the Search Engines row,
and the same for each pushed page. Then fix the class, not the four
pages: one place decides what Back does in a panel (pop when the stack has
a pushed page, close otherwise), so a page added later cannot miss it.
The design pass plans this in its stage 2
([`design/2026-11-12-safari-for-tvos.md`](../design/2026-11-12-safari-for-tvos.md#stage-2-one-panel-style-and-the-settings-back-fix)).
