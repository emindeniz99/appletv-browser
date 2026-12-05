# The progressive film test often misses its seek to the middle

Status: open

`PlaybackHardening.testProgressiveVideoStartsInItsMiddle` (test page 1p,
`/playlist-schemes?kind=mp4`) fails most runs in the tvOS 27.2 simulator:
"the native player's requests did not arrive". It waits 15 s after Play
Video for a range request that starts past 1 MB, the film's 90 s mark.

Measured on 2026-12-05 in one pool simulator, one run at a time:

| Build | Passed |
| --- | --- |
| `d9086e3b` (before `PlaybackLoader.prepare`) | 1 of 5 |
| `20e67636` (with it) | 2 of 5 |

So it is not the stream loader fix
([`2026-12-05-playlist-named-as-a-file.md`](2026-12-05-playlist-named-as-a-file.md)).
In a failing run the server saw, for `/schemes/film.mp4`: the redirect
probe's `bytes=0-0`, the loader's `bytes=0-1023`, a request from the start
with no Range (the loader streaming AVFoundation's request from offset 0
to the end), and `bytes=408352-`, about 17 s into the 180 s film. No
request reached the 90 s mark within the 15 s.

Not investigated: whether AVFoundation seeks to the start time later than
15 s, seeks elsewhere, or plays from the start; and whether the test only
needs a longer wait or the player a fix. The first step is the item's
current time and the loader's requests with `-WBMediaAddressLog YES`
over a longer window.
