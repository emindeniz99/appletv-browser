# Switch to Tab

Type a few letters of a page that is open in another tab, and a row on the
search screen goes to that tab instead of opening the page a second time. The
owner chose it on 2027-01-01 from the
[plan](../../design/2026-12-23-next-features.md#b1-switch-to-tab), and it
follows that plan's first way: a row of its own under the one Return acts on.

What it does, and for which tabs, is in
[`engine.md`](../../engine.md#the-search-screen).

One thing the plan left open: a completed address stays the first row even
when its page is open in a tab. Down and Select from the keyboard opens that
site today, and it should not start to do something else.

Tests: `SearchRowsTests` (Switch to Tab) and
`SearchScreenTests/testAPageOpenInAnotherTabIsSwitchedTo`. Not seen on an
Apple TV yet.
