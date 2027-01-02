# Roadmap

WB (Web Browser) is Webby with a new engine, interface and privacy model.
[`TARGET.md`](TARGET.md) describes the end state; this file gives the order.
All seven steps are done in the tvOS 27.2 simulator. What only the Apple TV
can prove is listed, in order, in [`device-checklist.md`](device-checklist.md);
the TV was off for every step.

## Done

One file per finished item in [`roadmap/done/`](roadmap/done/), named
`YYYY-MM-DD-<slug>.md` after the day it was done, with what it did and its
commits. `mise run roadmap -- done` lists them, oldest first. Finished work
gets a new file there; nothing is added to this page.

## Known limits

These are choices or platform limits, not planned work:

- No Media Source on tvOS WebKit, so YouTube is 360p from its mobile site,
  and the Desktop setting cannot reach desktop YouTube.
- A video in a frame from another origin is reached only through its own
  full-screen button, or through the stream it loaded; a `blob:` video
  there whose stream was not captured gets a toast.
- The stream capture sees loads whose path ends in a stream's extension;
  a playlist served from an address without one (`/manifest?format=hls`)
  is missed. Loads from a worker are not seen either.
- The same-site test for the native player's Referer and cookies
  approximates the Public Suffix List.
- Two videos on one page whose sources differ only in the query (or the
  host within one site) share a resume position.
- The play overlay is found by its id, class, label or title; an overlay
  without the word play, watch or resume is clicked only when the pointer
  is on it.
- `.local` hosts get https like any domain; WebKit's fraudulent-website
  warning keeps its default and is unmeasured.
- The subtitle lift over the transport bar is a fixed 340 points. It
  follows AVKit's transport-bar callback and, for 5 s, any jump in the
  playback time; a control AVKit shows without either still covers the
  line.
- Clicks and drags are synthetic (`isTrusted` false): a site that checks
  ignores them, and HTML drag and drop never starts from them. Drag mode
  finds what to grab by element type and cursor, not by the page's
  listeners.
- Hover is WebKit's own mouse move and needs tvOS 27; on tvOS 26 pages get
  no hover (menus and tooltips that open under a mouse stay shut).
- Frequently Visited stays a sideways row.
- Larger text is unchecked: most of the app's text uses fixed point sizes.
- The tvOS 26 floor has no device or simulator to run on.
- A text field inside a frame from another origin cannot be filled: the
  browser's click lands on the frame element. Same-origin frames work.
- A page that calls `alert` in a loop shows one alert after another; there
  is no "stop this page's dialogs" choice.
- With a single site's cookies backed up, signing out of that site and
  then losing the app within 5 s looks like a purge, and the next launch
  signs back in.
- After a purge of Caches or a first install, the block lists compile for
  about 28 s (six groups); the smallest groups come first, so a page loaded
  in the first second or two is unblocked and later ones are blocked by
  what has compiled so far. The advanced rules follow 5 s after the last
  group; a page loaded before they are ready gets none. After an update the
  previous lists block meanwhile.
- Sites' localStorage and IndexedDB live in Caches on the TV, the only place
  WebKit writes them there, so a purge takes them.
- HTML filtering and raw JavaScript rules are not applied, and subframes
  get no advanced rules. About 900 scriptlet calls in uBlock's lists name a
  scriptlet AdGuard's library has no alias for (`ubo-rpnt`,
  `ubo-trusted-replace-argument` and others) and are skipped.
- adblock.turtlecute.org scores 132 of 132 only through AdGuard Base's
  rules for the test page. Eight of its hosts are in none of the default
  lists (TikTok's and Yahoo's ad APIs, Yandex Metrica), and uBlock Unbreak
  unblocks `ads.tiktok.com` on purpose, so elsewhere those go through.
- The crash recovery (reload once, then stop) has run only in unit tests:
  the simulator's web content process could not be killed from this
  session.
