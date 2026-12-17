# C60: close the native player when the video ends

Area: Video. From the new-user walkthrough
([`research/2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md),
finding 5); no row in the comparison's candidates table.

Done on 2026-12-17 as the first option
([`2026-12-17-close-player-at-video-end.md`](../done/2026-12-17-close-player-at-video-end.md)).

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

## The choice (2026-12-17)

What the two sides expect at the end:

- AVKit on tvOS has no setting for it. iOS has
  `exitsFullScreenWhenPlaybackEnds`; tvOS leaves the controller up on its
  last frame, and the app has to dismiss it on `didPlayToEndTime`. The TV
  app closes a single film and goes back to its page.
- The page expects its video to end. A site's next-episode or replay
  screen runs on the video's `ended` event. While the native player is
  open the page's video sits paused under it, so `ended` comes only if
  the page gets its video back at the end.

Options compared:

1. Close the player at the end and hand the end back to the page. The
   page's video goes to its end, stays paused, and fires `ended`; the
   site's own end of film follows. Continue Watching already forgets a
   video closed past 95% (`PlaybackResume.closing`).
2. Leave the player open and bring up the transport bar. tvOS has no
   public call that shows the transport bar, so this needs a fake press
   or our own overlay, and the page never sees the end: a site's next
   episode never starts.
3. AVKit's content proposal ("Up Next", `AVContentProposal`). It needs a
   next item the browser knows before the end; a web page does not offer
   one.

Chosen: option 1, as the TV app does. It closes in Picture in Picture
too. A first build kept the player open when AVKit reported its
transport bar up at the end, for someone who skipped to the end on
purpose; in the simulator AVKit reports the bar up at every natural end,
so that build never closed, and the exception went. The page gets its video paused at the end: `play()` on an ended
video starts it again from 0, so the hand-back does not play it.
