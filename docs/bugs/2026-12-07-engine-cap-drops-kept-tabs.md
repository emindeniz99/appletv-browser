# The four-engine cap drops tabs the idle rule keeps

Status: open

Found in the Webby audit
([`research/2026-12-07-webby-audit-core.md`](../research/2026-12-07-webby-audit-core.md),
finding 4). Read from the code; not run.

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
