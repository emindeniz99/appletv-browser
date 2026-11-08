# Why a film site's players failed on the TV

Research, 2026-11-07. The owner reported that a film page on
`www.films.example` (a Turkish film site behind Cloudflare; hosts here are
replaced by reserved example names) plays from neither of its two sources,
"source A" and "source B", on the Apple TV, while both play in Safari on
his iPad. The page checked was a film page.

Everything here was measured in simulator `WebBrowser-Testbed-AB` (Apple
TV 4K, tvOS 27.2), Debug build of `feat/frame-probe`, with the frame probe
(`-WBFrameProbe YES`) and the simulator's Web Inspector
(`scripts/inspect/web-inspector.py`), both in
[`testing.md`](../testing.md#diagnosing-a-site). The Apple TV was not used;
its symptoms are the owner's report. Media addresses carry tokens, so they
are shortened here.

## What the page is

- **Cloudflare** passed in the app without a visible challenge: the store
  got a `cf_clearance` cookie and the page loaded. A plain HTTP client gets
  the 403 "Just a moment..." page, so the site needs a real browser, and
  ours counts as one.
- **The player area is a facade.** The film page shows a poster with a play
  icon (`[aria-label='Play video']`) over a hidden `.video-container` whose
  `<iframe>` has only a `data-src`. The site's `movie.js` handles a click on
  the poster: it runs `checkAds(money_count)` (a skippable video advert
  when `money_count` is above 0; it was 0), then shows the container and
  copies `data-src` into `src`. Our click on the poster worked; the probe
  logged `click click trusted=false div.play-icon` and then the frame
  loading.
- **The source tabs** (source A, source B) fetch new player HTML and swap
  the iframe.
- **Blocking is not involved.** With blocking on, the menu counted 9
  blocked loads on the page (Google Tag Manager, Cloudflare Insights); both
  players loaded and played inline without any of them.
- **Media Source is not needed.** Both sources use JW Player, which on a
  WebKit without `MediaSource` gives the HLS playlist to `<video>` directly
  (`canPlayType` answers "maybe" for HLS). The probe logged
  `MediaSource=undefined ManagedMediaSource=undefined` in every frame, and
  the videos still reached `readyState` 4.

## Source A

| | |
| --- | --- |
| Player | JW Player 8.39.3, in a frame from **another site**: `https://embed.example/video/embed/<id>/?source_id=<id>` |
| Media | HLS through `<video src>`: `https://srv9.cdn<N>.example/hls/<name>.mp4/txt/master.txt?s=<token>`; the playlist's path ends in `.txt`, and the segments are named `image2_<n>.jpg` and `imageaud1_<n>.jpg` (several MB each), on hosts whose number `<N>` changes between requests |
| Requests | WebKit sends `Referer: https://embed.example/` (the embed's origin) for the segments; the responses carry `Access-Control-Allow-Origin: *` |
| In the page | loads to `readyState` 4 (`loadedmetadata`, `canplay`) with no error |

**Why pressing Play did nothing.** Our click never reached the player. The
pointer's click script finds the element under the pointer through
same-origin frames only (`PageFunctions.deepElement`); at a frame from
another origin it stops and clicks the `<iframe>` element in the parent
page. The probe showed it: `Frame main www.films.example: click click
trusted=false iframe.close`, and nothing at all from `embed.example`.
That is also why the diagnostics log had no video line: the player never
started, so nothing failed.

Untrusted clicks are fine for this player. The same synthetic event
sequence our click script sends, dispatched inside the embed through Web
Inspector, started it: JW's state went from `buffering` to `playing` and the
picture showed. So trusted clicks (the testing SPI in
[`2026-11-07-webkit-capabilities.md`](2026-11-07-webkit-capabilities.md),
row 28) are not needed here.

**Fixed on this branch:** clicks go into frames from another origin
([`engine.md`](../engine.md#clicks)). After the fix, a Select on the poster
and a Select on the player started Close inline: the probe logged the
click in `embed.example`, then `ev=play` and `ev=playing`, and JW
reported `playing` with the time advancing.

**Play Video** (the menu) still fails: "Playing the element the page loaded;
its video has no address", then `Native player failed: NSURLErrorDomain
-1100`. The main frame's script cannot see a video in another origin's
frame, so the player takes the stream capture's newest `<video>` source,
the `.txt` playlist. `StreamCapture` catches it only as an element source;
its request rule wants `.m3u8`. AVPlayer gets no Referer for it (the page's
site is not the playlist's) and the request fails. What would make it play:

1. The Referer WebKit sends: the origin of the frame that loaded the
   stream (`https://embed.example/`), not the top page. The capture
   already records that frame's host. Agent AA's `fix/media-referer`
   covers the Referer.
2. AVPlayer accepting an HLS playlist whose path ends in `.txt`. Not
   checked: the playlist was not fetched outside the browser. If the server
   sends `application/vnd.apple.mpegurl` it should play; if it sends
   `text/plain`, the asset may need a resource loader that answers with the
   HLS type.

## Source B

| | |
| --- | --- |
| Player | JW Player 8.41.0, in a frame from the **same origin**: `https://www.films.example/player/<id>/` |
| Media | HLS through `<video src>`: `https://s230.media-b.example/hls2/.../master.m3u8?t=<token>&s=<time>&e=14400&...` (the token lasts four hours) and its `index-*.m3u8` variants; subtitles from the site's own `/srt/<n>/<id>_Turkish.vtt` |
| Requests | WebKit sends `Referer: https://www.films.example/` (the frame's origin only: strict-origin-when-cross-origin); the master answers 200 `application/vnd.apple.mpegurl` |
| In the page | plays inline in the simulator, with the site's Turkish subtitles drawn by JW |

Our click reaches this frame (same origin), and the video played inline.
The owner's failure is the native player: Play Video gives AVPlayer the
master playlist without a Referer, because the page's site
(`films.example`) is not the stream's (`media-b.example`) and
`MediaRequest` sends none across sites. The -1100 (file not found) fits a
server that refuses a request without one; a bare request was not tried
here. What would make it play: the
frame's origin as Referer, as WebKit sends it (agent AA's
`fix/media-referer`).

## Summary

| Source | Inline before | Inline now | Play Video | Cause | Fix |
| --- | --- | --- | --- | --- | --- |
| A | click lost at the frame | plays | -1100 | click stopped at a cross-origin frame; native request lacks the embed's Referer | frame click routing (this branch); Referer from the capturing frame (AA); `.txt` playlist unverified |
| B | plays (simulator) | plays | -1100 (TV) | native request lacks a Referer across sites | Referer (AA) |

Not done: the iPad comparison in an iOS simulator's Safari. The tvOS
simulator already loads and plays both streams inline, so it would show
the same requests.

## Still open

- Hover, Snap to Links and drag stop at frames from another origin; only
  the click goes in. A player's controls in such a frame do not show the
  hand pointer.
- A text field in a frame from another origin gets the click and focus but
  no text prompt.
- The embed's own full-screen button now gets clicks; its request reaches
  the native player through the video bridge, which then needs the same
  Referer. Not tried.
