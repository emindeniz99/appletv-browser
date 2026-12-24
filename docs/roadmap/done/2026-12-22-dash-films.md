# DASH films in the native player

Phase 1 of
[`2026-12-18-videos-the-native-player-cannot-take.md`](../../research/2026-12-18-videos-the-native-player-cannot-take.md),
branch `feat/dash-vod`. An unencrypted DASH film of one period plays in the
TV's player. Before, a page that named a `.mpd`, a page on Shaka Player and
Play Stream Address all ended in "Apple TV can't play this video's format".

## What the viewer sees

- Play Video and Play Stream Address play the film: seeking, audio
  tracks, WebVTT subtitles and CEA-608 captions in AVKit's own menus.
- Video Streams lists it with its length and size. Beside an HLS copy of
  the same film there is one row, the HLS one.
- A film the browser cannot convert opens no player. A line says why:
  "Apple TV can't play this live stream's format.", "This video comes in
  several parts, which the player can't join.", "This video is protected,
  so only the site's player can play it.", or the format line.
- A film whose only subtitles are TTML plays, and "This video's subtitles
  are in a format Apple TV can't show." stands over it for 8 s.

## The ways compared

The research note compares the converters (videojs `mpd-parser` in a
`JSContext` is the runner-up; the others fail on licence, toolchain or
size). Decided while building:

| Question | Chosen | Also considered |
| --- | --- | --- |
| Address checks | Write each track with the manifest's addresses and run it through `PlaylistRewrite` | Checking inside the converter: a second copy of the rules to keep in step |
| Reading XML | Foundation's `XMLParser` into a small tree, document types refused | A regular expression reader: smaller, and wrong on the first odd manifest |
| When an index is read | When the player asks for that track | All at once: a request per bitrate before the first picture |
| Where a refusal shows | A toast before the player opens | The player's alert: a black screen first |
| TTML subtitles | Leave them out, play the film, say so | Refusing the film: the viewer loses it for its subtitles |
| DASH beside another stream | HLS, then a whole file, then DASH | DASH before a file: it could replace a file that plays today |

No code was taken from another project.

## The public test streams

Run once by hand on 2026-12-22 in the tvOS 27.2 simulator (Debug build,
over the internet), each sent as Play Stream Address over the phone's
channel. "Starts" is the time from sending the address until the player's
clock passed 4 s; "Middle" the time from the seek until the clock passed
the middle by 4 s, with a screenshot of the right picture there.

| Stream | Starts | Seeks to the middle | In Video Streams |
| --- | --- | --- | --- |
| `bbb_30fps.mpd` (`$Number$`, up to 4K) | yes, 13.3 s | 317 s, 6.9 s; 4K picture | 10:35, 4K |
| `MultiResMPEG2.mpd` (`$Time$`, `r="-1"`) | yes, 6.7 s | 327 s, 8.9 s | 10:54, 720p |
| `SNE_DASH_SD_CASE1A_REVISED.mpd` (no `SegmentBase`, hierarchical `sidx`) | yes, 5.7 s | 298 s, 4.5 s | 9:57, 480p |
| `multi-sidx/upfront` | yes, 6.1 s | 30 s, 4.2 s | left out: exactly a minute long |
| `multi-sidx/interleaved` | yes, 5.7 s | 30 s, 5.7 s | not tried |
| `clear_1080p_h264` (3 audio, 3 WebVTT) | yes, 5.2 s | 367 s, 4.6 s | 12:14, 1080p |
| `clear_cmaf_1080p_h265` (HEVC) | yes, 5.1 s | 367 s, 4.2 s | one row with the H.264 copy: same host and length |
| `cea608.mpd` | yes, 6.9 s | 1,800 s, 4.4 s | 1:00:00, 360p |
| `ttml_subs.mpd`, `multi_subs.mpd` (TTML) | yes, 5.0 and 5.7 s, with the line about subtitles | 1,800 s, 5.9 and 4.2 s | not tried |
| `elephants_dream_480p_heaac5_1_https.mpd` (WebVTT) | **no**: Can't Play This Video, format | | not tried |
| `protected_dash_1080p_h264_singlekey` (`cenc`) | refused, `protected` in the log | | |
| livesim2 `testpic_2s` (live) | refused, the live line on screen | | listed as "Length unknown" |
| `5a/nomor/1.mpd`, `v8-MultiContent/Clear` (several periods) | refused, the parts line on screen | | |

With English subtitles remembered, a WebVTT cue of `clear_1080p_h264`
showed at its time (61 s), and `cea608.mpd` showed its English captions
in step with the picture's clock.

**Why the ElephantsDream stream fails.** Its files put the `tfdt` box
after `trun` in each fragment; ISO/IEC 14496-12 wants it before. macOS
27.2's AVFoundation refuses its picture and its sound as plain HLS too
(`-11829`, `CoreMediaErrorDomain -12848`), and the same segment with the
two boxes swapped opens. The loader can only redirect segments, not change
their bytes, so such files stay out.

## Checked

- BrowserCore: `DashStreamTests` (each way DASH names segments, the
  master playlist, the refusals), `SegmentIndexTests` (`sidx` versions 0
  and 1, both hierarchical layouts, boxes that lie), `DashHostileTests`
  (addresses in seven places of a manifest, labels that try to write
  lines, document types, huge numbers, and 2,000 damaged manifests and
  3,000 damaged indexes from fixed seeds: each is refused or names only
  the loader's own addresses), and the changed `StreamCaptureTests` and
  `StreamChooserTests`.
- `PlaybackHardening` on test page 58 (tvOS 27.2 simulator):
  `testDashFilmsPlaySeekAndEnd` (five manifests of one film),
  `testDashTheBrowserCannotConvertSaysWhy` (live, several periods,
  protected), `testDashSubtitlesThatCannotShowAreTold`,
  `testDashFileAddressesAreRefused`, `testVideoStreamsListsADashFilm`,
  and three older loader and Video Streams tests.

## Left

- The TV: [device checklist](../../device-checklist.md) item 121.
- Parked in the [roadmap](../../ROADMAP.md): live, several periods, TTML,
  and pages on dash.js, which never ask for the manifest.
- A manifest's second and later `BaseURL` (the same files on another
  host) is not used when the first host fails.
- A representation's HDR is not named in the master playlist
  (`VIDEO-RANGE`); no public HDR stream was tried.
- With Check Video Streams off, a manifest whose address does not end in
  `.mpd` still fails with the format line.
- The phone's hint under Play Stream Address named only video files and HLS;
  it names DASH since 2026-12-24.
