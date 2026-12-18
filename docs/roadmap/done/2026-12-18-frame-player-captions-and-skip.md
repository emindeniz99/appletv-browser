# Page players' subtitle lists, and Skip Intro in a player frame (C14, C23)

A film site that embeds its player from another site gave the native
player one subtitle language, the one the page showed, and its Skip
Intro and Next Episode were never offered: the page menu asked no frame
of another site. The choices are in
[`c14-subtitles-page-players.md`](../candidates/c14-subtitles-page-players.md)
and [`c23-press-skip-intro.md`](../candidates/c23-press-skip-intro.md).

- The video bridge asks the shim, in the page's world, for the list of a
  JW Player or video.js player around the video, through each player's
  public API, and reads a PlayerJS list from the frame's inline setup.
  The native player offers every file of the list by its name and starts
  on the one the page's player shows (`PlayerCaptions`,
  `PageVideo.playerTracks`, `SubtitleStartRule.playerShows`). The log
  says `Native player: the page's player (jw) lists N subtitle file(s)`.
- The page menu also asks another site's frame that holds the page's
  player (a large frame filled by a video with no ad name), and from it
  offers Skip Intro, Skip Recap and Next Episode, never Skip Ad
  (`PageControl.access`). The press is the click Select sends, so Trusted
  Clicks enters the frame as before.

## Checked

- `PlayerCaptionsTests` (17) in BrowserCore: the reader against
  stand-ins of JW Player's and video.js's APIs in JavaScriptCore, each
  page function finding no frame of the reader and `caller` null; the
  PlayerJS setup string; the merge with the video's own tracks and the
  fetched files. `PageControlScanTests.playerFrame`: a 960 by 540 player
  frame is let in for Skip Intro and Next Episode only, a 300 by 250 ad
  frame with a filling video is not. `belowTheViewport`: a frame's
  control outside the main viewport is not offered. The first UI run
  found that case: the test page's player frame ran below the screen,
  the row showed, and the press clicked nothing.
- In the tvOS 27.2 simulator (test pages 2s and 2l):
  `PlaybackHardening.testCaptionsOfAFramedJWLikePlayerReachTheNativePlayer`,
  `testCaptionsOfAFramedVideoJSLikePlayerReachTheNativePlayer`,
  `testCaptionsOfAFramedPlayerJSSetupReachTheNativePlayer`: with English
  remembered, the player shows "English player line" from a file the
  page never fetched, asked with the frame's address as Referer.
  `testPageMenuPressesSkipIntroInAnotherSitesPlayerFrame`: the row
  presses the frame's Skip Intro (`pressed=frame-intro`).
  `testPageMenuPressesTheSitesSkipIntro` still passes.
- `PageWorldScriptsTests`, `PageIsolationTests`, `mise run lint` and a
  Debug `build:sim`.

Not checked: the Apple TV and the film site itself (device checklist
item 101).

Commits:

- `78b184b2` feat(video): offer the page player's subtitle list in the native player
- `7192707c` feat(page-menu): press Skip Intro in another site's player frame
