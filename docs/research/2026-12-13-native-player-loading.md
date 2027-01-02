# Native player loading: the class behind the -1100 and the -1008

Date: 2026-12-13. Status: research and an audit of v0.5.1 (`7f114b0b`). No
app code changed. The probe, the hostile server and their test are in
[2026-12-13-native-player-loading/](2026-12-13-native-player-loading/).
Every source was read on 2026-12-13; the list is at the end.

On 2026-12-13 a film site's embedded player played in the page and failed
in the native player twice: `NSURLErrorDomain -1100` at open, then `-1008`
on a skip forward after the first picture. Agent player-404 found the cause
on `fix/native-player-404`
(`docs/bugs/2026-12-13-segment-mirror-rate-limited.md` on that branch): the
playlist spreads its segments over nine mirror hosts, one host answered 429
to everything, AVFoundation fetched the segments itself, had no fallback and
stopped. It reports a segment's 429 as `-1008` and a 404 as `-1100`. This
note is about the class: what else in the hand-off can fail the same way,
and what would catch it.

## Summary: the five most likely gaps

1. **Segments go to AVFoundation, and the browser loses them.** The loader
   answers a segment with a redirect; AVFoundation's own fetch has no
   retry, no fallback host, no status in our log, and maybe no cookies.
   player-404 covers mirror hosts and the status; a single host's
   transient 429 or 503 still ends playback.
2. **The hand-off spends requests and pins a redirect target.** Before
   AVFoundation asks anything, the browser fetches the address twice (the
   first-hop check and the playlist sniff) and then plays the redirect
   target it found. A counted token runs out at open; a short-lived
   signed target expires before a later seek. Not covered.
3. **A short answer ends the file.** A 206 with fewer bytes than asked, or
   a connection that closes early, finishes the request; Apple's docs say
   AVFoundation then takes the resource to end there. player-404 logs it
   and added a test page; the loader still finishes early.
4. **The length and range flag the loader reports can be wrong.** It offers
   gzip, reads a `/*` total as the part's length, and tells AVFoundation
   "no byte ranges" for the whole film after one 200. Not covered.
5. **A failure did not say which request or what the server answered.**
   v0.5.1 logged only the error code. player-404 adds the status to the
   alert and a request log without addresses.

## Checklist

States: **handled**, **partly**, **missing**, **n/a**. Paths are relative
to the repository root, at `7f114b0b`. "p404" marks what player-404's
branch changes as of this writing.

