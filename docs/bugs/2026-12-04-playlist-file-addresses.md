# A page's playlist makes the native player read local files

Status: fixed (230115dd)

Decided by the owner on 2026-12-04: not urgent, so the repository goes
public with this open and recorded here, and the fix follows after. Fixed
the same day in `230115dd` (The fix, below), checked in the simulator;
device checklist 83 is left for the TV before the setting's default stays
on.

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
seen in that run: no subtitles were chosen, and AVFoundation loads no
subtitle playlist nobody chose (settled later; see "What was missing, measured in the simulator"). The simulator does not sandbox apps the way the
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

Not measured on the Mac: an `http` address inside an `https` playlist.
The test server's certificate is self-signed, and AVFoundation did not ask
the resource loader about it (`-1202`). Measured later in the simulator
with a trusted certificate: it is followed, with the Referer in clear
(see "What was missing, measured in the simulator").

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

## The fix (2026-12-04)

Way 4, as planned, behind Settings > Advanced > Check Video Streams, on by
default (`PlaybackLoader` in the app, `PlaylistRewrite`,
`MediaLoaderAddress` and `PlaybackLoading` in BrowserCore; engine.md,
Video, "Check Video Streams").

Compared once more before building, on what a page can still make
AVFoundation load by itself:

| | What AVFoundation still loads by itself | Cost |
| --- | --- | --- |
| 4 as built: the loader for the video, every playlist, key and initialization section, rewriting every playlist; segments answered with a redirect | a segment's http(s) address, and that server's own redirects (it refuses one to `file:`) | a loader of about 500 lines, and its streams on the TV to check |
| 1 with a check of the video's own address: playlists through the loader, a file handed to AVFoundation at its http(s) address | the file's address: a server that answers the check with an MP4 and AVFoundation with a playlist gets the playlist read unrewritten (AVFoundation reads a playlist behind an `.mp4`, measured above) | no stream code |
| 2, 3 | everything a playlist names, after one look | small, and not a fix |

The runner-up is 1 with the check; it leaves the hole of way 3 above, a
server that answers two requests differently. 4 is no larger in the part
that is hard (the rewrite), so 4 is built.

"A loader for every byte" is not possible for segments. AVFoundation takes
a media segment from a resource loader only as a redirect: data for a TS
or fMP4 segment, or a WebVTT subtitle segment, fails with
`CoreMediaErrorDomain -12881` ("custom url not redirect"). Measured on
macOS 27.2 with a loader serving each kind
(`research/2026-12-04-playlist-schemes-probe/Loader.swift`): playlists,
`#EXT-X-MAP` sections and a progressive MP4 with seeks were taken as data;
every segment kind needed a redirect. AVFoundation fetched a redirected
segment with the asset's header option (the Referer) and not with the
headers of the redirect's own request. So each segment still comes back through
the loader, which hands AVFoundation the http(s) address the rewrite
wrote, and AVFoundation fetches it as before.

What the rewrite does, in short: every address is made absolute against
the playlist's address after redirects and must be http(s) with a host,
and not plain http in an https playlist; anything else becomes an address
the loader fails, with a log line naming the scheme, never the address.
Interstitials, content steering and any tag with an address the rewrite
does not know are left out. A playlist that is not one, or holds tags of
both kinds, is not read.

## What was missing, measured in the simulator

In the tvOS 27.2 simulator, 2026-12-04, with the app's own player
(`/playlist-schemes`, test page 1p). "Before" is main, or the branch with
Check Video Streams off, which takes main's path unchanged.

- **The `file:` subtitle playlist is read on tvOS too**, once subtitles
  are chosen. With English remembered for a stream's subtitles
  (`PlayerChoices`), `?kind=subtitles` (an http variant, a `file:`
  subtitle playlist) made the player request the WebVTT file listed
  inside the local file. Without a choice AVFoundation loaded no subtitle
  playlist at all, which is why the first test did not see it. With the
  loader the video plays, the subtitle playlist is refused, and the log
  says `a playlist named 1 addresses the browser does not load (file)`.
