# Webby audit: the browser core

Date: 2026-12-07. The owner asked us to check everything that came from
Webby, the app this browser was forked from. This note covers the browser
core: `BrowserViewController`, `BrowserTab`, `TabManager`, `CursorView.swift`,
`PageScripts`, `ContentBlocker`, the app and scene delegates, and the Webby
lines left in `PhoneRemote`, `NativeVideoPlayer` and the sidebar extension.
A second note covers the UI, settings, stores, Top Shelf and search.

Webby is the first 13 commits, `f63eac29` to `fcbffaa6`
([`webby-commits.txt`](2026-12-07-webby-audit/webby-commits.txt)).
[`webby_blame.py`](2026-12-07-webby-audit/webby_blame.py) counts the lines
`git blame -w -M -C` still gives them:
[`webby-blame.txt`](2026-12-07-webby-audit/webby-blame.txt) lists 2,062 lines
in 47 files. Run it as `python3 -I webby_blame.py <repo> webby-commits.txt`.

Method: each item below was read in the current code, with its callers. A
fix names the commit from `git log -S`. Two findings were run in a tvOS 27.2
simulator (pool device, Debug build of `origin/main` at `0817f996`) against
[`core_probe_pages.py`](2026-12-07-webby-audit/core_probe_pages.py), driven
with `mise run wb`. The rest are marked "read": nobody ran them.

## Webby's own list

From "Gotchas, known issues and loose ends" in
[`webby-guide.md`](../webby-guide.md), the sections this note owns.

| # | Webby's item | Status | Evidence |
|---|---|---|---|
| E1 | Everything depends on tvOS shipping `UIWebView`; no fallback engine | No longer applies | Pages use `WKWebView` since `ff23977a`; `f5756470` deleted the `UIWebView` engine; `d4b42d41` loads WebKit at run time. The SDK still lists no WebKit, so the risk moved: without it the app shows "Web Engine Unavailable" (`BrowserViewController.swift:625`) |
| E2 | The page never gets real input: no clicks inside frames, no `:hover`, no drag, no text selection | Partly fixed | Clicks reach frames from another origin (`b09f354c`), hover goes through WebKit's mouse on tvOS 27 (`ffb42b12`), Drag mode drags (`6d455c23`), Trusted Clicks click as the user (`f49c9d7b`). Still missing: text selection and copy (no code for either), a prompt for a field inside a frame from another origin (`ROADMAP.md:50`), and a prompt for date and bare `contenteditable` fields (finding 6) |
| E3 | Bootstrap runs after load, so early `window.open` is missed | Fixed (`ff23977a`) | Windows go through WebKit's `createWebViewWith` (`BrowserWebView.swift:1483`); the scripts load at document start (`BrowserWebView.swift:907`, `injectionTime: 0`) |
| E4 | Every JS call is synchronous on the main thread | Fixed (`ff23977a`) | `evaluateJavaScript` is asynchronous. The hover test still runs at most every 0.12 s, one at a time, and never blocks (`BrowserViewController.swift:3108-3113`) |
| E5 | Native video finds only direct files; `blob:` skipped; first URL only | Partly fixed | `c0588ff9` plays the stream a `blob:` page loaded (`StreamCapture`); `08107761` fills the screen with a `blob:` video in the page. AVPlayer still cannot play a DASH manifest (`StreamCapture.swift:21`) |
| E6 | Error 102 filtered by number alone | Fixed (`ff23977a`) | `LoadError.isSilent` checks the domain: `WebKitErrorDomain` 102 and 204, `NSURLErrorCancelled` (`Navigation.swift:67-73`) |
| P1 | Private mode shares the cookie jar; leaving it wipes every cookie | Fixed (`dbe52c1e`, `08ea8fab`) | Private tabs use a non-persistent store, dropped with the last private tab (`TabManager.swift:453-459`) |
| P2 | Turning private on deletes the saved normal session | No longer applies (`08ea8fab`) | Private is per tab; `PrivateTabs.savedSession` leaves private tabs out (`TabManager.swift:189-209`) |
| P3 | Favicon requests to Google in private mode | Fixed (`848c1247`) | Icons come from the site; a private tab fetches none (`FaviconStore.swift:7`, `BrowserTab.swift:1946`) |
| T1 | The 25th tab closes the first non-selected one (`maxTabs = 24`) | Fixed (`99acee33`) | No tab limit (`TabManager.swift:221-222`) |
| T2 | `suspend()` skips a loading tab, which keeps its engine past the four | Fixed (`5fe65b7c`) | `LiveEngines.trim` keeps such a tab tracked and tries again when it finishes (`BrowserViewController.swift:5337`). Finding 4 covers what the cap still drops |
| T3 | `blockedCount` goes up on every tab of the same site | Fixed (`e785530c`, `29894cdc`) | Each web view reports its own blocked loads (`BrowserTab.swift:2198-2202`), counted once per load (`BlockedLoadCounter`) |
| T4 | The block list holds whole domains, so those sites render broken | No longer applies (`e785530c`) | The hand-written list gave way to compiled public lists, with Allow This Website on a blocked page |
| T5 | Third-party cookies rejected (`.onlyFromMainDocumentDomain`) | No longer applies (`dbe52c1e`) | The app sets no cookie policy; WebKit's own rules apply (no `cookieAcceptPolicy` in the code) |
| T6 | Login detection needs exactly one visible password field | Still true | `PageScripts.swift:1154-1155`. A form with a second password field gets one prompt per field, which works |
| D1 | `BrowserAction.nextTab` / `.previousTab` handled but never sent | Fixed (`4bdf0297`) | Both cases are gone |
| D2 | `LibraryStore.updateTitle` never called | Fixed (`343056d2`) | `BrowserTab.swift:1764` writes a late title into history |
| D3 | `CursorView.swift` also holds `StatusHUDView` and `ToastView` | Still true, in a new form | `dcaef479` removed `StatusHUDView`. The file now holds five views: `CursorView`, `LinkRingView`, `ReadingPillView`, `ToastView`, `ChromeBackdropView` |

