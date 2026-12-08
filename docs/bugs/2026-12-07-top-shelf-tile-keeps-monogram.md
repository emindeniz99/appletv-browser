# A favourite's Top Shelf tile keeps its monogram after its icon arrives

Status: fixed (ad42c335)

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

Read, then confirmed in the code: `picture` checked for the file before it
looked up the icon, so a tile that had a file was never drawn again.
Not reproduced in the simulator.

## The fix (ad42c335)

`ShelfPictureName` in BrowserCore names a picture. A tile drawn from its
site carries the icon it shows: the large icon's file and colour, the
SHA-256 of the site icon's PNG, or a monogram mark. The publisher looks up
the icon on every publish, before it checks for the file, so a monogram
tile gets a new name and is drawn again once an icon comes. `Observed`
holds each favourite's large icon, so a manifest icon that arrives
publishes the shelf. The 16:9 and carousel tiles drawn from a site follow
the same rule. Each publish deletes the files it no longer names
(`removeUnused`), so old tiles do not pile up.

`ShelfPictureNameTests` checks that the name changes when an icon arrives,
when a large icon replaces it and when its file or colour changes, and
that the same tile keeps its name. Not checked in the simulator or on the
TV: the tests cover the name, not tvOS reading the new picture.
