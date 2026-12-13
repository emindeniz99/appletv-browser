# A film site's stream stopped in the native player when one of its segment hosts refused

Status: fixed (2cdeb47e)

On 2026-12-13 the owner watched a film on the TV (v0.5.1) from a film
site's embedded player, a frame on `player.example`. WebKit played it in
the page. The native player failed twice:

- At open, 1 s in: `Native player failed: NSURLErrorDomain -1100 The
  requested URL was not found on this server.`, and Can't Play This Video
  named `player.example`.
- After a reload it played, and failed 5 s later when the owner skipped
  forward: `NSURLErrorDomain -1008 resource unavailable`.

## Cause

The player frame's master (`nm.php?v=<token>`) lists media playlists
(`nl.php?v=<token>`) that spread their segments, TS files named `.jpg`,
over nine hosts (`m1.cdn.example` … `m9.cdn.example`) holding the same
files under the same path. Custom tags (`#NP-HOSTS:`, `#NP-FB:`) list the
hosts for the site's own player, which fetches a refused segment from
another one. On the day, one host answered every request with 429 and a
Cloudflare "error code: 1015" body (rate limited, `Retry-After: 115`); the
other eight answered 200. A segment there answers 404 to a request without
a Referer. AVFoundation fetches segments itself (the loader can only
redirect them), has no fallback host, and ends playback at the first
refused segment. It reports a 429 as `-1008` and a 404 as `-1100`,
wrapping `CoreMediaErrorDomain -16845` "HTTP 429: (unhandled)". A skip
forward lands on new segments, about one in nine on the refusing host.

The `-1008` is proven (simulator, below). The `-1100` at open is the
same failure with a 404 by every sign: the test server's refusing host
answering 404 gives the exact alert the TV showed, with the video's host
under it. Which host answered 404 on the TV is not known; the TV's log
had rotated before it could be read in full, and v0.5.1 logged no status.
It is not an expired token: in the simulator the first master address
still answered 200 five minutes after the page got it. It is not the
Referer: the hosts answer the full frame address and its origin the same.
Play Without Checking does not help, since AVFoundation's own loading has
no fallback host either.

## Evidence

- Simulator (tvOS 27.2, a Debug build of v0.5.1 with
  `-WBMediaAddressLog YES`): the site's film played through the loader;
  a seek to 3000 s (`scripts/sim/media-command.py … seek 3000`) failed with
  `-1008`, underlying `CoreMediaErrorDomain -16845 HTTP 429`, the error
  log naming segments on the refusing host.
- curl from the Mac, one segment path on each of the nine hosts with the
  player's Referer: eight 200, one 429 with `error code: 1015`. Without a
  Referer: 404.
- `/mirrors` on the test server (segments alternating between its two
  names, the other name refusing): v0.5.1 failed with `-1008` at 8 s for
  `?bad=429` and with `-1100` "The requested URL was not found on this
  server." for `?bad=404`, Play Without Checking offered in both.

## Fix

The loader learns the hosts each media playlist puts its segments on
(`SegmentMirrors`), checks each such host once with a one-byte request
before it redirects AVFoundation there, and sends a segment on a host that
failed to the same path on another host the playlist named. A host that
fails later makes the player play on from where it stopped, through the
same loader, with that host left out. Can't Play This Video says what the
server answered ("The server answered 429: too many requests.") over the
host that answered. `docs/engine.md`, "Segments on several hosts", has the
details and the tests.

In the simulator, on the real site with the fix: the loader logged that
one of the nine hosts answered 429, and after a seek to 3000 s
AVFoundation fetched about a hundred segments from seven of the other
hosts with no alert.

Not verified: the fix on the TV; whether the `-1100` at open came from a
segment host.
