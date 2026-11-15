# When You Start a Video, round 2: at once on Select, and pre-rolls

The owner asked on 2026-11-15, after the first round
([`2026-11-15-native-player-on-play.md`](2026-11-15-native-player-on-play.md)),
for Nebula's speed when a video is ready and for the film after a pre-roll
ad. Branch `feat/native-player-instant`. The rules are in
[`engine.md`](../../engine.md#video) (When You Start a Video: At once on
Select, Pre-rolls), the design point in [`DESIGN.md`](../../../DESIGN.md),
the test page in [`test-pages.md`](../../test-pages.md) (2j).

- **At once on Select.** On a site set to Open the Native Player, Select
  (the pointer's or smart focus's) on a paused video, or on its play
  control, whose address the player can open now opens the native player
  without waiting for the page to start the video. The page gets no
  click: it would start its own copy under the player and run whatever
  the overlay does on a click, an ad's pop-up included. A video that is
  not ready gets the click and opens when it starts, as before.
- **Pre-rolls.** A video that starts after the click and is named like an
  ad, or is 60 s or shorter, stays in the page and holds the click's
  window open in its frame for 90 s after the latest ad (at most 180 s
  after the click). The film that starts there next opens in the native
  player; the ad never does.
- **Unchanged:** the per-site setting, the muted-preview rule and the
  no-reopen rule.

Measured in the simulator (tvOS 27.2, `/play-native`, three runs each):
the page answered Select in 2 to 12 ms and the player was presented 101
to 484 ms after it; the film that waits for its start was handed to the
player 245 to 563 ms after the click. By the UI test's clock, press to
focus on the player: 1.6 to 1.7 s for the ready film (1.5 to 1.7 s with
smart focus), 1.1 to 1.4 s for the one that waits. From a local server
the page starts a video within half a second, so Select-first is not
faster there; it removes the wait on the page and the page's copy under
the player. Against a real film site's start it is not measured. After a
6-second pre-roll the film's player came 6.0 and 7.8 s after the ad was
seen playing.

The cost: a video of 60 s or less that the viewer starts with a click
plays in the page, unless Select finds it ready.

Not seen: an ad over 60 s in a player that names nothing, a film that
starts more than 5 s after the click with no ad before it, and a start from
Play/Pause. Not tried on the TV or on the owner's film sites.

Code: `SelectedVideo`, `NativeOnPlay.opensAtSelect`, `NativeOnPlay.Skip`'s
`waiting` and `shortClip`, `PrerollHold` (`VideoStart.swift`),
`PageFunctions.selectedVideo` in BrowserCore; `__wbVideo.at` in the video
script, `BrowserTab.selectedVideo(at:)` and the hold in `videoStarted`,
`BrowserViewController.openSelectedVideo`.

Tests: package `InstantAndPrerollTests`, `SelectedVideoScriptTests`, and
the start report's length in `StartedVideoScriptTests` and
`VideoStartTests`; `PlaybackHardening` `testReadyVideoOpensAtOnceOnSelect`,
`testStartedVideoOpensTheNativePlayerOnItsSite` (now `?kind=lazy`),
`testFilmAfterANamedPrerollOpensTheNativePlayer`,
`testFilmAfterAnUnnamedPrerollOpensTheNativePlayer`, and
`testSelectOnThePlayerInSmartFocusOpensTheNativePlayer` (now checks that
the page got no click).

Commits: `f390ebd` (the feature and its tests), and the docs commit after it.
