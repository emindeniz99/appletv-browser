# A DASH manifest uses up the app's memory through its initialization address

Status: fixed (7d9a6d3f)

Found by the review of 2026-12-23 (its L1), measured there. In 0.9.0. The
[first fix](2026-12-23-dash-manifest-uses-up-memory.md) of this kind bounded
each attribute and not what two of them make together.

A `SegmentTemplate`'s `initialization` can name `$RepresentationID$` 450
times in 8 KB, and an id can have 8 KB. Filled in, that is an address of
3.6 MB, and each of up to 400 representations kept its own. The memory of the
package tests' process on the Mac after reading such a manifest, with the
limit taken out of the fixed code and with it:

| Representations | Manifest | Without | With the limit |
| --- | --- | --- | --- |
| 25 | 0.2 MB | 120 MB | 26 MB, refused |
| 100 | 0.8 MB | 385 MB | 46 MB, refused |
| 400 | 3.2 MB | 1,436 MB | 85 MB, refused |

One process read them one after the other, so each line holds some of the
ones before. Four other shapes with 400 representations added 15 MB at most:
an id of 8 KB named once, 400 `$Time$` in one template, 4,000 escaped dollar
signs, and base addresses of 8 KB on every level.

As before, the viewer has to play the page's video in the native player or
open Video Streams, and what the page gains is that the app closes.

## Cause

The 8 KB limit on an address was in the writer of a track's playlist
(`DashMediaPlaylist`), which runs when the player asks for the track. The
initialization address is filled in earlier, as the manifest is read.

## Fix

`DashTemplate` is the only way to fill in an address, for segments and
initialization sections alike, and it now counts the bytes before it writes
any: over 8,192, with each number at its longest, the template is refused.
A representation whose template is refused is left out, and the film with it
when no other is left.

It also joins the pieces of text between two numbers. A template of 4,000
escaped dollar signs was kept as 8,000 pieces for each representation.

## Tests

`DashHostileTests`, `templates` (the id named again and again, in either
template) and `templateBounds`.
