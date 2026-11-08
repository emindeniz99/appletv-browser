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
  - AdGuard Base, Tracking Protection and Social Media and the EasyList
    Cookie List as defaults (`51e1369`, `03da5f5`), in six groups of
    354,116 rules; `$badfilter` applied before conversion (`8800fc1`), which
    brings back uBlock's third-party blocks for 46 hosts such as
    `ads.pinterest.com`. TV: 132 of 132 on
    adblock.turtlecute.org, cold compile 27.5 s (19.7 s before), NTV's
    "OKUDUM" notice hidden, autoconsent still rejecting on The Guardian.
- Focus reliability and the menu redesign (2026-11-07;
  details in [`engine.md`](engine.md#focus), tests in
  [`testing.md`](testing.md#focus-tests-in-the-simulator)):
  - Why focus was lost after Home in the menu: it never was. It stayed on
    the browsing surface, under the start page that was fading in from
    alpha 0, so the "nothing focused" guard never fired. Closing the search
    screen of a new tab did the same, since UIKit gives focus back to the
    item focused before a presentation. The surface now refuses focus while
    covered, and the guard checks where focus is, not whether there is any,
    and hands it back after 0.4 s.
  - `BrowserUITests/FocusTransitions`: 16 simulator tests over every screen
    change and the new menu. With the fade-in request, the covered surface
    fix and the guard turned off, 5 fail (Home, background on the start
    page, and three that close a search screen over a new tab's start
    page); with the guard alone, all 16 pass.
  - The menu: four rows of at most eight buttons with text labels, no
    sideways scrolling, switches drawn in the accent colour while on,
    a fixed context slot (Play Video, Send Enter), tab thumbnails, glass
    behind. This Site (from main, merged in) sits in the header. Phone Remote opens the phone remote
    (`BrowserAction.phoneRemote`, merged from `feat/phone-remote`).
  - Not checked on the TV yet.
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
  are never sent. 46 Swift tests; `scripts/remote/e2e.mts` passed 26/26 in
  the simulator and 26/26 on the Apple TV (2026-11-07), and a Mac browser
  paired over the LAN. tvOS showed its local-network prompt once; inbound
  connections worked before it was answered ([`remote.md`](remote.md#local-network-access)).
- Phone remote, round 2 (branch `feat/phone-remote-2`, owner's design of
  2026-11-07; [`remote.md`](remote.md)):
  - A Page tab: Zoom Out, the zoom level and Zoom In, Fit to Width, This
    Site's choices and switches, Clear Site Data and Reset This Site
    (asked on the phone first). It goes through `SiteSettingsModel`, now
    shared with the This Site panel, so private tabs are dimmed the same
    way. No pinch zoom.
  - Back, Menu, Home and Select. The phone's Back stops at a tab's first
    page and does nothing on a new tab's start page, so it never leaves the
    app.
  - The screen list (option A): on screens without the pointer the phone
    lists the controls in sections, marks the focused one and presses one
    on a tap; the TV pushes a new list when focus moves, a remote button
    goes down or the top screen changes. The accessibility runtime starts
    at launch while the phone remote is on: in the simulator 113 to 311 ms
    and about 4 MB, on the Apple TV under a millisecond. Private tabs'
    titles, addresses and sites are never listed, field values never.
  - 66 BrowserRemote tests; `scripts/remote/e2e.mts` passed 53/53 in the
    simulator and on the Apple TV (2026-11-07). Not checked: the panel on
    an iPhone (only in a desktop browser at phone size), the list over
    the native player and on the search screen's result rows.
- Phone remote that does not trust the network (branch
  `feat/remote-webtransport`, owner's architecture of 2026-11-08;
  [`remote.md`](remote.md)):
  - One loader page (`loader.html`, 9.6 KB, protocol v1, built from
    TypeScript by `mise run loader`), the same bytes on the TV and in the
    public copy (`Packages/BrowserCore/Loader/site`, with a service worker
    so it opens offline). It reads the pairing from the code, connects,
    asks the TV for the panel and runs it; the panel gets one transport
    object and no longer reaches the phone over plain HTTP.
  - The secure transport on the TV: WebTransport over HTTP/3 on Network
    framework's QUIC, with our own HTTP/3, QPACK and WebTransport framing
    (from the prototype), an Origin check against the public loader,
    limits on connections, sessions, streams and sizes, and the pairing
    token as the first message.
  - The TV's certificate: ECDSA P-256, 13 days, written in DER on the TV,
    its identity paired in the app's Keychain; replaced every 10 days, the
    next hash announced before it is used.
  - This Network (Settings > Phone Remote, and the Phone Remote screen):
    Home (private network), the default, opens the TV's own page; Shared or
    public network opens the public page. English and Turkish.
  - 104 BrowserRemote tests (824 in the package); `scripts/remote/e2e.mts`
    55/55 and the new `scripts/remote/e2e-secure.mts` 15/15 in the
    simulator (public copy over WebTransport, wrong hash, wrong origin,
    wrong secret, the TV's own copy over the WebSocket, offline); the new
    UI test for This Network and the menu and Settings UI tests pass; the
    Release build for tvOS builds.
  - On the Apple TV: the owner saw the secure phone remote work between
    their Apple TV and their iPhone on 2026-11-08.
  - Remains: host the public loader (GitHub Pages of this repository is
    the likely place) and set `PHONE_REMOTE_LOADER_URL`; the local
    network prompt for the QUIC listener on a TV that never answered it.
    The panel rewrite in React is done (below, the phone remote in React).
- Paired phones, one at a time (branch `feat/remote-devices`, owner's
  request of 2026-11-08: "list the devices; I don't want to forget all of
  them at once"; [`remote.md`](remote.md#paired-phones), `e210fa0`):
  - Loader protocol v2: the code's secret only enrols a phone, which gets
    a credential of its own and connects with it from then on, over
    either transport. v1 loaders are refused; v1 codes and pairings
    stored on a phone still enrol. A token the TV does not know gets a
    WebSocket closed with 4401, so a removed phone forgets its pairing.
    At most 8 phones (4429 past that).
  - Settings > Phone Remote lists the phones (the name the phone sends,
    such as "iPhone · Safari", Connected or last seen, the transport, when
    paired); Remove asks first and revokes that phone only, and replaces
    the code; Forget All Phones revokes them all. Credentials in the
    Keychain, the list in a 2 KB share of the defaults budget (the
    settings room went from 16 to 14 KB).
  - 116 BrowserRemote tests (839 in the package); the new UI test pairs
    two phones, removes one and checks the TV still accepts the other;
    `scripts/remote/e2e.mts` 60/60 and `e2e-secure.mts` 18/18 in the
    simulator (enrolment over the WebSocket and WebTransport); the
    Release build for tvOS builds. Not checked on the Apple TV, nor the
    removal of a phone that uses the secure transport end to end (the
    package tests cover the WebSocket; the secure session shares the
    revoke path).
- One-time pairing code (branch `feat/remote-one-time-code`, owner's
  request of 2026-11-08: "the pairing code should always change";
  [`remote.md`](remote.md#the-one-time-code), `a52b4c7`):
  - A phone's enrolment uses the code up: the TV makes a new one and the
    Phone Remote screen shows it at once. A second phone with the old code
    (a photo of the QR code) gets 4410 and reads "This code was already
    used. Scan the code on the TV again."; the last 8 used codes are
    remembered in memory to tell them apart. Remove and Forget All Phones
    still replace the code.
  - Lifetime: the code lives in memory only (new at every launch; the old
    Keychain item is deleted) and is replaced two minutes after the Phone
    Remote screen closes. It does not change while on screen.
  - A refused secure session (4401, 4410, 4429) now also closes its QUIC
    connection two seconds later, so it does not hold one of the four
    places for the 60 s idle timeout.
  - 119 BrowserRemote tests (842 in the package); the paired-phones UI
    test now reads each code off the Phone Remote screen (a screenshot and
    a QR detector), so the second phone needs the new code and the old one
    is refused; `scripts/remote/e2e.mts` 61/61 and `e2e-secure.mts` 20/20
    in the simulator (it reads the new code off a simulator screenshot
    with `scripts/remote/qr-read.swift`). Not checked on the Apple TV; the
    two-minute expiry is tested through the server's replacement, not by
    waiting in the app.
- Code rotation on screen (branch `feat/remote-code-rotation`, owner's
  request of 2026-11-08: a photo of the QR code on an idle screen must
  stop working; [`remote.md`](remote.md#the-one-time-code), `0d1049c`):
  the code on the Phone Remote screen changes every minute, silently (no
  countdown, owner's choice), and the code it replaced still pairs one
  phone for 15 s, for a camera that was reading it. Both are single named
  constants in `CodeSchedule`, which the app drives with its state tick.
  The one-time rule, the two minutes after the screen closes, and Remove
  and Forget All replacing the code are unchanged.
  - Unit tests for the schedule with the times passed in, and for the
    grace in `RemoteKeys` and the server (128 BrowserRemote tests, 880 in
    the package); the paired-phones UI test waits for a real rotation on
    screen and checks the old code pairs at once and not 17 s later;
    `scripts/remote/e2e.mts` 61/61 and `e2e-secure.mts` 20/20 in the
    simulator; the Release build for tvOS builds. Not checked on the
    Apple TV.
- Home Screen and a typed code (branch `feat/remote-home-screen`, owner's
  report of 2026-11-08: the Home Screen copy of the page opened "Not
  paired"; [`remote.md`](remote.md#add-to-home-screen), `0f20359`):
  - Add to Home Screen: a paired page asks the TV for a one-time transfer
    secret (ten minutes), which goes in its address only while the user
    adds the page; the Home Screen copy pairs with it as a phone of its
    own. The address never holds a phone's credential.
  - A typed code: the QR code as seven characters under it; a phone that
    types it waits for "Allow a new phone?" on the TV with a number both
    show; Deny or 60 s refuse it. Guesses are held by the per-address
    lockout and a TV-wide budget (the math in remote.md). On the TV's own
    page the credential comes back sealed to an X25519 key of the page.
  - 141 BrowserRemote tests (893 in the package): the short code, the
    typed-code request with Allow, Deny, the timeout and one at a time,
    the sealed credential, the TV-wide guess budget, and transfer secrets
    (once, expiry, only from a phone); loader source checks (no
    credential in the address, no manifest); UI tests for the typed code
    (the TV's question, focus on Deny, Allow pairs) and the paired-phone
    list; `scripts/remote/e2e.mts` 65/65 and `e2e-secure.mts` 30/30 in
    the simulator (Add to Home Screen with empty storage, the typed code
    with Allow and Deny); the Release build for tvOS builds. Not checked
    on an iPhone (what Add to Home Screen saves as the start address) or
    the Apple TV.
- Pairing follow-ups (branch `fix/remote-pairing-followups`, 2026-11-08;
  [`remote.md`](remote.md#add-to-home-screen), `c0fce89`):
  - Add to Home Screen no longer touches the page's address or shows a
    sheet (owner, from his iPhone): the button shares a separate transfer
    address (`navigator.share` on the public page) or opens it in a new
    tab (the TV's own page); in a tab that address only says "Share → Add
    to Home Screen", and the Home Screen copy pairs with it.
  - The public page's fallback link to the TV's own page carries no
    credential: the phone pairs there with the typed code.
  - "Allow a new phone?" is answered with the Siri Remote only: no phone
    lists its buttons, agent access cannot press them, and phones'
    commands are refused while it is open.
  - The phone page's "Not protected" banner is opaque and readable, and
    the media card's "In the page" and the status line stay on one line
    (a long title ends in an ellipsis); seen in Safari in the iOS 27.2
    simulator, light and dark.
  - Paired phones can be told apart: a name asked once on the phone and
    renamable on the TV, the system and browser version from the user
    agent, Home Screen or tab, the last home-network address, first
    paired, last seen and the transport; 3 KB of the defaults budget (the
    settings room went to 13 KB). No MAC address or model: a web page
    cannot know them.
  - 144 BrowserRemote tests (898 in the package); UI tests for the phone
    remote (the list, rename, the typed code with a paired phone's
    presses refused, This Network); `scripts/remote/e2e.mts` 65/65 and
    `e2e-secure.mts` 31/31 in the simulator; the Release build for tvOS
    builds. Not checked on an iPhone (whether its share sheet offers Add
    to Home Screen for a shared address) or the Apple TV.
- Polish (2026-11-07; details in [`engine.md`](engine.md#cookie-banners),
  privacy in [`privacy.md`](privacy.md)):
  - Cookie banners answered by DuckDuckGo's autoconsent 17.2.0 in the
    client world, opting out, heuristic in "reject" mode (`dc0deb8`). On
    the TV: The Guardian (Sourcepoint), didomi.io and the local test page
    answered; BBC, Hürriyet and Sözcü showed nothing to answer from
    Turkey; NTV's notice has only "OKUDUM" and stays. Setting on by
    default, per-site switch under This Site.
  - HTTPS first for typed hosts, with an http fallback and a toast;
    `.local` names now get http (`ca78089`). The fallback ran only in unit
    tests (see engine.md).
  - Tracking parameters removed with ClearURLs' rules at `c080ff4`
    (`a80bc8f`); on the TV a deep link and a clicked link loaded clean.
  - Continue Watching on the start page from the resume positions, which
    now keep the page, title and length (`2c7bcd8`); shown on the TV,
    and choosing it resumed in the simulator.
  - The screen kept awake while page media plays (`f60ab14`), Now Playing
    for page media and the native player with remote commands
    (`f1d8cd8`), page audio in the background (`f0479cd`; on the TV it
    played on from the home screen). tvOS 27.2's Control Center showed no
    Now Playing tile, not even for AVKit's player, so that part is
    unchecked.
  - Keyboard shortcuts (`13b9613`), checked in the simulator with axe.
  - Pages edge to edge, with Settings > Page Margins > Safe Area for TVs
    that overscan (`26b9ab2`, owner's request during the step). Turkish
    strings (`5579d16`).

- Small items (2026-11-07; details in [`engine.md`](engine.md#remote-input)):
  - A thumb brushing the touch surface while the clickpad's edges move
    the pointer (`4dbe5af`): an arrow press undoes the last 0.15 s of
    touch, touch is ignored while an arrow is held and needs 60 touch
    points of travel for 0.5 s after; Settings > Touch Surface > Clicks
    Only. On the TV with pyatv, taps stepped in a straight line, swipes
    still moved, and a small swipe right after an arrow moved nothing.
    Open in [`BUGS.md`](BUGS.md) with a test for the owner's thumb.
  - A tab's scroll position comes back after its engine was dropped or the
    page reloaded (`8df25a9`); checked in the simulator.
  - Play/Pause or a swipe up closes a tab card in All Tabs (`b2bb8e3`).
    Play/Pause closed cards on the TV and in a focus UI test; the swipe is
    unchecked on hardware (pyatv swipes move no focus in panels).
  - On Launch: Last Session or Home Page (`16cf22d`), in the old Restore
    Tabs key. Clear History On Exit (`13a3501`, [`privacy.md`](privacy.md)),
    checked in the simulator.
  - A typed address that cannot be reached asks "Search for '…'
    instead?" (`ea81fa4`); shown in the simulator.
  - This Site > Go to, the site's front page (`0178aa2`), with a focus UI
    test. Left and Right change a Settings choice in place, with ‹ ›
    (`d6cf2a0`), checked in the simulator.
  - Fit to Width (`6dd6a81`): This Site applies and keeps it for the
    site; Settings > Fit Narrow Pages to Width fits on load. On the TV
    hurriyet.com.tr went to 150% and filled the width.
  - The Top Shelf extension no longer copies AdGuard's page scripts, and
    its target builds again (`a536b8b`, found by agent D). Turkish
    strings (`179e1e1`).
- Per-site settings (2026-11-07; details in
  [`engine.md`](engine.md#this-site)): This Site holds Page Zoom, Request
  As, Dark Pages, Pointer Mode, Block Ads and Trackers, Autoplay, Pop-ups,
  JavaScript, Clear Site Data and Reset This Site beside the old switches,
  in Page, Content and Data sections; the menu's Dark button is remembered
  per site; Settings > Website Settings lists every site with a choice of
  its own (`f8f4a1b`). The choices take an 8 KB share from per-site zoom
  ([`storage.md`](storage.md#userdefaults-budget)). Checked in the
  simulator: request as, JavaScript off, autoplay block, pop-ups block and
  allow, Dark and Clear Site Data on the test pages, and a focus UI test
  for the panel's rows and Reset's alert. On the Apple TV (tvOS 27.2,
  2026-11-07): the panel showed every row with JavaScript and Clear Site
  Data enabled (both passed the bridge check), Request As iPhone and
  JavaScript off reached the test server, Clear Site Data took the test
  site's cookie, and Autoplay > Block paused `/audio?autoplay=1`.
- Reading (2026-11-07; details in [`engine.md`](engine.md#reading)):
  Settings > Reading and This Site's Page section have Minimum Font Size,
  Text Size (100 to 200%, layout widths kept), Bolder Text and Hide Sticky
  Bars, also listed by Website Settings. WebKit draws the minimum itself
  once its text autosizing is off (a private switch, in the bridge check);
  a client-world script does the rest. WebKit's text zoom and
  `text-size-adjust` were measured and do nothing on tvOS 27.2. Checked in
  the simulator on `/readability` and five news and reference sites, and
  on the Apple TV on `/readability` and news.ycombinator.com.
- WebKit UI (2026-11-07, branch `feat/webkit-ui`; rows 6, 12 to 15 of
  [`research/2026-11-07-webkit-capabilities.md`](research/2026-11-07-webkit-capabilities.md)):
  - The menu's header wears the site's colour (`35ef957`): its
    `theme-color`, else the colour behind the page, observed with KVO,
    with white or black text by WCAG contrast and the default look for
    near-white and near-black; the status capsule takes it where white
    reads on it; private tabs stay purple
    ([`engine.md`](engine.md#the-menu)).
  - Favourite tiles show the site's large icon from its web app manifest
    or touch icon, on its colour, named by its short name (`0c80ee4`):
    the manifest from the page's own origin only, no cookies, the icon in
    Caches under its hash, about 60 bytes in the bookmark and only while
    the share has room ([`engine.md`](engine.md#favourite-icons),
    [`storage.md`](storage.md#userdefaults-budget)).
  - This Site > Strict Security (lockdown mode per navigation) and
    Referrer (Default, Origin Only, None), and Settings > Privacy > Block
    All Cookies, store-wide since WebKit's policy is per store
    (`8e319bb`; [`privacy.md`](privacy.md#block-all-cookies)). Per-site
    cookie blocking was left out. Not yet on the phone's Page tab, which
    lists its rows itself.
  - Checked in the simulator on the new test pages (`/theme-color`,
    `/manifest`, `/strict`, `/referrer`, `/cookie-probe`,
    [`test-pages.md`](test-pages.md) rows 30 to 34). On the Apple TV
    (tvOS 27.2, `9457a86`): every new bridge part passed the check (no
    `WebKit bridge` line at launch); `/theme-color?c=%23cc0000` tinted the
    header red with white text; favouriting `/manifest` fetched the
    manifest and the 512-pixel icon with the app's agent and no cookie, and
    stored the same PNG as the simulator. The test favourite and tabs were
    removed afterwards. Unchecked on the TV: the start page tile itself,
    Strict Security and Referrer (the launch-argument record was in the
    wrong shape, so no choice applied), and Block All Cookies (not turned
    on, since WebKit keeps the policy across builds).

- WebKit engine round (2026-11-07, branch `feat/webkit-engine`, from the
  measured table in
  [`research/2026-11-07-webkit-capabilities.md`](research/2026-11-07-webkit-capabilities.md)):
  - Page full screen: element full screen on, with the browser's window
    kept over WebKit's full-screen window so the pointer, Back and the
    menu work there; a video player's full-screen button makes its
    container full screen under the native player, so `fullscreenchange`
    fires both ways ([`engine.md`](engine.md#page-full-screen)).
  - Tab history across a relaunch, a dropped engine and a crash: each
    normal tab's `interactionState` (secure-coded, per WebKit build, 64 KB
    at most) and session storage in the store
    ([`storage.md`](storage.md#tab-history)).
  - The pointer inside closed shadow roots: hover, Snap to Links, clicks,
    fields and Drag mode run in a world with
    `allowAccessingClosedShadowRoots` on tvOS 27, unchanged on 26
    ([`engine.md`](engine.md#what-the-pointer-reaches)).
  - HTTPS first for every navigation (WebKit's automatic fallback), and
    Settings > Privacy > HTTPS-Only with an Open over HTTP Once alert
    ([`engine.md`](engine.md#https-first)).
  - Media suspended, not paused, in background tabs and under the menu
    and panels, resuming where it was; WebKit's playback state checks the
    page script's reports; Now Playing left to WebKit alone, after the
    simulator showed two publishers for one sound
    ([`engine.md`](engine.md#page-media)).
  - Global Privacy Control, on by default, in Settings > Privacy (tvOS 27)
    ([`privacy.md`](privacy.md)).
- Clear Overlays in the menu's GO row (2026-11-08): once, on the page on
  screen, hides the layers a hidden pop-up left over it (backdrops,
  dialogs, `body::after`, modal `<dialog>`s, open and on tvOS 27 closed
  shadow roots) and unlocks its scrolling, keeping the place of a pinned
  body; it spares the page's player, its content and small bars
  (`ClearOverlays`). Hide an Element's Up now reaches a backdrop with
  `pointer-events: none`
  ([`engine.md`](engine.md#clear-overlays)). Checked in the simulator on
  `/stuck-overlay` ([`test-pages.md`](test-pages.md) row 24a); not yet on
  the Apple TV.

- This Site in private tabs (2026-11-08, branch
  `feat/private-blocking-toggle`): the owner could not turn ad blocking
  off for a site in a private tab. Every This Site choice now works
  there, in This Site, the menu and the phone's Page tab: private tabs
  start from the saved choices, and a change lives in memory for private
  tabs only (`PrivateSiteChoices` in BrowserCore), never reaches
  `UserDefaults`, the store or the log, and goes with the last private
  tab or the app ([`engine.md`](engine.md#this-site)). Hide an Element and
  the cookie banner and tracking parameter switches no longer write a
  private tab's site to `UserDefaults`, as they did before. The menu's
  PAGE row got Pause Blocking (Resume Blocking), the header's blocking
  switch in one press, in normal and private tabs (owner, 2026-11-08).
- Settings and This Site, round 3d (2026-11-08, branch
  `feat/settings-ux`), from Nebula
  ([`research/2026-11-07-nebula-settings.md`](research/2026-11-07-nebula-settings.md)):
  - Set Current Page as Home Page in Settings > Search and on the phone's
    Page tab, dimmed over a private tab's page (`db37879`).
  - Clear Cache in Settings > Privacy: WebKit's caches only, so cookies,
    site storage and the Keychain copy stay and sites stay signed in
    (`71cc636`; [`engine.md`](engine.md#website-data)).
  - An "about this setting" line under the focused row (`25f3d51`).
  - Classic, Crimson, Sky and Gold accents; a label on a light accent is
    black (`5e35337`).
  - Text Size from 50% (`d46b8fe`).
  - This Site regrouped (owner, 2026-11-08: scrolling it was hard): a
    quick row of seven buttons (Block Ads, Dark, Request As, the zoom and
    Fit to Width), then Page, Reading, Privacy & Security (folded) and
    Data: 14 rows instead of 22 (`b4a9f86`). The phone's Page tab follows
    the same order and gained the reading rows (`56f8f6d`)
    ([`engine.md`](engine.md#this-site)).
  - Larger reading ranges (owner, 2026-11-08: the app must not be the limit):
    Minimum Font Size to 96 px, Text Size to 800%, page zoom 25% to 1000%,
    one list each in BrowserCore (`ReadingScale`, `ZoomSteps.levels`) for
    Settings, This Site, the menu and the phone, which now gets the numbers
    from the TV. Saved values snap to the nearest choice.
  - Page zoom reflows (owner, 2026-11-08: at 150 to 300% pages overflowed
    sideways): WebKit's view scale (`_setViewScale:`, private, checked in
    the bridge) lays the page out for the screen over the zoom, so its media
    queries see 960 CSS pixels at 200% and a responsive site takes its
    narrow layout, drawn sharp; CSS zoom stays as the fallback. 120% joined
    the levels (`bf0e2c3`; the measured table of mechanisms is in
    [`engine.md`](engine.md#page-zoom)).
  - Scrolling what is under the pointer (owner, 2026-11-08: a station list
    in its own scroll box beside a map could not be scrolled): Scroll Mode
    takes the pointer's position as its anchor, marked by a ring, and swipes,
    jumps and the phone's scroll go to the elements that scroll there,
    nearest first, then to the page, frames from another origin included
    (`140c845`; [`engine.md`](engine.md#scrolling-what-is-under-the-pointer)).
  Not taken from the note: Privacy Mode for every tab (owner: no), arrow
  double-press shortcuts and the app icon following the accent (the note
  ranks them low).
- Menu and history round (owner, 2026-11-08, branch `feat/menu-history`):
  - Screen awake: WebKit's "playing" keeps the screen awake and the audio
    session active whatever the page reports; only WebKit's "none" or
    "suspended", or its "paused" with 5 s of quiet reports, let the TV
    sleep (`PageMediaSession.verdict`;
    [`BUGS.md`](BUGS.md#the-screen-saver-came-on-while-a-page-video-played-2026-11-08)).
  - Now Playing in the TV's Control Center: traced (WebKit hides its player
    while the page is visible and active) and three switchable trials of
    the app's own Now Playing, none of which showed a card on the TV;
    parked in [`BUGS.md`](BUGS.md#control-center-shows-nothing-for-a-pages-audio-2026-11-08).
  - When You Switch Tabs (Settings, and per site in This Site): Pause the
    Media or Keep Playing, so a radio goes on behind another tab
    (`BackgroundMedia`; [`engine.md`](engine.md#page-media)).
  - A held Play/Pause opens the menu while page media plays, the media
    playing on under it ([`remote-controls.md`](remote-controls.md)).
  - Menu buttons with a behaviour each: adjustments keep the menu open on
    themselves and the menu reopens there (`MenuBehavior`,
    `MenuFocusMemory`).
  - Sections that wrap onto rows of at most eight, a menu that scrolls,
    and a THIS SITE section with the site's switches used most
    ([`engine.md`](engine.md#the-menu)).
  - Tab History: each tab's history as a tree with times, from LIBRARY or
    a held Select on the menu's Back or Forward
    ([`engine.md`](engine.md#tab-history)).
- No gap in blocking while block lists compile (2026-11-08, owner: keep the
  old lists until the new ones are ready; [`BUGS.md`](BUGS.md), details in
  [`engine.md`](engine.md#compiling-once)): a launch attaches each group's
  last compiled list from the store before compiling its new JSON, a
  relaunch in the middle finds them again, the smallest groups compile
  first when there is nothing to keep, the update runs in a background
  task, and the log's compile times leave out suspended time and give the
  peak footprint. Simulator: old lists attached within a second (nothing
  for 7 s before); first install blocks after 2 s (10 s before). The 482 s
  "ads" compile on the TV was the app suspended in the background. WebKit
  compiles one list at a time per process, so compiling in parallel or in
  chunks gains nothing (Mac: 14.6 s for all six at once, 16.1 s one by
  one).
- Advanced rules: arguments keep their backslashes, and a runtime guard
  (2026-11-08; [`BUGS.md`](BUGS.md),
  [`engine.md`](engine.md#the-advanced-rule-guard)). The vendored converter
  reads uBO's and AdGuard's scriptlet arguments as each syntax means them
  (149 of 776 shipped rules with a backslash change, 73 of them dropped
  before). The guard stops, per site, a remove-node-text rule that empties
  more than 30% of the inline scripts or a hiding rule that leaves a page
  scroll-locked or blurred, and reloads once; simulator, `/rule-guard`.
- Rule comparison and site smoke corpus (2026-11-08, branch
  `feat/rule-compare`; `c5a8192`, `b519419`, `c75f85c`; details in
  [`testing.md`](testing.md#comparing-the-conversion-with-ubos-and-adguards-reading)).
  `mise run rule-compare` holds what the pipeline makes of every rule of
  the built groups (scriptlet names and arguments, selectors, domains,
  network options, and the JSON's selectors against WebKit's own parser)
  against a reference reader written from uBO's and AdGuard's parsers, and
  fails on a difference its baseline does not accept; with the old
  backslash bug put back it failed on 23 rules. It found that 344 hiding
  selectors WebKit rejects made WebKit skip 313 JSON rules and 520 valid
  selectors with them (fixed, [`BUGS.md`](BUGS.md)), and that 8 scriptlet
  exceptions written with another alias turn nothing off (open).
  `mise run smoke` opens 20 mainstream sites in a simulator with blocking
  on and off and checks each loads, scrolls and is not locked, blurred or
  covered, with the scriptlets it got and any guard firing.
- Age prompts: done by block lists, no clicker built (owner's decision,
  2026-11-08). Fanboy's Annoyances (catalog `adguard-122`, which holds
  Fanboy's age-gate section) sets a site's "already confirmed" cookie or
  hides the prompt, site by site; turned on, it removed the prompt on the
  site that started this (device checklist). Research the same day: no
  maintained tool clicks age prompts. In the lists as of that day: Reddit's
  `over18` cookie; not Twitch's mature warning, IGN's trailers or Steam's
  birth-date page; YouTube's needs sign-in, which nothing should skip. If a
  site the owner uses keeps asking and no list covers it, the plan was a
  userscript: one "yes" button on a full-screen layer with an age and an
  age word, never "no" or a link away, never a prompt asking for ID, a
  selfie, a card or an age-assurance service.
- Extension extras, step 3d (2026-11-08, branch `feat/extension-extras`;
  `be0d6de`, `75c9410`; details in
  [`engine.md`](engine.md#extensions)): `runtime.connect`/`onConnect` and
  `tabs.connect` ports between content scripts, the background and the
  extension's pages, closed with `onDisconnect` when a page goes, its tab
  closes, the background stops or a panel closes; `runtime.sendMessage`
  to and from the popup and options pages; declarativeNetRequest static
  rulesets, dynamic and session rules as one WebKit content rule list per
  extension (block, allow, allowAllRequests for whole sites,
  upgradeScheme; redirect and modifyHeaders compile in WebKit but are not
  applied there, so they are skipped and logged); popup and options pages
  in a panel from Settings > Extensions, driven with the pointer.
  Simulator (tvOS 27.2): the WB Extras test extension's ports, block,
  allow-over-block, dynamic and persisted rules, options page (Save, then
  read back by the content script) and popup (`tabs.query`) all worked;
  Dark Reader 4.9.135 still darkens `/article`, and its popup, which hung
  before a fix to the shim (BUGS.md), now opens and switched the page to
  Light. Not checked on the Apple TV.
- Full-Screen Player (owner, 2026-11-08, branch `feat/site-fullscreen`, `59d731e`):
  Settings > Browsing, This Site > Page and THIS SITE's Site's Player
  button choose what a site's own `requestFullscreen` opens: Native Player
  (the default) or Site's Player, which leaves the page full screen with the
  site's controls, so a player that goes full screen on a double click no
  longer opens the native player. A video's `webkitEnterFullscreen`, Play
  Video and a held Play/Pause still open it (`FullScreenPlayer`;
  [`engine.md`](engine.md#video)). Found on the way and fixed: after a page
  had been full screen, the menu opened with nothing focused and Menu left
  the app (`98415a8`; [`BUGS.md`](BUGS.md)). Simulator only; not checked on the Apple
  TV.
- The phone remote in React (owner, 2026-11-08, branch
  `feat/react-remote`, `abf8991`; [`remote.md`](remote.md#the-panel)): the
  panel rebuilt in React 19 and TypeScript from the owner's mix of the
  three mockup directions ([`design/`](design/README.md)): C's mode bar
  (Pointer, Scroll, Type, Tabs, Media), A's round Back, Menu, Home and
  Select, B's page title and site in the status pill, This Site as a sheet
  from its aA. React Aria Components, Lucide icons, glass in plain CSS,
  light and dark, solid under Reduce Transparency, laid out inside the
  safe areas (the "Not protected" banner no longer sits under the status
  bar, [`BUGS.md`](BUGS.md)), English and Turkish. Bundled by `bun build`
  into one JS and one CSS file and sent by the loader as before; the
  loader's pairing screens got the same look, and it hands the panel what
  it shows above itself. Two small protocol additions: `btn` `history`
  (held Back opens Tab History, `517ad6b`) and `menuhold` (held
  play/pause opens the menu with the media playing, `84cd7a7`). Found on
  the way and fixed: Tab History showed a private tab's earlier pages to
  the phone (`a7faa1d`, [`BUGS.md`](BUGS.md)).
  - Checked on 2026-11-08 in Safari on an iOS 27.2 iPhone 17 simulator
    against the app in a tvOS 27.2 simulator, light and dark: QR and
    typed-code pairing with the number, Name this phone, the trackpad's
    move, click and double click, the four keys, held Back, the screen
    list over the menu, scrolling, Page Up and Down, zoom and Fit, the
    TV's text and password prompts, Open and Open in New Tab, favorites,
    tabs, Now Playing's buttons and seek, This Site's pickers, switches and
    confirmations, a private tab, pointer speed, Rename, Add to Home
    Screen's sheet, and the pages in Turkish. `e2e.mts` 65/65,
    `e2e-secure.mts` 33/33, the BrowserRemote package tests, lint and a
    Release simulator build pass.
  - Not checked: on the owner's iPhone and Apple TV; two-finger scroll
    (the simulator tools send one finger); held play/pause over media
    with sound (the test clip is silent, and the TV suspends silent media
    under the menu for the remote's hold too).
  - Open: a Tab History list on the phone (needs the tab's back and
    forward entries in `state`), Reload and live typing (no commands for
    them), the phone's Menu closing This Site or Settings as the remote's
    does, and a "Forget this TV" on the phone.
  - Polish after the owner's review (2026-11-08, branch
    `fix/remote-polish`): the panel stays in place while the iOS keyboard
    is up in Type; Fit to Width has a label; Add to Home Screen lives only
    in This phone; "Not protected" closes for good and comes back on a new
    pairing or a switch from Shared to Home (the state's `network`); Turn
    Off is no longer shown as destructive. Checked in the simulators; the
    keyboard not in the Home Screen copy.

- Profiles (owner, 2026-11-08; [`design/profiles.md`](design/profiles.md),
  branch `feat/profiles`): every profile keeps its own sign-ins and site
  storage (a WebKit store with its own cookie file), history, tabs,
  bookmarks, settings (input settings included), per-site choices, block
  list choices (compiled lists shared by profiles with the same choices),
  userscripts and extensions, behind one storage seam (`ProfileStorage`)
  and one layout for every profile; the picker at launch and from the
  menu's avatar; Settings > Profiles; a 4-digit PIN per profile (PBKDF2 in
  the Keychain, waits after 5 wrong PINs, Lock After); Guest, always
  private; a per-profile cookie copy; and the phone remote showing the
  profile, switching it and typing a PIN. Verified in the tvOS 27.2
  simulator: the package tests, `ProfileTests` (data kept apart across a
  kill and relaunch on a fresh install, the picker, Settings, the PIN lock,
  Guest), the phone remote's e2e checks. Not yet on the Apple TV: the
  per-suite UserDefaults limit (`-WBDefaultsLimitProbe YES`), the lock
  after the TV sleeps, and a switch with real sites.

- Faster end-to-end checks (owner, 2026-11-08, branch `test/faster-e2e`):
  every check prints its time and each run a phase table; fixed sleeps
  became waits for the expected state; agent presses take a `settle`
  (`d7042c6`); `-WBTestTimeScale` shortens the remote's and the profiles'
  long timers in a test launch (`85e4963`); `mise run e2e:quick` runs the
  core paths of both suites in about a minute, and `mise run gate --e2e`
  adds it to the gate (`bd8b2fd`). `e2e` went from 126 s to 93 s,
  `e2e-secure` from 91 s to 59 s ([`testing.md`](testing.md#two-tiers-and-how-long-the-checks-take)).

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
- Answer Cookie Banners never clicks "accept" or an acknowledge-only
  button, so notice-only banners (common on Turkish sites) stay.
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

## Next

In this order (owner, 2026-11-07). Each step is built, checked on the
Apple TV and pushed before the next starts. Open bugs in
[`BUGS.md`](BUGS.md) come before new features.

1. **Open bugs.** Fix what [`BUGS.md`](BUGS.md) lists as open, starting
   with text lost while typing from the phone remote.
2. **Small items.** Done (2026-11-07); see Done above. The stray-touch
   bug stays open in [`BUGS.md`](BUGS.md) until the owner's thumb has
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
   see Done.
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
   from Now Playing's artwork handler; BUGS.md). Find the next crash before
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
     vendored FilterEngine (BUGS.md, fixed). An hour under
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
   stay open in BUGS.md (the search screen's exception, a WebKit Now
   Playing assertion). Step 3c is done.
3d. **Queued (owner, 2026-11-07, after the running agents finish).**
   - install.sh refuses to restart the app while the owner is using the TV
     (last input within ten minutes), unless forced.
   - Extension extras: `runtime.connect` ports, declarativeNetRequest (to
     `WKContentRuleList`), popup and options pages. *Built (branch
     `feat/extension-extras`, 2026-11-08); see Done.*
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
   and others.
6. **Design pass.** Review every screen against the tvOS guidelines:
   focus states (the start page's search field is too faint), Liquid
   Glass from system components only, motion and spacing.
7. **Ultrawide output.** On the owner's 3440 x 1440 monitor some sites
    did not fill the screen and left empty bands at the edges. With the
    TV switched back from the 1080p development format to the monitor's
    native format, find out why (web view and safe-area sizing, overscan,
    the page's viewport width, the native player's video gravity) and make
    pages and video use the whole width. Screenshots crop on that format,
    so compare against what the owner sees.
8. **Comparison.** An agent compares the app with every other
    implementation in [`SOURCES.md`](SOURCES.md) (strengths, gaps, new
    repositories and commits), and the owner picks the next round from it.
    *Done (2026-11-08, branch `docs/comparison`):*
    [`research/2026-11-08-comparison.md`](research/2026-11-08-comparison.md)
    covers the tvOS browsers and, at the owner's request, Android TV, Fire
    TV, smart-TV and console browsers; its candidates are listed under
    Later. The owner picks.
9. **Profiles**: done (see Done, Profiles). Left: the two Apple TV
    checks below the Done entry.
10. **Edge scrolling from the phone's touchpad** (owner, 2026-11-08: "like
    the remote"). With the Siri Remote, a finger resting while the pointer
    is at a screen edge keeps the page scrolling (Move Pointer,
    [`remote-controls.md`](remote-controls.md), "Touch rest"); pointer
    moves from the phone's touchpad do not. Apply the same rule on the TV
    to phone moves: pushing past the top or bottom edge (and the sides)
    scrolls, faster the further it is pushed. No change to the phone's
    screen. A per-profile input setting "Scroll at Screen Edges", on by
    default. After the profiles branch lands (it reworks input settings).

Need an explicit App ID (the app signs with a wildcard profile): Top Shelf
and iCloud sync (Later, below), and saved passwords from iCloud Keychain on
sign-in pages (device checklist 18: Associated Domains).

Postponed by the owner (2026-11-07), to come back to after the steps above:

- **Reading.** Reader view on Mozilla's Readability.js; dark pages on the
  Dark Reader engine instead of an invert; Read Aloud with the system
  voices (AVSpeechSynthesizer, English and Turkish); a text size that
  scales text rather than the whole page.
- **SponsorBlock.** Skip sponsor segments of YouTube videos in the native
  player, asking the SponsorBlock API by a hash prefix of the video id.

Not possible on tvOS: on-device page translation (Apple's
`TranslationSession` is unavailable on tvOS 27.2).

FilterLists.com as a third catalog waits until people ask for it.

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

## Later

### Candidates from the comparison (2026-11-08)

Not chosen yet; the owner picks. Each line is a row of the candidates table
in [`research/2026-11-08-comparison.md`](research/2026-11-08-comparison.md#candidates),
with where it came from, effort, risk and licence. The top ten there are
C24, C10, C11, C1, C2, C31, C36, C4, C13 with C14, and C38.

- Input: C1 link (focus) mode, and the pointer off under VoiceOver; C2 game
  controllers; C3 pointer auto-hide; C4 trusted-click spike (synthesized
  `UITouch`); C5 link-under-pointer actions; C6 magnifier; C7 key mode per
  site; C8 dictation clean-up for addresses; C9 hints for remote gestures.
- Video: C10 suspend page media under the native player (fixed as a bug,
  2026-11-08, [`BUGS.md`](BUGS.md)); C11 match frame
  rate; C12 visible ±10 s buttons; C13 subtitle delay; C14 subtitles from
  page players; C15 remembered subtitle and audio language and speed; C16
  live hand-back; C17 header checks (redirect, `Origin` on a 403); C18 Siri
  skip and seek for page media; C19 seeking in in-page full screen; C20 a
  "video started" prompt and stream chooser; C21 open a stream in another
  app; C22 say why a video stays with the site, play a stream address from
  the phone; C23 press a site's own Skip Intro.
- Blocking, privacy, stability: C24 HTTP auth prompts and a certificate-error
  page (fixed as a bug, 2026-11-08, without "Visit This Website Anyway",
  which stays a candidate for the owner); C25 a blocked page that says so; C26 block third-party requests per
  site; C27 defuse invisible overlays; C28 crash-reload budget; C29 release
  idle tabs; C30 history retention and a history backup.
- Library: C31 bookmark import and export through the phone; C32 favourites
  as web apps; C33 Top Shelf sections (needs the App ID); C34 customisable
  menu; C35 inline address completion.
- Profiles: C36 only allowed websites per profile; C37 lock on resume.
- Phone remote: C38 manage favourites; C39 desktop mouse mode; C40 keyboard
  opens with the TV's prompt; C41 air mouse; C42 launch settings; C43 path
  and round trip in the panel.
- Other: C44 userscript full-screen triggers and menu commands; C45
  translation through a native iPhone companion; C46 Gamepad API for pages;
  C47 PDFs; C48 diagnostics extras; C49 Reader knobs; C50 Send Feedback;
  C51 document the URL scheme; C52 remote visualizer; C53 WebGPU test; C54
  passkeys spike.
- From the most installed Android TV browsers on Google Play (added
  2026-11-08): C55 block automatic redirects that follow no click; C56
  hidden bookmarks behind a PIN; C57 fingerprinting protection (research).

### Moved here by the owner

Moved here by the owner on 2026-11-08, after the phone remote in React:

- **Now Playing in Control Center.** Open bug with everything measured so
  far in [`BUGS.md`](BUGS.md#control-center-shows-nothing-for-a-pages-audio-2026-11-08);
  the next test is a bare tvOS app with only an `AVPlayerViewController`
  on the same TV, to learn whether any app of ours gets a card.
- **"Open on TV" Shortcut.** A shared Shortcut that sends the page open on
  the iPhone to the TV's browser: it opens the phone remote's page with the
  link and a key in the fragment, and the paired page sends it to the TV
  over its session. Design and the owner's decisions:
  [`design/open-on-tv.md`](design/open-on-tv.md). The TV's part (`open`
  with `share`, its notices, Ask Before Opening Shared Links) is built on
  `feat/open-on-tv`; the loader and the panel wait for the profiles
  branch, then the owner builds the Shortcut and checks it on the
  iPhone.
- **Userscripts on the TV.** Run the 30 popular userscripts of the
  compatibility list ([`userscript-compat.md`](userscript-compat.md)) on
  the Apple TV, not only in the simulator.

Both need an explicit App ID; the app signs with a wildcard profile
(owner, 2026-11-06):

- Top Shelf (needs an App Group).
- iCloud sync of favorites and history. The store's models already avoid
  unique attributes and give every property a default, as CloudKit needs.

**Report the two scriptlet escape bugs to AdGuard's SafariConverterLib**
(owner, 2026-11-08). Both are fixed only in our vendored copy
([`BUGS.md`](BUGS.md#a-scriptlet-emptied-every-inline-script-with-an-x-in-it-2026-11-08),
[`Vendor/SafariConverterLib/README.md`](../Vendor/SafariConverterLib/README.md)):
`ScriptletParser` turns `\\` into `\`, and the uBO `+js()` rewrite copies
arguments without uBO's comma and backslash rules. The report needs a
rule from a public list as the example (not the site's), the six cases of
`ScriptletArgumentTests` and the 149-of-776 count. Once upstream fixes
them, drop our patch and update the vendored copy.
Drafted 2026-11-08, not posted: the issue text and a patch with tests are
in [`research/2026-11-08-adguard-scriptlet-issue-draft.md`](research/2026-11-08-adguard-scriptlet-issue-draft.md)
and the `.diff` next to it. The owner opens it later (their decision, same
day); recheck upstream `master` first, the draft was made against `1cfdcaf`.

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
  installed certificate. Built on the TV the same day (Done, "Phone remote
  that does not trust the network"); hosting the loader and the React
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

## Ongoing

- Review new Webby and Nebula commits line by line before taking anything
  from them.
- Run [`test-pages.md`](test-pages.md) after engine and input changes.
- CI waits until hosted runners carry an Xcode with the tvOS 27 SDK.
