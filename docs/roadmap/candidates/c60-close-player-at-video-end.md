# C60: close the native player when the video ends

Area: Video. From the new-user walkthrough
([`research/2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md),
finding 5); no row in the comparison's candidates table.

**What tripped.** Apple's HLS example trailer (1 min 38 s) played to its
end in the native player. The screen then stayed black with no controls
until a press showed the transport bar at 01:38. Back then returned to
the page. Someone who looked away sees a black TV and has to guess that
Back is the way out.

`NativeVideoPlayer` watches `failedToPlayToEndTime` but not
`didPlayToEndTime`.

**Options.**

- At the end, close the player and return to the page, as the TV app
  does for a single video.
- At the end, show the transport bar so the end is visible, and leave the
  player open.

Continue Watching should drop or mark a video that played to its end
either way.

Effort XS to S. Risk low; a playlist or a site's next-episode flow would
want the first option.
