# WB against every other TV browser

Research, 2026-11-08 (ROADMAP Next, item 8). The question: what does every
other TV browser do, where is WB ahead or behind, and what is worth taking.
The owner widened the scope during the work from tvOS browsers to Android
TV, Fire TV, smart-TV and console browsers, then asked for the most installed
Android TV browsers on Google Play. Nothing in the app changes here;
the owner picks from the candidate list at the end.

## How this was done

- **Code was read, never run.** Repositories were read through `gh api` and
  shallow or blob-less clones in a scratch folder outside the repository,
  deleted afterwards. Nothing was built, installed or executed, and no
  binary, IPA or APK was downloaded.
- **Closed apps from their own pages.** Help centres, manuals, developer docs,
  changelogs, store listings and reviews. No app was installed.
- **Evidence labels**, used throughout: **sourced** (a code line or an
  official document was read), **claimed** (a README, store listing or
  marketing text says so, unverified), **inferred** (worked out from code or
  from an absence, not run), **review** (a third-party article).
- **Licences.** MIT, BSD or Apache: code may be copied with its notice.
  MPL-2.0 or LGPL: a copied file keeps its licence. GPL or AGPL: ideas only
  for this code. No licence: ideas only, rewritten from our own
  understanding ([`SOURCES.md`](../SOURCES.md)). Every closed app is ideas
  only.
- **Privacy.** Film, streaming and adult sites that some of these apps
  target are never named; such code is called "a site extractor". Obscure
  sites are described, not named.
- **WB facts** come from the docs and from greps of the sources at
  `67c19ba` (origin/main, 2026-11-08). Where this page says WB lacks
  something, the grep is named.
- Five research agents read one family each; this page merges their notes.

Links to code carry the commit read. "N:" in the Nebula section abbreviates
`https://github.com/alan-maldonado/appletv-nebula-browser/blob/0185dba/_Project/Browser/`.

## Summary

### Where WB leads

- **Ad and tracker blocking.** No tvOS browser comes close except
  tvOSofaBrowse, whose uBlock Origin engine port is broader in network
  matching (dynamic filtering, `$removeparam`) but which has no private mode,
  cookie-banner rejection or per-site privacy settings. Nebula, jvanakker,
  AeroTV, Moballo and Tanghulu block nothing; Webby, Orbrisa and Eugene block
  66 to 151,000 static rules with one global switch. On Android TV, TV Bro
  has its own engine without scriptlets; Silk, Samsung and Puffin block
  nothing.
- **Privacy as a whole.** Per-tab private browsing with its own store,
  HTTPS-first and HTTPS-Only, Global Privacy Control, cookie banners
  rejected (Orbrisa clicks "Accept all"), tracking parameters removed,
  Strict Security and Referrer per site. Of the browsers whose code was
  read, none has more than two of these; Wishy Browse (Android TV) claims
  GPC, HTTPS upgrade and referrer stripping in its README, unverified. Of
  the eleven most installed Android TV browsers added from Google Play,
  five carry ads, four have Play's "may share data with third parties"
  label, and Puffin renders every page on its servers.
- **Video handed to the native player.** Resume with Continue Watching,
  WebVTT subtitles in the system caption style, speed, stream capture for
  `blob:` and cross-origin frames, a held Play/Pause, and a per-site choice
  of player. TV Bro and Sofa TV on Android come closest (their own
  ExoPlayer-based players); on tvOS, Nebula and Eugene have parts of it.
- **The phone remote.** The only TV-browser remote that is paired,
  encrypted, revocable per phone and still has a trackpad, typing, tabs,
  Now Playing, This Site and a list of the TV's on-screen controls.
  Nebula's is unauthenticated plain HTTP and on by default; TV Bro's is
  encrypted but only sends tabs, bookmarks and files; Tanghulu's (TLS with a
  pre-shared key) is the nearest in security and is a native iOS app. Every
  vendor companion (Fire TV, Google TV, LG ThinQ, Puffin) does less.
- **Per-site settings.** This Site has 20-odd choices. The nearest are
  Tanghulu (user agent, viewport and scripts per domain) and TV Bro (ads,
  pop-ups, site view, player).
- **Userscripts and extensions.** Only Tanghulu (a script manager) and two
  GeckoView Android browsers (TV Akhi, PanGalactic Monkey, which install real
  Firefox add-ons) have anything comparable.
- **Input depth.** Drag mode, anchored Scroll mode on the element under the
  pointer, closed shadow roots, clicks into cross-origin frames and Snap to
  Links. Tanghulu claims four modes, but its code is closed.
- **Engineering.** Async JavaScript everywhere and no `sendEvent:` swizzle.
  Nebula, jvanakker, Eugene, tvbro, AeroTV and Orbrisa all still pump the
  run loop for synchronous JavaScript, the source of their tvOS 27 crashes.
  WB also has a content-process reload, a crash audit, a monkey test and
  diagnostics.

### Where WB lags

- **Languages.** WB has 2; TV Bro has 17, JioSphere 8 or more, Tanghulu 3
  and Orbrisa 2.
- **No game-controller support.** Xbox Edge, Downloader, TV Bro and Sofa TV
  drive the pointer from a stick. WB has no `GCController` code (grep).