Totals: 10 fixed, 4 no longer apply, 2 partly fixed, 2 still true.

## New findings

Six medium, six low, none high. Each medium one has a bug file.

### 1. The toolbar names a page that is not on screen yet (medium)

`BrowserTab.swift:1875-1879` sets the tab's `url` to the target of every
main-frame navigation as it starts, and `syncFromEngine`
(`BrowserTab.swift:1752-1756`) copies `webView.url`, which already names a load
in progress. The pill and the toolbar show that address with its lock
(`BrowserViewController.swift:3447-3465`). A page that starts a load of another
site which never answers keeps its own content on screen under the other
site's name until WebKit gives up. Webby's line 1878 started this; `committedPage`
(`BrowserTab.swift:171`) already holds the right address.

Verified in the simulator: `/race` on `127.0.0.1` sends itself to
`localhost/hang`, which answers after 40 s. Two seconds in, the page still
reads "Waiting for localhost", its title is still "Race", and the pill says
"localhost, Not secure, Loading". The sign-in prompt is safe: it names the
origin the page's own script reports (`/signin-race`, test page 8a).

Fix: show `committedPage` while a load the page started is pending, and the
target only for loads the browser started (`load(_:)`, typed addresses), as
Safari and Chrome do. Bug: [`2026-12-07-toolbar-names-pending-load.md`](../bugs/2026-12-07-toolbar-names-pending-load.md).

### 2. The start page from Home leaves the page running under it (medium)

With no home page set, Home calls `showStartPage()`
(`BrowserTab.swift:887-900`), which sets `url` to nil and keeps the engine's
page underneath so Back can return to it. Nothing suspends that page. Its
audio and video play on behind the start page, and its own navigation (a
meta refresh, a script redirect) passes `shouldStartLoad`, which sets `url`
again (line 1878), so the tab leaves the start page by itself. Home runs from
Siri's "Start Page" (`BrowserViewController.swift:4090`) and the phone's Home
button (`PhoneRemote.swift:1143-1144`).

Verified by reading. Fix: suspend the page's media while the start page covers
it (a `MediaSuspension` reason, lifted by `resumeFromStartPage`) and ignore
page-initiated main-frame loads while `url` is nil. Bug:
[`2026-12-07-start-page-over-live-page.md`](../bugs/2026-12-07-start-page-over-live-page.md).

### 3. The tab shown at launch is not in the recently used list (medium)

`TabManager.restoreSession` sets `selectedID` (line 123, Webby) but never calls
`touch`, so `LiveEngines.order` starts without the tab on screen. Two effects:

- Back on an empty tab opened from the sidebar goes to the wrong tab. The
  sidebar's New Tab has no opener (`BrowserViewController+Sidebar.swift:96-98`),
  so `BackPress` answers `.closeTab`, and `closeReturningToPrevious`
  (`TabManager.swift:356-360`) finds no previous tab in `recentlyUsedIDs`.
  `close` then shows the tab at the closed one's index: with tabs X, Y, A
  (shown), Z and the new tab appended last, Back shows Z, not A.
- The launch tab's engine sits outside the four-engine cap until the idle
  timer frees it, five minutes later.

Verified by reading. Fix: call `touch(tab)` for the selected tab at the end of
`restoreSession`. Bug:
[`2026-12-07-launch-tab-not-recently-used.md`](../bugs/2026-12-07-launch-tab-not-recently-used.md).

### 4. The four-engine cap drops tabs the idle rule keeps (medium)

`maxLiveEngines = 4` (`TabManager.swift:29`, Webby) trims through
`BrowserTab.suspend()` (`BrowserTab.swift:492-497`), which refuses only a
loading tab and one playing behind. The idle rule keeps three more
(`IdleTabs.swift:74-85`, [engine.md](../engine.md), Idle tabs): the tab whose
video the native player shows, a page with typed text, and media that was
playing when the tab was left. The cap drops all three after four tab
switches. Start Picture in Picture from tab A and look at four other tabs: A's
page is gone, so the page cannot take the video's time back when the player
closes. A half-filled form comes back empty. A video that was playing when you
left the tab starts again from nothing.

