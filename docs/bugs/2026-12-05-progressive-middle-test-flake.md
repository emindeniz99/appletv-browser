# The progressive film test often misses its seek to the middle

Status: fixed (9fb7b6bd)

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

## The cause: the test, not the player

The test assumed that AVFoundation asks for the 90 s mark itself. It does
not. The film is 4.25 MB: `moov` at the start (196 KB, faststart), then
about 23.6 KB a second, so the keyframes before 90 s sit at 2.07 MB (83.3 s)
and 2.26 MB (91.7 s). The test's "past 1 MB" was never the 90 s mark.

AVFoundation opens the file, reads `moov`, then asks for one open-ended
range somewhere between the start and the seek point and reads on from
there. Where that range starts changes from run to run, and it does the
same without the loader. Measured on 2026-12-05 in a pool simulator (tvOS
27.2, local test server, `-WBMediaAddressLog YES`), the Range of the last
request in the first 15 s, and the time handed back to the page after
about 19 s in the player:

| Run | Check Video Streams | Last range | Handed back |
| --- | --- | --- | --- |
| 1 | on | `bytes=1562228-` | 110.5 s |
| 2 | on | `bytes=1086936-` | 111.0 s |
| 3 | on | `bytes=1193900-` | 110.8 s |
| 4 | on | `bytes=245292-` | 110.8 s |
| 5 | off | `bytes=737034-4254322` | 110.3 s |
| 6 | on | `bytes=1372896-` | 110.7 s |
| 7 | off | `bytes=1179440-4254322` | 110.5 s |

Every run played from the page's 90 s: about 19 s in the player handed back
about 110 s. A range below 1 MB (the 408352 of the failing run above, the
245292 here) only means AVFoundation started reading earlier. The local
server sends the rest of the file at once, so nothing more is requested.
Why AVFoundation starts earlier in some runs was not measured; it does so
with the setting off as well.

So the player is right, through the loader and without it. The loader
answers each range AVFoundation asks for, as AVFoundation's own loading
does.

## The fix (9fb7b6bd)

`testProgressiveVideoStartsInItsMiddle` now checks what matters:

- a range request past the loader's first kilobyte, which proves the loader
  serves byte ranges;
- a hand-back past 92 s, which proves playback started in the middle.
  Played from the start, it would hand back a few seconds.

It no longer checks where AVFoundation's range starts.

Verified: 10 of 10 runs passed in one pool simulator, one run at a time
(2026-12-05, about 20.5 s each, the first after a fresh build).