| # | Item | Why it matters | Source | Our state | Test that proves it |
| --- | --- | --- | --- | --- | --- |
| 1 | `contentType` is a UTI | A MIME string falls back to the address's extension, which a `wbmedia-` address may lack | [A1], [A2], [W1] | handled: `PlaybackLoading.mediaTypeIdentifier`, `PlaybackLoading.swift:48-60` | `PlaybackLoadingTests` (`videos`, `playlists`) |
| 2 | `contentLength` is the whole file's | AVFoundation seeks within the length it was told; a wrong one ends the film early | [A3], [W2], [G1] | partly: 206 total from Content-Range; a `/*` total falls back to `expectedContentLength`, the part's length (`PlaybackLoader.swift:517`); a gzip 200 gives the compressed length | probe `star-total`, `gzip`; a BrowserCore test for the length rule once it moves there |
| 3 | `isByteRangeAccessSupported` true for media | Apple: false may make loading fail; WebKit always says true and copes | [A4], [W1] | missing: false after a 200 to the sniff (`PlaybackLoader.swift:449`) or a 200 without `Accept-Ranges: bytes` (`:522-523`), for the whole asset | `/hostile-range?mode=ignore` (p404) with a seek |
| 4 | Range built from the data request, valid syntax | iOS 15 sent no Range on the loading request; `bytes=X-*` drew 416 | [W3], [W4] | handled: `range(of:)` `PlaybackLoader.swift:288-291`, `rangeHeader` `PlaybackLoading.swift:28-32` | `PlaybackLoadingTests` (`videos`, `playlists`) |
| 5 | `Accept-Encoding: identity` on ranges | Ranges count encoded bytes; some servers ignore Range unless identity | [R2], [M1], [C1] | missing: URLSession's default offers gzip (`PlaybackRequestRules.request`, `PlaybackLoader.swift:43-53`) | probe `gzip` (loader flagged, WebKit not) |
| 6 | Every 206 checked: start, end, total, ETag | A server may answer part, another node, or a changed file | [R1], [K1] | partly: start checked (`:512`); end, total and ETag not | probe `wrong-start`, `changing`; page `/hostile-range?mode=changing` |
| 7 | A 200 to a range served from one download | A seek that skips from byte 0 downloads half the film first | [W5], [W6] | partly: skips from 0 on every request (`:518`, `:532-536`) | `/hostile-range?mode=ignore` with a seek past half |
| 8 | No `finishLoading()` while bytes are missing | Apple: finishing early means the resource ends there | [A5], [A6] | missing: `FileStream` finishes on any clean close (`:565-581`); p404 logs "ended after N bytes" | `/hostile-range?mode=cap` (p404), probe `cap` |
| 9 | Several requests in flight | AVFoundation asks start, tail and middle at once | [A7], [O2] | handled: one task per request (`:234-241`, `:412-432`) | `PlaybackHardening.testProgressiveVideoStartsInItsMiddle` |
| 10 | Nothing answered after `didCancel` | A cancelled request must not get data | [A8], [O3] | partly: answers check the list (`:249`, `:270`, `:598`), but a chunk already queued is passed on (`:558`) | a unit test once the range logic is in BrowserCore |
| 11 | Data streamed in chunks | Whole ranges held in memory grow with every seek | [A9], [O4] | handled: chunks as they arrive (`:528-563`) | none needed |
| 12 | Errors keep the HTTP status | A 404 is temporary to HLS, a 410 permanent; the alert must say who answered | [A10], [V1] | partly: 404 and 410 both become -1100, no status in `userInfo` (`:309-315`); p404 adds the status to the alert | `testCantPlayThisVideoSaysWhatTheServerAnswered` (p404) |
| 13 | Headers checked on every range | Hotlink checks, cookies and agent are read per request | [N2], [W7] | handled for the loader's requests (`request(for:)` each time) | probe `referer` |
| 14 | No extra uses of a tokenised address | A counted or single-use token runs out before playback | [K3], [N1], [CF1] | missing: first-hop check (`BrowserViewController.swift:4816-4823`, `MediaRedirects.swift:38-48`) and sniff (`PlaybackLoader.swift:389-407`) come before the stream | probe `token` test; page with `?uses=3` |
| 15 | Redirector followed each time, target not kept | A signed target is short-lived; a later range needs a fresh one | [K3], [CF1] | missing: the hand-off plays the first cross-host target (`BrowserViewController.swift:4821`); Play Without Checking reuses it (`NativeVideoPlayer.swift:431`) | probe redirect test; page `?redirect&ttl=5` with a seek after 10 s |
| 16 | Segment fetches the browser can retry and see | AVFoundation's own fetch has no fallback, no status in our log | [A11], [V1], p404 bug | partly: p404 adds mirror failover and reads the error log; a single host gets neither retry nor backoff | `/mirrors` (p404); add `?bad=429-once` |
| 17 | Cookies on segments under a `wbmedia-` asset | `AVURLAssetHTTPCookiesKey` applies cookies matched to the asset's address | [A12] | unverified: before the loader the asset was https; now its scheme is the loader's | `/schemes` media log: Cookie on segment requests, loader on and off |
| 18 | Playlist addresses resolved against the final address | RFC 3986 bases on the address that answered | [R3], [W8] | handled: `response.url ?? url` (`PlaybackLoader.swift:324`) | existing `PlaylistRewriteTests`; add a redirecting master |
| 19 | Keys and `#EXT-X-MAP` fetched with what the server takes | A key server may refuse a Range | [R4] | partly: always sends the data request's Range (`:353-368`) | page: key server answering 416 to Range |
| 20 | Parallel ranges within the server's limit | Servers rate-limit a client's connections | [RK1], p404 bug | missing: no limit, no retry on 429 or 503, `Retry-After` ignored | probe `parallel`; page with `?limit=1` |
| 21 | Same headers as WebKit's request | The server was tuned for what WebKit sent | [W9], [M2] | partly: Referer, cookies, agent match; no `X-Playback-Session-Id`; `Origin` never sent, which matches a `<video>` without `crossorigin` | measure with the test server's media log, page vs player |
| 22 | Logging without addresses | A failure must be explainable from the log | [A13], [O5] | partly: v0.5.1 logs the code only, full addresses under `-WBMediaAddressLog`; p404 logs the first 12 requests and the unusual ones | p404's log lines; this probe's output |
| 23 | MP4 with `moov` at the end | AVFoundation asks the tail first | [O1], [A7] | handled: a far range is its own request | page with a moov-at-end file |
| 24 | `blob:` and Media Source | No address to hand off | engine.md, "Video" | n/a: tvOS WebKit has no Media Source; `StreamCapture` covers `blob:` files | `PlaybackHardening.testBlobSubtitlesShowInTheNativePlayer`; `StreamCaptureTests` |

