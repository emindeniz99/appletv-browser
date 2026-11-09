# Subtitles a page made itself did not reach the native player

Status: fixed (fdf8c97)

Found while comparing how jacknjill's Nebula branch reads subtitles (the
video's `TextTrack` cues) with how the browser did (item 4b of the playback
ideas, C14 in
[`research/2026-11-08-comparison.md`](../research/2026-11-08-comparison.md)).

Cause: the page script sent cues only for a track without a file, and the
browser fetched each `<track>` file itself. A file the page built in script
has a `blob:` address, which exists only inside the page: it was neither
fetched nor sent, so the track was not even offered, while WebKit held its
cues. Reproduced by `PlaybackHardening.testBlobSubtitlesShowInTheNativePlayer`
on `/script-cues`: no "Blob line one" in the player before the fix.

Fixed in the commit that adds `PageTextTrack.collect`: the cues WebKit has
loaded are sent for every track (a `<track>` once its `readyState` is 2),
and a file is fetched only for a track without them. Reading stops after
250 ms for all tracks together, so a heavy page does not hold Play Video
up ([`engine.md`](../engine.md#video)).
