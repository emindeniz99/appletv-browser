# Player error recovery: what mature players do, and what we do

Date: 2026-12-13. Status: research and an audit of main at `f9470b1a`,
with agent player-404's branch `fix/native-player-404` (`a79d6164`) read
for what it already covers. No app code changed. The probe, its fault
server and its media script are in
[2026-12-13-player-error-recovery/](2026-12-13-player-error-recovery/).
Every source was read on 2026-12-13; the list is at the end.

[2026-12-13-native-player-loading.md](2026-12-13-native-player-loading.md)
audited the loader layer: our `AVAssetResourceLoader` against Apple's rules,
byte ranges and WebKit's requests. This note covers the layers above and
around it: what the player does once a request, a decoder or the network
has failed, and how hls.js, Shaka, ExoPlayer, ffmpeg, mpv, VLC and other
tvOS browsers recover.

## Summary: the top 8 gaps

Ranked by how often a film or TV site would hit them, times how bad the
result is. "p404" says what player-404 covers.

1. **A stall that never ends.** The native player watches only for
   failure. AVFoundation can sit waiting with no error (the source B bug
   froze at a seek and only a close and reopen fixed it). hls.js, Shaka and
   ExoPlayer all run a stall watchdog. p404: no.
2. **An address that expires mid-film.** The probe's expired segment
   address failed the item at once, with no retry and no fresh playlist,
   and the alert follows. A page whose token renewal sleeps under the player
   ends the same way. AirSurf asks the page for a fresh link and reconnects.
   p404: only the progressive redirector, not HLS.
3. **A network drop longer than about 30 s.** In the probe AVFoundation
   rode out 15 s by itself, gave up 30 s into a 90 s outage, and stayed
   paused after the network came back. ffmpeg and mpv reconnect; Shaka
   restores when the network returns. p404: no.
4. **Playlists and keys fail on the first error.** The loader fetches
   them once, collapses a 503 into a generic error and has no retry. hls.js
   retries a playlist twice and a key eight times. p404: segments only.
5. **One recovery ladder instead of one-off retries.** The player recreates
   its item in two places (another mirror, Play Without Checking) and p404
   adds a third. Mature players share one budgeted policy: retry, then fall
   back, then fail. p404: adds its own counter.
6. **A live stream left behind its window.** Apple's forum reports
   AVPlayer freezing once paused past the window; in the probe a 25 s pause
   resumed from the buffer, 23 s behind and outside the seekable range.
   ExoPlayer and hls.js jump to the live edge. p404: no.
7. **A DRM video handed to the native player.** The loader refuses the
   `skd:` key, the alert is generic and offers nothing, while tvOS WebKit
   has FairPlay EME and might have played it in the page. p404: no.
8. **The alert says the system's words, not the cause.** A codec or
   container Apple TV cannot decode (MKV, VP9, AV1 before the A19, all
   variants disqualified) gets the same "Can't Play This Video" as a
   network error. p404: adds the HTTP status only.

