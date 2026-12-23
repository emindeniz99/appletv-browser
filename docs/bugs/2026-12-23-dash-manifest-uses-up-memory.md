# A small DASH manifest can use up the app's memory

Status: fixed (a81eeef3)

Found on 2026-12-23 while checking the new DASH code against the class of
[`2026-12-22-playlist-variables-use-up-memory.md`](2026-12-22-playlist-variables-use-up-memory.md),
before DASH films were in any release.

## What happened

What an adaptation set declares holds for each of its representations, and
the converter wrote it out for each, up to 400 times. The manifest is a
page's own file, at most 8 MB. Measured on the Mac with the app's own
sources:

| Manifest | Peak memory before | After |
| --- | --- | --- |
| 1.4 MB: one list of 60,000 segments, 400 representations | 968 MB | 44 MB |
| 0.6 MB: 30,000 roles on a set, 400 representations | 438 MB | 13 MB, refused |
| 1 MB: an id of 1 MB, named 300 times in a template | 796 MB | 14 MB, refused |

A larger one ends the app. As with the playlist, the viewer has to play the
page's video in the native player or open Video Streams, and the gain is
that the app closes.

## Cause

The limits were on what the manifest holds (bytes, elements, timeline
entries, segments of one track), not on what it becomes. The timeline was
right: its entries are one array that every track shares.

## Fix

- An attribute longer than 8 KB refuses the manifest, as an element's text
  did already. That covers the id, the template, the codecs and the label.
- An element may have 2,000 children, a `SegmentList` aside.
- The segments of all lists together are at most 200,000
  (`DashManifest.maxListed`). A representation past that is left out.
- A track keeps at most 16 roles, each at most 64 characters.

Test: `DashHostileTests`, `inherited` (its three bounds failed before the
fix) and `limits`.
