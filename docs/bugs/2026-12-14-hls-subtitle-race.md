# A stream's own subtitles lost to WebKit's copy of them

Status: fixed (b7317cae)

`PlaybackHardening.testHLSSubtitleRenditionWithIPhoneFullScreen` failed
about half the time on main after 8686e6e4 (Full Screen Like an iPhone):
once in two runs of unmodified main, and once in the recovery branch's
full run. The test opens `/wk-fullscreen?src=hls`, an HLS stream with an
English subtitle rendition (`DEFAULT=YES,AUTOSELECT=YES`), with English
remembered for a stream's own subtitles (`PlayerChoices`), and waits for
the player to ask for the subtitle playlist.

## What the page held

The probe page now reports each text track to `/test-state`
(`wk-fullscreen`). In the simulator (tvOS 27.2, 2026-12-14), WebKit's own
player in the page had already shown the rendition before Play Video:

```text
subtitles:English:en:showing:1:id=0:noel
```

That is kind, label, language, mode, cue count, `id`, and whether a
`<track>` owns it. WebKit built the track from the stream, showed it and
loaded its one cue. No `<track>` element owns it, and its `id` is `"0"`.
WebKit gives an in-band track a numeric `id`; a track a script adds with
`addTextTrack` has an empty one, and a `<track>` element's track takes the
element's `id` attribute.

## The cause

`PageVideo.subtitleTracks` listed every subtitles or captions track with a
file or cues. Once WebKit had loaded the cue, the stream's own rendition
appeared there as a page subtitle, shown by the page. The native player
then had page subtitles, and it applies the remembered stream subtitles
only to a video without them (`applyRememberedTracks`). AVFoundation never
selected the stream's English option, so the browser's loader never
fetched `subtitles.m3u8`. The player drew WebKit's copy of the cues
instead, from our Subtitles menu.

The diagnosis handed over (the rule "a track the page shows wins" in
`startingSubtitles`) was close: that rule did pick WebKit's track, but the
gate that skipped the stream's rendition is the `subtitles.isEmpty` check
in `NativeVideoPlayer`, which predates 8686e6e4.

Whether WebKit got there first decided the run. When it had not, the
track had no cues, the player listed no page subtitles, and the stream's
English loaded. The old test also passed when WebKit's own request for
the subtitle file landed after the test cleared the server's request
list: it waited for any request for the subtitle file, WebKit's included.
Both baseline runs of 2026-12-14 failed.

## The fix

A track WebKit built from the media is no page track. `PageTextTrack.collect`
marks one that no `<track>` owns and that has a non-empty `id`
(`isFromMedia`) and skips reading its cues. `PageVideo.subtitleTracks`
leaves it out, so it never counts as a track the page shows, never takes
an index in the begin-event choice, and never hides the stream's rendition
from the remembered choice. The player plays that rendition through
AVFoundation, where AVKit's own menu offers it.

What it costs: a viewer who turned on an HLS stream's subtitles in the
page no longer gets them carried into the player as a page track. The
stream's option then starts as AVFoundation chooses it (the stream's
`DEFAULT` and `AUTOSELECT`, the system's caption settings), or as the
remembered choice says.

## Tests

- `MediaBuiltTrackTests` (BrowserCore): with WebKit's track present and
  shown, the page's subtitles and the starting choice ignore it.
- `SubtitleCuesTests.mediaBuiltTrack`: `collect` marks the track as
  measured, and not a script track or a `<track>` with an `id`.
- `testHLSSubtitleRenditionWithIPhoneFullScreen` now waits until WebKit
  has shown the rendition with its cue, which forces the losing side of
  the race, and accepts only a subtitle playlist request without
  AVFoundation's session header, which is the browser's loader. It failed
  against the unfixed app and passed five runs in a row with the fix.
- `testHLSSubtitleRenditionBeforeWebKitLoadsIt` forces the other side:
  `&webkit-subs=refuse` refuses the subtitle playlist to WebKit's own
  player, so the page's track has no cue when the player opens.
