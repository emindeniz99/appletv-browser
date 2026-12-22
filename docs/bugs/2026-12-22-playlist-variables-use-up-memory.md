# A 3 KB playlist can use up the app's memory

Status: fixed (a4e3d501)

Found on 2026-12-22 by the review of everything since `00282b28`
([audit](../audits/2026-12-22-review-since-1203.md), L5), low. Line
numbers are main `70ccaf23`.

## What happens

An HLS playlist may define variables (`EXT-X-DEFINE`) and use them in its
addresses. `PlaylistRewrite` puts the values in. When the values name each
other, each variable doubles the text. A playlist of 2,946 bytes with 20
variables took 280 to 400 MB and 1.5 to 7 seconds on the Mac. Every
further variable doubles both, so a few more end the app.

The page's server chooses the playlist. The viewer has to play the video
in the native player, or open Video Streams, with Check Video Streams on
(the default). The gain is that the app closes.

There is a plain fault in the same lines: the variables come from a
dictionary, so whether a value's own references are filled in changes from
run to run.

## Cause

`Rewriter.substitute`
(`Packages/BrowserCore/Sources/BrowserCore/PlaylistRewrite.swift:294-299`)
replaces one name after another in the text it has already filled in, with
no limit. Nothing bounds the number of variables or the length of a line.

## Measured

[`playlist-variables.swift`](../research/2026-12-22-security-review-checks/playlist-variables.swift)
runs the app's own `PlaylistRewrite`
([`results.log`](../research/2026-12-22-security-review-checks/results.log)).

## Fix

The text is read once, left to right, and a value goes in as it is. That is
what AVFoundation does
([measured](../research/2026-12-22-hls-variable-limits.md)). Limits, in
`PlaylistRewrite`: 1,000 variables, 64 KB for an address with its variables
in, 1 MB for a line, 32 MB for the rewritten playlist. AVFoundation took
100,000 variables and an address of a million characters, so the limits are
the app's own, far above a real stream.

The last limit covers a second way to the same end, found while fixing
this: millions of short addresses under a long playlist address grow the
same way with no variable at all. A playlist past a limit is not read
(`tooLong`), and the player does not fall back to loading it unchecked.

Tests: `PlaylistRewriteTests`, `variablesOnce` (40 variables that double)
and `variableLimits`.
