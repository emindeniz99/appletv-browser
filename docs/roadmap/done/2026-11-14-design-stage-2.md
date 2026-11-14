# Design stage 2: one panel style, Settings in pages, profiles

The second stage of the redesign ([`DESIGN.md`](../../../DESIGN.md), the plan
in [`2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md)),
built on 2026-11-14 on `feat/design-stage2`. Recently Deleted is described in
[`storage.md`](../../storage.md).

- **One panel style.** `PanelLayout` puts the title in Title 2 at the safe
  area's top leading corner and lists in the 1160 point column; every
  panel's left edge is at 80. A focused row keeps both ends (the list does
  not clip it).
- **Settings in pages:** General, Search, Appearance, Reading, Tabs, Siri
  Remote, Profiles, Phone Remote, Privacy, iCloud, About, and Advanced last
  for the engine's internals. Back in a pushed page goes back one page,
  decided in one place
  ([`2026-11-12-settings-pushed-page-back.md`](../../bugs/2026-11-12-settings-pushed-page-back.md)).
  The phone's Settings follows the pages.
- **The Remote Controls Guide** reads its rows from the code's own mode list
  and Play/Pause hold, so a new mode does not build until the guide says it
  ([`2026-11-12-remote-controls-guide-out-of-date.md`](../../bugs/2026-11-12-remote-controls-guide-out-of-date.md)).
  It fits the safe area in English and Turkish.
- **Deleting a profile** deletes it on every Apple TV that syncs, through a
  marker at its record key with no name in it. The deleting TV keeps its
  data for 30 days under Recently Deleted, with Restore and Delete Now; a
  PIN profile asks for its PIN to come back; a taken name gets a number;
  live and kept profiles never pass the profile limit, the oldest kept one
  going first.
- **Profiles:** the picker is a centred row of circles with a lock badge,
  the PIN pad sits on one grid, a new profile's name field has a
  placeholder. Destructive rows share one style and all ask first.

Bent from `DESIGN.md`: Settings' list headers stay the system's uppercase
grey, as tvOS's own Settings draws them; PIN keys use Title 3; "counts
against storage" is a count of profiles, not bytes; Delete Now was added.
The owner chose afterwards that Settings' list pages follow tvOS's own
Settings layout; stage 5 builds it.

Checks: full `e2e` and `e2e-secure` passed (93/93, 187/187) on the branch
before main was merged into it. After that merge, full `e2e-secure` failed
in four runs under heavy machine load, each time on different checks in
add-ons, block lists and Send to Phone, none of which this stage touched;
the quick tier passed (59/59), and the merge gate's quick tier passed. The
milestone check before the TV install runs the full suites again.

Not checked: deletion everywhere on two real TVs, the TV itself, Light.

Commits: `3fc02a5`, `c3e6000`, `e0bd076`, `e64ed09`, `5d8670e`, `5e0fece`,
`dff3c5f`, `3f7b647`, `783d3ae`, `d32b5ab` and `29873e7` (with the merge of
main `a3fd10d`), merged in `dce3bd8`, and the docs commit that adds this
file.