Verified by reading. Fix: let `suspendSurplusEngines` ask `IdleTabs.keep` for
the native player, typed text and media that played, and skip those tabs as it
skips one playing behind. A memory warning can still drop them.
Bug: [`2026-12-07-engine-cap-drops-kept-tabs.md`](../bugs/2026-12-07-engine-cap-drops-kept-tabs.md).

### 5. Closing the shown tab can switch between private and normal (medium)

`TabManager.close` (`TabManager.swift:295-298`, Webby) shows
`tabs[min(index, count - 1)]`, whichever side it is on, and `closeTabs`
(line 331-332) shows `tabs[0]`. With tabs N1, P1, P2, N2, closing P2 shows N2
while P1 is still open: you leave private browsing without asking, and what
you browse next goes into history. Close All Tabs on the normal side, with
private tabs open, shows the first private tab.

Verified by reading. Fix: after a close, show the next tab on the same side
(`TabOrder`), then the most recently used tab on that side, and only then the
other side or a new tab. Bug:
[`2026-12-07-close-tab-switches-side.md`](../bugs/2026-12-07-close-tab-switches-side.md).

### 6. Date, time and bare `contenteditable` fields get no prompt (medium)

The click script decides which fields get the app's text prompt
(`PageScripts.swift:1181-1182`, Webby). Its list leaves out `date`, `time`,
`datetime-local`, `month` and `week`, and its selector
`[contenteditable=true]` misses `contenteditable` with no value or
`plaintext-only`. A click on those sends mouse events and nothing else. tvOS
has no keyboard for a page, so you cannot fill them.

Verified in the simulator with `/form`: a click on the plain text field opened
the prompt (`PageEntryViewController`); clicks on the date field and on
`<div contenteditable>` reached the page (its log shows `date-click` and
`ce-click`) and opened nothing.

Fix: treat date and time inputs as text fields with a format hint (or a
picker), and match editable elements by `isContentEditable` instead of the
attribute value. Bug:
[`2026-12-07-date-and-editable-fields-no-prompt.md`](../bugs/2026-12-07-date-and-editable-fields-no-prompt.md).

### Low

- **`<select>` shows disabled options and no groups.** `PageScripts.swift:1186-1191`
  lists every `option`, disabled ones included, without `optgroup` labels,
  and `selectOption` (line 1406-1417) sets any index. You can pick a "Choose
  one" placeholder, and two "Small" rows from different groups look the same.
  A `<select multiple>` keeps one choice. Read. Fix: skip disabled options,
  prefix the group label, and toggle for `multiple`.
- **A single new-password field asks AutoFill for a saved password.**
  `BrowserViewController.swift:3339-3343` maps `autocomplete` `username`,
  `email` and `one-time-code`, and gives every other password field
  `.password`. A sign-up form with a confirm field takes this path, so
  `autocomplete="new-password"` never reaches tvOS as `.newPassword`. Read.
- **Unused Webby code in `TabManager`.** `selectedIndex` (line 82-85) and
  `closeAll()` (line 302-304) have no callers. Read (`git grep`).
- **Open Pop-ups in New Tabs off turns a window into the user's own load.**
  `BrowserTab.swift:2329-2333` calls `load(url)`, which marks the load as the
  user's for the redirect and tab-under guards, and drops `inBackground`. With
  This Site > Pop-ups: Allow, a page's timer can then send the tab to another
  site. It needs Open Pop-ups in New Tabs turned off (it is on by default)
  and Allow chosen for the site. Read.
- **A memory warning empties a cache WebKit does not use.**
  `BrowserViewController.swift:669` (Webby) clears `URLCache.shared`, which
  holds the app's own requests; WebKit's cache lives in its network process.
  Harmless, but it frees less than the line suggests. Read.
- **The roadmap gives an old cause for fields in frames.** `ROADMAP.md:50-51`
  says the click lands on the frame element. Since `b09f354c` the click goes
  into the frame; the prompt is missing because `frameClick` sets
  `fields = false` (`PageScripts.swift:1137`). Read.

## Checked and fine

- Privacy: no page content or typed text leaves for a party the user did not
  choose in these files. Fills check `location.origin` before writing
  (`PageFill.swift`); Find on Page runs in the client world only.
- `ContentBlocker`'s Webby lines are the file's skeleton; Clear History drops
  the sites with blocking off on purpose (they name visited sites).
- The display link stops when the profile is left
  (`BrowserViewController.swift:972`), so the browser is not kept alive.
- Menu on a tab's first page with nothing else to do returns false and tvOS
  leaves the app (`BackPress.leaveApp`), as tvOS expects.
- `AppDelegate`, `SceneDelegate`, `PhoneRemote` and `NativeVideoPlayer` keep
  only boilerplate from Webby (window setup, `overFullScreen` presentation,
  Picture in Picture allowed).

## Not verified

- Findings 2 to 5 and the low ones are read from the code; no test ran them.
  Findings 3 and 5 live in the app target, which has no unit tests; a fix
  should move the choice of the next tab into BrowserCore and test it there.
- No package tests ran: none cover the code paths above.
- Nothing ran on an Apple TV.
