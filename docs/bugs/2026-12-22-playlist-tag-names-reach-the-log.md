# A private tab's page can write a name into the diagnostics log

Status: open

Found on 2026-12-22 by the review of everything since `00282b28`
([audit](../audits/2026-12-22-review-since-1203.md), L7), low. Line
numbers are main `70ccaf23`.

## What happens

The log says which tags the loader left out of a playlist: "Native player:
left out of a playlist: EXT-X-DATERANGE". For a tag it does not know that
carries an address, the name is the playlist's own text. A page can send
`#EXT-X-MY-SITE-EXAMPLE:URI="x"` and `EXT-X-MY-SITE-EXAMPLE` goes into the
log on disk, from a private tab as well.

[`privacy.md`](../privacy.md) says a private tab shows in the log only as
"(private tab)". The viewer has to play the page's video in the native
player. Whoever reads the log later, on a paired phone or in a report on
GitHub, sees what the page wrote. A log line is cut at the log's length
limit.

## Cause

`PlaylistRewrite.swift:241` appends the tag's name as the playlist wrote
it, and `Browser/Video/PlaybackLoader.swift:609-612` logs the list. The
refusals beside it do it right: a scheme the app does not know is logged
as "other scheme" (`:270-272`).

This was the only new log line of the review's range found to carry a
page's own words from a private tab.

## Suggested fix (small)

Log a name only when it is one the HLS specification has. Any other is
"other tag".
