# News from other browsers, checked on 2027-01-01

What is new since the last rounds ([2026-12-04](2026-12-04-tracked-sources.md),
[2026-12-08](2026-12-08-tracked-sources.md),
[2026-12-13](2026-12-13-tracked-sources.md),
[2026-12-17](2026-12-17-tracked-sources.md)) in the browsers we follow, in
WebKit and in tvOS, and what we should do about it. Compared with main at
`e14e66f6`.

**Newer:** [what changed by 2027-01-02, which rows are done, and every project
in one table](#2027-01-02-what-changed-since-and-the-whole-picture).

Nothing was built, run or installed, and no Apple TV was touched. Code was
read on GitHub only. Most of these projects have no licence or a GPL one:
they give ideas, never code. Library and list versions belong to the
dependency check, not to this note.

## In short

| | What is new | What it means for us | Do it? | Size |
| --- | --- | --- | --- | --- |
| 1 | [tvOS 27.3.1](#tvos-273-and-2731) closes a hole in how certificates are checked; 27.3 closes seven in WebKit | The Apple TV should have it, and the app has to be looked at once on it | **Yes** | 30 to 60 min on the TV |
| 2 | wBlock's redirect guard stopped [every link opened from X](#1-links-from-x-stop-at-tco) | Ours does the same when Block Automatic Redirects is on (off by default) | **Yes** | under 1 h |
| 3 | Lantern turned passkeys off because [a passkey request stopped its app](#2-a-passkey-request-may-stop-the-app) on the Apple TV | We leave them on and never tried a request | **Yes, check first** | 15 min on the TV, then under 1 h |
| 4 | Lantern [draws pages with fewer pixels](#draw-pages-with-fewer-pixels) on a 4K TV, to save memory | Our pages end at the memory limit too | **Yes, a trial** | 1 to 2 h, then 2 to 3 h |
| 5 | Two cookie lists together [reload Threads for ever](#3-two-cookie-lists-can-reload-a-page-for-ever) in wBlock | Possible here only if someone turns both lists on | Maybe | 1 to 2 h |
| 6 | Lantern: click a blocked pop-up's button again and it opens | We only say "Blocked a pop-up"; the way out is Website Settings | Maybe | 1 to 2 h |
| 7 | People add a [ready-made app file](#an-app-file-without-a-mac) to forks, one of ours among them | Our releases have none, so everybody needs a Mac | Maybe, the owner's choice | 3 to 5 h |
| 8 | [tvOS 27.4 beta](#tvos-274-beta) no longer repairs a server's incomplete certificate chain | A few badly set up sites will stop opening. Our list servers are fine | No, wait for reports | – |
| 9 | [Webby](#webby), our base | Nothing new since 2026-10-30 | No | – |

Sizes are estimates, without the merge gate.

## tvOS and WebKit

### tvOS 27.3 and 27.3.1

- **27.3.1 (24K330), 2026-12-21:** one fix, in `boringssl`: "An attacker in a
  privileged network position may be able to intercept network traffic"
  ([Apple](https://support.apple.com/en-us/150289)). This is the system's own
  check behind https, so no change in the app helps a TV that lacks it.
- **27.3, 2026-12-14:** seven WebKit entries, among them data read across
  sites and memory corruption by a page
  ([Apple](https://support.apple.com/en-us/150146)). The
  [developer notes](https://developer.apple.com/documentation/tvos-release-notes/tvos-27_3-release-notes)
  do not mention WebKit.
- **Reports of breakage:** none found for web views on tvOS 27.3. A search
  that finds nothing proves little here; few people run such apps.
  jvanakker's pull request 76 says it was used on
  [tvOS 27.3.1](https://github.com/jvanakker/tvOSBrowser/pull/76).

**To do:** update the TV, start the app once, read the bridge check in the
log ([`engine.md`](../engine.md#checking-the-bridge)), then go through the
video and full screen items of the
[device checklist](../device-checklist.md). Our testing so far ran on 27.2
and 27.2.1.

Changes in the
[Safari 27.3 notes](https://developer.apple.com/documentation/safari-release-notes/safari-27_3-release-notes)
(2026-12-14) that touch what we do. The notes name iOS, iPadOS, visionOS and
macOS and not tvOS, so that they apply is likely and **not confirmed**:

| Change | For us |
| --- | --- |
| Media Source playback no longer stalls for good after a video track is flushed; seeking to a part not loaded yet no longer pauses the video | Good for YouTube and page players |
| A live HLS stream no longer sends false `pause` and `ended` events at the live edge | Good for live streams in a page |
| `requestFullscreen()` now uses up the click | Look at it in the full screen check: a page that asks for full screen and then opens a window gets no window |
| Several windows can open from one click | No change: `PopupGuard` gives one window for each click and refuses the rest |
| A script the app runs no longer uses up the page's click ("Copy to clipboard" failed the first time) | Good: we run scripts around clicks |
| Invalid header values are refused; streaming uploads; `Temporal`; CSS `if()` and `attr()` | Come for free |
| Adaptive Dark Mode, with `color-scheme: only light` to opt out | Listed as a Safari feature. tvOS 27.2 had no switch for it ([note](2026-11-16-dark-pages-alternatives.md#webkits-adaptive-dark-mode)); look for the switch again on 27.3 before more work on Dark Pages |

### tvOS 27.4 beta

Beta 1 came on 2026-12-15, a second build on 2026-12-22
([releases](https://developer.apple.com/news/releases/)). Its one note: the
system no longer fetches a missing intermediate certificate by itself
([notes](https://developer.apple.com/documentation/tvos-release-notes/tvos-27_4-release-notes)).
A site whose server sends an incomplete chain will fail with a certificate
error, in every browser on the system.

Checked on 2027-01-01: eleven servers the app fetches from (the block lists,
AdGuard Extra, SponsorBlock, GitHub, GitLab) all send their intermediate
certificates. Nothing to fix. If people report such sites after 27.4, the
error page could name the cause.

### WebKit's source

- **No JIT for the Apple TV.** A change of 2026-12-11 gives the simpler JIT
  to WebKit's Enhanced Security processes, and says "watchOS and tvOS devices
  are unchanged"
  ([`4993398`](https://github.com/WebKit/WebKit/commit/49933984b)). The
  answer in [our note](2026-11-17-tv-jit.md) stands.
- **WebRTC is built for tvOS, for HomeView**
  ([`2b49ead`](https://github.com/WebKit/WebKit/commit/2b49eada6), 2026-12-09).
  Apple's quirks for that device
  ([`e2e93a5`](https://github.com/WebKit/WebKit/commit/e2e93a555), 2026-12-16)
  are switched on for HomeView alone. Nothing says the Apple TV gets either.
  Worth one look at `RTCPeerConnection` with each new tvOS.

## Bugs others found, and ours

Each was checked by reading our code. None was reproduced; each fix needs a
failing test first.

### 1. Links from X stop at t.co

**We have it, when Block Automatic Redirects is on.** It is off by default.

X sends every outside link through `t.co`. To a browser, `t.co` answers with
a page whose script calls `location.replace` (fetched on 2027-01-01). Our
guard lets the click through to `t.co`, and then the click is used up
(`RedirectGuard.committed`). The next step goes to a third site with no
click, so it is blocked. `RedirectGuard.isSearchBounce` knows such forwarding
pages for Bing, Brave Search and DuckDuckGo only.

wBlock had the report on 2026-12-26
([issue 1297](https://github.com/0xCUB3/wBlock/issues/1297)) and released its
fix in 4.0.3 on 2026-12-31. The fix for us: add `t.co` to that list, with a
test. Our rule is stricter than wBlock's and stays so: the page counts only
when the user's own click brought it. YouTube's, Facebook's and Reddit's
forwarding addresses are in the ClearURLs rules, which we use to unwrap links.

### 2. A passkey request may stop the app

**Unknown; we leave passkeys on and never tried.** Lantern's source says that
passkey requests reach the system's "sign in with iPhone" service, "which
crashes the app on Apple TV", and it turns WebKit's `WebAuthentication`
features off
([`e4f6794`](https://github.com/robrons/Lantern/commit/e4f6794), 2026-10-19).
This is their report and nothing more.

Our pages do have `PublicKeyCredential`
([measured 2026-11-15](2026-11-15-web-platform-support.md)), and a sign-in
page may call it by itself. A tvOS browser cannot use passkeys in any case
([C54](../design/2026-12-23-next-features.md#c54-passkeys)), so turning them
off loses nothing and lets a site offer its password form at once.

First a test page that calls `navigator.credentials.get()` and `create()`, in
the simulator and then on the TV. If the app stops, or the page hangs, turn
the features off: the switch is already in the bridge
(`WebKitPreferenceFeatures`).

### 3. Two cookie lists can reload a page for ever

**Possible here, but not with our own lists.** uBlock's and AdGuard's Cookie
Notices lists write different values into the same cookie on Threads, and
AdGuard's rule reloads the page until it sees its own value
([wBlock issue 1303](https://github.com/0xCUB3/wBlock/issues/1303),
2026-12-30).

We chose neither list as a default (`BlocklistCatalog.defaults`). Both are in
our catalog, both are trusted, and nothing stops a person from turning on
both. The AdGuard scriptlet we ship reloads by the same rule. In the lists of
2027-01-01, 20 pairs of site and cookie have two different values with a
reload in at least one; some differ only in how the value is written.

Cheapest fix: for one page, run only the first cookie rule for each cookie
name. Worth doing together with other work on the lists, not on its own.

### Checked, and not ours

| Bug | Where | Why we do not have it |
| --- | --- | --- |
| The app froze while the pointer moved: it waited for the page's answer on the main thread | jvanakker, [issue 74](https://github.com/jvanakker/tvOSBrowser/issues/74) (2026-12-05), fixed in `83d059b` (2026-12-31) | No wait on the page anywhere (`RunLoop.run` is not used) |
| The saved cookies were emptied when reading them timed out | jvanakker `83d059b` | Our backup waits for WebKit's whole answer before it writes (`CookieVault.allCookies`), so there is no early empty read |
| A false `webkitendfullscreen` event leaves the video black | jvanakker `e70eaab` (2026-12-31) | Found and solved on our side (`PageFunctions.fullscreenEvent`) |
| A page's full screen takes the remote, and only closing the app helps | Orbrisa [issue 7](https://github.com/fdm96/Orbrisa/issues/7) and [pull request 17](https://github.com/fdm96/Orbrisa/pull/17) (2026-12-20) | Full screen goes to our player, and the page's view never takes the focus |
| After one pop-up closed, the page that opened it no longer worked | Lantern `94c98a1` (2026-12-25) | A window gets its own message handlers (`BrowserWebView.init`) |
| A held Select acted on the link touched before | TV Bro [issue 318](https://github.com/truefedex/tv-bro/issues/318) (2026-12-22) | We ask the page what is at the point at that moment |
| A lone `#` in a hosts list blocked every address with a `#` | sofa-tv-browser `667368b` (2026-12-15) | SafariConverterLib reads it as a comment |
| Global Privacy Control stayed on in open tabs | sofa-tv-browser `c103ade` (2026-12-16) | Set at each navigation |
| Styles for a frame reached the whole page | wBlock `27efca7` (2026-12-19) | Known since November (WebKit bug 262491, still open) |
| Back in the keyboard loses a typed name or password | Orbrisa [issue 9](https://github.com/fdm96/Orbrisa/issues/9) (2026-12-12) | **Not known.** They say tvOS puts the old text back. Our prompt uses the system's text fields too, so try it once on the TV |

Cloudflare's "Verify you are human" box is reported again, by Orbrisa
([issue 8](https://github.com/fdm96/Orbrisa/issues/8)) and TV Bro
([issue 327](https://github.com/truefedex/tv-bro/issues/327), 2026-12-31).
The check with our blocking on has waited since
[2026-12-08](2026-12-08-tracked-sources.md). It fits the same TV session as
item 1.

## Ideas worth a trial

### Draw pages with fewer pixels

On a 4K TV a page is drawn with two pixels for each point, four times the
pixels of 1080p. Lantern draws at 1.5, and after a page ran out of memory it
draws that site at 1 until the next start
([`76c632f`](https://github.com/robrons/Lantern/commit/76c632f), 2026-10-25).
Its numbers from an Apple TV: a news article peaked at 409 MB in place of
636 MB. The same commit also made its ad blocking work for the first time, so
**how much of that comes from the pixels is not known.**

We draw at the screen's own scale, and nothing in our notes looks at this. Our
open bug about [a page that keeps ending](../bugs/2026-11-07-page-process-keeps-ending.md)
is about memory, and today the app answers with a reload that draws the page
as heavily as before.

- **Trial, 1 to 2 h:** WebKit's private `_setOverrideDeviceScaleFactor:` from
  a launch flag; the page process's memory at 2, 1.5 and 1 on three heavy
  pages, and a look at the text from the sofa.
- **If it helps:** use it only for the reload after a memory ending, as the
  first step. Sharp pages stay sharp, and only a page that failed changes. The
  page also sees another `devicePixelRatio`, and so may pick smaller pictures.
- **Runner-up:** 1.5 for every page. It saves more and every page looks a
  little softer, so it is the owner's choice.

Lantern was named in the list of 2026-12-04 and not read then. It has no
licence: the idea and the WebKit name only.

### An app file without a Mac

Our releases carry no built app. In the last two weeks these forks added a
workflow that builds an unsigned app file: one of ours (2026-12-31), four of
AirSurf's and one of jvanakker's. A browser published today,
[LiteBrowse](https://github.com/hb2708/LiteBrowse-tvOS) (no licence), offers
the file for download, to be signed with the user's own Apple ID.

We left this out on purpose
([2026-11-15](2026-11-15-updates-and-versioning.md)): the release would have
to ship a GPL binary with its source offer, and a free Apple ID cannot sign
Top Shelf and iCloud, so a second, smaller build is needed. That reasoning
holds. What is new is that people ask for it with their own forks. The owner
decides.

### Small ones

- **Open a blocked pop-up with a second click** (Lantern `94c98a1`): the
  notice names the site, and the same click within 15 seconds opens the
  window. Never for known ad hosts. Our notice offers nothing to press.
- **Reading stops for the D-pad** (Arrowz-Browser `e2cc7da`, MIT,
  2026-12-27): text and pictures are stops too, not only links. Our smart
  focus jumps the page when nothing is near, which does the same job. No.
- **Number keys jump to 10 to 90 % of a film** (sofa-tv-browser pull request
  17, 2026-12-26, open). The Siri Remote has no number keys. No.

## The repositories

### Webby

[soitswxlfee/Webby](https://github.com/soitswxlfee/Webby): no commit since
`994fc15` (2026-10-30), no release, one open pull request from 2026-11-15 (the
tvOS 27 start and the white border, both solved here before). The three forks
hold nothing new on their main branches.

### Moved since 2026-12-17

| Repository | New head | What is in it |
| --- | --- | --- |
| [jvanakker/tvOSBrowser](https://github.com/jvanakker/tvOSBrowser) (no licence) | `ed1aaab` (2026-12-31), 12 commits | Starts on tvOS 27 at last; keeps to the TV's safe area; real coordinates in clicks; page full screen inside the web view; its own control strip on videos. All built here in another way |
| [sofa-tv-browser](https://github.com/sonalder-darlene/sofa-tv-browser) (GPL-3.0) | `bcdd696` (2026-12-17, 1.3.3), 12 commits | Refuses cookie banners with autoconsent, off by default because it "costs memory"; it sends a page only the rules it needs |
| [wBlock](https://github.com/0xCUB3/wBlock) (GPL-3.0) | 4.0.3 (2026-12-31), about 100 commits | The two bugs above; Fix This Site (turn off extra lists for one site); more lists in Safari's budget. Its engine still changes daily; the date for judging it (March 2027) stands |
| [tvOSofaBrowse](https://github.com/just-better-code/tvOSofaBrowse) (no licence) | `0a44ed9` (2026-12-19), 2 commits | Search while typing an address, user agents for each site. Built here |
| [Arrowz-Browser](https://github.com/NoMercyLabs/Arrowz-Browser) (MIT, Android) | `a8a014b` (2026-12-27), 6 commits | Reading stops, above |
| [HSBTVBrowser](https://github.com/never88gone/HSBTVBrowser) (closed app) | `487b91a` (2026-12-29), docs | Names a second app with an engine of its own that plays Media Source streams. Its docs say the app closes at the memory limit, where the system's engine only reloads the page |
| [HSBRemoteBrowserTV](https://github.com/never88gone/HSBRemoteBrowserTV) (no licence) | `1b385d9` (2026-12-25), 7 commits | Its phone remote reconnects sooner. Titles and messages only |

Orbrisa and eugenezimin's browser have open pull requests and no new commits.
All other rows of [`SOURCES.md`](../SOURCES.md#watching-for-new-commits) from
the browser part stand where they stood. Nebula's own repository is still
gone.

### New

- [LiteBrowse](https://github.com/hb2708/LiteBrowse-tvOS) (2027-01-01) and
  [TV Browser Pro](https://github.com/hongson117/TVBrowserPro) (2026-12-18),
  both without a licence: a pointer, tabs, a phone page behind a QR code. By
  their READMEs, nothing we lack. TV Browser Pro's README shows its log
  at a plain address in the home network; ours needs a paired phone.
- [ATVBrowser](https://github.com/RASDRAS/ATVBrowser) (MIT, 2026-12-24) is for
  a jailbroken Apple TV 3 and its old engine. Nothing for us.

### Our own repository

No issues, and discussions are off. Two pull requests are open, both by bots:
release 0.9.2 and an update of two GitHub actions.

## What was checked, and what was not

- **At the source:** Apple's release and security notes; the commit lists of
  every browser row and wBlock; the patches of five of jvanakker's
  commits, wBlock's `27efca7` and `aa14a0f` (message and files), Lantern's
  messages and the parts about memory and passkeys; the issues and pull
  requests named above; the two cookie lists; the answer of `t.co`; WebKit's
  commits that name tvOS since 2026-12-04.
- **Only reported by others:** every measurement and every crash on an Apple
  TV in this note.
- **Not checked:** whether the Safari 27.3 notes hold for tvOS; anything on
  27.3, 27.3.1 or 27.4; the other 80 wBlock commits beyond their titles; the
  source of LiteBrowse and TV Browser Pro; Apple's developer forum, which
  refused the request; Reddit and other forums beyond one search.
- **Left alone:** the table in [`SOURCES.md`](../SOURCES.md) still shows the
  heads of 2026-12-17. The heads above are what to write there.

## 2027-01-02: what changed since, and the whole picture

Checked from 10:30 UTC against main at `70a2d923`. As before, code was read on
GitHub only; nothing was built or run, and no Apple TV was used.

**In short:** one day brought little. jvanakker added three commits, wBlock
eight small ones. No new browser to follow appeared. One find matters to us,
in AdGuard's converter: [pop-up rules also block frames](#pop-up-rules-also-block-frames).

### Yesterday's rows

| Row | State on main |
| --- | --- |
| 1. Look at the app on tvOS 27.3.1 | **Mostly done.** The TV runs 27.3.1, and `mise run tv-check` was written and run there (player, full screen, blocking, sign-in form). Left: a look for the Adaptive Dark Mode switch and `RTCPeerConnection` |
| 2. Links from X stop at t.co | **Done** (`6a0ad838`), in 0.10.0 |
| 3. A passkey request may stop the app | **Has a check** in `tv-check` (`efe9c162`): the app must live on and the site must answer. The repository records no result of its run on the TV. Passkeys are still on |
| 4. Draw pages with fewer pixels | **Done** (`6c4a74df`), only after a page's process ended; after 0.10.0. Measured: 32 to 60 % less memory on three pages |
| 5. Two cookie lists reload a page for ever | **Left.** Only for people who turn both lists on |
| 6. Open a blocked pop-up with a second click | **Left** |
| 7. An app file without a Mac | **Left**, filed as [C63](../roadmap/candidates/c63-app-file-in-releases.md); the owner put it off until the signing tools are trusted |
| 8. tvOS 27.4 and incomplete certificates | Nothing to do. No newer beta than 2026-12-22 |
| 9. Webby | Nothing new |

Also left from yesterday's text, each a few minutes on the TV: Cloudflare's
"Verify you are human" with our blocking on, and whether Back in the keyboard
loses typed text.

### Every project we follow

"Since" means since 2026-12-17.

| Project | Last change | What they built since | We |
| --- | --- | --- | --- |
| Webby (our base) | 2026-10-30 | Nothing | Have all of it |
| jvanakker/tvOSBrowser | 2027-01-01 | Runs on tvOS 27, full screen in the page, a control strip on videos. New: the pointer fades while a video plays, Left and Right skip 10 s, the page's colour behind the toolbar | Have it. Our arrows skip in full screen and in the player; theirs skip for any playing video on screen |
| Lantern | 2026-12-25 | A blocked pop-up opens on a second click; the keyboard waits while you pause in dictation, and Back keeps the text | **Lack** the first; the second is not checked |
| wBlock (Safari blocker) | 4.0.3 on 2026-12-31, code 2027-01-01 | Fix This Site with an hour to undo, lists off for one site, the t.co and reload fixes, a YouTube sleep timer | Have Reset This Site, without Undo. Lack lists for one site. tvOS has its own sleep timer |
| Orbrisa | 2026-11-06 | No commits; ten open proposals, two of them useful: clicks into Cloudflare's box, and sign-in text kept on Back | Have clicks into frames; the other two need a look on the TV |
| sofa-tv-browser (Android) | 1.3.3 on 2026-12-17 | Refuses cookie banners, off by default | Have it, on by default |
| tvOSofaBrowse | 2026-12-19 | Search while typing, a user agent for each site | Have it |
| Arrowz-Browser (Android) | 2026-12-27 | The D-pad also stops at text and pictures | Do it another way: the page scrolls |
| HSBTVBrowser (closed app) | 2026-12-29, docs | Names a second app with its own engine | Lack an engine of our own, on purpose |
| HSBRemoteBrowserTV | 2026-12-25 | Its phone remote reconnects sooner | Have a phone remote; speed not compared |
| shishiv30's fork | 2027-01-01 | A new user agent | Have our own |
| LiteBrowse | 2027-01-01, new | Pointer, tabs, a phone page, a ready-made app file | Have it but for the file |
| TV Browser Pro | 2026-12-18, new | The same kind of app | Have it |
| ATVBrowser (Apple TV 3) | 0.4.0 on 2026-12-30 | For a jailbroken old model | Not for us |
| TV Bro (Android) | 2026-12-12 | Nothing | – |
| eugenezimin, dennisek-lab, AirSurf, timi2506, luna-atv, Casiopea, tv-akhi, WishyBrowser, mrowser, AeroTV, tvbro, pano, Navegador-TVOS, Leo9481, irchriscott, leehao178, jacknjill1689, merttmugras0 | Before 2026-12-17 | Nothing | – |
| Nebula | Gone since 2026-12-08 | – | – |

**Forks.** Fourteen with a push since 2026-12-17 were compared with their
origin by commit list. None adds a feature: they add workflows that build an
app file, credits or the tvOS 27 start. One of ours (`liuxiao1125`) has such a
workflow and nothing else. Some carry branches with open proposals, counted
above.

**New browsers.** A dozen GitHub searches and one web search found none beyond
LiteBrowse and TV Browser Pro. `kappavi/aperture` (2026-12-17) calls itself a
SwiftUI browser for Apple TV and holds only its first, near-empty commit.
`topasis/tvOSBrowser` (2026-12-15) is a copy of jvanakker's line.
A browser on GitHub that uses none of the searched words would be missed.

**Apple.** No newer tvOS or Xcode than in yesterday's note.

### Pop-up rules also block frames

**We have this bug, by reading.** A block list's `$popup` rule is meant for
windows. AdGuard's converter writes it as a rule for a "document", and WebKit
counts the page in a frame as a document too. So an embedded frame from such
an address is blocked as well. A list author reported it on 2026-12-15
([issue 125](https://github.com/AdguardTeam/SafariConverterLib/issues/125)),
with sites that find the blocker this way and refuse to show the page. A fix
is proposed since 2026-12-24 and not reviewed
([pull request 127](https://github.com/AdguardTeam/SafariConverterLib/pull/127)).

Our vendored converter has the same lines
(`BlockerEntryFactory.addResourceType` and `addLoadContext`). In the bundled
lists of 2026-12-23, 3,530 block rules in the ads group are for a document
with no limit to the top page
([`popup-rules.py`](2027-01-02-news-checks/popup-rules.py)). EasyList alone has
about 2,600 `$popup` rules, so most of them come from there. The count cannot
tell those from real `$document` rules.

**Not known:** how many sites it breaks here. Many of these addresses serve
ads only, and then a blocked frame is no loss. First a test page with a frame
from a `$popup` address, which must load; then `top-frame` on these rules as a
fourth local change, or wait for AdGuard's release.

### Worth building, at most five

| | What | Who has it | What you would notice | Size |
| --- | --- | --- | --- | --- |
| 1 | Pop-up rules stop blocking frames | Proposed at AdGuard, released by nobody | Some embedded content comes back, and fewer "turn off your ad blocker" pages. How often is not measured | 1 to 2 h |
| 2 | Press again to open a blocked pop-up | Lantern | "Blocked a pop-up" stops being a dead end, for example at a sign-in or payment window | 1 to 2 h |
| 3 | Back in the keyboard keeps what you typed | Lantern; proposed for Orbrisa | You do not type a password twice. Only if the TV shows that we lose it | 10 min on the TV, then 1 to 2 h |
| 4 | Fix This Site, with Undo | wBlock | One button for a broken page in place of several switches, and a way back | 2 to 4 h |
| 5 | An app file in releases (C63) | LiteBrowse, and many forks | Others can install without a Mac; nothing changes for you | 3 to 5 h, after the decision on trust |

Order: 1, 2, the look for 3, then 4. Sizes are estimates without the merge
gate. Left out: the cookie lists (row 5 above), because nobody meets it with
our own lists.

### How far this looked

- **Read:** the whole patch of jvanakker's three commits; wBlock's 4.0.3 notes
  and later titles; the text of Orbrisa's proposals 13 and 14; pull request 127's
  diff; the converter's changelog. Heads, releases and open issues of every row
  in [`SOURCES.md`](../SOURCES.md#watching-for-new-commits), whose table now
  has these heads.
- **Not read:** wBlock's code of the last days, the converter's three commits
  line by line, the source of the new browsers.
- **Only reported by others:** everything about their behaviour on an Apple TV.