- Now Playing for page media is published but unseen on tvOS 27.2's
  Control Center (no tile appears for AVKit's own player either); the
  iPhone remote is unchecked.
- Answer Cookie Banners never clicks "accept", and under Reject (the
  default) no acknowledge-only button either, so notice-only banners
  (common on Turkish sites) stay unless a block list hides them; Reject or
  Dismiss presses them.
- Switching Page Margins to Safe Area insets the sides only from the next
  page loaded.
- A cleaned link click loads without a Referer.
- A tab's scroll position is kept in memory only: a relaunch opens the
  saved tabs at the top.
- Fit Narrow Pages to Width measures once, half a second after a page
  loads; a column that a page lays out later is not fitted until the next
  load or This Site > Fit to Width.
- Left and Right on a Settings choice row stop at the first and last
  choice; they do not wrap round.
- Find on Page scrolls the page to each match, as Find does in any
  browser. A page built for it, with each word at a place of its own, can
  tell from the scroll which word was searched for
  ([`find-on-page-shows-query`](bugs/2026-11-16-find-on-page-shows-query.md),
  closed on 2026-12-01 with the rest of it fixed).
- WebKit's shader cache is one for the app: within a profile, a normal
  tab's page can time what the profile's private tabs compiled while
  WebKit's GPU process lives, and a WebKit without the process control
  the leave uses (`WKContextTerminateGPUProcess` among it) keeps the cache
  until its GPU process ends. Across
  profiles a switch ends the process and removes the cache
  ([bug](bugs/2026-12-01-profile-switch-old-audio.md), "What is left").

## In progress

The latest release is
[0.9.0](https://github.com/emindeniz99/appletv-browser/releases/tag/v0.9.0)
(2026-12-23, `24505b35`), after
[0.8.0](https://github.com/emindeniz99/appletv-browser/releases/tag/v0.8.0)
(2026-12-18) and
[0.7.0](https://github.com/emindeniz99/appletv-browser/releases/tag/v0.7.0)
(2026-12-17); each release's notes list what it brought. From 0.9.0 on, a
release needs a green `mise run full-check` of the same code
([Releases](../CONTRIBUTING.md#releases)).

Merged since, for the next one: a page opened in the moment the open profile
is deleted stays out of it
([bug](bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md)),
and Dark Pages styles a light page once
([bug](bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md)).

**The round of 2026-12-22** (owner: "list everything and do it all"),
released in 0.9.0, each with its done entry under
[`roadmap/done/`](roadmap/done/) or its bug file:

- The [review of everything since 2026-12-03](audits/2026-12-22-review-since-1203.md):
  one high finding, a pop-up named for a site it never loaded
  ([bug](bugs/2026-12-22-window-names-uncommitted-address.md), in 0.7.0 and
  0.8.0), and eight low ones, all fixed.
- [On-demand DASH films](roadmap/done/2026-12-22-dash-films.md) in the native
  player. Live streams, several periods and TTML subtitles are phases 2 to 4
  of the
  [plan](research/2026-12-18-videos-the-native-player-cannot-take.md) and are
  not built.
- Sponsored segments in
  [YouTube's own player and in embeds](roadmap/done/2026-12-22-sponsorblock-in-page.md),
  with an Undo Skip at the end of a video.
- [`$removeparam` rules](roadmap/done/2026-12-22-removeparam-rules.md), the
  [JSON viewer's leftovers](roadmap/done/2026-12-22-json-viewer-leftovers.md)
  with two fixes to Find on Page, and the
  [dependency round](research/2026-12-08-dependencies.md).
- An Apple TV round, recorded in [`device-checklist.md`](device-checklist.md).

Left from it:

- **On the Apple TV:** device checklist 80 (now with media before the
  switch), 121 to 126, and the owner's part of the 2026-12-22 round, which
  the checklist lists.
- **For the owner to decide:** whether iCloud carries Allowed Websites Only,
  whether Add Profile and Play Stream Address respect it, and which of
  Translating pages, the start page items, C54, C56, C57 and Arabic and
  Hebrew come next.
- **Dark Pages** no longer styles a light page more than once
  ([bug](bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md)). It
  added a second to a heavy page's longest frame on the TV; device checklist
  24b says whether that second is gone.
- **Xcode 27.3** (released 2026-12-14) waits for the owner, and so does
  **AdGuard Extra 1.1.44**: it was read on 2027-01-01 and not taken
  ([audit](audits/2027-01-01-adguard-extra-1.1.44.md)).
- **Dependencies, 2027-01-01**
  ([note](research/2026-12-08-dependencies.md#2027-01-01-updates-taken)):
  Bun 1.5.0, uv 0.14.0, Python 3.14.11, autoconsent 19.6.0, AdGuard Popup
  Blocker 2.5.120, swift-psl 1.1.226, ClearURLs `0024e16`, lucide-react
  1.96.0, protobuf 7.37.1, tinytag 2.3.4, jdx/mise-action 5.7.0,
  release-please-action 5.0.4 and mise 2026.12.18 in CI.

Earlier:

Released as [0.5.1](https://github.com/emindeniz99/appletv-browser/releases/tag/v0.5.1)
on 2026-12-08 (`4e4f2dd4`): the Webby fixes below, with the dependency
updates the same day's check
([`research/2026-12-08-dependencies.md`](research/2026-12-08-dependencies.md))
cleared: autoconsent 18.15.0, swift-psl 1.1.212, jdx/mise-action 5.4.0 and
mise 2026.11.16 in CI. The waiting ones went in on 2026-12-13, with every
other update past the seven days: uv 0.13.13, React Aria 1.23.0,
cryptography 51.0.1 and idna 3.21, lucide-react 1.88.0, autoconsent
18.19.0, swift-psl 1.1.215, jdx/mise-action 5.5.0 and mise 2026.12.4 in CI
([note](research/2026-12-08-dependencies.md#2026-12-13-updates-taken)).
On 2026-12-16 the next round
([note](research/2026-12-08-dependencies.md#2026-12-16-updates-taken)):
ClearURLs `c10b137`, autoconsent 18.22.0, lucide-react 1.89.0, swift-psl
1.1.218, SafariConverterLib 4.3.3, zeroconf 0.154.1 and protobuf 7.37.0,
jdx/mise-action 5.6.0, release-please-action 5.0.1 and mise 2026.12.6 in
CI. On 2026-12-17
([note](research/2026-12-08-dependencies.md#2026-12-17-updates-taken)):
swift-psl 1.1.219, SafariConverterLib 4.3.4 (merged by hand, with a third
local change), uv 0.13.14, `@types/node` 26.6.12, `@adguard/scriptlets`
3.0.0 with `cxense` left out and a test that fails on the next scriptlet
that fetches by itself, and `@google/design.md` 0.5.0, which takes zod
past its advisory. The late round of that day took lucide-react 1.90.0,
acorn 8.19.2, `@adguard/scriptlets` 3.0.1, autoconsent 18.23.0 and idna
3.22. On 2026-12-22
([note](research/2026-12-08-dependencies.md#2026-12-22-updates-taken)):
jdx/mise-action 5.6.1, release-please-action 5.0.3 and mise 2026.12.9 in
CI, uv 0.13.15, urllib3 2.8.1, multidict 7.3.0, tinytag 2.3.3,
`@types/react` 19.3.4, lucide-react 1.92.0, ClearURLs `dd46755`, swift-psl
1.1.222 and autoconsent 19.1.0. Still waiting, with the time each passes
(UTC): Python 3.14.11 (2026-12-22 21:46, when its standalone build is
seven days old), jdx/mise-action 5.6.2 (2026-12-23), Bun 1.5.0
(2026-12-25) and AdGuard Extra 1.1.44, which needs a read (2026-12-29).
Xcode 27.3 has passed and waits for the owner; the note says what it
takes and lists the rest. Released as
[0.5.0](https://github.com/emindeniz99/appletv-browser/releases/tag/v0.5.0)
on 2026-12-06 (`8522640a`), everything below up to the 2026-12-03 round.

**What came from Webby, checked** (owner, 2026-12-07: "check everything
that came from Webby"). Two audits read every line `git blame` still gives
Webby's 13 commits and every item in its guide's known issues
([UI and data](research/2026-12-07-webby-audit-ui.md),
[browser core](research/2026-12-07-webby-audit-core.md)): of 28 gotchas,
15 were already fixed and 5 no longer applied; nothing was high, 14
findings were medium and went to bug files, and 17 low ones stay in the
reports. The owner said fix them all, and on 2026-12-08 four branches did,
each bug with a test that failed first:

- Addresses and http, merged as `83254552`: the app's own http requests
  pass App Transport Security again (`AppTransportSecurityTests` keeps the
  key alone); page keys keep the path's case; `nas:5000` and IPv6
  addresses open; Dark Pages reads modern colour syntax and a dark wrapper.
  Video positions and subtitle settings stored under the old lowercased
  key stop matching pages with capitals after the host and age out.
- Page loads and fields, merged as `f415d267`: the toolbar names a page's
  own load only once it commits (Chromium's rule, `ShownAddress`); Home's
  start page silences the page under it and refuses loads it starts; date,
  time and every editable field get a prompt (`DateFieldText`,
  `lint:editable`).
- Tabs, merged as `ed7f5ef0` with e2e: a close stays on its side
  (`TabAfterClose`), Close All on the private side returns to the normal
  tabs, the launch tab counts as used, the engine cap keeps what the idle
  rule keeps up to two past the four, and New Tab from a private tab stays
  private (`NewTabSide`, a bug found during the work).
- Small UI, merged as `0e5fafd6`: Top Shelf tiles redraw when the icon
  arrives, History rows say the day or date, Reset Everything is Clear
  History & Website Data with an alert that says what stays, and Request
  Desktop Website off sends the iPhone agent.

The translations of the new strings have had no native speaker's look.
Device checklists 85 and 86 hold the TV checks.

Started on 2026-12-05, the owner's choices the same day. The two test
bugs merge first, as open bugs come before features; then the three items
from the tracked-sources review
([`research/2026-12-04-tracked-sources.md`](research/2026-12-04-tracked-sources.md#worth-taking-ranked),
items 1, 2 and 5):

- **The two flaky checks:**
  [`phone-screen-list-shows-tv-only-sheet`](bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md)
  (the TV sends no controls while a TV-only sheet is up, with a test that
  opens the sheet while the phone watches) and
  [`e2e-secure-pin-sheet-closed-by-real-state`](bugs/2026-12-04-e2e-secure-pin-sheet-closed-by-real-state.md)
  (ten runs of the check on a loaded Mac; closed if none fails). Merged
  as `451017ae`: both closed, with `lint:tv-only` and `e2e-secure --only`;
  the ten runs passed at loads of 82 to 118, and the sheet bug was never
  caught in the act.
- **Remove History Items** in Settings > Privacy: After One Day, One Week,
  Two Weeks, One Month, One Year or Manually, as Safari on the Mac offers.
  The default is After One Year; Manually keeps the 5,000-page cap alone.
  Continue Watching's video positions follow the same limit, and so do
  subtitle delays and subtitle files from the phone, whose keys name the
  page (owner). A page goes within the hour after it passes the limit, so
  history's large blob is not rewritten on every visit (owner: fine).
  Merged as `7c90c85c`.
- **An error screen for a blank error page:** a main-frame 4xx or 5xx
  whose page shows nothing gets the native error screen with the status,
  Reload and Edit Address. A site's own error page stays. The screen comes
  after two looks, 1 s and 2 s after the load ends (owner: keep 2 s).
  Merged as `ca5cb035`.
- **The search screen, friendlier** (owner, later the same evening):
  search suggestions on by default, in private tabs too (owner: what you
  type goes to the engine anyway when you search), with Google still the
  default engine; a back-off of 10 minutes after the engine answers 429 or
  403 and at most 30 requests a minute (tracked-sources item 6); and one
  line on the phone remote: how to pair one when none is, "Type on your
  phone with the phone remote" when one is. A profile that turned
  suggestions off keeps them off. The README's "Search suggestions stay
  off until you turn them on" goes. With it, recent searches before you
  type (owner: in normal tabs only, per profile, cleared with history and
  under Remove History Items): the newest five, and Clear Recent Searches.
  Merged as `f68365fa`; `lint:test-launches` keeps suggestions off in
  every test launch, so no test reaches a search engine. A dictation line
  was built too and dropped the same night (`c8e37c1d`): tvOS's own field
  already says to hold the microphone button.
- **Send Feedback** (owner, the same evening, as proposed): Settings >
  About > Send Feedback with Report a Problem, Suggest an Idea and Report
  a Security Problem. The TV shows a QR code, and Send to Phone when a
  phone is paired, for GitHub's issue form filled in with the app version,
  build, tvOS version and language; the page's scheme, host and path only
  when the user turns it on, never from a private tab. Ideas are issues
  labelled `enhancement`; security reports go to private vulnerability
  reporting, which `SECURITY.md` describes. Guest has no row (no About
  page). The app sends nothing itself. Email (a public address), a form
  service (a third party reads it) and a server of ours were turned down.
  Merged as `7dbb7fbc`, with the issue forms and `lint:issue-forms`.
- **Suggested sites on the start page** (owner, the same evening;
  [`research/2026-12-05-start-page-suggested-sites.md`](research/2026-12-05-start-page-suggested-sites.md)).
  The research found that a new profile was not empty: it got ten starter
  favourites from Webby. The owner chose to replace them: a new profile
  starts with YouTube, Google, Wikipedia, Internet Archive films, Radio
  Garden, Windy, Flightradar24 and Lichess TV, and a Suggested Sites shelf
  offers Google Photos, TikTok, Google Arts & Culture, Reddit and Khan
  Academy, less what is already a favourite, in every profile until
  hidden (Guest gets all thirteen). Real icons from the start (owner: a
  friendly start page matters more than avoiding those requests). Every
  site passed a check in the simulator; Google's sign-in passes the
  address step with the Desktop agent and refuses the iPhone agent, and
  the password step waits for the owner's own account on the TV. Existing
  profiles keep their favourites. Merged as `967c885b`.
- **Internet Archive films in the native player**
  ([`play-video-misses-internet-archive-player`](bugs/2026-12-06-play-video-misses-internet-archive-player.md),
  found by the start-page checks): the browser now finds a video inside a
  web component's shadow root, from its own world, and a start whose
  `playing` comes late still opens the native player up to 30 s after the
  click. Merged as `261d2874`. Left: Now Playing and the phone remote's
  video controls still look at the document only, and the first hand-back
  on the Internet Archive logged "did not come back after 3 reloads" while
  leaving the video at the right time (not looked at).
- **The pop-up guard:** when the click landed on a link, a window to any
  other address is refused and the link opens; right after a page opens a
  window, a jump of its own tab to another site is refused (a tab-under).
  A click on anything else keeps today's rule (one window within 2 s), and
  This Site's Allow and Block are unchanged (owner). Built: the tab-under
  guard holds for 10 s or until the next click, Allow turns it off too, and
  a refused tab-under shows the pop-up toast without an Open It (the
  coordinator's pick, left standing by the owner). Merged as `5384d969`.

The full check on `f68365fa` (the night of 2026-12-05): lint, the package
tests, the distribution build, every UI test class (2 h 21 min), `e2e`
and `e2e-secure` passed. Send Feedback and the start page each failed the
gate once on `SettingsCatalogTests` (a new Settings row nobody listed);
AGENTS.md now says to run that suite with any new setting.

Also answered by the owner on 2026-12-05: New Tab stays the start page;
page translation waits ("not yet"); the passkey spike, fingerprinting
protection and bookmarks behind the PIN wait; "Sonraya Kaydet" stays the
Turkish Save for Later; the Open on TV Shortcut's link, the TV checks, the
Design Options picks and deleting the old repository wait for the owner.

Started on 2026-12-03. The Mac was overloaded for most of the evening
(two sessions building at once), so the branches finish one at a time.

Merged, each through the gate:

- **The security review** (`4b18664`,
  [`audits/2026-12-03-review-since-1116.md`](audits/2026-12-03-review-since-1116.md)):
  everything since `603f6ef` (358 commits). No high finding, two medium,
  five low, each with a bug file; Before the repository goes public lists
  them.
- **A phone gets the panel and only its own language's table** (`f3153c3`,
  [`design/2026-12-03-panel-language-tables.md`](design/2026-12-03-panel-language-tables.md)):
  about 841 to 869 KB a phone, from 1,296 KB, with one pinned SHA-512 per
  table in the loader. The round keys keep equal columns under a long
  label, and both count strings have their plural forms. No end-to-end
  check sends a changed table; unit tests cover that refusal. Not seen on
  an iPhone.
- **Closest glass is the app icon** (`6de55e8`, the owner's pick on
  2026-12-04; [`design/2026-12-03-icon-in-the-app.md`](design/2026-12-03-icon-in-the-app.md)):
  five layers, `mise run icon` redraws every size, `lint:icon` checks the
  stacks, and DESIGN.md says what is close to Safari's and what is ours.
  The tilt and a real TV are not checked.
- **Two more rounds of names** (`d2f4d6b`, `8d19785`): Later, Parked by the
  owner.

- **The words matched on pages, in all twelve languages** (`8390168`,
  [`research/2026-12-03-page-words-per-language.md`](research/2026-12-03-page-words-per-language.md)):
  a site's skip offers, play labels, the spoken dot, Safari's Favorites
  folder and the privacy words, one file per language, each word from a
  source that can be cited and credited in the notices file. The lint
  fails on a language without its file. No native speaker has read them.
- **A prepared frame reads nothing that links sites** (`c5753d5`, the
  review's first medium finding,
  [`prepared-frame-reads-launch-names`](bugs/2026-12-03-prepared-frame-reads-launch-names.md)):
  page-world names are made per main-frame navigation, the browser's own
  world keeps WebKit's play and pause handlers, and no message from the
  page's world counts as a press. Its sweep closed a second hole, a
  userscript wrapper reachable through `caller`. `lint:page-world` keeps a
  registry of page-world scripts. Device checklist 26.
- **The loader opens a session only when the TV proves the key**
  (`d8b9f69`, the second medium finding and the lock-out links,
  [`loader-trusts-unproven-tv`](bugs/2026-12-03-loader-trusts-unproven-tv.md)):
  the TV's hello carries an HMAC over the challenge and a nonce of the
  phone's; before it the loader reads three message types and nothing
  else; a paired phone never enrols again. A fake TV now runs in the
  tests. Left: a fake TV's refusal can make a phone whose hashes came only
  from a link forget its pairing, at the cost of one scan.
- **A profile switch ends WebKit's processes and removes the shader
  cache** (`3473edb`,
  [`profile-switch-old-audio`](bugs/2026-12-01-profile-switch-old-audio.md)):
  of what that bug left open only the GPU shader cache was real. The next
  profile shows at once and its first page waits, 5 s at most (50 to 67 ms
  measured). A lock ends nothing, on purpose. Device checklist 80.
- **The review's four low findings** (`ceb61b0`): a page's requests are
  decided for the page on screen, not the one still loading (the rule
  guard, pop-ups, autoplay, the players; `lint:pending-page`); site CSS
  that loads an address is refused on the TV and from the phone; the
  converter's update script takes only plain tags and versions; the
  launch-flag lint reads the packages. Its sweep found one more bug,
  [`pending-load-reaches-old-page`](bugs/2026-12-04-pending-load-reaches-old-page.md),
  fixed as `2c3a6a5`, and four questions about site CSS, which the owner
  answered on 2026-12-04: keep each as it is (in
  [`site-css-loads-addresses`](bugs/2026-12-03-site-css-loads-addresses.md)).
- **The three test bugs** (`392a3d6`): the watchdog test judges the page's
  own reports (WebKit suspends a hidden page), refusals are proved by an
  answer or a barrier with `lint:refusals`, and the relaunch helper really
  waits for the Home request (it had matched the log stream's first line
  since 2026-11-14, the cause of the agent-access silence). Open: a PIN
  sheet check in e2e-secure that fails at random
  ([`e2e-secure-pin-sheet-closed-by-real-state`](bugs/2026-12-04-e2e-secure-pin-sheet-closed-by-real-state.md)).

The full check on main `392a3d6` (2026-12-04): lint, the package tests,
the distribution build, `e2e` and `e2e-secure` passed, and 29 of 30 UI test
classes. `FocusTransitions` failed one case of 69,
`testTypedCodeAsksTheTV`: the test still looked for "wants to use this
browser" after the clean-up of 2026-12-02 changed the sentence to "wants to
control this browser". The app was right and the test was stale; the gate
compiles the UI tests and does not run them, so only the full check could
see it. Fixed in the test.

Merged on 2026-12-01 and 2026-12-02, each through the gate:

- **The old profile goes silent before a switch waits** (`043815d`,
  [`profile-switch-old-audio`](bugs/2026-12-01-profile-switch-old-audio.md);
  heard by the owner on the TV). Every tab is suspended before the saves,
  on a switch from the picker or the phone and on a lock; Read Aloud stops,
  the native player hands nothing back, and one close path serves a tab
  close too. The bug stays open for what is left: a Guest page's media
  session metadata, the PDF in the temporary folder, the shared shader
  cache. Device checklist 80.
- **The video bridge left the page's world** (`a926e17`,
  [`video-bridge-names-identify-browser`](bugs/2026-11-21-video-bridge-names-identify-browser.md)):
  no `__wbVideo`, no `window.webkit`, no mark on a video. Eight functions
  the page calls for full screen and media keys are still replaced and
  show their source, so the bug stays open. Device checklist 26.
- **Twelve languages** (`21f79b0` the tooling and German, `9c7912c` nine
  more): Next 5.
- **The localization clean-up** (`4903b9b`,
  [`research/2026-12-02-localization-follow-ups.md`](research/2026-12-02-localization-follow-ups.md)):
  a page menu value goes under its name when both do not fit, the toolbar
  drops the word Private before it shortens the host, and a tab switch
  shows the count alone; Pointer Mode has its literal name back in the
  seven languages that bent it; counts have plural forms; the lint measures
  24 tight labels in points and fails on one wider than its place. What
  it left (the phone's own table, the round keys, two count strings) merged
  on 2026-12-04 as `f3153c3`.
- **A second, a third and a fourth round of names and icons** (`dadbcc3`,
  `e5245eb`, `656cdcd`, `9147523`): Later, Parked by the owner.

Merged since 2026-11-16, one branch each through the gate, while the owner
picks the name and the icon:

- **Answer Cookie Banners leaves no style element in the page** (`87c47ac`,
  [`cookie-answerer-prehide-visible`](bugs/2026-11-21-cookie-answerer-prehide-visible.md)):
  the prehide and the cosmetic rules (`style#autoconsent-prehide`,
  `style#autoconsent-css-rules`) are style sheets bound to the page open at
  that moment, put back on a Back from the cache; a 6-place patch to the
  vendored autoconsent. Only the top frame prehides (5 of 34 frame rules
  lose it). A page can still learn the setting is on from a bait element
  it plants. TV check: device checklist 79.
- **The rule guard asks before it turns a rule off** (`f7f65ff`, the
  owner's choice of the runner-up in
  [`rule-guard-steered-by-page`](bugs/2026-11-16-rule-guard-steered-by-page.md)):
  "A block list rule may be breaking <site>", with Turn Off on This Site
  (kept for good, like Pause Blocking, until the list changes the rule or
  Reset This Site) and Keep Blocking (focus first, and Menu; the site is
  not asked again until the app quits). It waits while anything covers the
  page. TV check: device checklist 77, rewritten.
- **No start script in the page's world** (`2f352eb`,
  [`bootstrap-names-identify-browser`](bugs/2026-11-21-bootstrap-names-identify-browser.md)):
  a page's windows go through WebKit's own `createWebViewWith`, with
  `javaScriptCanOpenWindowsAutomatically` on so a window without a click
  reaches the pop-up rule; the change notifier runs in the client world;
  the unused focus style is gone. A page still finds the video bridge's
  names ([`video-bridge-names-identify-browser`](bugs/2026-11-21-video-bridge-names-identify-browser.md),
  open). TV check: device checklist 26.
- **SafariConverterLib 4.3.2** (`1f8fad5`), early under the owner's
  security exception: the CSS check now decodes escapes and refuses
  `url(`, `image-set(`, `-webkit-image-set(` and `@import`. Our default
  lists convert the same. The update script no longer drops our five
  local patches ([audit](audits/2026-11-07-safariconverterlib.md)).
- **The gate's e2e watches the load while it runs** (`8d903d0`,
  [`e2e-load-rises-during-run`](bugs/2026-11-21-e2e-load-rises-during-run.md)):
  a failure on a busy Mac gets a second run on a new, slim simulator, and
  a pass on a busy Mac says so
  ([`e2e-refusal-checks-pass-under-load`](bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md),
  open). First real runs: `2f352eb` (load up to 37, "passed on a busy
  Mac") and `f7f65ff` (under 20 throughout).
- **Names and icons proposed** (`19ace0d`,
  [`design/2026-11-21-name-and-icon.md`](design/2026-11-21-name-and-icon.md)):
  Tenfoot, Divan, Seyran, Sofa, Fenestra, and three icons; the agent's pick
  is Tenfoot with the sofa icon. Whatever the name, the App Store cannot
  take the app (WebKit is not public on tvOS). The owner liked them and
  left the choice for later (2026-11-22; Later, Parked by the owner).
- **The translation plan** (`475a789`,
  [`design/2026-11-21-page-translation-plan.md`](design/2026-11-21-page-translation-plan.md)):
  about 13 days for Bergamot in a web view (M1 to M3) and a native trial of
  at most 4 days beside it, with go/no-go numbers. The owner answered its
  six questions on 2026-11-22: a Translate Into setting of its own; started
  from the page menu, or per site; the site's next pages translated too;
  other languages downloaded on request (M4, about 3 days more); the web
  view engine only, so the native trial is dropped; the row after Reader.
  Built later, by the owner's choice.

- **The block lists' cosmetic CSS out of the page's reach** (`745b041`,
  [`page-sees-advanced-css`](bugs/2026-11-16-page-sees-advanced-css.md)):
  one WebKit user style sheet per host, at the author level so the rule
  guard's inline override still wins, for a web view's last 8 hosts, as
  the blocker comparison found AdGuard, wBlock and uBlock Origin Lite do in
  Safari. A rule that leaves a block open is dropped alone (before, it took
  the rules after it); the page being left keeps its rules until the next
  one commits; the sheets survive a cross-site commit and a back-forward
  restore. A rule the guard stops leaves the open pages' sheets at once.
  Left: the new page has the old page's rules for the moment between
  WebKit's commit and the app's, and `pushState` keeps the first address's
  rules, as before. Extended CSS stays in the client world, where the page
  sees the inline styles it sets. TV check: device checklist 5d.

- **Extensions' CSS out of the page's reach** (`0139e68`,
  [`extension-css-in-adopted-sheets`](bugs/2026-11-16-extension-css-in-adopted-sheets.md)):
  `insertCSS` is a WebKit user style sheet bound to the tab, as in Safari,
  and ends with the page it went into; a content script's `css` is a sheet
  matched to its patterns. `removeCSS` takes out one sheet, with WebKit's
  `_removeUserStyleSheet:`, and so does every other change of the browser's
  sheets: removing them all left the tab-bound ones in the page. CSS for
  one subframe alone now fails with an error, as Safari puts it in the top
  frame; an extension that inserts frame by frame (wBlock's code does)
  loses its CSS inside frames, and uBlock Origin Lite was not rechecked
  ([`extension-compat.md`](extension-compat.md)). TV check: device
  checklist 78.
- **A page no longer turns the block lists' rules off for good** (`29ae3bc`,
  [`rule-guard-steered-by-page`](bugs/2026-11-16-rule-guard-steered-by-page.md)):
  the rule guard keeps the rules it stops in memory, never on disk, so a
  stop lasts until the app quits. Storage format 4 removes the stops that
  earlier builds wrote. The 2026-11-08 page still recovers on its first
  visit. A page that arranges to look broken still gets a rule off on its
  site until the app quits, which on the TV can be days; asking before
  each stop is the runner-up and the owner's call. TV check: device
  checklist 77.

- **Reader out of the page's reach** (`847d911`,
  [`reader-open-shadow-root`](bugs/2026-11-16-reader-open-shadow-root.md)):
  the article sits in a closed shadow root on a `div`, held only in the
  client world. A page-defined `wb-reader` custom element had handed the
  page the root through `ElementInternals`. The page can still draw over
  Reader and read its theme from the background
  ([`privacy.md`](privacy.md#what-a-page-can-see-of-reader)).
- **A page-world userscript leaves no name on `window`** (`90e3883`,
  [`userscript-hook-name-links-sites`](bugs/2026-11-16-userscript-hook-name-links-sites.md)):
  its reply hook is a script-local binding, and scripts that start at
  document end set it up at document start, so a page that replaced the
  `webkit.messageHandlers` getter learns no handler name either.
- **Find on Page out of the page's sight** (`4237313`,
  [`find-on-page-shows-query`](bugs/2026-11-16-find-on-page-shows-query.md),
  still open for the scroll alone): the matches stay in the client world
  and WebKit's find overlay draws them, dimming the page while the bar is
  open; under Dark Pages a match reads 16.3:1 against main's 14.9:1. A page
  can still tell the word from where the scroll lands, as in any browser.
  TV check: device checklist 76.

- **Ready-made ad blockers compared with ours**
  ([`research/2026-11-21-ready-made-blockers.md`](research/2026-11-21-ready-made-blockers.md),
  `56e251f`, owner): keep ours. AdGuard for iOS, AdGuard Mini and wBlock
  3.2.3 run the same SafariConverterLib we vendor, none runs on tvOS, and
  switching fixes none of the open bugs, which are in our glue. Runner-up,
  not close: uBlock Origin Lite in our extension host. To take: the advanced
  rules' CSS and extensions' `insertCSS` as `_WKUserStyleSheet`s (fixes
  [`page-sees-advanced-css`](bugs/2026-11-16-page-sees-advanced-css.md) and
  [`extension-css-in-adopted-sheets`](bugs/2026-11-16-extension-css-in-adopted-sheets.md));
  SafariConverterLib 4.3.2 (2026-11-19, a CSS-validation bypass fixed; none
  of our 2026-11-09 lists' 2,433 CSS rules is affected) from 2026-11-26,
  under the seven-day rule. Watch wBlock's own Rust engine, `wbe`, which is
  three weeks old and unreleased. The rule guard bug has no counterpart
  anywhere and stays ours to fix.

- **A page can no longer read or undo its site's hidden elements**
  (`febc0d4`): they and the site's CSS are WebKit user style sheets. The
  sweep of everything the app puts into a page also fixed a page reading
  what is typed in the address field and moved Find on Page out of the
  page's world.
- **Gate logs, flakes and test chores** (`c9d11a8`): the gate keeps a
  failing step's log, every hint obeys `-settings.showHints NO`, a lint
  checks launch arguments' setting values, the screenshot script lost its
  repeated adds. The agent-access e2e flake did not come back in 10 runs
  and logs more when it does; the FocusTransitions failures were the
  simulator's HeadBoard watchdog under load.
- **Translating pages, research**
  ([`research/2026-11-16-page-translation.md`](research/2026-11-16-page-translation.md),
  `fe56cfe`): Bergamot is the best engine that runs locally, but the
  Apple TV's web content has no JIT (about 19 ns a loop step against
  0.3 to 1 ns in the simulator, http and https alike), so it translates 12
  to 17 words a second there: a 525-word article in 31 s. The owner
  noted that this is still three to four times reading speed, so
  translating the visible part first may be enough. The JIT question is
  answered below.
- **Dark Pages engines compared**
  ([`research/2026-11-16-dark-pages-alternatives.md`](research/2026-11-16-dark-pages-alternatives.md),
  `dc37d2e`): WebKit's colour filter, the one Apple Mail uses, beat Dark
  Reader. The owner picked it; Dark Reader stays out.

- **The phone loader's transport findings** (`f692052`,
  [`design/2026-11-16-loader-transport-security.md`](design/2026-11-16-loader-transport-security.md)):
  a secure session needs a key-proving answer to a one-time challenge, so a
  token taken from Home mode no longer opens one, and the loader runs only
  the panel it was built with (a SHA-512 pin), asking before it pairs with
  a second TV. A changed panel now needs `mise run loader` before its
  branch merges (`lint:loader`). Hosting the loader waits for the owner: it
  needs an origin of its own. Home mode's `.local` spoofing stays open on
  purpose ([`bugs/2026-11-16-home-mode-mdns-spoof.md`](bugs/2026-11-16-home-mode-mdns-spoof.md)).
- **The input renames** (`0b7d378`, item 6): `normal`, smart focus and
  Pointer Mode, with storage format 3 moving the stored setting.
- **Website Language and App Language** (`830abdf`): two separate
  settings, each Automatic (the TV's language) or chosen, through WebKit's
  `WKContextConfigurationSetOverrideLanguages` and the app's
  `AppleLanguages` (owner: private API accepted). Website Language is one
  language, because WebKit tells sites only the first of a list. Both
  apply the next time the browser opens, with a note under each and Quit
  Web Browser Now, which saves everything first. TV checks: device
  checklist 75.
- **Dark Pages on WebKit's colour filter** (`9d07851`): the filter in a
  user style sheet the page cannot read; today's invert, from document
  start and with two bugs fixed, only where a WebKit lacks the filter. TV
  checks: device checklist 24a to 24d.
- **No JIT on the TV, by design**
  ([`research/2026-11-17-tv-jit.md`](research/2026-11-17-tv-jit.md),
  `293b854`): WebKit gives tvOS's web content process no JIT entitlement,
  and no switch in the app brings it back. Translating as you read keeps
  ahead of the reader at 12 to 17 words a second without slowing the page.
  The translation choice is the owner's: Bergamot as you read (about two
  weeks), native Bergamot, or an opt-in cloud service.
- **Element pickers compared**
  ([`research/2026-11-16-element-pickers.md`](research/2026-11-16-element-pickers.md),
  `254de8c`): keep ours; watch the uBlock Origin, Brave and AdGuard picker
  fixes and turn each into a test. Two possible holes upstream (uBlock
  Origin Lite, Adblock Plus) were found by reading only; checking and
  reporting them is the owner's call.
- **The merge gate** (`6891aa7`): a grep that finds nothing no longer ends
  it without its kept log.

The three blocking bugs from the page sweep (2026-11-16) are merged,
above. To do from the blocker comparison
([`research/2026-11-21-ready-made-blockers.md`](research/2026-11-21-ready-made-blockers.md#what-to-take)),
besides those two bugs:

1. **SafariConverterLib 4.3.2, in early** (`5b6191c`, branch
   `chore/safariconverterlib-4.3.2`). Released 2026-11-19, it would have
   cleared the seven-day rule on 2026-11-26; the owner approved an
   exception for this version on 2026-11-21. It fixes GHSA-m8p4-xghg-8g4c,
   a bypass of 4.3.1's CSS check (`URL(`, CSS escapes, `image-set()`,
   `@import`, `url()` in an extended rule's style block) that let a list
   rule make pages fetch an address of its author's choosing. The whole
   diff is in the
   [audit](audits/2026-11-07-safariconverterlib.md#v432-2026-11-21);
   `CSSAddressTests` sent 47 of its 52 rules to the page on 4.3.1 and none
   on 4.3.2. Our default lists convert exactly as before (2,795 CSS rules
   scanned, none rejected); lists added by address are converted again.
   The update script now keeps our local changes (`2535d16`).
2. The later items and the watch on wBlock's `wbe` are under Later, From the
   blocker comparison, and Ongoing.

Found on 2026-11-21, low: the bootstrap's names tell a page it is in this
browser ([`bootstrap-names-identify-browser`](bugs/2026-11-21-bootstrap-names-identify-browser.md)),
and Answer Cookie Banners' prehide style tells it the setting is on
([`cookie-answerer-prehide-visible`](bugs/2026-11-21-cookie-answerer-prehide-visible.md)).
The gate's e2e failed one check when other agents' builds raised the load
from 20 to 247 after it started, and passed on a rerun
([`e2e-load-rises-during-run`](bugs/2026-11-21-e2e-load-rises-during-run.md)).

The full check of main with all of them in (`f692052`, 2026-11-17): lint,
package tests, UI tests (1 h 54 min), e2e and e2e-secure passed. The
distribution build failed on a test flag the colour filter merge left out
of the stand-in
([`distribution-build-missing-flag`](bugs/2026-11-17-distribution-build-missing-flag.md),
fixed in `c10dd4d`, which also makes every merge's lint catch it).

The other open bugs are in `mise run bugs -- --open` (11 in all on
2026-11-22), among them the first Select lost after a held menu, held
Play/Pause over media, Control Center showing nothing for a page's audio,
and the native player's watchdog test that loses the page's reports under
load
([`player-watchdog-page-stops-reporting`](bugs/2026-11-22-player-watchdog-page-stops-reporting.md)).

Decided by the owner on 2026-11-21: Home mode keeps the `.local` name
as an accepted home-network risk
([`home-mode-mdns-spoof`](bugs/2026-11-16-home-mode-mdns-spoof.md),
closed); the loader is hosted after the name is chosen, on a GitHub
organisation site or Cloudflare Pages; the rest is running, above.
On 2026-11-22 the owner answered the translation plan's questions (above)
and parked the name and icon and the picker-hole check (Later, Parked by
the owner).

Waiting on the owner, on the TV: device checklist 85 and 86 (the Webby
fixes), 75 (languages), 24a to
24d (Dark Pages),
5d (the lists' CSS), 26 (a page's windows), 76 (Find on Page's overlay),
77 (the rule guard's question), 78 (extensions' CSS) and 79 (Answer Cookie
Banners), a look at Reader with smart focus on one of its links, and the
first open of `29ae3bc` or later, which moves the stored settings to format
4. The TV has 0.5.1, `4e4f2dd4`, with every Webby fix, since 2026-12-08
(it had 0.5.0, `0817f996`, from 2026-12-06). Added on 2026-12-01, for the
next install: 80 (a profile switch silences the old profile) and 26's five
video checks after the bridge moved. Also the owner's: an icon and a name
(Later, Parked by the owner), and deleting the old build folder on the
external drive, which the agent's tools refuse to do. From the clean-up:
whether the page menu's names may shrink to 80% before they are cut, which
DESIGN.md's Long labels rules out and five rows need (DESIGN.md, the page
menu), and a native speaker's look at four wordings the note lists.

## Next

In this order (owner, 2026-11-07). Each step is built, checked on the
Apple TV and pushed before the next starts. Open bugs
(`mise run bugs -- --open`, [`BUGS.md`](BUGS.md)) come before new features.

1. **Open bugs.** Fix what `mise run bugs -- --open` lists. That command
   is the list to trust. Of the ones open on 2026-12-23, all but AdGuard
   Popup Blocker's Options menu (fixed on 2027-01-01) need the Apple TV or
   a site only the owner uses.
2. **Small items.** Done (2026-11-07); see
   [`roadmap/done/2026-11-07-small-items.md`](roadmap/done/2026-11-07-small-items.md). The stray-touch
   bug stays open in [`2026-11-07-stray-thumb-moves-pointer.md`](bugs/2026-11-07-stray-thumb-moves-pointer.md) until the owner's thumb has
   tried it.
3. **Userscripts and a small extension host.** Per-site scripts and CSS run
   at page load or on entering and leaving full screen, added by hand, off
   in private tabs. Then a host for extensions that are mostly content
   scripts (a `chrome.storage` / `chrome.runtime` layer and a hidden
   background page), since WebKit's own WKWebExtension is compiled out of
   tvOS. AdGuard Extra and AdGuard Popup Blocker ship as built-in scripts.
   An element picker hides a chosen element on a site for good.
   **Built** (details in [`engine.md`](engine.md#userscripts-and-extensions),
   [`privacy.md`](privacy.md#userscripts-and-extensions) and
   [`storage.md`](storage.md#userscripts-and-extensions)): userscripts with
   Greasemonkey/Tampermonkey metadata, a GM API subset and a per-script
   content world, installed from a `.user.js` address through an install
   sheet, updated only by hand; per-site CSS; AdGuard Popup Blocker built
   in and AdGuard Extra installed from AdGuard's server (no licence to ship
   it); an extension host for content-script extensions (`.crx`, `.xpi`,
   `.zip`; `chrome.runtime`, `storage`, `i18n`, a little of `tabs`,
   `alarms`; a hidden background page), proved with Dark Reader 4.9.135;
   Hide an Element in This Site. Known limits: no `@resource`, menu
   commands or `GM_openInTab`; no `tabs.executeScript` or `webRequest`;
   declarativeNetRequest without redirect and header rules (3d);
   background pages stop after five idle minutes; CRX signatures are not
   checked.
   Running in full screen (entering and leaving it) was not built.
3a. **Merged (2026-11-07).** Userscripts round 2 (the gaps above plus a
   30-script Greasy Fork compatibility table, measured in the simulator;
   the TV run is queued in 3d);
   per-site settings in This Site (zoom, Request As, Dark, pointer mode,
   autoplay, pop-ups, JavaScript, clear site data) and a Website Settings
   list; a table of every remote input per screen
   ([`remote-controls.md`](remote-controls.md)), hold Back for search and a
   quick switch between Move Pointer and Clicks Only.
3b. **Phone remote, round 2** (owner, 2026-11-07). Merged (2026-11-07),
   see [`roadmap/done/2026-11-07-phone-remote-round-2.md`](roadmap/done/2026-11-07-phone-remote-round-2.md).
   - A "Page" tab on the phone: zoom out, in and reset, and the per-site
     settings of This Site (Request As, Dark, autoplay, …). Nothing changes
     unless a button is pressed. No pinch zoom: the owner expects to pinch
     by accident while scrolling with two fingers.
   - Everything the Siri Remote can do, the phone can: Back, the menu
     (Play/Pause), Home and Select as buttons. The phone's Back never
     leaves the app; on the first page it does nothing.
   - On screens without the pointer (the menu, the start page, panels,
     the tab grid) the phone lists the screen's controls as its own
     buttons, read the way agent access reads them, and a tap presses one
     (option A, chosen 2026-11-07). It needs the accessibility runtime
     started while a phone is connected, a private call agent access
     already makes; a tvOS update could break it, and the list then comes
     back empty. Rejected: the app moving focus itself when the phone
     swipes (option B); SwiftUI ignored focus requests from outside the
     focused section, so every screen would need its own focus code.
3c. **Crash hardening** (owner, 2026-11-07, after three crashes in 17 s
   from Now Playing's artwork handler; docs/bugs/2026-11-07-page-media-crash.md). Find the next crash before
   the owner does:
   - Audit every place a system framework calls our code back (handlers,
     delegates, observers, `WKURLSchemeHandler`, MediaPlayer, AVKit,
     Network, App Intents) for the isolation it runs on, and every
     `MainActor.assumeIsolated`, `@unchecked Sendable`, `nonisolated(unsafe)`,
     force unwrap, `fatalError` and `try!`. A lint that flags closures given
     to known background-queue APIs from main-actor code.
   - Runs under Thread Sanitizer and the Swift concurrency runtime checks in
     the simulator; a monkey test that sends random remote presses, pages
     and phone-remote commands for an hour and fails on any crash or hang.
     *Merged (2026-11-08; [`testing.md`](testing.md#sanitizers)):*
     `scripts/sanitizers.sh` (Thread, Address or Undefined Behavior
     Sanitizer, with Main Thread Checker and Swift's executor checks) and
     the seeded monkey (`BrowserUITests/Monkey` plus
     `scripts/monkey/run.mts`, which acts as the phone at the same time).
     The first Thread Sanitizer launch found a Debug-only trap in the
     vendored FilterEngine (docs/bugs/2026-11-07-debug-unaligned-read.md). An hour under
     Thread Sanitizer in the simulator (four 15-minute runs, seeds 1001 to
     1004, main at `9e336fb`): 3,075 remote presses, 9,339 phone commands,
     40 trips to the home screen (Menu at the root), no crash, no hang, no
     web content process end, and no Thread Sanitizer, Main Thread Checker
     or Swift executor report. The simulator's own screen saver
     (`IdleScreen`) crashed four times and `intelligencetasksd` once; both
     are system processes. A fifth 15-minute run on main at `07ee0dd`
     (seed 1005, after the WebKit engine round) was clean too: 770
     presses, 2,374 phone commands. BrowserCore's 641 tests pass under
     `--sanitize=thread`. Under Address Sanitizer: monkey runs of 5 minutes
     (main at `9e336fb`) and 2 minutes (`07ee0dd`) with no report,
     `FocusTransitions` 21 of 21 (`07ee0dd`), and the package tests with
     one timing failure (`DeadlineTests`: a 1 s limit measured 1.3 s on a
     loaded Mac).
   - Crash reports collected automatically: a script that pulls the TV's
     `.ips` files with devicectl after every device run and turns them into
     a readable stack, and a crash marker at launch that writes the previous
     run's end to the diagnostics log. Check whether MetricKit's crash
     diagnostics exist on tvOS.
   - Each crash found becomes a test before its fix (AGENTS.md rule 4).
   *Audit, lint and crash reports done (branch `fix/crash-audit`,
   2026-11-07):* [`crash-audit.md`](crash-audit.md) lists every framework
   callback and trapping construct with its verdict. Fixed: the Now
   Playing commands' queue, and three numbers from pages or UIKit that
   trapped `Int` (subtitle hours, the cookie banner duration, element
   frames). `scripts/lint/concurrency-callbacks.py` flags the class and
   prints nothing today. `scripts/device/crashes.sh` reads the TV's
   reports, and `install.sh` shows the ones since the previous install.
   The crash marker logs a run that ended in front. MetricKit's
   diagnostics are unavailable on tvOS. Two crashes from the TV's reports
   were recorded (the search screen's exception,
   [`bugs/2026-11-07-search-screen-exception.md`](bugs/2026-11-07-search-screen-exception.md),
   since closed; a WebKit Now Playing assertion,
   [`bugs/2026-11-06-now-playing-webkit-crash.md`](bugs/2026-11-06-now-playing-webkit-crash.md)). Step 3c is done.
3d. **Queued (owner, 2026-11-07, after the running agents finish).**
   - install.sh refuses to restart the app while the owner is using the TV
     (last input within ten minutes), unless forced.
   - Extension extras: `runtime.connect` ports, declarativeNetRequest (to
     `WKContentRuleList`), popup and options pages. *Built (branch
     `feat/extension-extras`, 2026-11-08); see
     [`roadmap/done/2026-11-08-extension-extras.md`](roadmap/done/2026-11-08-extension-extras.md).*
   - The 30-script userscript compatibility table measured on the Apple TV
     ([`userscript-compat.md`](userscript-compat.md) has the simulator run).
4. **Siri.** App Intents so Siri opens the app with a search or an
   address ("search for … in Web Browser", "open youtube.com in Web
   Browser"). App Intents need no App ID; check first how far tvOS 27.2's
   Siri supports app phrases. The Siri button itself stays the system's:
   apps never receive it, and it dictates into any open text field.
   *Built (branch `feat/siri`, 2026-11-07):* five App Shortcuts (open a
   favourite by name, search, open a website, new private tab, start page)
   in English and Turkish; tvOS registers them in the simulator. A search
   or an address cannot ride in the first sentence, so Siri asks for it.
   Whether the Siri Remote runs third-party phrases at all is undocumented;
   the owner's voice test (device checklist 34) decides. See
   [`engine.md`](engine.md#siri). Owner's test (2026-11-07): "open … in
   Web Browser" did nothing on the Apple TV; pressing the Siri button
   inside the app dictates into its search, which works. The shortcuts
   stay.
5. **More languages** after English and Turkish: German, Spanish, French
   and others. Counted on 2026-12-01: one string catalog holds the app's
   text (`Localizable.xcstrings`, 1117 strings, about 6800 English words),
   plus 12 Siri phrases and the app's name. An agent can translate that
   in one pass. What it costs afterwards: every new string then needs
   each language, nobody here can read most of them, and long words
   (German) need a look on every screen. The coordinator's order, for the
   owner to confirm: German, French, Spanish, Italian, Portuguese
   (Brazil), Japanese, then Dutch, Korean, Simplified Chinese and Russian.
   Arabic and Hebrew wait, because right-to-left needs every custom
   layout checked. Best done after the rename, since the name is in the
   strings, and close to going public, so few new strings follow it.
   *Started (branch `feat/l10n-languages`, 2026-12-01):* the tooling and
   German. The count was low: the phone panel (705 strings) and the loader
   (35) bring it to 1,869 strings and about 11,300 words. The name is in
   none of the catalogs, only in two panel strings. The other nine languages
   follow [`l10n/TRANSLATOR-BRIEF.md`](../l10n/TRANSLATOR-BRIEF.md);
   [`localization.md`](localization.md) has the rest.
   *Done (2026-12-02, `21f79b0` and `9c7912c`):* the owner asked for it
   before the rename, since the name is in two panel strings only. German,
   French, Spanish, Italian, Portuguese (Brazil), Dutch, Russian, Japanese,
   Korean and Simplified Chinese ship beside English and Turkish, 1,869
   strings each. Nine translators worked at the same time, 22 to 30 minutes
   each, from Apple's own terms; nobody here can proofread most of them. A
   new English string now fails the lint until every language has it. Five
   screens were looked at in each language in the simulator; alerts, the
   profile picker, Reader, the player and the phone remote on an iPhone
   were not. The clean-up merged as `4903b9b`. Left: the words the app matches on
   web pages (skip buttons, bookmark folder names), which are still English
   and Turkish only, and Arabic and Hebrew.
6. **Design pass.** Review every screen against the tvOS guidelines:
   focus states (the start page's search field is too faint), Liquid
   Glass from system components only, motion and spacing.
   *Designed and agreed with the owner (2026-11-12 to 2026-11-14); not
   started.* The app as the browser Apple would ship on Apple TV, after
   Safari on visionOS and iPadOS: a floating glass toolbar and a sidebar
   that lists the tabs in place of the Play/Pause menu, smart focus on
   the page, shelves for the start page, one panel style, Light and Dark.
   Rules and tokens: [`DESIGN.md`](../DESIGN.md). Drawn screens:
   [`design/2026-11-12-safari-for-tvos-concept.html`](design/2026-11-12-safari-for-tvos-concept.html).
   Reasons, the decision log, and each stage's files, risks, tests and
   docs:
   [`design/2026-11-12-safari-for-tvos.md`](design/2026-11-12-safari-for-tvos.md#the-plan).
   The stages are 6a to 6g, in this order. Each is its own branch through
   `mise run gate` and leaves the app usable; the old menu stays until
   6f ends. Stages 6a to 6f build and check Dark only; 6g turns Light on
   and checks it once (owner, 2026-11-14).
6a. **Design stage 1: tokens.** Done (2026-11-14); see
   [`roadmap/done/2026-11-14-design-stage-1.md`](roadmap/done/2026-11-14-design-stage-1.md).
   One token module in
   BrowserCore that transcribes `DESIGN.md`'s front matter, with a Light
   and a Dark value for every colour and a test that compares the two
   files in both directions. The app stays Dark only and reads the Dark
   values. Apple's text styles in place of fixed font sizes; colour, size
   and radius literals out of the views; a lint that keeps them out.
   Default Page Zoom becomes 175%, and a page too wide for it is fitted to
   the width each time it loads; the site does not keep it. No screen
   changes its structure.
6b. **Design stage 2: one panel style and the Settings Back fix.** Done
   (2026-11-14); see
   [`roadmap/done/2026-11-14-design-stage-2.md`](roadmap/done/2026-11-14-design-stage-2.md).
   Every full-screen panel gets the same title, safe area and
   list column. Settings becomes a list of pages with Advanced last, for
   the engine's internals. Back in a pushed page goes back one page
   ([`2026-11-12-settings-pushed-page-back.md`](bugs/2026-11-12-settings-pushed-page-back.md)),
   and the Remote Controls Guide says what the remote does today
   ([`2026-11-12-remote-controls-guide-out-of-date.md`](bugs/2026-11-12-remote-controls-guide-out-of-date.md)).
   Settings gains Recently Deleted, with the profiles, and its Restore;
   a deleted synced profile goes from every Apple TV
   ([`storage.md`](storage.md#recently-deleted)).
6c. **Design stage 3: start page and Top Shelf.** Done (2026-11-14); see
   [`roadmap/done/2026-11-14-design-stage-3.md`](roadmap/done/2026-11-14-design-stage-3.md).
   The start page as shelves, Continue Watching first, then Favorites, Frequently
   Visited and Recently Closed, without the wordmark, greeting, clock and
   Browse row. The app opens on the last tab; the start page shows only
   in a new tab. A native screen for a page that cannot load; site tiles
   and Top Shelf tiles on the same cell rules.
6d. **Design stage 4: tabs, Bookmarks, History and the search screen.**
   Done (2026-11-14); see
   [`roadmap/done/2026-11-14-design-stage-4.md`](roadmap/done/2026-11-14-design-stage-4.md).
   All Tabs with the "N Tabs | Private N" switch, focus on
   the current tab, Close Tab in the held menu, Play/Pause back to the
   page, no swipe-up close, and a one-time hint, "Hold Select to close a
   tab", the first time it opens; one tab order for the grid and the
   coming list. Bookmarks and History on the shared cells. The search screen
   with Favorites before anything is typed, your own sites before the
   engine's suggestions, and a private look. First: check that the phone
   remote can press a held menu's items.
6e. **Design stage 5: This Site becomes the page menu and Website
   Settings.** Done (2026-11-14); see
   [`roadmap/done/2026-11-14-design-stage-5.md`](roadmap/done/2026-11-14-design-stage-5.md).
   One eleven-row menu with Zoom first and
   Pointer Mode for the site (part A, branch `feat/design-stage5`), and
   the rest of This Site as a panel in the stage 2 style (part B, after
   stage 2). No Translate: the Translation framework is unavailable to
   tvOS apps (DESIGN.md, The page menu).
6f. **Design stage 6: the toolbar and the sidebar replace the menu.** Done
   (2026-11-15); see
   [`roadmap/done/2026-11-14-design-stage-6a-toolbar.md`](roadmap/done/2026-11-14-design-stage-6a-toolbar.md),
   [`roadmap/done/2026-11-15-design-stage-6b-sidebar.md`](roadmap/done/2026-11-15-design-stage-6b-sidebar.md),
   [`roadmap/done/2026-11-14-smart-focus-trial-fixes.md`](roadmap/done/2026-11-14-smart-focus-trial-fixes.md)
   and [`roadmap/done/2026-11-15-design-stage-6d-remove-the-menu.md`](roadmap/done/2026-11-15-design-stage-6d-remove-the-menu.md).
   The toolbar, raised by Play/Pause, a fresh Up at the top and Back on a
   tab's first page; the reading pill; the sidebar beside it with the
   Play/Pause cycle page, toolbar, sidebar, page, and Left at the edge;
   Share; smart focus as the default, with held Select for the pointer and
   Pointer Mode per site. The old Play/Pause menu is gone, every button
   with a home ([`engine.md`](engine.md#the-old-menu-and-where-its-buttons-went));
   the Remote Controls Guide is in Settings only, and a profile's first
   page says "Press Play/Pause for the toolbar" once. Hover menus open on
   Select (`2cb3785`). Smart focus stays the default, with Pointer and
   Click Only as choices (owner, 2026-11-15). Left open: the two sites
   behind an entry gate the trial has not pressed.
6g. **Design stage 7: Light, accessibility and the TV.** Part A merged
   (`dd7f578`, review fixes `c6f2c1c`): every screen outside the chrome
   reads its colours for Light and Dark and follows Larger Text, Increase
   Contrast, Reduce Transparency and Reduce Motion. Part B merged
   (`ffcf35f`): the chrome's findings, the carried design-check items, the
   temporary Design Options, and Light turns on: the app follows the
   system's appearance. See
   [`roadmap/done/2026-11-15-design-stage-7.md`](roadmap/done/2026-11-15-design-stage-7.md).
   The pointer keeps its glide under Reduce Motion (owner, 2026-11-15).
   What is left is the owner's, on the TV: how light the tint over a page
   can go; one toolbar capsule against three groups; the wide sidebar
   against the narrow one (all three in Settings > Advanced > Design
   Options until then); Left at the leading edge opening the sidebar; Up
   at the top on the owner's sites. Then Design Options leaves in one
   commit.
   - **The audit** ([`audits/2026-11-14-stage7-light-accessibility.md`](audits/2026-11-14-stage7-light-accessibility.md))
     carries each finding's status. Open after part B: I2 (no public API
     reads tvOS's Focus Style), V2 (a recheck of the toolbar's VoiceOver
     values, not in part B's list). L12 is moot: stage 6d deleted the old
     menu.
   - **Left from the design checks:** the pill turning into the toolbar
     (optional); the panel's top (y 30) and the toolbar's (y 60) settle
     with the width and glass the owner picks.
   - **On the TV:** the tint, the groups, the sidebar width, the Left edge,
     Up at the top, the pill's 4 seconds, and whether tvOS 27's generated
     subtitles appear on top of a page's own in the native player.
6h. **tvOS 26 and 27 APIs that touch what already ships** (owner,
   2026-11-14: these go before stage 7 ends; the rest of the API list
   waits until after it). From
   [`research/2026-11-14-tvos-26-27-apis.md`](research/2026-11-14-tvos-26-27-apis.md):
   - Now, alongside stage 6: done 2026-11-15
     ([`roadmap/done/2026-11-15-tvos-apis-shipped.md`](roadmap/done/2026-11-15-tvos-apis-shipped.md)):
     the generated-subtitles guard, `systemPrefersReducedResourceUsage`,
     plain words for a TLS 1.0 or 1.1 server, and the accent-colour check.
     `networkResourcePriority` was left out: it ranks only players within
     the app. The lever that does what it was meant for is
     `networkServiceType = .background` on the block-list downloads, for
     automatic refreshes only, so a refresh the owner starts stays fast:
     done 2026-11-15 (`RefreshLane`,
     [`engine.md`](engine.md#which-network-lane-a-refresh-uses)).
     Still for the TV in stage 7: whether generated subtitles appear on
     top of a page's own.
   - After the toolbar merges and before stage 7's tint pick: the scroll
     edge effect under the toolbar and the reading pill (#2). Probed
     2026-11-15, behind `-WBScrollEdgeEffect YES`
     ([`engine.md`](engine.md#the-scroll-edge-effect-under-the-toolbar)):
     right on plain pages, wrong on a page's fixed header, and no change to
     how light the tint can go. Stage 7 decides whether it ships.
   - With the Control Center bug: a bare app with only a `MediaSession`
     (#7) beside the bare `AVPlayerViewController` app its next step
     already plans
     ([`bugs/2026-11-08-control-center-no-audio.md`](bugs/2026-11-08-control-center-no-audio.md)).
6i. **The old input modes leave the code** (owner, 2026-11-15, after
   deciding smart focus stays the default). After stage 7 merges, while
   few branches are open: remove the code nothing reachable uses (the
   pointer label's dead branch, held Select's Scroll leftover, the stale
   String Catalog entries, comments and file names that describe the old
   mode cycle), and remove Scroll mode with Settings > Siri Remote > Switch
   Modes With > Double Click, its only way in. Pointer and Click Only stay.
   Later, when no branch touches the input code: rename the internal names
   to the product's words (`cursor` to pointer, link mode to smart focus),
   with the stored setting values, backups and agent output that carry
   them. The list of what goes, with file and line:
   [`design/2026-11-15-old-input-modes.md`](design/2026-11-15-old-input-modes.md).
   *First half done (2026-11-15):*
   [`roadmap/done/2026-11-15-old-input-modes-removed.md`](roadmap/done/2026-11-15-old-input-modes-removed.md).
   Left: the renames.
7. **Ultrawide output.** On the owner's 3440 x 1440 monitor some sites
    did not fill the screen and left empty bands at the edges. With the
    TV switched back from the 1080p development format to the monitor's
    native format, find out why (web view and safe-area sizing, overscan,
    the page's viewport width, the native player's video gravity) and make
    pages and video use the whole width. Screenshots crop on that format,
    so compare against what the owner sees. Nothing was built for it.
    Owner, 2026-12-01: it looks right now. Nothing is planned; a site
    that shows bands again reopens this, with its address kept outside
    the repository.
8. **Comparison.** An agent compares the app with every other
    implementation in [`SOURCES.md`](SOURCES.md) (strengths, gaps, new
    repositories and commits), and the owner picks the next round from it.
    *Done (2026-11-08, branch `docs/comparison`):*
    [`research/2026-11-08-comparison.md`](research/2026-11-08-comparison.md)
    covers the tvOS browsers and, at the owner's request, Android TV, Fire
    TV, smart-TV and console browsers; its candidates are listed under
    Later. The owner picks.
9. **Profiles**: done
    ([`roadmap/done/2026-11-08-profiles.md`](roadmap/done/2026-11-08-profiles.md)).
    Left: the two Apple TV checks at the end of that file.
10. **Edge scrolling from the phone's touchpad**: done
    ([`roadmap/done/2026-11-08-phone-edge-scroll.md`](roadmap/done/2026-11-08-phone-edge-scroll.md)).
11. **The phone does what the remote can't** (owner, 2026-11-10: "all of
    them, in order"). Editing that is slow or impossible with a Siri
    Remote moves to the phone remote. Started 2026-11-10, alongside an
    extension compatibility round (about 20 popular extensions measured,
    then `scripting`, `tabs.executeScript`, context menus and
    notifications):
    - Backup and Restore of a profile from the phone (branch
      `feat/phone-backup`), and a Library on the phone: favourites and
      bookmarks edited in bulk, history search and clearing, website
      settings (`feat/phone-library`).
    - Then, in this order:
      1. Add-ons on the phone: turn on and off, update and delete;
         install from a link or a file; a userscript editor; per-site
         CSS; unhide hidden elements. (Branch `feat/phone-addons`,
         [done entry](roadmap/done/2026-11-10-phone-addons.md).)
      2. My Filters: your own block and hide rules, and a list added by
         address. (Branch `feat/my-filters`,
         [done entry](roadmap/done/2026-11-10-my-filters.md).)
      3. A subtitle file from the phone for the video that is playing
         (branch `feat/phone-subtitle-file`,
         [done entry](roadmap/done/2026-11-10-phone-subtitle-file.md)).
      4. Every setting on the phone, with search.
      5. Custom search engines and keywords. (4 and 5: branch
         `feat/phone-settings`,
         [done entry](roadmap/done/2026-11-10-phone-settings.md).)
      6. Send to Phone: the TV's page opened, copied or shared on the
         phone.
      7. Diagnostics on the phone: the log shown on the phone and saved
         as a file, with the crash list. (6 and 7: branch
         `feat/phone-send-diagnostics`,
         [done entry](roadmap/done/2026-11-10-phone-send-diagnostics.md).)
      8. Profiles on the phone: create, rename, delete, and copy one
         profile into another (branch `feat/phone-profiles`,
         [done entry](roadmap/done/2026-11-10-phone-profiles.md)).
12. **When You Start a Video** (owner, 2026-11-15): on a site set to Open
    the Native Player, a video the viewer starts opens straight in the
    native player. Done (branch `feat/native-player-on-play`,
    [done entry](roadmap/done/2026-11-15-native-player-on-play.md)). Round
    2 (owner, 2026-11-15): Select on a ready video opens the player at once,
    and the film after a pre-roll opens while the ad does not (branch
    `feat/native-player-instant`,
    [done entry](roadmap/done/2026-11-15-native-player-instant.md)). Left:
    a try on the owner's film sites on the TV.
13. **Dark Pages: Automatic** (owner, 2026-11-15): Off, On or Automatic
    in Settings, and Default, Off, On or Automatic per site, so a news
    site is dark at night and normal by day, following the Apple TV's
    Appearance live. With it, the toolbar's page menu button draws Safari
    27's glyph (`text.menu`) instead of "AA". Done (branch
    `feat/dark-pages-automatic`,
    [done entry](roadmap/done/2026-11-15-dark-pages-automatic.md)). Left:
    an evening on the TV with Appearance set to Automatic.
14. **Useful before the API list** (owner, 2026-11-15: things you use
    every day come before the tvOS API items, which now start with the
    PDF probe and end with AVMetrics).
    Merged on 2026-11-15, each with its done entry under
    [`roadmap/done/`](roadmap/done/):
    - PIN: a recent unlock survives a relaunch, a PIN typed on the phone
      unlocks the TV too, a direction pattern of 4, 5 or 6 steps (default
      4, owner) as a second lock, and a return after the TV slept asks
      (`018a5e5`, `8cbcf92`).
    - Video sites: automatic redirects blocked per site (off by default,
      owner), remembered subtitle and audio language and speed, a site's
      own Skip Intro or Next Episode, Open in Infuse and Open in YouTube
      (`f59bef2`); Infuse is not offered where YouTube is (`26040fe`).
    - Tap to Click on every screen, the PIN pad included, never over a
      playing page video; a double press of Play/Pause raises the toolbar
      over page media; a Play/Pause held 0.6 s or more always holds
      (`c2f4024`, `36df94e`, `26040fe`).
    - Idle tabs freed after five minutes, two crash reloads per burst,
      a WebGPU probe; the Apple TV has no WebGPU (`fdb184e`).
    - A blocked page names its list or rule, with Allow This Website
      (`ae0a617`).
    - Share: Open In, Remove Bookmark and Remove from Favorites, Send to
      Phone naming the phone, a large QR code; tvOS has no share sheet,
      AirDrop or clipboard for apps (`608ba51`).
    - PDF links open in PDF.js in a sandboxed web view with no network,
      only after the user picks Open, with a crash marker and lower caps;
      the app's own requests stop at their size and time limits
      (`09070e6`, `a089176`).
    - Storage migrations: numbered steps per device and per profile, old
      data kept until the new data reads back, migrate or drop on purpose
      (`c0c2e24`).
    - Versions 0.1.0 with release-please (off while private), the update
      notice (GitHub's latest release at launch and on return, a 5 minute
      floor, shown once a day per version, a GitHub mock in the test
      server), the free-account switch and an install guide (`969b673`).
    - Rearranging like the Home Screen: Move on favourites and bookmarks,
      only the carried tile jiggles, Back keeps it where it is (the
      sidebar's tab Move too), and Left from the start page opens the
      sidebar (`03b06c7`).
    - The TV checks of the morning merges passed on the TV (device
      checklist 22b, 66 to 70, Infuse, YouTube). Left for the next
      session with the owner: the phone PIN, the sleep rule (now with
      `atv.py` sleep and wake steps), the pattern swipe retest, and the
      six TV-only bugs.
    - Reader view on Mozilla's Readability with themes and text size,
      and Read Aloud with the best installed voice, a voice per language
      and a speed (`50ef8b5`, `d1e7546`).
    - Tab pictures survive a restart, kept in the cache and never shown
      before a locked profile opens (`c2ee7e7`).
    - User agents: Safari's version from the running tvOS, the app named
      in its own requests, and the Apple TV agent's load loop fixed
      (`9210173`).
    - Add Profile: each picture, colour and button takes focus on its
      own, with a lint against several buttons in one form row
      (`8d455ea`).
    - A calmer jiggle that slides at the edges, Left from the toolbar's
      leftmost control opens the sidebar, and look-alike userscripts
      start afresh (`6ca1074`).
    - The pre-public scan's fixes: block lists can no longer run
      `trusted-` scriptlets past the gate, privileged userscripts stay
      out of the page's world, `@connect self` and the install sheet's
      focus (`8c8df86`); only the TV approves add-ons and trusted rules, a
      phone unlocks only by its own PIN, locks are checked when a command
      runs, and Siri waits for the PIN (`8d0f4f9`); licence texts, the
      update check trusting only this repository over https, launch
      flags from the arguments only, documentation addresses in tests
      (`5f684c1`); extensions reach only the hosts and tabs they hold,
      and every redirect hop is checked (`6324d7d`).
    - The 30 userscripts measured again after the world change: four
      lost part of what they do (RU AdList, AutoPager, AdsBypasser,
      h5player), with three ways back for the owner to choose from
      ([`userscript-compat.md`](userscript-compat.md#since-the-world-rule-changed-2026-11-15),
      `e8d673d`).
    - A loopback stream proxy for Infuse is unworkable: RunningBoard
      decides to suspend the app about 31 s after Infuse comes forward
      (read from its decisions in the simulator, which then ignores
      them; not measured on the TV) (`bf710b8`).
    - The phone's address field fills with the TV's address, selected,
      to edit and open; while it is empty it shows the site's name, as
      Safari does (owner, 2026-11-16) (`9b126b7`).
    - Seeking: Left and Right skip a page video's own full screen 10 s,
      a held arrow keeps skipping every half second, with a position
      toast; the native player gets Skip Back and Skip Forward after
      Subtitles (C19, C12; `ad7be5a`, `cfc2b16`).
    - A held Select over a link opens its actions: new tab, private tab,
      bookmark, Send to Phone, QR code; the pointer switch is its last
      row (C5, `2fc1739`).
    - Text in Pictures, off by default: smart focus reaches labels drawn
      in canvases and images through Vision; the TV's timing decides
      whether it stays (device checklist 72, `7a3bf0d`).
    - Save for Later: a Share row, a start page shelf, a sidebar list and
      the phone's Library, per profile, in backups and iCloud (`fe67419`).
    - The owner left the open questions of these merges to the
      coordinator on 2026-11-16 (each done entry says which); the Turkish
      name "Sonraya Kaydet" stays (owner, 2026-12-05).
    - The four userscripts that lost features got them back: `GM_openInTab`
      counts as page-safe, a read-only view of page values, and a per-script
      "Run Among the Page's Scripts" switch, off by default (`a6c7ecf`).
    - With the pointer, hold and move drags a link inside something
      draggable and a release opens the link menu; the link menu offers
      Save for Later (`bbb3c0a`). The first Select after a held menu was
      not lost with Siri Remote presses in the simulator; the TV decides
      (device checklist 22f).
    - One missed panel lookup fails one check, not the suite, and the
      phone's skip stays within what the video can reach (`438cdc1`).
    - The milestone check on `603e148` (2026-11-16): lint, the package
      tests, `e2e` and `e2e-secure` passed; 18 of 20 UI classes passed.
      `UpdateCheckTests` failed in Release and is fixed (`01d63e1`);
      `FocusTransitions` lost two tests to a simulator crash (HeadBoard)
      and one to a missing toolbar focus, not yet looked at.
    Installed on the TV overnight: main `01d63e1`.
    The path to public (owner, 2026-11-15: no fixed day, the weekend at
    the earliest, once everything is right): a full check green on main;
    the history rewrite that removes the owner's name and email, home
    path, volume paths and home network addresses (`git filter-repo`,
    its range set by the earliest commit that carries one), run on the
    last day (owner, 2026-11-16). Its script and a dry run are ready,
    kept outside the repository with their notes: on main `6e08bf0`
    (1,526 commits) every check passed (no private string in any blob,
    file name or message; gitleaks and trufflehog found nothing new;
    three lines change at HEAD; the commit count kept; the four signed
    commits and Webby's nine keep their IDs), in about four minutes. The
    leaks start on 2026-11-07, before `b4f43a1`, so it rewrites from
    `bb1c75a`: 1,376 commits get new IDs. Left for that day: the 829
    commit IDs that 226 docs cite would point at old IDs; the run now
    translates them (996 of 996 in the later dry run, which also removes
    Webby's signing IDs from its first commits, owner 2026-11-16). Then the
    GitHub repository made again and made public by the owner, v0.1.0
    cut by hand, and `UPDATE_FEED_URL` set (CONTRIBUTING.md, Releases).
    The phone remote's public HTTPS loader stays off until its two
    transport findings are fixed.
    Queued after that: only allowed websites as a child profile (C36,
    owner: we will do it, later). Our own generated subtitles in Turkish
    (API #4) were measured on 2026-11-16 and wait for Apple: no Turkish
    model in `SpeechTranscriber` on tvOS 27.2
    ([`research/2026-11-16-own-subtitles.md`](research/2026-11-16-own-subtitles.md)). Left out for now (owner: the phone
    remote is good enough): Send to Phone at the video's time and the
    phone keyboard opening by itself (C40). The stage 7 picks on the TV
    wait for the owner, with Design Options kept until then.

An explicit App ID is set with `APP_BUNDLE_ID` in `Config/Local.xcconfig`
([README](../README.md#names)); the Top Shelf child and the App Group follow
it, so Top Shelf now works on a device with an own id
([done entry](roadmap/done/2026-11-12-explicit-app-id.md)). Still waiting
for it: saved passwords from iCloud Keychain on sign-in pages (device
checklist 18: Associated Domains). iCloud sync of the keep data uses the
key-value store, which needs no container
([done entry](roadmap/done/2026-11-12-icloud-kv.md)).

Postponed by the owner (2026-11-07), to come back to after the steps above:

- **Reading.** Reader view and Read Aloud are built (`50ef8b5`,
  [done entry](roadmap/done/2026-11-15-reader-view.md)). So is a text size
  that scales text rather than the whole page
  ([done entry](roadmap/done/2026-11-07-reading.md), measured against Zoom
  in [`research/2026-12-22-text-size.md`](research/2026-12-22-text-size.md)).
  Dark pages are settled:
  WebKit's colour filter, not Dark Reader (owner, 2026-11-16;
  [done entry](roadmap/done/2026-11-16-dark-pages-colour-filter.md)).
- **SponsorBlock.** Skip sponsor segments of YouTube videos, asking the
  SponsorBlock API by a hash prefix of the video id. Done in the native
  player (2026-12-18,
  [done entry](roadmap/done/2026-12-18-sponsorblock.md)) and in YouTube's
  own player, in its page and in embeds (2026-12-22,
  [done entry](roadmap/done/2026-12-22-sponsorblock-in-page.md)); left: the
  Apple TV checks, device checklist items 120 and 122.

Proven JavaScript in the page instead of our own code (owner, 2026-11-15:
"use what the web view can run"; later, in this order):

- **Dark Pages on Dark Reader**: compared and turned down. WebKit's colour
  filter did better on the measured pages and sites, and the owner chose it
  (2026-11-16,
  [`research/2026-11-16-dark-pages-alternatives.md`](research/2026-11-16-dark-pages-alternatives.md),
  [done entry](roadmap/done/2026-11-16-dark-pages-colour-filter.md)).
- **Translating pages on the TV.** Apple's `TranslationSession` is
  unavailable on tvOS 27.2. Firefox's local translator (Bergamot, MPL-2.0)
  runs in WebAssembly, which the web view has (threads and SIMD too,
  measured in
  [`research/2026-11-15-web-platform-support.md`](research/2026-11-15-web-platform-support.md)).
  Research first: Turkish models, model size (about 20 to 40 MB a
  language pair), speed and memory on the Apple TV.
  Plan: [`design/2026-11-21-page-translation-plan.md`](design/2026-11-21-page-translation-plan.md).
- **Videos the native player can't take.** The web view has no
  MediaSource, so dash.js, Shaka Player and hls.js's MSE path cannot run
  in a page. Research: [`research/2026-12-18-videos-the-native-player-cannot-take.md`](research/2026-12-18-videos-the-native-player-cannot-take.md).
  Unencrypted DASH films of one period play since 2026-12-22, written as
  HLS ([done entry](roadmap/done/2026-12-22-dash-films.md)). Parked until
  a site needs them: live DASH, several periods, TTML subtitles, and a
  Media Source stand-in so that dash.js asks for its manifest.
- **A JSON and text viewer**, as Firefox has, so a large JSON answer opens
  folded and readable instead of as raw text: done on 2026-12-18
  ([`roadmap/done/2026-12-18-json-text-viewer.md`](roadmap/done/2026-12-18-json-text-viewer.md),
  [`roadmap/done/2026-12-22-json-viewer-leftovers.md`](roadmap/done/2026-12-22-json-viewer-leftovers.md)).

FilterLists.com as a third catalog waits until people ask for it.

Decided on 2026-11-08, for later (owner):

- **Double press Play/Pause raises the toolbar while media plays.** On
  the Apple TV a press over playing page media never reaches the app (it
  becomes a MediaRemote command for WebKit's player), so the hold cannot
  work there: [`bugs/2026-11-08-held-play-pause-missed.md`](bugs/2026-11-08-held-play-pause-missed.md).
  Catch the commands in the page through `navigator.mediaSession`
  handlers; two within about half a second raise the toolbar (the menu
  this item first named is gone since stage 6d). The simulator shows the
  same routing in most launches (31 of 37 on 2026-11-15), so it can be
  built and tested there before the TV.
- **Open on TV Shortcut distribution.** For now each person builds the
  Shortcut from the recipe the panel shows (no iCloud link configured,
  `OPEN_ON_TV_SHORTCUT_URL` empty, nothing signed or shared). An iCloud
  link or a signed `.shortcut` file stays possible later; check first
  what name the import screen shows. See
  [`design/open-on-tv.md`](design/open-on-tv.md#installing-the-shortcut).

## Before the repository goes public

Owner, 2026-11-08: the repository goes public within weeks. Before that:

- **No obscure third-party site names, in history too.** Done
  2026-11-08. Docs and tests name the film site of the 2026-11-07 research
  only through `.example` hosts ("the film site", "source A", "source B");
  the real names are kept outside this repository. `git filter-repo`
  rewrote the 72 commits after `b4f43a1` (`--refs b4f43a1..main`, text,
  messages and one file name), so the 362 commits before it, Webby's
  signed ones included, keep their IDs; the five citations of rewritten
  commits in the docs were updated. Well-known sites (YouTube, Netflix,
  BBC, …) stay.
- **Public since 2026-12-04, about 13:40**
  (<https://github.com/emindeniz99/appletv-browser>). The history was
  rewritten from main `6d713dc7` (`rewrite-citations.sh`, now with
  `--date-order`, kept outside the repository): every check passed, 2,080
  commits, 8 kept their IDs, 1,272 of 1,272 citations translated, so every
  commit ID before that day changed. The old repository is
  `appletv-browser-old`, private, to be deleted on the owner's word; the
  old history is also kept as a bundle outside the repository. Only `main`
  was pushed. Then: public; secret scanning, push protection, private
  vulnerability reporting and Dependabot alerts on; merge commits only; the
  Actions token read-only, allowed to open pull requests (release-please);
  v0.1.0 released on `0ad0d4d9`; the update feed set (`4b31cc0`). The first
  CI runs on GitHub failed on two differences from the maintainer's Mac (a
  script test asked for simulators; the runner has no `timeout`), fixed in
  `ba17ced` and `8b7e944`; CI is green since. Not done on the day: the
  owner's look at the app on the TV, which runs the same code under its
  old build label.
- **Delete the GitHub repository and create it again** from the rewritten
  history, so GitHub keeps no copy of the old commits. Nothing is lost:
  there are no issues or pull requests (2026-11-08); the repository
  settings are set again.
- **The publishing checks:** gitleaks and
  trufflehog over the whole history, a `/security-review`, a sweep for the
  owner's folder paths and device names, and least-privilege Actions if CI
  is added.
- **Testing flags in Release builds.** The `-WB…` launch flags, agent
  access and `-WBInspectable` included, are compiled into Release so the
  owner's TV can be tested
  ([`testing.md`](testing.md#launch-flags-in-release-builds)). Only a
  launch argument from a Mac with the TV paired as a device sets them.
  They stay for the owner's own builds; a build handed to anyone else
  (TestFlight, the App Store, a shared build) compiles them out first.
- **Before going public, done on 2026-11-16:** the second security engine
  (sast-skills) and its fixes (`116700e`), the review of everything since the
  scan (`603f6ef`), the check against uBlock Origin's picker advisory
  (`e86b3df`), the design review's fixes (`db1f907`), the focus audit's
  fixes (`35d05a1`, `42ef0e4`), the skip buttons removed and the link menu
  shortened (owner, `6a3c08b`), Siri's seek on page media, which had
  stopped working (`4959af8`), devlock made optional with a fresh-clone
  check (`fd3eb5a`), CI on GitHub (`6a59108`), a distribution build
  (`fe41529`), and the README's screenshots (`79329aa`). Left on 2026-12-04:
  the icon is picked and merged (`6de55e8`) and the name stays "Web
  Browser" (owner), so no rename; the review's findings (below), the
  README's icon and text checked once more, and a last full check.
- **The review of 2026-12-03's findings**
  ([`audits/2026-12-03-review-since-1116.md`](audits/2026-12-03-review-since-1116.md)):
  all seven fixed on 2026-12-04 (`c5753d5`, `d8b9f69`, `ceb61b0`; In
  progress has each). The bug their sweep found,
  [`pending-load-reaches-old-page`](bugs/2026-12-04-pending-load-reaches-old-page.md)
  (while a load waited, the old page's new requests got the block lists
  and per-site choices of the site being loaded), is fixed too (`2c3a6a5`):
  each page carries its own blocking choice, set once per navigation.
  Device checklist 82.
  The review ran no test in the simulator and did not cover the Apple TV,
  the extension runtime or most of the focus code; its last section says
  what else.
- **The open privacy bug** (owner, 2026-12-01): every page can tell it
  runs in this browser from the video bridge's names
  ([`video-bridge-names-identify-browser`](bugs/2026-11-21-video-bridge-names-identify-browser.md)).
  Fixed in part (`a926e17`): eight replaced functions still show their
  source, and no way measured hides them without a new trace or a slower
  full screen. Find on Page's part is fixed, and what is left of it is a
  known limit.
- **A README with screenshots** (owner, 2026-11-16). One line on what the
  app is, a picture of it, then each feature with its own picture: the
  start page, the toolbar and sidebar, smart focus and the pointer, Reader
  with Read Aloud, the native player's skip buttons, the phone remote,
  profiles and the PIN, blocking and userscripts, Save for Later; building
  from source, privacy, Webby's credit, the licence. The pictures come
  from a script (`mise run screenshots`) that drives the simulator in
  Light and Dark over the test server's own pages, so no third-party site
  appears and a changed screen is one run away. AVIF at 1280 x 720, the
  smallest file that scores 85 on SSIMULACRA2 (26 images, 473 KB): what
  goes into history stays there. After the design
  review's fixes and the rename, before the history rewrite.
- **The design review of the finished app** (Next 6, 2026-11-16): every
  focus move against tvOS's rule (the nearest item in the pressed
  direction, back to the opener on close), after the owner found Left
  from the toolbar landing in the sidebar's middle
  (`fix/sidebar-entry-focus`); and every screen in Light and Dark against
  Apple's guidelines and its TV, Music and Settings apps. Their must-fix
  findings land before going public.

## After the repository goes public

Done on 2026-12-04, after the flip: the playlist fix (`531c85c`,
[`playlist-file-addresses`](bugs/2026-12-04-playlist-file-addresses.md),
Settings > Advanced > Check Video Streams; device checklist 83), and the
dependency updates, each audited first: AdGuard Scriptlets 2.6.0
([audit](audits/2026-12-04-scriptlets-2.6.0.md)), autoconsent 18.13.0
([audit](audits/2026-12-04-autoconsent-18.13.0.md); its new prehide
selector broke the whole prehide in WebKit, fixed with `:is()`),
`jdx/mise-action` 5.3.0 ([audit](audits/2026-12-04-mise-action-5.3.0.md),
Dependabot's first pull request), Bun 1.4.5, swift-psl 1.1.209 and the
ClearURLs rules. Released as v0.1.1 (`c54c340`) and installed on the TV the
same day.

Done on 2026-12-05: a stream whose playlist is not named `.m3u8` plays
through the loader again
([`playlist-named-as-a-file`](bugs/2026-12-05-playlist-named-as-a-file.md),
v0.2.0, checked on the TV with the film site); Play Without Checking in the
error alert, plain http in an https playlist upgraded to https as browsers
do ([research](research/2026-12-05-mixed-content-in-streams.md)), and the
progressive test's flake explained (v0.3.0); the cookie notice setting
(Off, Reject, Reject or Dismiss); the install prompt for AI coding agents
([`install-with-an-agent.md`](install-with-an-agent.md)); device
checklist 81 and 82 passed on the TV, 83 in part. Each TV draws its own
port, so two TVs with the same name no longer share the phone's page
([`same-name-tvs-share-a-page`](bugs/2026-12-05-same-name-tvs-share-a-page.md),
v0.4.0, a breaking change: every phone scans the TV's code again); device
checklist 84 passed in part on the TV.

Open:

- **uv 0.13.6 to 0.13.13**: done on 2026-12-13 (`f72e4591`); 0.13.10 fixed
  GHSA-vjvj-3m3f-fgmm (low).
- **Also updated on 2026-12-04:** AdGuard Extra 1.1.41
  ([audit](audits/2026-12-04-adguard-extra-1.1.41.md)), mise 2026.11.14 in
  CI, the phone panel on lucide-react 1.82.0, the scripts' types. Held:
  PunycodeSwift stays on 3.0.0, because swift-psl pins it there
  ([audit](audits/2026-12-04-punycodeswift-5.0.0.md)). The TV scripts'
  Python packages followed on 2026-12-05
  ([audit](audits/2026-12-05-tv-script-deps.md)): ten of eleven, with
  srptools held below 2, which breaks pyatv's pairing.
- **A film source stalls after a long seek**, with Check Video Streams on
  and off, so not the loader
  ([`film-source-stalls-after-seek`](bugs/2026-12-05-film-source-stalls-after-seek.md)).
- **Device checklist 83's press steps** (clickpad seeks, scrubbing, the
  subtitle menu, Picture in Picture, Match Content for 83b) and item 80
  (sound after a profile switch) wait for the owner or for pyatv being
  allowed to agents. So do item 84's last two steps: the Open on TV
  Shortcut added again on the owner's iPhone, and a test launch still
  answering on 47801.
- **The old repository** is deleted once the owner grants the CLI the
  `delete_repo` scope.

Proposed by the coordinator on 2026-11-16, for the owner to order:

- **A page's playlist must not make the native player read local files**
  ([`playlist-file-addresses`](bugs/2026-12-04-playlist-file-addresses.md),
  fixed in `230115dd`, checked in the simulator).
  Found on 2026-12-04 from another TV browser's fix: AVFoundation read
  `file:` variant and subtitle playlists, keys and `#EXT-X-MAP` listed in
  a page's playlist. The browser now loads every address the player asks
  for and rewrites every playlist, behind Settings > Advanced > Check
  Video Streams, on by default. Left: device checklist 83 on the TV
  before the default stays on.

- **CI on GitHub.** Built (`6a59108`): it runs on its own once the
  repository is public. A workflow on a macOS runner for `mise run lint`, the
  package tests and a Debug simulator build on every pull request, with
  the Actions rules the release workflow already follows (nothing granted
  at the top, actions pinned by SHA, `zizmor` clean,
  `persist-credentials: false`). macOS minutes are free for a public
  repository. Today only release-please runs there, so a contributor's
  change is checked by nothing until the merge gate on this Mac.
- **A build for other people.** Built (`fe41529`, `mise run
  build:distribution`). A configuration that compiles out the
  `-WB…` test flags and agent access (above, Testing flags in Release
  builds), with a lint that fails if one reaches it, before any build is
  handed to someone else.
- **The merge gate keeps a failing run's e2e log** under its own name: on
  2026-11-16 a rerun overwrote the only log of the agent-access flake
  ([`bugs/2026-11-16-e2e-quick-agent-access-no-answer.md`](bugs/2026-11-16-e2e-quick-agent-access-no-answer.md)).
- **Siri and the new name.** If the app is renamed, try "open <name>" on
  the TV (device checklist 34); Siri matches the display name.
- **Candidates worth a decision:** passkeys (C54, a spike first),
  fingerprinting protection (C57) and bookmarks hidden behind the PIN
  (C56); the owner keeps all three waiting (2026-12-05).

## Later

### After the 2026-12-05 batch (owner)

- **A first-time user's walkthrough:** done twice, on 2026-12-16
  ([note](research/2026-12-16-first-time-walkthrough.md)) and 2026-12-17
  ([note](research/2026-12-17-new-user-walkthrough.md)); its findings became
  C58 to C62, all built since.

### Parked by the owner (2026-11-22)

- **The name and the icon: decided on 2026-12-04.** The icon is Closest
  glass, the compass (`6de55e8`); the tile stays "Web Browser" and the
  repository `appletv-browser`. Only a neutral name for the loader's
  address is left, for when it is hosted. The history: five names and three icons in
  [`design/2026-11-21-name-and-icon.md`](design/2026-11-21-name-and-icon.md);
  the agent's pick is Tenfoot with the sofa icon, the runner-up Divan. The
  owner liked them and will choose later. The rename, the README text, the
  loader's hosting and the last full check before going public wait for it.
  On 2026-12-01 the owner asked for cleverer names and for a compass, and
  said an icon near Safari's is fine since the app is not going to the App
  Store. [Round 2](design/2026-12-01-name-and-icon-round2.md) checked 29
  names in twelve languages (its order: Sofanaut, Canapé, Kerte, Tenfoot,
  Divan) and drew eight icons;
  [round 3](design/2026-12-01-name-and-icon-round3.md) finished three
  compass dials: Brass rose (the agent's pick), Moonrise (the compass
  behind the sofa) and Ocean (a blue dial, near Safari's). The coordinator
  told the owner that Apple's trade dress applies to a public repository
  too. On 2026-12-02 the owner said the Safari look is welcome and that
  they liked Ocean. [Round 4](design/2026-12-02-name-and-icon-round4.md)
  (`656cdcd`, `9147523`) changed Ocean one part at a time and finished five
  icons, from closest to Safari to most its own: Closest, Closest glass,
  Cousin quiet (the agent's pick: a navy tile, the needle north-west, four
  small dots on the ring for the remote), Cousin and Own. It is the first
  round seen on a real tvOS home screen, in the simulator: a tile is drawn
  at 62% of its asset, and Ocean's near-black tile vanishes on Dark. The
  note says how to keep a closer icon for the owner's own build outside
  the repository; that is not built. DESIGN.md's "What we do not copy"
  still lists Safari's compass, and changes with the pick. On 2026-12-03
  the owner asked for a word in Safari's style, close to a compass or like
  safari, turned Kerte down, leaned to Closest glass, and kept coming back
  to plain "Browser" for the tile, which leaves the new name for the
  project: the repository, the README and the loader's address.
  [Round 5](design/2026-12-03-name-round5.md) weighed 315 words and
  checked 58 in the twelve storefronts, on GitHub and in the dictionaries
  (its order: Meander, Couchette, Maestro, Tafiya, Periplo). It found Paseo,
  Caravel and Portolan taken, and that the icon's needle points at the wind
  called Maestro, in Turkish Karayel, which is also a military drone.
  Near-spellings of Safari (Safar, Sefer and the like) are listed there and
  not ranked.
  [Round 6](design/2026-12-03-name-round6-familiar-words.md) took only
  words every one of the twelve languages already knows (its order:
  Caravan, Gondola, Panorama, Surf, Gulliver), found an open-source Sofa
  browser for Android TV, which weighs on Sofa and Sofanaut, and
  recommended translating a "Browser" tile with Apple's own word in each
  language. On 2026-12-04 the owner picked Closest glass (merged,
  `6de55e8`) and asked about keeping today's names. The coordinator's
  advice: keep "Web Browser" under the tile, untranslated, and
  `appletv-browser` for the repository, with a neutral name for the
  loader's address when it is hosted; then going public does not wait for
  a name. The owner agreed the same day: the tile stays "Web Browser",
  untranslated, and the repository stays `appletv-browser`. The names of
  rounds 1 to 6 stay on file. Left: a neutral name for the loader's address
  when it is hosted.
- **The picker-hole check.** Two possible holes in uBlock Origin Lite's and
  Adblock Plus's pickers, found by reading only on 2026-11-16; the local
  check was ended by the model's safety filter on 2026-11-21. What is
  known, the versions read, both projects' release notes since (no fix
  named on 2026-11-22), their report channels and how to resume (the
  account in Anthropic's Cyber Verification Program first, drafts only,
  the owner posts):
  [`research/2026-11-22-picker-holes-parked.md`](research/2026-11-22-picker-holes-parked.md).

### Parked by the owner (2026-12-05)

- **The public loader (Shared).** Stays off: no build names a public
  loader. When it comes back, the panel runs in a sandboxed frame so the
  loader no longer pins it, the first published loader can retire itself,
  and it is hosted on Cloudflare Workers, one folder per release:
  [`design/2026-12-05-public-loader-and-the-pin.md`](design/2026-12-05-public-loader-and-the-pin.md).
  Two same-named TVs sharing one page is fixed for Home (each TV draws its
  own port); Shared's form of it, records matched by host alone, must be
  fixed before Shared is turned on
  ([`bugs/2026-12-05-same-name-tvs-share-a-page.md`](bugs/2026-12-05-same-name-tvs-share-a-page.md)).

### Candidates from the comparison (2026-11-08)

Not chosen yet; the owner picks. One file per candidate in
[`roadmap/candidates/`](roadmap/candidates/), named after its row of the
candidates table in
[`research/2026-11-08-comparison.md`](research/2026-11-08-comparison.md#candidates)
(`c01-…` for C1), which gives where it came from, effort, risk and licence.
`mise run roadmap -- candidates` lists them. The ranking of 2026-12-17
([`research/2026-12-17-candidate-ranking.md`](research/2026-12-17-candidate-ranking.md#top-10))
put ten first: C14, C23, C22, C20, C3, C24, C7, C35, C26 and C36, all done
in 0.8.0 (2026-12-18). It also lists the candidates that are done or
overtaken, and the rest in ranked order.

### From the blocker comparison (2026-11-21)

Each its own decision, none chosen; sizes measured on our 2026-11-09 lists
([`research/2026-11-21-ready-made-blockers.md`](research/2026-11-21-ready-made-blockers.md#what-to-take)):

- **uBlock Origin's scriptlets** (GPL-3.0) for the 697 calls AdGuard's
  library has no alias for, as `wbe` and uBlock Origin Lite run them. Each
  needs reading; `ScriptletTrust` covers them already.
- **`$redirect=` read as a block, `$removeparam` and `! Diff-Path:`** were
  measured on 2026-12-22
  ([`2026-12-22-removeparam-and-redirect.md`](research/2026-12-22-removeparam-and-redirect.md)):
  `$removeparam` is built for page loads
  ([done](roadmap/done/2026-12-22-removeparam-rules.md)); the other two are
  not worth building. Runner-up for `$redirect=`, if the owner wants it: the
  50 rules for empty scripts and frames that name no site.

### Moved here by the owner

Moved here by the owner on 2026-11-15, to discuss again later. None of
these is decided, and any of them may never be built. The search screen
is the system's (`UISearchController`): tvOS draws the field, the keyboard
and dictation at the top, and the app fills the results below
(`AddressSearchView.swift`).

- **Start page: a "From your iPhone" shelf.** The pages sent to the TV
  from the phone (Send to TV, Open on TV). Medium.
- **Start page: Edit.** Order the shelves, as Safari's start page does;
  hiding them is done. Medium.
- **Start page: a background picture**, as Safari has. Low value: it
  fights the contrast that stage 7 balanced. Medium.

The dictation hint, "Type on your iPhone", the first-launch sites and
recent searches moved to In progress on 2026-12-05, by the owner's choice.

Not possible on tvOS: iCloud Tabs, Shared with You and Siri Suggestions
have no API for apps. New Tab stays the start page rather than opening the
search screen straight away, as iPhone Safari does (owner, 2026-12-05).

Moved here by the owner on 2026-11-12, from the design pass:

- **Privacy Report on the start page.** A shelf with the trackers blocked
  in the last seven days, as Safari's start page has. It needs a new
  counter that keeps daily totals only: no site names, nothing from a
  private tab, cleared with history. Left out of the design pass's start
  page ([`DESIGN.md`](../DESIGN.md#the-start-page)).

Moved here by the owner on 2026-11-08, after the phone remote in React:

- **Now Playing in Control Center.** Open bug with everything measured so
  far in [`2026-11-08-control-center-no-audio.md`](bugs/2026-11-08-control-center-no-audio.md);
  the next test is a bare tvOS app with only an `AVPlayerViewController`
  on the same TV, to learn whether any app of ours gets a card.
- **"Open on TV" Shortcut.** A shared Shortcut that sends the page open on
  the iPhone to the TV's browser: it opens the phone remote's page with the
  link and a key in the fragment, and the paired page sends it to the TV
  over its session. Design and the owner's decisions:
  [`design/open-on-tv.md`](design/open-on-tv.md). Built: the TV's part
  (`open` with `share`, its notices, Ask Before Opening Shared Links) and
  the phone's (the loader's key and time checks, the waiting link, the
  banner, This phone > Add Open on TV Shortcut). Left: the owner makes the
  Shortcut, puts its iCloud link in `OPEN_ON_TV_SHORTCUT_URL`, and checks
  it on the iPhone.
- **Userscripts on the TV.** Run the 30 popular userscripts of the
  compatibility list ([`userscript-compat.md`](userscript-compat.md)) on
  the Apple TV, not only in the simulator.

iCloud sync of the keep data (settings, bookmarks and favourites, website
settings, block lists, add-on records) through the iCloud key-value store:
built on 2026-11-12 ([done entry](roadmap/done/2026-11-12-icloud-kv.md),
[`storage.md`](storage.md#icloud)). Everything the app keeps in iCloud goes
under one top-level name of its own, the key prefix `webbrowser.`, so
another app given the same App ID later does not clash with it (owner,
2026-11-12). History, tabs, positions and add-on code and data stay on the
TV (owner, same day). Left: the check on two TVs and a reinstall (device
checklist 64). Deleting a profile everywhere is built on the branch of
6b, not merged yet: a profile deleted on one Apple TV goes from every
Apple TV that syncs, and the confirmation says so (owner, 2026-11-13).
The Apple TV where it was deleted keeps the profile's data for 30 days
under Recently Deleted, in Settings with the profiles, and can restore
it; a restored profile syncs again (owner, 2026-11-14). Profiles with a
PIN never sync. Not yet tried on two real TVs.

**Report the two scriptlet escape bugs to AdGuard's SafariConverterLib**
(owner, 2026-11-08). Both are fixed only in our vendored copy
([`2026-11-08-scriptlet-backslash.md`](bugs/2026-11-08-scriptlet-backslash.md),
[`Vendor/SafariConverterLib/README.md`](../Vendor/SafariConverterLib/README.md)):
`ScriptletParser` turns `\\` into `\`, and the uBO `+js()` rewrite copies
arguments without uBO's comma and backslash rules. The report needs a
rule from a public list as the example (not the site's). Once upstream
fixes them, drop our patch and update the vendored copy.
Drafted 2026-11-08 against 4.3.1 and rewritten 2027-01-02 against 4.3.4
and `master` (`83db39f`), not posted: upstream's 4.3.4 fixed the dropped
rules, and the other two faults are still there (5 AdGuard-syntax rules
and 137 uBO rules of today's lists get other arguments than AGTree and
uBO give). The text to post is in
[`research/2026-11-08-adguard-scriptlet-issue-draft.md`](research/2026-11-08-adguard-scriptlet-issue-draft.md),
the check behind it in
[`research/2027-01-02-upstream-reports.md`](research/2027-01-02-upstream-reports.md).
No patch goes with it: the November one was for 4.3.1 and is deleted. The
owner opens the issue (their decision); recheck `master` again if that is
weeks later.

**Phone remote without trusting the home network** (owner, 2026-11-08;
the risk is in [`remote.md`](remote.md), "Accepted for a home LAN"). The
panel arrives over plain HTTP, so an attacker on the same LAN at pairing
time could serve a changed panel and read the pairing secret. What would
close it, and what was ruled out:

- **Proven 2026-11-08: the panel on a public HTTPS page, talking to the TV
  over WebTransport with the TV's certificate hash in the QR**
  ([`research/2026-11-08-webtransport-remote.md`](research/2026-11-08-webtransport-remote.md)).
  The owner's iPhone (Safari 27.2) opened a session to a LAN address in
  72 ms with no warning; a wrong hash fails the handshake. No app, no
  installed certificate. Built on the TV the same day
  ([`roadmap/done/2026-11-08-phone-remote-webtransport.md`](roadmap/done/2026-11-08-phone-remote-webtransport.md)); hosting the loader and the React
  panel remain.
- **A native iPhone remote**: the code is installed from Xcode,
  the key comes through the QR, which the network cannot touch. Installs on
  the owner's own phones only; others would need TestFlight or the App Store.
- **A certificate authority from the TV, installed on the phone once**:
  real HTTPS for the panel, but the first install needs a manual
  fingerprint check against the TV's screen, and a trusted CA must be
  limited to the TV's name (a leaked key could otherwise impersonate any
  site on that phone).
- **The panel on a public HTTPS page** talking to the TV over WebRTC, with
  the TV's key in the QR: secure without a signalling server, but needs the
  internet and a WebRTC stack on tvOS. Against the local-only design.
- Ruled out: **number matching** (the QR already proves the phone sees the
  TV, and a swapped panel would show the right number), **the TV checking
  the phone's code** (a swapped panel can lie), **a certificate by QR** (iOS
  installs profiles only by download, AirDrop or device management), and
  **the panel as a `data:` URL in the QR**. Measured 2026-11-08: the iPhone
  camera calls a `data:text/html` QR "unusable" and offers nothing; a page
  opened over plain HTTP has no `crypto.subtle`, so it cannot check a hash
  with the browser's own SHA-256.

**tvOS 26 to 27.2 APIs, ranked for this app** (2026-11-14):
[`research/2026-11-14-tvos-26-27-apis.md`](research/2026-11-14-tvos-26-27-apis.md).
The ones that touch what already ships are 6h under Next. The rest come
after stage 7 and after step 14's everyday items (owner, 2026-11-14:
first make it usable; 2026-11-15: AVMetrics, only diagnostics, moves to
the end), in this order: the PDFKit probe (#10), the super-resolution
probe on the TV (#8), Vision text recognition for smart focus (#3), our
own Turkish subtitles (#4), the subtitle style row (#5) if tvOS 27's
player menu does not already offer one, and AVMetrics in the diagnostics
log (#6).

**Other ways to unlock a profile, and a clickpad tap** (owner's questions,
2026-11-15):
[`research/2026-11-15-pin-entry-and-clickpad-touch.md`](research/2026-11-15-pin-entry-and-clickpad-touch.md).
Its ranked list for the PIN: keep a recent unlock across a relaunch (S),
one PIN typed on the phone unlocks the TV too (S; the code suggests the TV
asks again, not yet seen), a paired phone approves the unlock (M), a
direction pattern instead of digits (M; today's pad shows which keys are
pressed to anyone watching), Face ID through WebAuthn on the hosted HTTPS
panel (L), a native tvOS passkey (spike first). The owner chose the
direction pattern; it and the first two are step 14 under Next. A tap on
the clickpad: built as Tap to Click, off by default, for the pointer and
smart focus (step 14).

## Ongoing

- Watch wBlock's own Rust engine, `wbe`. It shipped in wBlock 4.0.0 on
  2026-12-05 ([`research/2026-12-08-tracked-sources.md`](research/2026-12-08-tracked-sources.md)).
  4.0.1 followed on 2026-12-11, and on 2026-12-13 its main branch was
  still fixing how the engine turns exceptions into Safari rules
  ([`research/2026-12-13-tracked-sources.md`](research/2026-12-13-tracked-sources.md#wblock-and-wbe)).
  Once it has settled for a few months, not before March 2027, judge it
  against SafariConverterLib on the comparison's criteria, with its output
  on our lists measured
  ([`research/2026-11-21-ready-made-blockers.md`](research/2026-11-21-ready-made-blockers.md#recommendation-keep-ours)).
  Rust now builds for the TV (`aarch64-apple-tvos`, Tier 2).
- Review new Webby commits line by line before taking anything from them.
  Nebula's own repository has been gone since some time after 2026-12-04;
  the commit we cite, `0185dba`, lives on in
  `jacknjill1689/appletv-nebula-browser`, now the root of its forks. Review
  that copy's commits the same way.
- Run [`test-pages.md`](test-pages.md) after engine and input changes.
- CI runs on GitHub's `xcode-27` runner (`.github/workflows/ci.yml`); the
  merge gate on the owner's Mac stays the way into main.
- The full check runs every UI test class but `Monkey` and `RemotePresses`,
  each on a fresh install (decided after the check of 2026-11-15, where
  `StorageSurvivalTests`, left out until then, failed in a path the other
  classes never took). From that day's logs the ten classes take about 58
  minutes of test time; the seven added ones about 21 of them
  ([`testing.md`](testing.md#the-milestone-check)).
