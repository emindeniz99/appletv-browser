# A page's playlist makes the native player read local files

Status: open

Decided by the owner on 2026-12-04: not urgent, so the repository goes
public with this open and recorded here, and the fix follows after.

The native player (AVPlayer) gets a page's video address after one check:
its scheme must be http or https (`PageVideo`, `MediaRequest`). What a
playlist at that address lists is left to AVFoundation, which loads the
variant playlists, keys, initialization sections (`#EXT-X-MAP`), subtitle
playlists and segments itself. The browser has no resource loader, so it
never sees those addresses. Another TV browser fixed the same class in its
own player (mrowser `425cec9`: `file:`, `content:` and `asset:` addresses
inside a hostile manifest).

## What AVFoundation follows

In the app, in the tvOS 27.2 simulator (2026-12-04,
`PlaybackHardening.testPlaylistFileAddressesAreNotRead`): Play Video on
`/playlist-schemes` read the `file:` variant playlist and requested all
four segments listed inside it from `localhost`, each with the page's full
address as Referer and no cookie. The `file:` subtitle playlist was not
seen in that run (the test stops waiting at the first read), so subtitles
on tvOS are not settled. The simulator does not sandbox apps the way the
TV does, so this shows that tvOS's AVFoundation follows `file:` addresses
in a playlist, not which files it may open on the TV.

Measured on macOS 27.2 with the app's options (the asset-wide Referer,
two cookies for the playlist's host, one of them Secure, and a custom user
agent): a playlist on `http://127.0.0.1:<port>` listing each kind of
address, played with `AVPlayer`; a server logged every request with its
Host, Referer and Cookie. A `file:` playlist was counted as read when the
http addresses listed inside it were requested; a `file:` key or
initialization section when the video played (a wrong key, as a control,
left it at 0.1 s). The probe is in
[`research/2026-12-04-playlist-schemes-probe/`](../research/2026-12-04-playlist-schemes-probe/).

| Inside the playlist | `file:` | `data:` | `http://localhost`, a LAN address |
| --- | --- | --- | --- |
| Variant playlist | read | read | loaded |
| Subtitle playlist (`#EXT-X-MEDIA`) | read | read | loaded |
| Key (`#EXT-X-KEY`) | read, the video decrypted | read | loaded |
| Initialization section (`#EXT-X-MAP`) | read, the video played | read | loaded |
| Segment | refused (`CoreMediaErrorDomain -12881`, "custom url not redirect") | read | loaded |
| A segment address answering 302 to `file:` | refused (`NSURLErrorDomain -1102`) | not measured | |