## The root of the class

Three things share one cause: the browser makes or hands off requests it
cannot check, retry or explain.

- **Segments.** AVFoundation takes a segment from a resource loader only as
  a redirect (`-12881`, [A11]), so the loader gives up the request at the
  point most likely to fail: hundreds of fetches over a film, on hosts the
  page's own player treats as interchangeable. AVFoundation's HLS stack
  retries a 404 as temporary and fails over between variants
  ([V1]), but has no idea of mirror hosts and gives the item a bare
  `-1008` or `-1100`. player-404's `SegmentMirrors` handles the case seen
  today. Two ways reach further:
  - Retry inside the loader: keep the first-byte check per host, and treat
    a 429 or 503 with `Retry-After` as a pause, not a failure, by holding
    the redirect until the time passes (the request waits in the loader,
    which AVFoundation allows).
  - Serve segments from a local HTTP server the loader runs on
    `127.0.0.1`, which Apple's engineer suggested for headers on redirected
    segments ([A11]). It would see every segment's status and could retry.
    It is a large change, and the app can serve it only while in front
    ([2026-11-15-infuse-stream-proxy.md](2026-11-15-infuse-stream-proxy.md)
    measured the background limit). The full-screen player runs in front,
    so the limit bites only in Picture in Picture. Measure there before
    choosing.
