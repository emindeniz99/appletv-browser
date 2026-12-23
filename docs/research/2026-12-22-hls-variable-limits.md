# How many playlist variables, and how long an address, AVFoundation takes (2026-12-22)

For the limits in `PlaylistRewrite`
([bug](../bugs/2026-12-22-playlist-variables-use-up-memory.md)). The
browser fills in a playlist's `EXT-X-DEFINE` variables itself, so its
limits must not refuse a stream AVFoundation would play.

[`run.sh`](2026-12-22-hls-variable-limits/run.sh) starts a server on the
loopback interface that writes master playlists, plays each with `AVPlayer`
on the Mac (macOS 27.2), and prints the variant's address the player asked
for ([`results.log`](2026-12-22-hls-variable-limits/results.log)).

| Playlist | What AVFoundation asked for |
| --- | --- |
| 100, 1,000, 10,000 and 100,000 variables, the address naming the last | the right address each time |
| One variable used 100, 1,000 and 10,000 times in an address | all filled in |
| A value of 1,000 to 1,000,000 characters | an address of that length |
| An address of 1,000 to 1,000,000 characters with no variable | the same |
| `b` is `b{$a}b`, `a` defined before or after it | `v-b{$a}b.m3u8`: the value goes in as it is |

So AVFoundation sets no limit that a stream could meet, and it fills
variables in once, without looking inside a value again. The growth the bug
describes was the browser's own.

The browser's limits, far above any stream seen and far below what fills
the memory:

- 1,000 variables;
- 64 KB for an address with its variables in;
- 1 MB for a line;
- 32 MB for the rewritten playlist. Without variables too, millions of
  one-letter addresses under a long playlist address grow the same way. A
  day of two-second segments with addresses of 300 characters is 13 MB.

The error the log shows for each (`-12938`) is the server's 404 for the
variant. Not measured: the Apple TV, and media playlists.
