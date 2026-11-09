# Subtitle delay and match frame rate

Two native player features from the comparison (2026-11-09, branch
`feat/subtitle-delay-frame-rate`), candidates C11 and C13 in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

- Match frame rate (C11): the player opts in to the TV's Match Content
  with `appliesPreferredDisplayCriteriaAutomatically`. With the setting
  off nothing changes; with it on, the TV switches to the video's rate and
  range while the player is full screen, at the cost of about a second of
  black each way. Every way into the player goes through the one
  `AVPlayerViewController`. The browser sets no display criteria of its
  own, so an HLS playlist without `FRAME-RATE` switches nothing
  ([`engine.md`](../../engine.md#video)).
- Subtitle Delay (C13, `SubtitleDelay`): a transport-bar menu with
  Earlier, Later (0.5 s a press, up to 30 s either way) and Reset, which
  shows the current delay. It moves the page's subtitles the browser
  draws; a stream's own text tracks are AVKit's and keep their timing. The
  delay is kept per video, under the resume position's key, in the
  profile's store for normal tabs and in memory for private tabs; Clear
  History clears it ([`privacy.md`](../../privacy.md)).

Checked in the tvOS 27.2 simulator with two new test pages
([`test-pages.md`](../../test-pages.md), 1v `/subtitle-delay` and 1x
`/frame-rate`): `PlaybackHardening.testSubtitleDelayMovesTheShownCue` and
`testSubtitleDelayInAPrivateTabIsNotStored`, and the BrowserCore suites
`SubtitleDelayTests` and `SubtitleDelayStoreTests`. With the remembered
delay dropped at open, or a private tab writing to the store, the UI tests
failed. The log showed `match frame rate on, the TV's Match Content off`
for each player; the simulator has no display modes, so the switch itself,
the black and the menu at TV distance are device checklist items 17b and
17c. Not seen on the Apple TV. An upgrade from a store written before the
new record was not tried; a store that does not open is recreated empty,
as before ([`storage.md`](../../storage.md#the-store-in-caches)).

Commits: `45c3a73` (both features, their tests and test pages), and the
docs commit after it.
