# Roadmap

WB (Web Browser) is Webby with a new engine, interface and privacy model.
[`TARGET.md`](TARGET.md) describes the end state; this file gives the order.
All seven steps are done in the tvOS 27.2 simulator. What only the Apple TV
can prove is listed, in order, in [`device-checklist.md`](device-checklist.md);
the TV was off for every step.

## Done

- Webby imported with history; signing moved to `Config/` (wildcard profile,
  bundle id `local.appletvbrowser`, no personal IDs).
- UIScene lifecycle, so it launches on tvOS 26+ SDK builds.
- Renamed to Web Browser, with the name only in `Config/App.xcconfig`; new
  globe-and-pointer icon from `scripts/icon/render.swift`.
- Step 1, toolchain: tvOS 26 floor, Swift 6 mode with MainActor defaults
  (`5a6bbaa`), English String Catalog with `scripts/strings-sync.sh`
  (`a06d94a`), swift-format config and one formatting pass (`afe5318`),
  Xcode 27.2 pinned in `.xcode-version` (`711ed51`), committed Xcode project
  with synchronized folders instead of XcodeGen (`1df90f9`), Top Shelf
  extension building again under MainActor defaults (`f31391d`), local
  package `Packages/BrowserCore` for URL and search logic (`1cf193c`) and its
  first Swift Testing tests (`6556081`). The tests pass on macOS and in the
  tvOS 27.2 simulator; a signed Release device build passes.
- Step 2, engine (details in [`engine.md`](engine.md)): WKWebView loaded at
  run time through typed `@objc` protocols, proven in the simulator first
  (`d4b42d4`); page scripts made async, with coalesced hover queries
  (`95141ce`); tabs on `BrowserWebView` with KVO progress, async snapshots and
  `customUserAgent` per view (`ff23977`); bootstrap as a document-start
  `WKUserScript` with a script message handler instead of the `appbridge://`
  iframe (`c18c4c5`); Private Browsing on one shared non-persistent data store
  that fails closed, and data clearing through `WKWebsiteDataStore`
  (`dbe52c1`); ad blocking with a compiled content rule list (`e785530`);
  WebKit's broken video full screen blocked (`324867f`); UIWebView and the
  bridging header deleted (`f575647`).
- Step 3, privacy (details in [`privacy.md`](privacy.md)): search
  suggestions off by default, sent only to the chosen engine from an
  ephemeral session and never from a private tab (`95a1be2`); site icons from
  the site itself with a small cache in Caches, none for private tabs
  (`848c124`); private tabs per tab instead of the global setting, with a
  Private pill and tint, no history, no saved session, and the store dropped
  with the last private tab (`08ea8fa`); sign-in prompt that shows the page's
  host and binds its fields to the page's origin for AutoFill (`73caa20`);
  https for hosts that only start with "localhost" (`fd6f363`); Clear
  Cookies & Website Data covering the icon cache, the app's sessions and
  Webby's leftovers (`4a2877c`). Google stays the default engine.
