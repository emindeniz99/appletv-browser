# A blocked page says so (C25)

Candidate C25 of the
[comparison](../../research/2026-11-08-comparison.md#candidates). Done on
`feat/blocked-page-says-so`. How it works:
[`engine.md`](../../engine.md#a-blocked-page).

- **Before:** a block list or My Filters that stopped a page's main
  document made WebKit fail the load with its error 104, "The URL was
  blocked by a content blocker". The app showed its general error screen:
  "Can't Open the Page", the address, Reload and Edit Address. Reload was
  blocked again, and nothing said why.
- **Now:** the same screen says "This Website Was Blocked", names what
  blocked it in one sentence, and offers Go Back (focus starts there),
  Allow This Website and Edit Address. Reload is gone from this screen.
- **Which list:** WebKit's rule-list report, the one the blocked counter
  reads, names the compiled group for the main document too, before the
  failure. A group of one blocking list names that list ("Blocked by the
  list uBlock filters – Badware risks."); a group of several names them
  all ("one of the Privacy lists: …"). uBlock Unbreak holds only
  exceptions and is never named. This costs nothing: the identifier comes
  with the report. The exact list inside a group of several is not named:
  the TV keeps each group as one JSON, and converting each list alone
  would take seconds and memory at every blocked page.
- **My Filters** names the owner's own line: each network rule is converted
  alone and its JSON read as WebKit reads it for a main document. A few
  milliseconds a rule, only when My Filters blocked the page.
- **Allow This Website** turns blocking off for the blocked address's site
  with the existing switch, Block Ads on This Site, then loads it. A
  private tab's choice stays in `PrivateSession`, so nothing new is
  stored. The toast uses that switch's words.
- **The page menu** offers the same Allow above Zoom, as it offers a
  stopped redirect (C55), with "ads.example was blocked" under it.
- **No badge** in the address area: DESIGN.md's toolbar has fixed places
  and no room for one, and the page menu already shows the blocked count.
- A page only an extension's network rules blocked names the extension and
  is not offered Allow: those rules follow the extension's switch.

Tests: `BlockedPageTests` (9), `BlockReportsTests` (2),
`ContentRuleMatchTests` (5), `MyFiltersTests.blockingRuleIsNamed`, and the
blocked page's row in `PageOffersTests.order`. UI tests in Guest with a
My Filters rule passed as a launch argument, on the test server's new
`/blocked-page`: `PlaybackHardening.testBlockedPageNamesTheRuleAndAllowOpensIt`,
`testPageMenuOffersAllowOnTheBlockedPage` and
`testGoBackLeavesTheBlockedPage`. By hand in the simulator: a list added
by address (`/filters/blocked-page.txt`) and a well-known ad host with the
default lists.

Not checked: the Apple TV, a normal (not private) tab in the simulator
(the UI tests run in Guest so they leave nothing behind; the normal tab's
path differs only in where the switch is written, which `BlockedPageTests`
covers), and VoiceOver on the new screen.

Commits: `1502179b` (the rules and their tests), `6a6ba4b9` (the screen,
the page menu row and the strings), `f58b3ad3` (the test pages and the UI
tests), and the docs commit after them.