- **The hand-off's own requests.** `MediaRedirects.crossHostTarget` predates
  the loader. It exists because AVPlayer had no redirect callback. With
  Check Video Streams on, the loader follows every hop itself and applies
  the same header rule on each (`MediaRedirects.LoaderHops`,
  `MediaRedirects.swift:69-88`). The check then costs one use of the
  address and replaces the redirector with a target that may expire before
  the viewer seeks. The sniff could also serve the first stream request:
  ask for `bytes=0-` once, read the first KB to classify, and keep
  streaming (the loader already answers AVFoundation's first request from
  the sniff's bytes, `PlaybackLoader.swift:415-418`).
- **Byte ranges answered on trust.** The loader believes a clean close
  means the range is done and a `Content-Range` total means the file's
  length. WebKit's own loader, which does the same job inside WebKit,
  finishes a request only when every byte asked has arrived, and keeps one
  download for a server that ignores ranges ([W1], [W5]).

## What each side sends

tvOS WebKit has no Media Source (engine.md, "Video"), so a film site's
player gives the playlist to `<video>` and WebKit plays it with AVFoundation
through its own network loader (`WebCoreNSURLSession`, [W10]). Those are
no-cors media requests: no `Origin`, the Referer from WebKit's policy, the
cookies WebKit's third-party rules allow. The XHR headers hls.js sends
(`Origin`, CORS mode) matter only on platforms with Media Source.

| | WebKit's `<video>` (AVFoundation inside WebKit) | The loader at v0.5.1 |
| --- | --- | --- |
| First request | `bytes=0-1` with the content information request [A7] | a first-hop check `bytes=0-0` (only with a Referer), then the sniff `bytes=0-1023`; AVFoundation's `0-1` is answered from the sniff |
| Later ranges | closed ranges [W11]; WebKit builds `bytes=a-b` or `bytes=a-` from the data request [W1] | `bytes=a-b` or `bytes=a-` from the data request |
| Accept-Encoding | `identity` for any request with a Range (Fetch) [M1] | URLSession's default, which offers gzip |
| Session header | `X-Playback-Session-Id` (community report [M2]; the test server's log sees it on AVFoundation's own requests) | none |
| Referer, cookies | WebKit's policy and jar | `MediaRequest`: the same policy, cookies only within the page's site |
| User-Agent | CoreMedia sets it; WebKit's session strips its own [W10] (which agent goes out on tvOS is not measured) | the page's agent |
| Segments | WebKit's loader, with its cookies and Referer | AVFoundation's own fetch after the loader's redirect, with the asset's options |

The last row is the one that mattered today. Two rows are unmeasured on
tvOS: the agent and the session header on WebKit's media requests. The
test server already logs Referer, Cookie, Range, agent and
`X-Playback-Session-Id` for `/schemes/` and `/redirect-media/`; playing the
same page inline and natively and comparing the two lists answers both.

## The gaps in detail

### 2. The hand-off spends requests and pins a target

`startNativePlayback` (`BrowserViewController.swift:4815-4823`) asks for the
first byte whenever the request carries a Referer, to find a redirect to
another host. Then `PlaybackLoader.prepare` reads the first KB
(`PlaybackLoader.swift:389-407`), and only then does AVFoundation's stream
start. A page's `<video>` loaded the same address first. Against
`hostile_server.py`'s `token` mode, good for three requests, WebKit's
profile gets its opening, first range and tail; the loader's profile gets
its check, its sniff and its stream, and the tail fails with 404
(`test_the_loader_spends_a_counted_token_before_playback_starts`).
CloudFront checks a signed address's expiry on every range request [CF1];
nginx's `secure_link` can tie it to the client's address and time [N1].
A redirector that hands out short-lived targets fails the same way once the
browser keeps the target ([K3]; `test_a_short_lived_redirect_target_fails_when_kept`).

Change: with Check Video Streams on, skip `crossHostTarget` and give the
loader the page's address; merge the sniff into the first stream request.
Play Without Checking still needs the check, as AVFoundation's own loading
has no redirect callback.

### 3. A short answer ends the file

RFC 9110 lets a server answer part of a range [R1]. `FileStream` calls
`end(nil)` when the connection closes cleanly (`PlaybackLoader.swift:565-581`),
whatever it delivered. For a request to the end of the file that finishes
the request at the server's cap; Apple's data request docs say AVFoundation
then assumes the resource ends where the data stopped [A5]. The fix is a
follow-up request from the next byte, until the data request has all it
asked for or the file's total is reached. player-404's `/hostile-range`
page answers at most 64 KB per request; its result decides whether
AVFoundation re-asks by itself or needs the follow-up.

### 4. Length and range flag

- `PlaybackRequestRules.request` sets no `Accept-Encoding`, so URLSession
  offers gzip. A server that compresses video answers 200 with the
  compressed length and decodes transparently; the loader then reports
  the compressed length as the film's (`FileStream`, `:517`). The probe's
  `gzip` mode shows 15974 bytes reported for a 2 MB file. Set
  `Accept-Encoding: identity` on every media request, as Fetch does [M1].
- `Content-Range: bytes 0-1023/*` gives `total` nil, and the code falls back
  to `expectedContentLength`, the length of the part. WebKit's answer to an
  unknown total is to download first [W2]; for us, fail clearly or ask for
  the total another way.
- One 200 to the sniff makes `answer` report `isByteRangeAccessSupported =
  false` (`:449`), for the whole asset. WebKit says true always and serves
  later ranges from one shared download [W1], [W5]. Apple's docs say false
  may make loading fail for media [A4].

### 16. Segments on a single host

Today's site had nine mirror hosts. A stream on one host that answers 429
once, or 503 during a deploy, gets no help from `SegmentMirrors`: no other
host exists, and the request fails at AVFoundation. Hold the redirect while
the host's `Retry-After` runs (bounded, a few seconds), then let it through.
The first-byte check player-404 added is the place to learn it.

### 17. Cookies on segments

`AVURLAssetHTTPCookiesKey` sends cookies that match the asset's address
[A12]. Before the loader, that was the https playlist on the page's site.
Now the asset's address is `wbmedia-root-https://…`. Whether AVFoundation
still sends the page's cookies to segment hosts is not measured. A site that
signs segments with cookies (CloudFront signed cookies, [W7]) would fail at
the first segment. The test server's `/schemes/` log records the Cookie of
each request: compare a segment's with the loader on and off.

### 20. Parallel ranges

AVFoundation asks for several ranges at once [A7]. A host that allows one
connection per token answers the rest with 429 or 403, and the loader maps
those to `-1011` and `-1102` with no retry. The page's own `<video>` may
still hold a connection to the same host while the native player plays, as
WebKit pauses but keeps the item. Count the host's refusals in the log
first, then decide on a per-host limit.

## Hostile endpoints for `scripts/test-server.py`

player-404 adds `/hostile-range?mode=cap|ignore` and `/mirrors?bad=429|404|later|single`.
These would complete the set; each is a mode in `hostile_server.py` here,
ready to port:

| Endpoint | Misbehaviour | Catches |
| --- | --- | --- |
| `/hostile-range?mode=star` | `Content-Range: bytes a-b/*` | item 2 |
| `/hostile-range?mode=no-range-header` | 206 without Content-Range | item 6 |
| `/hostile-range?mode=wrong-start` | 206 from byte 0 whatever was asked | item 6 |
| `/hostile-range?mode=gzip` | gzip when offered, 200, compressed length | items 2, 5 |
| `/hostile-range?mode=drop` | closes halfway through the promised length | item 8 |
| `/hostile-range?mode=changing` | another total on each request | item 6 |
| `/hostile-range?mode=token&uses=3` | the address works three times, then 404 (the test counts the browser's requests instead since 2027-01-02: [bug](../bugs/2027-01-02-counted-address-test-counts-the-player.md)) | item 14 |
| `/hostile-range?mode=redirect&ttl=5` | 302 to a signed target valid 5 s | item 15 |
| `/hostile-range?mode=parallel` | 429 with `Retry-After` while another request runs | item 20 |
| `/hostile-range?mode=slow` | 1 KB every 0.5 s | timeouts |
| `/mirrors?bad=429-once` | a single host refuses one segment, then serves | item 16 |
| `/schemes/?kind=cookie-segments` | segments answer 403 without the page's cookie | item 17 |
| `/schemes/?kind=key-no-range` | the key answers 416 to any Range | item 19 |
| `/schemes/?kind=redirect-master` | the master 302s to another folder, relative addresses inside | item 18 |
| `/moov-last.mp4` | `moov` after `mdat` | item 23 |

Each page wants the same two UI tests: Play Video plays, and a seek past
the middle plays on. A seek fuzz adds a third: five seeks to positions from
a fixed seed, each followed by two seconds of playback, failing on any
alert.

## The probe

`probe.py` asks an address for byte ranges as WebKit's `<video>` does and as
the loader does, and names each answer's problems: `range-ignored`,
`short`, `wrong-start`, `unknown-total`, `total-changed`, `encoded-gzip`,
`body-short`, a status. It prints the host and a hash of the path, never
the address. `test_probe.py` runs it against `hostile_server.py` and checks
that a good server shows nothing and each misbehaviour shows its name.

```sh
python3 -I docs/research/2026-12-13-native-player-loading/test_probe.py
python3 -I docs/research/2026-12-13-native-player-loading/hostile_server.py --port 8476
python3 -I docs/research/2026-12-13-native-player-loading/probe.py http://127.0.0.1:8476/media/cap.mp4
```

Run it against the test servers or public sample media only. Against a
site, each request may use up the site's token.

Ran on 2026-12-13 on the Mac (Python 3.15): ten tests passed. Not run
against `scripts/test-server.py`, whose media needs ffmpeg's render in
`build/test-pages/`.

## Not verified

- The internal path that makes AVPlayer report `-1008`. player-404 measured
  a segment's 429 as `-1008` with `CoreMediaErrorDomain -16845` underneath;
  whether a short `finishLoading()` or a wrong length also gives `-1008` is
  not measured.
- Whether AVFoundation re-asks after a short `finishLoading()` (item 8).
- Cookies on segments under a `wbmedia-` asset (item 17).
- The agent and session header on WebKit's media requests on tvOS.
- Whether a returned `false` from `shouldWaitForLoadingOfRequestedResource`
  (`PlaybackLoader.swift:197`, after close) surfaces as an error the viewer
  sees. It runs only after the player closed.

## Sources

Read on 2026-12-13.

- [A1] Apple, `AVAssetResourceLoadingContentInformationRequest.contentType`: <https://developer.apple.com/documentation/avfoundation/avassetresourceloadingcontentinformationrequest/contenttype>
- [A2] Apple forums 129155, a MIME type that worked only with `.mp4` in the address: <https://developer.apple.com/forums/thread/129155>
- [A3] Apple, `contentLength`: <https://developer.apple.com/documentation/avfoundation/avassetresourceloadingcontentinformationrequest/contentlength>; forums 776931: <https://developer.apple.com/forums/thread/776931>
- [A4] Apple, `isByteRangeAccessSupported`: <https://developer.apple.com/documentation/avfoundation/avassetresourceloadingcontentinformationrequest/isbyterangeaccesssupported>
- [A5] Apple, `AVAssetResourceLoadingDataRequest`: <https://developer.apple.com/documentation/avfoundation/avassetresourceloadingdatarequest>
- [A6] Apple, `finishLoading()`: <https://developer.apple.com/documentation/avfoundation/avassetresourceloadingrequest/finishloading()>
- [A7] Apple forums 770949 and 125943, overlapping ranges after `0-1` and a tail request: <https://developer.apple.com/forums/thread/770949>, <https://developer.apple.com/forums/thread/125943>
- [A8] Apple, `resourceLoader(_:didCancel:)`: <https://developer.apple.com/documentation/avfoundation/avassetresourceloaderdelegate/resourceloader(_:didcancel:)-3nl51>
- [A9] Apple, `respond(with:)`: <https://developer.apple.com/documentation/avfoundation/avassetresourceloadingdatarequest/respond(with:)>
- [A10] Apple forums 834138, error domains for `finishLoading(with:)`: <https://developer.apple.com/forums/thread/834138>
- [A11] Apple forums 113063, segments only as redirects, headers not carried: <https://developer.apple.com/forums/thread/113063>
- [A12] Apple, `AVURLAssetHTTPCookiesKey`: <https://developer.apple.com/documentation/avfoundation/avurlassethttpcookieskey>
- [A13] Apple, `AVPlayerItemErrorLogEvent`: <https://developer.apple.com/documentation/avfoundation/avplayeritemerrorlogevent>; TN2436: <https://developer.apple.com/library/archive/technotes/tn2436/_index.html>
- [V1] WWDC17 514, "Error Handling Best Practices for HLS": <https://developer.apple.com/videos/play/wwdc2017/514/>
- [W1] WebKit, `WebCoreAVFResourceLoader.mm`: <https://github.com/WebKit/WebKit/blob/main/Source/WebCore/platform/graphics/avfoundation/objc/WebCoreAVFResourceLoader.mm>
- [W2] WebKit bug 232174, unknown total: <https://bugs.webkit.org/show_bug.cgi?id=232174>
- [W3] WebKit bug 232195, no Range on the loading request: <https://bugs.webkit.org/show_bug.cgi?id=232195>
- [W4] WebKit bugs 236401 and 236796, `bytes=X-*`: <https://bugs.webkit.org/show_bug.cgi?id=236401>, <https://bugs.webkit.org/show_bug.cgi?id=236796>
- [W5] WebKit, `RangeResponseGenerator.mm`: <https://github.com/WebKit/WebKit/blob/main/Source/WebCore/platform/network/cocoa/RangeResponseGenerator.mm>
- [W6] WebKit bugs 211323 and 284443, 200 to a range: <https://bugs.webkit.org/show_bug.cgi?id=211323>, <https://bugs.webkit.org/show_bug.cgi?id=284443>
- [W7] WebKit bug 267418, cookies missing on the second media request: <https://bugs.webkit.org/show_bug.cgi?id=267418>
- [W8] WebKit r204128, redirected playlist addresses: <https://trac.webkit.org/r204128>
- [W9] WebKit, `MediaPlayerPrivateAVFoundationObjC.mm`: <https://github.com/WebKit/WebKit/blob/main/Source/WebCore/platform/graphics/avfoundation/objc/MediaPlayerPrivateAVFoundationObjC.mm>
- [W10] WebKit, `WebCoreNSURLSession.mm`: <https://github.com/WebKit/WebKit/blob/main/Source/WebCore/platform/network/cocoa/WebCoreNSURLSession.mm>
- [W11] KTVHTTPCache issue 32, AVFoundation's own request headers: <https://github.com/ChangbaDevs/KTVHTTPCache/issues/32>
- [M1] Mozilla bug 1467010, `Accept-Encoding: identity` with Range: <https://bugzilla.mozilla.org/show_bug.cgi?id=1467010>
- [M2] `X-Playback-Session-Id` (community answer, archived): <https://kiwix.lema.org/stackoverflow.com_en_all_2023-11/questions/53223632/what-is-x-playback-session-id-header-in-safari-html5-player>
- [R1] RFC 9110, sections 14 and 15.3.7: <https://www.rfc-editor.org/rfc/rfc9110.html>
- [R2] AWS, CloudFront range requests: <https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/RangeGETs.html>
- [R3] RFC 3986, section 5.1.3: <https://www.rfc-editor.org/rfc/rfc3986.html>
- [R4] RFC 8216, sections 4.3.2.4 and 4.3.2.5: <https://www.rfc-editor.org/rfc/rfc8216.html>
- [C1] Apple forums 84036, URLSession decodes gzip: <https://developer.apple.com/forums/thread/84036>
- [CF1] AWS, CloudFront signed URLs: <https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-signed-urls.html>
- [N1] nginx `secure_link`: <https://nginx.org/en/docs/http/ngx_http_secure_link_module.html>
- [N2] nginx `valid_referers`: <https://nginx.org/en/docs/http/ngx_http_referer_module.html>
- [G1] GSPlayer pull request 116, length 0 stored: <https://github.com/wxxsw/GSPlayer/pull/116>
- [K1] KTVHTTPCache issue 90, a file that changed length: <https://github.com/ChangbaDevs/KTVHTTPCache/issues/90>
- [K3] KTVHTTPCache issue 159, short-lived redirect targets: <https://github.com/ChangbaDevs/KTVHTTPCache/issues/159>
- [O1] CachingPlayerItem issue 23, `moov` at the end: <https://github.com/neekeetab/CachingPlayerItem/issues/23>
- [O2] VIMediaCache issue 19, one request cancelling another: <https://github.com/vitoziv/VIMediaCache/issues/19>
- [O3] SZAVPlayer issue 27, cancellation and teardown: <https://github.com/eroscai/SZAVPlayer/issues/27>
- [O4] GSPlayer pull request 112, memory from small chunks: <https://github.com/wxxsw/GSPlayer/pull/112>
- [O5] Apple, `OSLogPrivacy`: <https://developer.apple.com/documentation/os/oslogprivacy>
- [RK1] Roku developer forum, 429 for parallel ranges (search result, not opened): <https://forum.developer.roku.com/t/roku-video-player-sends-too-many-requests/5540>
- player-404's bug file, branch `fix/native-player-404`: `docs/bugs/2026-12-13-segment-mirror-rate-limited.md` (in progress, not on main)