- **An `http` address in an `https` playlist is followed, with the
  Referer in clear.** The test server's certificate was made trusted in
  the simulator for the run (`xcrun simctl keychain <udid> add-root-cert`
  with a certificate for `127.0.0.1`, removed afterwards with `keychain
  reset`). `?kind=mixed` on the HTTPS port lists an http variant on the
  same host: AVFoundation loaded it and its four segments over http, each
  with the page's full https address as Referer. With the loader the
  variant is refused and nothing goes over http.
- **The Secure cookie stays off http.** In the same run the http
  requests carried the page's ordinary cookie and not its Secure one;
  the https master carried both. The loader sends the same: both on the
  https master, and `MediaRequest.applies` keeps a Secure cookie off any
  http request.
- **A 302 to `file:` for a variant playlist is not followed**, before or
  after (`?kind=redirect-file`): AVFoundation refused it before, and the
  loader refuses any hop that is not http(s).
- **A `data:` key is read on tvOS too.** Before, the AES-128 copy whose
  key is a `data:` address (`?kind=data-key`) loaded all four segments and
  played; after ten seconds the page got 11.9 s back. With the loader the
  key is refused and AVFoundation waits without a picture rather than
  failing, so the player shows no error; the page gets its video back at
  its start.
- **Which paths the player may open on the TV** is not measured and no
  longer matters: no playlist reaches AVFoundation with a `file:` address.

Time to the first picture, from the start of Play Video to AVKit's first
frame (`Native player: first picture after N ms`, a log line added for
this), four rounds each against the local test server:

| Video | Loader on (median, ms) | Off, main's path (median, ms) |
| --- | --- | --- |
| HLS master, variant and subtitles (`?kind=stream-subtitles`) | 217 (206 to 264) | 189 (175 to 197) |
| Progressive MP4 (`/video`) | 238 (232 to 345) | 233 (227 to 238) |

About 30 ms more for HLS, where the master and the variant each pass
through the loader before AVFoundation sees them; nearly nothing for a
file, whose first request is answered from the bytes the loader read to
tell a playlist from a file. A real server's round trips come on top of
both; the TV check compares them on real sites.

## Tests

- `PlaybackHardening` (UI, tvOS 27.2 simulator, test page 1p):
  `testPlaylistFileAddressesAreNotRead` (its `XCTExpectFailure` lifted),
  `testFileSubtitlePlaylistIsNotRead`, `testDisguisedPlaylistIsChecked`,
  `testDataKeyIsRefused`, `testRedirectToAFileIsNotFollowed`, and the
  controls that must keep playing through the loader:
  `testStreamSubtitlesLoadThroughTheBrowser`,
  `testLivePlaylistReloadsThroughTheBrowser`,
  `testProgressiveVideoStartsInItsMiddle`, and
  `testCheckVideoStreamsOffLeavesThePlaylistToAVFoundation` for the switch.
- `PlaylistRewriteTests` and `PlaybackLoadingTests` (BrowserCore, Swift
  Testing): hostile playlists (every tag with an address, `file:`, `data:`,
  `skd:` and unreadable addresses, mixed content, interstitials, steering,
  unknown and lower-case tags, repeated, unquoted and unterminated URI
  attributes, a `URI=` inside another attribute's quotes, comments, CRLF
  and CR, a byte-order mark, variables, a playlist of both kinds, one with
  no tags, not a playlist at all, 100,000 segments) and the types the
  loader gives AVFoundation.
- The class: `scripts/lint/player-assets.py` (`mise run
  lint:player-assets`, in `mise run lint`) fails on an `AVURLAsset`, or a
  player or item made from an address, anywhere but
  `PlaybackLoader.makeAsset`.

## Left for the TV

Device checklist 83: seeking, a live stream for ten minutes, Picture in
Picture, Match Content's frame rate, subtitles from the stream, the film
site's sources A and B, YouTube's 360p stream, and the first picture's time
against the setting off. If a site's video plays only with the setting
off, the setting stays and the site is the next bug. Which paths the player
could open on the TV at all is no longer needed: no playlist reaches
AVFoundation with a `file:` address.
