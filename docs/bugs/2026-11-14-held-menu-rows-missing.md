# A new tab's card is missing from All Tabs' screen list past 12 tabs

Status: fixed (be979dd, 731eb75, 554593b, 5ff86fb, b22d676)

Found on 2026-11-14 in full `e2e` runs on `fix/open-bugs-1114` (`6c73c3f`
with the relaunch fix, Debug, `WB-Pool-tv1`, slim). "the phone lists a
card's held-menu actions (Close Tab first) as rows" failed after 9.5 s
in two runs in a row, and with it "pressing a listed Close Tab on the
phone closes that tab on the TV". The second ran at a load average of 13
to 67, so load is not the cause.

The check opens a new tab from the phone, opens All Tabs with agent
presses, and waits 8 s for a `Close Tab` row whose card is the Start Page.
What decides it is the number of tabs, which grew over the day's runs in
this simulator (the scripts leave some behind):

| Run | Tabs | Cards in the list | Result |
| --- | ---: | ---: | --- |
| 3 | 8 | 8 | pass |
| 12 | 14 | 12 | fail |
| 13 | 17 | 12 | fail |

The screen list held 12 cards, all of the test page ("ready"), and not
the new tab's, which is the last. So the list holds the cards on screen,
and All Tabs opened with the active tab's card off screen.

Open: whether All Tabs should open scrolled to the active tab's card (the
app) or the check should not depend on the tab count (the scripts), and
which script leaves tabs behind. All Tabs is being redesigned (design
stage 6), so decide after that lands. The check now prints the tab count
and each row's card (`Close Tab/<card title>`).

## Cause

Two causes in the app and one in the scripts, all three found on
2026-11-15 in the tvOS 27.2 simulator (`WB-Pool-tv4`, Debug).

- **The grid was lazy.** All Tabs' cards were a `LazyVGrid`, which makes only
  the cards near the screen. With 20 tabs it made 12 (three rows of four), so
  the current tab's card, the last, did not exist when the screen opened.
  `defaultFocus` and the `onAppear` focus had nothing to land on: focus opened
  on the first card and the grid stayed at the top. Agent access showed it
  directly: 12 `tabs.card` elements, focus on the first.
- **The screen list dropped what is off screen.** `AgentInspector` kept only
  elements whose frame meets the screen, so even with every card made, the
  cards scrolled out of the grid were not listed, and the phone has no arrows
  to scroll with.
- **The scripts left tabs.** Every e2e.mts run left its test page open: it
  closed it, then relaunched the app for agent access within the two seconds
  before the store writes the session, and the tab came back. That is why the
  grid held only test pages ("ready"). The held-menu check also left its new
  tab whenever it failed, which past 12 tabs was every run, and e2e-secure
  never closed the tab it opened for The Tab on Screen (`?base`).

## Fix

- **The app** (`be979dd`, then `b22d676`): All Tabs scrolls its lazy grid to
  the current tab's card, then focuses it, so focus opens on that card, on
  screen, on both sides. The scroll view is masked at its top, so cards
  scrolled up no longer cover the header. `be979dd` laid out every card instead; measured at 100 tabs it cost
  up to 0.3 s more and 43 to 57 MB of footprint against 18 to 21 MB, and asked
  for every card's icon at once, so the grid stayed lazy
  ([`engine.md`](../engine.md#all-tabs) has the numbers).
- **The phone's list** (`731eb75`): what is on screen and what is scrolled out
  of a scroll view on screen, in reading order with that content
  (`Element.isReachable`, `RemoteScreen.readingOrder`). With the lazy grid that
  is the cards around the current one, so the new tab's card and its Close Tab
  are always listed; a card far from it is not made, so the phone reaches it
  through its Tabs list. Listing every card would need every card made, which
  is the cost above.
- **The scripts** (`554593b`, `5ff86fb`): e2e.mts and e2e-secure.mts note the
  default profile's tabs when they start and close any other at exit
  (`--keep-tabs`, `scripts/remote/e2e-tabs.mts`); e2e.mts waits for the session
  write before its relaunch; e2e-secure closes `?base`. The held-menu check opens
  tabs up to 20 itself, checks that the phone lists every card and the current
  card's Close Tab, and closes them.

Tests: `AllTabsTests` (20 tabs, the normal and the private side: focus on the
current, last, card, on screen; both fail on the grid before the fix and pass
now), `RemoteScreenTests`
(every card of a 20-card grid in order, scrolled-out items stay with their
shelf, off-screen controls outside a scroll view stay out), `e2e-tabs.test.mts`,
and e2e's held-menu check with 20 tabs (the new tab's Close Tab listed). Not checked on the Apple TV.