- Step 4, video and input (details in [`engine.md`](engine.md#video)):
  page videos play in AVPlayerViewController from the page's full-screen
  button, Play Video, or a held Play/Pause, start at the page's time and
  hand the time back, with the page's Referer and cookies only on its own
  site (`024e93e`); WebVTT subtitles over the native player with a track
  menu in the transport bar (`49b3a5b`); Send Enter in the menu, and sign-in
  detection for fields that are `position: fixed` (`01eeb28`); a clearer
  toast for videos without a source (`57a7751`). Remote input stays on
  UIKit presses, touches and gesture recognizers, with no `sendEvent:`
  swizzling. Media Source is absent on this WebKit even with Nebula's
  private preferences, so YouTube plays only from its mobile site at 360p.
- Step 5, interface: models on Observation instead of Combine, with
  `Observations` driving the UIKit root (`0c6ab35`); content panels on a
  solid background and system Liquid Glass only on controls and chrome,
  checked with Reduce Transparency and Increase Contrast (`d7c52d7`); from
  Nebula, a favorites grid, six accent themes and the Yahoo and Startpage
  engines (`5d9b0b4`); YouTube gets the iPhone agent while the setting is
  Desktop or Apple TV (`ed8e066`); a tab that leaves the screen pauses its
  media, Find on Page reaches `position: fixed` text, and subtitles move
  above the transport bar (`00a0eb5`); VoiceOver labels for icon-only
  controls, the browsing surface and the status capsule, with toasts
  announced (`fb4a565`).
- Step 6, storage (details in [`storage.md`](storage.md)): measured where
  WebKit keeps cookies and site data in the simulator; history and saved
  tabs kept to a share of the `UserDefaults` budget (`16f8343`); the iCloud
  bookmark sync, which could not run without an App ID, removed
  (`960adbc`).
- Step 7, finishing:
  - Logins backed up to the Keychain and restored at launch before the
    first page loads, deleted with website data (`ebd7c51`). The owner
    chose this over step 6's measurement, since only the Keychain and
    `UserDefaults` are promised to stay.
  - The tab session saved two seconds after any page change, so a kill no
    longer loses the open page; bookmarks and per-site zoom capped inside
    the defaults budget (`a2e5e7a`).
  - Send Enter and the prompts' Go and Sign In follow HTML implicit
    submission instead of submitting any form (`cf3b762`).
  - Play Video and a held Play/Pause reach videos in same-origin frames;
    a `blob:` video fills the screen inside the page, after Nebula's CSS
    full-screen fallback (`0810776`). A video in a background tab was
    confirmed paused.
  - Settings choices push lists built in the app, since SwiftUI's own
    picker list arrives empty on tvOS 27.2 ("Empty list" in the
    accessibility tree, even in a minimal stack); the accent list shows
    its colours; the sign-in prompt is solid like the other panels; Scroll
    Speed shows its value (`19207bb`).
  - The last seven swift-format findings cleared (`f6a80f4`).
  - A fixed list of test pages and a server for the local ones
    ([`test-pages.md`](test-pages.md), `d240d97`).
  - An on-device diagnostics log in Caches, capped at 256 KB, read with
    `devicectl`, with its size and Clear Log in Settings > About
    (`5d71068`).
  - Every UI string in the String Catalog, with Turkish for all of them
    (`9d9e099`).
  - The device checklist ([`device-checklist.md`](device-checklist.md),
    `d1a0ad0`).

  Not a bug in the app: after a deep link replaced the start page, remote
  presses had seemed lost in the simulator. With logging, the presses
  reached the app's window as UIKit events but no responder; rebooting the
  simulator ended it, and a start page replaced by a deep link then took
  every press. The simulator's keyboard input had wedged, not the browser.

- Review fixes (2026-11-07), after a code review of the finished app:
  - Sign-in and text prompts name their site from the page's own
    `location.origin`, not from a pending load's URL, and the fill writes
    nothing once the page has left that origin; the click and fill scripts
    run in WebKit's client world (`5dc62a3`).
  - Pop-ups need a click the browser sent within 2 s, one per click, and
    a page or an outside link never closes a tab to make room (`d87fd5a`).
  - A navigation with no target frame is a new window, not the tab's main
    frame (`142e515`).
  - `alert`, `confirm` and `prompt` show as native alerts titled with the
    calling frame's host, never from a background tab (`6e912ad`).
  - A crashing page reloads once, then stops until the user reloads it;
    background tabs are suspended instead (`1092337`).
  - The four-engine limit no longer leaks a tab that was loading
    (`5fe65b7`); the session saves at least every 10 s (`974ba34`).
  - The launch cookie restore waits 3 s at most for real (`e4b6d3c`), no
    backup runs before it finishes (`1b767eb`), it runs only when WebKit's
    store looks purged (`a0b92d4`), and a failed Keychain delete is noticed
    (`7303e33`).
  - Bookmarks are never trimmed (`4c7e1cc`); Clear History also clears
    per-site zoom and Recently Closed (`add09d5`); a private page is
    covered before the app-switcher snapshot (`558ac99`); the native
    player's Referer is the origin alone for another origin (`610147e`);
    a field id with a quote no longer breaks its label lookup (`a17c94c`).
- No tab limit (owner, 2026-11-07): New Tab, a page's window and an
  outside link always open a tab, and none closes by itself. The saved
  session keeps the newest 500 tabs, like Safari on iPhone, in a 112 KB
  share (bookmarks went from 128 to 112 KB to make room); past that it keeps
  the selected tab and the most recently opened ones. A memory
  warning drops background tabs' thumbnails (`99acee3`).

- Storage split by what may be lost (owner, 2026-11-07): history (no
  count limit) and every saved tab moved to a SwiftData store in
  `Caches/Store`; `UserDefaults` keeps settings, up to 1,500 bookmarks,
  per-site zoom and 21 fallback tabs inside 400 KB, and logs tvOS's 512 KB
  warning. The old history and session keys are deleted, not moved (the
  app is unreleased). A reinstall deletes the Keychain cookie copy before
  the launch restore (`install.marker`).

- Player, menu and engine batch (2026-11-07), each checked on the Apple
  TV (tvOS 27.2) unless noted:
  - A title a page sets after its load reaches its history entry, for
    normal tabs only (`343056d`). TV: `/late-title` left the entry titled
    "Late Title Arrived" in the store.
  - The native player resumes a video where it stopped last time, with a
    Start Over contextual action, since AVKit has no Resume / Start Over
    prompt; positions sit in the store in Caches, newest 500, dropped past
    95%, never for private tabs, cleared with history (`272ba8e`). TV:
    closed at 22.7 s, reopened from the start, it played on from 22.7 s;
    watched to the end, the entry was gone.
  - Page subtitles follow the system caption style (MediaAccessibility),
    32 to 96 pt, with a drop shadow when nothing is behind the text
    (`cff1b9a`, `7d40c84`). TV: white text on the system's dark band,
    lifted above the transport bar.
  - AVKit's own speed menu offers 0.5x to 2x; the player starts at the
    page's rate and hands back only a speed the user changed (`1a95afb`).
    Simulator: the transport bar's Playback Speed menu lists the five
    rates. TV: 1.5x chosen came back as `playbackRate` 1.5, and the next
    playback ran at 1.5x.
  - Every WebKit selector the protocols declare is checked at engine load;
    a missing required one shows "Web Engine Unavailable", an optional one
    turns off its feature, each logged (`ca83396`). TV: no failure lines,
    so every class answers every selector on tvOS 27.2. The failure paths
    ran only in unit tests.
  - Top and Bottom in the menu's second row (`abba6c5`). TV: `/heavy`
    went to row 4999 and back to its heading.
  - Show QR Code, private tabs included (`a418832`, `9294648`). TV: a
    screenshot of the panel decodes to the page's address.

- Pointer and subtitle batch (2026-11-07), after the owner found the
  touch surface overshoots and that TV Bro's D-pad mouse on Android TV is
  easier. Details in [`engine.md`](engine.md#remote-input). Checked on the
  Apple TV (tvOS 27.2, 1080p output) with pyatv, screenshots and the test
  server's log:
  - The arrow buttons move the pointer: 18 points per tap, a glide held
    past 0.25 s, up to 1,500 points per second; Arrow Buttons > Scroll Page
    keeps the old jumps, which Scroll mode and Page Up / Page Down still do
    (`8c7b064`, `42bb24d`). TV: 5 taps moved 90 points, 10 taps 180; a
    1 s hold moved 640 to 780 points (the curve gives 680), so a 1920-point
    screen takes about 1.9 s held, or about 107 taps. A held arrow at the
    bottom edge scrolled the page.
  - The touch surface has a precision zone, a softer boost and a dead zone
    at touch-down (`bbf0543`). TV: a pyatv swipe of 100 units in 1 s moved
    118 points (the old curve gives about 360); 250 units in 0.3 s about
    1,000.
  - Hover, clicks, Snap to Links and drags reach open shadow roots and
    same-origin frames, through the page zoom (`f9c58ac`, `051160f`). TV:
    `/frames` at the owner's 200% zoom logged `frame=click`,
    `shadow=click` and `frame=input&v=framed` from the browser's prompt.
  - Snap to Links (`c689e6f`, `b2d7251`). TV: a pointer resting 20 points
    from a link or the frame's button eased onto it and showed the hover
    ring; a row of taps is no longer pulled back onto the field it leaves.
  - Hover refresh (`e249ba4`). TV: on `/late-button` the resting pointer
    showed the hover ring once the button appeared under it.
  - The full mouse click sequence and double clicks (`96b7ccd`). TV:
    `/dblclick` logged `click=1`, then for two pyatv clicks `click=1`,
    `click=2`, `dblclick=2`; two Selects 0.6 s apart logged two single
    clicks; the link set on mousemove logged `href=set-on-mousemove`.
    `/forms` A filled through the prompt submitted `form=A&q=abc`;
    `/popups` opened one tab for a click on the 40-window button; the
    `/dialogs?kind=confirm` alert came up and returned `true`.
  - The pointer holds still from Select's press until the click is sent
    (`5a5ae61`). Not checked on the TV: pyatv cannot slide a thumb while it
    presses. Clicks after it still landed and the pointer moved freely.
  - Drag mode (`6d455c2`, `2b3b4d8`). TV: `/drag` logged `box-down`, 22
    moves and `box-up&dx=180&dy=90` for 10 right and 5 down taps; the
    slider went 0 to 17 in `range-input` steps with `range-change` on the
    drop; the canvas drew a red stroke (`canvas&points=14`). With Switch
    Modes With > Double Click, two quick clicks went to Scroll, two more
    to Drag with the toast, one click back to Cursor, and the page logged
    no click or dblclick for them; the setting was put back to Click &
    Hold.
  - Subtitles lift after a jump in time (`6201725`). TV and simulator:
    playing the finished `/video` again (Play/Pause and Select) showed the
    full transport bar, and the line was above it; the short bar seen
    earlier in the simulator did not come back, so the jump's own lift was
    not seen on screen.
  - Closed Captions and SDH starts page subtitles (`8fe5e1c`). Not checked
    on the TV: the system setting was left as the owner has it. `/video`,
    whose track is `default`, still started with it on.
  - The pyatv helper types into the TV's text field (`8db5e82`).
  - Not found: twice early in the session the pointer travelled further
    than the taps sent (once to the top edge). A later run that logged
    every arrow press's begin and end showed normal pairs, and it did not
    happen again. The note in `6d455c2` that a held arrow's late release
    caused it was not confirmed by that log.
- Next step 1, ad blocking, all but the on-device converter (2026-11-07;
  details in [`engine.md`](engine.md#content-blocking)):
  - Block lists built from their sources at build time (`024fc2c`):
    uBlock filters with its includes, quick fixes, unbreak, privacy and
    badware, EasyList, EasyPrivacy, Peter Lowe and AdGuard Turkish, in
    three groups of 75,897, 62,291 and 6,164 rules. Webby's 174 domains
    went.
  - Compiled once by content digest, several lists per web view, a
    deduplicated counter and Settings > Ad Blocking with the uBlock and
    AdGuard catalogs (`29894cd`, `60d0aeb`). TV: first launch compiled the
    groups in 7.1, 3.7 and 0.8 s; the next launch found them in the store;
    `/trackers` counted 2, BBC 23, YouTube 11 and still played; the catalogs
    refreshed with `-WBBlocklistExpiry 1`.
  - Blocking on This Site (`8395d09`). TV: `/trackers` loaded both scripts
    with it off and blocked both with it on again.
  - localStorage and IndexedDB survive a relaunch on the TV (`5abe905`):
    WebKit's default store kept them in memory only; the app's store keeps
    them in `Caches/WebKit/WebsiteData`, since `Library` does not work.
- Next step 2, video (2026-11-07; details in [`engine.md`](engine.md#video),
  each checked on the TV with the test page named):
  - The resume key takes the page address and the source's site and path,
    so signed tokens and rotating CDN hosts still match (`ff54f18`), and
    the position is saved every 10 s while playing (`29751d9`). TV:
    `/video?signed=1`, killed after 16 s, resumed at 10 s.
  - Stream capture (`c0588ff`): fetch and XHR loads (resource timing) and
    `<video>` sources, from a script in the client world with a handler
    only that world has, as the player's source for a `blob:` video or a
    video in another origin's frame. TV: `/stream` played the HLS master
    with the page as Referer; `/stream?frame=1` played the frame's
    playlist with neither Referer nor cookie.
  - `requestFullscreen` and its webkit names open the native player
    (`2d9dee8`). TV: `/fullscreen`, a button and two double clicks.
  - Among several videos: playing first, then nearest the pointer, no
    small or muted looping ones (`46fbe4e`). TV: `/multi-video`.
  - A play overlay is clicked, and `preload=none` videos primed, for a
    source (`dc7aa22`). TV: `/lazy-video`, both kinds.
  - A site's own captions button marked on starts the first track
    (`bdd23f6`). TV: `/site-captions`, on and off.
  - "Can't Play This Video" with the reason and host when AVPlayer fails
    (`074126b`). TV: `/broken-video`.
  - Without `pauseAllMediaPlayback`, YouTube and Vimeo embeds get their own
    pause command (`22f4747`). TV: `/embeds` with `-WBScriptMediaPause`.
  - Codec probe (`2d926e6`): H.264, HEVC (`hvc1`), AAC, Opus in Ogg and
    FLAC in MP4 play; AV1 and VP9 do not; no Media Source in any form.
  - Not built: reading `hlsManifestUrl` from YouTube's player response for
    live streams. On the TV, the mobile site's live `<video>` already has
    an http(s) source that the native player plays (Al Jazeera English
    live, sharp at 1080p output, with no capture fallback in the log), so
    it would add nothing. The source address itself was not logged.
- Next step 1, ad blocking stage 2 (2026-11-07; details in
  [`engine.md`](engine.md#content-blocking), audit in
  [`audits/2026-11-07-safariconverterlib.md`](audits/2026-11-07-safariconverterlib.md)):
  - SafariConverterLib v4.3.1 audited (`28356fa`), linked (`6352ad8`), then
    vendored without its build plugin, which Xcode refused to run untrusted
    (`458d2ff`), with `scripts/vendor/update-safariconverter.sh` to move it
    (`8214bcf`). The builder and the app run the same converter.
  - Lists convert on the TV (`af67cd8`). TV, forced: ads 4.0 s (at most
    100 MB), privacy 1.7 s, badware 0.4 s; the old lists stayed attached
    until the new ones compiled. Turning a list off converted and
    swapped its group, with progress in Settings.
  - Sites by the Public Suffix List (`77632dc`): `a.github.io` and
    `b.github.io` are two sites for the player's cookies and Referer.
  - Advanced rules (`3a1e789`, `dbd9522`): scriptlets in the page world,
    CSS and Extended CSS in the client world, per host. TV: on YouTube,
    `adPlacements` and `playerAds` were gone from the player response with
    blocking on and present with it off (`-WBPageProbe`, `c72aa2c`).
  - AdGuard DNS filter (pruned to 117,405 rules in a "hosts" group) and
    Mobile Ads filter as defaults (`91c7941`). adblock.turtlecute.org on
    the TV: 88 of 132 before (hosts 87 of 128, cosmetic 1 of 2, scripts 0
    of 2), the same with the advanced rules, 117 with the host lists
    (hosts 116). AdGuard on the owner's iPhone scores 98%, much of it from
    rules AdGuard Base writes for the test page itself (it blocks every
    third-party request there). d3ward's tester is archived and runs no
    test any more.
- Phone remote (branch `feat/phone-remote`; design and threat
  model in [`remote.md`](remote.md)). A server on the Network framework,
  on only while Settings > Phone Remote is on and the app is in front; a QR
  code with the pairing secret in its fragment; every message sealed with
  `nacl.secretbox` (tweetnacl-js 1.0.3 in the panel, a Swift port of
  TweetNaCl's secretbox on the TV, checked against NaCl's vector and boxes
  from the vendored `nacl.js`). Exact Host, own Origin only, no GET that
  acts, per-connection challenge and counter against replays, rate limits,
  Forget Paired Phones. The panel: trackpad (frame-batched moves that keep
  their fraction, tap, double tap, two-finger scroll), Type box, the TV's
  text prompt, tabs, favorites, Now Playing. Private tabs and field values
  are never sent. 46 Swift tests; `scripts/remote/e2e.mjs` passed 26/26 in
  the simulator and 26/26 on the Apple TV (2026-11-07), and a Mac browser
  paired over the LAN. tvOS showed its local-network prompt once; inbound
  connections worked before it was answered ([`remote.md`](remote.md#local-network-access)).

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
- A page's full-screen request never makes the page itself full screen:
  `fullscreenElement` stays null and no `fullscreenchange` fires, so a
  player that waits for that event may leave its button in the wrong state.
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
- After an install or a purge of Caches, the block lists compile for about
  20 s (four groups) and pages load unblocked meanwhile; the advanced rules
  follow 2.5 s later. A page loaded before they are ready gets none.
- Sites' localStorage and IndexedDB live in Caches on the TV, the only place
  WebKit writes them there, so a purge takes them.
- HTML filtering and raw JavaScript rules are not applied, and subframes
  get no advanced rules. About 900 scriptlet calls in uBlock's lists name a
  scriptlet AdGuard's library has no alias for (`ubo-rpnt`,
  `ubo-trusted-replace-argument` and others) and are skipped.
- adblock.turtlecute.org still misses 12 hosts: eight are in none of the
  default lists (TikTok's and Yahoo's ad APIs, Yandex Metrica), Peter Lowe
  lists `ads.tiktok.com` and `ads.pinterest.com` but the converted groups
  do not block them, and uBlock Unbreak turns `analytics.google.com` off
  on purpose. Its cosmetic and script checks pass only with rules written
  for the test page, which only AdGuard Base has.
- The crash recovery (reload once, then stop) has run only in unit tests:
  the simulator's web content process could not be killed from this
  session.

## Next

In this order (owner, 2026-11-07). Each step is built, checked on the
Apple TV and pushed before the next starts.

1. **Focus reliability** (owner, 2026-11-07, after focus was lost on a
   second path). Find out why a late focus request does not recover a
   lost focus while the same request at the end of the start page's
   fade-in does, and make the twice-a-second focus guard actually recover
   (`restoreFocusIfLost`). Then add simulator UI tests that walk every
   transition and assert that something holds focus afterwards: menu to
   Home, search and back, Tabs and close, Settings and back, the native
   player closing, Reader, Find, dialogs, background and foreground, a
   tab switch, and the start page's own rows.
2. **Menu redesign** (owner, 2026-11-07: the two rows that scroll
   sideways had grown too long). No sideways scrolling and at most 8 stops
   a row, so everything shows at once; text labels always; toggles show
   their state; buttons never move, so muscle memory holds. Layout, top to
   bottom: a header with the page title, site, lock and blocked count; a
   fixed context slot at the top right that shows Play Video when the page
   has a video and Send Enter when a field is active, without shifting
   anything else; the address bar (first focus); TABS with the last four
   tabs as thumbnails, New, All Tabs and Close Tab; GO with Back, Forward,
   Reload, Home, Top and Bottom; PAGE with Find, Reader, Dark, Mobile,
   zoom (minus, level, plus) and Scroll mode; LIBRARY with Favorite,
   Bookmarks, History, Private Tab, QR code, Phone Remote, Settings and
   Help. The page stays visible behind system glass. Choosing the first
   row's buttons yourself can come later. The focus tests from step 2
   cover it.
3. **Polish.** Cookie banners answered by DuckDuckGo's autoconsent;
   a Continue Watching row on the start page from the resume positions;
   tracking parameters (`utm_`, `fbclid`, `gclid`…) removed with ClearURLs'
   rules; HTTPS first for typed addresses; the screen kept awake while a
   page video plays; Now Playing information for page audio and video, so
   Control Center and the iPhone remote show and control it; audio pages
   keep playing in the background; keyboard shortcuts for a Bluetooth
   keyboard (address bar, new tab, close tab, reload, back).
4. **Small items.** Restore a tab's scroll position after it wakes;
   Play/Pause or swipe up closes a tab card; On Launch (last session or
   home page); Clear History On Exit; offer a search when a typed address
   fails; "Go to" the site's root; Left/Right changes a setting in place; "Fit to Width", a zoom that makes a narrow fixed-width page (such
   as hurriyet.com.tr) fill the screen's width, per site or automatic.
5. **Reading.** Reader view on Mozilla's Readability.js; dark pages on the
   Dark Reader engine instead of an invert; Read Aloud with the system
   voices (AVSpeechSynthesizer, English and Turkish); a text size that
   scales text rather than the whole page.
6. **SponsorBlock.** Skip sponsor segments of YouTube videos in the native
   player, asking the SponsorBlock API by a hash prefix of the video id.
7. **Phone remote** (built on `feat/phone-remote`, see Done; the menu entry
   moves into the redesigned menu) (design chosen by the owner, 2026-11-07: a web page,
   no app to install). The TV app runs a small HTTP and WebSocket server
   (Network framework) only while the user has turned it on and the app is
   in front. "Phone Remote" in the menu shows a QR code; the phone's
   camera opens the panel in Safari, served by the TV. The QR code carries
   a one-time pairing secret in the URL fragment, which never reaches a
   server log. Every request and the WebSocket carry a token derived from
   it, and the traffic is encrypted with a small vendored library
   (tweetnacl), because Safari offers no WebCrypto on a plain-HTTP LAN
   page. An exact Host check, no GET path that acts, and private tabs and
   field values are never published. The panel takes Nebula's features
   and touchpad maths (tap and double-tap timing, two-finger scroll,
   frame-batched moves that keep their sub-pixel remainder): trackpad,
   keyboard, send a URL, tabs, favorites and a Now Playing card. Check on
   the TV whether tvOS asks for local network access. A native iPhone app
   can come later on the same server.
8. **Userscripts and a small extension host.** Per-site scripts and CSS run
   at page load or on entering and leaving full screen, added by hand, off
   in private tabs. Then a host for extensions that are mostly content
   scripts (a `chrome.storage` / `chrome.runtime` layer and a hidden
   background page), since WebKit's own WKWebExtension is compiled out of
   tvOS. AdGuard Extra and AdGuard Popup Blocker ship as built-in scripts.
   An element picker hides a chosen element on a site for good.
9. **More languages** after English and Turkish: German, Spanish, French
   and others.
10. **Design pass.** Review every screen against the tvOS guidelines:
   focus states (the start page's search field is too faint), Liquid
   Glass from system components only, motion and spacing.
11. **Ultrawide output.** On the owner's 3440 x 1440 monitor some sites
    did not fill the screen and left empty bands at the edges. With the
    TV switched back from the 1080p development format to the monitor's
    native format, find out why (web view and safe-area sizing, overscan,
    the page's viewport width, the native player's video gravity) and make
    pages and video use the whole width. Screenshots crop on that format,
    so compare against what the owner sees.
12. **Comparison.** An agent compares the app with every other
    implementation in [`SOURCES.md`](SOURCES.md) (strengths, gaps, new
    repositories and commits), and the owner picks the next round from it.

Not possible on tvOS: on-device page translation (Apple's
`TranslationSession` is unavailable on tvOS 27.2).

FilterLists.com as a third catalog waits until people ask for it.

## Later

Both need an explicit App ID; the app signs with a wildcard profile
(owner, 2026-11-06):

- Top Shelf (needs an App Group).
- iCloud sync of favorites and history. The store's models already avoid
  unique attributes and give every property a default, as CloudKit needs.

## Ongoing

- Review new Webby and Nebula commits line by line before taking anything
  from them.
- Run [`test-pages.md`](test-pages.md) after engine and input changes.
- CI waits until hosted runners carry an Xcode with the tvOS 27 SDK.
