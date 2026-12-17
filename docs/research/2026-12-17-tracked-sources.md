# Tracked sources, checked on 2026-12-17

This round covers every browser row of
[`SOURCES.md`](../SOURCES.md#watching-for-new-commits) "Watching for new
commits", wBlock (the roadmap's Ongoing watch on `wbe`), forks of every row
that moved, and TV browsers published since the last pass
([2026-12-13](2026-12-13-tracked-sources.md)). The library and list rows
belong to the dependency check of 2026-12-16 (branch
`deps/updates-2026-12-16`); this note only lists what moved there. Each
idea was checked against main at `12b2d665` (after 0.6.0).

We built, ran and installed nothing, and cloned nothing this time: we read
the sources through `gh api`. A repository without a licence gives
ideas and behaviour only, never code; a GPL one the same for us.

## Summary

### Urgent

Nothing urgent, but reading wBlock's and sofa-tv-browser's fixes turned up
two gaps of our own ([Shared bugs](#shared-bugs)): an https-only check that
looks at the first address of a block list or a `@require` and not at where
the redirects end, and site icons that outlive Clear History.

Three rows moved: sofa-tv-browser (26 commits on main, its `app-links`
branch folded in), wBlock (32) and mrowser (README only). Nebula's repository still answers 404, and its copy in
`jacknjill1689/appletv-nebula-browser` stands unchanged with `0185dba`. No
account we cite changed hands: `alan-maldonado` (id 2721809), `soitswxlfee`
and `gumob` (created 2026-07-27, no public repositories) are as before, and
`jleybourne` is still unregistered.

Two items of the 2026-12-13 table are built since: the stream that broke
off reconnects and asks the page for a fresh address (item 1, `0ebd70ab`,
AirSurf's idea), and a full-screen request for a wrapper around a player
frame from another origin opens the native player (item 2, `c6b68a9b`).

### Worth taking, ranked

| # | What | From | Licence | Effort | In our app |
| --- | --- | --- | --- | --- | --- |
| 1 | Check every redirect hop of a block list, its `!#include` files, and a userscript's `@require` and `@resource` files against the https rule, not only the first address. wBlock now refuses an include's redirect that leaves the including file's origin | wBlock `6d71561` (`IncludeResolver.allowsRedirect`) | GPL-3.0 (idea only); our own `FetchRedirectGuard` does the job | S | Missing: [shared bug 1](#1-the-https-rule-sees-only-the-first-address) |
| 2 | Clear site icons with the history. With history off or cleared on exit, sofa keeps only the icons of tiles, bookmarks and the custom search engine, so the icon folder no longer lists the sites visited | sofa-tv-browser `1ed95a4` | GPL-3.0 (idea only) | S | Missing: [shared bug 2](#2-site-icons-outlive-clear-history) |
| 3 | Time the PIN's wait after wrong tries on a clock the user cannot set: time since boot, with the boot told apart, and a wait restarted in full after a restart | sofa-tv-browser `553125b` | GPL-3.0 (idea only) | S-M | Partly. `PINBackoff.remaining` (BrowserCore, `ProfilePINs.swift`) runs on `Date`; `PINRecord.clampFuture` handles a clock set back, and a clock set forward ends the wait. tvOS Settings offers no manual clock that we know of, so only network time could move it; not checked on the TV |
| 4 | Check that AdGuard Popup Blocker's own buttons work (12-13 item 5) | wBlock `f9090fb` | GPL-3.0 (idea only) | S to check | Unchanged |
| 5 | One switch for malware and phishing lists: sofa's "Unsafe and phishing sites" turns on four lists at once and refreshes a list without `Expires` daily, since phishing sites come and go within days | sofa-tv-browser `bac086b` | GPL-3.0 (idea only) | S | Partly. uBlock's catalog offers `urlhaus-1` and `curben-phishing` as separate lists, off by default (`BlocklistCatalog.adGuardDuplicates` names them); `ublock-badware` is on |
| 6 | Strip comment lines and indentation from document-start scripts before injecting them; sofa's three scripts went from 27,377 to 19,828 characters per frame | sofa-tv-browser `ae1a514` | GPL-3.0 (idea only) | S-M | Measured, not built: it shortens our 266,397 characters per frame to 212,897 (lines kept) or 192,229 (Bun), and changes neither the per-frame nor the main frame's cost in the simulator, as WebKit compiles the same text once per process ([note](2026-12-17-injected-script-size.md)) |

From the 2026-12-13 table, items 3 (search engine bounce pages under Block
Automatic Redirects), 4 (Turnstile), 6 (a "still loading" line), 7 (keep an
opener's web view), 8 (hold Select for 2×) and 9 (`InputEvent` for typed
text) stay as they were.

## Shared bugs

Both were found by reading; neither was reproduced. Each needs a failing
test first.

### 1. The https rule sees only the first address

`BlocklistLibrary.fetch` checks `url.scheme == "https"` on the address it
asked for and hands the request to `CappedFetch.data` with no `redirects:`
guard. The app's `Info.plist` sets `NSAllowsArbitraryLoads`, so URLSession
follows a redirect from https to plain http, and the body read from the
http hop passes the check. Every list the TV fetches, catalogs and `!#include` files included, goes
through this function (`GroupConversion.prepare`'s `include`
closure). `CustomBlocklists.isSecure` states the intent: a list's trusted
scriptlets run as page code, "so nobody on the network path may write
them".

`UserscriptInstaller.dependency` checks a `@require` or `@resource`
address the same way, before the fetch; `UserscriptInstaller.data` then
follows any redirect. A `@require` with an integrity fragment is still
caught by its hash.

The same class was fixed for extensions' and userscripts' own requests in
[`bugs/2026-11-15-extension-fetch-redirect.md`](../bugs/2026-11-15-extension-fetch-redirect.md),
which made `FetchRedirectGuard`. Passing it to these two fetches, with
`CustomBlocklists.isSecure` (or https alone for catalog lists) as the rule,
closes the gap.

The risk is small: a network attacker cannot forge a redirect inside
HTTPS, so the list's own server or its CDN has to send the downgrade
first. A redirect to another https host stays allowed, as it is today for
the list itself.

### 2. Site icons outlive Clear History

`FaviconStore` keeps up to 200 icons in `Caches/Favicons`, one file per
origin named by the SHA-256 of `https://host` (`FaviconDiskCache.fileURL`).
Clear History (`BrowserViewController.clearHistory`) and Clear History On
Exit (`clearHistoryIfLeaving`) leave the folder alone; only Clear Cookies &
Website Data and Clear History & Website Data empty it
([`privacy.md`](../privacy.md) says so in its storage table). A hash of an
origin is no secret: hashing a list of sites tells which ones were visited.
The folder is also shared by every profile ([`design/profiles.md`](../design/profiles.md)),
though nothing in the app lists it. Private tabs and Guest store no icons.

sofa-tv-browser's answer keeps the icons the start page and bookmarks show
and deletes the rest when history goes. Ours would be: Clear History and
Clear History On Exit remove every icon whose origin no favourite or
bookmark of any profile uses. It costs a re-fetch of icons only for
sites whose history rows are gone anyway.

## Browsers

### sonalder-darlene/sofa-tv-browser (GPL-3.0)

26 commits on main to `15a0bb0` (2026-12-14 and 2026-12-15), not yet
released. The `app-links` branch (`618d0d0`, `c3c69b0`) went into main as
one commit, `301dc8a`.

| Commit | What it does | For us |
| --- | --- | --- |
| `1ed95a4` | Icons kept only for tiles, bookmarks and the search engine when history is off | Item 2, shared bug 2 |
| `553125b` | The PIN's wait runs on time since boot; Back during the confirmation after a right PIN no longer drops it; hashing off the main thread | Item 3. The Back half has no counterpart: our pad has no confirmation step |
| `bac086b` | "Unsafe and phishing sites": FMHY's list, malware-filter's URLhaus and phishing lists and CERT Polska's list behind one switch, refreshed daily without `Expires` | Item 5 |
| `ae1a514` | Injected scripts without comments and indentation | Item 6 |
| `301dc8a`, `c3c69b0`, `1874a36`, `90fda50` | Links to other apps go out only on the user's own press: a magnet at once, others after a question with Cancel focused; an `intent:` fallback only from the main frame on a press; a tap the app makes by itself is nobody's press | Built for us where it applies: only YouTube's app links open, and only within `RedirectGuard.isUserActivated`, which counts the clicks the browser sends for the user (`BrowserTab.noteUserClick`), never a page's or the app's own script |
| `83efc9c` | A download keeps the type the user confirmed; format characters such as U+202E are removed from file names | Nothing: the app downloads only PDFs, for its own reader |
| `f18e30c` | Bookmark files with unclosed tags read in linear time | Not ours: `TagScanner` (`BookmarkFiles.swift`) never scans the same bytes twice, and a phone's file stops at 1 MB |
| `a08c44a` | Rules with a wildcard domain threw on a page whose host is itself a public suffix (`github.io`) | Not ours: `MediaRequest.site(of:)` falls back to the host when swift-psl gives no answer |
| `7952d86`, `9b58a97` | Its matcher looped on some `||host^` rules; regex rules and nested `!#if` could stall | Not ours: WebKit matches the rules, and `FilterListText.evaluate` keeps one stack entry per `!#if`, in one pass |
| `fb591a3`, `0b30259` | Its local DNS proxy: a whole request head within 10 s, the TV's own addresses refused, a per-run secret | Built for the phone remote: `RemoteServer.requestTimeout` (10 s from the connection to a full request), `HTTPRequest.maxHeaderBytes` (8 KB), pairing and encryption |
| `1303374` | Edit a bookmark; folders and bookmarks in one order the user carries | Built: Move on favourites and bookmarks (`LibraryStore.moveBookmark`), editing from the phone's Library |
| `8baad20` | Typed 5 to 8 digits open a Downloader code | Nothing: the TV installs no apps |
| `54be312` | Compiled bundled lists kept by a CRC of their files, not the version | Built: compiled lists are named by a digest of their JSON |
| the rest | Speed work on its downloads screen, video bar and stream sniffer, APK size, tests and clean-up | Nothing |

### m-salehi-v/mrowser (MIT)

One commit, `137e9c7` (2026-12-14): screenshots and a demo in the README,
site and store text. Nothing.

### Unchanged

Head on 2026-12-17, same as on 2026-12-13: soitswxlfee/Webby `994fc15`,
jvanakker/tvOSBrowser `628526f`, jacknjill1689's Nebula copy `de98faa` and
its six `contrib/` heads, merttmugras0-dotcom `adfb6a5`, AeroTV `be43dfc`,
eugenezimin `1e4fb82`, johncapfull/tvbro `2cfd08e`, Orbrisa `cd0efa3`,
tvOSofaBrowse `753a5f5`, HSBTVBrowser `06798dd`, HSBRemoteBrowserTV
`c30561a`, leehao178 `3f5e7f7`, TV Bro `56f86b6`, Arrowz-Browser `7767c75`,
dennisek-lab `97257b7`, AirSurf `dd8ae93`, timi2506 `e4c08c3`, z3b3n
`01d2010`, Leo9481 `c2071f4`, pano `6caf6bd`, irchriscott `e346963`,
shishiv30 `d06b5dc`, appletv-casiopea `d67b3c7`, tv-akhi `6754a5b`,
WishyBrowser `5e7671a`, luna-atv `d67de3f`. tvcouchbrowser, browkorf-tv,
blvckheart0, tydebeer and hxhlb have not moved since November or earlier.

## wBlock and `wbe`

Main moved from `7739729` to `5543caa` (2026-12-16), with 4.0.2 still
unreleased. Most of it is one batch merged on 2026-12-14 (PR #1268):
hardening of the engine, the extension, the core service and the app,
each commit listing dozens of findings of an automated scanner. The
engine is still changing fast; the roadmap's March 2027 date for judging
it stands.

Read for classes we might share:

- `6d71561`, include fetches: a budget of 200 fetches and 45 s per list,
  line limits, and a redirect allowed only within the including file's
  origin (or http to https on the same host). Our includes are capped at
  32 and two levels deep, inside the list's folder
  (`FilterListText.includeURL`), but their redirects are not checked:
  item 1.
- `6d71561`, list trust: trusted scriptlets now run only from uBlock
  Origin's own `filters/` folder on its official branches and AdGuard's
  filters repository, where any path under `raw.githubusercontent.com/uBlockOrigin/`
  passed before. Not ours: we trust by catalog id as uBlock Origin does
  (`BlocklistCatalog.parseUBlock`, `id.hasPrefix("ublock-")`) and by
  AdGuard's `trustLevel` (`parseAdGuard`), and a list added by address
  runs them only after the TV asked (`ScriptletTrust`).
- `6631004`: `$uritransform` redirects only from trusted lists, and an
  untrusted list can no longer `badfilter` a trusted one's. Not ours:
  SafariConverterLib makes no redirect rules.
- `6d71561`, fetch chain: a list's source is the response's final address.
  Ours resolves includes against the list's own address, which keeps them
  in the folder the user or catalog named.
- `eeaca90`: the content scripts ignore page events whose `isTrusted` is
  false (`pagehide`, `visibilitychange`, clicks on subscribe links,
  gestures for the redirect guard), so a page cannot fake them. Not ours:
  our record of the user's clicks is native (`noteUserClick`), and we have
  no `abp:subscribe` handling.
- `202022c`, `5543caa`, `4ad2e46`, `9c25261`: userscripts with
  `@grant none` in the page world at document start, Safari's
  `executeScript` quirks, the element zapper, keyword search redirects.
  Nothing for us.

## New projects and forks

Searched GitHub for repositories pushed since 2026-12-13 (tvOS browser,
Apple TV browser, tvOS web browser, WKWebView tvOS, appletv browser, tvOS
webview, tvOS Safari, Siri Remote browser, Android TV browser), and the
forks of every row, filtered to those pushed since then.

- **topasis/tvOSBrowser** (no licence, created 2026-12-15, one commit):
  jvanakker's code with agent instruction files and its bundle id
  unchanged. Nothing new.
- **Android TV**: six small browsers created between 2026-12-09 and
  2026-12-14, most without a licence (NOVA TV Browser, Velox, Tasirin,
  Torus, StreamSurf TV, VireoLumaTV). Their descriptions promise ad and
  pop-up blocking and remote-friendly focus. Not read beyond the
  descriptions; worth a look in a later round if one keeps growing.
- **Forks**: two TV Bro forks, one Webby fork and one mrowser fork have
  no commits of their own; an Orbrisa fork changed only its release
  workflow. No fork of jvanakker's was pushed since 2026-12-13.

## Platform

`SOURCES.md` does not track WebKit or tvOS releases; noted here once.
Apple's release feed lists tvOS 27.3 (24K312) and Xcode 27.3 on
2026-12-14, and tvOS 27.4 beta 1 (24K5531f) on 2026-12-15. The bridge
check at engine load ([`engine.md`](../engine.md#checking-the-bridge))
reports a WebKit class or selector a new tvOS removed; the Apple TV's
first run on 27.3 is the moment to read its log. The dependency branch
waits for Xcode 27.3 until 2026-12-21 under the seven-day rule.

## Libraries and lists

Left to the dependency check, which takes ClearURLs `c10b137`,
autoconsent 18.22.0, swift-psl 1.1.218 and SafariConverterLib 4.3.3 and
waits on `@adguard/scriptlets` 3.0.x and the rest. Seen in passing on
2026-12-17: autoconsent 19.2.0 (19.0.0 on 2026-12-14), PopupBlocker
`b14a4be` (CI changes only, no new release), Dark Reader v4.9.137 (not
shipped), AdGuard Extra unchanged (1.1.41, the same size and
Last-Modified).

## How this was checked

- `gh api repos/<o>/<r>` (`pushed_at`, licence) and `commits/<branch>`
  for every browser row; the commit lists of the four that moved; each new
  commit's message and file list; the patches of sofa-tv-browser's
  `1ed95a4`, `553125b` and `c3c69b0`.
- wBlock: the titles of the 32 commits after `7739729`, the messages and
  file lists of 14 of them, the patch of `6631004`, the patches of
  `FilterList.swift`, `IncludeResolver.swift`, `FilterListFetchChain.swift`,
  `FilterDownloadProcessor.swift`, the userscript validation and the user
  style import files in `6d71561`, and the added `isTrusted` checks of
  `eeaca90`'s content scripts.
- Accounts: `gh api users/<name>` for `alan-maldonado`, `jleybourne`,
  `gumob`, `soitswxlfee`, `jacknjill1689` and `futamura`; the branches of
  jacknjill1689's copy, sofa-tv-browser and mrowser.
- New projects: repository searches with `pushed:>=2026-12-13`, then the
  README and file tree of topasis/tvOSBrowser; fork lists filtered to
  `pushed_at >= 2026-12-13`, then `compare` against the upstream.
- Libraries: npm's registry for the latest versions, `gh api` for the
  heads, a `HEAD` request for AdGuard Extra, GitLab's API for ClearURLs.
- Apple's developer release feed for tvOS and Xcode.
- Our side: the code and docs on main at `12b2d665`, searched for each
  class named above; the two shared bugs traced through
  `BlocklistLibrary.fetch`, `GroupConversion.prepare`,
  `UserscriptInstaller`, `CappedFetch`, `Info.plist`, `FaviconStore`,
  `FaviconDiskCache` and `BrowserViewController.clearHistory`.
