# C48: diagnostics extras

Area: Other. Row C48 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as the first option
([`2026-12-18-diagnostics-extras.md`](../done/2026-12-18-diagnostics-extras.md)).

## The choice (2026-12-18)

The figures matter at the moment something went wrong: a video that
would not open, or memory running short before tvOS ends the app. The
diagnostics log is what a bug report attaches and what the phone's
Library > Diagnostics reads, and it already keeps a private tab's pages
out and hides one profile's addresses from another's phone.

Options compared:

1. Lines in the log. When the native player is asked for, a `video` line
   gives the app's memory footprint and the tab's newest three captured
   streams; the memory warning line gives the footprint too.
2. A live figure on screen: an App Memory row in Settings > Advanced >
   Diagnostics, or a header on the phone's Diagnostics page. It shows
   the memory now, not when the video failed, and leaves nothing in the
   saved file. It would also add a row and its eleven translations.

Chosen: option 1. A stream is cut further than a page: scheme, host and
path, with each path segment that could be a token written as "…" (a
name over 16 characters, or `=`, `;`, `%` and the like in it) and a
short extension kept. On 2026-12-18 the film site's source B played from
a path with a 43-character token in it, and a film's file name says what
was watched. A private tab's streams are "(private tab)". The line names
three streams so it stays under the log's 400 characters; the memory
comes first, so a cut line keeps it.

`StreamCapture.recent(_:)` lists the newest captured streams, newest
first, for C20's chooser too. The footprint comes from
`ContentBlocker.memoryFootprint()`; `PageTextRecognizer.footprint()` and
`StorageProbe.footprint()` read the same figure and were left as they
were.