The requests to `localhost` and the LAN address carried the asset's
Referer (the page's address) and no cookie: AVFoundation matched the
cookies to their host. A source whose address ends in `.mp4` but whose
server answers with a playlist (`application/vnd.apple.mpegurl`) was read
as a playlist and followed the same way, also with
`AVURLAssetOverrideMIMETypeKey` set to `video/mp4`.

Not measured: an `http` address inside an `https` playlist. The test
server's certificate is self-signed, and AVFoundation did not ask the
resource loader about it (`-1202`). The app sets
`NSAllowsArbitraryLoads`, so App Transport Security does not stop it;
expect it to be followed with the asset-wide Referer in clear, as
`engine.md` already says for segments on other origins.

## Impact

Low. The bytes are decoded and shown on the TV, never handed to the page.
A page has to name the file's full path, and on the device the app's
container path holds a random identifier per install that a page has no
way to learn. Other apps' containers are outside the app's sandbox. What
a page can learn is whether playback advanced: when the player closes,
the page's video moves to the player's position. With a `file:` key and
segments encrypted with a guessed key, that tells whether a file at a
guessed path starts with guessed bytes. Not measured on the TV.

Loopback and LAN addresses add no reach: a page's own `<video src>` can
already name them, and WebKit sends a page's requests there too. The
phone remote's server answers only a Host that is one of the TV's own
names ([`remote.md`](../remote.md), DNS rebinding).

## Ways to fix it, compared

1. **A resource loader for every playlist.** The player asks for a
   playlist under a custom scheme; the loader fetches it with the same
   Referer, cookies, user agent and redirect rule, and rewrites it before
   AVFoundation reads it: variant, subtitle and I-frame playlists to the
   custom scheme again, so they come back through the loader; keys,
   initialization sections and segments to absolute http(s) addresses;
   anything else refused; interstitials (`X-ASSET-URI`, `X-ASSET-LIST`)
   and content steering dropped, since AVFoundation loads those outside
   the loader. It covers only sources the browser knows are playlists.
   A page can serve a playlist at an address that looks like a file, and
   AVFoundation reads it directly (measured above, the MIME override does
   not stop it). Effort M.
2. **Rewriting the playlist once and handing AVPlayer a copy** (a `data:`
   address or a file). AVFoundation then fetches the variants itself,
   unchecked, and relative addresses in the copy lose their base. Weaker
   than 1.
3. **A check before playing:** read the master and its variants and refuse
   a stream that lists anything but http(s). The server can answer the
   check and AVPlayer differently, and a live playlist changes every few
   seconds. Not a fix.
4. **A loader for every byte:** 1, plus the loader serving progressive
   files through range requests, so AVFoundation never fetches an address
   the browser did not check. The only complete fix. Every native video
   then goes through the browser's URLSession code, so seeking, buffering,
   Picture in Picture and Match Content need checking again on the TV.
   Effort M-L.

Recommendation: 4, after the repository goes public; 1 alone stops a
playlist that lists `file:` addresses by accident but not a page that
wants to. Runner-up: 1, if 4 costs too much on the TV.

## The plan for the fix

1. **Measure what is missing first**, in the simulator and then on the
   TV: the `file:` subtitle playlist on tvOS (the test stops at the first
   read today), an `http` address inside an `https` playlist (give the
   test server a certificate the simulator trusts), the Secure cookie on
   an `http` request to the same host, and which paths the player can
   open on the TV at all (the app's container, `/System`, another app's).
2. **Build 4** (a loader for every byte) behind a setting that is on by
   default, so it can be turned off from Settings > Advanced if a site's
   video breaks on the TV. Keep the request rules the player has today:
   the Referer, the cookies for the stream's own host, the user agent,
   `MediaRedirects`' redirect check on every hop, and the size and time
   limits the app's own fetches already use.
3. **Rewrite every playlist** the loader returns (master and media), as
   in 1: variants, subtitles and I-frame playlists back through the
   loader; keys, `#EXT-X-MAP` and segments as absolute http(s) addresses
   through the loader too; every other scheme refused with a log line;
   interstitials (`X-ASSET-URI`, `X-ASSET-LIST`) and content steering
   dropped.
4. **Tests:** lift the `XCTExpectFailure` in
   `testPlaylistFileAddressesAreNotRead`; add cases for a disguised
   playlist (an `.mp4` address answering a playlist), a `data:` key, a
   302 to `file:`, and a progressive MP4 seeked to its middle.
5. **On the TV**, before the setting's default stays on: seek forward
   and back, a live stream for ten minutes, Picture in Picture, Match
   Content's frame rate, subtitles from the stream, the source A/B film
   site pages, YouTube's 360p stream, and the time to the first frame
   against today's build. A new device checklist item.
6. **Fix the class:** a lint or test that fails when code makes an
   `AVURLAsset` from a page's address without the loader.

Effort: M to L, about two days with the TV checks.

## Test

`PlaybackHardening.testPlaylistFileAddressesAreNotRead` plays
`/playlist-schemes`: a master on the test server whose variant and
subtitle playlists are `file:` addresses of two files the server writes
next to the test video. The addresses inside those files are marked, so a
marked request means the player read the file. It fails on main; until the
fix it runs its assertion inside a strict `XCTExpectFailure`, so it passes
now and fails once a fix lands, until that line is removed.
