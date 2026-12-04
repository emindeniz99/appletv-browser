# Tracked sources, checked on 2026-12-04

The owner asked on 2026-12-04 whether the projects we track, and the ones we
forked from, have anything new. This note answers it for every row of
[`SOURCES.md`](../SOURCES.md#watching-for-new-commits) "Watching for new
commits", the vendored and pinned libraries, wBlock's `wbe` engine (the
roadmap's Ongoing watch), and new tvOS browsers published since 2026-11-08.
Each idea was checked against the app as it is on main today (`a767e298`).

Nothing was built, run or installed. Source was read through `gh api` and
shallow clones in a downloads folder outside the repository. Repositories without a
licence are ideas and behaviour only: their code is never copied or adapted.

## Summary

### Urgent before the repository goes public

1. **Webby's owner renamed the account, and the old name is free.**
   `jleybourne/Webby` is now `soitswxlfee/Webby`; `users/jleybourne` returns
   404. GitHub redirects the old address only until someone registers the
   name and makes a `Webby` repository. Our `upstream` remote, `README.md`,
   `docs/SOURCES.md`, `docs/webby-guide.md` and two research notes still
   use the old address. A fetch from a claimed name would bring someone
   else's commits into the merge we review. Fix: point the remote and the
   links at `soitswxlfee/Webby`. Effort S. This branch moves the links in
   `SOURCES.md` only; the remote, `README.md` and `webby-guide.md` are left
   for a change of their own.
2. **PunycodeSwift moved from `gumob` to `futamura`.** `gumob` is now an
   organization created on the day of the rename (2026-07-27) with no public
   repositories, which looks like the author holding the name but cannot be
   confirmed. `Vendor/SafariConverterLib/Package.swift` and the three
   `Package.resolved` files still name `github.com/gumob/PunycodeSwift`. The
   pinned revision (`30a462b`) would make a swapped repository fail to
   resolve rather than build, so the risk is a broken build, not foreign
   code. Fix: use `futamura/PunycodeSwift` in our copy of the converter's
   manifest and list the change in its `Vendor` README. Effort S.
   AdGuard's own manifest still uses the `gumob` address.

No published security advisory affects a version we ship or pin. The details
are under [Libraries](#libraries). One class, measured since, is in
[Security notes](#security-notes): a playlist that lists `file://`
addresses.

### Worth taking, ranked

| # | What | From | Licence | Effort | In our app |
| --- | --- | --- | --- | --- | --- |
| 1 | Let a page open a window only when the pressed link leads to it (a pop-under riding on a thumbnail press is refused and the link opens) | sofa-tv-browser `63e7fff`; Nebula fork `d4b63bc`, `70b407a` | GPL-3.0; none | S-M | New. `PopupPolicy` allows one window per click wherever the click landed |
| 2 | A native error screen for a main-frame 4xx or 5xx with an empty body, plus an "empty page" check for other error statuses | mrowser `8fb7c84`, `879ddb7`, `5ea3c69` | MIT | S | New. `PageFailure` has no HTTP-status reason; an empty 503 stays blank |
| 3 | Scriptlets 2.6.0: `xpath()` selectors in `trusted-click-element`, the `isTrusted` spoof no longer breaks pages' pop-up guards, many mutation-loop fixes | AdguardTeam/Scriptlets | GPL-3.0 | S | We ship 2.5.1. Lists that start using `xpath()` fail on 2.5.1 |
| 4 | A choice of stream quality in the native player (Auto, Data Saver, Best, or the stream's real variants), remembered per site | irchriscott/tvOSBrowser `e346963`; tvOSofaBrowse 2.22.3 | none (ideas only) | S-M | New. No `preferredPeakBitRate` anywhere |
| 5 | Keep history for a chosen time (a week to a year) | tv-bro `a5cfcb0` | TV Bro's (idea suffices) | S | New. The open half of C30 |
| 6 | Search suggestions: back off for 10 minutes after a 429 or 403, at most 30 requests a minute | tv-bro `0556102`, `ab73f23` | TV Bro's (idea suffices) | S | Partly: debounce and a 2-character minimum are built |
| 7 | YouTube in 1080p60: a page-world stand-in for `MediaSource` makes YouTube's player fetch separate fMP4 tracks; the app builds byte-range HLS playlists from each track's `sidx` and plays them in AVPlayer | dennisek-lab/tvOSBrowser | none (ideas only) | L | New. Our Known limits say YouTube is 360p. Fragile: it follows YouTube's player internals |
| 8 | A `MediaSource` stand-in for players built on hls.js: the same HLS plays natively in the `<video>`, quality and audio choices mapped to native switching | vlad-chibisov/AirSurf | MIT, but its layout follows jvanakker's unlicensed code; check file by file | M-L | New |
| 9 | A child profile: site categories from lists fetched at run time, an allow-only list, "Ask a parent" for an hour or always, a PIN before Settings | tv-bro `a604088`, `fa6164c`; sofa `2cf956b`, `91236fd` | TV Bro's; GPL-3.0 | M-L | Partly. Profiles and PIN built; C36 queued |
| 10 | Encrypted DNS (DoH or DoT) through a loopback relay set with `proxyConfigurations` | tv-bro `303a4d3`; sofa `9a90ab5`; dennisek-lab | TV Bro's; GPL-3.0; none | M-L | New. The proxy path is proved in our research |

Also worth a look, lower: an audio compressor ("Night Mode") for the native
player (tvOSofaBrowse, M); OpenSubtitles search with the user's own key
(akkanferhan/pano, MIT, M); automatic subtitles with whisper.cpp, which knows
Turkish (dennisek-lab, M-L, its prebuilt `whisper.xcframework` not to be
taken); a Gamepad API bridge (shishiv30, C46); web apps without browser
chrome (z3b3n, C32); a password-protected settings backup (sofa
`c1f9a0b`, M); autoconsent 18.x and AdGuard Extra 1.1.41 (below).

## Browsers

### soitswxlfee/Webby (was jleybourne/Webby), our base

Main is `fcbffaa` (2026-10-30), the commit we read through. Nothing new. The
account rename is item 1 at the top.

### alan-maldonado/appletv-nebula-browser

Main is `0185dba` (2026-11-03). Nothing new.

### jacknjill1689/appletv-nebula-browser (no licence)

Main moved one commit, `de98faa` (2026-11-18): the README stops offering
prebuilt signed builds. A new branch, `contrib/06-clicks-and-watched-live`
(head `6bc4540`, 2026-11-19), carries copies of the earlier `contrib/01..05`
work plus eight new commits, all read:

| Commit | What it does | Verdict |
| --- | --- | --- |
| `5ba24df` | The native player fetches the master playlist itself and plays the variant with only a user agent, because one video host's storage refuses any request carrying the embedding page's Referer | Maybe, S. We send a Referer only for the page's own site (`MediaRequest`); a retry without it when a playlist fails would cover the rest |
| `d4b63bc`, `70b407a` | Pop-ups need a click on a link of the same origin, not just a recent gesture; a blocked pop-up follows the link the user actually pressed; the new-tab prompt focuses "Stay on this page" and never confirms itself | Take the idea, with item 1 |
| `dcde0aa` | The pointer's hit test walks the element stack and prefers a same-site link under an ad layer; an "anchor integrity" guard restores `href` and `target` that a script rewrote | Partly built: `ClickCatchers` (from this fork's `contrib/01`) lets clicks through empty layers. The anchor guard is new; small |
| `6b5221b`, `8dc7376` | A resolver for one live TV site that asks the site's own API for the stream | No: one site |
| `69c91b6`, `6bc4540` | Debug launch flags no longer persist into user defaults; the site diagnostics are removed | Built: `LaunchArguments` reads only the process's arguments |

### merttmugras0-dotcom/appletv-nebula-browser

Main is `adfb6a5` (2026-11-06). Nothing new.

### jvanakker/tvOSBrowser, and forks

Master is `9b90e0e` (2026-03-08). Nothing new. Its forks moved a lot; see
[New projects](#new-projects).

### stormychel/AeroTV, eugenezimin/AppleTVBrowser, johncapfull/tvbro, fdm96/Orbrisa, leehao178/tvOSBrowser

Unchanged: `be43dfc`, `1e4fb82`, `2cfd08e`, `cd0efa3` (Orbrisa has pushed
nothing since 2026-11-06), `3f5e7f7`.

### just-better-code/tvOSofaBrowse (no licence)

Eight commits, `70f74eb...3ed848d` (2026-11-15 to 2026-11-29), versions
2.22.0 to 2.22.5. Read: the commit messages, file lists and the changelog;
the VLC code was not read line by line.

- `6f70b7f`, `b9a494b`: a beta channel with its own icon. Nothing for us.
- `a2d0652`, `98fba58`, `8919cfa`: page video handed to VLC automatically
  after 0.1 s of playback, the page's player stopped from downloading
  segments at the same time, start-up buffering measured. We hand page video
  to AVPlayer already (`native-player-on-play`, `native-player-instant`).
- `1d80d07`, `4bdf0da`, `3ed848d`: "Night Mode", an audio compressor that
  lowers loud effects and raises dialogue, remembered across episodes;
  playback speed in the panel; a quality choice per site (Auto, Data Saver,
  Best); the pointer kept steady under a resting finger.
  - Speed is built (`PlaybackSpeed`). The resting-finger filter is built
    (`TouchPointer`, `ArrowTouchGuard`).
  - Quality is item 4.
  - Night Mode is new for us. AVPlayer could do it with an audio processing
    tap; effort M. tvOS's own "Reduce Loud Sounds" covers part of it.

### never88gone/HSBTVBrowser and HSBRemoteBrowserTV (no licence; "Proprietary")

HSBTVBrowser is unchanged at `06798dd`. The companion moved 14 commits,
`cf72daf...9c22fbe` (2026-11-09 to 2026-11-19), titles read: a SwiftUI
rewrite, removal of its own fake devices and LAN scanning (Bonjour only),
touchpad scroll direction fixes, and Google's Android TV remote protocol.
Nothing for us: our phone remote is a web page over our own channel.

### truefedex/tv-bro (Android; custom BSD-style licence)

81 commits, `ddffb8c...4cc2040` (2026-11-08 to 2026-12-01). The feature
commits were read; 47 were skipped (31 Android, GeckoView or download only,
6 merges, 5 version bumps, 4 docs, 1 Gradle).

| Commit | What it does | Verdict |
| --- | --- | --- |
| `a5cfcb0` | History kept for a week, a month, 3 or 6 months, or a year; old visits trimmed at start and daily | Take (item 5). `BrowserStore+History` caps only the count |
| `0556102`, `ab73f23` | Suggestion back-off and a per-minute cap | Take (item 6) |
| `e5462db` | A custom engine's suggestion address found from its OpenSearch description | Maybe, S-M. Our custom engines get no suggestions |
| `45305dc` | Qwant added | Maybe, S |
| `86b38f7`, `de5783f`, `a604088`, `fa6164c`, `8aa93f8` | Kids profile: category lists (HaGeZi, GPL-3.0, fetched monthly), "Ask a parent", allow-only mode | Item 9 |
| `f6679d5`, `303a4d3`, `55e11b2`, `af0e5f3` | Custom DNS through a local SOCKS5 relay | Item 10 |
| `a26307d`, `11d7ed8` | The pointer acts as a mouse or a finger | Maybe, M. Ours sends mouse and pointer events only; first check that tvOS WebKit has `TouchEvent` |
| `b5c31fe`, `359b851` | Clear Site Data with checkboxes; a per-profile Clear Browsing Data table | Maybe, S. Ours clears everything at once |
| `17fe214` | A renderer the system ended while the app was away is restored without a crash page | Maybe, S. `CrashRecovery` reloads, but such an ending still counts toward the crash budget |
| `25f2686`, `efd9652`, `b4a95cd`, `59d1685`, `a57b4de` and others | `$popup` rules, zoom below 100%, tablet user agent, the site's own player, Page Up and Down | Built |
| `b4ac6b6` | Send to TV through a cloud inbox and a QR code | No: our paired phone remote does more |

### m-salehi-v/mrowser (Android; MIT)

85 commits, `dcfdcb6...1639d3a` (2026-11-12 to 2026-11-14). 52 skipped (21
merges, 20 downloads, docs, releases, dependencies, Fire OS dialogs).

- `8fb7c84`, `879ddb7`, `5ea3c69`, `2919225`, `85d2690`: error screens for
  empty-bodied HTTP errors and sorted load failures. Item 2; the failure
  kinds are built (`PageFailure.Reason`), the HTTP status is not.
- `425cec9`: a security fix. See [Security notes](#security-notes).
- Bookmark HTML import, search from the address field, per-site desktop user
  agent and zoom, a progress line: built.

### sonalder-darlene/sofa-tv-browser (Android; GPL-3.0)

51 commits, `6b3afc9...37a9ea8` (2026-11-02 to 2026-11-23). 18 skipped.

- `63e7fff`: item 1.
- `2cf956b`, `91236fd`: site filters by category and a parental PIN with a
  growing lockout. Item 9.
- `9a90ab5`, `4828139` and six more: custom DNS with a fallback server, LAN
  names kept local. Item 10.
- `c1f9a0b`, `76cbee4`: settings export protected by a password. Maybe, M.
  Our phone backups are unencrypted on purpose (`privacy.md`).
- `a81accb`, `81d53b3`: a page out of sight is silenced and its own
  navigations held until the user returns. Partly built
  (`setMediaSuspended`); holding navigations is new.
- `e039247`: the video info lists the TV's hardware decoders. Maybe, S.
- Reorderable menu buttons and a start page picture: against "Controls never
  move"; the picture is in Later.
- Open at start, private allows kept in memory, idle tab release, per-site
  user agent, bookmark files, screen reader: built.

### NoMercyLabs/Arrowz-Browser, and the smaller Android TV browsers

Arrowz is unchanged at `7767c75`. crash101g/tvcouchbrowser and
mlm-games/browkorf-tv have no commits since 2026-11-08. halgurdh/tv-akhi
(TV Bro's licence) has 6, to `fd58b13`: signing, a logo, and a fix that
stops its bundled home page from calling TV Bro's server (our own pages use
custom schemes, so not ours). wishissue/WishyBrowser (GPL-3.0) has 14, to
`5e7671a`: README and icons only.

## Libraries

| Library | We use | Newest | Advisories and notes | Verdict |
| --- | --- | --- | --- | --- |
| SafariConverterLib | 4.3.2 (`175c4b8`) | 4.3.2 | none | Current |
| PunycodeSwift | 3.0.0 (`30a462b`) | 5.0.0 (2026-11-23), now `futamura/PunycodeSwift` | 4.0.0 fixed a trap on integer overflow and garbage output in **decoding** malformed input (issue #78). The converter calls only `idnaEncoded`; the 3.0.0 encoder's arithmetic cannot overflow a 64-bit `Int` for real input. Not reachable for us | Follow AdGuard, which still pins 3.0.0; fix the address now (urgent item 2) |
| swift-psl | 1.1.193 (`c370fb7`) | 1.1.213 (`39b7536`, 2026-12-02) | 21 data-only commits | Move the pin when convenient |
| Scriptlets | 2.5.1 | 2.6.0 (2026-11-13) | none | Take (item 3); its README has the steps |
| ExtendedCss | 2.3.0 | 2.3.0 | none | Current |
| autoconsent | 17.2.0 | 18.18.0 (2026-12-04; a release a day) | none. 18.0.0 is a major (better heuristic detection, more languages); 18.3.0 drops bare accept-all and reject-all patterns; the rest is rule updates | Take, S-M: check that `CookieBannerRules`' port of `filterCompactRules` still matches the compact format |
| Readability | 0.6.0 | 0.6.0 | GHSA-3p6v-hrg8-8qj7 (low, ReDoS) is fixed in 0.6.0, the version we ship | Current |
| PopupBlocker | 2.5.117 | 2.5.117 stable; betas 2.5.118 and 2.5.119 (options page, dark theme, an icon fix) | none | Current |
| AdGuard Extra | 1.1.38 reviewed | 1.1.41 (Last-Modified 2026-11-19), 923,929 bytes (+61%), SHA-256 `28ed470a…d9b69e7` | Same grants (`unsafeWindow`, `GM_xmlhttpRequest`, `@connect gql.twitch.tv`); no `eval` or `new Function` found by text search | Not shipped. The install sheet already says the fetched file is not the reviewed one. A full review is M (obfuscated) |
| Dark Reader | v4.9.135 tested | v4.9.136 (2026-12-03) | GHSA-jh5x-rphw-x532 (low) was fixed in 4.9.128, older than ours | Not shipped; nothing to do |
| tweetnacl-js | 1.0.3 | 1.0.3 | 16 commits on master since the tag, README and one test fix | Current |
| PDF.js | 6.5.438 | 6.5.438 | GHSA-hq66-cqwq-w95j (high) covers 5.6.83 to below 6.2.108; ours is newer | Current |
| BrownBear | `052389f` | main unchanged; a `nightly` tag at the same commit | none | Current |
| ClearURLs rules | `c080ff4` | `7c30a16` (2026-11-21) | one rule fix, CI validation of the minified file | Refresh with the next list update |
| uAssets | lists | `d7e656b` (2026-12-04), 559 commits | lists only | Fetched at build time |

## wBlock's `wbe` engine

Not released. The newest release is still 3.2.3 (2026-10-30), built on
SafariConverterLib, and no 4.0 tag exists. Main (`d8b81ef`, 2026-12-04) has
143 commits since 2026-11-21, 17 of them in the engine, which now lives in
`Packages/wblock-engine` (crate `wbe` 0.1.0, GPL-3.0-or-later, about 730 KB
of Rust). A comparison page added on 2026-12-03 calls the app "wBlock 4.0
(beta)" and describes the engine as built around uBlock Origin's syntax with
AdGuard and ABP rules translated. The roadmap's condition, "released and
settled for a few months", is not met; check again after a 4.0 tag. One
side note: wBlock now scopes AdGuard Extra to a version-pinned host list
(`10c1cb4`, GPL-3.0), an idea close to our reviewed-hash check.

## New projects

Searched GitHub for new tvOS browsers created or pushed since 2026-11-08,
and every fork of the eight tvOS projects above pushed since then. Worth
watching:

| Repository | Licence | Read through | What it does that we do not |
| --- | --- | --- | --- |
| dennisek-lab/tvOSBrowser (jvanakker fork, 235 commits ahead) | none | `97257b7` (2026-11-21) | YouTube in 1080p60 (item 7); automatic subtitles with whisper.cpp, Turkish included; page translation through private Translation classes; encrypted DNS through a relay with a privacy context; page summary and "ask the page". Ships a prebuilt `whisper.xcframework`: not to be taken |
| vlad-chibisov/AirSurf | MIT (check provenance) | `8d4a423` (2026-11-17) | hls.js `MediaSource` stand-in (item 8); page WebVTT and SRT files added to the system subtitle menu through a local playlist rewrite; an "All Videos on This Page" chooser (C20); a lighter blur on the oldest Apple TVs |
| timi2506/tvOS-Browser | none | `e4c08c3` (2026-11-15) | A Bluetooth mouse through private HID observers and `GCMouse`; AirDrop from the TV through private classes (it also forces AirDrop to Everyone: a system setting, so not for us); any file downloaded and served to the phone over the LAN |
| z3b3n/Navegador-TVOS | none | `01d2010` (2026-11-21) | Web apps without browser chrome, each with its own zoom, user agent and blocking (C32); game controllers (C2) |
| Leo9481/tvOSBrowser-Swift | none | `c2071f4` (2026-12-02) | Shows Brave's adblock-rust 0.13.6 building for `aarch64-apple-tvos`; a spatial navigation engine with shadow DOM, same-origin frames and dialog focus traps |
| akkanferhan/pano | MIT | `6caf6bd` (2026-11-06) | OpenSubtitles search with the user's key; a next-episode countdown. Created 2026-11-05, missed by the 11-08 comparison |
| irchriscott/tvOSBrowser (jvanakker fork) | none | `e346963` (2026-11-14) | A Quality menu in the native player (item 4); third-party scripts blocked on the cheap top-level domains rotating ad networks use |
| shishiv30/tvOSBrowser (jvanakker fork) | none | `f30ad29` (2026-12-01) | A Gamepad API bridge with a test page (C46), and a note on telling controller presses from remote presses |
| blue0rabbit/appletv-casiopea (Nebula fork) | none | `d67b3c7` (2026-11-26) | Focus navigation into players inside cross-origin frames; a POST endpoint a Shortcut can call to open a page |

One fact found on the way, from another project's commit: tvOS WebKit lists
the Siri Remote in `navigator.getGamepads()` (the clickpad press is button
A), so a page that polls game pads sees each OK press twice. Our web
platform note says "present, 0 pads"; worth checking on the TV.

Looked at and dismissed: Salvo7743/ClearBrowse, julibalmer07/tvbrowser,
sojubada/TV-safari (below our tvOS floor), robrons/Lantern,
alvvva/aoligei-appletv, undeaDD/FakeWebKit, liehuu/tvOSBrowser,
davidmessem/tvOSBrowser, reopenpilot/Webby (UIScene and full-bleed pages,
both built), and several media clients that are not browsers.

## Security notes

- **A playlist that lists `file://` addresses** (mrowser `425cec9`). Its
  player followed `file:`, `content:` and `asset:` addresses inside a
  hostile manifest. AVFoundation loads the segment, key and subtitle
  addresses inside a playlist itself, and we check only the top address's
  scheme (`PageVideo`, `MediaRequest`). Measured the same day: AVFoundation
  refuses a `file:` segment but reads `file:` variant and subtitle
  playlists, keys and `#EXT-X-MAP` sections. The bytes are only played, not
  handed to the page, so the impact is low. The open bug
  `docs/bugs/2026-12-04-playlist-file-addresses.md` has the measurements and
  compares the fixes; the complete one is a resource loader for every byte
  (effort M-L).
- **Pop-unders on a thumbnail press** (sofa `63e7fff`): ad abuse, not a
  vulnerability class; item 1.
- Nothing else found. TV Bro's `d71d707` moves a JavaScript bridge to an
  origin-scoped listener; our bridges already check frame and world and
  were in the 2026-12-03 security review.

## Nothing new

| Repository | Branch | Head on 2026-12-04 |
| --- | --- | --- |
| soitswxlfee/Webby | main | `fcbffaa` |
| alan-maldonado/appletv-nebula-browser | main | `0185dba` |
| jvanakker/tvOSBrowser | master | `9b90e0e` |
| merttmugras0-dotcom/appletv-nebula-browser | main | `adfb6a5` |
| stormychel/AeroTV | master | `be43dfc` |
| eugenezimin/AppleTVBrowser | master | `1e4fb82` |
| johncapfull/tvbro | jay | `2cfd08e` |
| fdm96/Orbrisa | main | `cd0efa3` |
| never88gone/HSBTVBrowser | main | `06798dd` |
| leehao178/tvOSBrowser | master | `3f5e7f7` |
| NoMercyLabs/Arrowz-Browser | master | `7767c75` |
| crash101g/tvcouchbrowser | main | no commits since 2026-11-07 |
| mlm-games/browkorf-tv | main | no commits since 2026-10-08 |
| AdguardTeam/SafariConverterLib | master | `175c4b8` (v4.3.2) |
| AdguardTeam/ExtendedCss | npm | 2.3.0 |
| mozilla/readability | npm | 0.6.0 |
| AdguardTeam/PopupBlocker | master | `v2.5.117` (betas only since) |
| DudeAint/brownbear | main | `052389f` |
| dchest/tweetnacl-js | npm | 1.0.3 |
| mozilla/pdf.js | npm | 6.5.438 |

## How this was checked

- `gh api repos/<o>/<r>/compare/<read-through>...<branch>` for every row of
  the watch table; `gh api repos/<o>/<r>` for renames and push dates.
- `npm view <package> time` for the npm libraries, `gh api
  /advisories?ecosystem=…&affects=…` and each repository's
  `security-advisories` for advisories.
- AdGuard Extra: the file fetched from its published address into a downloads
  folder outside the repository, header read, searched for `eval` and `new Function`.
- New projects: repository and code searches on GitHub (tvOS browser, Apple
  TV browser, WKWebView on tvOS, `SDKROOT = appletvos` with `WKWebView`, and
  others) and the fork lists of the eight tvOS projects.
