# A favourite's Top Shelf tile keeps its monogram after its icon arrives

Status: open

Found in the audit of what came from Webby
([`2026-12-07-webby-audit-ui.md`](../research/2026-12-07-webby-audit-ui.md), M5).
Webby's own guide listed it under its known issues.

## What happens

When a favourite's icon could not be fetched the first time its Top Shelf
tile was drawn, or its large icon from the site's manifest arrived after
that, the tile keeps the monogram or the small icon. The start page shows
the large icon meanwhile. The tile changes only when the site leaves the
shelf, the profile changes, or the drawing version goes up.

## The cause

`TopShelfPublisher.picture` names a square tile from `drawingVersion` and
the host alone and draws only when no file has that name. `Observed`
carries each favourite's title and address but not its icon, so a new
large icon does not even publish the shelf again.

## Evidence

Read only. Not reproduced in the simulator.

## Fix

Put what the tile shows into its name (the large icon's file, or a mark
for the monogram), add the icon to `Observed`, and let a tile drawn
without an icon try again on the next publish.
