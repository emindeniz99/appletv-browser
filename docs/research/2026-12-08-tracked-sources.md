# Tracked sources, checked on 2026-12-08

The owner asked on 2026-12-08 whether anything we track has new commits.
This note covers every row of
[`SOURCES.md`](../SOURCES.md#watching-for-new-commits) "Watching for new
commits" except the libraries, wBlock's `wbe` engine (the roadmap's Ongoing
watch), tvOS browsers and forks published since the last pass
([2026-12-04](2026-12-04-tracked-sources.md)), and forks of the tracked
repositories with new commits. A second check the same day covers our
dependencies and pinned libraries; their rows are left to it. Each idea was
checked against main at `790bb979`, after this morning's four fix branches.

We built, ran and installed nothing. We read the sources through `gh api`.
A repository without a licence gives ideas and behaviour only, never code.

## Summary

### Urgent

1. **Nebula's repository is gone.** `alan-maldonado/appletv-nebula-browser`
   answers 404 to the API and redirects nowhere; it went private or was
   deleted between 2026-12-04 and 2026-12-08. The account still exists, so
   nobody else can take the name. Five file headers
   (`NativeVideoPlayer.swift`, `AccentTheme.swift`, `HomePage.swift`,
   `SearchEngine.swift`, `WebsiteCaches.swift`), `SOURCES.md` and four
   research notes cite it at `0185dba`. That commit is still readable in
   `jacknjill1689/appletv-nebula-browser`, which GitHub now shows as the
   root of the fork network. This branch points the `SOURCES.md` rows
   there. The headers can keep naming the original: they record where an
   idea came from, and the commit ID still identifies it. The roadmap's
   Ongoing line "Review new Webby and Nebula commits" has no Nebula to
   review; that change belongs to the roadmap's owner. Effort S.