- **No link (focus) navigation mode.** It is the most requested input on
  Android TV (TV Bro #217). Arrowz, TVCouch, Orbrisa, Samsung's Link
  Browsing and LG's 5-way mode have one.
- **No HTTP authentication or certificate-error handling.** There is no
  authentication-challenge handler anywhere in `Browser/`,
  `Packages/BrowserCore/Sources` or `Shared/` (grep for `challenge`). A
  router or NAS page behind HTTP Basic auth, or a hotel captive portal with
  a bad certificate, fails. Moballo's users asked for this (#13).
- **No home-screen tiles.** Silk's Peek Row, TV Bro's Android TV channels,
  Webby's and Orbrisa's Top Shelf. WB's Top Shelf waits for an explicit App
  ID.
- **No sync and no bookmark import or export.** TV Bro imports and exports
  browser HTML, Downloader plain text, BrowseHere imports by a code, Edge
  and Samsung sync by account.
- **Native-player details.** No frame-rate matching
  (`appliesPreferredDisplayCriteriaAutomatically` is not set; grep), no
  subtitle delay, no remembered subtitle language, no Siri skip or seek for
  page media (`AppNowPlaying` registers play, pause and toggle only), and no
  fallback for codecs AVPlayer refuses (Orbrisa and Tanghulu bundle VLC).
- **No pointer auto-hide.** TV Bro, tvOSofaBrowse and Tanghulu hide an idle
  pointer.
- **Reader view** (planned): Webby has one, and Orbrisa has one with themes
  and RSS.
- **Platform, not WB:** downloads (no Files app on tvOS), in-app speech
  recognition (`SFSpeechRecognizer` is not on tvOS), Media Source (absent
  in tvOS WebKit for everyone; every MSE flag other apps set was measured
  as doing nothing).

### Top 10 ideas worth taking

| # | Idea | From | Effort | Risk | Licence |
| --- | --- | --- | --- | --- | --- |
| 1 | **HTTP Basic/Digest sign-in prompt and a certificate-error page** with "Visit This Website Anyway" behind a second confirmation, for this session only, never in private tabs or under HTTPS-Only (candidate C24) | Moballo issues [#13](https://github.com/Moballo-LLC/tvOS-Browser/issues/13), [#18](https://github.com/Moballo-LLC/tvOS-Browser/issues/18) | M | medium: a certificate override is a footgun | user requests, no code |
| 2 | **Suspend page media while the native player is open**, so a page's watchdog cannot restart its video under AVKit and decode twice (C10) | jacknjill `contrib/05` [`45dae2c`](https://github.com/jacknjill1689/appletv-nebula-browser/commit/45dae2c78cd201a0e3c47578b21b378540077ffc) | S | low | none: idea; WB already has `setAllMediaPlaybackSuspended` for the menu |
| 3 | **Match the content's frame rate** in the native player: one property, `appliesPreferredDisplayCriteriaAutomatically` (C11) | TV Bro `FrameRateSwitcher`, Sofa TV | S | low | no code needed |
| 4 | **Link (focus) mode**: arrows hop between visible links and controls with a large ring, chosen per page and remembered per site, and the pointer off while VoiceOver runs (C1) | [Arrowz `NavigabilityProbe.kt`](https://github.com/NoMercyLabs/Arrowz-Browser/blob/7767c7502d0809a06c5352f755e6c0327a02b2bb/app/src/main/java/com/nomercylabs/arrowz/spatial/NavigabilityProbe.kt#L32-L60), Firefox TV, Orbrisa, LG, Samsung | M–L | medium: where it sits in the mode cycle is the owner's call | Arrowz MIT: rules may be ported with notice |
| 5 | **Game controllers**: left stick moves the pointer (round dead zone 0.2, squared response), right stick scrolls, Edge's buttons (B back, X new tab, Y history, bumpers switch tabs) (C2) | Xbox Edge docs, Downloader docs, [TV Bro](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/common/src/main/java/com/phlox/tvwebbrowser/utils/DPADNavigationEventsAdapter.kt#L222-L270) | M | low | ideas; the curve is a formula |
| 6 | **Bookmark import and export through the phone panel**: browser HTML files (Netscape format) and `URL name` text lines, over the existing encrypted channel (C31) | TV Bro `BookmarksHtml`, Downloader, BrowseHere | S–M | low | ideas; the formats are public |
| 7 | **"Only allowed websites" for a profile**, behind the profile PIN, while profiles are being built (C36) | LG Site Filtering, Samsung Approved Sites, Xbox Family Safety | M | medium: block top-level documents only, not subresources | ideas |
| 8 | **A spike for trusted clicks** from a synthesized `UITouch` sent through `UIApplication.sendEvent`, kept only if tvOS WebKit makes `isTrusted` clicks from it (C4) | jacknjill `contrib/04` [`5641a82`](https://github.com/jacknjill1689/appletv-nebula-browser/commit/5641a82fb4091fc20159b078b643a835f78c6c15); Tanghulu's "native click" (claimed) | S spike, M build | high: private UIKit API; tvOS WebKit may ignore it | none: idea only |
| 9 | **Subtitles**: a delay nudge (±0.5 s a press, up to ±30 s) and tracks read from page players' own state (JW Player, video.js, PlayerJS) (C13, C14) | [mrowser `SubtitleSyncController.kt`](https://github.com/m-salehi-v/mrowser/blob/dcfdcb666cc4a743437093544f63c34e72f98c1a/app/src/main/kotlin/net/mrowser/player/SubtitleSyncController.kt#L22-L112), TV Bro `page_videos.js` | S each | low | mrowser MIT; TV Bro ideas |
| 10 | **Manage favourites from the phone**: add the TV's page or a typed address, rename, reorder, delete, with a guard against a stale list (C38) | Nebula Remote (N:`BrowserRemoteServer.m` L221-L225, `RemotePanel/app.js` L153-L265) | M | low | none: idea only |

### What changes a decision we made

1. **"Not possible on tvOS: on-device page translation"** (ROADMAP Next)
   holds for the TV, but there is a route: Tanghulu's open-source companion
   translates on the iPhone with Apple's Translation framework and sends the
   text back ([`HSBAppleTranslationHelper.swift`](https://github.com/never88gone/HSBRemoteBrowserTV/blob/cf72daf/HSBWatchApp/HSBWatchCompanion/LLM/HSBAppleTranslationHelper.swift#L35-L70)).
   It needs a native iOS app; WB's panel is a web page and Safari has no
   translation API. `TranslationSession` is unavailable on tvOS 27.2
   (checked in the SDK). Candidate C45.
2. **Known limit "Clicks and drags are synthetic (`isTrusted` false)"** may
   not be final. jacknjill's branch and Tanghulu both claim real taps
   through private UIKit calls. Worth one spike before accepting the limit
   (top 10, item 8).
3. **"The native player does not suspend" page media** (engine.md, Page
   media). jacknjill measured page watchdogs that restart a paused video
   within a second and decode alongside the native player. Suspending while
   the player is open is a one-line change in a path WB already has (item 2).
4. **Arrows in Move Pointer jump-scroll** (owner, 2026-11-08). Nothing
   here says that was wrong, but the most requested input on other TV
   browsers is a link mode on the arrows. If it is built, it needs a place
   in the Select-hold cycle or under Clicks Only; that is the owner's call.
5. **The explicit App ID.** Top Shelf (Silk, TV Bro, Webby and Orbrisa all
   have a home-screen row), iCloud sync and per-tvOS-user data all wait on
   it. The wildcard profile stays the owner's choice; this is the list of
   what it costs.
6. **TV Bro's licence is not "none".** It is a custom BSD-style licence:
   source may be copied with its notice, and a modified build must show an
   About line saying it uses TV Bro's sources, with a link
   ([`LICENSE.md`](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/LICENSE.md)).
   Porting its pointer code would bring that duty. SOURCES.md now says so.
7. **No change, confirmed:** WB's phone pairing (one-time code, then a
   credential per device) matches two independent designs (Tanghulu's TLS
   with a pre-shared key, TV Bro's QR secret with AES-GCM and HKDF). Nebula
   Remote is still unauthenticated. No App Store app renders web pages on
   the Apple TV; all of them mirror a phone, cast a stream or show search
   results, and Tanghulu reached TestFlight only by disguising itself as a
   casting app. WB stays sideloaded.

## Feature matrix

✓ has it, ~ partial, ✗ not found, ? unknown or not documented. Cells for
Tanghulu and every closed app are **claimed** or **sourced from their own
docs**, never seen running. The per-app sections below give the evidence
and the code links behind each cell. tvbro is jvanakker's code plus one fix,
so it shares jvanakker's column. The 2015 sample, TV-Safari and the App
Store apps are in their sections only: the sample has almost no features,
and the others render no pages on the TV. Puffin TV, Vewd and JioSphere
document too little for a column.

### tvOS browsers

Columns: **WB** (`67c19ba`); [Webby](https://github.com/soitswxlfee/Webby/tree/fcbffaa) (`fcbffaa`);
[Nebula](https://github.com/alan-maldonado/appletv-nebula-browser/tree/0185dba) (`0185dba`);
[jacknjill](https://github.com/jacknjill1689/appletv-nebula-browser/tree/546e071) (Nebula fork, `contrib/05` `546e071`);
[jvanakker](https://github.com/jvanakker/tvOSBrowser/tree/9b90e0e) (`9b90e0e`, also tvbro);
[Eugene](https://github.com/eugenezimin/AppleTVBrowser/tree/1e4fb82) (`1e4fb82`);
[Orbrisa](https://github.com/fdm96/Orbrisa/tree/cd0efa3) (`cd0efa3`);
[Sofa](https://github.com/just-better-code/tvOSofaBrowse/tree/70f74eb) (tvOSofaBrowse, `70f74eb`);
[Tanghulu](https://github.com/never88gone/HSBTVBrowser/tree/06798dd) (HSBTVBrowser, docs only);
[AeroTV](https://github.com/stormychel/AeroTV/tree/be43dfc) (`be43dfc`);
[Moballo](https://github.com/Moballo-LLC/tvOS-Browser/tree/dbfd9cb) (`dbfd9cb`).

**Engine and input**

| | WB | Webby | Nebula | jacknjill | jvanakker | Eugene | Orbrisa | Sofa | Tanghulu | AeroTV | Moballo |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Engine | ✓ WKWebView, typed bridge | ~ UIWebView | ✓ WKWebView, `objc_msgSend` | ✓ as Nebula | ✓ WKWebView | ✓ WKWebView | ✓ WKWebView | ✓ WKWebView | ✓ WKWebView | ~ UIWebView | ~ UIWebView |
| Async JS on input paths | ✓ | ✗ sync | ✗ run-loop pump | ~ 350 ms cap | ✗ (crash #69) | ~ hover only | ~ nesting guard | ✓ | ? | ✗ | ✗ |
| Pointer | ✓ precision zone, snap | ✓ acceleration | ✓ click freeze | ✓ | ✓ basic | ✓ acceleration | ✓ | ✓ auto-hide | ✓ clickable badge | ~ 1:1 | ~ 1:1 |
| Scroll mode | ✓ element under pointer | ✓ inertia | ✓ inertia | ✓ | ✓ | ~ page only | ✓ | ~ keys and edges | ✓ | ~ | ~ |
| Drag or touch mode | ✓ Drag | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ Touch, Drag | ✗ | ✗ |
| Link (focus) mode | ✗ (Snap to Links) | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ ring | ✗ | ~ one site | ✗ | ✗ |
| Trusted clicks | ✗ synthetic | ✗ | ✗ | ~ UITouch (claimed) | ✗ | ✗ | ✗ | ✗ | ~ claimed | ✗ | ✗ |
| Text entry | ✓ prompt, AutoFill, React-safe | ✓ AutoFill | ✓ React-safe | ✓ + Send Enter | ~ alert | ~ alert, not React-safe | ✓ | ✓ | ✓ | ~ unsafe escaping | ~ fails on React (#18) |
| Voice | ~ dictation, Siri shortcuts | ~ dictation | ~ | ~ | ~ | ~ | ~ | ~ | ~ | ~ | ~ |
| Game controller | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ claimed | ✗ | ✗ |
| Keyboard shortcuts | ✓ ⌘ keys | ? | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ? | ✗ | ✗ |

**Video**

| | WB | Webby | Nebula | jacknjill | jvanakker | Eugene | Orbrisa | Sofa | Tanghulu | AeroTV | Moballo |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Native player | ✓ AVKit | ✓ direct files | ✓ own HUD, 2-32x scan | ✓ header policy | ~ optional | ✓ ±10 s buttons | ✓ + VLC | ~ VLC, iframe HUD | ✓ AVPlayer, VLC, FFmpeg | ✗ | ✗ crashes (#19) |
| Subtitles | ✓ system style | ✗ | ✓ fixed style | ✓ in-frame cues | ✗ | ✗ | ? | ~ VLC only | ~ phone-translated | ✗ | ✗ |
| Resume | ✓ Continue Watching | ✗ | ✓ 50 entries | ✓ | ✗ | ~ page time | ? | ✗ | ~ page time | ✗ | ✗ |
| Speed | ✓ 0.5-2x | ✗ | ✗ | ✗ | ✗ | ✗ | ? | ✗ | ✓ | ✗ | ✗ |
| PiP | ~ enabled, unproven | ~ code, untested | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ? | ✗ | ✗ |
| Stream capture | ✓ `blob:`, frames | ✗ | ~ | ~ live ladder | ✗ | ~ fetch/XHR | ✓ chooser | ~ direct files | ~ | ✗ | ✗ |
| Pre-roll skip | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ | ✗ | ✗ | ✗ | ✗ |

**Blocking, privacy, stability**

| | WB | Webby | Nebula | jacknjill | jvanakker | Eugene | Orbrisa | Sofa | Tanghulu | AeroTV | Moballo |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Ad blocking | ✓ 354k rules, scriptlets | ~ 174 domains | ✗ | ~ pop-ups, overlays | ✗ | ~ 151k, global | ~ 66 domains | ✓ uBO port | ✗ (#8) | ✗ | ✗ |
| Per-site blocking off | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ + third-party mode | ✗ | ✗ | ✗ |
| Cookie banners | ✓ rejects | ✗ | ✗ | ✗ | ✗ | ✗ | ~ accepts all | ~ Annoyances list | ✗ | ✗ | ✗ |
| Tracking parameters | ✓ ClearURLs | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ~ `$removeparam` | ✗ | ✗ | ✗ |
| Private mode | ✓ per tab | ~ global, shared jar | ✗ cover only | ✗ | ✗ | ✗ | ✗ | ✗ | ~ no history only | ✗ | ✗ |
| HTTPS-Only, GPC | ✓ both | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ? | ✗ | ✗ |
| Crash recovery | ✓ reload once | ✗ | ✗ | ~ pump guard | ✗ | ✗ | ? | ✓ 2 per 60 s | ~ memory reload | ✗ | ✗ |

**Library and home**

| | WB | Webby | Nebula | jacknjill | jvanakker | Eugene | Orbrisa | Sofa | Tanghulu | AeroTV | Moballo |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Tabs | ✓ no limit | ✓ 24 | ~ 5 | ~ 5 | ~ 5 | ~ 5 | ✓ tab strip | ✓ 5-min live | ✗ | ✗ | ✗ |
| Favourite tiles | ✓ manifest icons | ✓ | ✓ touch icons | ✓ HTML grid | ~ list | ~ list | ✓ + web apps | ✓ | ✓ grouped JSON | ~ list | ~ list |
| History | ✓ unlimited, Tab History | ✓ 400 | ✓ 100 | ✓ | ✓ | ~ 100 | ✓ | ✓ + backup | ✓ | ~ | ~ |
| Sync or import | ✗ | ~ iCloud, whole list | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ planned | ~ home JSON by QR | ✗ | ✗ |
| Top Shelf | ✗ needs App ID | ✓ favourites | ~ static art | ~ static | ~ static | ✗ static | ~ in development | ✗ | ~ URL scheme | ~ static | ~ static |

**Settings and content**

| | WB | Webby | Nebula | jacknjill | jvanakker | Eugene | Orbrisa | Sofa | Tanghulu | AeroTV | Moballo |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Per-site settings | ✓ This Site | ~ zoom | ✗ | ✗ | ✗ | ✗ | ~ Always Reader | ~ zoom, volume, blocking | ✓ UA, viewport, scripts | ✗ | ✗ |
| User agent | ✓ per site | ✓ 4 | ~ 2, wipes data | ~ | ~ (bug #63) | ~ global | ? | ~ mobile toggle | ✓ per site | ~ wipes cookies | ~ |
| Reader, text size | ~ text size; Reader planned | ✓ reader | ~ global font | ~ | ~ | ~ | ✓ Reader, RSS | ~ magnifier | ~ | ~ | ~ |
| Dark pages | ✓ per site | ✓ | ✗ | ✗ | ✗ | ✗ | ✓ | ✗ | ~ | ✗ | ✗ |
| Userscripts | ✓ GM API | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ 3 triggers, buttons | ✗ | ✗ |
| Extensions | ✓ content-script host | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Downloads | ✗ platform | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ~ torrents | ✗ | ✗ | ✗ |

**Remote, people, reach**

| | WB | Webby | Nebula | jacknjill | jvanakker | Eugene | Orbrisa | Sofa | Tanghulu | AeroTV | Moballo |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Phone remote | ✓ paired, encrypted | ✗ | ✓ unauthenticated | ✗ | ✗ | ✗ | ✗ | ✗ planned | ✓ native app, TLS-PSK | ✗ | ✗ |
| Profiles, parental | ~ being built | ~ tvOS users | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ~ app lock | ✗ | ✗ |
| Accessibility | ✓ VoiceOver labels | ? | ✗ | ✗ | ✗ | ~ top bar | ? | ? | ✗ (#5) | ✗ | ? |
| Languages | 2 | 1 | 1 | 1 | 1 | 1 | 2 | 1 | 3 | 1 | 1 |
| Licence | private | MIT | none | none | none | MIT, own lines only | none | none | closed | none | none |
| Last commit | 2026-11-08 | 2026-10-30 | 2026-11-03 | 2026-11-02 | 2026-03-08 | 2026-10-21 | 2026-11-06 | 2026-11-07 | 2026-10-01 | 2026-02-04 | 2023-10-18 |

### Android TV and other TVs

Columns: **WB**; [TV Bro](https://github.com/truefedex/tv-bro/tree/ddffb8c) (`ddffb8c`);
[Firefox TV](https://github.com/mozilla-mobile/firefox-tv/tree/b8bc163) (Fire TV, `b8bc163`, archived);
[mrowser](https://github.com/m-salehi-v/mrowser/tree/dcfdcb6) (`dcfdcb6`);
[Sofa TV](https://github.com/sonalder-darlene/sofa-tv-browser/tree/6b3afc9) (`6b3afc9`, README claims);
**Silk** (Fire TV); **BrowseHere** (TCL, Google TV); **Samsung** (Tizen
Internet); **LG** (webOS Web Browser); **Edge** (Xbox Series X|S);
**Downloader** (Fire TV and Google TV).

**Engine and input**

| | WB | TV Bro | Firefox TV | mrowser | Sofa TV | Silk | BrowseHere | Samsung | LG | Edge | Downloader |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Engine | ✓ WKWebView | ✓ WebView or GeckoView app | ✓ WebView | ✓ WebView | ✓ WebView | ✓ Chromium | ? | ✓ Chromium M130 (2026) | ✓ Chromium 132 (2026) | ✓ Chromium | ? WebView (inferred) |
| Pointer | ✓ | ✓ speed and acceleration sliders | ✓ D-pad ramp | ✓ | ✓ | ✓ speed setting | ~ claimed | ✓ | ✓ gyro | ✓ stick | ✓ |
| Pointer auto-hide | ✗ | ✓ 5 s, reveal-only press | ✗ | ? | ? | ? | ? | ? | ✓ arrow hides it | ? | ? |
| Scroll mode | ✓ anchored | ~ edges, Grab | ~ edges | ~ edges, element under pointer | ✓ | ~ button scroll | ✓ claimed | ~ from mouse menu | ✓ wheel under pointer | ✓ stick | ~ edges |
| Drag | ✓ | ✓ Grab mode | ✗ | ✗ | ✓ held OK | ✗ | ✗ | ✗ | ✗ | ~ text selection | ✗ |
| Link (focus) mode | ✗ | ~ keys to page | ~ under screen reader | ✓ long OK | ✗ | ✗ | ? | ✓ Link Browsing | ✓ 5-way | ? | ✗ |
| Text entry | ✓ | ✓ inline completion | ✓ autocomplete | ~ | ✓ | ✓ | ~ | ✓ | ✓ | ✓ View = address | ✓ numeric pad |
| Voice | ~ dictation | ✓ in-app | ✓ Alexa on page video | ✗ | ✓ | ✓ Alexa | ✓ claimed | ~ Bixby | ~ system | ✗ | ~ |
| Game controller | ✗ | ✓ dead zone, curve | ? | ? | ✓ console layout | ? | ? | ✗ | ? | ✓ | ✓ |
| Bindable keys | ✗ | ✓ 9 actions, short or long | ✗ | ✗ | ✗ | ✗ | ? | ✗ | ✗ | ✗ | ✗ |

**Video**

| | WB | TV Bro | Firefox TV | mrowser | Sofa TV | Silk | BrowseHere | Samsung | LG | Edge | Downloader |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Native player | ✓ | ✓ auto hand-off rules | ✗ | ✓ auto hand-off | ✓ 4K, HDR | ✗ | ~ claimed | ✗ | ✗ | ✗ | ✗ |
| Subtitles | ✓ | ✓ page-player probes | ✗ | ✓ delay nudge | ✓ language remembered | ✗ | ~ claimed | ✗ | ✗ | ✗ | ✗ |
| Resume | ✓ | ~ back to page | ✗ | ✗ | ✓ films | ✗ | ? | ✗ | ✗ | ✗ | ✗ |
| PiP | ~ unproven | ✓ | ✗ | ✗ | ✓ | ✗ | ✗ | ✗ | ~ TV View | ✗ | ✗ |
| Frame-rate match | ✗ | ✓ off by default | ✗ | ? | ✓ | ✗ | ? | ✗ | ✗ | ✗ | ✗ |
| Open in another app | ✗ | ✓ | ✗ | ✗ | ✓ remembered | ✗ | ? | ✗ | ✗ | ✗ | ✗ |

**Blocking, privacy, stability**

| | WB | TV Bro | Firefox TV | mrowser | Sofa TV | Silk | BrowseHere | Samsung | LG | Edge | Downloader |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Ad blocking | ✓ | ✓ own engine, no scriptlets | ~ tracking protection | ~ host lists | ✓ hosts, EasyList, any list | ✗ | ✓ per-site icon | ✗ (old: pop-ups) | ✓ Block Ads, per page | ? | ~ JavaScript off by default |
| Cookie banners | ✓ rejects | ✗ | ✗ | ✗ | ? | ✗ | ~ claimed | ✗ | ✗ | ? | ✗ |
| Private mode | ✓ per tab | ✓ own process | ✗ | ✗ | ✓ own profile | ✓ private tab | ✗ | ✓ | ✓ | ? | ✗ |
| HTTPS-Only, GPC | ✓ both | ✗ | ✗ | ✗ | ~ GPC optional | ✗ | ? | ~ DNT | ~ DNT | ? | ✗ |
| HTTP proxy | ✗ | ✓ HTTP, SOCKS5 | ✗ | ✗ | ✗ | ✗ | ? | ✗ | ✗ | ✗ | ✗ |
| Crash recovery | ✓ | ✓ new view | ? | ? | ? | ✗ | ? | ✗ | ✗ | ? | ✗ |

**Library and home**

| | WB | TV Bro | Firefox TV | mrowser | Sofa TV | Silk | BrowseHere | Samsung | LG | Edge | Downloader |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Tabs | ✓ | ✓ thumbnails | ✗ | ✗ | ✗ | ? | ? | ~ limited | ~ | ✓ bumpers | ✗ |
| Bookmarks, tiles | ✓ | ✓ folders, home tiles | ✓ pinned tiles, screenshots | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ 500 |
| Import, export | ✗ | ✓ browser HTML | ✗ | ✗ | ? | ✗ | ~ desktop by code | ~ USB (old) | ✗ | via sync | ✓ text, URL |
| Sync | ✗ | ~ phone and TV | ~ Send Tab (account) | ✗ | ✗ | ✗ | ✗ | ✓ Samsung account | ✗ | ✓ Microsoft account | ✗ |
| Home-screen row | ✗ needs App ID | ✓ channels | ✗ | ✗ | ? | ✓ Peek Row | ✗ | ~ app tile | ~ app tile | ~ pin | ~ deep links |
| Customisable menu | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ | ? | ✗ | ✗ | ✗ | ✗ |

**Settings, content, people**

| | WB | TV Bro | Firefox TV | mrowser | Sofa TV | Silk | BrowseHere | Samsung | LG | Edge | Downloader |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Per-site settings | ✓ | ✓ | ✗ | ~ blocking | ~ player | ~ | ~ blocking | ✗ | ~ blocking | ? | ✗ |
| User agent | ✓ per site | ✓ presets, per site | ~ desktop | ✗ | ✓ desktop, mobile, TV | ✓ desktop toggle | ✗ | ✗ | ✗ | ✗ | ✗ |
| Reader, text size | ~ | ✗ zoom | ✗ | ✗ | ✗ | ? | ~ zoom | ✗ | ~ zoom | ~ zoom | ~ text size |
| Downloads | ✗ platform | ✓ resumable | ✗ | ✗ | ~ links | ~ | ✓ | ✗ | ✗ | ✗ | ✓ core |
| Userscripts, extensions | ✓ both | ✗ | ✗ | ✗ | ✗ planned | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Phone companion | ✓ | ~ tabs, bookmarks, files; AES-GCM | ✗ | ✗ | ✗ | ~ Fire TV app keyboard | ~ QR address | ~ Samsung Pass sign-in | ~ ThinQ | ✗ | ✗ |
| Profiles, parental | ~ being built | ✗ | ✗ | ✗ | ✗ | ~ PIN | ✗ | ~ Approved Sites (old) | ✓ allow and block lists, PIN | ✓ Family Safety allow-list | ✗ |
| Accessibility | ✓ labels | ? | ~ cursor off under screen reader | ? | ? | ~ page exists | ? | ~ | ? | ? | ? |
| Languages | 2 | 17 | 8 in repo | ? | ? | ? | ? | TV's | TV's | Xbox's | 2 or more |
| Licence | private | custom BSD-style | MPL-2.0 | MIT | GPL-3.0 | closed | closed | closed | closed | closed | closed |

### Most installed on Google Play (store listings)

The Android TV browsers with the most installs on Google Play that are not
in the table above, from their listings and developer pages only (fetched
2026-11-08; see [the ranking](#the-most-installed-tv-browsers-on-google-play)).
Every cell is **claimed** by the listing; none was installed. "Ads" and
"Data shared" are Play's own labels.

Columns: **Browser** (browser-app.com, `com.internet.tvbrowser`);
**TV-Browser Internet** (Hayer, `com.tvwebbrowser.v22`); **Puffin TV**;
**ZEUS** (internet-browser.com, `com.goodtoolapps.zeus`); **Open Browser**
(MetaX, `com.seraphic.openinet.pre`); **Quick Search TV** (Nexech,
`com.aospstudio.tvsearch`); **HiBrowser** (Hisense,
`com.hisense.odinbrowser`); **TVWeb** (Rarity, `jp.co.rarity.tvweb`);
**JioSphere TV** (`com.jio.web.androidtv`); **Vewd**
(`com.vewd.core.browser`); **LogicUI** (`com.logicui.tvbrowser2`).

| | WB | Browser | TV-Browser Internet | Puffin TV | ZEUS | Open Browser | Quick Search TV | HiBrowser | TVWeb | JioSphere TV | Vewd | LogicUI |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Installs (Play) | private | 10M+ | 10M+ | 10M+ | 10M+ | 5M+ | 5M+ | 5M+ | 5M+ | 1M+ | 1M+ | 500K+ |
| Rating | n/a | 4.6 (130K) | 3.2 (5.8K) | 1.8 (5.9K) | 4.5 (23K) | 3.4 (4.6K) | 4.3 (15.5K) | 4.2 (4.8K) | 3.4 (3.7K) | 3.3 (7K) | 4.2 (505) | 3.2 (552) |
| Ads, purchases | none | ads, purchases | ads, purchases | subscription | ads, purchases | ads | ads, purchases | purchases | none | none | none | purchases |
| Data shared (Play label) | none | may share | may share | none | may share | none | may share | none | none | none | none | none |
| Pointer or spatial focus | ✓ pointer | ✓ remote | ✓ cursor | ? | ✓ remote | ✓ + USB mouse | ✓ remote | ✓ spatial navigation | ✓ remote | ✓ | ✓ virtual mouse | ✓ cursor |
| Ad or pop-up blocking | ✓ | ~ pop-ups, redirects | ~ pop-ups (removed in an update, per a review) | ✗ | ~ pop-ups | ✗ | ✗ | ✓ ads | ✗ | ✓ ads, counter | ✗ | ✗ |
| Cookie banners | ✓ rejects | ✓ hidden | ✗ | ✗ | ✓ hidden | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Private mode | ✓ | ✓ | ✗ | ✗ | ✓ | ✓ | ✗ | ✓ | ✗ | ✓ | ✓ | ✗ |
| Video player | ✓ native | ✓ detects, full screen | ✗ | ~ speed | ~ remote control | ✗ | ✗ | ✓ subtitles, resolution | ✗ | ~ video feed | ✓ incl. protected | ✗ |
| User agent | ✓ | ? | ? | ✗ | ? | ✓ layout switch | ? | ✓ mobile, desktop | ✓ | ? | ✗ | ? |
| Voice | ~ dictation | ? | ? | ? | ? | ? | ~ microphone | ✓ | ✗ | ✓ | ✓ | ✗ |
| Phone companion | ✓ | ✗ | ✗ | ✓ Puffin TV Remote | ✓ ZEUS Remote | ✗ | ✗ | ✓ QR typing | ✗ | ✗ | ✗ | ✓ "control from phone" |
| Downloads | ✗ platform | ? | ? | ✗ | ? | ✗ | ✓ incl. APKs | ✓ | ✗ | ✗ | ✗ | ✓ |
| Parental, PIN | ~ being built | ~ private bookmarks with PIN | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ content filters | ✗ | ~ Education Mode | ✗ | ✗ |
| Content feed or IPTV | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ recommendations | ✗ | ✓ IPTV playlists | ✗ | ✓ news, videos, VPN | ✗ | ✗ |
| Last update | 2026-11-08 | 2026-10-02 | 2024-07-23 | 2025-09-26 | 2026-09-25 | 2026-09-08 | 2026-11-02 | 2026-11-04 | 2024-08-23 | 2026-07-22 | 2025-09-04 | 2026-09-26 |

## The tvOS browsers, one by one

Every tvOS browser with a page and a pointer descends from the 2015 sample
`steventroughtonsmith/tvOSBrowser`, except Webby, which is its own design.
The line runs: the 2015 sample (UIWebView) → jvanakker (UIWebView until
2021; WKWebView, tabs and Liquid Glass since March 2026) → Nebula,
Eugene, tvbro, Orbrisa, tvOSofaBrowse and 65 forks.
Moballo and AeroTV branched in the UIWebView era. None of these
repositories has a licence, so none of their code may be copied.

### Webby (upstream): WB's base

- **Where**: [jleybourne/Webby](https://github.com/soitswxlfee/Webby), and
  the author's website. Code and README read at `fcbffaa`.
- **Licence**: MIT; WB already keeps the notice.
- **Activity**: head `fcbffaa` (2026-10-30, a README rewrite); nothing since
  our base. One fork (leehao178) adds only a CI build.
- **Engine**: UIWebView found at run time
  ([`WBWebView.m` L38-L90](https://github.com/soitswxlfee/Webby/blob/fcbffaa/Webby/Engine/WBWebView.m#L38-L90)),
  synchronous JavaScript, a `webby://` iframe bridge. tvOS 17.
- **Input**: pointer with acceleration, Scroll mode on a held Select,
  inertia, edge scrolling, hover tint, `<select>` as an action sheet,
  username and password in one dialog with AutoFill. No drag, no frames.
- **Video**: the first direct file or playlist to AVPlayerViewController,
  with Picture in Picture allowed and a restore delegate
  ([`BrowserViewController.swift` L838-L865](https://github.com/soitswxlfee/Webby/blob/fcbffaa/Webby/Browser/BrowserViewController.swift#L838-L865));
  no subtitles, resume or capture. PiP was never shown working on a TV.
- **Blocking**: a `URLProtocol` failing 174 domains
  ([`ContentBlocker.swift` L32-L71](https://github.com/soitswxlfee/Webby/blob/fcbffaa/Webby/Engine/ContentBlocker.swift#L32-L71)).
- **Privacy**: a global private switch that wipes the shared cookie jar;
  Google suggestions and Google's favicon service even in private mode.
- **Library**: 24 tabs, 4 live engines, 10 recently closed, bookmarks,
  favourites, Frequently Visited, 400 history entries by day; iCloud
  key-value sync of bookmarks, whole list, last writer wins
  ([`LibraryStore.swift` L165-L200](https://github.com/soitswxlfee/Webby/blob/fcbffaa/Webby/Store/LibraryStore.swift#L165-L200)).
- **Top Shelf**: up to 12 favourites as 800 × 450 tiles in the App Group,
  deep link `webbytv://open?url=`
  ([`TopShelf/ContentProvider.swift` L5-L29](https://github.com/soitswxlfee/Webby/blob/fcbffaa/TopShelf/ContentProvider.swift#L5-L29)).
- **Profiles**: one per tvOS user through the `runs-as-current-user`
  entitlement ([`project.yml` L25-L29](https://github.com/soitswxlfee/Webby/blob/fcbffaa/project.yml#L25-L29)).
- **Reader, Find, Dark Pages** (invert unless the page is already dark),
  zoom 50 to 300% per host. English only.
- **What WB dropped**: Top Shelf, iCloud sync and per-tvOS-user data, all
  waiting on an explicit App ID. If the App ID comes, `runs-as-current-user`
  could sit under WB's own profiles at no cost, and sync should merge per
  record with tombstones, not Webby's whole-list overwrite.
- **Worth taking**: Top Shelf (C33, MIT, already in the tree); a first-run
  Controls guide (C9).
- **Not worth taking**: UIWebView, the `URLProtocol` blocker, Google
  suggestions and favicons, whole-list sync.

### Nebula (alan-maldonado/appletv-nebula-browser)

- **Where**: [alan-maldonado/appletv-nebula-browser](https://github.com/alan-maldonado/appletv-nebula-browser).
  All of `_Project/Browser/` read at `0185dba` (18,000 lines of
  Objective-C and 900 of panel code), plus issues and PR #2.
- **Licence**: none (issue #3 asks for one). Ideas only.
- **Activity**: head `0185dba` (2026-11-03), unchanged since our 2026-11-07
  review. 6 stars, 2 forks. Settings were compared in
  [`2026-11-07-nebula-settings.md`](2026-11-07-nebula-settings.md); WB took
  items 1 to 6 of that note.
- **Engine**: WKWebView by `dlopen` and untyped `objc_msgSend`
  (N:`BrowserWebView.m` L73-L92); `mediaTypesRequiringUserActionForPlayback`
  none so synthetic clicks start video; the Media Source flags WB measured
  as useless (N:`BrowserWebView.m` L349-L416). Five tabs at most.
- **Input**: double Select toggles cursor and scroll, so every click waits
  0.3 s; a double Select on a video makes it full screen
  (N:`BrowserRemoteInputController.m` L244-L269). Raw touch deltas, no
  acceleration. The click freeze WB took as `PointerFreeze` (L327-L336).
  Double-pressed arrows open Tabs, Favorites, History and New Tab (the owner
  declined these). Double Back at the root exits after a toast
  (N:`ViewController.m` L1253-L1320). Text through a hidden `UITextField`
  with the field's keyboard type and the prototype's `value` setter
  (React-safe). Clicks are JavaScript only; issue #1 reports links that do
  not open because `.click()` reached an inner `<span>`.
- **Video**: its own HUD over AVPlayerViewController with AVKit's controls
  off, a buffered-range bar, and emulated fast-forward from 2x to 32x by
  stepped loose seeks every 0.5 s, cancelled back to the start by Menu
  (N:`BrowserNativeVideoPlayerViewController.m` L562-L760). Resume keyed by
  host and path, 50 entries. WebVTT drawn in a fixed style; Down cycles
  tracks. An `AVAssetResourceLoader` proxy that rewrites HLS playlists so
  every request carries the headers (it buffers whole responses). The CSS
  full-screen fallback and multi-video choice WB took. A YouTube extractor
  exists but is switched off.
- **Blocking, privacy**: none. An app-switcher cover for everything, cookies
  copied into `NSUserDefaults`.
- **Nebula Remote** (sourced): HTTP and WebSocket on port 8080, on by
  default, **no authentication**; defences are a Host allowlist, JSON-only
  POSTs and an Origin check on the WebSocket
  (N:`BrowserRemoteHTTP.m` L97-L118). Long-polled state, a trackpad over a
  WebSocket that flushes movement before a click, and endpoints for open,
  field, tabs, favourites (with an expected-URL check that answers 409 when
  the list changed), home settings and media
  (N:`BrowserRemoteServer.m` L207-L228). On a Mac, hover moves the pointer
  and "Capture mouse" uses Pointer Lock (`RemotePanel/app.js` L283-L340).
  Now Playing reports the active `<video>` of every frame and routes
  commands back to that frame (N:`BrowserWebView.m` L739-L809).
- **Localisation**: English only. **Accessibility**: none found.
  **Crash handling**: none for the content process.
- **Worth taking**: favourites managed from the phone (C38); a desktop
  mouse mode with Pointer Lock (C39); launch settings on the phone (C42).
  To check: whether WB's Now Playing covers a video in a cross-origin frame
  and offers ±30 s and Exit Full Screen.
- **Not worth taking**: its own HUD in place of AVKit's bar; the resource
  loader proxy; the Media Source flags; the YouTube extractor; the open LAN
  server; run-loop pumping; the cookie copy in `NSUserDefaults`; emulated
  fast-forward unless AVKit's own scanning fails on a stream.

### jacknjill1689's Nebula branches: playback hardening

- **Where**: [jacknjill1689/appletv-nebula-browser](https://github.com/jacknjill1689/appletv-nebula-browser).
  `main` (`2f18d59`) is a README. The work is five stacked branches on a
  rewritten copy of an early Nebula commit, so they share no history with
  Nebula; each commit was diffed against its own parent.
- **Licence**: none. Ideas only. The README says developer-signed builds are
  published; none was downloaded.
- `contrib/01-video-playback` ([`68289e6`](https://github.com/jacknjill1689/appletv-nebula-browser/commit/68289e6bac82e707ba550a21db7a54891c4e060f)):
  a plain `AVURLAsset` with headers instead of the resource loader (which
  failed with -12881 on signed redirects); never send `Origin` on media
  requests and drop `Referer` and `Origin` on a redirect to another host;
  after the native player closes, the page's largest video gets a re-attach
  ladder (seek to the live edge, then `load()` and `play()` at 1.5, 4 and
  9 s); a pop-up rule in every frame (800 ms after a real click); a 1.5 s
  sweep that gives `pointer-events: none` to invisible full-screen layers
  with no controls (the click-to-pop-under layer); `document.hidden` held
  false on video pages; a Node harness that runs the injected scripts
  against stubs.
- `contrib/02-native-subtitles` ([`acd390d`](https://github.com/jacknjill1689/appletv-nebula-browser/commit/acd390dad3109da8ebab2b7dc4d823434c588029)):
  reads the video's `TextTrack` cues inside its frame; synchronous waits
  capped at 350 ms so heavy pages degrade instead of freezing.
- `contrib/03-landing-page`: a script-free favourites page as home.
- `contrib/04-native-click` ([`5641a82`](https://github.com/jacknjill1689/appletv-nebula-browser/commit/5641a82fb4091fc20159b078b643a835f78c6c15)):
  builds a real `UITouch` with private setters (`setTimestamp:`,
  `_setWindow:`, `setView:` from a hit test, `setLocation:inView:`,
  `setPhase:` and others), wraps it in a `UIEvent` with
  `_addTouch:forDelayedDelivery:`, and sends Began, then Ended 50 ms later,
  through `UIApplication.sendEvent`. Every selector is checked first; any
  failure falls back to the JavaScript click. Claimed: `isTrusted` checks,
  modal walls and CAPTCHA buttons in cross-origin frames then respond. Not
  verified anywhere for tvOS, where WebKit gets indirect touches.
- `contrib/05-play-guard` ([`45dae2c`](https://github.com/jacknjill1689/appletv-nebula-browser/commit/45dae2c78cd201a0e3c47578b21b378540077ffc),
  [`546e071`](https://github.com/jacknjill1689/appletv-nebula-browser/commit/546e07174bbe133a1f8b4d3358502f9fcadb71ea)):
  wraps `HTMLMediaElement.prototype.play` in every frame and rejects it
  while a takeover flag is set; the flag is set before pausing and cleared
  on hand-back. Claimed and measured by its author with an instrumented
  page: players with a resume watchdog restarted within a second and
  decoded alongside the native player, stuttering on 1 GB Apple TV HDs;
  none after the guard. Also Send Enter with `form.requestSubmit()`.
- **Worth taking**: the play guard, done WB's way with
  `setAllMediaPlaybackSuspended` while the player is open (C10); the live
  hand-back ladder (C16); a redirect test for the native player's headers
  (C17); automatic defusing of invisible overlays as an option (C27); the
  trusted-click spike (C4).
- **Not worth taking**: the fixed yellow subtitle style, the landing page,
  TS sniffing (only needed with a resource loader), site-specific retries,
  auto full screen for playing embeds.

### merttmugras0-dotcom/appletv-nebula-browser

Nebula `0185dba` plus one GitHub Actions workflow that builds an unsigned
IPA (head `adfb6a5`, 2026-11-06). No code change. Nothing to take.

### jvanakker/tvOSBrowser: the WKWebView line

- **Where**: [jvanakker/tvOSBrowser](https://github.com/jvanakker/tvOSBrowser),
  read at `9b90e0e` (2026-03-08). 1,209 stars, 271 forks.
- **Licence**: none (issue #51, open since 2021).
- **What it is**: the March 2026 rewrite: WKWebView at run time, tabs (five
  at most), MVVM, a session store, a focus-driven top bar and tab overview,
  Liquid Glass looked up at run time with a blur fallback, an optional
  AVKit player with ±10 s, Desktop and Mobile user agents (bug #63),
  font size. No resume, subtitles, blocking, private mode or localisation.
- **Its open PRs** are the two tvOS 27 fixes every descendant needs: #68
  (UIScene, or the app is killed at launch) and #69 (the synchronous hover
  check re-entering `sendEvent:`). WB has both by design.
- **Historical value**: two disabled experiments,
  `WebAVPlayerViewController+FullscreenSubviewHack.m` (raw ivar offsets) and
  an AVKit full-screen block, are the evidence trail for "WebKit's video
  full screen does not work on tvOS". A `_privacyStance` shim adds a missing
  selector to a WebCore class (PR #58, 2023).
- **Worth taking**: nothing new; what was useful reached Nebula.

**Its forks pushed in 2026** (65; each branch compared with `master`): 28
are not ahead at all, about 25 add only CI that builds an unsigned IPA, and
these have code:

- **leehao178** ([`3f5e7f7`](https://github.com/leehao178/tvOSBrowser/commit/3f5e7f7a2aa3d5006508a224249b37af9d1e60bb),
  2026-11-07): an air-mouse pointer from a game controller's gyroscope and
  from an iPhone app that sends CoreMotion over **unauthenticated UDP**
  (Bonjour `_tvbpointer._udp`, port 47800); the phone app pauses motion
  while a finger is down, uses the volume buttons as click and back, and
  has a black "screen off" pad. Worth taking: an air-mouse mode in WB's
  panel from `DeviceMotionEvent` (C41), a black pad view (part of C41).
- **blvckheart0** (head `5e955e8`): exposes connected game controllers to
  pages as `navigator.getGamepads()` in the standard mapping, swallowing
  the controller's UIKit presses while a page reads them; turns on the
  `WebGPUEnabled` feature; per-origin storage quotas. Worth testing (C46).
- **tydebeer** (Swift rewrite, [`4b88b82`](https://github.com/tydebeer/tvOSBrowser/commit/4b88b8288f1802046353db68cbb43ef681eafdd5)):
  its own Keychain password store, and `VoiceInputSanitizer`, which strips
  Voice Control tokens tvOS dictation sometimes leaves (`\dot`, `\letter`)
  and closes the spaces in spoken host names (C8).
- **davidmessem** (`fa7c25b`): per-domain zoom that reflows, edge
  scrolling, a crash fix for a press during a page-script wait. WB has all
  three.
- **0xGingi** (`ee51cba`): UIScene, async JavaScript, a full-screen text
  panel, "TV layout" viewport widths.
- **LeakingGas** (`910dea0`): HLS capture by wrapping XHR and fetch in the
  page world; WB's capture is better placed.
- **hxhlb** (branch `backup-2022-09-14`): a PDF viewer drawing pages with
  `CGPDFDocument`, since tvOS has no PDFKit (C47).
- **Fauxly** (jailbreak packaging), **Arturo198740** (a prebuilt FFmpeg
  framework, not opened), **KJRRR** (the two upstream PRs),
  **Shibx12**, **JoshLogic**, **TeleRiddler-APS**: nothing to take.

### johncapfull/tvbro

jvanakker `9b90e0e` plus one commit,
[`2cfd08e`](https://github.com/johncapfull/tvbro/commit/2cfd08e) (2026-05-16):
the per-touch synchronous hover check replaced by an `NSTimer` every 0.5 s.
The Liquid Glass top bar and tab overview that SOURCES.md credited to tvbro
are jvanakker's (`8ee0ad9`, `97e9693`). Licence none. Nothing to take; WB's
hover is async already.

### Eugene's AppleTVBrowser

- **Where**: [eugenezimin/AppleTVBrowser](https://github.com/eugenezimin/AppleTVBrowser)
  at `1e4fb82` (2026-10-21), and the project's website (marketing,
  install guide). Issues are disabled; there are no PRs.
- **Licence** ([`LICENSE`](https://github.com/eugenezimin/AppleTVBrowser/blob/1e4fb82/LICENSE)):
  MIT for Eugene's own commits only; the tvOSBrowser code under it has none.
  His files: the content blocker, a site extractor for a film-streaming site,
  `SceneDelegate`, the update script and parts of `BrowserWebView.m`,
  the video coordinator, the native player, the input controller and the
  click code. The YouTube extractor, asset loader, tab overview and top bar
  are jvanakker's. The bundled rule JSON keeps the lists' GPL and CC
  licences.
- **Activity**: 10 commits, all 2026-10-20 and 21; none since. One of them
  names the film site in its subject, so this page cites commits by SHA
  only.
- **Input**: pointer acceleration from 0.2x to 0.5x by speed, clamped to a
  hard-coded 1920 × 1080
  ([`BrowserRemoteInputController.m` L20-L33](https://github.com/eugenezimin/AppleTVBrowser/blob/1e4fb82/_Project/Browser/BrowserRemoteInputController.m#L20-L33));
  the tvOS 27 hover crash fixed by a coalesced check after the event
  ([L461-L479](https://github.com/eugenezimin/AppleTVBrowser/blob/1e4fb82/_Project/Browser/BrowserRemoteInputController.m#L461-L479));
  the full mouse sequence at the pointer's coordinates to the deepest element,
  for progress bars that seek by click position
  ([`BrowserPageActionCoordinator.m` L192-L221](https://github.com/eugenezimin/AppleTVBrowser/blob/1e4fb82/_Project/Browser/BrowserPageActionCoordinator.m#L192-L221)).
  Back on a tab's first page offers to quit with `exit()`.
- **Video**: stream capture by wrapping fetch, XHR and `src` setters in the
  page world ([`BrowserWebView.m` L450-L580](https://github.com/eugenezimin/AppleTVBrowser/blob/1e4fb82/_Project/Browser/BrowserWebView.m#L450-L580)),
  ranked by the same "first playlist of the newest burst" rule WB uses;
  `requestFullscreen` opens the native player at the page's time; headers
  are User-Agent, Referer and **always `Origin`**
  ([`BrowserVideoPlaybackCoordinator.m` L307-L330](https://github.com/eugenezimin/AppleTVBrowser/blob/1e4fb82/_Project/Browser/BrowserVideoPlaybackCoordinator.m#L307-L330));
  the native player leaves input to AVKit and adds **Back 10 Seconds,
  Play/Pause and Forward 10 Seconds** to `transportBarCustomMenuItems`,
  rebuilt only when the play state flips, since a rebuild moves focus
  ([`BrowserNativeVideoPlayerViewController.m` L140-L193](https://github.com/eugenezimin/AppleTVBrowser/blob/1e4fb82/_Project/Browser/BrowserNativeVideoPlayerViewController.m#L140-L193)).
  The quality picker exists only for the one site extractor. The YouTube
  extractor is off (`kBrowserYouTubeNativeExtractionEnabled = NO`,
  [L10](https://github.com/eugenezimin/AppleTVBrowser/blob/1e4fb82/_Project/Browser/BrowserVideoPlaybackCoordinator.m#L10)).
  No subtitles, saved resume, speed or background audio.
- **Blocking**: 151,395 static rules (ads 95,031, privacy 56,364), one global
  switch; already reviewed for WB (SOURCES.md).
- **Other**: five tabs, 100 history entries, favourites in an alert list,
  cookies copied into `NSUserDefaults`, no content-process reload, English
  only, accessibility labels on the top bar only.
- **Website** (claimed): not on the App Store "because it uses private
  APIs"; build from source with Xcode; free; the site counts visits with
  its own analytics; no privacy policy.
- **Worth taking**: visible ±10 s and Play/Pause in the transport bar
  (C12); `Origin` as a retry after a 403 for streams the page fetched with
  XHR or fetch (C17); the last captured streams in diagnostics (C48).
- **Not worth taking**: the extractors, the resource loader proxy,
  page-world wrapping of fetch, run-loop pumping, the Media Source flags,
  the global-only blocker.

### Orbrisa: the newest public competitor

- **Where**: [fdm96/Orbrisa](https://github.com/fdm96/Orbrisa), read at
  `cd0efa3` (2026-11-06). Created 2026-11-05; 84 commits, 71 stars,
  unsigned IPA releases. Built with Claude, per its README.
- **Licence**: none (derived from jvanakker). Bundles VLCKit (LGPL-2.1,
  dynamic). Ideas only.
- **Engine**: WKWebView by `dlopen`; a guard that skips a synchronous call
  while another waits, because "newer tvOS versions stop the app once events
  nest more than four levels deep"
  ([`BrowserWebView.m` L41-L45](https://github.com/fdm96/Orbrisa/blob/cd0efa3/Orbrisa/BrowserWebView.m#L41-L45));
  the Media Source flags; a debug-only data store with storage directories
  in Caches.
- **Input**: cursor, double Select for scroll; holding the bottom of the
  clickpad turns on **link navigation**, and the ring's directions jump to
  the next link spatially
  ([`BrowserRemoteInputController.m` L240-L290](https://github.com/fdm96/Orbrisa/blob/cd0efa3/Orbrisa/BrowserRemoteInputController.m#L240-L290)).
  In "web apps", swipes scroll and Left and Right page.
- **Video**: a prompt when a video starts, **Full Screen / Choose Video… /
  Stay on Page**; a chooser of captured streams with ad-like ones filtered;
  **pre-roll skipping** that mutes and seeks ad videos of up to 120 s
  ([`BrowserWebView.m` L669-L770](https://github.com/fdm96/Orbrisa/blob/cd0efa3/Orbrisa/BrowserWebView.m#L669-L770));
  **VLC** for formats AVPlayer refuses (DASH, WebM, MKV). YouTube extractor
  off.
- **Blocking**: 66 domains and a few CSS hides; cookie banners answered
  with **"Accept all"** ([L605-L860](https://github.com/fdm96/Orbrisa/blob/cd0efa3/Orbrisa/BrowserWebView.m#L605-L860)).
  Wallpapers come from a third-party photo service.
- **Library**: a tab strip with site logos and a large preview of the
  focused tab; favourite tiles with *Open as Web App*, *Open When Orbrisa
  Starts* and *Always Open as Web App*; Recently Visited with pictures.
- **Reader and feeds**: a Reader button appears while an article loads;
  five sizes, Light, Sepia, Grey and Dark, serif or system, *Always Open in
  Reader* per site; RSS and Atom detection, subscriptions with unread
  counts.
- **Other**: Top Shelf of tabs and favourites through an App Group (in
  development); English and German; a demo mode that draws a see-through
  Siri Remote lighting up each press (`BrowserRemoteVisualizer.m`); a
  What's New sheet. Open issue #6: high memory on beta 2.
- **Worth taking**: the video prompt and stream chooser (C20); favourites
  as web apps (C32); Reader knobs when Readability lands (C49); the remote
  visualizer for recordings (C52); link navigation (part of C1); pre-roll
  skipping only as an experiment (C20 note); VLC for refused codecs
  (C21 alternative, large).
- **Not worth taking**: "Accept all" on cookie banners, the 66-domain list,
  the Media Source flags, YouTube extraction, the third-party wallpapers.

### tvOSofaBrowse: the deepest blocker on tvOS

- **Where**: [just-better-code/tvOSofaBrowse](https://github.com/just-better-code/tvOSofaBrowse),
  `70f74eb` (2026-11-07). 173 commits since 2026-09-29, a release almost
  daily. 82,000 lines, so skimmed; its user guide read in full.
- **Licence**: none ("personal-use fork"); bundles uBlock Origin material
  (GPL) and libtorrent and VLC with notices. Ideas only.
- **Input** (claimed): the touch surface moves the pointer only; Up and Down
  scroll with an accelerating hold; a held centre opens a **magnifier**
  (half pointer speed, off after 30 s); the pointer hides when idle; Left
  and Right seek video; clicks reach cross-origin frames through a
  `postMessage` bridge with a secret
  ([`BrowserWebView.m` L560-L580](https://github.com/just-better-code/tvOSofaBrowse/blob/70f74eb/_Project/Browser/BrowserWebView.m#L560-L580)),
  where WB uses `WKFrameInfo`.
- **Video**: direct files in an embedded VLC player with cookies and
  Referer; for full-screen iframe players a native bottom bar with ±10 s,
  ±10%, previous and next through Media Session handlers, and **volume
  remembered per domain**.
- **Blocking** (claimed): AdGuard lists and a pinned uBO list updated on the
  TV weekly; SafariConverterLib for native rules; a full uBO static and
  dynamic network engine deciding main-frame and frame navigations and
  fetch and XHR through an async bridge, showing a **"Page Blocked by Ad
  Block" dialog that names the filter**; `$removeparam` on GET fetches;
  scriptlets; a **per-site third-party mode** (Block, Allow, Use Filters,
  Inherit), as uBO's dynamic filtering; a coverage and timing table.
- **Stability**: a crashed content process reloads at most twice per burst,
  re-armed after 60 s of quiet
  ([`BrowserTabCoordinator.m` L976](https://github.com/just-better-code/tvOSofaBrowse/blob/70f74eb/_Project/Browser/BrowserTabCoordinator.m#L976));
  an inactive tab keeps its live page five minutes, then is released
  ([L12-L16](https://github.com/just-better-code/tvOSofaBrowse/blob/70f74eb/_Project/Browser/BrowserTabCoordinator.m#L12-L16));
  history backed up compressed into preferences and recovered after a
  Caches purge.
- **Plans** (claimed): "Send to TV" through a signed iOS Shortcut and a LAN
  receiver with a token; sync through Google Drive's app data instead of
  iCloud. It also ships a torrent client.
- **Worth taking**: a page-blocked interstitial (C25); a per-site
  third-party mode (C26); the crash-reload budget (C28); releasing idle
  tabs on a timer (C29); the magnifier (C6); scoped clearing (This Site or
  All) checked against WB's (C30 note); history backup (C30); a sync
  without iCloud only if the App ID never comes (noted, not a candidate).
- **Not worth taking**: the torrent client, VLC for web video, a whole uBO
  engine port.

### Tanghulu (HSBTVBrowser): closed, docs only

- **Where**: [never88gone/HSBTVBrowser](https://github.com/never88gone/HSBTVBrowser)
  (README in seven languages, changelog 2025-11 to 2026-05, issues), head
  `06798dd` (2026-10-01). 95 stars. Distributed through TestFlight and a
  Telegram group. **Everything here is claimed**; no code is public.
- **Licence**: closed source.
- **Engine**: system WKWebView on the 2015 sample (private API). Three
  players: AVPlayer, VLC and an FFmpeg player. A store version existed only
  "to verify review" and was disguised as a screen-casting app with a clock
  home page.
- **Input**: four modes cycled by double-clicking the touch surface
  (later an overlay picker that times out after 3 s): **Click**, **Scroll**,
  **Touch** (clicks as `mousedown`/`mouseup`, moves as `mousemove`) and
  **Drag** (a long press picks an element; slider CAPTCHAs). A "strong
  click" that "pierces iframes", then a private-API "native click" said to
  pass Cloudflare's check. A long press on a frame opens it in a new
  window. Up and Down move between videos on short-video sites; Left and
  Right seek. Game controllers including Switch Pro; Apple Watch wrist
  gestures through the iPhone.
- **Video**: page full screen to its player at the page's time; speed;
  per-domain device and viewport presets so mobile streams play. No Media
  Source (its own known issue 1).
- **Blocking**: none (issue #8 asks).
- **Privacy**: "incognito" keeps no history but shares cookies; an **app
  lock** asks a password after 30 s in the background.
- **Scripts**: a script manager fed from the phone by QR, with per-site
  triggers **After Loading**, **Entering Full Screen** and **Exiting Full
  Screen**, and **menu buttons** that run a chosen script.
- **Other**: grouped home tiles from a JSON file uploaded from the phone; a
  memory monitor with a chart; a page clock; "prevent screensaver";
  Chinese, English and Turkish. VoiceOver cannot read pages (#5, closed).
- **Its companion is open**: [never88gone/HSBRemoteBrowserTV](https://github.com/never88gone/HSBRemoteBrowserTV)
  (iOS and watchOS, `cf72daf`, no licence, "Proprietary" badge). Pairing:
  a QR with a 32-byte token valid at most 300 s is the pre-shared key for
  TLS 1.2 on the first connection; the phone then sends a key of its own,
  which the TV stores for later sessions
  ([`HSBTVOSPairingCoordinator.m` L31-L88](https://github.com/never88gone/HSBRemoteBrowserTV/blob/cf72daf/HSBWatchApp/HSBWatchCompanion/Connection/HSBTVOSPairingCoordinator.m#L31-L88)).
  The same shape as WB's pairing. Translation runs on the iPhone through
  `TranslationSession` in a hidden SwiftUI task
  ([`HSBAppleTranslationHelper.swift` L35-L70](https://github.com/never88gone/HSBRemoteBrowserTV/blob/cf72daf/HSBWatchApp/HSBWatchCompanion/LLM/HSBAppleTranslationHelper.swift#L35-L70)).
  A three-finger press on the trackpad is a "strong click".
- **Worth taking**: full-screen triggers and menu buttons for userscripts
  (C44); translation through a native iPhone companion (C45); lock on
  resume for PIN profiles (C37); a memory figure in diagnostics (C48); an
  Up/Down "next item" key mode per site (part of C7); a phone gesture for
  the alternative click (part of C39).
- **Not worth taking**: disguising the app for App Review; Telegram
  distribution; LLM voice control and cloud LLM keys; watch gestures;
  "incognito" that shares cookies.

### AeroTV (stormychel)

- **Where**: [stormychel/AeroTV](https://github.com/stormychel/AeroTV), all
  11 Swift files (1,634 lines) read at `be43dfc` (2026-02-04).
- **Licence**: none.
- **What it is**: a Swift rewrite of the 2021 UIWebView browser: UIWebView
  by `NSClassFromString`, everything through KVC and `perform`, synchronous
  JavaScript on every touch move, a 1:1 pointer, no tabs, no video, a user
  agent switch that deletes every cookie. Arrows do nothing.
- **"Without swizzling"**: the view controller subclasses
  `GCEventViewController`, so with `controllerUserInteractionEnabled` at
  its default the Menu press reaches the app instead of leaving it
  ([`BrowserViewController.swift` L11](https://github.com/stormychel/AeroTV/blob/be43dfc/_Project/Browser/Browser/BrowserViewController.swift#L11)).
  The public way to keep Back in the app, if WB ever wants that at the
  root.
- **Worth taking**: nothing.

### Moballo-LLC/tvOS-Browser and its forks

- **Where**: [Moballo-LLC/tvOS-Browser](https://github.com/Moballo-LLC/tvOS-Browser),
  head `dbfd9cb` (2023-10-18), 196 stars; every issue and PR read.
- **Licence**: none. Never on the App Store: the maintainer says it would be
  rejected (#25) and is meant for sideloading (#17).
- **What it is**: the UIWebView browser kept building from 2016 to 2023,
  with an offset correction for UIWebView's grey border and a
  `_privacyStance` runtime patch for a WebKit crash.
- **Its issue tracker is a list of what TV-browser users need**: sign-in
  forms that ignore typed text, since `value` does not update React fields
  (#18, #23; WB uses the native setter); video that crashes the app, and a
  request to hand video to an outside player (#19); "give me an IPA" (#24,
  #25); **use 4K as space** with a 50% zoom (#9; WB's zoom goes to 25%);
  **captive portals and invalid certificates** with a "visit anyway"
  (#13; WB has nothing); canvas taps (#26; WB's Drag mode).
- **Forks**: DsafLove (README only), MichelLopez (Moballo's own pre-rewrite
  commits), hypery2k and kasimok (no own commits), npwski (a copy of
  jvanakker at `20ec534`). Nothing.
- **Worth taking**: HTTP authentication and certificate errors (C24);
  "Open in another app" for a stream (C21); a 4K-as-space preset only if
  the owner's 3440-pixel monitor work (Next item 7) wants it.

### steventroughtonsmith/tvOSBrowser (2015)

Three commits from 2015-09-20 (`e02cba7`), 469 stars, 433 forks, no
licence; "treat it as sample code". UIWebView compiled by redefining the
availability macros; a cursor driven like a joystick (the finger's
position on the touch surface sets a velocity of `2^(5·|x|)` points a
frame); `elementFromPoint().click()`; Up toggles scrolling; Play/Pause asks
for an address. It proved a full engine runs on tvOS and set the pattern
everyone kept. Nothing to take.

### TV-Safari (roto31)

- **Where**: [roto31/TV-Safari](https://github.com/roto31/TV-Safari),
  `b10cf09` (2026-03-23). **Licence**: MIT.
- **What it is**: no web engine. A SwiftUI status screen as the "browser",
  an `.m3u8` address straight to AVPlayer
  ([`StreamingPlayerView.swift` L95-L150](https://github.com/roto31/TV-Safari/blob/b10cf09/TVSafari/Browser/StreamingPlayerView.swift#L95-L150)),
  an Internet Archive search, a list of public news streams, and a
  jailbreak-style file manager with root helpers.
- **Its LESSONS_LEARNED.md** has tvOS facts worth knowing: `swipeActions`
  and `onDeleteCommand` are unavailable (use `contextMenu` and `EditMode`),
  `UIScreen.main` is deprecated in tvOS 26, persisted list rows need stored
  UUIDs. One claim is wrong: BrowserEngineKit is in the tvOS 27.2 SDK but
  marked unavailable on tvOS.
- **Worth taking**: "Play stream address" from the phone panel into the
  native player with resume and subtitles (C22 note, small).
- **Not worth taking**: the file manager, curated streams.

### Other tvOS repositories (one line each)

- **ramorimdias/aiostreams-tvos** (`2f21fdc`, no licence): a runtime
  WKWebView over mpv, VLC or AVPlayer for one self-hosted media web app;
  the remote becomes key events (arrows with auto-repeat, Select as Enter,
  Play/Pause as `MediaPlayPause`;
  [`RootViewController.m` L925-L1025](https://github.com/ramorimdias/aiostreams-tvos/blob/2f21fdc/AIOStreamsTV/RootViewController.m#L925-L1025)).
  The model for a per-site key mode (C7).
- **MattTW/Roon-Display-tvOS**: a stripped tvOSBrowser showing one music
  player's web display.
- **Duell10111/ReactTube** (GPL-3.0): a YouTube client that runs YouTube's
  BotGuard in a headless runtime WKWebView to mint tokens. Proof that HD
  YouTube on tvOS needs a native client, not a browser fix.
- **haiyonghao/tvos-browser-build**, **Arturo198740/tvos-browser-vlc**,
  **KazumiTV**, **AniTV**, **binge.**: builds or video clients, not
  browsers.
- **playbridgeapp/playbridge** (MPL-2.0): a casting suite whose Apple TV
  app is a receiver; its "send this page to the TV" flow matches WB's
  planned Open on TV.
- **KiwiSingh/tvOS-Browser-Compatibility**: a list of sites tested with
  tvOSBrowser, no licence; could suggest test pages.
- **ZaynJarvis/tvos-browser**: gone (404); tvOSofaBrowse's notes describe
  `:hover` rule mirroring and phone remotes.
- Old UIWebView samples (chenxi510158746, Azizalani, harsh62 and others)
  and a repository of prebuilt IPAs (not opened).

### App Store "browsers" for Apple TV (listings only)

None renders web pages on the Apple TV; the tvOS SDK has no public web view.

| App | What it is | Price | Privacy label | Reviews |
| --- | --- | --- | --- | --- |
| AirWeb | iPhone browser mirrored by AirPlay, phone as trackpad; kiosk mode, pointer speed, inverted scrolling | subscriptions | Data Not Collected | few |
| Galactic | QR and search previews on the TV; pages come from the phone | $1.99 | usage, coarse location, search history (not linked) | "should not be called a web browser" |
| Browser: Web Search via Google | static copies of pages, no scrolling or clicks | $1.99 | **used to track you** | 1.0 from 52 |
| Easy TV Browser | search-API viewer, "not a complete web browser" | $0.99 | Data Not Collected | none |
| AirBrowser | AirPlay second screen, abandoned 2019 | $4.99 | none given | broken keyboard |
| Web for Apple TV | 2014 AirPlay mirroring | $1.99 | none given | "never works" |
| CastBrowser | iPhone browser that casts a detected stream | free, $5.99 | history used for **third-party advertising** | seeking fails |

Takeaway: a real browser on the TV is sideloaded or TestFlight, every one
of them. AirWeb's kiosk mode (hide all chrome for a dashboard page) is the
one idea here; it is the same as Orbrisa's web apps (C32).

## Android TV, Fire TV and other TVs

### The most installed TV browsers on Google Play

Owner's follow-up (2026-11-08): which Android TV browsers have the most
installs? Google Play's web pages were fetched for the US store in English
on 2026-11-08 with `curl` (no app, APK or account), after a Play search for
"tv browser", "android tv browser", "web browser for tv", "tv web browser
internet", "browser app tv", "smart tv browser" and "internet browser for
tv". Play shows a bucket ("10M+"); the page data also carries Play's own
running count, given here after "about". Installs count every device, phones
included, so a TV-only figure is lower. Play's search also returns phone
browsers (Samsung Internet, Opera, Firefox, Tor), which are left out: none
is built for a remote. **Silk** is not on Play; Amazon preinstalls it on Fire
TV and publishes no count. Chrome is not offered on TV.

| # | App (developer) | Installs | Rating | Updated | In this doc |
| --- | --- | --- | --- | --- | --- |
| 1 | Downloader (AFTVnews) | 50M+ (about 92.4M) | 4.3 from 66.1K | 2026-07-30 | [section](#downloader-aftvnews) |
| 2 | Browser TV Web, BrowseHere (TCL) | 50M+ (about 79.1M) | 4.6 from 290K | 2026-11-06 | [section](#browsehere-tcl) |
| 3 | Browser (browser-app.com) | 10M+ (about 27.7M) | 4.6 from 130K | 2026-10-02 | below |
| 4 | TV-Browser Internet (Hayer) | 10M+ (about 14.3M) | 3.2 from 5.8K | 2024-07-23 | below |
| 5 | Puffin TV Browser (CloudMosa) | 10M+ (about 11.1M) | 1.8 from 5.9K | 2025-09-26 | below |
| 6 | Internet Web Browser, ZEUS (internet-browser.com) | 10M+ (about 10.4M) | 4.5 from 23K | 2026-09-25 | below |
| 7 | Open Browser, TV Web Browser (MetaX) | 5M+ (about 6.9M) | 3.4 from 4.6K | 2026-09-08 | below |
| 8 | Quick Search TV: Web Browser (Nexech) | 5M+ (about 6.7M) | 4.3 from 15.5K | 2026-11-02 | below |
| 9 | HiBrowser: TV Web Browser (Hisense) | 5M+ (about 6.2M) | 4.2 from 4.8K | 2026-11-04 | below |
| 10 | TVWeb Browser for TV (Rarity) | 5M+ (about 5.4M) | 3.4 from 3.7K | 2024-08-23 | below |
| 11 | TV Bro | 5M+ (about 5.3M) | 3.7 from 9.5K | 2026-06-01 | [section](#tv-bro-truefedextv-bro-the-reference-android-tv-browser) |
| 12 | JioSphere, Web Browser for TV (Jio) | 1M+ (about 4.0M) | 3.3 from 7K | 2026-07-22 | below |
| 13 | Web Browser by Vewd | 1M+ (about 2.4M) | 4.2 from 505 | 2025-09-04 | below |
| 14 | LogicUI TV Browser (SkySora) | 500K+ (about 596K) | 3.2 from 552 | 2026-09-26 | below |
| 15 | TV Browser (vlady-mix), Open Browser Lite (MetaX), Simple TV Browser (Evkadev) | 100K+ each | 3.5 to 3.7 | 2023 to 2026 | one line below |

Also found, too small to matter: Sheva TV Browser (50K+), Coji TV Browser
(10K+; its GitHub repository holds no source), Internet Browser TV,
ReelBrowser and three apps by one developer named "TV Browser", "Web
Browser" and "Internet Browser" for Android TV (10K+ or fewer), Bruuxer,
LightWeb, Pro TV, Oris (5K+ or fewer), and TV Bro's GeckoView build (10+,
new). Two phone apps rank high in these searches but are not TV browsers:
Web Video Cast (50M+, a phone browser that casts video to a TV) and Quetta
(1M+).

What the listings say, in Play's own words where quoted (all claimed):

- **Browser** (`com.internet.tvbrowser`, browser-app.com, which redirects
  to the developer's site for a "Browser1" app; data stays in Europe and no
  trackers, per that site): optimized for the TV remote; **private bookmarks
  behind a PIN**; a pop-up blocker and a **redirect blocker** ("without
  automatic redirects"); **cookie banners hidden**; incognito. Contains ads
  and in-app purchases; Play's label says it may share data with third
  parties. Reviews: its player "can automatically detect videos and play it
  on full-screen" but shows no subtitles; no press-and-hold on a link to
  open it in a new tab; pages cropped at the sides on some sticks
  (overscan).
- **TV-Browser Internet** (`com.tvwebbrowser.v22`, Hayer): bookmarks,
  history, search shortcuts, a pop-up blocker. Reviews: an update removed
  the pop-up option and enlarged the cursor; a paywall banner after 60 days
  left the app frozen. Last updated 2024.
- **Puffin TV** (CloudMosa): subscription only ($1 a month, $0.25 a week or
  $0.05 a day); pages render on servers in the US and Singapore, so
  geo-restricted content can fail; blocked in some countries and schools;
  playback speed; the Puffin TV Remote phone app; "send any website link".
  Rated 1.8; reviews blame the subscription and a browsing limit.
- **ZEUS** (`com.goodtoolapps.zeus`, internet-browser.com, apparently the
  same family as "Browser"): incognito, bookmarks, history, "control videos
  easily with remote control", a pop-up and cookie-banner blocker (its
  site), and the **ZEUS Remote** phone app for typing, scrolling and zoom.
  Ads and purchases; one review reports a charge it did not expect.
- **Open Browser** (`com.seraphic.openinet.pre`, MetaX): multiple tabs,
  USB keyboard and mouse, zoom, a "page layout switch", incognito, many
  languages, and an "AI powered" recommendations feed. Reviews: users who
  left Puffin over its subscription call it a good replacement and say it
  streams better.
- **Quick Search TV** (`com.aospstudio.tvsearch`, Nexech): bookmarks,
  history, tabs, downloads; asks for microphone, location and the right to
  install downloaded packages. Reviews: laggy, short videos do not play,
  Bluetooth keyboards drop keystrokes.
- **HiBrowser** (`com.hisense.odinbrowser`, Hisense; Android 7+, Google TV
  and boxes): the richest listing of the lot. An ad blocker; **spatial
  navigation** ("every link and button is reachable without a mouse");
  remote, gamepad and mouse; a web video player with subtitles, resolution
  and quality, and remote keys to seek; downloads; **parental control**
  ("customize content filters and block inappropriate websites"); a privacy
  mode that clears history, cookies and cache "on shared family TVs";
  typing from the phone by QR and voice search; an IPTV player for M3U
  playlists; mobile and desktop user agents; zoom and a smooth scroll mode;
  tabs; a home page of popular sites, continued browsing and bookmarks.
  Reviews: lag and random closes; a blocked pop-up reloads the page and
  moves the cursor; full screen broke in an update.
- **TVWeb Browser for TV** (`jp.co.rarity.tvweb`, Rarity): search,
  bookmarks, history, user agent switching, search engine choice; no data
  collected. Reviews: no address bar, no full screen. Last updated 2024.
- **JioSphere TV**: a VPN, an ad blocker with a counter, incognito, a
  "Secure Mode" that blocks third-party tracking, cookies and
  fingerprinting, quick links, 8+ Indian languages, regional news and video
  feeds, an **Education Mode** for children, voice search. Play's label says
  data is not encrypted in transit. Reviews: one user found it the best for
  web radio on a Chromecast; others report crashes and history deleted by
  itself.
- **Vewd**: a home screen of favourites, recent and frequent sites; zoom;
  private browsing; voice search and input; "playback of protected videos";
  an external keyboard; designed for a standard remote without a mouse.
- **LogicUI TV Browser** (SkySora): an on-screen cursor, "control from
  phone", **overscan scaling**, downloads, bookmarks; the listing itself
  warns that it "has not been tested for security".
- **TV Browser** (vlady-mix), **Open Browser Lite** (MetaX) and **Simple TV
  Browser** (Evkadev; last updated 2023): basic listings, nothing new.

What this adds:

- **The two 50M+ apps are not browsers first**: Downloader is a
  sideloading tool with a browser, and BrowseHere is a TV maker's browser
  with an IPTV player and a content feed. Of the browsers read in code, only
  TV Bro reaches 5M+.
- **WB leads on privacy against every one of them**: five of the eleven new
  apps carry ads, four have Play's "may share data with third parties"
  label, and Puffin sends every page through its servers.
- **Users name the same gaps as on GitHub**: video found and played full
  screen with subtitles, pop-ups and redirects blocked, a link's long-press
  to open it in a new tab (C5), overscan (WB's Page Margins), and typing
  from the phone.
- **New candidates**: C55 (block automatic redirects that follow no click),
  C56 (a PIN on hidden or private bookmarks, as part of profiles) and C57
  (fingerprinting protection, a research item). HiBrowser's spatial
  navigation and parental filters back C1 and C36; Browser's and ZEUS's
  hidden cookie banners are what WB already does better (it rejects them).

### TV Bro (truefedex/tv-bro): the reference Android TV browser

- **Where**: [truefedex/tv-bro](https://github.com/truefedex/tv-bro), read
  at `ddffb8c` (2026-11-07), with its 101-line `AGENTS.md` and the issue
  tracker. 1,866 stars; **314 commits since 2026-01-01**; v3.0.4 on
  2026-11-07 (a redesign, a phone app, a new ad blocker, a built-in player,
  bookmark folders and import, a proxy).
- **Licence**: custom ([`LICENSE.md`](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/LICENSE.md)).
  Source under BSD-style terms with the notice kept; a modified build must
  not use the name, icon or app id, and must show an About window saying it
  uses TV Bro's sources, with a link. Not OSI-approved. Porting its Kotlin
  to Swift would count as a modified work.
- **Engine**: Android WebView, or GeckoView in a separate app; also a phone
  interface in the same APK. 17 languages.
- **Pointer** ([`CursorDrawerDelegate.kt`](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/common/src/main/java/com/phlox/tvwebbrowser/widgets/cursor/CursorDrawerDelegate.kt)):
  a direction vector from the D-pad, a hat or a stick; speed grows linearly
  with time up to screen width ÷ 25 a frame (about 4,600 px/s at 1080p,
  reached after 1.6 s), with speed and acceleration sliders from 25 to 200%
  ([L339-L342](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/common/src/main/java/com/phlox/tvwebbrowser/widgets/cursor/CursorDrawerDelegate.kt#L339-L342));
  **hides after 5 s, and the first OK while hidden only shows it**
  ([L259-L273](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/common/src/main/java/com/phlox/tvwebbrowser/widgets/cursor/CursorDrawerDelegate.kt#L259-L273));
  an edge band of screen width ÷ 15 scrolls
  ([L359-L383](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/common/src/main/java/com/phlox/tvwebbrowser/widgets/cursor/CursorDrawerDelegate.kt#L359-L383));
  wheel events at the pointer scroll the element under it
  ([`CursorScroller.kt` L44-L85](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/common/src/main/java/com/phlox/tvwebbrowser/widgets/cursor/CursorScroller.kt#L44-L85));
  a mouse press deferred until the pointer moves (drag) or the key goes up
  (click). WB's pointer is a different design (a touch surface, not a
  D-pad), so none of this needs porting.
- **Long OK = a four-way marking menu** that fires as focus moves
  ([`CursorMenuView.kt` L45-L103](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/src/main/java/com/phlox/tvwebbrowser/activity/main/view/CursorMenuView.kt#L45-L103)):
  centre Grab mode, Up link actions, Left and Right zoom by an emulated
  pinch, Down "direct navigation" (keys go to the page). Users asked to turn
  it off (#244, #261).
- **Game controllers**: left stick with a round dead zone of 0.2 and a
  squared response; B is Back
  ([`DPADNavigationEventsAdapter.kt` L222-L270](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/common/src/main/java/com/phlox/tvwebbrowser/utils/DPADNavigationEventsAdapter.kt#L222-L270)).
- **Bindable keys**: nine actions, any key, short or long press
  ([`ShortcutMgr.kt` L64-L103](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/src/main/java/com/phlox/tvwebbrowser/singleton/shortcuts/ShortcutMgr.kt#L64-L103)).
- **Voice**: in-app speech recognition with its own plate; the search key
  is bound by default.
- **Video**: a script in every frame finds the playing video; in page full
  screen, **Left and Right seek 10 s, and holding them builds a target that
  is applied once on release**, with a bubble showing it
  ([`VideoModeController.kt` L176-L200](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/src/main/java/com/phlox/tvwebbrowser/activity/main/VideoModeController.kt#L176-L200));
  Down opens its ExoPlayer-based player. Automatic hand-off only when the
  site does not prefer its own player, the video is not DRM, a stream is
  known and it is at least 60 s or live; **a player that shows no frame
  within 5 s closes and the page plays on from the same second**
  ([`PlayerChoice.kt` L133-L150](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/src/main/java/com/phlox/tvwebbrowser/activity/main/PlayerChoice.kt#L133-L150)).
  A Videos button with a count; **subtitles read from page players' own
  state** (JW Player's `getCaptionsList()`, video.js's `remoteTextTracks()`,
  PlayerJS's config); a one-time hint after 3 s of video with sound. Match
  frame rate (off by default), PiP, open in another app.
- **Blocking**: its own Kotlin engine (October 2026): network filters and
  element hiding, **no scriptlets**; EasyList, EasyPrivacy, one regional
  list and one custom URL.
- **Privacy**: incognito in a separate process with its own data directory
  ([`WebViewIncognitoData.kt` L22-L42](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/src/main/java/com/phlox/tvwebbrowser/webengine/webview/WebViewIncognitoData.kt#L22-L42));
  HTTP and SOCKS5 proxy; no analytics now.
- **Library**: bookmarks in folders; **import and export as a browser's
  HTML bookmarks file** (`BookmarksHtml`); a home page of a chosen folder's
  tiles; history by day; **Android TV home-screen channels** for bookmarks,
  open tabs and finished downloads, each off by default
  ([`HomeChannels.kt` L75-L126](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/src/main/java/com/phlox/tvwebbrowser/channels/HomeChannels.kt#L75-L126)).
  Inline address completion from history.
- **Phone app**: not a remote. The same APK on a phone pairs by QR (secret
  in the fragment), then AES-256-GCM with HKDF keys
  ([`SyncCrypto.kt` L11-L56](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/app/src/main/java/com/phlox/tvwebbrowser/sync/SyncCrypto.kt#L11-L56)),
  and sends tabs, bookmarks and files. No trackpad or typing.
- **What its users ask for** (248 issues by reactions and comments):
  pop-up blocking (#18); sending a link from the phone (#79, now built); a
  viewport option, since pages render at 960 × 540 CSS pixels (#128);
  downloads (#10); full screen that works (#135); **a D-pad link mode
  instead of the pointer (#217)**; YouTube ads (#251, #260); an outside
  player (#275); video detection with a full-screen prompt (#267, built);
  frame-rate matching (#266, built); a home-screen row (#258, built).
- **Worth taking**: pointer auto-hide with a reveal-only press (C3);
  hold-to-accumulate seeking in WB's in-page full screen (C19);
  subtitles from page players (C14); a first-frame watchdog and the 60 s
  rule if WB ever hands off automatically (C20 note); game controllers
  (C2); frame-rate matching (C11); Top Shelf sections like its channels
  (C33); bookmark HTML import and export (C31); inline completion (C35);
  a link menu like its Up action (C5).
- **Not worth taking**: bindable keys (the Siri Remote has almost no free
  keys); its ad engine (WB's is broader); GeckoView, Widevine and AV1
  switches, the proxy (Android-only; a proxy might be reachable through
  `WKWebsiteDataStore.proxyConfigurations`, untested); downloads; the
  in-app speech plate (no `SFSpeechRecognizer` on tvOS); the self-updater.

### Firefox for Fire TV (mozilla-mobile/firefox-tv), 2017–2021

- **Where**: [mozilla-mobile/firefox-tv](https://github.com/mozilla-mobile/firefox-tv),
  archived, last commit `b8bc163` (2021-04-08). **Licence**: MPL-2.0; a
  copied or translated file stays MPL-2.0.
- **Why it ended**: it and Silk arrived on Fire TV in late 2017 when Google
  pulled YouTube from Amazon devices; the YouTube app came back in 2019,
  use fell, and support ended on 2021-04-30 (review: Android Police,
  BleepingComputer). A TV browser that exists mainly as a YouTube
  workaround dies when the app returns.
- **Input**: a D-pad pointer ramping from 0 to 21 px a frame over 600 ms;
  edge scrolling; a synthetic touch for clicks; the pointer is **off on the
  YouTube TV page and while Fire TV's screen reader runs**
  ([`CursorModel.kt` L136-L141](https://github.com/mozilla-mobile/firefox-tv/blob/b8bc16379c88c5be75d745a3fe2a9e546bcb2343/app/src/main/java/org/mozilla/tv/firefox/webrender/cursor/CursorModel.kt#L136-L141)).
  **Alexa media commands** ("play", "pause", "rewind 30 seconds") act on the
  page's video through a media session
  ([`VideoVoiceCommandMediaSession.kt` L59-L61](https://github.com/mozilla-mobile/firefox-tv/blob/b8bc16379c88c5be75d745a3fe2a9e546bcb2343/app/src/main/java/org/mozilla/tv/firefox/webrender/VideoVoiceCommandMediaSession.kt#L59-L61)).
- **YouTube**: a tile to the TV interface and a DIAL cast target; a Back
  handler that jumps past the history the single-page site pushed
  ([`YouTubeBackHandler.kt` L32-L70](https://github.com/mozilla-mobile/firefox-tv/blob/b8bc16379c88c5be75d745a3fe2a9e546bcb2343/app/src/main/java/org/mozilla/tv/firefox/webrender/YouTubeBackHandler.kt#L32-L70)).
- **Other**: pinned tiles with a page screenshot when there is no icon;
  curated video channels and a Pocket row; Enhanced Tracking Protection
  ("Turbo Mode"); a hint bar ("Press Menu for Home, search, settings");
  Firefox Account Send Tab; opt-out telemetry. No tabs, no native player.
- **Worth taking**: Siri and Control Center skip and seek for page video
  (C18); the pointer off under VoiceOver (part of C1); "back out of this
  web app" (C9 note); a hint bar for remote gestures (C9); screenshot
  tiles for favourites without an icon (C32 note).
- **Not worth taking**: the YouTube TV page and DIAL (need Media Source and
  a receiver role tvOS does not give); Turbo Mode; telemetry; curated
  channels.

### Smaller open-source Android TV browsers

- **mrowser** ([m-salehi-v/mrowser](https://github.com/m-salehi-v/mrowser),
  `dcfdcb6`, **MIT**, 67 stars): long OK toggles pointer and focus mode;
  a held D-pad at the top or bottom edge scrolls the element under the
  pointer ([`CursorController.kt` L85-L125](https://github.com/m-salehi-v/mrowser/blob/dcfdcb666cc4a743437093544f63c34e72f98c1a/app/src/main/kotlin/net/mrowser/web/CursorController.kt#L85-L125));
  stream sniffing with automatic hand-off to its player; **subtitle timing
  nudged ±0.5 s a press, clamped at ±30 s, without rebuffering**
  ([`SubtitleSyncController.kt` L22-L112](https://github.com/m-salehi-v/mrowser/blob/dcfdcb666cc4a743437093544f63c34e72f98c1a/app/src/main/kotlin/net/mrowser/player/SubtitleSyncController.kt#L22-L112));
  a subtitle's language guessed from its URL; host lists answered with an
  empty 200 so anti-adblock `onerror` does not fire. Worth taking: C13 and
  the language guess (MIT, copy with notice).
- **Sofa TV Browser** ([sonalder-darlene/sofa-tv-browser](https://github.com/sonalder-darlene/sofa-tv-browser),
  `6b3afc9`, **GPL-3.0**, 64 stars; README and key handling read): Back
  opens its menu; Channel and Page keys scroll; Play with nothing playing
  finds the main video; a **console layout for game pads**
  ([`GamePad.kt` L21-L56](https://github.com/sonalder-darlene/sofa-tv-browser/blob/6b3afc9544d8e7d2893ed85f184904c8382c02fb/app/src/main/java/app/sofabrowser/browser/GamePad.kt#L21-L56));
  its player keeps **subtitle language, audio language and quality across
  videos and sites**, starts HLS at the quality the site showed, and says
  why a video stays with the site; history kept 7, 30 or 90 days, always
  or never. Worth taking: C15, C22, C30. Ideas only.
- **TVCouchBrowser** (crash101g, MIT): hold OK switches pointer and link
  mode; a phone page as trackpad and keyboard; a "Send to TV" iOS Shortcut;
  an engine spike that found GeckoView with real uBO filled a 1 GB Google
  TV's memory.
- **Arrowz** ([NoMercyLabs/Arrowz-Browser](https://github.com/NoMercyLabs/Arrowz-Browser),
  `7767c75`, **MIT**): six keys only; spatial focus with its own ring, and
  a pointer for pages focus cannot walk; **it chooses per page**: the
  pointer when the page moves focus itself, a cross-origin frame covers it
  (a consent wall) or focus is in a frame, else focus mode when enough
  targets are visible on screen
  ([`NavigabilityProbe.kt` L32-L60](https://github.com/NoMercyLabs/Arrowz-Browser/blob/7767c7502d0809a06c5352f755e6c0327a02b2bb/app/src/main/java/com/nomercylabs/arrowz/spatial/NavigabilityProbe.kt#L32-L60));
  a long OK overrides it, remembered per site; with a screen reader on it
  runs no second focus system. The model for C1.
- **TV Akhi** (TV Bro's licence): uBlock Origin in its GeckoView build;
  first Back shows the menu; a "smart skip" that presses the site's own
  Skip Intro or Next Episode button and asks a community intro-timing
  database (claimed). Worth taking: pressing the site's own skip button
  (C23).
- **Browkorf TV** (TV Bro's licence): an app-language override and a
  bookmark lock (for children; part of C36).
- **Wishy Browse** (GPL-3.0, claimed): YouTube ad entries removed from the
  player data, WebRTC leak blocking, fingerprint noise, a toolbar on any
  edge.
- **PanGalactic Monkey** (no licence): a GeckoView edition that installs
  Firefox add-ons; userscripts in the WebView edition.
- **TizenPortal** and **TV Browser+** (Samsung TizenBrew modules): per-site
  compatibility bundles and colour keys; TV Browser+'s phone pad shows the
  measured path and latency ("Direct · 7 ms") (C43).
- One line: VitaBrowser, Hathi Browser and viyiviyi/tv-browser (a
  spatial-navigation script on any page) are dormant or small; about a dozen
  2026 repositories with no stars repeat the same themes; SmartTube is a
  YouTube client, not a browser; no open-source webOS browser exists; the
  Kodi web viewers are obsolete.

### Amazon Silk (Fire TV)

- **Evidence**: Amazon's help pages "How to Use the Silk Web Browser on Fire
  TV" and "What Are the Silk Browser Settings on Fire TV?" (sourced);
  news coverage (review). Chromium-based. Whether it exists on Amazon's
  new Vega OS could not be confirmed.
- D-pad pointer; **Cursor Speed** covers pointer and scroll speed; a
  keyboard's F and R fast-forward and rewind, M opens the menu; Alexa opens
  sites and controls page media; the Fire TV phone app types into fields.
- **Private Browsing** (a private tab; downloads and bookmarks kept); Clear
  History and Data for 24 hours or all time; per-page Desktop Sites.
- **Peek Row** puts Silk bookmarks, most visited and last visited on the
  Fire TV home screen; **Customize the Menu** shows, hides and orders the
  menu's rows; Calibrate Screen Size; Parental controls; Send Feedback with
  a problem picker.
- No ad blocking, no sync, no extensions. Users complain the TV sleeps
  during long page videos.
- **Worth taking**: a customisable menu (C34); Top Shelf with the same mix
  (C33); a feedback reporter (C50). Separate pointer and scroll speeds
  WB has already (Settings > Cursor Speed and Scroll Speed,
  `SettingsView.swift`).

### BrowseHere (TCL)

- **Evidence**: TCL's support page (sourced), store-listing mirrors
  (claimed), one review, and its desktop exporter's Firefox and Chrome
  listings. Engine not stated. On Google TV and Android TV, not on TCL's
  Roku or Fire TV models. Google Play: 50M+ installs (about 79 million),
  4.6 from 290K ratings, no ads or purchases, "no data collected" in its
  label (2026-11-08).
- Remote cursor and a Scroll mode (claimed); voice search; a QR to send a
  URL from the phone on some models; a video player with subtitles and an
  IPTV player for the user's own playlist; ad blocking with an icon by the
  address bar that turns it off per site (review); downloads; a home feed
  of trending content.
- **Bookmark import**: a Chrome or Firefox extension uploads desktop
  bookmarks to TCL's cloud and shows a 7-digit code to type on the TV.
- **Worth taking**: bookmark import, done over WB's own encrypted phone
  channel instead of a cloud and a code (C31); a blocking badge with a
  one-press per-site toggle in the address area (C25 note).
- **Not worth taking**: the IPTV player and the content feed.

### Samsung Internet for TV (Tizen)

- **Evidence**: Samsung's 2019–2020 TV e-manual (sourced), Samsung's web
  engine table and Tizen blog (sourced); later manuals were unreachable.
  Chromium M120 in 2025, M130 in 2026.
- **Pointer Browsing** (default) or **Link Browsing** (the D-pad moves
  between links, "much faster"); a mouse works in this app; a right-click
  menu with Open, Open Link in New Tab and Enable Scroll Mode; Page Up and
  Down scroll.
- **Samsung Pass**: the paired phone approves website sign-ins; Tizen 9
  adds passkeys. **Sync Internet** shares bookmarks with Samsung Internet on
  phones. Private Browsing, Do Not Track, delete browsing data; older
  models had **Approved Sites** and Pop-up Block.
- No downloads, no copy and paste, no e-commerce (the manual says so).
- **Worth taking**: a link menu at the pointer (C5); a passkey spike (C54);
  the allow-list (C36); Link Browsing as an input style (C1).

### LG webOS Web Browser

- **Evidence**: LG's help page "How to Use the Web Browser" (2026-07-17),
  LG's safety guide PDF and the webOS developer docs (sourced); setting
  names from manual excerpts. Chromium 132 on webOS 26.
- The Magic Remote has a gyro **pointer mode** and a **5-way mode**:
  pressing an arrow switches to 5-way and hides the pointer, shaking the
  remote brings it back; the wheel scrolls what is under the pointer.
- The More menu: zoom, **Block Ads per page** (when Use Block Ads is on),
  **TV View** (browse beside live TV), history, bookmarks.
- **Site Filtering** behind the TV's PIN: **Approved Sites** (only these
  open) and Blocked Sites; Application Lock for the whole browser; Usage
  Limits. Private Browsing, Do Not Track, a pop-up blocker, and "Adaptive
  Streaming using JavaScript" (off caps video at 720p).
- **Worth taking**: the allow-list (C36); arrows switching to link
  navigation while a touch brings the pointer back (C1); per-page blocking
  one press from the menu (WB has Pause Blocking in the menu's PAGE row).

### Microsoft Edge on Xbox

- **Evidence**: Microsoft's "How to use Microsoft Edge on Xbox" and Family
  Safety pages (sourced).
- **B** back, **X** new tab, **Y** history, left stick cursor and scroll,
  right stick zoom, **RB/LB** next and previous tab, **View** the address
  bar, A and the stick select text, holding Menu switches gamepad and mouse
  modes; Microsoft account sync of history, favourites and passwords;
  Family Safety's **"Only use allowed websites"** for a child's account. No
  downloads or extensions.
- **Worth taking**: its controller layout (C2); the allow-list (C36).

### Downloader (AFTVnews)

Google Play: 50M+ installs (about 92 million), 4.3 from 66.1K ratings;
ads and purchases, "may share data" in Play's label (2026-11-08).

- **Evidence**: the developer's documentation and changelog (sourced).
  v2.0 (2026-03) redesigned it; v2.0.4 on 2026-07-31.
- A D-pad pointer; fast-forward and rewind zoom; Play goes forward a page;
  pushing past an edge scrolls, and pushing again leaves the page for the
  app's chrome; Menu twice is full screen; a game controller drives the
  pointer (left stick, A clicks, bumpers zoom); one address field for URLs,
  short codes and searches, with a "#" key for the numeric keypad.
- **JavaScript off by default** "to block ads and malicious code", with a
  menu toggle. Short codes are public and guessable (its own words).
- **Favourites**: 500, reorder, **import from a text file or a URL and
  export to text**, one `URL name` per line. A `downloader://` scheme for
  launchers.
- **Worth taking**: text import and export (C31); a JavaScript switch in
  the menu (WB has it per site in This Site; C34 could surface it);
  documenting WB's `appletvbrowser://` scheme for launchers and Shortcuts
  (C51).

### Puffin TV, Vewd, JioSphere and the platforms

- **Puffin TV** (CloudMosa): pages rendered on CloudMosa's servers in the
  US, so logins and local sites can break; a subscription since 2020 (the
  main complaint; 1.8 stars on Google Play, 10M+ installs); a phone app with
  a D-pad and touchpad. Nothing to take.
- **Vewd** (formerly Opera TV, now sold by TiVo): a Chromium SDK for TVs and
  operator boxes; virtual mouse, tabs, speed dial, incognito (claimed).
  Nothing to take.
- **JioSphere** (formerly JioPages TV): Chromium; a built-in ad blocker; an
  "Entertainment Mode" on Jio's boxes for fewer ads while streaming;
  incognito pitched for shared family TVs; **8 or more Indian languages**.
  Takeaways: language breadth matters to a TV audience (Next item 5), and a
  named "video sites" preset could bundle WB's strict choices (C26 note).
- **Google TV and Android TV** have no built-in browser. The Google TV
  phone app **opens its keyboard by itself when a TV text field gets
  focus** (C40).
- **PlayStation 5** has only a hidden WebKit page; **Roku** has no browser;
  **tvOS** has no Safari and no public WebKit, which is why every tvOS
  browser here loads WebKit at run time.

### Phone companions compared

| Companion | What the phone does | Security |
| --- | --- | --- |
| WB | trackpad, two-finger scroll, typing, tabs, favourites (open), Now Playing, This Site, the TV's control list, Back, Menu, Home, Select | paired by one-time code, per-phone credential, NaCl secretbox over WebSocket or WebTransport |
| Nebula Remote | trackpad, desktop mouse with Pointer Lock, typing, tabs, favourites (full editing), home settings, media | none, plain HTTP, on by default |
| Tanghulu Remote (native app) | trackpad with multi-finger gestures, scrubber, home editor, translation | TLS with a pre-shared key from a QR, then a per-device key |
| TV Bro (same APK on a phone) | send tabs, bookmarks and files | QR secret, AES-256-GCM, HKDF |
| leehao178's iPhone app | air mouse, touch pad, volume buttons as click and back | none, UDP |
| Fire TV app, Google TV app, LG ThinQ | D-pad, swipe pad, keyboard (Google TV's opens by itself) | the platform's |
| Samsung Pass | approves website sign-ins | the platform's |
| Puffin TV Remote, BrowseHere | D-pad and touchpad; a QR to send a URL | unknown |

## Candidates

Every idea worth taking, numbered so the roadmap and the sections above can
point at it. "Licence" says what may be reused: **idea** means rewrite from
our own understanding. Effort: XS under an hour, S a day, M a few days, L
more. Where WB's status was checked, the check is named.

### Input

| # | Candidate | From | Effort | Risk | Licence |
| --- | --- | --- | --- | --- | --- |
| C1 | **Link (focus) mode**: arrows hop between visible links and controls (WB's Snap to Links boxes), a large ring, Select clicks, the page scrolls to the next target; chosen per page (pointer when a cross-origin frame covers the page or the page moves focus itself) and remembered per site; the page pointer off while VoiceOver runs. Where it sits (the Select-hold cycle, or arrows under Clicks Only) is the owner's call | Arrowz, mrowser, Orbrisa, TVCouch, Samsung Link Browsing, LG 5-way, Firefox TV, TV Bro #217 | M–L | medium | Arrowz MIT (rules with notice) |
| C2 | **Game controllers** through `GCController`: left stick pointer (round dead zone 0.2, squared response), right stick scrolls under the pointer, A Select, B Back, X new tab, Y history, bumpers switch tabs, triggers zoom; only on the page, so focus screens keep the system's handling | Xbox Edge, Downloader, TV Bro, Sofa TV | M | low | idea |
| C3 | **Pointer auto-hide** after a few idle seconds (not in Scroll or Drag mode); the first Select while hidden only shows it; a setting | TV Bro, tvOSofaBrowse, Tanghulu | S | low | idea |
| C4 | **Trusted-click spike**: a synthesized `UITouch` through `UIApplication.sendEvent` at the pointer, tested on the TV with a page that logs `event.isTrusted` in the main frame and in a cross-origin frame. Build only if it works, as an option with the script click as fallback | jacknjill `contrib/04`, Tanghulu (claimed) | S spike, M build | high: private UIKit API, may be ignored | idea |
| C5 | **Link under the pointer** in the menu's context slot: Open in New Tab, Open in Private Tab, Add to Favourites, Show QR Code, Play in Native Player | Samsung's right-click menu, TV Bro's Up action | S–M | low | idea |
| C6 | **Magnifier**: a held gesture shows a zoomed lens under the pointer at half speed, for small targets without zooming the page. Needs a free slot | tvOSofaBrowse | M | low | idea |
| C7 | **Key mode per site**: arrows send ArrowUp/Down/Left/Right with repeat, Select sends Enter, for sites with their own TV or keyboard layout and short-video feeds | aiostreams-tvos, TV Bro's direct navigation, Tanghulu | S–M | low | idea |
| C8 | **Dictation clean-up** for typed addresses (`\dot`, `\letter`, spaces in host names). Check on the TV first whether tvOS 27 leaves these tokens | tydebeer `VoiceInputSanitizer` | XS–S | low | idea |
| C9 | **Teach the remote in place**: a hint line on first use ("Hold Select to switch modes", "Play/Pause for the menu") that stops after a few uses; and a "back out of this site" step past a single-page site's pushed history, next to Tab History | Firefox TV, Webby's first-run guide | S | low | idea |

### Video

| # | Candidate | From | Effort | Risk | Licence |
| --- | --- | --- | --- | --- | --- |
| C10 | **Suspend page media while the native player is open** (`setAllMediaPlaybackSuspended`, as for the menu), so a page's watchdog cannot replay under AVKit; resume on hand-back. Today the native player only pauses the video (engine.md, Page media) | jacknjill `contrib/05` | S | low | idea |
| C11 | **Match frame rate**: `appliesPreferredDisplayCriteriaAutomatically = true` on the player (tvOS 11.2+; not set in WB, grep) | TV Bro, Sofa TV | XS | low: a second of black while the TV switches | none needed |
| C12 | **Visible ±10 s and Play/Pause** in the transport bar beside Subtitles, rebuilt only when the play state flips | Eugene | S | low: a fuller bar | idea (ten lines of public API) |
| C13 | **Subtitle delay**: ±0.5 s a press, up to ±30 s, remembered per video | mrowser | S | low | MIT |
| C14 | **Subtitles from page players**: JW Player's `getCaptionsList()`, video.js's `remoteTextTracks()`, PlayerJS's config, into the existing WebVTT path; a track's language guessed from its URL | TV Bro, mrowser | S | low: player APIs drift | idea; mrowser MIT |
| C15 | **Remember player choices** across videos: subtitle language, audio language, last speed | Sofa TV | S | low | idea |
| C16 | **Live hand-back**: when the native player closes on a live stream, seek the page's video to its live edge and retry `load()` and `play()` at 1.5, 4 and 9 s | jacknjill `contrib/01` | S | low | idea |
| C17 | **Header checks for the native player**: a test page for a redirect to another host (is the Referer carried?), and `Origin` sent only as a retry after a 403 for streams the page fetched with XHR or fetch | jacknjill `contrib/01`, Eugene | S | low | idea |
| C18 | **Siri and Control Center skip and seek** for page media: `skipForwardCommand`, `skipBackwardCommand`, `changePlaybackPositionCommand` (WB registers play, pause and toggle only, `AppNowPlaying.swift` L136-L138). After the Control Center bug | Firefox TV's Alexa commands | S | low | idea |
| C19 | **In-page full screen seeking**: Left and Right ±10 s, a held arrow builds a target shown in a bubble and applied once on release (refines the proposal in remote-controls.md) | TV Bro | S–M | low | idea |
| C20 | **"A video started" prompt** (Full Screen, Choose Video…, Stay on Page) and a chooser of captured streams; if WB ever opens the player by itself, TV Bro's rules (not under 60 s unless live, back to the page if no frame in 5 s). Pre-roll skipping only as an experiment | Orbrisa, TV Bro | M | medium: interrupts pages | idea |
| C21 | **Open a stream in another app** (VLC, Infuse) from Play Video and from "Can't Play This Video", when `canOpenURL` succeeds; say that cookies and Referer do not travel | Moballo #19, TV Bro, Sofa TV | S | low | idea |
| C22 | **Say why** a video stays with the site's player (DRM, `blob:` without a capture, too short), one line in full screen; and "Play Stream Address" from the phone panel | Sofa TV, TV-Safari | S | low | idea; TV-Safari MIT |
| C23 | **Press the site's own Skip Intro or Next Episode button** when one is visible, from the menu's context slot | TV Akhi | S–M | low | idea |

### Blocking, privacy, security, stability

| # | Candidate | From | Effort | Risk | Licence |
| --- | --- | --- | --- | --- | --- |
| C24 | **HTTP Basic and Digest sign-in prompts** bound to host and realm (Keychain save like the sign-in prompt), and a **certificate-error page** with Show Details and Visit This Website Anyway behind a second confirmation, for this session and host only, never in private tabs, never under HTTPS-Only or HSTS. WB has no challenge handler (grep `challenge`) | Moballo #13, #18 | M | medium: a footgun if made easy | user requests |
| C25 | **A blocked page says so**: when a block list stops a main document, a page that names the list and offers "Allow This Site"; a blocking badge in the address area | tvOSofaBrowse, BrowseHere | S–M | low | idea |
| C26 | **Block third-party requests per site** (uBO's "medium mode"), as a per-host rule list; a named "video sites" preset that sets it with the strict choices | tvOSofaBrowse, JioSphere | M | medium: breakage on that site | idea |
| C27 | **Defuse invisible overlays** automatically, per site, off by default: a fixed layer over 60% of the screen with a very high z-index and no controls gets `pointer-events: none` | jacknjill `contrib/01` | S | medium: modals could match | idea |
| C28 | **Crash-reload budget**: two reloads per burst, re-armed after 60 s quiet, instead of one | tvOSofaBrowse | S | low | idea |
| C29 | **Release idle tabs** after a few minutes, besides the four-engine cap | tvOSofaBrowse | S | low | idea |
| C30 | **History retention** (7, 30, 90 days, always) and a small history backup outside Caches; check WB's Clear Cookies, Cache and History for This Site against All | Sofa TV, tvOSofaBrowse | S | low | idea |

### Library and home

| # | Candidate | From | Effort | Risk | Licence |
| --- | --- | --- | --- | --- | --- |
| C31 | **Import and export bookmarks** through the phone panel: browser HTML (Netscape format, folders mapped) and `URL name` text; export downloads to the phone | TV Bro, Downloader, BrowseHere | S–M | low | idea; public formats |
| C32 | **Favourites as web apps**: a favourite that opens full screen without chrome, swipes scroll, opens at launch (also a dashboard "kiosk"); a page screenshot as the tile when a site has no icon | Orbrisa, AirWeb, Firefox TV | M | low | idea |
| C33 | **Top Shelf** with Favourites, open tabs and Continue Watching, when the explicit App ID exists (Webby's extension is MIT and in the tree) | Webby, Silk Peek Row, TV Bro channels, Orbrisa | M | low | Webby MIT |
| C34 | **Customise the menu**: show, hide and order its buttons, with a reset | Silk | S–M | low | idea |
| C35 | **Inline address completion** from history (`yo` → `youtube.com`) in the search screen's results | TV Bro, Firefox TV | M | low | idea |

### Profiles and people

| # | Candidate | From | Effort | Risk | Licence |
| --- | --- | --- | --- | --- | --- |
| C36 | **Only allowed websites** for a profile, behind its PIN: a rule list that blocks top-level documents except the listed domains, a navigation check, search off unless the engine is allowed; and a locked bookmark list if wanted | LG Site Filtering, Samsung Approved Sites, Xbox Family Safety, Browkorf | M | medium: block documents only | idea |
| C37 | **Lock on resume**: ask a profile's PIN again after N seconds in the background | Tanghulu | S | low | idea |

### Phone remote

| # | Candidate | From | Effort | Risk | Licence |
| --- | --- | --- | --- | --- | --- |
| C38 | **Manage favourites from the phone**: add the TV's page or a typed address, rename, reorder, delete, each edit carrying the favourite's id so a stale list cannot change the wrong one | Nebula Remote | M | low | idea |
| C39 | **Desktop mouse mode** in the panel: hover moves the pointer, "Capture mouse" uses Pointer Lock, wheel scrolls; and a phone gesture (long or three-finger press) for the alternative click | Nebula Remote, Tanghulu Remote | S | low | idea |
| C40 | **The phone's keyboard opens by itself** when the TV's text prompt appears (check what the panel does today) | Google TV app | S | low | idea |
| C41 | **Air mouse**: point the phone to move the pointer (`DeviceMotionEvent`, asked for once), motion paused while a finger is down; and a black "screen off" pad | leehao178 | M | medium: drift, permission prompt | idea |
| C42 | **Launch settings on the phone**: home page and On Launch | Nebula Remote | S | low | idea |
| C43 | **Show the path and round trip** in the panel ("Home network · 7 ms") | TV Browser+ | S | low | idea |

### Other

| # | Candidate | From | Effort | Risk | Licence |
| --- | --- | --- | --- | --- | --- |
| C44 | **Userscript triggers** on entering and leaving full screen (planned in step 3 and not built), and `GM_registerMenuCommand` entries as buttons in the menu | Tanghulu | M | low | idea |
| C45 | **Translation through a native iPhone companion**: the TV sends text blocks, the iPhone translates with the Translation framework, the TV shows the result over the page | Tanghulu Remote | L | high: a native app to keep | idea |
| C46 | **Game controllers for page games**: test whether a paired pad reaches `navigator.getGamepads()`; if not, a standard-mapping bridge from `GCController` | blvckheart0 | S test, M bridge | medium | idea |
| C47 | **PDFs**: check what WB shows for a PDF link; if nothing, draw pages with `CGPDFDocument` (no PDFKit on tvOS) | hxhlb | M | low | idea |
| C48 | **Diagnostics extras**: the last captured streams (hosts and paths only) and the app's memory figure | Eugene, Tanghulu | S | low | idea |
| C49 | **Reader knobs** when the Readability reader lands: offered automatically on articles, Light, Sepia, Grey and Dark, two typefaces, Always Open in Reader per site; RSS only if wanted | Orbrisa, Webby | S–M | low | idea |
| C50 | **Send Feedback**: pick a problem, attach the diagnostics log, hand it to the phone panel or a QR | Silk | S | low | idea |
| C51 | **Document the `appletvbrowser://` scheme** for launchers and Shortcuts (open an address, search) | Downloader | XS | low | none needed |
| C52 | **Remote visualizer** for recordings: a see-through Siri Remote that lights up each press | Orbrisa | S | low | idea |
| C53 | **WebGPU**: try the `WebGPUEnabled` feature on the TV; keep it only if a sample renders | blvckheart0 | XS | low | idea |
| C54 | **Passkeys spike**: does WebAuthn work in the runtime WKWebView on tvOS, with a nearby iPhone approving? | Samsung Pass, Tizen 9 | S spike | high: may be impossible | idea |
| C55 | **Block automatic redirects** that follow no click: a main-frame navigation to another site that no user action started (a timer or script sending the page to an ad host) asks first or is dropped, per site, with an "Allow redirects" choice in This Site. WB gates pop-ups on a click today, not same-tab redirects | Browser (browser-app.com), TV Bro #25 | M | medium: sign-in and payment flows redirect without a click | idea |
| C56 | **Hidden bookmarks behind a PIN**: a folder of favourites that shows only after the profile's PIN, for a shared TV | Browser (browser-app.com), Browkorf's bookmark lock | S once PINs exist | low | idea |
| C57 | **Fingerprinting protection, research**: what tvOS 27's WebKit offers (its advanced privacy protections, through the runtime bridge) against canvas, audio and font fingerprinting, and whether a switch is worth it | JioSphere's Secure Mode, Wishy Browse | S research | low | idea |

## Not worth taking

So it is not looked at again:

- **UIWebView** (Webby, AeroTV, Moballo): deprecated, no content rule
  lists, no user scripts.
- **Synchronous JavaScript by pumping the run loop, and `sendEvent:`
  swizzling** (Nebula, jvanakker, Eugene, tvbro, AeroTV, Orbrisa): the cause
  of their tvOS 27 crashes; WB removed both.
- **Media Source flags** (`_setMediaSourceEnabled:` and friends; Nebula,
  jvanakker, Eugene, Orbrisa): measured as doing nothing on tvOS 27.2.
- **YouTube InnerTube extraction and client impersonation** (Nebula,
  jvanakker, Eugene, Orbrisa, aiostreams): switched off by its own authors,
  no cipher support, against YouTube's terms. HD YouTube needs a native
  client (ReactTube), not a browser.
- **Site extractors** for film-streaming sites (Eugene, jacknjill's
  site-family retries): site-specific and legally exposed.
- **An `AVAssetResourceLoader` proxy that rewrites playlists** (Nebula,
  jvanakker, Orbrisa): buffers whole responses and fails on signed
  redirects; headers on `AVURLAsset` do the job.
- **Wrapping fetch, XHR and `src` setters in the page world** for capture
  (Eugene, LeakingGas): visible to pages; WB's observers see the same.
- **An unauthenticated LAN remote** (Nebula, leehao178's UDP pointer) and
  **public numeric short codes** (Downloader).
- **Cookies copied into `NSUserDefaults`** (Nebula, Eugene, AeroTV): WB's
  Keychain copy does it within the budget.
- **"Accept all" on cookie banners** (Orbrisa), **"incognito" that shares
  cookies** (Tanghulu), **a global private switch** (Webby).
- **Small domain lists and a `URLProtocol` blocker** (Webby, Orbrisa,
  leehao178), **a whole uBO engine port** (tvOSofaBrowse), **TV Bro's
  engine without scriptlets**: WB's pipeline is broader.
- **Its own player HUD in place of AVKit's bar** and **emulated
  fast-forward** (Nebula); **VLC or FFmpeg for page video** (tvOSofaBrowse,
  Tanghulu). A VLC fallback for refused codecs stays possible (C21's
  alternative) but is large.
- **Bindable keys** (TV Bro): the Siri Remote has almost no free keys.
- **Downloads, torrents, APK installs, USB export** (TV Bro, tvOSofaBrowse,
  Downloader, BrowseHere, Samsung): tvOS has no downloads or Files app.
- **In-app speech recognition** (TV Bro): `SFSpeechRecognizer` is not on
  tvOS; the system keyboard's dictation already works.
- **Cloud rendering and subscriptions** (Puffin TV).
- **IPTV players, curated feeds, news and video channels** (BrowseHere,
  JioSphere, Firefox TV): servers, upkeep, legal grey areas.
- **A cast target or browsing beside live TV** (Silk's DIAL, LG's TV View):
  tvOS gives apps neither role.
- **A built-in VPN** (JioSphere's plan): servers; limited on tvOS.
- **Mouse support** (Samsung, LG, Edge): tvOS gives apps no mouse.
- **Telemetry and remote experiments** (Firefox TV).
- **Disguising the app for App Review** (Tanghulu) and **unsigned-IPA CI**
  (about 25 forks): WB is private and installed from Xcode.
- **LLM voice control, Apple Watch gestures, MLX models** (Tanghulu).
- **Exiting on Back with `exit()`** (Nebula, jvanakker, AeroTV, Eugene):
  WB lets tvOS take a held Back.
- **The PrivacyStance shim** (jvanakker, Moballo): a 2023 crash WB's path
  does not hit.
- **Emulated pinch zoom and the radial menu as such** (TV Bro): WB's zoom
  is in This Site and the menu; C5 takes the link actions.
- **Back opens the menu** (Sofa TV, TV Akhi): tvOS users expect Back to go
  back.
- **A desktop Chrome user agent with no DNT "to blend in"** (Sofa TV): WB
  chose GPC and its own agents.

## What could not be examined

- **Nothing was run.** Every behaviour of other apps is from code, docs or
  listings; the trusted-click, play-guard and redirect claims stay
  unverified until WB tests them.
- **Tanghulu, BrowseHere, Silk, Samsung, LG, Edge, Puffin, Vewd,
  JioSphere and the App Store apps** are closed; their cells are what their
  pages say. Tanghulu's "native click" mechanism is unknown.
- **Google Play** was reached on the second pass with `curl` (US store, in
  English): install buckets, Play's running counts, ratings, update dates,
  ads and data labels, descriptions and the three reviews each page shows.
  Its full review lists, other countries' stores and the Amazon Appstore
  (Silk's, Downloader's) were not read; Silk has no public install count.
- **Pages that refused the fetcher**: the APK mirror
  and manual sites (403), most LG help pages (403), amazon.com help (503;
  the same nodes were read on Amazon's own mirror host), TCL's BrowseHere
  how-to (login). Store details for BrowseHere come from listing mirrors.
  Samsung's 2023–2026 manuals were unreachable; the 2019–2020 manual was
  read.
- **Not confirmed**: whether Silk runs on Vega OS; BrowseHere's engine;
  Puffin TV's input; Samsung's newer settings and SmartThings keyboard;
  LG's full settings text; Roku browser channels today; Kiwi's
  discontinuation; whether passkeys work in tvOS's runtime WKWebView.
- **Skimmed, not read line by line**: tvOSofaBrowse (82,000 lines; its
  blocker is described from its user guide), Sofa TV Browser (key handling
  and game pads read), Wishy, PanGalactic, TVCouch and the Tizen modules
  (READMEs).
- **jvanakker's 271 forks**: the 65 pushed in 2026 were compared with
  `master`; older forks were not opened. Two forks return 404 (RatomatoR,
  drifta28), as does ZaynJarvis/tvos-browser. Arturo198740's FFmpeg branch
  holds a prebuilt binary and was not opened.
- **Search reach**: Reddit threads did not come up in web search; GitHub
  code search is weak for tvOS-only results. Absence from this page is not
  proof that an app does not exist.
- **Firefox TV's** full translations live in Mozilla's pipeline, not the
  repository (8 locales there).
