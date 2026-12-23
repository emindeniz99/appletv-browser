# Videos the native player cannot take

Date: 2026-12-18. Status: research for the roadmap item "Videos the native
player can't take". Parts 1 to 3 changed no app code and ran nothing on
the TV or a simulator; their device facts come from the repository's own
measurements, which this note links. Part 4, "Measured 2026-12-18",
answers the two open questions in a tvOS 27.2 simulator and changes the
recommendation to the VOD phase alone, built on 2026-12-22
([done entry](../roadmap/done/2026-12-22-dash-films.md)). Every outside source was read on
2026-12-18; the list is at the end.

## Answer

- tvOS builds WebKit without Media Source. `ENABLE_MEDIA_SOURCE` and
  `ENABLE_WEB_RTC` exclude `PLATFORM(APPLETV)` at compile time [W1], and
  `ManagedMediaSource` exists only under `MEDIA_SOURCE` [W2]. No setting
  brings either back: the app measured all three Media Source names
  undefined on the TV, and still undefined with the private preferences
  set ([`engine.md`](../engine.md#video)).
- iPhone Safari had no Media Source until ManagedMediaSource arrived in
  Safari 17.1 (October 2023) [S1]. Large video sites built an HLS or MP4
  path for iPhones, and the app gets it with a Safari or iPhone agent. The
  sites left out are those whose only path needs MSE, a codec the TV lacks,
  Widevine or WebRTC.
- An unencrypted DASH manifest can become an HLS playlist for AVPlayer:
  fMP4 segments, byte ranges and separate audio all have HLS forms
  [R1][A1]. The loader of Check Video Streams already gives the browser
  every playlist request, so the converter fits inside it. About 2,000
  lines of Swift and 1,300 lines of tests, in four phases.
- Encrypted DASH stays out. The app has no Widevine or PlayReady CDM, and
  Apple forbids AES-CTR (`cenc`) on its devices [A1]. VP9, AV1, Opus,
  WebM and `hev1` HEVC stay out too.
- Two unknowns decided whether to build it, and part 4 measured both.
  AVFoundation keeps a segment's byte range across the loader's
  redirect, so the segment path needs no change. Shaka Player hands its
  `.mpd` to the `<video>` element when Media Source is missing, so Play
  Video gets the address; dash.js stops before it requests anything.
  Build the VOD phase alone (part 4).

## 1. What the missing Media Source leaves out

### Media Source on tvOS 27

| Check | Result | Source |
| --- | --- | --- |
| `ENABLE_MEDIA_SOURCE` | off for Mac Catalyst, watchOS and Apple TV | [W1] |
| `ManagedMediaSource` | `Conditional=MEDIA_SOURCE`, `EnabledBySetting=ManagedMediaSourceEnabled` | [W2] |
| `ENABLE_WEB_RTC` | off for Mac Catalyst, watchOS and Apple TV | [W1] |
| `ENABLE_WEB_CODECS` | on for Apple TV at compile time; absent at run time in the app | [W1], [`2026-11-15-web-platform-support.md`](2026-11-15-web-platform-support.md) |
| The TV, tvOS 27.2 (`/codecs`) | `MediaSource`, `ManagedMediaSource`, `WebKitMediaSource` undefined | [`device-checklist.md`](../device-checklist.md#results) |
| Private preferences on | `_mediaSourceEnabled`, `_managedMediaSourceEnabled` and the `MediaSourceEnabled` feature set to YES: still undefined | [`engine.md`](../engine.md#video), [`2026-11-07-webkit-capabilities.md`](2026-11-07-webkit-capabilities.md) |

[W1] and [W2] are WebKit's `main`, not the tvOS 27.2 release branch
(WebKit 8625.2.8.13.1). The device measurement agrees with them, and a
compile-time flag cannot be switched on from the app. A setting would
help only on a WebKit built with `ENABLE_MEDIA_SOURCE`.

### Kinds of sites, with examples

"Measured" means the repository measured it in this app. The rest comes
from the sources listed and from how the players are known to work; check
a site on the TV before you quote it as fact.

| Kind | What fails in the page | Well-known examples | Way out today | Measured |
| --- | --- | --- | --- | --- |
| Adaptive quality through MSE, with a low-quality file for browsers without it | Only the low rung plays | YouTube: 360p `itag=18` with the iPhone agent, nothing above | Play Video plays the 360p file | yes ([`engine.md`](../engine.md#video)) |
| DASH-only player (dash.js, Shaka) with no HLS copy | The player stops, or never loads the manifest | Broadcasters and film sites that support only Chrome, Edge and Firefox; DASH-IF's own reference player | none | no |
| DASH and HLS side by side | Nothing, if the site picks HLS for Safari | Reddit (`HLSPlaylist.m3u8` next to `DASHPlaylist.mpd`), Vimeo, BBC | native HLS | no |
| DASH through MSE, with a progressive MP4 for browsers without it | Lower quality | Facebook and Instagram | Play Video plays the MP4 | no |
| WebM, VP9, AV1 | The TV answers no to all three; VP9 in MP4 gets "probably" from `canPlayType` but "not supported" from `decodingInfo` | Wikimedia Commons hosts only WebM (VP9, VP8, AV1) and offers a 144p Motion-JPEG copy to devices without WebM [M1] | the 144p copy, where the site made one | codecs yes ([`device-checklist.md`](../device-checklist.md#results)), Commons no |
| HEVC tagged `hev1` | `canPlayType` empty, `decodingInfo` not supported | Encoders that write `hev1` (in-band parameter sets) in DASH | none | codec yes |
| Opus in MP4 or WebM | `canPlayType` empty; Opus in Ogg plays | WebM audio tracks | none | yes |
| Widevine-only or PlayReady-only DRM | No CDM for either; FairPlay is the one key system that resolves | Services that list Safari as unsupported | none | FairPlay request only ([`2026-11-15-web-platform-support.md`](2026-11-15-web-platform-support.md)) |
| FairPlay DRM through EME | Unknown: the key system resolves, no licence was tried | Services that serve FairPlay to Safari (Netflix, Disney+) | untested | no |
| WebRTC live or calls | No `RTCPeerConnection`, no `getUserMedia` | Google Meet, Zoom's web client, Jitsi Meet; WHEP playback such as Cloudflare Stream's WebRTC mode | none | API absence yes |
| HTTP-FLV and fMP4 over WebSocket | flv.js and mpegts.js need MSE | Live platforms' desktop pages; camera dashboards that stream through MSE, such as go2rtc in Home Assistant | the HLS fallback, where one exists | no |
| hls.js set up without a native fallback | `Hls.isSupported()` is false and the page gives up | Small sites; JW Player falls back to native HLS (measured) | Play Video, if Stream Capture saw the playlist | JW Player yes ([`2026-11-07-film-site-players.md`](2026-11-07-film-site-players.md)) |
| WebCodecs players | `VideoDecoder` absent | Cloud gaming and editors | none | API absence yes |

The DASH-to-HLS converter in part 2 reaches only the rows "DASH-only
player", "DASH through MSE" and "DASH and HLS side by side". It cannot
help with codecs the TV lacks, with DRM other than FairPlay, or with WebRTC.

## 2. Turning an unencrypted DASH manifest into HLS

### What the app has already

- **The loader** ([`engine.md`](../engine.md#video), Check Video
  Streams). AVFoundation asks the browser for every playlist under a
  `wbmedia-` scheme, the reloads of a live playlist included. The browser
  fetches it with the page's Referer, cookies and agent and hands back a
  rewritten text. A converter can answer the same requests with playlists
  it wrote, so AVFoundation never sees a manifest.
- **Segments arrive only as redirects.** AVFoundation takes a media
  segment from a resource loader only as a redirect to an http(s) address
  (`CoreMediaErrorDomain -12881`, measured in
  [`2026-12-04-playlist-schemes-probe/`](2026-12-04-playlist-schemes-probe/)).
  The converter can choose which address each segment names and nothing
  more. It cannot change a segment's bytes. An initialization section is
  different: the loader fetches it and returns the bytes.
- **Stream Capture** records `.mpd` addresses as their own kind and
  excludes them from Play Video and Video Streams (`StreamCapture.swift`,
  `StreamChooser`).
- **Segment mirrors** (`SegmentMirrors`) fit DASH's several `BaseURL`
  elements: the same files on several hosts.

### DASH features and their HLS forms

Swift lines exclude tests; tests run about 0.7 times the code.

| DASH | HLS form | Works? | Swift lines |
| --- | --- | --- | --- |
| MPD model: Period, AdaptationSet, Representation, inheritance of attributes and segment info down the three levels, `BaseURL` chain, ISO 8601 durations | (input) | yes | 450 |
| `SegmentTemplate` with `$Number$` (and `%05d`), `$RepresentationID$`, `$Bandwidth$`, `$$` | one `#EXTINF` and address per segment | yes | 80 |
| `SegmentTemplate` with `SegmentTimeline` and `$Time$` (`S@t`, `@d`, `@r`, `@r=-1`) | `#EXTINF` from each `d / timescale` | yes; a hole in the timeline becomes `#EXT-X-GAP` [R2] | 120 |
| `SegmentList` with `SegmentURL@media` and `@mediaRange` | addresses, `#EXT-X-BYTERANGE` | yes | 40 |
| `SegmentBase` with `@indexRange` (one file per representation) | `#EXT-X-MAP` with `BYTERANGE` for the initialization range, `#EXT-X-BYTERANGE` per segment [R1] | yes, after the browser reads the `sidx` box: one range request per representation, `sidx` version 0 and 1, child `sidx` boxes for hierarchical indexes | 150 |
| `Initialization@sourceURL` and `@range` | `#EXT-X-MAP:URI=…,BYTERANGE=…` | yes | in the writer |
| Video representations | master playlist `#EXT-X-STREAM-INF` with `BANDWIDTH`, `CODECS`, `RESOLUTION`, `FRAME-RATE` | yes | in the writer |
| Audio adaptation sets (separate audio) | `#EXT-X-MEDIA:TYPE=AUDIO` in one group, one rendition per language with `LANGUAGE`, `NAME`, `DEFAULT` from `@lang`, `Label`, `Role` | yes; one codec per group, so a second codec (E-AC-3 beside AAC) gets a second group and the video variants are listed once per group | in the writer |
| HLS writer: master and media playlists, `#EXT-X-DISCONTINUITY` and a new `#EXT-X-MAP` between periods, `#EXT-X-ENDLIST` for VOD | (output) | yes | 250 |
| Codec filter: drop representations AVFoundation refuses (`AVURLAsset.isPlayableExtendedMIMEType` [A2]); a stream with no video left says why | (filter) | yes | 60 |
| Text: sideloaded WebVTT file | a subtitle playlist with one segment of the film's length | yes | 40 |
| Text: segmented TTML in fMP4 (`stpp`) | `#EXT-X-MEDIA:TYPE=SUBTITLES` with `CODECS="stpp.ttml.im1t"`; Apple takes IMSC1 in fMP4 [A1] | likely for IMSC1 text profile; EBU-TT-D and image subtitles untested | 40 |
| Text: sideloaded TTML XML file | no HLS form; convert to WebVTT, or hand it to the app's own subtitles ([`2026-11-16-own-subtitles.md`](2026-11-16-own-subtitles.md)) | with a TTML reader | 150 |
| CEA-608 in the video (`Accessibility` scheme `urn:scte:dash:cc:cea-608:2015`) | `#EXT-X-MEDIA:TYPE=CLOSED-CAPTIONS,INSTREAM-ID="CC1"` | yes | 30 |
| Live (`type="dynamic"`): `availabilityStartTime`, `timeShiftBufferDepth`, `suggestedPresentationDelay`, `minimumUpdatePeriod`, `UTCTiming` | a sliding media playlist with `#EXT-X-MEDIA-SEQUENCE` and `#EXT-X-PROGRAM-DATE-TIME`, written again on each reload from a fresh manifest | yes; the sequence numbers must stay stable across reloads (from `$Number$`, or counted from `availabilityStartTime` for `$Time$`) | 250 |
| Multi-period | one media playlist per output variant, with a discontinuity at each period | yes when each period has a similar ladder; ad periods with another ladder need each output variant matched to the nearest representation by height and bandwidth | 200 |
| Dynamic to static (`MPD@type` switch), `Location` | the playlist gains `#EXT-X-ENDLIST` | yes | in live |
| MPD patches, xlink periods, `emsg` and SCTE-35 events, trick-mode sets, low-latency chunks (`availabilityTimeOffset`) | no simple mapping | read the full manifest; skip events and trick modes; play low-latency streams at normal latency | 0 |
| App wiring: a `.mpd` root in `PlaybackLoader.classify`, a `wbmedia-dash-…` playlist kind that names the manifest and the representation, Stream Capture and Video Streams accepting DASH, `StreamProbe` reading length and size from the MPD, a `VideoReason` for "protected" and "codec" | (integration) | yes | 200 |
| Test server: DASH copies of the test film made with ffmpeg's `dash` muxer | (tests) | yes | 150 (Python) |

The total comes to about 2,000 lines of Swift, against 375 for
`PlaylistRewrite` and 1,110 for `PlaybackLoader` today.

### What cannot work

- **Common Encryption with `cenc` (AES-CTR).** Apple's authoring spec
  says `SAMPLE-AES-CTR` "SHALL NOT be used on Apple devices" [A1], and
  AVFoundation has no way to take the keys.
- **Widevine and PlayReady, in either scheme.** Even `cbcs` content
  needs keys from a licence server, which answers only its own CDM. The
  app has FairPlay alone, and a DASH manifest that lists Widevine and
  PlayReady gives the browser no FairPlay key to ask for. W3C ClearKey has
  no documented HLS key format for fMP4 on Apple devices. The converter
  reports a representation with any `ContentProtection` element as
  protected.
- **Codecs the TV refuses**: VP9, AV1, Opus and Vorbis, any WebM
  representation, and `hev1` HEVC. Apple's HLS list has H.264, HEVC,
  Dolby Vision and AV1 for video and AAC, HE-AAC, xHE-AAC, ALAC, FLAC,
  AC-3, E-AC-3 and APAC for audio [A1]; VP9 and Opus are not on it. AV1
  is on it, but the measured TV (Apple TV 4K, second generation) answered
  no for AV1 in `canPlayType` and `decodingInfo`. A DASH ladder often carries H.264
  beside VP9, so the filter keeps the H.264 rungs. `avc3` (in-band
  parameter sets) is unknown and goes on the test list.
- **Rewriting segment bytes.** A `hev1` stream needs its sample entries
  changed, and the loader can only redirect segments. That would take a
  local HTTP server inside the app, which the stream-proxy note rejected
  for other reasons ([`2026-11-15-infuse-stream-proxy.md`](2026-11-15-infuse-stream-proxy.md)).
  The gain is one codec tag, so leave it out.

### Finding the manifest

The converter needs a `.mpd` address, and Stream Capture records only
what the page loaded. dash.js and Shaka check for Media Source before
playback. Part 4 measured what they do then: dash.js gives up before it
requests the manifest, and Shaka hands it to the `<video>` element. Three
sources remain for a page whose player never requests it:

1. Play Stream Address from the phone ([`remote.md`](../remote.md#play-stream-address)),
   where the viewer pastes a `.mpd` address.
2. A `<video>` or `<source>` whose `src` is a `.mpd` (Stream Capture
   already reads `src` attributes).
3. A stand-in `MediaSource` in the page world, so the player goes on and
   fetches the manifest. It could break pages that call `appendBuffer`
   and get nothing back, and it would put a script into the page world.
   Treat it as a separate experiment.

### Options compared

Releases were checked on 2026-12-18. None of the candidates has a
release under seven days old; the newest is dash.js 5.3.0 (2026-11-04),
which the comparison does not use.

| Option | Licence | Maintenance | Fit for the app | Verdict |
| --- | --- | --- | --- | --- |
| **A converter in Swift**, in BrowserCore, answering the loader | the app's MIT | ours | parses with Foundation's `XMLParser`, writes HLS text, tests in Swift Testing like `PlaylistRewrite` | **recommended** |
| videojs `mpd-parser` 1.4.1 (2026-10-29) in `JSContext` | Apache-2.0 | active; the parser behind video.js's DASH support | turns an MPD into HLS-shaped playlist objects, with multi-period and live updates; brings `@xmldom/xmldom` and `@videojs/vhs-utils`, a bundle step, a JavaScript engine on the loader queue, and still needs our `sidx` reader and HLS writer | **runner-up**; its test fixtures are a good corpus to port, with provenance |
| `dash-mpd-rs` 0.21.0 (2026-10-04) | MIT | active | a full parser, but Rust for tvOS is a tier 3 target and would add a toolchain | no |
| GPAC 26.07.0 (2026-07-24) | LGPL-2.1 | active | repackages media; a large C library, and LGPL static linking on tvOS needs relinkable objects | no |
| Shaka Packager 3.9.3 (2026-07-27) | BSD-3-Clause | active | packages from media files, not from a manifest | no |
| Bento4 | GPL-2.0 or commercial | tags up to `v1.6.0-641`; not checked further | packager; licence does not fit an MIT app | no |
| `pydash2hls` 3.0.0 (2025-11-23) | GPL-3.0 | small | Python, GPL | reference only |
| `mpd2m3u8-cloudflare-workers` (last push 2023-08) | MIT | stale | a small TypeScript converter for one server | reference only |
| `MPEGDASHAVPlayerDemo` (last push 2019-11) | none | stale | Swift, an `AVAssetResourceLoaderDelegate` that turns an MPD into HLS for AVPlayer: proof of the approach; one period, VOD only, segments beside the MPD | cannot be copied (no licence) |
| A local HTTP server in the app | n/a | ours | could rewrite segment bytes; opens a port and adds a server for one codec tag | no |

The brief lists the custom-scheme loader as an option. The loader is
where any of the converters would run: it receives the playlist requests,
so it can answer with converted playlists, and it already applies the
Referer, cookie, redirect and mixed-content rules a DASH stream needs.

## 3. Recommendation

Build the Swift converter inside the loader, in phases, after a half-day
measurement says the gate is open. Part 4 is that measurement, and its
updated recommendation replaces this one: Phase 1 alone.

| Phase | Work | Size | Proof |
| --- | --- | --- | --- |
| 0 | Measure, with no app change: (a) in the simulator, open DASH-IF's reference player and Shaka's demo and read Stream Capture's log for a `.mpd`; (b) extend the playlist-schemes probe with a hand-written HLS playlist for `SNE_DASH_SD_CASE1A_REVISED.mpd` whose segments are `#EXT-X-BYTERANGE` ranges reached through the loader's redirect, and check that AVFoundation sends the range to the target | half a day | a note in `docs/research/` with both answers |
| 1 | VOD, one period: the model, `$Number$`, `$Time$`, `SegmentList`, `SegmentBase` with `sidx`, audio groups, WebVTT and CEA-608, the codec filter, the protected refusal, the app wiring | about 1,100 lines, 3 to 4 days | the VOD vectors below play, seek to the middle and list in Video Streams; `cenc` says "protected" |
| 2 | Live: the sliding window, stable sequence numbers, `UTCTiming`, dynamic to static | about 450 lines, 2 days | the livesim2 vectors play for 2 minutes past several manifest reloads, and the end of `stoprel_6` ends playback |
| 3 | Multi-period: matching the ladders, discontinuities, new initialization sections | about 250 lines, 1.5 days | the two-period and multi-content vectors play across each boundary |
| 4 | Text: segmented TTML as IMSC1, sideloaded TTML to WebVTT | about 200 lines, 1 to 2 days | subtitles from the subtitle vectors show in the native player |

In all: about 2,000 lines of Swift and 1,300 of tests, 8 to 10 days of
one agent's work. If Phase 0 finds that real players never fetch the
manifest, ship Phase 1 alone, for Play Stream Address and `<source>`
pages, and park the rest.

Before Phase 1, check the cheaper fix on any DASH-first site the owner
uses: the iPhone agent per site, as `SiteUserAgent` does for YouTube,
may already get an HLS or MP4 copy.

### Test streams

The DASH-IF reference player lists these public test streams [D1]:

| Case | Manifest |
| --- | --- |
| `SegmentTemplate`, `$Number$`, 4K ladder | `https://dash.akamaized.net/akamai/bbb_30fps/bbb_30fps.mpd` |
| `SegmentTimeline`, `$Time$` | `https://dash.akamaized.net/dash264/TestCases/2c/qualcomm/1/MultiResMPEG2.mpd` |
| `SegmentBase`, on-demand profile | `https://dash.akamaized.net/dash264/TestCases/1a/sony/SNE_DASH_SD_CASE1A_REVISED.mpd` |
| `SegmentBase`, hierarchical `sidx` | `https://dash.akamaized.net/dashjs/multi-sidx/upfront/manifest.mpd`, `…/interleaved/manifest.mpd` |
| Two periods, `$Number$` | `https://dash.akamaized.net/dash264/TestCases/5a/nomor/1.mpd` |
| Periods with different content | `https://media.axprod.net/TestVectors/v8-MultiContent/Clear/Manifest.mpd` |
| 5 video, 3 audio, 3 text tracks, H.264 and HEVC | `https://media.axprod.net/TestVectors/Cmaf/clear_1080p_h264/manifest.mpd`, `https://media.axprod.net/TestVectors/H265/clear_cmaf_1080p_h265/manifest.mpd` |
| Live, `$Number$` | `https://livesim2.dashif.org/livesim2/testpic_2s/Manifest.mpd` |
| Live, `$Time$` | `https://livesim2.dashif.org/livesim2/segtimeline_1/testpic_2s/Manifest.mpd` |
| Live, a new period every minute | `https://livesim2.dashif.org/livesim2/periods_60/continuous_1/testpic_2s/Manifest.mpd` |
| Live that ends | `https://livesim2.dashif.org/livesim2/startrel_-20/stoprel_6/testpic_2s/Manifest.mpd` |
| Segmented TTML | `https://livesim2.dashif.org/vod/testpic_2s/multi_subs.mpd` |
| Sideloaded WebVTT | `https://dash.akamaized.net/akamai/test/caption_test/ElephantsDream/elephants_dream_480p_heaac5_1_https.mpd` |
| Sideloaded TTML | `https://livesim2.dashif.org/vod/testpic_2s/ttml_subs.mpd` |
| CEA-608 | `https://livesim2.dashif.org/vod/testpic_2s/cea608.mpd` |
| `cenc`, must say "protected" | `https://media.axprod.net/TestVectors/Dash/protected_dash_1080p_h264_singlekey/manifest.mpd` |

The list has no `SegmentList` stream. The test server can make every
addressing mode from its own test film with ffmpeg 9.1's `dash` muxer, so
UI tests run without the network: `-use_template 0` writes a
`SegmentList`, `-single_file 1` a `SegmentList` of `mediaRange`s in one
file with a `sidx` (measured in part 4; the note said `SegmentBase`),
`-use_timeline 1` a `SegmentTimeline`, and `-media_seg_name` with
`$Time$` the time form. A UI test in `PlaybackHardening` per mode checks
that the native player starts, seeks and reports the expected length.

## 4. Measured 2026-12-18

In the pool simulator WB-Pool-tv2 (Apple TV, tvOS 27.2), with a Debug
build of `cc44dafd` and Check Video Streams on. The probe pages, the
player libraries and the DASH media came from a probe server on the Mac
(`127.0.0.1`), which logged every request with its `Range` and whether it
carried AVFoundation's `X-Playback-Session-Id`. The libraries are the
published npm builds of dash.js 5.3.0 (2026-11-04) and Shaka Player 5.3.8
(2026-12-11), both checked against the registry's SHA-512 and kept out of
the repository. The DASH copy of the test video came from ffmpeg 9.1's
`dash` muxer (`-use_template 1`, video and audio as two adaptation sets).
The pages ran with the app's default agent for a local address (desktop
Safari), and none of them sniffed it.

### Does a DASH player fetch its manifest without Media Source?

Before running them we read how each library loads:

- dash.js 5.3.0: `MediaPlayer.initialize` calls `supportsMediaSource()`
  first and returns when `MediaSource`, `ManagedMediaSource` and
  `WebKitMediaSource` are all missing. The manifest load sits in
  `attachSource`, which then throws "MediaPlayer not initialized!".
- Shaka 5.3.8: `Player.isBrowserSupported()` answers true without Media
  Source when the element plays `application/x-mpegurl`, as WebKit does.
  `load()` takes the type from the `.mpd` extension, and
  `shouldUseSrcEquals_` picks src= mode whenever Media Source is missing,
  so Shaka sets the element's `src` to the manifest.

Each page set up its player the documented way and reported what it saw.
Each row is one page load; "Play Video" is the toolbar's offer pressed
through agent access.

| Page | Requests for the `.mpd` | What the page saw | Play Video |
| --- | --- | --- | --- |
| dash.js: `MediaPlayer().create()`, `initialize(video, mpd, true)` | none | `supportsMediaSource()` false; error event `{"code":23,"message":"mediasource is not supported"}`; `attachSource` threw "MediaPlayer not initialized!"; the element stayed empty | no offer in the toolbar or the page menu |
| Shaka: `isBrowserSupported()`, `attach`, `load(mpd)` | three: `bytes=0-1` and `bytes=0-1777` with AVFoundation's session header (WebKit's media player), and `bytes=0-1445` without it | `isBrowserSupported()` true; `currentSrc` the `.mpd`; media error 4; Shaka error 3016 (`VIDEO_ERROR`); `load()` rejected | offered; through the loader `AVFoundationErrorDomain -11829`, then once without it `-11828`; Can't Play This Video, "Apple TV can't play this video's format." |
| `<video src="….mpd">` | the same three | media error 4; `currentSrc` the `.mpd` | offered; the same failure |
| `<source src="….mpd" type="application/dash+xml">` | none from WebKit: `canPlayType` answers "" and WebKit skips the source | `networkState` 3 (no source), `currentSrc` empty | offered: Play Video reads the source's `src`, the loader fetches the manifest, and the same failure follows |

Play Stream Address, sent over the phone channel with DASH-IF's
`https://dash.akamaized.net/akamai/bbb_30fps/bbb_30fps.mpd`: the log says
`Playing a dash address chosen for the player`; the loader read the first
1 KB (the server answered 200 with the whole manifest), took it for a
file, and AVFoundation failed with `-11829`. The recovery ladder played it
once without the loader (`-11850` twice) and gave up with Can't Play This
Video, "Apple TV can't play this video's format. dash.akamaized.net".

So the converter reaches a page when its player is Shaka (src= mode),
when the page names the `.mpd` in a `<video>` or `<source>`, and through
Play Stream Address. A page on dash.js never requests the manifest, and
Stream Capture sees nothing. Only the Media Source stand-in from "Finding
the manifest" could reach it, and that stays a separate experiment. The
converter must also recognise DASH from the first bytes (`<MPD`), since
the loader read the manifest above as a file; Shaka sends a `HEAD` first
for an address without `.mpd` (read in its source, not measured).

### Does AVFoundation keep a byte range when the loader redirects a segment?

Yes. Three streams, each an HLS master played with Play Video through the
loader. Each segment came to the loader as a `wbmedia-` request, the loader
answered with a redirect to its http(s) address
(`PlaybackLoader.redirect`), and AVFoundation then asked that server for
exactly the playlist's range. No app code changed.

| Stream | Ranges in the playlists | Server log | Played |
| --- | --- | --- | --- |
| ffmpeg single-file fMP4 HLS, picture and sound in one file (`-hls_segment_type fmp4 -hls_flags single_file`) | `#EXT-X-MAP` `1375@0`, four segments such as `191097@1375` | the loader asked for `bytes=0-1374` (no session header); AVFoundation asked for `bytes=1375-192471`, `192472-383323`, `383324-575515`, `575516-693363`, each with its session header | first picture after 1,255 ms; the page got 16.3 s back |
| ffmpeg's DASH `-single_file 1` (a `SegmentList` of `mediaRange`s in one file per track), written as HLS from each segment's `sidx` | video: map `836@0` and four ranges; audio: map `765@0` and eight | run 1: both maps through the loader, all eight audio ranges and three of the four video ranges, each exact; run 2 (`-WBMediaAddressLog YES`): every range | run 1: first picture after 4,326 ms, 22.2 s back; run 2: played to the end (30.0 s) |
| DASH-IF's `SNE_DASH_SD_CASE1A_REVISED.mpd` (on-demand profile, no `SegmentBase`, hierarchical `sidx`), written as HLS with absolute https addresses on the CDN | video 121 ranges, audio 198, from the child `sidx` boxes | the loader fetched both maps (`bytes=0-758` of a 74,762,442-byte file, `bytes=0-625` of 4,757,045) | first picture after 5,192 ms; played 26.5 s; a seek to 300 s from the phone played on to 316.5 s |

In run 1 of the second stream the log has no request for the second video
range (`bytes=118405-235933`), yet the page got 22.2 s back, past that
segment. Run 2 asked for it. We did not find the cause. With the address
log on, the loader's trace shows one `segment` line per range and no
refusal.

A lost range would have shown as a request without `Range` for the whole
file, and the CDN file is 75 MB. Neither stream had one. So the loader
needs no byte serving of its own; the alternative the brief named was not
measured because nothing called for it. The `-12881` limit from
[`2026-12-04-playlist-schemes-probe/`](2026-12-04-playlist-schemes-probe/)
still applies: the loader cannot answer a segment with data, so the
converter names each segment as a range of the representation's file and
lets AVFoundation fetch it.

The time to the first picture grew with separate audio, from 1.3 s to
4.3 and 5.2 s. In those runs AVFoundation waited 2 to 7 s between its
requests for the master, the video playlist and the audio playlist; the
loader logged each answer in the second it was asked. We did not find the
cause, and the TV may differ, so measure it there before counting it as
the converter's cost.

### Kept in the repository

- `/playlist-schemes?kind=byterange` on the test server: the test video
  as single-file fMP4 HLS, picture and sound apart, the shape a converter
  writes for a DASH on-demand stream (`make_hls_byterange`).
- `PlaybackHardening.testByteRangeSegmentsKeepTheirRangesThroughTheRedirect`
  reads the two playlists' ranges and checks that the loader fetched each
  map range and AVFoundation each segment range, that no `.mp4` request
  came without a range, and that the page got its time back.

The dash.js and Shaka pages, the probe server and the `sidx` reader that
wrote the playlists stayed out: they depend on downloaded libraries and
public test vectors, and the table above records what they showed.

### Updated recommendation

Build Phase 1 alone, the VOD converter, and park Phases 2 to 4.

- The segment path works as the loader stands. Phase 1 needs no loader
  change for segments: the `#EXT-X-MAP` range goes through the loader's
  resource path and each segment range through its redirect, as measured.
  What it adds is a DASH kind for the root (by `.mpd` or by `<MPD` in the
  first bytes), the converter, and the wiring. 3 to 4 days stands.
- The converter reaches Shaka pages, pages that name a `.mpd` in their
  markup, and Play Stream Address. Today each of those ends in "Apple TV
  can't play this video's format", so Phase 1 turns a visible failure
  into playback.
- dash.js pages stay out of reach without a Media Source stand-in. Live,
  multi-period and text (Phases 2 to 4, about 5 days) wait until a site
  the owner uses needs them, or until the stand-in experiment shows
  dash.js pages can be reached.
- The cheaper check still comes first: on a DASH-first site, try the
  iPhone agent per site, which may already get an HLS or MP4 copy.

## Sources

- [W1] WebKit, `Source/WTF/wtf/PlatformEnableCocoa.h` (`main`): <https://github.com/WebKit/WebKit/blob/main/Source/WTF/wtf/PlatformEnableCocoa.h>
- [W2] WebKit, `Source/WebCore/Modules/mediasource/ManagedMediaSource.idl` (`main`): <https://github.com/WebKit/WebKit/blob/main/Source/WebCore/Modules/mediasource/ManagedMediaSource.idl>
- [S1] WebKit, "WebKit Features in Safari 17.1": <https://webkit.org/blog/14735/>
- [A1] Apple, "HLS Authoring Specification for Apple Devices": <https://developer.apple.com/documentation/http-live-streaming/hls-authoring-specification-for-apple-devices>
- [A2] Apple, `AVURLAsset.isPlayableExtendedMIMEType(_:)`: <https://developer.apple.com/documentation/avfoundation/avurlasset/isplayableextendedmimetype(_:)>
- [R1] RFC 8216, HTTP Live Streaming (`EXT-X-BYTERANGE`, `EXT-X-MAP`): <https://www.rfc-editor.org/rfc/rfc8216>
- [R2] HTTP Live Streaming 2nd Edition draft (`EXT-X-GAP`): <https://datatracker.ietf.org/doc/draft-pantos-hls-rfc8216bis/>
- [D1] DASH-IF reference player streams, dash.js `samples/dash-if-reference-player/app/data/sources.json`: <https://github.com/Dash-Industry-Forum/dash.js/blob/development/samples/dash-if-reference-player/app/data/sources.json>
- [M1] MediaWiki, Extension:TimedMediaHandler: <https://www.mediawiki.org/wiki/Extension:TimedMediaHandler>
- Libraries: <https://github.com/videojs/mpd-parser>, <https://github.com/emarsden/dash-mpd-rs>, <https://github.com/gpac/gpac>, <https://github.com/shaka-project/shaka-packager>, <https://github.com/axiomatic-systems/Bento4>, <https://github.com/hyugogirubato/pydash2hls>, <https://github.com/ygoto3/mpd2m3u8-cloudflare-workers>, <https://github.com/thmatuza/MPEGDASHAVPlayerDemo>, <https://github.com/Dash-Industry-Forum/livesim2>