2. **wBlock released `wbe`.** wBlock 4.0.0 (2026-12-05) replaces
   SafariConverterLib with its Rust engine. The roadmap waits until it "has
   settled for a few months", so the comparison is due in March 2027 at the
   earliest. Nothing to do now; details [below](#wblock-and-wbe).

The Webby rename from the last pass is finished: the `upstream` remote,
`README.md` and `docs/webby-guide.md` use `soitswxlfee/Webby`, and
`jleybourne` was still unregistered on 2026-12-08. Only the 2026-11 research
notes keep the old address, as history.

No project fixed a security hole that our code shares. The checks are in
[Security notes](#security-notes).

### Worth taking, ranked

| # | What | From | Licence | Effort | In our app |
| --- | --- | --- | --- | --- | --- |
| 1 | Check that Cloudflare Turnstile passes with blocking on. wBlock users failed it until wBlock kept its scripts and rules out of the challenge frames | wBlock `b9d3f01`, issue #1167 | GPL-3.0 (idea only) | S to check; S-M to fix | Unknown. Only the bundled PopupBlocker excludes `challenges.cloudflare.com`. Test with the default lists, then with AdGuard Extra (its tinyShield wraps built-ins) and Dark Reader on |
| 2 | Say so when a full-screen video stays stuck loading: a line after 15 s without progress, gone when the video moves | sofa-tv-browser `3641a4b` | GPL-3.0 (idea only) | S-M | Partly. AVKit shows its spinner, and `PlaybackLoader` ends a silent stream with an error after `streamSilenceTimeout`. Nothing tells the user why the wait is long |
| 3 | Hold Select for 2× in the full-screen player; let go and the old speed returns. A remote that sends one press without repeats gets 2× until the next key | sofa-tv-browser `2cf52ae`, `efa6da8` | GPL-3.0 (idea only) | S-M | New. First check what AVKit's player does with a held Select on tvOS 27; it may keep the press for itself |
| 4 | An element-hiding exception for an ad-blocker bait that EasyList's generic rule hides | sofa-tv-browser `dd21965` | GPL-3.0 (idea only) | S to verify | Probably built. AdGuard Base carries the same exception, and EasyList and AdGuard Base share the `ads` group, so the converter applies it. A group that continues in `ads-2` would separate them; wBlock 4.0 splits lists across slots and keeps `@@` rules beside the rules they cancel |
| 5 | WebRTC for pages through a native bridge: a page-side `RTCPeerConnection` polyfill backed by a native WebRTC library, the video drawn above the page | luna-atv | none (ideas only) | L | New. tvOS WebKit has no WebRTC. Its library is a 2.1 GB prebuilt framework: not to be taken |

From the last pass's table, items 1, 2, 3, 5 and 6 are built. Item 4, the
stream quality choice in the native player, and items 7 to 10 stay open.

One contradiction to settle on the TV. The last pass quoted another
project: tvOS WebKit lists the Siri Remote in `navigator.getGamepads()`.
luna-atv's README says `getGamepads()` stays empty, and its `b48383e`
reads the Siri Remote through GameController's physical input profile
because the second-generation remote reports every click as button A.
Candidate C46 (game controllers for page games) needs the answer.

## Browsers

### soitswxlfee/Webby, our base

Main is `994fc15` (2026-10-30). Nothing new. Our history holds that commit
as `fcbffaa`: the rewrite that kept the original author's team and key
identifiers out of our repository changed two files in it, so the IDs
differ. Both carry the same message and date. The 2026-12-04 note gave our
ID as Webby's.

### alan-maldonado/appletv-nebula-browser

Gone; urgent item 1.

### jacknjill1689/appletv-nebula-browser (no licence)

No new commits on main or the six `contrib/` branches. It is now the root
of Nebula's fork network and holds `0185dba`.

### just-better-code/tvOSofaBrowse (no licence)

One commit, `c6d7bc6` (2026-12-06, 2.22.6): a Top Shelf extension whose
banner counts down the days left on the installed provisioning profile.
Nothing to take: our Top Shelf shows favourites. One device note in its
guide: after an in-place update the banner failed to load until the Apple
TV restarted (a stale PlugInKit path). If our Top Shelf goes blank after an
install, try a restart before debugging.

### never88gone/HSBRemoteBrowserTV (no licence)

Three commits to `e634cdb` (2026-12-07). `5344f6a` is a version bump, and
`e634cdb` adds a desktop host in Flutter that the phone controls over TLS.
`7af5f6a` fixes a pairing race and removes a fallback that paired with a
fixed key when the phone had no record for the TV. See
[Security notes](#security-notes).

### sonalder-darlene/sofa-tv-browser (Android; GPL-3.0)

Ten commits, `37a9ea8...29549f2` (2026-12-07, version 1.3.2). Five are
version, README, list refresh and Gradle commits.

| Commit | What it does | Verdict |
| --- | --- | --- |
| `a9b1067` | Scrolling drags a made-up finger from under the pointer; near an edge the drag left its rectangle and nothing scrolled. The finger now starts where the move has room | Not ours: `PageScroll` scrolls the element under the pointer by script, with no made-up drag |
| `2cf52ae`, `efa6da8` | Hold OK for 2× in the full-screen player | Item 3 |
| `3641a4b` | "The video is still loading" after 15 s without progress | Item 2 |
| `dd21965` | Built-in exception for an ad-blocker bait | Item 4 |

### shishiv30/tvOSBrowser (no licence)

Two commits to `d06b5dc` (2026-12-05). A held Select plays the video under
the pointer full screen and leaves it again. A short Back on a plain page
opens search. The Back hold went because tvOS may leave the app on it.
Play/Pause opens its menu on release, or when the press is cancelled.
Switch Pro and Joy-Con shoulder buttons get read in the gamepad's
value-change handler too, since those controllers skip the buttons' own
handlers. We have the Back hold as the system's (`remote-controls.md`), and
our Play/Pause tap and hold run on gesture recognizers, which see a cancel.
The shoulder note matters only once we bridge game pads (C46).

### Joshlucpoll/luna-atv (new, no licence)

Created 2026-12-07, seven commits to `d67de3f`. It runs Amazon Luna's own TV
web app in tvOS's private `WKWebView`, as we run pages. Four scripts in
the page reach native code: a WebRTC polyfill over LiveKit's WebRTC build
(item 5), a W3C gamepad from GameController input, tvOS text entry for web
fields, and recently played games for the Top Shelf. Each tvOS user gets
their own sign-in through `runs-as-current-user`, which we carry too.

### Unchanged

One line each; head on 2026-12-08, same as on 2026-12-04.

| Repository | Head |
| --- | --- |
| jvanakker/tvOSBrowser | `9b90e0e` |
| merttmugras0-dotcom/appletv-nebula-browser | `adfb6a5` |
| stormychel/AeroTV | `be43dfc` |
| eugenezimin/AppleTVBrowser | `1e4fb82` |
| johncapfull/tvbro | `2cfd08e` |
| fdm96/Orbrisa | `cd0efa3` |
| never88gone/HSBTVBrowser | `06798dd` |
| leehao178/tvOSBrowser | `3f5e7f7` |
| truefedex/tv-bro | `4cc2040` |
| m-salehi-v/mrowser | `1639d3a` (main; only its weekly block-list branches moved) |
| NoMercyLabs/Arrowz-Browser | `7767c75` |
| dennisek-lab/tvOSBrowser | `97257b7` |
| vlad-chibisov/AirSurf | `8d4a423` |
| timi2506/tvOS-Browser | `e4c08c3` |
| z3b3n/Navegador-TVOS | `01d2010` |
| Leo9481/tvOSBrowser-Swift | `c2071f4` |
| akkanferhan/pano | `6caf6bd` |
| irchriscott/tvOSBrowser | `e346963` |
| blue0rabbit/appletv-casiopea | `d67b3c7` |
| halgurdh/tv-akhi | `fd58b13` |
| wishissue/WishyBrowser | `5e7671a` |
| crash101g/tvcouchbrowser, mlm-games/browkorf-tv | no commits since 2026-11-07 and 2026-10-08 |

## wBlock and `wbe`

wBlock 4.0.0 came out on 2026-12-05 with `wblock-engine` in place of
SafariConverterLib. Main is at `bde0ffa`, 43 commits after `d8b81ef`,
with the version set to an unreleased 4.0.1. The release notes describe
the engine as built around uBlock Origin's syntax, still reading AdGuard
and ABP lists. It packs rules across
up to five Safari content blockers and splits a list too large for one,
keeping each `@@` exception in the slot of the rules it cancels. We never
split a list (`BlocklistGrouping`); a group that outgrows 150,000 rules
continues in a second one, where the first group's exceptions do not reach.
The `ads` group (about 118,000 rules when last measured) fits.

Commits read for classes we might share:

- `b9d3f01`: Turnstile; item 1.
- `c565690`: an install or update fails when a `@require` or `@resource`
  cannot be fetched. Ours fails on a `@require` and installs without a
  missing `@resource` on purpose, naming it on the sheet
  (`UserscriptInstaller`).
- `71a14b2`: plain `!important` `:style()` rules go into user CSS. We put
  the advanced rules' CSS in user style sheets since `febc0d4`.
- `b655c90`: their normalisation to uBlock's scriptlets dropped AdGuard's
  `asap stay` default for `remove-attr`. Not ours: we run AdGuard's own
  scriptlets.
- `0c4243b` and the release's cross-site redirect protection: built, as
  Block Automatic Redirects (`RedirectGuard`).

The roadmap asks for a few settled months before judging `wbe` against
SafariConverterLib; ask again in March 2027.

## New projects and forks

Searched GitHub for repositories pushed or created since 2026-12-03 (tvOS
browser, Apple TV browser, tvOS web browser, WKWebView tvOS, Siri Remote,
and tvOS or Apple TV alone), and the forks of every browser above pushed
since then. Only luna-atv is a new web-page app for the TV; it has its own
section above. The rest were media players, launchers for other TVs and
remotes.

Forks with commits of their own:

| Fork | Licence | What it adds | For us |
| --- | --- | --- | --- |
| mkfzdmr/tvOSBrowser (jvanakker), merging KJRRR/tvOSBrowser `86c077c` | none | The hover check ran JavaScript synchronously from `touchesMoved:`, spinning the run loop inside event delivery; tvOS 27 traps the re-entered `sendEvent:`. Hover now reads a cached value, and the spin stops after 2 s | Not ours; see [Security notes](#security-notes) |
| sedatozturk80-code/tvOSBrowser (jvanakker) | none | A Turkish interface, preset favourites, a block list, and the same hover freeze fixed with an asynchronous query (`7316b53`) | Nothing new |
| P403n1x87/tv-bro (TV Bro, 238 commits ahead) | TV Bro's | A user agent kept on embedded stream requests, magnet links made clickable, a download folder, and `d0330c1`, which strips `sandbox` from frames so players play | Built: `PlaybackRequestRules` sends the tab's user agent and cookies. We do not weaken a frame's sandbox |
| chgy188/WebvideoOnTV (TV Bro) | TV Bro's | A single stream goes to the native player, several open a chooser; an error dialog for an unreachable site | Built |
| qmsweb/mrowser, abiqnurmagedov17/mrowserX (mrowser) | MIT | Site-specific channel players; downloads, SFTP, translations | Nothing |
| joseuirre/AirSurf, Harekam/AppleTVBrowser | | An IPA build workflow; no commits | Nothing |

## Security notes

- **A fixed pairing key** (HSBRemoteBrowserTV `7af5f6a`). With no stored
  record for a TV, the phone app paired with a key written into its source.
  Ours has no such fallback: `RemotePairing.generate()` makes each code,
  and the test secrets come only from launch arguments, which the
  distribution build does not read (`LaunchArguments`, `#if !DISTRIBUTION`).
- **Re-entered event delivery** (KJRRR `86c077c`, sedatozturk80 `7316b53`).
  This one crashes the app rather than exposing anything. Their pointer
  waited for a page's answer by spinning the run loop inside `sendEvent:`,
  and tvOS 27 traps on that. A search of `Browser/` and BrowserCore found
  no `RunLoop` spin or semaphore wait; we evaluate JavaScript
  asynchronously.
- **Bot checks** (wBlock #1167): item 1.
- **Frame sandboxes** (P403n1x87 `d0330c1`): a weakening we do not copy.

## How this was checked

- `gh api repos/<o>/<r>` and `compare/<read-through>...<branch>` for every
  browser row of the watch table, then each new commit's message and file
  list; the patches of `7af5f6a`, `86c077c` and shishiv30's `9896141`.
- Renames: `gh api users/<name>` for `jleybourne`, `alan-maldonado` and
  `gumob`; `git remote -v` and a search of the repository for the old
  addresses.
- New projects: repository searches with `pushed:>=2026-12-03` and
  `created:>=2026-12-04`, and the fork lists of every browser row.
- Our side: the code and docs on main at `790bb979`, searched for each
  class named above.
