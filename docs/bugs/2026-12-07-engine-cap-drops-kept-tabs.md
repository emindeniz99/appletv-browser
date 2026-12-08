# The four-engine cap drops tabs the idle rule keeps

Status: fixed (1b9d1953, 1504fe74)

Found in the Webby audit
([`research/2026-12-07-webby-audit-core.md`](../research/2026-12-07-webby-audit-core.md),
finding 4). Read from the code, then reproduced in the simulator (below).

## What happens

The idle rule keeps a background tab's page when the native player shows its
video, when you typed into one of its fields, and when its media was playing
as you left it ([engine.md](../engine.md), Idle tabs). The four-engine cap
keeps none of them. Look at four other tabs and the page goes:

- Start Picture in Picture from tab A, then switch through four tabs. A's page
  is gone, so when the player closes the page cannot take the video's time
  back.
- A half-filled form comes back empty.
- A video that was playing when you left the tab starts again from nothing.

## Cause

`TabManager.maxLiveEngines = 4` (`TabManager.swift:29`, from Webby) trims
through `BrowserTab.suspend()` (`BrowserTab.swift:492-497`), which refuses
only a tab still loading and one playing behind. `IdleTabs.keep`
(`IdleTabs.swift:74-85`) adds the native player, typed text and media that
played, but only `freeIdleTabs` asks it.

## Fix

Let `suspendSurplusEngines` skip a tab that `IdleTabs` keeps for the native
player, typed text or media that played, as it skips one playing behind; a
memory warning can still drop them. Test the choice in BrowserCore
(`LiveEngines.trim` with a keep rule).

## Fixed

`LiveEngines.trim` takes a keep rule, `IdleTabs.capKeep`: media left playing
and typed text keep their web view past the four, up to two such tabs (six web
views in all), the oldest going first beyond that. The native player's tab
keeps its web view even past the six. A memory warning still frees them. The
ceiling and its reasons are in [engine.md](../engine.md#idle-tabs).

`IdleTabsTests/testATabLeftPlayingKeepsItsWebViewPastTheFourEngines` leaves a
tab playing, opens four tabs from it and goes back with Back. Before the fix
it failed in the tvOS 27.2 simulator: the playing tab's page loaded a second
time. With the fix it loads once (2026-12-08). `LiveEnginesTests` and
`IdleTabsTests` in BrowserCore cover the rule; the native player and typed
text cases are tested there only, not in the simulator.

`1504fe74` added the ceiling of two kept tabs past the four. `LiveEnginesTests`
checks that seven kept tabs keep six web views and that the native player's
tab survives as the oldest.
