# A 3 KB playlist can use up the app's memory

Status: open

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

## Suggested fix (small)

Go through the text once, left to right, and put each value in as it is,
without looking inside it again. Refuse an address longer than, say, 64 KB
after that, and a playlist that defines more than a few hundred variables.
