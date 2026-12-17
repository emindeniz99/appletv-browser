# The native player closes at the video's end (C60)

A video that played to its end in the native player left a black screen
with no controls until a press brought up the transport bar
([`2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md),
finding 5). AVKit on tvOS does not close by itself, and the player
watched `failedToPlayToEndTime` but not `didPlayToEndTime`. The choice
between closing and staying open is in
[`c60-close-player-at-video-end.md`](../candidates/c60-close-player-at-video-end.md).

- At `didPlayToEndTime` the player closes, full screen or in Picture in
  Picture, as the TV app does for a single film
  (`NativePlayerSession.Event.playedToEnd`). The log says
  `Native player ended by the browser: playedToEnd`.
- The page gets its video back at the end, paused, and its `ended` event
  fires, so a site's next-episode or replay screen runs.
- Continue Watching drops the video, as it drops any video closed past
  95%.

## Checked

- `NativePlayerSessionTests` (3 new) in BrowserCore: the session ends at
  the video's end and hands back once; in Picture in Picture the small
  window closes too; with the page gone nothing is handed back.
- `PlaybackHardening/testPlayerClosesAtTheVideosEnd` in the tvOS 27.2
  simulator, on test page 1e: a 6 s video plays to its end with nothing
  pressed, the player closes, the page reports `ended=1`, `t=6.0`,
  `paused=true`, and focus is back on the browser. A build that left the
  player open at the end showed the player 8 s after the end and no
  `ended` on the page; the test was not run on `origin/main`.
- `mise run lint` and a Debug `build:sim`.

Not checked: the TV itself, and a site whose `ended` handler opens the
next episode.

Commits:

- `78e25f85` feat(video): close the native player when the video ends
