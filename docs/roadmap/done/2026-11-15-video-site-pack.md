# The video-site pack: redirects, player memory, Skip Intro, Infuse, YouTube

Five features for video sites, asked for on 2026-11-15, branch
`feat/video-site-pack`. Comparison candidates C55, C15, C23 and C21
([`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates)),
and Open in YouTube. The rules are in [`engine.md`](../../engine.md)
(Automatic redirects; Video; The page menu), the rows in
[`DESIGN.md`](../../../DESIGN.md) (The page menu), the test pages in
[`test-pages.md`](../../test-pages.md) (2k to 2n).

- **Block Automatic Redirects (C55).** A main-frame navigation to another
  site that no user action started is stopped: off everywhere by default
  (owner), on per site in Website Settings > Automatic Redirects or for
  every site in Settings > General. The user's action is the browser's own
  record (its clicks, Send Enter, its own loads, 5 s and until the next
  page commits), since WebKit sees no gesture on synthetic clicks and
  reports a timer's `click()` as a link activation. Sign-in and payment
  flows go through when they post a form or return to a site the user came
  through. A stopped redirect gets a toast and two page menu rows: Open
  `<host>` and Allow Redirects on This Site. Code: `RedirectGuard`,
  `SiteRedirects` (BrowserCore); `BrowserTab.shouldStartLoad`.
- **Remembered player choices (C15).** Settings > General > Remember
  Subtitle Language and Remember Audio Language (on) and Remember Speed
  (Per Site, All Sites, Off; Per Site), the owner's settings. What the
  viewer changed in the native player is kept when it closes and applied
  to the next video that has that language or speed. Private tabs apply
  and keep nothing. Clear History clears all of it, Clear Site Data the
  site's speed. Code: `PlayerChoices` (BrowserCore),
  `BrowserSettings.playerChoices`, `NativeVideoPlayer.applyRememberedTracks`
  and `chosenTracks`.
- **The site's own Skip Intro (C23).** The page menu lists the site's own
  Skip Intro, Skip Recap, Skip Ad and Next Episode, English and Turkish,
  above Zoom, from smart focus's scan, and clicks the one chosen. Another
  site's frame and links to another site are never offered. Code:
  `PageControl`, `PageControlScan` (BrowserCore), `PageScripts.pageControls`,
  `BrowserTab.pageControls`.
- **Open in Infuse (C21, Infuse only).** Above Zoom when Play Video has an
  http(s) address, and on Can't Play This Video, when `canOpenURL` finds
  Infuse: Infuse's documented play link with the position in seconds. The
  site's sign-in and headers do not travel, and the row says so. VLC for
  Apple TV has no play link. Code: `InfuseLink` (BrowserCore), `AppOpener`.
- **Open in YouTube.** On a YouTube video page, Open in YouTube above Zoom
  opens `youtube://www.youtube.com/watch?v=<id>` (community-reported); a
  page's own Open App button (`youtube:`, `vnd.youtube:`, a YouTube
  `intent:`) opens the app the same way when the user pressed it. Every
  other non-web scheme is cancelled silently, as before. Code: `YouTubeLink`
  (BrowserCore).

The page menu's new place for these rows, above Zoom, is the one place
its rows come and go; DESIGN.md asks the owner to confirm it.

Tests: package `AutomaticRedirectsTests`, `PlayerChoicesTests`,
`PageControlTests`, `PageControlScanTests`, `AppLinksTests`, and the new
fields in `WebsiteKindTests`; `PlaybackHardening`
`testTimerRedirectIsStoppedOnlyWhenBlocking`,
`testScriptAndRefreshRedirectsAreStopped`,
`testClickAndSignInRedirectsGoThrough`,
`testPageMenuPressesTheSitesSkipIntro`,
`testChosenSubtitleLanguageIsRemembered`,
`testOpenInInfuseHandsOverTheVideo`, `testCantPlayThisVideoOffersInfuse`
and `testYouTubeOpenAppButtonOpensTheApp`, the last three with the test
opener (`-WBTestAppOpener YES`).

Not verified: Infuse and the YouTube app themselves (the simulator has
neither; the Apple TV is the check), a stream's own audio and subtitle
options for the player's memory (no local stream has alternative
languages), the speed's memory in the simulator (unit tests only), the
phone's Library > Websites name for Automatic Redirects (the panel has no
string for it yet and shows the field's own name), and the five features
on real video sites.

Commits: `1926d7b` (automatic redirects), `053113b` (player choices),
`4e56311` (Skip Intro), `34100dd` (Infuse), `961595b` (YouTube), and the
docs commit after them.
