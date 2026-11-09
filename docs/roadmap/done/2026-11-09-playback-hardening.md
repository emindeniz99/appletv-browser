# Playback hardening from jacknjill's Nebula branches

Playback ideas from jacknjill1689's Nebula branches (2026-11-09, branch
`feat/playback-hardening`), candidates C16, C17, C27 and part of C14 in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#jacknjill1689s-nebula-branches-playback-hardening).
The branches have no licence: their code was read for the ideas, and
everything here is written anew.

- The hand-back ladder (C16, `HandbackReattach`): after the native player
  closes, a live stream goes to its live edge and plays again when the
  player was playing, and a video that did not come back (a load error, no
  picture) is loaded again at about 1.5, 4 and 9 s, then shown at the
  player's position, paused. It never acts while the page's media is
  suspended ([`engine.md`](../../engine.md#video)).
- Redirects (C17, `MediaRequest.redirectHeaders`, `MediaRedirects`): no
  `Origin` on media requests; after a redirect to another host no Referer
  and no cookie of the first host. AVFoundation was measured carrying the
  page's full address to the other host
  ([`2026-11-09-redirect-referer-other-host.md`](../../bugs/2026-11-09-redirect-referer-other-host.md));
  the browser now follows the first hop itself and plays the other host's
  address.
- Subtitles from the page (item 4b, part of C14): cues WebKit has loaded
  are shown, so a `<track>` whose file the page made (`blob:`) works;
  before, the track was not offered
  ([`2026-11-09-blob-subtitles-missing.md`](../../bugs/2026-11-09-blob-subtitles-missing.md)).
  Reading cues stops after 250 ms.
- Let Clicks Through (C27, `ClickCatchers`): Settings > Browsing and This
  Site > Page, off by default. Invisible layers over the whole page with
  nothing to press get `pointer-events: none`; Clear Overlays' keep rules,
  modals, controls and anything visible stay
  ([`engine.md`](../../engine.md#let-clicks-through)).
- Checked, not built (item 4a): the page is told it is hidden under the
  native player and in the background, not under the menu. Keep Playing
  needs no pretence, and the ladder covers a player that tears its stream
  down there ([`engine.md`](../../engine.md#page-media)).

Checked in the tvOS 27.2 simulator with the test server's new pages
([`test-pages.md`](../../test-pages.md)): `PlaybackHardening` (8 tests:
the live stream and the broken video coming back, both redirects, the
catcher defused and its click reaching the page, four real overlays kept,
the option off, the `blob:` subtitles) and
`PlayerAndSignIn.testWatchdogStaysPausedUnderTheNativePlayer`; the
BrowserCore suites `HandbackReattachTests`, `ClickCatchersTests`,
`SubtitleCuesTests` and `MediaRequestTests`. Before the changes the live,
redirect, subtitle and catcher tests failed. The broken-video page was
reworked after the first try (a `load()` on a `preload=none` video does
not free it in tvOS 27.2) and was not run on the old build; its reports
show the load error staying until the first reload. Not seen on the Apple TV,
and no real site was tried: a live site's hand-back, a signed-redirect
CDN, Let Clicks Through on a site with a pop-under layer.

Commits: `fdf8c97` (the four changes, their tests and test pages), and
the docs commit after it.
