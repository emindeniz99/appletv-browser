# A new tab's card is missing from All Tabs' screen list past 12 tabs

Status: open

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