What to do first is under [Order of work](#order-of-work).

## Status

Built on branch `fix/player-recovery` on 2026-12-13; the audit's last
column names the commit for each row. Two changes came from the owner
rather than this audit: the last step plays a video once without the
loader by itself, which replaced Play Without Checking (`1f893256`),
and a byte range whose connection drops before its first byte is asked
for once more (`e8fdec23`). engine.md's Video section, under Recovery
ladder, describes the result. Still open: row 8's variant filter by
`CODECS`, and rows 11 to 19.

## The audit

States: **handled**, **partly**, **missing**, **n/a**. "Inline" is WebKit's
`<video>` in the page, "native" our `AVPlayerViewController`. Paths are
relative to the repository root, at `f9470b1a`. The column before last marks
player-404's branch: **covered**, **part**, or empty; the last names the
commit on `fix/player-recovery` that fixed the row. The tests are
proposals, apart from the probe modes, which exist beside this note.

| # | Failure class | Mature players | Source | Our state (inline / native) | What the viewer sees | Fix | Test that proves it | p404 | Done |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Stall with no error: waiting forever, or the clock runs with no picture | hls.js polls `currentTime` every 100 ms, calls a stall after 1.25 s, nudges up to 3 times, then fails; Shaka skips 0.1 s after 1 s stalled; ExoPlayer fails a stuck live playlist after 3.5 target durations | [H3], [S3], [E4], [AF6] | inline: page's player; native: missing. No `timeControlStatus`, `playbackStalled` or progress watch (`NativeVideoPlayer.swift:261-294`) | A frozen picture; play and pause do nothing; only closing the player helps ([bug](../bugs/2026-12-05-film-source-stalls-after-seek.md)) | A watchdog in BrowserCore: the viewer asked to play and the clock has not moved for 40 s (AVFoundation itself fails a dead network after 30 s, probe below), or `playing` with the clock past the buffered ranges, or the loader seeing the same address asked many times a second: recreate the item at the last position, within the recovery budget (row 5) | Fault server mode `hang` (a segment that sends headers, then nothing); `PlaybackWatchdog` unit tests on a fake clock; a UI test that the player plays on past the hanging segment | | `3c613fc1` |
| 2 | An address that expires: signed segment addresses after a long pause, a token the page renews with script | AirSurf reconnects once with a fresh link from the page (reloads the player frame, takes the new playlist); Shaka retries live streams on HTTP errors | [AS1], [S2] | inline: page's player (it renews its own token while it runs); native: missing. A 401, 403 or 410 from a segment ends in the alert (`NativeVideoPlayer.swift:339-380`); the page sleeps under the player, so its own renewal stops ([bug](../bugs/2026-11-22-player-watchdog-page-stops-reporting.md)) | Can't Play This Video after a pause (probe: `-1102` on the first 403, no retry); Play Without Checking reuses the same dead address (`:483-500`) | First reload the stream from its root address through the loader (fresh playlists), recreate the item at the position; if that fails, ask the page for a fresh address: reload the player frame hidden, take `StreamCapture`'s newest playlist from that frame, as AirSurf does | Fault server mode `expire` (segments answer 403 12 s after the playlist), probe below; a test-server page `/mirrors?bad=expire` with a UI test that pauses 15 s, plays, and plays on | part: the progressive redirector is fetched afresh; HLS segment tokens are not | `0ebd70ab` |
| 3 | Network drop (Wi-Fi lost, router restart): `-1009`, `-1005`, `-1001`, `-1004` | ffmpeg `reconnect` with `reconnect_delay_max` 120 s; mpv turns `reconnect` on with a 7 s cap; Shaka restores disabled variants and retries when the browser is online again; hls.js retries a status 0 only when offline | [F1], [MP1], [S1], [H2] | inline: page's player; native: missing. Any failure goes to the alert | Up to about 30 s: a stall, then playback goes on by itself (probe). Longer: Can't Play This Video (`-1005`), then the page | On a network-class error, wait for the path to come back (`NWPathMonitor`), up to about 60 s with the player showing that it reconnects, then recreate the item at the position | Fault server mode `outage --outage 90`, probe below; UI test against a test-server page that drops connections for 20 s | | `0ebd70ab` |
| 4 | Transient 5xx, 429 or timeout on a playlist, a key or an init section | hls.js: manifest 1 retry, playlist 2, key 8 (linear 1 s, up to 20 s), timeouts retried apart; Shaka: 2 attempts with 1 s backoff and fuzz; ExoPlayer: at least 3 retries, delay (n-1) s up to 5 s | [H1], [H2], [S1], [E1] | native: missing. `fetchWhole` throws on the first non-2xx (`PlaybackLoader.swift:396-413`) and maps every status but 401, 403, 404 and 410 to `badServerResponse` (`:417-422`), so AVFoundation cannot tell a 503 from a bad answer. Off the loader, AVFoundation retries temporary errors itself [V1] | The film does not open, or a live stream stops at a playlist reload | Retry in the loader for playlists, keys and init sections: timeouts, 5xx and 429, two more tries with 1 s and 2 s plus jitter, `Retry-After` up to 10 s (p404's `SegmentRetry` rule); keep 404 and 410 final | Test-server `/mirrors?bad=playlist-503-once` and `key-503-once`; a unit test of the policy | part: `SegmentRetry` is reusable; it covers segments only | `c3251479` |
| 5 | Recovery without a shared budget | hls.js: one error controller decides retry, switch or fatal per error; ExoPlayer: one `LoadErrorHandlingPolicy`; AirSurf: three reconnects, counted again after 180 s of playback | [H1], [E1], [AS1] | native: partly. Three paths recreate the item: another mirror (`NativeVideoPlayer.swift:409-420`), Play Without Checking (`:483-500`), and p404's wait | Works for one cause; two causes in a row are each tried in full | `PlaybackRecovery` in BrowserCore: classify the error (network, expired, server-later, live behind, decoder, media services, refused, other) and return the next step, with one budget per player (3 tries, renewed after 3 minutes of playback) and "Reconnecting…" shown meanwhile | Fault-injection unit tests: a sequence of errors in, the steps out; one UI test per class above | part: p404 adds `maxRetries` for its own path | `3c613fc1` |
| 6 | Live stream behind its window after a pause; live playlist stuck | ExoPlayer: `BEHIND_LIVE_WINDOW`, `seekToDefaultPosition()` and `prepare()`; hls.js: `liveSyncDurationCount` 3, unchanged-playlist error after a set number of reloads; ffmpeg skips segments that expired from the playlist | [E2], [H1], [F2], [AF3] | inline: the hand-back puts the page's live video at its live edge (engine.md, Video); native: missing. Apple's forum reports AVPlayer losing `seekableTimeRanges` and freezing on any seek once paused past the window | After a 25 s pause the probe played on from its buffer, 23 s behind; the forum reports a frozen live picture after longer pauses; a stuck playlist gives Can't Play This Video (`AVErrorContentNotUpdated` -11866) | On play after a pause of a live item, seek to the live edge when the position is before the window; on -11866 or a frozen live item, recreate it at the live edge | Fault server mode `live` with a 25 s pause, probe below; test-server `/live` page with a UI test that pauses 30 s | | `5b664a5d` |
| 7 | DRM (FairPlay) video | hls.js maps key-system errors to variant exclusion or fatal; Shaka has a DRM failure callback. A browser leaves DRM to the page's EME | [H1], [S2] | inline: tvOS WebKit resolves FairPlay key systems ([web platform support](2026-11-15-web-platform-support.md)); native: the rewrite refuses `skd:` (`PlaylistRewrite.swift:253-256`), the loader marks a refusal, so no Play Without Checking; no detection before the hand-off, so When You Start a Video and Select take a DRM video too | Can't Play This Video with no way on; the video would have played in the page | Detect DRM before the hand-off (`video.mediaKeys`, an `encrypted` event, or `skd:` in the rewritten playlist) and leave the video in the page, with one line saying why | A test-server page with an `skd:` key and a stand-in `mediaKeys`; UI test: Open the Native Player leaves it in the page | | `51258b9a` |
| 8 | Codec or container Apple TV cannot decode: MKV, WebM/VP9, AV1 before the A19, `hev1` HEVC, HDCP-limited variants (`-11828`, `-11829`, `-11833`, `-12880`, `-15517`) | hls.js penalises a variant on a codec error and tries another; Shaka disables the stream; Apple's spec asks for `CODECS` so a player can skip what it cannot decode | [H1], [S2], [AP3], [AF4], [AF5] | inline: WebKit says `canPlayType` "" for AV1, VP9 in WebM and `hev1` on the TV (engine.md, Video); native: partly. The alert shows the system's text (`NativeVideoPlayer.swift:426-477`); Open in Infuse when installed | "Can't Play This Video: Cannot Open", as for a network error | Name the cause: "Apple TV can't decode this video's format" with the codec when the error carries `AVErrorMediaSubTypeKey`; offer Infuse; in the rewrite, leave out variants whose `CODECS` fail `AVURLAsset.isPlayableExtendedMIMEType` when a playable one remains | Test-server MKV, WebM and an `hev1` stream; a unit test of the variant filter; a UI test for the message | part: the alert gains the HTTP status | part, `3906c360`: the message and Play in the Page; no variant filter |
| 9 | Media services reset (`-11819`), decoder busy (`-11839`) | Apple's engineer: `-11819` means a media helper crashed; the advice for audio objects is to rebuild them; a tvOS developer recreated the player and item | [AF1], [AF2] | native: missing. No `mediaServicesWereResetNotification` observer; the item's failure goes to the alert | Can't Play This Video, rare | On `-11819` or the notification, a new `AVPlayer` and item at the position, once; on `-11839` one retry after 1 s | Hard to provoke; a unit test of the classification | | `3c613fc1` |
| 10 | Redundant variants and pathways | AVFoundation tries backup variants first and switches back later; hls.js moves to another pathway on a host's errors without a steering server | [V1], [H5], [AP3] | native: partly. The rewrite keeps duplicate variants and `PATHWAY-ID` and drops `EXT-X-CONTENT-STEERING` (`PlaylistRewrite.swift:205-207`); the loader fails a variant playlist with a generic error | Probe below: AVFoundation failed over in both forms with no stall, directly against the server | Keep the status in the loader's error (row 4) so AVFoundation can tell temporary from permanent | Probe modes `redundant` and `pathway` through the loader on tvOS | | `c3251479` |
| 11 | One dead segment in a single-variant stream | ffmpeg skips it (`seg_max_retry` 0); hls.js switches variant or treats `EXT-X-GAP` as a hole to jump | [F2], [H1] | native: handled by AVFoundation in the probe (it skipped a 404 segment and played on); not measured through the loader, where `/mirrors?bad=404` failed at v0.5.1 | A 2 s jump | None until the loader case is measured; do not inject `EXT-X-GAP`: the probe's VOD with one never started | Probe mode `dead` through the loader on tvOS | part: mirrors, when the stream has them | |
| 12 | Audio interruption and route change | AVPlayer pauses on an interruption; resuming is the app's job (`shouldResume`) | [AF7] | native: partly. Interruptions are logged only (`PageMediaCenter.swift:92-108`) | The film stays paused after the interruption | On the interruption's end with `shouldResume`, play again if the player was playing | UI test hard; a unit test of the rule | | |
| 13 | Web content process ended while a page video plays | Browsers reload; none restores the video's time | (engine.md, crash recovery) | inline: partly. The tab reloads and keeps the scroll position (`BrowserTab.swift:2286-2311`), not the video's time | The page reloads; the film starts over in the page | Remember the playing video's time from the page's reports and seek it after the reload, once | Simulator: kill the web content process on `/video` | | |
| 14 | A page subtitle file fails | hls.js: subtitle errors never fatal; Shaka: `ignoreTextStreamFailures` (false by default) | [H1], [S2] | native: handled. "Subtitles could not be loaded" for 3 s (`NativeVideoPlayer.swift:791-799`), playback goes on; no retry | A short notice | A second try after 2 s | Existing subtitle tests plus a 503-once track | | |
| 15 | The page swaps its source mid-play (next episode, its own server switch) | AirSurf takes a fresh link from the page on failure | [AS1] | native: missing; the player keeps the first address. The hand-back finds a replaced video (engine.md, Video) | The old source plays on, or fails | Covered by row 2's fresh link | With row 2 | | `0ebd70ab` |
| 16 | Ads in the stream: discontinuities, interstitials, ad segments on another host | Apple's spec marks ad breaks with `EXT-X-DISCONTINUITY`; hls.js and Shaka handle them as content | [AP3] | native: handled for discontinuities (AVFoundation); interstitials are left out of the rewrite (`PlaylistRewrite.swift:208-215`), so the ad is skipped; an ad segment host that fails is row 11 | The film plays without the interstitial ad | None | None | | |
| 17 | Memory | hls.js caps the forward buffer at 30 s and 60 MB; Shaka buffers 10 s ahead, 30 s behind | [H4], [S2] | native: system default `preferredForwardBufferDuration`; idle tabs are freed on a memory warning (`BrowserViewController.swift:663-674`) | Not seen | None until a TV log shows the player near the limit | Device checklist | | |
| 18 | Errors of the page's own `<video>` | hls.js and Shaka recover inside the page, but tvOS WebKit has no Media Source, so neither runs here | engine.md, Video | inline: missing. The video bridge does not listen for `error` (`PageScripts.swift:526`) | The page's own error message, if any | Log the media error code without the address, and offer Play Video when the native player has an address for it | A test-server page whose video fails; UI test that Play Video is offered | | |
| 19 | HDR and frame-rate switching | AVKit applies the item's display criteria | [AP3] | native: handled (`NativeVideoPlayer.swift:225`); a stream without `FRAME-RATE` or `VIDEO-RANGE` gives AVKit nothing to match | A second of black at a mode switch | None | A device check with a 24p and an HDR stream | | |

Player-404 covers these in full, all from the loading note: mirror failover and
the status in the alert (on main), a lone host's 429 or 503 with
`Retry-After` up to 10 s, the counted token and the short-lived redirect
target, the Referer and cookie dropped on a cross-host hop, and the seek
fuzz test (on its branch). The brief also names short answers and the
length and range flags; those commits were not on the branch at `a79d6164`.

## Order of work

1. **One recovery ladder with a stall watchdog** (rows 1, 5, 9). Move the
   decision out of `NativeVideoPlayer` into `PlaybackRecovery` in
   BrowserCore: error in, step out, one budget. Its first steps reuse what
   exists: recreate the item at the position (as `playOnWithOtherHosts`
   does). The watchdog feeds the same ladder. This is the base for 2, 3 and
   6, and it fixes the one class that leaves the viewer with no way on.
2. **Network and expiry** (rows 2, 3). Wait for the path, then recreate;
   on 401, 403 or 410 from a segment, reload from the root through the
   loader, then ask the page for a fresh link. The page part needs the
   player frame reloaded while the native player plays; measure what that
   costs on the TV before building it.
3. **Retries in the loader for playlists and keys** (row 4), with the
   status kept in the error. Small, and it removes a failure at open.
4. **Live edge** (row 6), **DRM detection** (row 7) and **cause-specific
   messages** (row 8), each small once the ladder classifies errors.

## How the mature players do it

### hls.js

Every load has a policy per request type, with separate rules for a
timeout and for an error [H1]:

| Request | Timeout retries | Error retries | Delay |
| --- | --- | --- | --- |
| Manifest | 2, no delay | 1 | 1 s, doubling to 8 s |
| Media playlist | 2, no delay | 2 | 1 s, doubling to 8 s |
| Segment | 4, no delay | 6 | 1 s, doubling to 8 s |
| Key | 1 | 8 | 1 s, linear, up to 20 s |

`shouldRetry` retries a timeout always, a 5xx, and a status 0 only when
`navigator.onLine` is false; it never retries a 4xx, 429 included [H2]. A
4xx goes to the error controller instead, which sends the variant to a
penalty box and switches to another variant, or, when no variant is left
on that host, moves every alternate on the host (`MoveAllAlternatesMatchingHost`):
the pathway or redundant-stream failover [H5]. An error becomes fatal only
when nothing is left to switch to.

The gap controller polls every 100 ms. A playhead that has not moved for
1.25 s (`detectStallWithCurrentTimeMs`), or a `waiting` event, is a stall.
It skips holes larger than `maxBufferHole` (0.1 s), jumps a start gap of up
to 2 s, nudges the time forward by 0.1 s, 0.2 s, 0.3 s, and after
`nudgeMaxRetry` (3) reports a fatal `BUFFER_STALLED_ERROR` [H3]. For a
fatal media error, `recoverMediaError()` rebuilds the Media Source and
restarts from the last position; the API notes warn that restarting a
failed network load at once "could cause loop loading" [H1].

hls.js handles content steering: on a host's errors it penalises that
pathway and moves to the next even without a steering server, taking the
order from the variants' `PATHWAY-ID` [H5].

None of it runs on the Apple TV: tvOS WebKit has no Media Source, so a
site's hls.js hands the playlist to `<video>` and AVFoundation does the work
(engine.md, Video).

### Shaka Player

Default retry parameters: 2 attempts, 1 s base delay, factor 2, fuzz ±50 %,
30 s timeout, 5 s stall timeout [S1]. On a network error other than a
timeout the streaming engine disables the failing stream for
`maxDisabledTime` (30 s) and switches; a missing segment marked as a gap
disables it for 1 s [S2]. `disableStream` refuses while
`navigator.onLine` is false, so going offline does not burn every variant,
and coming back online restores them and retries. The default failure
callback retries live streams after 1 s on an HTTP error and 0.1 s after a
timeout; a VOD failure is fatal [S2]. Stall detection: on by default,
1 s threshold, a 0.1 s skip; gaps under 0.5 s are jumped every 0.25 s
[S3].

### ExoPlayer / Media3

`DefaultLoadErrorHandlingPolicy` retries at least 3 times (6 for a
progressive live stream), waiting (n−1) seconds up to 5 s, and never
retries a parser error, a `FileNotFoundException`, a cleartext refusal or a
read past the end [E1]. A 403, 404, 410, 416, 500 or 503 makes the resource
eligible for fallback: a location (another CDN, excluded 5 minutes) when
one exists, else a track (another variant, excluded 60 s) [E1]. The HLS
playlist tracker throws `PlaylistStuckException` when a live playlist has
not changed for 3.5 target durations, and `PlaylistResetException` when its
media sequence goes backwards [E4]. A position that falls behind the live
window fails with `ERROR_CODE_BEHIND_LIVE_WINDOW`; the documented recovery
is `seekToDefaultPosition()` then `prepare()` [E2]. The HTTP data source
follows at most 20 redirects and refuses one that changes the protocol
unless `allowCrossProtocolRedirects` is set [E3].

### ffmpeg, mpv and VLC

ffmpeg's HTTP protocol has `reconnect` (off by default), `reconnect_streamed`,
`reconnect_at_eof`, `reconnect_on_network_error`, `reconnect_on_http_error`
(a list of statuses, `4xx` and `5xx` allowed), `reconnect_delay_max` (120 s),
`reconnect_delay_total_max` (256 s), `reconnect_max_retries` (unset) and
`respect_retry_after` (on) [F1]. Its HLS demuxer skips a segment that fails
after `seg_max_retry` tries (0 by default, so at once), skips ahead past
segments that expired from a live playlist, and reloads a playlist without
new segments up to 1000 times (`m3u8_hold_counters`) [F2]. mpv, which plays
through ffmpeg, sets `reconnect=1` and `reconnect_delay_max=7` for every
network stream [MP1]. VLC has `--http-reconnect`, off by default, and its
forum has reports of it giving up on streams that drop for minutes [VL1].

Infuse on the Apple TV: its forum has reports that it rarely recovers when
the bitrate outruns the network and stalls before an error [IN1]; nothing
public describes a reconnect strategy.

### AVFoundation itself

From WWDC17 514 [V1]: AVPlayer treats a 404 as temporary (it switches or
retries for a while) and a 410 as permanent (switch only, no retry). It
tries backup variants before switching down, and switches back up later.
`EXT-X-GAP` marks a temporary hole. The item fails only when no usable
variant is left and the buffer has played out. The talk asks apps to observe `status`,
`failedToPlayToEndTime` and the error log, and to show meaningful messages.
It names `AVErrorContentIsUnavailable`, `AVErrorNoLongerPlayable`,
`AVErrorFailedToParse` and `AVErrorContentNotUpdated`.

The tvOS 27.2 SDK has the signals a watchdog needs: `timeControlStatus`
with `reasonForWaitingToPlay`, `AVPlayerItemPlaybackStalledNotification`,
`isPlaybackLikelyToKeepUp`, `isPlaybackBufferEmpty`,
`AVPlayerItemNewErrorLogEntryNotification`, `seekableTimeRanges`,
`canUseNetworkResourcesForLiveStreamingWhilePaused`, and
`AVPlayerRateDidChangeNotification` with a reason (an interruption, the
live edge reached) [AF6]. `errorLog()` and `accessLog()` are deprecated in
tvOS 27 in favour of `fetchErrorLog`/`fetchAccessLog` with a completion
handler; `NativeVideoPlayer` uses the old calls (`:361`, `:367`, `:394`).

Apple's forum has three reports that bear on a watchdog: an item that keeps
its clock running and says `playing` and "likely to keep up" after the
network went during a seek, with the failure only in the error log [AF8];
a live item that loses its seekable range once paused past the window [AF3];
and a freeze when a seek follows `replaceCurrentItem` at once [AF9]. The
first two mean `timeControlStatus` alone cannot find every stall: compare
the clock with the buffered ranges too.

Error codes: the SDK's `AVError.h` lists the -118xx family [AF4]. Apple
documents no list of `CoreMediaErrorDomain` codes; its forum answers name
-12880 (every variant disqualified) and -15517 (codecs the device does not
support) [AF5]. The probe below saw -12938 carrying "HTTP 404" and -12865
for a gap.

### Other tvOS browsers

AirSurf (MIT, `dd8ae93`) reconnects a stream that broke after it had played:
three tries, 2 s times the attempt number apart, counted again after
180 s; the first try reloads the player's frame in the page and waits for
a new HLS address from that frame, then resumes at the same position with
the chosen audio and subtitles [AS1]. AirSurf is MIT, but its layout
follows unlicensed code, so `docs/SOURCES.md` asks for a check file by
file; this note takes the idea, not code. The other browsers in
`docs/SOURCES.md` were not read again for this note.

## The probe

`probe.swift` plays an address with AVPlayer and prints, each second, the
clock, `timeControlStatus` and its reason, the item's status, the seekable
range, and every error log entry. `fault_server.py` serves a 40 s VOD of
2 s segments (made by `make_media.sh`) with one fault per path, on
127.0.0.1. The probe plays the address directly, with no resource loader,
so it shows AVFoundation's own behaviour, not ours. It ran on macOS 27.2.1
first.

```sh
sh docs/research/2026-12-13-player-error-recovery/make_media.sh <media-dir>
python3 -I docs/research/2026-12-13-player-error-recovery/fault_server.py --media <media-dir> --port 8491
swiftc -O docs/research/2026-12-13-player-error-recovery/probe.swift -o <dir>/probe
<dir>/probe http://127.0.0.1:8491/dead/index.m3u8 40
```

The same binary, built for the simulator, ran in a tvOS 27.2 simulator
(`xcrun simctl spawn <udid> probe …`, claimed from the pool) for every mode
except `gap8` and the 90 s outage. Where both ran, the tvOS simulator and
macOS agreed to the second. `/outage` and `/expire` pace their segments
(segment n not before (n − 4) × 2 s), so the player keeps fetching while it
plays, as it does over a real network.

| Mode | What the server does | What AVPlayer did (macOS and tvOS simulator) |
| --- | --- | --- |
| `ok` | Plain VOD | Played. |
| `dead` | Segment 5 answers 404 | One `-12938` "HTTP 404" in the error log at once, no retry of that segment; played on through the hole; seekable range shrank from 0-40 to 0-38. No failure. |
| `gap`, `gap8` | As `dead`, with `#EXT-X-GAP` on segment 5 (playlist version 3, then 8) | `failedToPlayToEnd` `-12865` at 0.2 s; the item stays `ready` but never starts (clock at 0 for the whole run). |
| `redundant` | Two variants at the same bandwidth; variant A's segments from 3 on answer 404 | One `-12938` on A's segment 3, then B's playlist and every later segment from B; no stall. |
| `pathway` | As `redundant`, with `PATHWAY-ID` A and B and no steering tag | Same as `redundant`: AVFoundation moved to B. |
| `outage` | Connections dropped for 15 s | `-1005` in the error log five times over 10 s, `playbackStalled` at 16 s, waiting 7 s, then played on by itself when segments came back. No failure. |
| `outage --outage 90` (macOS only) | Connections dropped for 90 s | The same until 38 s, then `failedToPlayToEnd` `-1005`, 30 s after the first dropped request. The player stays paused after the server comes back at 98 s and never asks again. |
| `expire` with a pause from 6 s to 20 s | Segment addresses answer 403 once 12 s have passed since the playlist | Segment 10 answered 403 while paused; `failedToPlayToEnd` `-1102` at 12 s with no retry and no new playlist; the item stays `ready`. After play, `waiting` for the rest of the run, no further request. |
| `live` with a pause from 6 s to 31 s | Live window of four 2 s segments, one new every 2 s | AVPlayer kept fetching the playlist and a segment every 2 s through the pause, resumed from its buffer 23 s behind the live edge with `currentTime` outside `seekableTimeRanges`, and played on. No freeze in this window. |

What this changes in the audit:

- **A permanently missing segment is not a gap to fix** (row 11) as long
  as AVFoundation fetches it itself: it skips the segment. Do not inject
  `EXT-X-GAP` into a rewritten playlist: AVFoundation refused a VOD with one
  outright. What the loader does with a 404 on a segment it redirects is
  still unmeasured.
- **Redundant variants and pathways fail over without help** (row 10). The
  loader must not turn such a playlist into a refusal.
- **A network drop is fatal after about 30 s** (row 3) and AVFoundation does
  not come back by itself, so the player has to: wait for the network, then
  recreate the item at the position.
- **An expired segment address fails at once, with no retry and no fresh
  playlist** (row 2). `failedToPlayToEnd` fires while paused; the native
  player turns that into the alert. A fresh playlist from the root, then a
  fresh address from the page, is the only way on.
- **`failedToPlayToEnd` leaves the item `ready`**. The probe saw it in four
  modes (`gap`, outage 90 s, `expire`), with no change of `status`. A player
  that only watches `status` misses all of them; ours watches both
  (`NativeVideoPlayer.swift:264-286`).
- **A 25 s live pause did not freeze**: AVPlayer kept loading while
  paused. Apple's forum report of a freeze [AF3] concerns a longer pause
  past the window; the probe did not reach the buffer limit, so row 6 stays
  open but lower.

## Not verified

- Every probe result on the TV and through the loader. The loader answers
  segments with a redirect, which may change how AVFoundation treats their
  failures: `/mirrors?bad=404` failed at v0.5.1 where the probe's dead
  segment played on.
- The 30 s limit through a network drop on the TV itself. The 90 s
  outage ran on macOS only; the simulator shares the TV's AVFoundation
  version but not its build or its network stack.
- A live pause longer than the player's buffer.
- What reloading the player frame costs while the native player plays,
  and whether the page renews its token while suspended under the player.
- Whether WebKit's content blockers stop ad segments of a stream played in
  the page, which would stall it there.

## Sources

Read on 2026-12-13.

- [H1] hls.js, `docs/API.md` (load policies, stall settings, fatal error recovery): <https://github.com/video-dev/hls.js/blob/master/docs/API.md>
- [H2] hls.js, `src/utils/error-helper.ts` (`shouldRetry`, `retryForHttpStatus`): <https://github.com/video-dev/hls.js/blob/master/src/utils/error-helper.ts>
- [H3] hls.js, `src/controller/gap-controller.ts`: <https://github.com/video-dev/hls.js/blob/master/src/controller/gap-controller.ts>
- [H4] hls.js, `src/config.ts` (buffer defaults): <https://github.com/video-dev/hls.js/blob/master/src/config.ts>
- [H5] hls.js, `src/controller/error-controller.ts` and `content-steering-controller.ts`: <https://github.com/video-dev/hls.js/blob/master/src/controller/error-controller.ts>, <https://github.com/video-dev/hls.js/blob/master/src/controller/content-steering-controller.ts>
- [S1] Shaka Player, `lib/net/backoff.js` (default retry parameters): <https://github.com/shaka-project/shaka-player/blob/main/lib/net/backoff.js>
- [S2] Shaka Player, `lib/player.js` (`defaultStreamingFailureCallback_`, `disableStream`), `lib/media/streaming_engine.js` (`getDisabledTime_`), `lib/util/player_configuration.js`: <https://github.com/shaka-project/shaka-player/blob/main/lib/player.js>, <https://github.com/shaka-project/shaka-player/blob/main/lib/media/streaming_engine.js>, <https://github.com/shaka-project/shaka-player/blob/main/lib/util/player_configuration.js>
- [S3] Shaka Player, `lib/media/gap_jumping_controller.js` and the streaming defaults (`stallEnabled`, `stallThreshold`, `stallSkip`, `gapDetectionThreshold`, `gapJumpTimerTime`): <https://github.com/shaka-project/shaka-player/blob/main/lib/media/gap_jumping_controller.js>
- [E1] Media3, `DefaultLoadErrorHandlingPolicy.java`: <https://github.com/androidx/media/blob/release/libraries/exoplayer/src/main/java/androidx/media3/exoplayer/upstream/DefaultLoadErrorHandlingPolicy.java>
- [E2] Android developers, "Live streaming" (BehindLiveWindowException): <https://developer.android.com/media/media3/exoplayer/live-streaming>
- [E3] Media3, `DefaultHttpDataSource.java`: <https://github.com/androidx/media/blob/release/libraries/datasource/src/main/java/androidx/media3/datasource/DefaultHttpDataSource.java>
- [E4] Media3, `DefaultHlsPlaylistTracker.java`: <https://github.com/androidx/media/blob/release/libraries/exoplayer_hls/src/main/java/androidx/media3/exoplayer/hls/playlist/DefaultHlsPlaylistTracker.java>
- [F1] ffmpeg protocols, HTTP options: <https://ffmpeg.org/ffmpeg-protocols.html#http>; defaults in `libavformat/http.c`: <https://github.com/FFmpeg/FFmpeg/blob/master/libavformat/http.c>
- [F2] ffmpeg, `libavformat/hls.c` (`seg_max_retry`, expired segments, `m3u8_hold_counters`): <https://github.com/FFmpeg/FFmpeg/blob/master/libavformat/hls.c>
- [MP1] mpv, `stream/stream_lavf.c`: <https://github.com/mpv-player/mpv/blob/master/stream/stream_lavf.c>
- [VL1] VLC forum, "VLC fails to reconnect": <https://forum.videolan.org/viewtopic.php?p=432977>; the option's description: <https://pub.dev/documentation/flutter_vlc_player/6.0.5/flutter_vlc_player/VlcHttpOptions/httpReconnect.html>
- [IN1] Infuse community, "Please test the network/playback stack against throttled network": <https://community.firecore.com/t/please-test-the-network-playback-stack-against-throttled-network/59768>
- [AS1] AirSurf `dd8ae93`, `AirSurf/BrowserPlayerViewController.m` (`shouldReconnect`, `restartItemAfterDelay:askingForFreshStream:`) and `BrowserVideoPlaybackCoordinator.m` (`fetchFreshStreamInWebView:`): <https://github.com/vlad-chibisov/AirSurf/tree/dd8ae93>
- [V1] WWDC17 514, "Error Handling Best Practices for HLS": <https://developer.apple.com/videos/play/wwdc2017/514/>
- [V2] WWDC21 10141, "Improve global streaming availability with HLS Content Steering": <https://developer.apple.com/videos/play/wwdc2021/10141/>
- [AP3] Apple, "HLS Authoring Specification for Apple Devices" (1.10 `hvc1`, 6.x I-frames, 8.11-8.13 live and discontinuities, 9.1 `CODECS`, 10.2 failover): <https://developer.apple.com/documentation/http-live-streaming/hls-authoring-specification-for-apple-devices>
- [AF1] Apple forums 695621, `-11819` after a media services reset: <https://developer.apple.com/forums/thread/695621>; Apple, `mediaServicesWereResetNotification`: <https://developer.apple.com/documentation/avfaudio/avaudiosession/mediaserviceswereresetnotification>
- [AF2] Apple forums 700853, recreating AVPlayer and its item on tvOS: <https://developer.apple.com/forums/thread/700853>
- [AF3] Apple forums 737958, the seekable range lost behind a live window: <https://developer.apple.com/forums/thread/737958>
- [AF4] tvOS 27.2 SDK, `AVFoundation.framework/Headers/AVError.h` (Xcode 27.2)
- [AF5] Apple forums 815426 (-12880) and 757536 (-15517): <https://developer.apple.com/forums/thread/815426>, <https://developer.apple.com/forums/thread/757536>
- [AF6] tvOS 27.2 SDK, `AVPlayer.h` and `AVPlayerItem.h` (Xcode 27.2)
- [AF7] Apple, `AVAudioSession.interruptionNotification`: <https://developer.apple.com/documentation/avfaudio/avaudiosession/interruptionnotification>
- [AF8] Apple forums 689704, no failure on a connection loss after a seek: <https://developer.apple.com/forums/thread/689704>
- [AF9] Apple forums 784128, a freeze after `replaceCurrentItem` and an immediate seek: <https://developer.apple.com/forums/thread/784128>
- [CD1] Apple TV 4K AV1 hardware decoding from the A19 (fourth generation, 2026): <https://www.newscaststudio.com/2026/10/13/apple-tv-4k-gen-4/>; the A15's lack of it: <https://forums.plex.tv/t/av1-support-on-apple-tv-4k-any-generation-infuse-supports-it/933053>
- [CD2] ffmpeg trac 7480, Apple and the `hvc1` tag in HLS: <https://trac.ffmpeg.org/ticket/7480>
