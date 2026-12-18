# C9: hints for remote gestures

Area: Input. Row C9 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 ([`2026-12-18-leave-this-site.md`](../done/2026-12-18-leave-this-site.md)).

The one-time hints exist since the design stages of 2026-11-14
and 2026-11-15 (`TeachingHints.swift`): "Hold Select to close a tab",
"Press and hold a bookmark for more options" and "Press Play/Pause for the
toolbar" ([`2026-11-14-design-stage-4.md`](../done/2026-11-14-design-stage-4.md),
[`2026-11-15-design-stage-6d-remove-the-menu.md`](../done/2026-11-15-design-stage-6d-remove-the-menu.md)).
The "back out of this site" step past a single-page site's pushed history
is Leave This Site in Tab History, below.

## Approaches compared

The need: a single-page site (a video site, a feed) pushes an entry for
every view with `history.pushState`, so Back walks those views one by one
before it leaves the site.

| | A: Leave This Site in Tab History | B: a Back that skips the site's pushed entries | C: a fixed Back count per site (Firefox for Fire TV's YouTube handler) |
| --- | --- | --- | --- |
| Back stays as it is | yes | no: Back stops meaning "the page before" | no, and only for the sites listed |
| Works on any site | yes: by registrable domain | yes | no |
| Reached by | Select held on the toolbar's Back (Tab History), the phone's held Back | Back | Back |
| Risk | low: one more button, shown only where it saves two Backs or more | a site's own Back inside its views is lost | a list to keep |

Chosen: **A**. "Leave This Site" sits beside Tab History's search field
and goes to the first page of another site up the current page's line of
parents (`NavigationTree.siteExit`). It shows only when leaving takes two
Backs or more and the tab had a page before the site. A one-time hint
teaches it on the first Back that still has three or more to go:
"To leave this site at once, hold Select on Back in the toolbar, then
Leave This Site" (`LeaveSiteHint`), not in Guest or a locked profile, as
the other hints.
