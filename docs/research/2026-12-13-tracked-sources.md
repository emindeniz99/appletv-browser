# Tracked sources, checked on 2026-12-13

The owner asked on 2026-12-13 to check everything we track again. This note
covers every browser row of
[`SOURCES.md`](../SOURCES.md#watching-for-new-commits) "Watching for new
commits", wBlock after 4.0.0 (the roadmap's Ongoing watch on `wbe`), tvOS
browsers and forks published since the last pass
([2026-12-08](2026-12-08-tracked-sources.md)), and forks of the rows with
new commits. A parallel check covers our dependencies and pinned libraries;
their rows are left to it. Each idea was checked against main at
`7f114b0b` (v0.5.1).

We built, ran and installed nothing. We read the sources through `gh api`
and blobless clones under `/Volumes/T7Data/downloads/appletv-browser/`. A
repository without a licence gives ideas and behaviour only, never code.

## Summary

### Urgent

Nothing. Two watched facts changed:

1. **TV Bro is BSD-3-Clause now.** `4b60cd0` (2026-12-12) replaced its
   custom licence, which made a modified build name TV Bro in an About
   window, with the plain BSD 3-Clause licence. The name "TV Bro", its icon
   and its application ids moved to a separate `TRADEMARKS.md`: a fork needs
   its own. Code from its master at or after that commit may be copied or
   adapted with the copyright notice, and the About duty is gone.
   `SOURCES.md` now says so. Forks made before the change (tv-akhi,
   browkorf-tv) keep the old licence for their copies.
2. **wBlock released 4.0.1** (2026-12-11), and main has 102 commits since
   `bde0ffa`, many of them fixes to how `wbe` turns exceptions into Safari
   rules. The engine has not settled; the March 2027 date for judging it
   stands. Details [below](#wblock-and-wbe).

Nebula's repository still answers 404. `jacknjill1689/appletv-nebula-browser`
still stands, unchanged, with `0185dba`. No account we cite changed hands:
`alan-maldonado` (id 2721809) and `soitswxlfee` exist as before,
`jleybourne` is still unregistered, and `gumob` is the same account
(created 2026-07-27, no public repositories) the 2026-12-04 note found.

No project fixed a security hole that our code shares
([Security notes](#security-notes)).

### Worth taking, ranked

| # | What | From | Licence | Effort | In our app |
| --- | --- | --- | --- | --- | --- |
| 1 | Reconnect a stream that played and then broke off: reopen it at the same place, up to three times, the first time after asking the page for a fresh link (reload the player's frame, take the playlist it fetches within 20 s). Signed stream links expire after a few minutes and then answer 403 | AirSurf `dd8ae93` | MIT (its layout follows jvanakker's unlicensed code; check the file before copying) | M | Missing. A mid-play failure (`failedToPlayToEndTimeNotification` in `NativeVideoPlayer`) shows the error alert, which closes the player. For a stream the browser's loader checked, the alert offers Play Without Checking once, which resumes at the same place with the old link |
| 2 | Open the native player when a page asks full screen for a wrapper around a player frame from another origin. The top document holds no video, so TV Bro now tells the frames inside the full-screen element by `postMessage`, and their video counts while it fills its frame | TV Bro `e0a6bcc` | BSD-3-Clause | M | Missing. `PageFunctions.fullscreenVideo` looks in the requesting document and its shadow roots only. With no video there, the page goes full screen in WebKit with the site's own player and no native player. Frames that ask themselves already work |
| 3 | Let a search engine's bounce page through Block Automatic Redirects. wBlock excludes Brave Search's `/go/`, Bing's `/ck/a` and DuckDuckGo's `/l/` from its redirect guard | wBlock `3920898` | GPL-3.0 (idea only) | S | Probably broken when the setting is on (off by default). By reading `AutomaticRedirects.verdict`: the click's activation ends when the bounce page commits, its script then goes to another site not in the chain, and the guard stops it. ClearURLs unwraps Google's `/url` and DuckDuckGo's `/l/` on the click, so those never reach the guard; Bing and Brave Search, both in our engine list, do. Write the test first |
| 4 | Check that Cloudflare Turnstile passes with blocking on (12-08 item 1) | wBlock `b9d3f01` | GPL-3.0 (idea only) | S to check | Unchanged; nothing new bears on it. wBlock 4.0.1 still keeps its scripts out of the challenge frames |
| 5 | Check that AdGuard Popup Blocker's own buttons work: its alert's "Manage preferences" and "Show" call `window.open`, which its own patch of `window.open` in the page catches. wBlock now runs the script with the unpatched `open` | wBlock `f9090fb` | GPL-3.0 (idea only) | S to check | Unknown. The userscript README says the settings button opens the options page through our pop-up rule; nobody tried it with the patch in place |
| 6 | A "still loading" line after 15 s without progress (12-08 item 2) | sofa-tv-browser `3641a4b` | GPL-3.0 (idea only) | S-M | Unchanged. Item 1 would cover the case where loading stops after playback began |
| 7 | Keep a tab's web view while a window it opened is open. TV Bro unloads background tabs past a limit set by the device's memory and spares a tab whose window another tab is | TV Bro `fac7dd5` | BSD-3-Clause | S-M | Partly. `LiveEngines` (four live tabs) and `IdleTabs` (five minutes) spare loading, playing and typed-into tabs, not an opener. A sign-in window that answers through `window.opener` after its opener was freed finds no opener; untested |
| 8 | Hold Select for 2× in the full-screen player (12-08 item 3) | sofa-tv-browser `2cf52ae`, `efa6da8` | GPL-3.0 (idea only) | S-M | Unchanged |
| 9 | Send typed text as `InputEvent` (`inputType: insertText`) after focusing the field, not a plain `Event('input')` | jvanakker `442e8e4` | none (idea only) | S | Mostly built. `PageFill.focusedValue` already calls the prototype's `value` setter, the part React needs. Worth doing only for a site that ignores our text |

From the 12-08 table, items 4 (probably built) and 5 (WebRTC, L) stay as
they were.

## Browsers

### jvanakker/tvOSBrowser (no licence)

Moved for the first time since March: `442e8e4` (2026-12-08), merged as PR
#75 from a contributor's fork in `628526f` (2026-12-10). Its text prompt
wrote `target.value = text`, which React ignores, since React tracks the
value through the instance. The fix calls the `value` setter of the
element's prototype chain, focuses the field first, and sends an
`InputEvent` with `insertText` or `deleteContentBackward`, then `change`,
and `requestSubmit()` before `submit()`. We did both halves already
(`PageFill`, `PageFunctions.pressEnter`) except the `InputEvent`; item 9.

### just-better-code/tvOSofaBrowse (no licence)

Eight commits to `753a5f5` (2026-12-12), versions 2.22.8 to 2.22.11:

| Commit | What it does | For us |
| --- | --- | --- |
| `6683474` | Built with the tvOS 27.2 SDK, the app trapped at launch in `UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`: an app linked against SDK 27 must adopt scenes. After the move to a scene, `UIScreen.focusedView` threw on a Center press; it now asks the window's focus system | Built: we have a `SceneDelegate` and ask `UIFocusSystem` |
| `f45ea92` | Up and Down scroll what is under the visible pointer, frames from other origins included, through wheel events | Built: `PageScroll` scrolls the element under the pointer and asks a frame from another origin (`FrameClickTarget`) |
| `df63ed3` | An in-place update stalled with PlugInKit's "plugins are busy" for the Top Shelf extension, and finished once the extension and the app were closed. They removed the extension | Device note: our Top Shelf extension serves favourites. If an install stalls, quit the app before debugging |
| `753a5f5` | A shield and spinner on the blank page while filters prepare; pointer moves sent into frames from other origins as synthetic events; left and right go back and forward on plain pages | Not needed: our pages load at once with the lists already compiled (`ContentBlocker`, step 2), and our hover is WebKit's own, trusted, frames included (`PointerHover`) |
| `4c6dea7`, `75da314`, `0838e7e`, `becc809` | Top Shelf art, signing scripts, an iPad WebKit test bench | Nothing |

### never88gone/HSBRemoteBrowserTV (no licence)

Three commits to `c30561a` (2026-12-13): store screenshots for a macOS
build, a desktop store for a language model's API key synced to the phone,
and voice control of a computer. Nothing for a browser.

### truefedex/tv-bro (BSD-3-Clause since `4b60cd0`)

32 commits to `56f86b6` (2026-12-12, v3.2.0 and v3.2.1). Besides the
licence (urgent item 1), menus, translations and F-Droid recipes:

| Commit | What it does | For us |
| --- | --- | --- |
| `e0a6bcc` | Full screen for a wrapper of another site's player frame; the Referer of `strict-origin-when-cross-origin` for the built-in player, playlists and downloads, since a CDN refused the frame's full address | Item 2. The Referer half is built: `MediaRequest.referrer` follows that policy |
| `fac7dd5` | Background tabs keep their page only up to 1, 2 or 4 by the device's RAM; a tab whose window another tab is, or whose media plays, keeps it | Item 7 |
| `8a437b6` | A new window whose first navigation went to an app closes, and the opener shows again | Built: an empty tab returns to its opener (`TabOpeners`) |
| `e8dd927` | The profile chooser asks again whenever the lock delay passed, not only at a cold start | Built: Lock After (`Profiles`, `ProfileRelaunch`) |
| `a6f5241`, `55b010d`, `cb9d891` | Third-party cookies isolated in GeckoView; mixed images and media allowed in WebView; a crash on Fire OS client hints | WebKit does these itself, or they are Android only |
| `7940635`, `fab7703`, `507bf59`, `f26370a` | Ask before a page's download; links opened in other apps shown as visited; "Speak now" once the recognizer is ready; a Click action | Nothing: no downloads on tvOS, and the rest is Android's |

### vlad-chibisov/AirSurf (MIT)

One commit, `dd8ae93` (2026-12-09, 1.0.2): a pointer magnet, typing from a
phone through a local web page opened by QR code, the chosen voice-over
kept in the native player, and the reconnect of item 1. It logs the last
six entries of the item's error log on each failure; we log them only in
test mode (`TestMode.mediaAddressLog`). We built the magnet (`PointerMagnet`) and phone typing
(the remote).

### halgurdh/tv-akhi

One commit, `6754a5b` (2026-12-10): an Android App Link for the project's
own site. Nothing.

### sonalder-darlene/sofa-tv-browser (GPL-3.0)

Main is unchanged at `29549f2`. A new branch, `app-links` (`618d0d0`,
2026-12-13), hands a clicked link to another app: a magnet at once, any
other scheme after a question whose Cancel has the focus. A page that opens
an app link by itself stays stopped. Built: `AppLinks` needs the user's
click (`isUserActivated`).

### Unchanged

One line each; head on 2026-12-13, same as on 2026-12-08.

| Repository | Head |
| --- | --- |
| soitswxlfee/Webby | `994fc15` |
| jacknjill1689/appletv-nebula-browser | `de98faa` (main); the six `contrib/` heads unchanged |
| merttmugras0-dotcom/appletv-nebula-browser | `adfb6a5` |
| stormychel/AeroTV | `be43dfc` |
| eugenezimin/AppleTVBrowser | `1e4fb82` |
| johncapfull/tvbro | `2cfd08e` |
| fdm96/Orbrisa | `cd0efa3` |
| never88gone/HSBTVBrowser | `06798dd` |
| leehao178/tvOSBrowser | `3f5e7f7` |
| m-salehi-v/mrowser | `1639d3a` (main; only its weekly block-list branches moved) |
| NoMercyLabs/Arrowz-Browser | `7767c75` |
| dennisek-lab/tvOSBrowser | `97257b7` |
| timi2506/tvOS-Browser | `e4c08c3` |
| z3b3n/Navegador-TVOS | `01d2010` |
| Leo9481/tvOSBrowser-Swift | `c2071f4` |
| akkanferhan/pano | `6caf6bd` |
| irchriscott/tvOSBrowser | `e346963` |
| shishiv30/tvOSBrowser | `d06b5dc` |
| blue0rabbit/appletv-casiopea | `d67b3c7` |
| wishissue/WishyBrowser | `5e7671a` |
| Joshlucpoll/luna-atv | `d67de3f` |
| crash101g/tvcouchbrowser, mlm-games/browkorf-tv | no commits since 2026-11-07 and 2026-10-08 |

## wBlock and `wbe`

4.0.1 came out on 2026-12-11; main is at `7739729` (2026-12-13), with the
version set to an unreleased 4.0.2. The release makes the default lists'
Safari JSON 37% smaller, so every default network rule fits in one content
blocker, and plans 2.7 times as fast.

Commits read for classes we might share:

- `47ca2b0`, `975e1e8` (2026-12-13): an exception whose condition the
  engine could not express (AdGuard's `$stealth`, a strict third-party
  restriction, a regular expression it cannot translate) became an
  exception for every site and address, and turned network blocking off
  everywhere. Not ours: SafariConverterLib throws on a modifier it does not
  know (`NetworkRule.swift`, "Unsupported modifier") and drops the whole
  rule.
- `828244c`: host rules without a type no longer block a top-level page in
  `wbe`. A design choice of theirs; we show our blocked-page screen
  (`BlockedPage`) as uBlock Origin does.
- `ceca2a7`: AdGuard's lists now come from its Chromium and iOS builds,
  because its Safari builds leave out `$redirect` rules. That suits their
  engine, not ours: our converter has no redirects, and the Safari builds
  keep the trusted scriptlets. AdGuard Base on 2026-12-13: the optimized
  Safari build holds 294 rules naming `trusted-`, the full Safari build
  311, the Chromium build 318; only Chromium has redirects (721).
- `9e4ef7e`: WebKit ignores `display: none` on `::placeholder`, so a hide
  rule for placeholder text does nothing in a content blocker. Ours behaves
  the same; no list we bundle was checked for such rules.
- `f9090fb`: Popup Blocker's own buttons; item 5.
- `3920898`: search engine bounce pages; item 3.
- `a717232` (binary `GM_xmlhttpRequest` bodies) and `54e5341` (Trusted
  Types on injection): built. `UserscriptRuntime` sends `ArrayBuffer`
  bodies, and our scripts go in as `WKUserScript`s, which Trusted Types do
  not cover.
- `7fc549b`: `0xdead10cc` crashes from file locks held in an app-group
  container while suspended. We hold no such lock.
- `d31df26` upgrades `@adguard/scriptlets` to 3.0.0. That pin belongs to
  the dependency check.

## New projects and forks

Searched GitHub for repositories pushed since 2026-12-08 (tvOS browser,
Apple TV browser, tvOS web browser, WKWebView tvOS, Siri Remote, appletv
browser, tvOS webview, tvOS Safari), and the forks of every row with new
commits. No new general web browser for the TV turned up. Three new Apple
TV apps load the web, none as a browser: a one-site wrapper with a pointer
(no licence), a Douyin client that falls back to a hidden web view (GPL-3.0),
and a phone-remote home screen whose tvOS part talks to an Android TV
(MIT).

Forks with commits of their own: one of jvanakker's adds an IPA build
workflow (`c14b5a5`); a TV Bro fork renames the app and turns its cursor
off by default; qmsweb/mrowser added 84 commits of channel players. Nothing
for us. The contributor fork behind jvanakker's PR #75 has three more
branches, none ahead of master.

## Security notes

- **Widened exceptions** (wBlock `47ca2b0`, `975e1e8`). Not ours: the
  converter drops a rule with an unknown modifier instead of dropping the
  modifier.
- **A local typing page** (AirSurf `dd8ae93`). Its phone page is plain
  HTTP on the LAN with a random token in the path. Our remote encrypts and
  pairs ([`remote.md`](../remote.md)).
- **App-group file locks at suspension** (wBlock `7fc549b`): none in our
  code.

## How this was checked

- `gh api repos/<o>/<r>` and `commits/<branch>` for every browser row and
  wBlock; `compare/<read-through>...<branch>` for the seven that moved;
  each new commit's message and file list, and the patches of `442e8e4`,
  AirSurf's player and coordinator in `dd8ae93`, TV Bro's `e0a6bcc`
  (`media_controls.js`) and `4b60cd0`, wBlock's `47ca2b0`, `975e1e8`,
  `828244c`, `3920898` and the comments of `f9090fb`, and
  tvOSofaBrowse's changelog and history entries.
- Accounts: `gh api users/<name>` for `alan-maldonado`, `jleybourne`,
  `gumob`, `soitswxlfee`, `jacknjill1689` and `futamura`; branches of
  jacknjill1689's copy, sofa-tv-browser and mrowser.
- AdGuard Base in three builds from `filters.adtidy.org`, counted with
  `grep -c`.
- New projects: repository searches with `pushed:>=2026-12-08`, then each
  candidate's README; fork lists filtered to `pushed_at >= 2026-12-08`,
  then `compare` against the upstream.
- Our side: the code and docs on main at `7f114b0b`, searched for each
  class named above.
