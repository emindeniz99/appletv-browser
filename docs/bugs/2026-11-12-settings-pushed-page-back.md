# Back in a pushed Settings page closes all of Settings

Status: fixed (5d8670e)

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

Fixed on 2026-11-14 (design stage 2), with the class. The cause was the
one suspected: the exit command around the whole `NavigationStack` took
Back on every page before the stack could pop. Settings is now a list of
pages (`SettingsPage`), and only the first page has an exit command,
which closes Settings. No pushed page has one, so Back pops one page
from every page, and from anything they push, without each page having
to remember it; a page added later cannot miss it. Each page draws the
panel's header itself (`panelPage`), with the system's navigation bar
hidden, which keeps the pop. A pushed page that needs to push something
of its own (Restore's PIN pad) does it through the navigation too.

`FocusTransitions/testSettingsBackGoesBackOnePage` opens every page of
Settings, and in General, Search, Profiles and Advanced every row that
pushes a page (Ad Blocking, Website Settings, Userscripts, Extensions,
Search Engines, Edit Profile, My Filters), presses Back and expects focus
on the row it came from; Back on the first page closes Settings. In the
tvOS 27.2 simulator, Back from General > Ad Blocking went to General,
then to Settings' first page, then closed Settings.
