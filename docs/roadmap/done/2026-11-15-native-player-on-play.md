# When You Start a Video: the native player on play

The owner asked on 2026-11-15 for a video they start on a film site to
open straight in the native player, as a per-site choice. Branch
`feat/native-player-on-play`. The rule is in
[`engine.md`](../../engine.md#video) (When You Start a Video), the rows in
[`DESIGN.md`](../../../DESIGN.md) ("The video rows sit together"), the
test page in [`test-pages.md`](../../test-pages.md) (2j).

- **The choice.** Settings > General, after Full-Screen Player, and per
  site in This Site and Website Settings: When You Start a Video, Play in
  the Page (the default) or Open the Native Player. A private tab's
  choice stays in memory for private tabs, like every site choice. The
  phone lists it in Settings and in the Library's Websites; a backup
  carries the Settings default.
- **What opens.** A video that starts playing (`play`, then `playing`) in
  any frame within 5 s of the browser's click, at least 200 by 112 CSS
  pixels, not a muted loop and not named like an ad. It gets what a
  full-screen request sends (source, time, tracks); a `blob:` video plays
  the captured stream when there is one, and otherwise stays in the page
  without a toast.
- **What stays in the page.** A start with no click before it (autoplay),
  muted loops, small previews, and ads whose player marks them by id or
  class (`vjs-ad-playing`, `jw-flag-ads`, `ima-ad-container`, a `preroll`
  slot).
- **Closing** hands back as Play Video does: the page's video paused at
  the player's time. The click is used up when the player opens, so the
  video does not open again by itself.
- **Smart focus:** Select on the player is the click, so a film goes
  ring, Select, native player. No smart focus code changed.
- **From Nebula:** the idea, its default (off) and the preview rule.
  Nebula's "Full Screen Player: On" is one switch for every site that
  takes the Select press on a video before the page sees it; here the
  page keeps its click and the browser follows the video's start.

Not seen: ads in players that mark nothing, a film that starts more than
5 s after the click (a long buffer, or the film after a preroll), and a
start from a Play/Pause press. Not tried on the TV or on the owner's
film sites.

Code: `VideoStart`, `StartedVideo`, `NativeOnPlay` (`VideoStart.swift`),
`PageFunctions.startedVideos` and `looksLikeAdVideo`,
`NativePlaybackTrigger.pagePlay` in BrowserCore;
`BrowserTab.videoStarted`, `forgetPageClick`, and the `pagePlay` cases of
`startNativePlayback` in the app.

Tests: package `VideoStartTests` and `StartedVideoScriptTests`, and the
new field in `LibraryEditsTests` (`WebsiteKindTests`); `PlaybackHardening`
`testStartedVideoOpensTheNativePlayerOnItsSite`,
`testStartedVideoPlaysInThePageByDefault`,
`testMutedPreviewNeverOpensTheNativePlayer` and
`testSelectOnThePlayerInSmartFocusOpensTheNativePlayer` on the test
server's `/play-native`.

Commits: `7387e4f` (the feature and its tests), and the docs commit after it.
