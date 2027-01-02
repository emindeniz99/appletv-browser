# Device checklist

Everything WB still has to prove on the physical Apple TV (Apple TV 4K,
tvOS 27.2). The simulator ran all of it that it can; each item below is
either impossible there or ran only in its simulated form. Work through
them in order: the first ones decide whether the rest can run at all.

Before starting:

- Pair the TV with Xcode and note its UDID (`xcrun devicectl list devices`).
- Build and install Release as the README describes.
- Start the test server on the Mac (`/usr/bin/python3 scripts/test-server.py`),
  allow it through the Mac's firewall, and open
  `http://<mac-lan-address>:8000/` on the TV once; keep it as a favourite.
  [`test-pages.md`](test-pages.md) lists the pages by number.
- After any failure, copy the diagnostics log off the TV:

```bash
xcrun devicectl device copy from --device <apple-tv-udid> \
  --domain-type appDataContainer --domain-identifier "$(scripts/bundle-id.sh)" \
  --source Library/Caches/Diagnostics --destination ./wb-diagnostics
```

Record the tvOS build (Settings > General > About) with every result.

`mise run tv-check` ([`testing.md`](testing.md#the-apple-tv-check)) does
parts of these items by itself. The rest of each still needs a person:

- 1: the app starts and a page renders; the log names no missing part of
  WebKit.
- 2: a known tracker is blocked and counted, and loads with blocking off for
  the site. Not the compile after an install.
- 3: a private tab has no cookie, `localStorage` or IndexedDB of the normal
  tabs, and leaves no history. Not a second private tab, or a new one after
  all were closed.
- 4: a page whose process ended loads again and takes a click. The Mac ends
  the process; nothing fills the TV's memory.
- 6, 10 and 10a: the tab, its cookie, `localStorage` and IndexedDB are there
  after the app was ended. By the Mac, not from the app switcher.
- 11: page 1 (`/video`) opens in the native player and plays, and closing the
  player hands the time back. Not the other pages.
- 19: text typed from outside reaches the keyboard of page 8's prompt. Not the
  iPhone itself, or dictation.
- 24: the names of five segments under Skip Sponsored Segments, in Turkish.
- 30: a film goes on from its tile in Continue Watching, at the time it was
  left. Not the tile's progress bar.
- 75: the focus after a choice in App Language. Not what the two languages do
  after Quit Now.
- 76: Find on Page counts three matches, steps through them and scrolls to the
  last. Not the dimming or the ring.
- 90: page 10d's window on the other name answers its opener and closes (a,
  first half). Not a real provider.

It also checks things that have no item here: Switch to Tab on the search
screen, the switch of the Favorites shelf, a passkey request, page zoom, a
page's own full screen, a tab's row in the sidebar, a sign-in form filled in
and sent, a click on a fixed bar after a scroll, and a phone that pairs with
the code and opens a page.

## Engine

1. **WebKit loads at run time.** Launch the app; a page renders. Copy the
   diagnostics log: its `launch` line names the WebKit path that loaded
   (the simulator used `/System/Library/Frameworks/WebKit.framework/WebKit`).
   "Web Engine Unavailable" means neither path loaded.
2. **Content rule lists and the blocked-load callback.** Test page 12 with
   Block Ads & Trackers on: both lines say "blocked" and the status capsule
   counts 2. If the switch is greyed out, `WKContentRuleListStore` is
   missing; if the lines say blocked but the capsule shows nothing, only
   the private callback is missing. The diagnostics log names each group,
   "compiled ... in N s" on the first launch after an install and "from the
   store" after that.
3. **Private store.** Open a private tab, sign in on test page 8; a normal
   tab on the same page stays signed out; a second private tab is signed
   in; after closing every private tab, a new one is signed out.
4. **Memory with four live tabs.** Open test page 11, YouTube, w3schools
   and a news site in four tabs, switch between them for a few minutes.
   Look for blank pages, reloads, and `engine` or `memory` lines in the log.
   A crash shows as "Web content process ended": the tab on screen reloads
   twice in a burst (endings less than a minute apart) and five times in
   ten minutes at most, the next ending shows the error screen "This Page
   Stopped Working", and a background tab says "suspended" and loads again
   when selected.
5. **Input latency.** Swipe the pointer across links on a busy page: the
   hover ring should follow within a few tenths of a second, and a click
   should land on what the ring shows.
5a. **Block lists convert on the TV.** Launch with `-- -WBBlocklistExpiry 1`:
   the log shows each list fetched ("unchanged" or "new text"), "Converted
   block list group …" with its time and footprint for each group with new
   text, "compiled", then "Removed old block list". In Settings > Ad
   Blocking, turn a default list off: "Converting Ads (1 of 1)…" shows,
   then the group's new rule count; turn it back on afterwards.
5b. **Advanced rules.** Launch with the `-WBPageProbe` from
   [`testing.md`](testing.md) and open a YouTube watch page: the log has
   "Advanced rules for m.youtube.com: 10 scriptlets …" and the probe reads
   `adPlacements` and `playerAds` as `undefined`. Turn Blocking off for the
   site: the probe reads `object` for both, and there is no "Advanced
   rules" line. Turn it back on.
5c. **adblock.turtlecute.org.** Open it twice with a probe that reads its
   `adb_tool` results from `localStorage` (the second load reports the
   first run); note hosts, cosmetic and script results.
5d. **The lists' CSS as user style sheets.** Launch with
   `-- -WBTestAdvancedRules '<mac-lan-address>#$#.wb-adv-site { display: none !important; }'
   -WBTestAdvancedRules '<mac-lan-address>##+js(set-constant, wbAdvReady, true)'`
   and open test page 12g, `/advanced-css/a?undo=1`, in a private tab:
   `curl …/advanced-css/state` shows `site=none leak=0` in the `load` and
   the `undone` reports. Then open `/advanced-css/a?go=/advanced-css/b%3Fback%3D1`
   (the same host on the TV, which reaches one name of the Mac): the report
   with `nav=back_forward` or `step=pageshow` has `site=none`. The simulator
   ran this with two host names; the TV's back-forward cache and memory are
   what it adds.

## Storage and logins

6. **Cookies survive a relaunch.** Sign in on test page 8, force-quit the
   app from the app switcher, reopen: still signed in (page 9).
7. **A cookie set just before a kill.** Sign in, wait 2 seconds, force-quit
   at once. If signed out after reopening, WebKit had not written the
   cookie and the Keychain copy (written 5 s after a load) had not run.
8. **What a purge takes, and the Keychain copy.** Sign in on page 8, then
   fill the TV's storage until tvOS purges (install and run large games or
   download until Settings > General > Manage Storage is nearly full),
   then reopen WB. Still signed in, with a `storage` line in the log saying
   "Restored N of M missing cookies (K backed up)", means WebKit's files went and the
   copy brought the login back. Signed in with no such line means the purge
   left WebKit's store alone. Signed out means both failed.
9. **Clear Cookies & Website Data** signs out of page 8 and the next
   relaunch stays signed out (the copy went too).
10. **Tab session after a kill.** Test page 14: wait 3 s, force-quit,
    reopen: the tab shows `/find`.
10a. **Site storage after a kill.** Test page 19 (`/storage?reset=1`), then
    kill the app and open `/storage`: both lines show the first visit's
    time.
10b. **The storage probe.** Launch with `-WBStorageProbe YES` from the Mac
    (`xcrun devicectl device process launch --device <apple-tv-udid>
    "$(scripts/bundle-id.sh)" -- -WBStorageProbe YES`; without the `--`,
    devicectl reads the app's flags as its own and prints its usage), wait
    30 s, copy the log and
    record every `STORAGE PROBE` line: where the UserDefaults warning came
    (the simulator: per suite, at 512 KB written), how many Keychain items
    of 64 KB, 256 KB and 1 MB went in (the simulator: 4 MB of each, no
    failure), and the UserDefaults and Keychain times per size. The probe
    takes about 10 s in the simulator and must end with `done`.
    *Result (2026-11-12, cf920ea, tvOS 27.2):* done in 12 s. The warning
    counts per suite: two suites of 400 KB gave none, one suite warned
    first at 512 KB written. The Keychain took 4 MB at 64 KB, 256 KB and
    1 MB items with no failure. UserDefaults writes of 16 to 400 KB took
    0.5 to 0.7 ms on average (1.0 ms at most), reads 0.1 ms; Keychain adds
    1.0 to 3.9 ms on average (17.9 ms at most), reads 0.5 to 1.6 ms.
10c. **The 1 MB kill.** Launch with `-WBStorageKillProbe YES` (two suites of
    600 KB). Alive 60 s later (`kill: lived 60 s`) means the kill counts
    per suite, provided the control, `-WBStorageKillProbe one` (one suite
    of 1.2 MB), is killed. After a kill, open the app again normally: its
    log says `kill: found the kill probe's suites at launch`, with the mode
    and the last heartbeat, and the suites are gone. Then `-WBStorageKillProbe
    many` (ten suites of 448 KB, 4.5 MB in all): alive 60 s later means no
    cap on the whole app up to 4.5 MB while each suite stays under the
    warning. If the TV kills the two-suite run, the suites' caps are wrong
    for it, and the layout must change before anything else
    ([`storage.md`](storage.md#files)).
    *Result (2026-11-12, cf920ea, tvOS 27.2):* the kill counts per suite.
    Two suites of 600 KB lived 60 s, with the warning repeating. The
    control, one suite of 1.2 MB, was killed while writing it (SIGABRT in
    `__CFPREFERENCES_HAS_DETECTED_THIS_APP_TRYING_TO_STORE_TOO_MUCH_DATA__`,
    crash report 08:38:07 local), and the next launch found and deleted
    its suites. Ten suites of 448 KB (4.5 MB) lived 60 s with no warning,
    so there is no cap on the whole app up to 4.5 MB. The first `many` run
    stopped logging within 5 s with no crash report and no "ended while in
    front" line at the next launch, so the app had left the front; the
    rerun, with the TV checked on and idle, lived.
    *Result (2026-11-12, dd70852, with `-WBStorageKillProbeSuites`):* ten
    suites lived three runs out of three, 30 suites (13.1 MB) and 100
    suites (43.8 MB) lived 60 s each, with no warning, no crash report and
    no JetsamEvent. The stop in the first run did not come back, and the
    probe now logs when the app leaves the front, so a repeat will say.
    The app's memory footprint went from 13 MB to 36–46 MB with ten
    suites, 37 MB with 30 and 73–83 MB with 100: the suites' values stay
    in the app's memory once read or written, so room in UserDefaults
    costs memory as well. Apple documents about 500 KB of local storage
    for a tvOS app; the system enforces it per suite only, which a later
    tvOS may change.
10d. **History, tabs, positions and add-ons survive a purge.** With a few
    pages in history, a video position on Continue Watching, three tabs and
    a userscript and an extension installed, wait 5 s, then purge: a real one as in 8, or, with the owner's go-ahead,
    `-WBTestPurgeCaches YES` (it also takes the owner's site storage and
    compiled block lists). After the relaunch the tabs, the
    History panel and Continue Watching are as before, both add-ons run,
    and the log has `Store opened` with the history rows and `Restored <n>
    add-on files from UserDefaults`.
10e. **The store's times on the TV.** Copy the log after a normal launch and
    record its `Store opened in <n> ms, history in <n> ms` line. Then
    launch with `-WBStoreBenchmark YES` while nobody uses the TV (the
    screen does not answer for a while), wait 2 minutes, and record its
    `benchmark` lines against the Mac's in [`storage.md`](storage.md#measured).

## Video

11. **Native player basics.** Test pages 1, 2, 5, 6 and 7: each opens in
    the native player at the page's time and hands the time back.
12. **Referer through `AVURLAssetHTTPHeaderFieldsKey`.** While page 1 plays
    natively, the server log shows `GET /test.mp4` with
    `referer='http://<mac>:8000/video'` and the player's agent. No Referer
    means the undocumented key is ignored on the device.
13. **Touch-surface scrubbing.** In the native player, swipe and click on
    the Siri Remote's touch surface to scrub; the position moves and the
    page gets the new time back.
14. **Picture in Picture.** In a normal tab, page 1 (`/video`): Play
    Video, let it play to about 0:10, rest a finger on the clickpad and
    choose the Picture in Picture button. The video goes to a corner and
    keeps playing; the page is under it with the pointer. Open another tab
    and a page in it: the small window plays on. Press the TV button and
    choose Full Screen: the player comes back where the small window was,
    not at 0:10. Choose Picture in Picture again, press the TV button and
    choose Close: the small window goes; back on page 1's tab, its video
    stands at the player's time, paused. The log has `Native player:
    Picture in Picture supported`, `Picture in Picture started`, `… back
    full screen` and `… closed`. Also note what a Play/Pause press and a
    held Play/Pause do on a page while the small window plays (does the
    small window pause, does the toolbar come up?), and whether the TV goes to
    the screen saver while only the small window plays.
14a. **Picture in Picture ended by the browser.** Use a profile with a PIN
    and Lock After at 5 minutes. Start the small window as in 14, press the
    TV button to go Home (the small window stays over the Home Screen),
    wait 6 minutes, open the app again: the picker is up and the small
    window is gone, not just paused. The log says `Native player ended by
    the browser: profileLocked, in Picture in Picture`. Then in a private
    tab: start the small window, show another tab, close the private tab
    from All Tabs: the small window goes (`ownerTabClosed`). In a normal
    tab, the same close leaves it playing. Put Lock After back.
14b. **Picture in Picture beside page sound.** With the small window
    playing, open `/audio?autoplay=1` in another tab: note whether both
    play, or the small window pauses (an audio session interruption would
    log `Audio session interrupted: began`).
15. **Subtitle size at TV distance.** Page 1 from the couch: the subtitle
    lines read comfortably and sit above the transport bar.
16. **In-page video.** Page 3 fills the screen and Back returns; page 4
    pauses the background tab.
17. **YouTube.** Page 7 plays at 360p from the mobile site; note anything
    the desktop setting changes.
17a. **Codecs.** Open `/codecs`: the server log gets one `codec=` line per
    `canPlayType` answer, an `mse=` line for Media Source, and `decoding=`
    lines from `navigator.mediaCapabilities`. Record them under Results.
17b. **Match frame rate.** With the TV's Settings > Video and Audio >
    Match Content > Match Frame Rate on and the TV in a 60 Hz mode, open
    page 1x (`/frame-rate`, a 25 fps video) and Play Video: the screen
    goes black for about a second while the TV switches to 50 Hz, and
    again when the player closes (the TV's own info, or Settings > Video
    and Audio > Format, shows the mode while playing). The diagnostics log
    says `Native player: match frame rate on, the TV's Match Content on`.
    With Match Frame Rate off, nothing switches and the log says `off`. Also
    try page 5 (Apple's HLS sample, whose master playlist carries
    `FRAME-RATE`) and note whether it switches. Put the setting back as it
    was. The simulator has no display modes
    ([`engine.md`](engine.md#video), "Match frame rate").
17c. **Subtitle delay with the remote.** Page 1v (`/subtitle-delay`): Play
    Video, then Subtitle Delay in the transport bar, Earlier four times
    (Select twice each). Each line then shows while the picture's counter
    reads its number, the menu's Reset line reads "Now -2.0 sec", and the
    menu closes after each choice with focus back on Subtitle Delay. Close
    the player and open it again: still -2.0 sec. Reset, and check the
    menu reads well from the couch. In a private tab the delay is gone
    after the last private tab closes.
17e. **Subtitles a page adds only for an iPhone.** Open `/iphone-subtitles`
    with Full Screen Like an iPhone on (the default) and press its Full
    screen button: the native player starts with "Turkish subtitle" on,
    without the Subtitles menu. Close it: the page's video still shows its
    picture, and the log says `Hand-back: the page was told its video left
    full screen (shadow)`. Then a film on a site whose player draws its
    own subtitles, started with the site's own play button: the native
    player shows its Turkish subtitles, and after a skip forward they stay
    in time with the speech. Turn the setting off in This Site: the page reloads, and
    the player has no subtitles of its own again. See
    [`engine.md`](engine.md#video), "Full Screen Like an iPhone".

## Input and accessibility

17d. **A subtitle file from the iPhone's Files.** On the iPhone, open
    page 1y (`/subtitle-file`, the Mac's LAN address) in Safari and save
    `turkish-1254.srt` and `sample.ass` to Files. Play Video on the TV, then
    the phone remote's Media > Add Subtitles…: the picker should offer
    `.srt` and `.ass` files (record whether any is dimmed; the panel asks
    for `.srt`, `.vtt`, `.ass`, `.ssa`, `text/plain` and `text/vtt`), and
    the line should show on the TV with its Turkish letters. Do it again
    from the Home Screen copy. Then a real film's file: an old Turkish
    `.srt` (Windows-1254, often from a subtitle site's archive) for a
    film the TV plays: the letters `ğ ş ı İ` read right, the lines are in
    time (or the phone's delay buttons bring them in time), and the lines
    read well from the couch. Note how long a 100 KB file takes to send.
    Played again the next day, the film should bring the file back. See
    [`remote.md`](remote.md#subtitles-from-the-phone).
18. **AutoFill bound to the site.** With an iCloud Keychain login saved for
    the test site's address, click the user name field on page 8: the
    keyboard should offer that login. Offering unrelated logins, or none,
    means tvOS ignores the `_autofillContext` origin. Then test page 8a:
    while it waits for the other host, the prompt names the page's own
    address and AutoFill offers that address's logins, not the other's.
19. **iPhone keyboard and dictation.** In the address bar and in page 8's
    prompt, type from the iPhone's keyboard notification and dictate with
    the remote's microphone button.
20. **VoiceOver.** Turn it on (Settings > Accessibility): the toolbar's controls, the sidebar's rows,
    the browsing surface ("page, mode, how to move the pointer"), the
    status capsule, Settings rows and the Accent Color list read sensibly;
    toasts are announced.
21. **Send Enter.** Page 10: A and C submit, B, D and E do not.
22. **Settings lists.** Every Settings choice row pushes its list (the
    accent colours with their dots), and picking one comes back.
22a. **Hover.** Test page 18h (`/hover`) with Settings > Siri Remote >
    Hover on (the default): swipe the pointer over the CSS menu, the
    script menu, the tooltip, the navigation link, the player and both
    menus in the frame. Each opens while the pointer is on it and closes
    when it leaves; the player's controls hide 2 s after the pointer stops
    on it. `curl …/hover/state` shows `T` (trusted) for the events. Note
    any stutter in the pointer while swiping fast, any crash
    (`scripts/device/crashes.sh`) and any `Hover failed` line in the
    diagnostics log. Turn Hover off with a menu open: back on the page the
    menu is closed, and nothing opens. Put the setting back.
    In smart focus (Pointer Mode > Smart Focus), the ring on the navigation link
    opens its menu and Down moves into it.
22b. **Tap to Click.** Turn on Settings > Siri Remote > Tap to Click, then
    on test page 16 (`/dblclick`) in Pointer mode: a light tap with the
    thumb on the pad logs `click=1`, and a press logs one click, not two.
    In smart focus on a page of links, a tap opens the highlighted link.
    These must click nothing: a swipe, the thumb landing straight
    after a swipe (most of all in smart focus, where the swipe has just put
    the highlight on a link), a thumb resting on the clickpad, picking the
    remote up and handing it over, and a tap right after an arrow press.
    Note any accidental click and what the thumb did; with
    `-WBLogPresses YES` the diagnostics log names each touch's verdict.
    `atv.py`'s `tap` step checks the same from the Mac
    ([`testing.md`](testing.md#touch-surface-swipes-and-clicks-pyatv)).
    Turn the setting off again.
22c. **Tap to Click beyond the page.** With the setting on (in a private
    tab, putting back what a tap changed): a light tap activates the
    focused control in the toolbar (the address opens the search screen),
    the sidebar (a tab row), the page menu, Share, a held Select's menu,
    Settings (a page row, a switch, a choice), Bookmarks, All Tabs, the
    start page and the error screen's Reload. On a PIN pad (Edit Profile >
    Set PIN, then Back), a tap types the focused digit. On the pattern pad
    a tap enters no step. On the search screen and in a page field's
    prompt a tap types nothing. With `-WBLogPresses YES` each tap logs
    `Tap to Click on …`; a screen where the touch never arrives logs no
    `Touch lifted` line at all, which is the finding. Also note whether a
    screen that was open when the setting was turned on (the toolbar)
    takes taps before the next launch. The simulator cannot send these
    touches; the UI tests feed taps through agent access.
22d. **No tap clicks a playing page video.** With the setting on, on a
    page with a playing video or audio (`/audio?autoplay=1`, then a real
    film site's video in the page): a light tap, in Pointer mode and in
    smart focus, does not pause it, and the log says `Tap to Click on
    page(…, isMediaPlaying: true): nothing`. A press still pauses it.
    Paused, a tap clicks again.
22e. **Play/Pause twice over page media.** On `/audio?autoplay=1` and on
    a real video site's playing video (one that sets its own media
    session handlers, as most players do; `/audio?autoplay=1&handlers=1`
    is the test page's): one Play/Pause press pauses or plays, as before;
    two within half a second raise the toolbar with the media playing on.
    Try slower pairs (0.4 s, 0.6 s apart) and note which still count. With
    `-WBLogPresses YES` each press over playing media logs `Media session
    pause (the browser's handler)` or `(the page's handler)`, and the
    double `Play/Pause twice over page media: the toolbar`. In a profile
    with Hide What's Playing on, two presses only pause and play: record
    that it stays so.
22f. **The link menu.** In a private tab on `/link-actions` (page 13i), in
    smart focus: hold Select on Target one. The menu shows the link's
    address and opens only once Select is let go; no row runs by itself.
    Open in New Private Tab opens `Link target one` after the tab; Back
    returns. With the pointer on the second link (its text in a shadow
    root), hold Select: the same menu, `n=two`. On the script link and on
    the button the hold switches the page as before. On a real site's
    article list, hold Select on a headline: the address is the
    article's. The phone's screen list shows the menu's rows and presses
    one; over a private tab it shows no link name or address.
    On `/link-carousel` (page 13k) with the pointer on a card: hold
    Select and let go: the menu. Hold Select and slide the thumb: the
    track drags with no menu; Select drops it and opens no card. Then,
    in All Tabs, the sidebar and the link menu: hold Select, Back, wait a
    second, Select: the first Select acts
    ([bug](bugs/2026-11-14-select-lost-after-held-menu.md)).

## Look and language

23. **Glass and panels at TV distance.** The menu's glass buttons, the
    status capsule and toasts read over a bright page; Settings and the
    sign-in prompt are solid.
24. **Turkish.** Set the TV's language to Türkçe and relaunch: the menu,
    Settings, toasts and the start page are Turkish; switch back.
24a. **Dark Pages uses the colour filter.** In a private tab with Dark
    Pages On for it, open test page 13l (`/dark-mix`): the page is dark
    grey with light text, the pictures and the video keep their colours,
    and the white card from the other origin is dark. No `engine` line in
    the diagnostics log names `WebKitColorFilterSwitch`. A line naming it,
    or a black page with pictures in shifted colours, means the TV has no
    colour filter and Dark Pages inverts instead
    ([`engine.md`](engine.md#dark-pages)). Set the site back to Default.
24b. **Dark Pages while scrolling.** Test page 11 (`/heavy`) and a long
    Wikipedia article, Dark Pages Off, then On: scroll with the arrows and
    compare the page's own "Longest frame" line and how smooth it looks.
    On `/heavy` the line also says when that frame ended and "Dark Pages
    changes", which must read 0. On 2026-12-23 the frame was about a second
    longer with On; the two should now be close
    ([bug](bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md)).
24c. **Dark Pages' memory.** Open `/dark-mix?images=40` and a large news
    site with Dark Pages Off, then On, a few minutes each: no "Web content
    process ended" line in the log with it On that Off did not have.
24d. **Dark Pages on a slow page.** Over the network, open
    `/dark-mix?slow=4` and a news site with Dark Pages On: the page is never
    drawn light before it turns dark. A plain white screen before anything
    of the page is drawn is the web view's own background
    ([`research/2026-11-16-dark-pages-alternatives.md`](research/2026-11-16-dark-pages-alternatives.md#measured)),
    not Dark Pages.

## Privacy

25. **App switcher snapshot of a private tab.** Open a private tab on test
    page 13, then double-press the TV button to open the app switcher: the
    app's card is plain black, not the page. Back in the app, the page
    shows again. With a normal tab the card shows the page. Then, in the
    private tab, hold Play/Pause on test page 1 so the video plays in the
    native player, and open the app switcher again: the card is black, not
    the video, and back in the app the player shows and plays on. The same
    over the menu opened on a normal tab while a private tab is open (its
    TABS row shows the private tab's snapshot). The native player of a
    normal tab shows on the card.
26. **Pop-ups and dialogs with the real remote.** Test page 10a: nothing
    opens by itself, each click opens one tab, past 24 too, and none closes.
    Since 2026-11-21 these windows are WebKit's own, asked for with
    `javaScriptCanOpenWindowsAutomatically` on: test page 12h reports
    `names=[]`, `webkit=undefined`, `plain=[]`, `events=[]` and
    `open=native`, and in `replaced` only the video shim's eight functions,
    shows "Blocked a pop-up" for its timer's window, and with `?click=blank`
    and `?click=open` Select opens one tab. With `?video=1` (since
    2026-12-01, the video bridge in the browser's world): Select opens the
    native player, the button shows `now=yes` under it and `now=no` after
    Menu, `expando=[]`, and `pip=false`, which only the TV can confirm:
    the simulator's WebKit refuses Picture in Picture with or without
    `allowsPictureInPictureMediaPlayback`. Then a real site's own
    full-screen button and Play Video on a video in a same-origin frame
    (test page 2) open the native player, and Play/Pause twice over a page
    with its own media session handlers raises the toolbar.
    Since 2026-12-04 that press reaches the app only through the browser's
    own handlers, which run the page's a microtask later
    (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md): on the TV,
    `/audio?autoplay=1&handlers=1` shows "Page handler: p…" after one
    Play/Pause and the toolbar after two, and on a site whose Autoplay is
    Block (This Site) a Play/Pause over its own player still plays it. Test
    page 12j (`/browser-names?prepared=1`): `marked=1` on all three steps,
    a different channel on each, and the toolbar never comes up.
    Test page 10b: each dialog shows, answers as the table says, and a
    tab sent to the background gets none.
81. **A page that leaves for another site, and site CSS with an address**
    (2026-12-04, run in the simulator only). Test page 36 steered with
    `&leave=1`, launched with its test rule: the slow load goes to the
    Mac's `.local` name over the network, and no "A block list rule may be
    breaking" question comes before or after it arrives. Test page 12k
    with its stored CSS: the colour applies, no background, and the
    server's log has no `/site-css/seen`
    (docs/bugs/2026-12-03-rule-guard-names-pending-site.md,
    docs/bugs/2026-12-03-site-css-loads-addresses.md).
82. **Blocking per page while a load waits** (2026-12-04, simulator only).
    The diagnostics log's engine check names no missing
    `_setContentRuleListsEnabled:exceptions:` or `_committedURL`. Then test
    page 12l in Guest, opened by the Mac's LAN address, with My Filters
    blocking its target and blocking off for the Mac's `.local` name (the
    other site there), both ways (`?wait=0`, and `&start=other`): the
    server's state shows what `PageIsolationTests` expects
    (docs/bugs/2026-12-04-pending-load-reaches-old-page.md).

## Polish

Results from 2026-11-07 (Release build, tvOS 27.2) follow each item.

27. **Cookie banners.** Test page 20, then a UK site (theguardian.com/uk),
    a Turkish news site and a consent manager's own site (didomi.io). The
    diagnostics log has a "Cookie banner on …" line for each banner
    answered. *Result:* the test page, The Guardian (Sourcepoint, top and
    frame) and didomi.io were rejected. Hürriyet, Sözcü and BBC News showed
    no banner a rule knew; NTV's notice offers only "OKUDUM" and stays.
28. **Tracking parameters.** Test page 21 by deep link with `?utm_source=`
    added, then click its first link. *Result:* the server log showed
    `/tracking-links` and `/find?id=5`, both clean.
29. **HTTPS first.** Type a bare host whose https fails. *Result:* not
    reached: `neverssl.com` answered over https, and nip.io names for LAN
    addresses do not resolve on this network. Unit tests only.
30. **Continue Watching.** Play a video natively for a while, close it,
    go Home. *Result:* the row showed "Video with subtitles" with its
    progress and "1 min left"; Home then `key:down` focuses it, a second
    `key:down` the favourites.
31. **Page media.** Test page 24 with `?autoplay=1`: the log reads "Now
    Playing: the page's audio"; hold the TV button for Control Center;
    press Home and watch the beacons. *Result:* the log line came, the
    audio went on from the home screen (`hidden=true` beacons). Control
    Center showed no Now Playing tile, for the page or for the native
    player. The screen-saver check (test page 25) and the iPhone remote
    were not run.
32. **Page Margins.** hurriyet.com.tr and `/find` reach the edges; the
    pointer reaches a corner and clicks there; Safe Area puts the margins
    back. *Result:* as expected; Safe Area insets the sides only from the
    next page loaded.
33. **The menu and the phone remote (merged from the other steps).**
    *Result:* four rows of at most eight, no sideways scrolling; Home then
    `key:down` moves focus off the search field (to Continue Watching when
    it shows, else a favourite); Phone Remote showed its QR code
    (`http://<tv-ip>:<port>`) and Turn Off closed the port.
34. **Siri.** Hold the Siri button and say each phrase; the app should open
    with the page. In English: "Open YouTube in Web Browser", "Search in
    Web Browser" (Siri asks what to search for), "Search for cats in Web
    Browser", "Open a website in Web Browser" (answer "wikipedia dot org"),
    "Open a private tab in Web Browser", "Go to the start page in Web
    Browser". In Turkish, with Siri set to Türkçe: "Web Browser ile YouTube
    aç", "Web Browser ile ara", "Web Browser ile gizli sekme aç". Try once
    with the app closed and once with it open. Note what Siri answers when
    nothing opens. See [`engine.md`](engine.md#siri).
35. **Page full screen.** Pages 2f (`/page-fullscreen`) and 2a
    (`/fullscreen`), then a real player's full-screen button (YouTube's
    mobile watch page). The element fills the screen, the browser's
    pointer shows over it and clicks inside it, Back ends it
    (`pfs=change&element=none`), and the remote never leaves the app.
    See [`engine.md`](engine.md#page-full-screen).
36. **Tab history after a relaunch.** Page 2g (`/session-storage`) in a
    normal tab, kill and relaunch: Back works and the page reports
    `ss=2`. See [`storage.md`](storage.md#tab-history).
37. **HTTPS first and HTTPS-Only.** In a private tab, `http://example.com/`
    loads as https and `http://httpforever.com/` falls back to http
    (`-WBPageProbe location.href`); with Settings > Privacy > HTTPS-Only
    on, httpforever shows the alert and Open over HTTP Once loads it.
38. **Media suspension and Now Playing.** `/audio?autoplay=1`: the menu
    stops it and closing the menu plays it on from there; another tab
    does the same. With the audio playing, check what Control Center and
    the iPhone remote show (WebKit's player alone, the page's title).
    See [`engine.md`](engine.md#page-media).
39. **Paired phones.** Pair the iPhone with the code (either network
    choice) and a second phone or the Mac's browser. Settings > Phone
    Remote lists both by name, with Connected on the open ones; remove
    one: it says the TV forgot it, the other keeps working, and the next
    launch still lists only the other. The code is one-time: after the
    first phone pairs, the Phone Remote screen shows a new code at once,
    and a photo of the old one reads "This code was already used". Left
    alone, the code changes about every minute; a photo of it stops
    working within 75 s.
    See [`remote.md`](remote.md#paired-phones) and
    [the one-time code](remote.md#the-one-time-code).
40. **Home Screen and typed code (iPhone).** On a paired page, Add to Home
    Screen, then Share > Add to Home Screen: the Home Screen copy opens
    paired, and Settings lists it as "iPhone · Home Screen". Record what
    iOS saved as its start address (the transfer secret should be used by
    then). Type the short code on a "Not paired" page: the TV asks "Allow
    a new phone?" with the number the phone shows; Allow pairs it, Deny
    says the TV did not allow it. See
    [`remote.md`](remote.md#add-to-home-screen).
41. **Source A in the page.** In a private tab, open the film site from
    the 2026-11-07 research (its real name is in the private notes, not
    here), choose source A and click its player once. Expected: the time
    moves past 00:00 and the sound keeps going. If it stays at 00:00,
    the diagnostics log's `Page media stopped after …` line and the frame
    probe's `pause` / `volumechange` lines say what stopped it. It played on
    2027-01-02
    ([bug](bugs/2026-11-08-source-a-stuck-at-zero.md), closed).
42. **Why a page process ends.** Leave the exchange-rate page of
    [`2026-11-07-page-process-keeps-ending.md`](bugs/2026-11-07-page-process-keeps-ending.md)
    open for 5 minutes. Each `Web content process ended on … ; reloading`
    line now gives the reason in brackets (`memory limit`, `crash`,
    `CPU limit`); record it in the bug.
43. **Library: drag to reorder by touch (iPhone).** On a paired iPhone,
    Tabs > Library > Favorites with five or more favourites: a long press
    on a row lifts it, a drag puts it elsewhere, and the TV's start page
    shows the new order at once. Try it near the sheet's top and bottom
    edges (does the list scroll while dragging?) and with VoiceOver (the
    drag handle). If the drag does not start or the sheet scrolls instead,
    record it: Move to Top, Up and Down in each row's menu do the same.
    See [`remote.md`](remote.md#the-library-on-the-phone).
44. **Library on a small phone.** On the smallest iPhone at hand (an SE
    if there is one), with the keyboard up for Search and for Add…: the
    sheet's header with Back and the search field stay visible, the edit
    dialog's Save is reachable, the Select bar stays at the top of the
    list, and nothing runs off the side in Turkish. Also the sheet's
    feel: a long list scrolls inside the sheet, not the page behind it,
    a row's "…" menu opens next to the row, and a tap above the sheet
    closes it.
45. **Library history on the TV.** With the TV's real history, open
    Library > History and search for a word: record how long the first
    page takes to arrive (the simulator answered in 31 to 45 ms with
    3,003 entries). Delete All from a site, then Clear > Last Hour,
    and check the TV's History panel agrees.

46. **Backup and Restore (iPhone and TV).** In Safari on the iPhone,
    Profiles > Back Up This Profile… with History on: Save File should
    offer the download and put `WebBrowser-<profile>-<date>.json` in Files
    > Downloads under that name (record whether Safari adds or changes the
    extension); Share should offer Save to Files. Do the same from the
    Home Screen copy, where a download link may open a viewer instead of
    saving: record what it does. Then Restore… and choose that file from
    Files: the picker should offer it (record whether `.json` files are
    dimmed), the preview should count what it holds, and Merge should add
    nothing to the same profile. Last, a restore after a Caches purge:
    back up with every section on, delete the app's `Library/Caches` with
    the app stopped (or wait for tvOS to purge it), open the app, and
    restore with Merge: history, tabs, Continue Watching and the add-ons'
    code come back, and the add-ons stop saying Needs Reinstalling. See
    [`remote.md`](remote.md#backup-and-restore).

47. **Settings on the phone (iPhone).** On a paired iPhone, Tabs > Library
    > Settings: the page scrolls through every section, a search with the
    iPhone keyboard narrows it as you type, and the keyboard does not hide
    the Home Page field or the Add Engine dialog's fields. Change a switch,
    a choice (its popover opens beside the row), a number with Less and
    More, and the Home Page: each shows on the TV's Settings screen at
    once. Record how it reads on the smallest iPhone at hand. See
    [`remote.md`](remote.md#settings-on-the-phone).
48. **Settings from the phone take effect on the TV.** From the phone,
    with the TV showing a page: Pointer Speed Very Fast (the next swipe on
    the Siri Remote is faster), Pointer Mode Smart Focus (the ring
    replaces the pointer), Accent Color (the pointer's ring and the
    progress bar change colour), Block Ads & Trackers off and on again
    (Settings > Advanced shows the lists compiling) and one block list
    on (it converts or compiles on the TV). Put every value back.
49. **Search engines and keywords on the TV.** Settings > Search > Search Engines
    with the Siri Remote: add YouTube from Add a Well-Known Engine, then
    in the address bar type `yt cats` with the on-screen keyboard and with
    dictation: the first row says "Search YouTube for “cats”" and opens
    YouTube's results. Add an engine by typing its name, address and
    keyword (record how slow it is), change Google's keyword, make the new
    engine the default, then delete it: Google is the default again. See
    [`engine.md`](engine.md#search-engines-and-keywords).
50. **Extensions after the compatibility round**
    ([`extension-compat.md`](extension-compat.md)). In a profile of its own,
    install from the test server (Mac's LAN address) WB Tabs with
    `/ext-scripting` open, then WB Scripting; reload. Expected in the server
    log: `ext=tabs-existing-…`, the `scripting-exec-`, `scripting-css-` and
    `scripting-registered-` lines the page lists. This Site lists Mark This
    Page, A Checkbox and Toolbar Button; each press logs its line, and Mark
    This Page shows the toast. Then install uBlock Origin Lite from its Web
    Store address and relaunch: the log's "network rules compiled" line
    (note how long after launch it comes and the `memory` lines), and
    `/trackers` with Block Ads & Trackers off says "blocked" twice. Delete
    everything afterwards.
51. **Add-ons: a file from Files (iPhone).** Save a `.user.js` (the test
    server's `/addons/phone.user.js`) and a `.crx` to Files on a paired
    iPhone, then Library > Add-ons > Choose a File…: the picker offers
    both (the page sets no type filter, since iOS does not know `.crx` or
    `.xpi`), the panel shows the upload's progress, and the TV opens its
    install sheet for each. Confirm one from the panel's list of the TV's
    buttons and cancel the other with the Siri Remote: the panel says
    which. Record how long a 5 MB extension takes to send. See
    [`remote.md`](remote.md#add-ons-on-the-phone).
52. **Add-ons: the editor with the iPhone keyboard.** Edit Code on a
    script of a few hundred lines: the code shows in monospace without
    wrapping, scrolls sideways, and typing quotes, `//` and `=>` gets no
    autocorrection, capitals or smart quotes (iOS's Smart Punctuation is
    a system setting the page cannot turn off: record whether quotes stay
    straight). The keyboard does not hide Save; the line count follows.
    New Userscript fills `@match` with the TV page's site.
53. **Add-ons on the TV after a phone change.** With a page of a site open
    on the TV, save CSS for it from the phone and unhide an element
    hidden with Hide an Element: the page changes at once, without a
    reload. Turn a script off and on, edit it (a code change only), and
    reload: the TV runs the edited code. Then Check for Updates on the
    edited script: the phone asks first and the TV's sheet says the edits
    are replaced.
54. **My Filters' conversion and compile on the TV.** In a private tab,
    with the test server running: from the phone, Library > My Filters,
    save `##.wb-own-ad` and `/my-filters/blocked.js`, then open
    `/my-filters` on the TV (`own=hidden script=blocked`). Read the
    diagnostics log: `Converted My Filters` (its time) and `Block list
    mine: compiled` with the footprint. Then add `@@/my-filters/custom.js`
    and save: every group compiles again with the exceptions after its
    rules. Record how long until `Block lists ready` and the app's
    footprint at most, and check that pages stay blocked meanwhile (the
    old lists stay attached). Clear the text afterwards; the groups
    compile once more without the exceptions. See
    [`engine.md`](engine.md#my-filters).
55. **My Filters with the TV keyboard.** Settings > Advanced > My
    Filters with the Siri Remote: Add Rule…, type `example.com##.ad` with
    the on-screen keyboard and with dictation (record how slow it is and
    whether dictation mangles `#` and `^`), edit the line, delete it, and
    turn the switch off and on. The phone's page follows each change.
56. **A list added by address on the TV.** Settings > General > Ad Blocking > Add a
    List by Address…, type `http://<mac>.local:8000/filters/custom.txt`:
    it shows "Not fetched yet", then "fetched …" after the refresh, and
    `/my-filters` says `custom=blocked`. Hold Select on it: Remove List
    removes it. Then add an address with `user:pw@` in it: refused.
57. **Send to Phone on a real iPhone, Home and Shared.** With the iPhone
    paired on the TV's own page (Home, plain HTTP): in a private tab, put
    the pointer on a link and press Menu > Send to Phone; "Sent from the
    TV" shows the link. Record what each button does: Open on This Phone
    (a new Safari tab?), Copy (does `execCommand('copy')` reach the
    clipboard over HTTP, or does the address show selected for a manual
    copy?), and that Share is absent. Then the same from the Home Screen
    copy (does Open leave the web app for Safari?), and on the public
    loader (Shared, HTTPS), where Copy should use the clipboard and Share
    should open the share sheet. This Site's card does the same for the
    page on screen. Close the private tab afterwards. See
    [`remote.md`](remote.md#send-to-phone).
58. **The TV's log saved in Files.** Library > Diagnostics on the iPhone:
    the build matches Settings > About; Save as File > Save File puts a
    `.txt` in Files (record where Safari asks, and whether the Home Screen
    copy can save at all), and its lines match `scripts/device/log.sh`
    with other profiles' addresses replaced. Clear Log is not needed for
    this check: answer Cancel. See
    [`remote.md`](remote.md#diagnostics-on-the-phone).

60. **Profiles on a real iPhone.** On a paired iPhone, Profiles > Add
    Profile…: the keyboard leaves the name field and Save in view, each of
    the twelve symbols and eight colours is easy to hit and its choice is
    clear, and the new profile shows on the TV's picker and in Settings >
    Profiles at once. Edit… a profile with a PIN: the phone's pad opens,
    a wrong PIN says so, the right one saves. Delete… the new profile. See
    [`remote.md`](remote.md#profiles-on-the-phone).
61. **Copy into the profile on the TV.** With the TV on a profile with an
    open private tab, copy Bookmarks & Favorites and Settings from another
    profile into it with Merge: the TV leaves and reopens the profile
    (record how long it takes and what shows meanwhile), shows "Copied from
    …", the private tab is gone, the start page has the new favourites,
    and a phone left on the TV's Settings > Profiles screen sees nothing
    stale.
62. **Copy into a closed profile, then open it.** Copy Add-ons and Block
    Lists from a profile that has an extension and a list the other lacks
    into a profile not open on the TV; open that profile with the Siri
    Remote: the list compiles (Settings > Advanced), the extension runs
    on a page, and its options open.
63. **Top Shelf with your own App ID.** Needs a build with your own
    `APP_BUNDLE_ID` ([README](../README.md#names)). Put the app in the top
    row of the Home Screen. In a profile without a PIN, add two favourites
    and go Home: the shelf shows their tiles within a few seconds, and
    selecting one opens its site in the app. Switch to a profile with a PIN
    (or Guest), go Home: the shelf shows the app's default picture, no
    favourite. Back in the profile without a PIN, its tiles return. Set a
    PIN on that profile while it is open, go Home: the tiles are gone.
    **Continue Watching** (remove the PIN first): in a normal tab, play a
    video in the native player past its first minute and close the player
    before the end; go Home. Above the favourites a Continue Watching
    section shows the page's title on its site's tile, with a progress bar
    near where it stopped. Selecting it opens that page in the app. Play a
    video in a private tab and go Home: nothing new appears. Remove from
    Continue Watching on the start page (or Clear History), go Home: the
    video is gone from the shelf. Switch to a PIN profile or Guest: no
    Continue Watching either.
    **Layouts** (Settings > Appearance > Top Shelf, 2026-11-12): with a video to continue
    and Automatic, go Home: a full-width carousel shows the page's picture
    with its title, site, a progress bar and the minutes left; swipe up:
    Play opens the page and the video plays on from where it stopped, More
    Info opens the page only. Choose Rows: Continue Watching in 16:9 tiles
    with a progress bar, the favourites as square tiles with a small icon.
    Choose Carousel with nothing to continue (watch the video to the end):
    the favourites become the carousel. Automatic with nothing to continue:
    the favourites' row. The text on the carousel's pictures is readable on
    the TV, and on a white page the progress bar shows.
64. **iCloud on two TVs, and after a reinstall.** Needs a build with your
    own `APP_BUNDLE_ID`, the iCloud capability on its App ID, and an iCloud
    account on the TV user ([`storage.md`](storage.md#icloud)). Settings >
    iCloud: Sync with iCloud is on, with no line saying iCloud isn't
    available. Add a test favourite (an `.example` page), change a setting
    and turn a block list off. On a second Apple TV with the same Apple
    Account (or this TV after deleting the app and installing it again): at
    launch, or within a minute, the favourite, the setting and the list
    arrive, and the log says `iCloud: profile 1 bookmarks from iCloud`. A
    profile without a PIN made on the first TV appears on the second; a
    profile with a PIN does not. A userscript installed from an address on
    the first TV arrives on the second switched off; the Restored Add-ons
    question asks once its code is fetched, and nothing of it runs before
    Install. Change the test favourite on the first TV while the second is
    open: the second's Settings > iCloud says Waiting, and Apply Changes
    from iCloud brings it in. Remove the test favourite and put the setting
    and the list back afterwards, on either TV. On a TV with a second TV
    user, switch user: that user's profiles get nothing of the first
    user's iCloud copy.
65. **The first page's hint and the guide** (design stage 6d). In a new
    test profile, open a page: "Press Play/Pause for the toolbar" shows at
    the foot for 6 s and reads from the couch; a second page and a relaunch
    show it no more. No Remote Controls Guide opens at the profile's first
    launch. After a fresh install the first launch opens the short guide
    to the remote (C58) once: it reads from the couch, OK closes it, and a
    relaunch or a new profile does not show it again. Settings > Siri
    Remote > Remote Controls Guide is that page's first row, fits the screen
    in English and Turkish, and Play/Pause on it raises the toolbar.
    Settings > Phone Remote > Pair a Phone shows the code; Share > Send to
    Phone with no phone connected opens the same screen. Delete the test
    profile afterwards.
66. **A recent unlock survives a relaunch.** In a test profile with a PIN
    and Lock After at 5 minutes, type the PIN, go Home, and end the app in
    the app switcher. Open it within 5 minutes: the profile opens without
    the PIN. Past 5 minutes, after the TV slept (let it sleep a few minutes
    with the app in front), and after a restart, it asks. The diagnostics
    log says why ("asks for its PIN at launch (slept)" and so on). The
    sleep and restart rules were seen only in unit tests. Then a return
    without a relaunch: Lock After at 30 minutes and Ask at Launch off,
    type the PIN, let the TV sleep a few minutes with the app in front,
    and wake it: the locked picker covers the pages, the log says "locked
    after … s away (slept)", and the phone's session locks too. Home and
    back within a minute, with no sleep, opens the pages as before. The
    return after a sleep was seen only with `-WBTestSleepSeconds` in the
    simulator.
67. **One PIN on the phone unlocks the TV.** Lock the test profile (Lock
    After, or Home and wait). On a paired iPhone, type the PIN on the
    panel's lock screen: the phone and the TV both unlock. Again with the
    TV's pad open for that profile: the pad closes with them.
68. **The pattern on the Siri Remote.** Edit Profile > Set Pattern, 4
    Steps, enter it twice with ring clicks. Lock the profile, then unlock
    it with swipes on the touch surface: each swipe fills one dot however
    long it is, a short or diagonal one fills none, and a click on the ring
    never fills two. Back takes one step off; with none entered it leaves
    the pad. Swipe steps were checked only by unit tests before this run.
    On the iPhone the lock screen shows four arrows for it. Remove the
    pattern afterwards.
69. **Idle tabs and the memory they free.** In private tabs, open a
    YouTube page, test page 46 (`/idle-probe?id=tv`) and a news site, then
    use a fourth tab for six minutes. The log has `Freed … idle tabs'
    engines (unseen for 300 s)` and no memory warning while one tab is in
    use; the first three come back where they were, with Back and Forward.
    A tab left playing a video, or with text typed into a field, comes back
    without loading again. `-WBIdleTabSeconds 30` shortens the wait.
70. **WebGPU on the TV.** Launch with `-WBWebGPU YES` and open test page 45
    (`/webgpu`). The page says whether there is an adapter and "triangle
    drawn" or not; the log's `WebGPU probe:` line says what WebKit had.
    Without the flag the page says `navigator.gpu: missing`.
71. **PDF reader on the TV.** In a private tab, open test page 47 (`/pdf`)
    and a well-known public PDF (a W3C or IETF document). Each opens in the
    reader with its title and "Page 1 of N"; the arrows turn pages at once
    and Select zooms, a swipe moving the zoomed page. A long or scanned
    document: note how long a page takes to draw. Back returns to the
    page, and the link opens again where the reader was. Play/Pause raises
    the toolbar over the reader. `/pdf/broken.pdf`, `zeros.pdf`,
    `no-root.pdf` and the two crafted files, `comment-root.pdf` (`%PDF-1.4`,
    then `%/Root` in a comment) and `comment-catalog.pdf` (a `/Size 1`
    trailer, then `%/Catalog` in a comment), say "Can't Open This PDF" and
    the app stays up (each crashed CoreGraphics in the simulator; PDF.js
    draws in the web content process since 2026-11-15). `truncated.pdf`
    opens. `too-large.pdf` (31 MB) and `many-pages.pdf` (1,001 pages) give
    their toasts. Find on Page from the page menu finds "local test
    document" in `sample.pdf`. Note how much memory the web content process
    takes on a large scanned file (Xcode's Debug Navigator, or the log if
    the process ends).
72. **Text in Pictures on the TV.** Install with agent access, open test
    page 13j (`/vision?kind=canvas`, then `image`, `webgl`, `small`) in a
    normal tab, and run `mise run wb -- vision --width 960` five times on
    each: note the recognize times, the first included, and the footprint
    before, at its peak and after
    ([research](research/2026-11-16-vision-smart-focus.md)). Then turn on
    Settings > Siri Remote > Text in Pictures and on the canvas page press
    Up from All test pages: note how long the highlight takes to reach
    Quit, then Up and Select (the title reads `clicked=High Scores`). Turn
    the setting off again.
73. **Where Left lands in the sidebar.** With a few private tabs open,
    raise the toolbar and press Left along it to Sidebar, then Left
    once more: focus lands on the sidebar's top row (the profile row, or
    the switch with one profile), level with the toolbar, and stops on no
    other row first. On the start page, Left from the first tile of each
    shelf: focus lands on the row at that tile's height. On a page in
    smart focus, walk the highlight to the lower half of the screen and
    press Left at the leading edge: focus lands on the row level with it.
    Note whether that feels like the TV app's sidebar. Select on the
    Sidebar button still opens on the current tab's row, as the TV app
    opens on the section you are in: confirm that does not feel out of
    step.
74. **Siri's skip and seek over page media** (C18,
    [engine](engine.md#siris-skip-and-seek-over-page-media)). In a private
    tab, `/audio?autoplay=1&seeks=1`, the app in front: hold the Siri
    button and say "skip forward 10 seconds", "go back 5 seconds", "skip to
    20 seconds", then "skip forward" alone. Each should move the audio
    (the server log's `audio=seeked&t=…`, the diagnostics log's `Media
    command seekforward: now at …`) and show the position toast. Note what
    Siri answers for each. Then the same on a real video site's playing
    video (one with its own player, as in 22e), and once with the app in
    the background (TV button). Then Control Center (hold the TV button)
    and the iPhone's remote: whether they show skip buttons and whether
    those move the media. If nothing reaches the page, note what Siri said;
    the simulator could not show how Siri picks its player.
75. **Website Language and App Language on the TV**
    ([research](research/2026-11-16-language-settings.md)). In a private
    tab, test page 16l (`/languages`):
    - Both on Automatic: every request and `nav-` entry names the TV's
      language (`en-GB,en;q=0.9` and `en-GB|en-GB` on an English UK TV),
      and the diagnostics log's launch says `Languages: websites en-GB,
      menus en`.
    - Settings > General > Website Language Türkçe, then Quit Web Browser
      Now: the app goes to the Home screen. Open it again: the tabs are
      back, 16l says `tr-TR,tr;q=0.9` everywhere, the menus are English,
      and the log has `Quit Now: everything saved` and no `ended
      unexpectedly`. This is the check that the TV starts WebKit's
      processes after the app's launch call, which the simulator could not
      prove.
    - Website Language back to Automatic, App Language Türkçe, Quit Now,
      open again: the menus are Turkish and 16l names the TV's language.
    - With Apple TV Languages set to English then Türkçe and Website
      Language on Automatic: note whether 16l ever names a second language
      (the simulator sent only the first).

    Put both back on Automatic and Quit Now, and the TV's languages as they
    were.
76. **Find on Page drawn by WebKit on the TV**
    ([engine](engine.md#find-on-page)). In a private tab, test page 12f
    (`/find-watch`): page menu > Find on Page, `wbfindsecret`, then Next
    twice and Done. The page should dim with all three matches left clear
    in a white edge, and the current one in the accent ring; the last, far
    down, moves the bar to the top. Done takes both off.
    `/find-watch/state` on the Mac should gain nothing after the search but
    `scroll`. No dimming at all means the TV's WebKit lacks
    `_countStringMatches:options:maxCount:` (the diagnostics log's `engine`
    line names it). Then once more with Dark Pages on: the matches should
    read as light text on dark inside their edge.
77. **The rule guard's question on the TV**
    ([engine](engine.md#the-advanced-rule-guard),
    docs/bugs/2026-11-16-rule-guard-steered-by-page.md). The first launch
    of a build with storage format 4 over one with 3: where a profile had
    rules the guard stopped, the diagnostics log says `Storage of profile
    <id>: format 3 to 4, migrated`, and nothing else of the profile
    changed (settings, bookmarks, sites with blocking off). Then test page
    36 with the steered rule (`?kind=steered&again=1`, launched with its
    `-WBTestAdvancedRules`) in a normal tab, the TV's owner not using it:
    about 2 s after `promo-hidden` the alert "A block list rule may be
    breaking <the Mac's address>" with Keep Blocking focused. Note how
    the title and message read on the TV and whether the message fits.
    Menu answers Keep Blocking: no reload, and the page's own second load
    gets no question. Quit Now, open the page again, and this time Turn
    Off on This Site: one reload with `promo-shown`; Quit Now and open it
    again: `promo-shown` first, no question. Then the same question
    answered from a paired phone's screen list. Afterwards Reset This Site
    on the page (Website Settings), and remove the test page from History.
78. **Extensions' CSS out of the page's reach on the TV**
    ([engine](engine.md#extensions-css)). In a profile of its own, install
    the WB Styles Extension from test page 23d (`/ext-styles`, the Mac's
    LAN address), then load `/ext-styles?undo=1&next=1`. The boxes should
    read as the row says, and `/ext-styles/state` on the Mac should show
    `leak=0` and `adopted=0` throughout and the same colours after
    `undone`. No inserted colour at all, with an `engine` line naming
    `_removeUserStyleSheet:`, means the TV's WebKit lacks it. Delete the
    profile afterwards.
79. **The cookie answerer's hiding out of the page's reach on the TV**
    ([engine](engine.md#cookie-banners),
    docs/bugs/2026-11-21-cookie-answerer-prehide-visible.md). In a private
    tab, turn blocking off for the test server under This Site (the cookie
    notices list hides the test banner itself), then load test page 12i
    (`/cookie-prehide`, the Mac's LAN address) with Answer Cookie Banners
    on. `/cookie-prehide/state` on the Mac should show `clicked
    choice=reject banner=0 filter=0`, then `shown`, `done` with
    `visible=0`, and no `added` or `removed` of a `STYLE#autoconsent-…`.
    A banner that shows before it is answered (`banner=1`) means the TV's
    WebKit put no sheet in (the simulator's did). Then
    `/cookie-prehide?kind=cosmetic&go=` the same server under the Mac's
    `.local` name (its `/cookie-prehide?kind=none&back=1`, percent-encoded),
    another site: `cosmetic`, then
    `restored display=none`, and no `STYLE#autoconsent-css-rules`. The
    choice ends with the private tab.
80. **A profile switch leaves no sound behind** (under a minute,
    docs/bugs/2026-12-01-profile-switch-old-audio.md). In a private tab,
    play test page 24 (`/audio?autoplay=1`, the Mac's LAN address), then
    open the picker from the sidebar's profile row: the tone stops under
    it. Choose another profile's card and listen: the tone must not come
    back, not even for a moment. Then the same with the switch sent from a
    paired iPhone's Profiles sheet: the tone stops as the other profile
    opens. Afterwards the diagnostics log reads "Old profile's tabs: 0 of N
    web views still in memory 2 s later" after each "Switched to profile".
    Then what a switch leaves (a few minutes more, the same bug, "What is
    left"): in Guest, play `/audio?autoplay=1&session=1` and look at the
    TV's Control Center and a household iPhone's remote: they may show that
    something plays, but not "Secret Song" or "Secret Artist". Switch to
    another profile: the tile goes within a few seconds on both. Still in
    Guest before that, open `/shader-cache?mark=tv1` and read the time it
    shows (the first compile); switch, open the same address in the other
    profile, and the time must be about as long again, not a tenth of it.
    The other profile shows at once; its first page may come a second or
    two later. Do this once more with `/audio?autoplay=1` opened after the
    shader page and before the switch: media kept the process alive until
    2026-12-23. The log reads "WebKit's GPU process ended within N ms of the old
    profile's pages; its shader cache was removed" around "Switched to
    profile"; write down N, which is how long the first page waited. A line
    "still ran" instead means the TV's WebKit kept its GPU process, and what
    it compiled in its memory; a line "was made before WebKit's GPU process"
    is a bug.
    Then a link that comes during a switch: launch in a test profile with
    `-WBTestSlowSwitch 2 -WBTestSwitchLink <test page>` and switch. The page
    opens in the next profile, and after a switch back it is not among the
    first one's tabs
    (docs/bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md).
83. **The native player through the browser's loader** (Check Video
    Streams, [engine](engine.md#video),
    docs/bugs/2026-12-04-playlist-file-addresses.md; about half an hour,
    in a private tab, with Settings > Advanced > Check Video Streams on, the
    default). Each check reads the diagnostics log: every player writes
    `Native player: first picture after N ms, loaded through the browser`.
    a. Test page 1 (`/video`) and 1p (`/playlist-schemes?kind=live`, then
       `?kind=stream-subtitles`): seek forward and back with the clickpad's
       edges and by scrubbing; the picture follows at once. Choose English in
       AVKit's subtitle menu on `stream-subtitles`: "First subtitle line"
       shows. Picture in Picture from the transport bar, then back full
       screen.
    b. `/frame-rate` with Settings > Video and Audio > Match Content on: the
       TV switches to 50 Hz as with item 17b.
    c. `/playlist-schemes?kind=files` and `?kind=data-key`: neither plays,
       and the log names the refused addresses (`file`, `data`). On `files`,
       the log says `not played without the loader`.
    c2. `/playlist-schemes?kind=player-only`: the video plays with no
       alert, the log says `playing without the browser's loader, once`,
       and Check Video Streams is still on in Settings > Advanced.
    d. The film site's sources A and B, YouTube's 360p stream (Play Video on
       a watch page) and a live stream for ten minutes: each plays, seeks
       and keeps playing. Write down the first picture's N for each, then
       turn Check Video Streams off, play the same three again and write
       down N (`loaded by AVFoundation`). A video that plays only with it
       off is a bug in the loader: note the site's kind, not its name, and
       the log's `Native player` lines.
    Turn Check Video Streams back on afterwards.
84. **The TV's own port** ([`remote.md`](remote.md#when-the-server-runs),
    docs/bugs/2026-12-05-same-name-tvs-share-a-page.md; about ten
    minutes). Install the build over one that listened on 47801, with at
    least one phone paired, and open the Phone Remote screen. The address
    under the code shows a port from 20000 to 44999, Settings > Phone
    Remote lists no phone, and the log reads "Phones paired on the old
    shared port forgotten". The phone's old page at :47801 no longer
    answers; scanning the new code pairs it. Relaunch the app: the same
    port, the phone still paired. `wb -- launch --device` still finds the
    app on 47801, and the next normal launch is back on the TV's port with
    the phone still paired. Add the Open on TV Shortcut again and send a
    link with it.
85. **The address, the start page and date fields on the TV** (2026-12-08,
    simulator only; about five minutes). The diagnostics log's engine check
    names no missing `_isRedirect`. Test page 12l with `?s=12`, by the
    Mac's LAN address: until the other site's page shows, the toolbar and
    the pill name the LAN address
    (docs/bugs/2026-12-07-toolbar-names-pending-load.md). Type an address
    that redirects (`http://` to `https://`, say): the toolbar names it at
    once and follows the redirect. Test page 24 with
    `?autoplay=1&report=tv&go=20`, then Home from the phone: the tone stops,
    the start page stays past 20 s, and Back brings the tone back
    (docs/bugs/2026-12-07-start-page-over-live-page.md). Test page 10f with
    `?only=date`: Select opens the prompt with `2027-03-25` as its
    placeholder; type `2027 3 5` on the TV's keyboard and with the iPhone
    keyboard, and the page's `/fields/state` shows `2027-03-05`
    (docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md).
86. **The rest of the Webby fixes on the TV** (2026-12-08, simulator and
    package tests only; about five minutes). Open an http-only site that has
    an icon: its icon shows on the start page and in the tab list
    (docs/bugs/2026-12-07-ats-blocks-own-http-requests.md). Type a LAN
    device's name with its port, such as `nas:5000`: the device's page
    opens, not a search. With a normal tab and two private tabs open, close
    the private tab on screen: the other private tab shows; New Tab on the
    toolbar from it opens a private tab
    (docs/bugs/2026-12-07-close-tab-switches-side.md,
    docs/bugs/2026-12-08-new-tab-from-private-opens-normal.md). History
    shows a weekday on rows from the last week and a date on older ones.
    Settings > Privacy shows Clear History & Website Data, and its alert
    fits the screen. A favourite whose tile showed a letter shows its icon
    on the Top Shelf after the next publish.
87. **The player's recovery ladder** (2026-12-13, simulator only; about
    twenty minutes; [engine.md](engine.md#video), Recovery ladder). Each
    check reads the log's `Native player: failure (…); next step …` lines.
    a. A film in the native player: turn the router's Wi-Fi off for 30 s,
       then on. The player waits and plays on from where it stopped
       (`playing on from N s after the network came back`). Repeat with
       90 s: it still plays on (the wait runs up to 120 s).
    b. A film site whose segment addresses are signed: pause for 15
       minutes, then play. It plays on after `reloadFromRoot` or
       `freshLink`; write down the `fresh address from the page after N ms`
       figure. The simulator's small test page took 337 ms; a real page
       may take seconds, and the film should not show the page meanwhile.
    c. A live stream: pause from the transport bar for two minutes, then
       play. The log says `the live window moved on`, and the picture is
       live, not two minutes old. The simulator's remote could not pause a
       live item, so this has run only through a test flag.
    d. A site with FairPlay video (a paid streaming service's web player):
       Play Video and When You Start a Video leave it in the page, which
       plays it, and the log says `protected (EME)`.
    e. An MKV file (test server `/faults?mode=codec`): Can't Play This
       Video says "Apple TV can't play this video's format." Play in the
       Page closes the player and the page's player tries it.
    f. Page 1p's `player-only` again, as in item 83c2: no Play Without
       Checking anywhere, and the video plays.
88. **A player frame's wrapper and subtitles the page fetched**
    (2026-12-16; about ten minutes; [engine.md](engine.md#video)). In a
    private tab, with the test server reachable from the TV:
    a. Test page `/wrapped-player?decoy=1`: press Full screen. The native
       player opens with the frame's film and its English line ("First
       subtitle line"), not the small muted video above. Menu goes back
       to the page. The log says `Page full screen on a frame's wrapper:
       took the video of a frame inside`.
    b. Test page `/fetched-subtitles`, then `?framed=1&via=xhr&file=srt`:
       Play Video. The player starts with the page's line ("Fetched line
       one", or "Fetched SubRip line"), and the Subtitles menu lists one
       Subtitles entry, no thumbnails file. The log says `the page
       fetched 1 subtitle file(s); 1 offered`.
    c. A film site whose embedded player draws its own subtitles, with
       Full Screen Like an iPhone on: start the film from the site's play
       button. The Subtitles menu lists the site's language once. Then
       This Site > Full Screen Like an iPhone > Off, reload, start again:
       the subtitles still show, now as a fetched file. Put the setting
       back.
    d. The same film site with When You Start a Video set to Open the
       Native Player: start the film from the site's play button. The
       player opens at once, and its subtitles show without the Subtitles
       menu; the log says `page subtitle track(s), starts on one: shown
       on begin`. After Off was picked in the player for another video,
       it opens without them and the log says `starts off: remembered
       Off`: a remembered Off stays off (owner, 2026-12-17).

89. **Select held in the native player** (2026-12-17; about five
    minutes; [remote-controls.md](remote-controls.md#in-the-native-player)).
    In a private tab, test page 1 (`/video`): Play Video, and wait until
    the transport bar has gone.
    a. Hold the clickpad's centre for about 3 s (from `atv.py`:
       `key:select:hold:3`). The video plays at
       double speed with a "2×" badge in the top corner; let go and it
       plays on at normal speed with the badge gone. The log says
       `Native player: 2× while Select is held` and `Select let go, back
       to 1×`.
    b. A short click still does what AVKit does (pause, with the
       transport bar). A hold while the bar shows or the video is paused
       does not speed it up.
    c. The speed menu at 1.5×, then a hold: back to 1.5× at the release.
       Put the speed back.
    d. Holding on the clickpad's left or right edge still scans as AVKit
       does; only the centre holds for 2×.
90. **A sign-in pop-up answers the page that opened it** (2026-12-17;
    about ten minutes; [engine.md](engine.md#page-scripts), New windows).
    A person does this with their own account; agents enter no
    credentials and create no accounts.
    a. Test page 10d (`/popup-window?other=1`), then `?kind=blank&other=1`:
       Select on Sign in. A new tab shows "Answered the opener", closes a
       second later, and the page that opened it is back on screen. The
       server's `/popup-window/state` lists `opened` with
       `returned=object`, `message` with `data=signed-in` and
       `fromWindow=true`, `closed`, and `visible` last.
    b. On a site that offers "Sign in with Google" (or Apple, or another
       provider) in a pop-up: choose it, sign in in the new tab, and
       note whether the window closes by itself and the site shows you
       signed in without a reload. Note the site (in private notes, not
       here) and what happened if it stalls.
    c. The same button again, then Back on the window's first page before
       signing in: the window's tab closes, the site is on screen, and
       the site says the sign-in was cancelled or offers it again.
    d. In a private tab: the window is private too (the tab shows the
       private look) and after it closes no history entry remains.
91. **Block Malware & Phishing Sites** (2026-12-17, simulator only; about
    ten minutes; [engine.md](engine.md#block-malware--phishing-sites)).
    a. After installing the build, the log's first refresh fetches
       `urlhaus-1` and `curben-phishing` and converts and compiles the
       `badware` group (`Converted block list group badware …`, then its
       compile). Note both times: the estimate is 2.9 to 4.0 s for the
       compile, and the comparison's runner-up (the phishing list's
       domain-only build, a third of the rules) is the answer if it is
       much more.
    b. Settings > General > Ad Blocking shows the switch on. Turn it off:
       the three lists under Malware and Scams go off, the others stay.
       Turn it on again.
    c. In a private tab, open a host from the day's phishing list (from
       `Caches/Blocklists/lists/curben-phishing.txt`, never typed into a
       normal tab): the blocked page leads with "This website is on a
       list of sites that spread malware, steal passwords or cheat
       people." Go Back.

92. **AdGuard Popup Blocker's own buttons** (2026-12-17; about ten
    minutes). Turn on Settings > General > Userscripts > AdGuard Popup
    Blocker. In a private tab, test page 21 (`/popups?hijack=1`): click
    the text in the middle, and the blocker's notice shows at the top
    right (`popups-hijack-returned=object` in the server log). It folds
    away after 10 s unless the pointer rests on it.
    a. Reach its controls with the remote: smart focus (hold Select to
       leave the pointer, then Up, Right, Down) and the pointer.
    b. Continue Blocking: the notice goes. The close button folds it to
       the shield; the shield opens it again.
    c. Options > Show `<address>`: the blocked window opens as a new tab.
    d. Options > Allow popups for `<host>`: "Settings saved"; after a
       reload a click opens one tab (`popups-hijack-returned=null`), and
       again after a relaunch (a normal tab; remove the site afterwards).
    e. Options > Don't show this message: the next click is blocked with
       no notice. Options > Manage preferences opens AdGuard's options
       page in a new tab.
    Turn Popup Blocker off again.

93. **A form that posts into a new window** (2026-12-17; about ten
    minutes; [engine.md](engine.md#page-scripts), New windows). Use a
    private tab.
    a. Test page 10e (`/popup-form`): Select on Pay. A new tab opens and
       reads "Received POST item=remote-batteries&qty=2". The server's
       `/popup-form/state` lists `request` with `method=POST` and
       `child` with `opener=null`. Back on the new tab's first page
       closes it and the Pay page shows again.
    b. `/popup-form?rel=opener`, then `/popup-form?target=shop`: the same
       text, and the state adds `opener=object` and `message` with
       `data=posted`.
    c. `/popup-form?rel=noreferrer`: the same text; the state's `request`
       has an empty `referer` and `opener=null`.
    d. If you know a small shop whose "Add to Cart" button opens the
       payment provider's cart in a new tab: press it and note whether
       the cart shows the item (it showed an empty cart or the
       provider's home page before). Note the shop in private notes, not
       here. Close the cart tab without paying.
94. **The search screen during the first launch's block lists**
    (2026-12-17, simulator only; about five minutes;
    [bug](bugs/2026-12-17-search-screen-blank-at-first-launch.md)). Needs
    a fresh install, so use a build you can put back afterwards.
    a. Delete the app, install it, open it. Within 30 s, Up to the
       address field and Select. Note the seconds until the keyboard
       shows. The diagnostics log's "Converting block list group" lines
       say whether the lists were still being made.
    b. Once the log says "Block lists ready" for the last time, Back,
       then Select on the address field again and note the seconds. The
       simulator, on a loaded Mac, took one to three seconds both ways
       with the app idle; more than a second on the TV is worth a new
       bug.
95. **Long seeks on the film site's source B** (2026-12-17; about twenty
    minutes; docs/bugs/2026-12-05-film-source-stalls-after-seek.md). A
    private tab, Check Video Streams on, the app launched with
    `-WBMediaAddressLog YES`.
    a. Test page 1i (`/iframe-seek`; its first load starts a two-minute
       render, so open it once and wait):
       from the phone remote, skip +600 and -300, then seek to 3000,
       1000 and 3300. Each plays on within a few seconds, and the log has
       no `Native player loader: the same` line.
    b. Source B, the same seeks as in 83d, three times over. Note each
       freeze and whether the player came back by itself. Read the log:
       a loop now shows as `the same segment asked for more than 10 times
       in a second`, then one line with its count. Note those lines and
       the address log's segments around them (by name, no host).
    c. Turn Check Video Streams off and repeat b. A freeze here leaves no
       guard line: note it as AVFoundation's own.
    Since 2026-12-18 source B's stream is a `.txt` master on one of
    source A's numbered media hosts, with `.jpg` segments over five hosts
    ([bug](bugs/2026-12-18-play-video-clicks-the-icon-container.md)): page
    1i still copies the old shape, so b says more about the site than a.
96. **The page-world proxies and a web component's film in Now Playing**
    (2026-12-18, simulator only; about ten minutes;
    docs/bugs/2026-11-21-video-bridge-names-identify-browser.md,
    docs/bugs/2026-12-18-now-playing-misses-shadow-root-videos.md).
    a. Test page 12h (`/browser-names?video=1`): `source=[]`, and
       `replaced` lists the shim's eight functions as before. Select on its
       video opens the native player; Menu brings the page back.
    b. Test page `/shadow-video?kind=closed`: Select plays the film in the
       native player; Menu, then Play/Pause on the remote pauses and plays
       the film in the page, and Control Center's Now Playing shows the
       page while it plays. The phone remote's Now Playing shows the film
       and its Play/Pause works. The TV stays awake through a minute of it.
97. **Play Video on the film site's source B, film not started**
    (2026-12-18, simulator only; about five minutes;
    [bug](bugs/2026-12-18-play-video-clicks-the-icon-container.md)). A
    private tab.
    a. Open the film page, choose source B and Select on the cover, so
       the player shows its big play icon. Without starting the film,
       Play Video in the toolbar. The native player opens on the film
       within ten seconds; the log has `Clicked the video's play control
       for a source`, then `Native player request`.
    b. Test page 2c with `?kind=nested`: Play Video opens the clip in the
       native player.
98. **Why a video stays with the site, and Play Stream Address**
    (2026-12-18, simulator only; about ten minutes; C22).
    a. On a page whose video is protected (a streaming service's free
       trailer page, signed out), make the page's player full screen
       with its own button. A toast says `This video is protected, so
       only the site's player can play it.`, readable from the couch,
       and the site's player keeps playing.
    b. On the test server's index page, from the phone's Media tab,
       paste the server's `/test.mp4` address into Play Stream Address and
       Play in the TV's Player. The TV's player opens it within a few
       seconds; Back closes it and the page is as it was.
    c. The same with an address that is not one (`hello`): the button
       stays off. Note how long the paste takes with the phone's
       keyboard on the TV's network.
99. **Visit This Website Anyway** (2026-12-18, simulator only; about ten
    minutes; [engine.md](engine.md#visit-this-website-anyway)). Start the
    test server on the Mac (its self-signed port is one above the http
    one). Never use a real device of the home network for this.
    a. In a normal tab, open `https://<mac-lan-ip>:<https-port>/cert-visit`.
       "This Connection Is Not Secure" shows with Go Back focused and
       Show Details. Show Details, then Visit This Website Anyway (Go Back
       focused again): the page opens and reads "Reported.", and the
       toolbar shows the warning sign with Not Secure. Note whether the
       Siri Remote's clickpad makes either press easy to make by mistake.
    b. The same address in a private tab: Go Back only.
    c. Settings > Privacy > Clear History & Website Data, then reload the
       page in the normal tab: the screen asks again (the app ends
       WebKit's network process for this). Note it if the page loads
       instead.
    d. Quit the app from the app switcher and open the address again: the
       screen asks again.
100. **Video Streams** (2026-12-18, simulator only; about ten minutes;
    C20). A private tab.
    a. Test page `/stream-choice` from the Mac's test server: once it
       says `ready=1`, open the page menu. Video Streams is above Zoom;
       its sheet opens within four seconds and lists the film
       (`1:30:00 · 720p`) above the trailer (`2:00`), with no 30-second
       pre-roll. The rows read from the couch. Pick the film: the
       native player plays it.
    b. On the same page, Play Video: the pre-roll plays. Pause and open
       Video Streams in the transport bar: the pre-roll's row says
       `Playing now`. Pick the film: the player closes and opens again on
       the film, with no sound from the page in between.
    c. On the film site, a film with an ad before it: Video Streams in
       the page menu while the ad plays. Note whether the film is the
       first row, how long the sheet takes, and whether the film plays
       from its start.
101. **Page players' subtitle lists and Skip Intro in a player frame**
    (2026-12-18, simulator only; about fifteen minutes;
    [engine.md](engine.md#video), "Caption lists of page players";
    [The page menu](engine.md#the-page-menu)). In a private tab, with
    the test server reachable from the TV:
    a. Test page 2s (`/player-captions?player=jw&framed=1`), then
       `player=videojs` and `player=playerjs`: Play Video. The player
       starts on Türkçe ("Turkish player line"), and its Subtitles menu
       lists English and Türkçe once each; English shows "English player
       line". The log says `the page's player (jw) lists 2 subtitle
       file(s); 2 offered`.
    b. The film site, with Full Screen Like an iPhone on: start a film
       with Turkish and English subtitles from the site's play button.
       The Subtitles menu lists both languages once, by the site's names,
       and English shows its lines. Note what the log says after
       `the page's player`; if it lists nothing, the site's player is not
       a JW Player the reader finds.
    c. Test page 2l with `?framed=1`: open the page menu. Skip Intro and
       Next Episode are offered, no Skip Ad; Skip Intro reports
       `pressed=frame-intro`.
    d. An episode on the film site at its intro, or at its end screen:
       open the page menu. Skip Intro or Next Episode is offered when the
       site's player shows one, and pressing it skips (with Trusted
       Clicks on, then off in Settings > Siri Remote; put it back).
102. **Pointer Mode Keyboard** (2026-12-18, simulator only; about ten
     minutes; [remote-controls.md](remote-controls.md#keyboard-mode)).
     Test page 52 (`/keys?focus=button`), then a site with its own TV
     layout. This Site > Pointer Mode > Keyboard.
     a. Each arrow lists one keydown and one keyup. Hold Down for 2 s:
        note how fast the keydowns come and whether the page runs on
        after the release (it must not).
     b. Swipe slowly and quickly: each 260 touch points is one arrow. Note
        whether that is too much or too little travel for a TV layout.
     c. Select: an Enter that clicks the focused button. Play/Pause
        raises the toolbar, Back works, a held Select brings the pointer
        with a toast, and the next page of the site is in Keyboard again.
     d. On the TV layout site: move around its grid with the arrows and
        open an item with Select. Note the site's kind (no name) and
        whether it needed trusted keys (Trusted Clicks on) to react.
103. **Hide Pointer When Idle** (2026-12-18, simulator only; about five
     minutes; [remote-controls.md](remote-controls.md#pointer-auto-hide)).
     Test page 52 (`/keys`), Pointer Mode Pointer, the setting on.
     a. Leave the remote for 5 s: the pointer fades out over about half a
        second. Note whether 5 s feels too short while reading a page.
     b. Press Select: the pointer comes back and the button's count stays
        the same; the next Select clicks it. The log says `Select brought
        the faded pointer back, no click`.
     c. Fade it again, then touch the clickpad: it comes back as the
        thumb moves. Open the page menu and wait 10 s: no fade under it.
104. **Third-Party Requests** (2026-12-18, simulator only; about fifteen
     minutes; [engine.md](engine.md#third-party-requests)). Launch once
     with `-WBThirdPartyProbe YES` after the block lists are ready.
     a. The log's `Third-party probe:` lines give the compile time of one
        site's list, of the video preset with ten hosts, and of one list
        for 1, 100 and 1,000 sites. Note them; the simulator's are in the
        candidate file (C26). More than 100 ms for one site's list is
        worth a note, since a navigation waits up to 2 s for it.
     b. Test page `/third-party` on the Mac's address. This Site > Third-
        Party Requests > Block: after the panel closes the page shows
        `blocked` for the picture, script, fetch and playlist from the
        Mac's other name. Hosts lists that name; switch it on, and after
        the reload all four show `ok`.
     c. Block, Allow Video: the playlist shows `ok`, the rest `blocked`.
     d. On a video site the owner uses, Block, Allow Video over a playing
        video: note the hosts it added, whether the video plays after the
        reload, and what Hosts lists as blocked. Note the site in private
        notes, not here.
105. **Allowed Websites Only** (2026-12-18, simulator only; about ten
     minutes; [engine.md](engine.md#allowed-websites)). In a test profile
     with a PIN, with a PIN on the owner profile too.
     a. Settings > Privacy: add `example.com` to Allowed Websites, turn the
        switch on. A favourite on another site shows "This Website Isn't
        Allowed" with Go Back and Edit Address; `www.example.com` opens.
     b. Typing a search shows the same screen; with the engine's host on
        the list it searches.
     c. A private tab follows the same list.
     d. The footer names the owner profile. Turn the switch off: the
        owner's PIN pad asks, titled "Change Allowed Websites". The test
        profile's own PIN is refused and leaves it on; the owner's turns
        it off.
     e. From the phone, Open of a site not on the list: the TV shows the
        blocked screen. On the phone's Settings page, turning the switch
        off asks for the PIN on the phone. Turn it off and delete the
        test profile.
106. **Favourites as apps** (2026-12-18, simulator only; about ten
     minutes; DESIGN.md, When the toolbar shows). With a site that has a
     TV layout among the favourites.
     a. Hold Select on its start page tile: Always Open as App (a toast
        says it), then Select on the tile. The page fills the screen, no pill while it loads. The
        site's own menus at its edges answer Up and Left; the sidebar
        does not open.
     b. Back on the app's first page brings the toolbar; Back again
        leaves the app. Play/Pause brings the toolbar from any page of it.
     c. Open another favourite, then the app again: its tab comes back
        where it was, without a reload.
     d. A sign-in on another site inside the app shows the pill with that
        site's name; back on the app's site the pill goes.
     e. Settings > Tabs > On Launch lists the app by its tile's name.
        Choose it, quit the app from the app switcher and open it: the app
        is in front, the other tabs are still there.
     f. With the Top Shelf showing favourites, the app's tile there opens it
        as the app. On the phone, Edit on the favourite shows Always
        Open as App on; turn it off and the tile opens a normal tab again.
107. **Leave This Site** (2026-12-18, simulator only; about five minutes;
     [engine.md](engine.md#tab-history)). A fresh profile, a page on one
     site, then a single-page site the owner uses (a video site's views).
     a. Open four or five views on the single-page site, then press Back
        once: the hint "To leave this site at once, hold Select on Back in
        the toolbar, then Leave This Site" shows once; Back again does not
        show it.
     b. Hold Select on the toolbar's Back: Tab History shows Leave This
        Site beside its search field. Select it: the page from the first
        site opens, and Back from there leaves the tab's history as Tab
        History drew it.
     c. On a site where one Back already leaves, Tab History shows no
        Leave This Site. From the phone, a held Back opens Tab History and
        the screen list names Leave This Site without the site.
108. **Links into the app** (2026-12-18, simulator only; about five
     minutes; [README](../README.md#links-into-the-app)). From the Mac,
     `xcrun devicectl device process launch --device <the TV>
     --payload-url "<link>" "$(scripts/bundle-id.sh)"`, or a launcher that
     opens URLs.
     a. `appletvbrowser://search?q=weather%20today`: a search with the
        profile's engine, in the start page's tab or a new tab.
     b. `appletvbrowser://open?url=https%3A%2F%2Fexample.com%2F`: the page
        opens. With the profile picker up, both wait for the profile chosen
        and its PIN.
     c. `appletvbrowser://search?q=` opens nothing.
109. **Mouse mode and the round trip** (2026-12-18, simulator only; about
     ten minutes; [remote.md](remote.md#the-panel)). The panel in Safari,
     Chrome and Firefox on a Mac, and on a phone, on the home network.
     a. On the Mac, the pad's hint names the mouse. Moving over the pad
        moves the TV's pointer; a click clicks; the wheel scrolls a page;
        a trackpad's two-finger scroll does too.
     b. Capture Mouse: the browser's own lock notice shows, the Mac's
        pointer stops, long moves reach the screen's far edge. Esc lets
        go and Capture Mouse comes back. Note any browser that refuses.
     c. Move the mouse in fast circles for ten seconds: the pointer
        follows with no jumps, and the TV's log has no `message rate`.
     d. This phone > Connection: "Home network · N ms" over the TV's own
        page, "Protected connection · N ms" over the Home Screen copy.
        Note N for both, near the router and two rooms away; the row
        shows no address.
110. **Dictated addresses** (2026-12-18, simulator only; about ten minutes;
     [engine.md](engine.md#the-search-screen), C8). In a private tab, open
     the search screen.
     a. Hold the microphone and say "example dot com". Note exactly what
        tvOS 27 writes in the field (capitals, spaces, a full stop, "dot"
        or ".", Voice Control tokens such as `\dot` or `w\letter`). The first row says "Go to example.com", and Return opens
        it.
     b. The same for "w w w dot example dot com" and "hacker news dot
        com". Note what the field holds; the row says the address.
     c. With Siri set to Turkish, "example nokta com": the row says "Go to
        example.com".
     d. Dictate a search ("weather in Istanbul"): the row searches for the
        words. Then type an address by key and fix one letter: the row
        shows it as typed.
     e. From the iPhone's keyboard notification, dictate "example dot com"
        into the field: note what arrives, and whether the row says Go to.
111. **Show Remote Presses** (2026-12-18, simulator only; about ten
     minutes; [remote-controls.md](remote-controls.md#show-remote-presses)).
     Settings > Advanced > Show Remote Presses on, then a screen recording
     of the TV from a Mac (QuickTime, the TV as the camera).
     a. Each of Up, Down, Left, Right, Select, Back and Play/Pause lights
        its own button once, over a page, Settings, a sheet and the native
        player. Held Select and held Back get the thicker outline.
     b. A finger on the clickpad shows a dot that follows it and leaves
        when the finger lifts; a swipe that scrolls a page still scrolls.
     c. TV, Siri and volume stay dark and do what they always do.
     d. Focus moves and pages respond exactly as with the switch off; the
        drawing is legible over a white page and a black one.
     e. A private tab's cover (leave the app with a private tab open)
        hides the drawing too.
112. **Reader's serif face and Latest from This Site** (2026-12-18,
     simulator only; about ten minutes;
     [engine.md](engine.md#reader)).
     a. In Reader, Theme > Serif sets the article in a serif face at
        three metres, and System puts the app's face back. Read Aloud's
        mark still lines up with the text.
     b. On a blog that advertises a feed (most WordPress sites do), the
        page menu offers Latest from This Site with the feed's name. The
        list shows titles, dates and summaries; smart focus walks the
        titles, and Select opens the article.
     c. A site whose feed lives on another site (a feed service's
        domain) offers nothing.
113. **A phone that lost its storage pairs in its old place** (2026-12-18,
     simulator WKWebView only; about ten minutes;
     [remote.md](remote.md#pairing), step 8). A test iPhone in Safari, not
     the everyday phone.
     a. Pair it by scanning the code. Settings > Phone Remote lists it
        once; give it a name on the TV.
     b. On the phone, Settings > Apps > Safari > Advanced > Website Data:
        the TV's name or address is listed. Close the tab.
     c. Clear only the page's storage: open the TV's page again, then in
        Safari's Web Inspector from a Mac run `localStorage.clear()`, or
        wait for Safari to do it. Reload: the page asks for a scan.
     d. Scan the code: it pairs, and the TV still lists the phone once,
        under the name from a. The diagnostics log says "its old entry
        replaced".
     e. Clear History and Website Data on the phone, scan again: the TV
        lists it twice now (the cookie went too). Remove the old row.
114. **Magnifier** (2026-12-18, simulator only; about ten minutes;
     [remote-controls.md](remote-controls.md#magnifier), C6). In a private
     tab, on a page with small links (Hacker News' vote arrows, row 44 of
     the test pages), with Pointer Mode Pointer.
     a. Page menu > Magnifier: the lens shows above the pointer, the page
        at 2× and legible from the sofa, the ring in its middle. Note
        whether the text in it is sharp or blurred on this TV, and the
        TV's resolution (Settings > Video and Audio).
     b. Swipe: the pointer moves at half speed and the lens follows
        without lag or flicker. Move it to each corner and edge: the lens
        stays on screen and never covers the target.
     c. Put the ring on a vote arrow and Select: that arrow is pressed,
        not its neighbour.
     d. Back closes the lens and stays on the page; the pointer is back
        at full speed. Turn it on again and close it from the page menu.
     e. With a video playing in the page, the lens shows it moving, about
        ten times a second. Afterwards, the diagnostics log's "Magnifier
        off" line: note the snapshots' average and slowest times.
115. **A game controller on a page** (2026-12-18, simulator only, with a
     made-up controller; about fifteen minutes;
     [remote-controls.md](remote-controls.md#game-controllers)). Pair an
     Xbox or DualSense controller with the TV (Settings > Remotes and
     Devices). Then open test page 54 (`/gamepad`).
     a. The left stick moves the pointer, slowly at a small push, fast
        at a full one; a released stick leaves it still, also after a
        minute (no drift). The right stick scrolls a long page.
     b. A clicks under the pointer; a held A opens the link menu over a
        link. B goes back. The d-pad moves the pointer as the remote's
        arrows do. Note in the log whether a press of A ever reaches the
        app as anything but Select, and whether a lean of the left stick
        logs a dropped arrow.
     c. X opens a new tab without raising the toolbar; Y opens Tab
        History; LB and RB step through the tabs; LT and RT zoom. Note
        which of X and Y logs `Dropped tvOS's playPause copy`.
     d. In a menu, Settings and the start page the pad moves focus as the
        remote does, and the sticks and X, Y do nothing.
     e. A site in Keyboard mode: the left stick sends arrow keys.
        Smart focus: the stick switches the page to the pointer.
116. **A page game gets the controller** (2026-12-18, simulator only;
     about ten minutes; [engine.md](engine.md#gamepad-api)). The same
     controller.
     a. Connect it with the app open. The log says `Game controller
        connected` and whether WebKit's own path is `open` or `closed`;
        expected `closed`. Open test page 12h (`/browser-names`) before
        touching the pad: `replaced` has no `getGamepads`. Push a stick:
        the log says `Game controller in use`.
     b. Test page 54 with `?poll=1`: after a press of A it lists one pad,
        `mapping` standard, named after the controller; the axes follow
        both sticks. The stick leaves the pointer where it was, and B
        stays on the page.
     c. A browser game that takes a controller (any HTML5 game listing
        "gamepad support") plays with it. Leave the game's tab: within
        a second of the game stopping its reads, the stick moves the
        pointer again.
     d. Turn the controller off: the page's list empties. The Siri
        Remote's Back and Select work throughout.

117. **The first page opens at the page zoom** (2026-12-18, simulator only;
     about five minutes;
     [`2026-12-18-first-page-parsed-at-100.md`](bugs/2026-12-18-first-page-parsed-at-100.md)).
     Default Page Zoom at 175%.
     a. In a new private tab, open a site with a phone layout (Wikipedia,
        BBC News): its first frame already shows the layout it keeps. It
        never shows a wide layout that then shrinks or jumps.
     b. This step needs a normal tab, since private tabs are not restored.
        Open the same site in a new normal tab, quit the app from the app
        switcher (On Launch: Restore Tabs) and open it again: the restored
        page shows the same layout from its first frame. Close that tab
        afterwards.

118. **A page of another site opens at its own zoom** (2026-12-18, simulator
     only; about five minutes;
     [`2026-12-18-cross-site-navigation-parsed-at-old-zoom.md`](bugs/2026-12-18-cross-site-navigation-parsed-at-old-zoom.md)).
     In a private tab, so the zoom stays out of the owner's list.
     a. On Wikipedia, set This Site > Zoom to 300%. Its articles switch to
        the phone layout.
     b. From an article, follow a link to another site with a phone layout
        (BBC News): its first frame shows the layout for 175% and keeps it.
        It never shows Wikipedia's narrow phone layout first.
     c. Back: the article shows the phone layout from its first frame.
        Forward: BBC News shows the 175% layout again.
     d. Type a Wikipedia address in the toolbar from BBC News: the article
        opens in the phone layout.

119. **JSON and text answers** (2026-12-18, simulator only; about ten
     minutes; [engine.md](engine.md#json-and-text)). Test page 56 over
     the Mac's address, in a private tab.
     a. `data.json` opens as a tree of four rows under Tree, Pretty and
        Raw, readable from the sofa at the default page zoom. Down walks
        the rows; Select opens `items`, and Show More at its end draws
        the next 100. Pretty and Raw show the whole answer, wrapped.
     b. `large.json` (20 MB): the page shows wrapped text with the note
        within a few seconds, and the toolbar, Back and the sidebar
        answer meanwhile. The log line `Text viewer on …: too-large`
        follows.
     c. `notes.txt` reads as prose in the system font; `server.log`
        stays monospace. Both wrap without a sideways scroll.
     d. On a JSON page: Back, Reload, the address bar, Send to Phone
        (the phone gets the address) and Find on Page in Raw work as on
        any page.

120. **Skip Sponsored Segments** (2026-12-18, simulator only; about ten
     minutes;
     [`2026-12-18-sponsorblock.md`](roadmap/done/2026-12-18-sponsorblock.md)).
     In a private tab, with Settings > General > Skip Sponsored Segments
     on (the default):
     a. Open a YouTube video that SponsorBlock lists with a sponsor read
        (a tech or science channel's recent video usually has one) and
        play it in the native player with Play Video. When playback
        reaches the read, it jumps past it: Undo Skip shows at the bottom
        right and "Skipped: Sponsor" at the top right, both for about
        8 s. The log says `SponsorBlock: skipped sponsor from …`.
     b. Choose Undo Skip: the video goes back to the read's start and
        plays it to the end without skipping again.
     c. Scrub with the transport bar into the middle of another marked
        part, or the same one after closing and opening the player: it
        plays.
     d. Turn Skip Sponsored Segments off and play the same video: nothing
        is skipped, and the log has no `SponsorBlock` line. Put the switch
        back.
     e. The page's own player is item 122.

121. **DASH films** (2026-12-22, simulator only; about ten minutes;
     [`2026-12-22-dash-films.md`](roadmap/done/2026-12-22-dash-films.md)).
     In a private tab, with Play Stream Address from the phone:
     a. `https://dash.akamaized.net/akamai/bbb_30fps/bbb_30fps.mpd`: it
        plays with sound, and the picture reaches 1080p or 4K within a
        minute. Note `first picture after … ms` from the log; the
        simulator's is in the done entry.
     b. Scrub to the middle, then back near the start: picture and sound
        return within a few seconds and stay in step.
     c. `https://media.axprod.net/TestVectors/H265/clear_cmaf_1080p_h265/manifest.mpd`
        (HEVC): it plays; the subtitle menu offers English, French and
        German, and the audio menu three tracks. With Match Content on,
        the TV switches to 24 Hz.
     d. `https://livesim2.dashif.org/vod/testpic_2s/cea608.mpd`: choose the
        captions; they show.
     e. `https://media.axprod.net/TestVectors/Dash/protected_dash_1080p_h264_singlekey/manifest.mpd`:
        no player opens, and a line says the video is protected.
     f. (2026-12-23) Test page `/dash?kind=ttml` over the Mac's address: a
        line says the subtitles cannot be shown. Seek to near the end: the
        film ends and the player closes, with no still picture before it
        ([bug](bugs/2026-12-23-film-stands-still-before-its-end.md)).

122. **Skip Sponsored Segments in the page's player** (2026-12-22, simulator
     only; about ten minutes;
     [`2026-12-22-sponsorblock-in-page.md`](roadmap/done/2026-12-22-sponsorblock-in-page.md)).
     In a private tab, with Skip Sponsored Segments on and When You Start a
     Video on Play in the Page (the default):
     a. Play a YouTube video that SponsorBlock lists with a sponsor read,
        in YouTube's own player. At the read the picture jumps past it, and
        a toast says "Skipped: Sponsor" and "Undo Skip is in the toolbar"
        for 6 s. The log says `SponsorBlock: skipped sponsor in the page
        from …`.
     b. While the toast shows, press Play/Pause once: the video pauses, as
        without the toast. Press it again to play.
     c. Within 30 s of a skip press Play/Pause twice: the toolbar comes up
        with Undo Skip in the address field, where Play Video is. Choose
        it: the read plays from its start and is not skipped again. Note
        whether 30 s is long enough to get there.
     d. If an ad plays before or in the middle of a video, it plays as it
        does with the switch off, and the read after it is still skipped.
     e. Choose another video from the list under the player: its own read
        is skipped, and nothing is skipped where the first video had one.
     f. Open a page of another site with a YouTube embed of a video with a
        sponsor read and play it: a and c hold there too.
     g. A video whose sponsor read runs to its end, in the native player:
        a still picture stays with Undo Skip for about 8 s, with no sound,
        then the last second plays and the player closes. Again, and choose
        Undo Skip: the read plays and the player closes after it.
     h. The same video in the page: the picture waits about 6 s with the
        toast, then the video ends and YouTube's next one starts. Again,
        and press Play/Pause twice while it waits: the toolbar comes up,
        the video waits on, and Undo Skip plays the read. Note what one
        Play/Pause press does while it waits.

124. **The lists' tracking parameters** (2026-12-22, simulator only; about
     five minutes;
     [`2026-12-22-removeparam-rules.md`](roadmap/done/2026-12-22-removeparam-rules.md)).
     In a private tab, after the log's `Advanced rules ready` line, which
     should count about 200 `$removeparam` rules:
     a. Open `https://example.com/?ysclid=1&keep=2` from the phone or by deep
        link: the address bar shows `?keep=2` alone.
     b. Pause Blocking for the site and open it again: `ysclid` stays. Turn
        blocking back on.
     c. Open a page from a newsletter or a social app's link (Send to TV) and
        use it for a minute: it loads and works as before.
     d. Note the seconds in the `Advanced rules ready` line on the first
        launch and on the next one, against the build before.

125. **A window is named only for its own page** (2026-12-22, simulator
     only; about five minutes;
     [`2026-12-22-window-names-uncommitted-address.md`](bugs/2026-12-22-window-names-uncommitted-address.md)).
     In a private tab:
     a. Test page 62 (`/window-name?tls=1`, then `?kind=hang` and
        `?kind=moved`): select Open, then raise the toolbar. The page reads
        "Written by the opener"; the toolbar and the pill say
        `about:blank`, not secure, and never the server's other name.
     b. Test page 10d (`/popup-window?other=1`): the window still answers
        its opener and closes.
     c. The owner, on a site with "Sign in with ..." in a window: the
        window says `about:blank` for a moment, then the provider's name
        with its lock before anything is typed. Note how long the moment
        lasts, and whether it disturbs.

126. **The fixes of the 2026-12-22 review** (2026-12-22, simulator and Mac
     only; about ten minutes;
     [`2026-12-22-review-1222-lows.md`](roadmap/done/2026-12-22-review-1222-lows.md)).
     In a private tab.
     a. On a video site, This Site > Third-Party Requests > Block, Allow
        Video: its video still plays. A player whose stream is named only
        in an address's query needs its host allowed under Hosts now; note
        the site if one does.
     b. Play a long film from a page in the native player with Check Video
        Streams on (the default): it starts as quickly as before, and the
        log has no `a playlist could not be read (tooLong)`.
     c. With an extension that is on in private tabs, close the last
        private tab and open a new one on the same site: the extension
        works, and starts there without what it had kept from the tab
        before.

123. **Find, Collapse All and the switch in the JSON viewer** (2026-12-23,
     simulator only; about ten minutes;
     [engine.md](engine.md#json-and-text)). Test page 56 over the Mac's
     address, in a private tab.
     a. `small.json` opens with all eight rows on screen. Right to
        Collapse All and Select: three rows are left.
     b. `data.json`, Tree: Find on Page for `item 183` says 1 of 1, opens
        `items` and its row 183, and the ring is on the value, clear of
        the find bar. The rest of the page is dimmed and the match is not.
     c. A JSON answer of 5 to 10 MB from the Mac: note how long Find takes
        to answer for a word that is not in it, and for one near its end.
        The web content on the TV has no JIT, so the Mac's times do not
        carry over.
     d. Settings > Reading > Format JSON and Text off, then reload
        `data.json`: the raw text. Turn it on again from the phone's
        Settings and reload: the tree.
     e. The large answer of c again: press Search and at once Menu, until
        the bar is gone. The page must not turn dark afterwards
        ([bug](bugs/2026-12-23-find-closed-during-a-search-dims-the-page.md)).
        Find a word, then close the bar with the phone's Back: the dimming
        and the ring go with it.

## Results

First run on 2026-11-07: Apple TV 4K (2nd generation), tvOS 27.2
(24K122), on a 3440 x 1440 display. Presses came from the `RemotePresses`
harness and touch from `scripts/touch/atv.py` ([`testing.md`](testing.md)),
not a person. The display is a 3440 x 1440 ultrawide monitor. On it the
whole picture shows correctly (the owner checked), but screenshots from the
TV (`devicectl` and `XCUIScreen` alike) come out cropped at the right and
bottom, so an edge missing from a screenshot is not a layout bug.

| # | Result | What was seen |
| --- | --- | --- |
| 1 | Pass | Pages render; the launch line reads "WebKit from the process". |
| 2 | Pass after a fix | WebKit's default rule list store failed every compile (`WKErrorDomain` 6); the list now compiles in a Caches store (2d08101). Both trackers blocked; the capsule counted 26 on BBC. Again with the three bundled groups (2026-11-07): first launch compiled ads 7.1 s, privacy 3.7 s, badware 0.8 s; the next launch found all three in the store; page 12 counted 2, BBC 23, a YouTube watch page 11. |
| 3 | Pass, in part | A private tab sent no cookie, signed in as its own user, and normal tabs kept theirs. Not run: a second private tab, and closing all of them. |
| 4 | Pass, in part | Four heavy tabs open, then 24 tabs: two memory warnings, background tabs suspended, no crash. No crash-reload seen. |
| 5 | Pass, in part | Touch swipes move the pointer, the hover ring lights on a button, and a touch click lands on it. Latency was not measured. |
| 6 | Pass | Signed in, killed, relaunched: still signed in. |
| 7 | Pass | Signed in by `/login`, killed 2 s later, relaunched: still signed in. |
| 9 | Pass | Clear Cookies & Website Data: the next request and the one after a relaunch carried no cookie, so the Keychain copy went too. |
| 10 | Pass | Killed 3 s after `/next` moved on: the tab came back on `/find`. |
| 10a | Pass after a fix | WebKit's default store kept localStorage and IndexedDB in memory only: empty after a kill, also a minute later. With the site storage configured under `Library` still empty; under `Caches/WebKit/WebsiteData` both came back, also when killed 2 s after writing ([`storage.md`](storage.md#site-storage-on-the-apple-tv)). |
| 11 | Pass, in part | Page 1 opens in the native player with the subtitle track. After closing it, the page shows the subtitle line of the new time but the video frame of the old one (seen once). Not run: pages 2, 5, 6, 7. |
| 12 | Pass | The player's requests carry the page's Referer, cookie and agent (not AVFoundation's), so the header key works on the device. |
| 13 | Pass | Paused at 2 s, two swipes and a click: playback resumed at 16 s. |
| 14 | Pass, in part | The player offers "Start picture-in-picture" (`AVStartOrSwapPictureInPicture` in the tree). Not run: starting it and the handback. |
| 15 | Open | Subtitles show; their size from the couch needs a person. |
| 16 | Pass after a fix | Page 3, five rounds in a row: hold Play/Pause, the video fills the screen and plays, Back, the page shows the video (paused). Two causes, fixed in dbf0372 and 28b9b4d: a `webkitendfullscreen` the page script fired stopped WebKit drawing the video (blank, then black; the simulator too, after the first round), and Back left the video playing, so tvOS sent the next Play/Pause to it instead of the browser. Page 4 not run. |
| 17 | Pass | The YouTube watch page loads and plays inline; holding Play/Pause opens it in the native player. |
| 17e | Pass, in part (2026-12-13, ed17b25c) | A film site's player, started with its own play button, opened the native player with its Turkish subtitles; after three skips forward each line showed inside its cue's time. `/iphone-subtitles` itself not run on the TV. |
| 18 | Blocked | The prompt names the site and its fields carry the username and password types, but tvOS offers no saved login. Matching a site needs Associated Domains, which needs an explicit App ID (an own `APP_BUNDLE_ID` since 2026-11-12) and the domain's association file; neither is set up. |
| 19 | Pass, in part | The iPhone shows the Apple TV keyboard notification for the prompt. Not confirmed: text typed there arriving; dictation. |
| 20 | Pass, in part | Apple's accessibility audit found 0 issues on the menu and on the native player. Not run: Settings, VoiceOver itself. |
| 21 | Pass | A and C submit (C through its button); B, D and E do not. |
| 22 | Pass | Search Engine and Accent Color push their lists (with the colour dots); picking one comes back. |
| 23 | Pass, in part | The glass menu reads over a video page. Toasts not checked over a bright page. |
| 24 | Pass | Launched with `-AppleLanguages (tr)`: the menu and Settings are Turkish. |
| 25 | Pass, in part | The app switcher card is black over a private tab and shows the page over a normal one. Over a private tab's native player it showed the video (owner, 2026-11-08, [`2026-11-08-app-switcher-private-video.md`](bugs/2026-11-08-app-switcher-private-video.md)); fixed and checked in the simulator, not yet on the TV. |
| 26 | Pass, in part | Nothing opened by itself; one click asking for 40 windows opened one tab. A dialog shows natively, titled with the host, and OK returns `true`; a tab in the background got no dialog. Not run: prompt, the 24-tab limit by click. |

Video batch (2026-11-07, tvOS 27.2, same TV, the test pages through
pyatv): 1b (resume after a kill, with a fresh token), 2a to 2e, 3a, 3b and
4a pass as [`test-pages.md`](test-pages.md) describes them.

17a, the codec probe (`/codecs`, Apple TV 4K 2nd generation, A12, tvOS
27.2 24K122):

| Codec | `canPlayType` | `decodingInfo` 1080p30 at 8 Mb/s |
| --- | --- | --- |
| H.264 Baseline `avc1.42E01E`, High 4.0 `avc1.640028` | probably | supported, smooth, power efficient |
| HEVC Main `hvc1.1.6.L120.90` | probably | supported, power efficient, not smooth |
| HEVC Main 10 `hvc1.2.4.L153.B0` | probably | supported, power efficient, not smooth |
| HEVC tagged `hev1` | no (empty) | not supported |
| VP9 in MP4 `vp09.00.10.08` | probably | not supported |
| VP9 in WebM | no | not supported |
| AV1 in MP4 or WebM `av01.0.05M.08` | no | not supported |
| AAC-LC `mp4a.40.2` | probably | not asked |
| Opus in Ogg | probably | not asked |
| Opus in MP4 or WebM | no | not asked |
| FLAC in MP4 | probably | not asked |
| FLAC (`audio/flac`) | maybe | not asked |
| HLS (`application/vnd.apple.mpegurl`) | maybe | not asked |

`MediaSource`, `ManagedMediaSource` and `WebKitMediaSource` are all
undefined, as in the simulator.

Ad blocking stage 2 (2026-11-07, same TV):

- 5a pass. Forced from an empty cache: lists fetched in 0.1 to 0.3 s each,
  ads converted in 4.0 s (footprint at most 100 MB), privacy 1.7 s,
  badware 0.4 s, compiled 6.7, 3.7 and 0.8 s, then the old names removed.
  Quick fixes off: ads converted in 3.8 s (at most 127 MB), compiled in
  6.7 s, swapped; back on: the bundled group again.
- 5b pass, on two YouTube videos; no pre-roll seen either way, mid-rolls
  not checked. BBC, hurriyet.com.tr, `/signin` and `/video` (native player
  with subtitles) still worked with the advanced rules.
- 5c: 88 of 132 before (hosts 87 of 128, cosmetic 1 of 2, scripts 0 of 2),
  88 with the advanced rules, 117 with AdGuard DNS and Mobile Ads (hosts
  116), 132 with AdGuard Base, Tracking Protection and Social Media (hosts
  128, cosmetic 2, scripts 2). See [`engine.md`](engine.md#measured).
- Cookie notices (EasyList Cookie List): NTV's "OKUDUM" bar computed
  `display: none`; after the Guardian's Sourcepoint consent was cleared by
  a probe, autoconsent rejected it again (`sourcepoint-top` and
  `Sourcepoint-frame`). BBC, hurriyet.com.tr, YouTube (no `adPlacements`,
  playable) and `/signin` still loaded with all six groups.
- The start page's focus fix (`b239828`): after Play/Pause > Home,
  `key:down` focused the Wikipedia favourite.

Checked by the owner with the Siri Remote (2026-11-08, same TV):

- The scriptlet escape fix (`b424263`, [`2026-11-08-scriptlet-backslash.md`](bugs/2026-11-08-scriptlet-backslash.md)): on the site
  whose page had stayed blurred with no dialog, the age prompt showed, and
  Enter went through to the site.
- Reflow zoom (`_setViewScale:`): pages zoom without shifting off the
  screen.
- Arrows scroll in Move Pointer mode.
- 40: a code typed on the phone, approved on the TV, paired it; with
  `aa29d66`, Add to Home Screen through Share worked on the iPhone. The
  banner under the status bar is an open bug (docs/bugs/2026-11-08-banner-under-status-bar.md).
- Fanboy's Annoyances after the include-only fix (`49d44fe`): turned on,
  it converted, and the site whose age prompt it covers opened with no
  prompt in a private tab.
- Per-site Full-Screen Player (`68bdf23`): the site's own full screen
  worked on a real site ("seems to work"; not every path tried).

TV checks of the 2026-11-15 merges (2026-11-15, same TV, tvOS 27.2, build
`3feb4f6`, installed that morning and not replaced). The owner said the TV
was idle; it was on the screen saver when the run began. Presses and
touches came from `scripts/touch/atv.py` and `wb` (agent access), not from a
thumb. Test pages came from a test server on the Mac; every page was opened
in a private tab. The profile checks used a throwaway profile, `Test
7e57c0de` (`-WBProfile 7e57c0de`), deleted at the end, including from
Recently Deleted. Setting changed and put back: Tap to Click (off, on, off).

| # | Result | What was seen |
| --- | --- | --- |
| 22b | Pass, in part | Tap to Click on, taps from `atv.py`'s `tap` step. Pointer mode on `/dblclick`: a light tap logged `click=1` once (`Touch lifted: tap`, `Tap to Click: Select`); a press logged one `click=1`, not two; a 400 ms touch logged `tooLong` and no click; a swipe logged `moved`, moved the pointer and clicked nothing; a tap 0.2 s after a swipe logged `tooSoon` and no click, while a tap 1 s after one clicked; a tap right after a Right press logged `tooSoon` and no click, and 0.8 s after it clicked. Smart focus on the test index: a tap opened the highlighted link (the server saw the request); a swipe moved the highlight and opened nothing; swipe then tap, a resting touch, and a tap right after a Down press each opened nothing (`tooSoon`, `tooLong`, `tooSoon`); a later lone tap opened the highlighted link. Setting off again, Pointer Mode still Smart Focus. In Pointer mode a Left press on a page at its leading edge opens the sidebar (`Left at the leading edge: the sidebar`), so test "a tap after an arrow" with Right. Not run: a real thumb resting on the pad, handing the remote over, taps in the toolbar, menus and panels. |
| 66 | Pass, in part | With `-WBProfile 7e57c0de -WBProfilePIN 1357` (Lock After left at the owner's 30 minutes): Home, the app ended with `devicectl`, a normal launch 14 s later logged `Profile 3 opened without its PIN: unlocked within Lock After`. With `-WBProfileLockSeconds 2` and 5 s away the launch logged `Profile 3 asks for its PIN at launch (lockAfter)` and showed the locked picker on the profile's card, with the lock badge; the PIN typed on the pad with the arrows opened it. Not run: a cold launch after the TV slept (`atv.py` has no sleep or wake step, and the screen saver is not sleep, so the `(slept)` reason was not seen), and after a restart. |
| 67 | Could not run | Needs a paired iPhone; none was in this run. |
| 68 | Pass, in part | Set Pattern, 4 Steps, up left down right entered twice with ring clicks: Edit Profile then offers Change Pattern, Use a PIN Instead and Remove Pattern. Locked again with `-WBProfileLockSeconds 2`, the pad filled one dot per step (dots read off screenshots; agent access does not answer on a locked profile). A 600 and a 900 unit swipe (the units of `atv.py`, 0 to 1000) each filled one dot, a 100 unit swipe filled one, a 40 and a 20 unit swipe filled none, a 300 by 300 diagonal filled none, a ring click filled one. Back took a step off twice (2 to 1 to 0), and a third Back left the pad for the locked picker. Up swipe, left swipe, Down click, right swipe unlocked it. Not shown: "a swipe within 0.3 s of a click adds nothing". A Down click followed 0.2 s later by a 50 ms right swipe counted the swipe as the fourth step and unlocked. `atv.py` waits 0.2 s between steps and the TV's clock for the click is not known, so this is close to the 0.3 s edge and does not settle it. The 150 point floor was not measured in points: it lies between 40 and 100 `atv.py` units. |
| 69 | Pass, in part | `-WBIdleTabSeconds 3`, private tabs in the test profile. A tab on `/hop?p=b` (history `a`, `b`) left for a few seconds: the log said `Freed 1 idle tab's engine (unseen for 3 s)`; shown again it loaded from the server and Back was enabled, and Back requested `/hop?p=a`. That page then walked on to `b` again, because a private tab does not keep session storage. A probe tab (`/idle-probe?id=quiet`) went from 1 load to 2 when shown again. A tab left playing (`/idle-probe?id=snd&audio=1`) stayed at 1 load after minutes in the background and played on when shown (`Page media playing after playing`), so it was not freed. No memory warning in the log. Not run: the five-minute default, the YouTube and news pages, text typed into a field. |
| 70 | Pass | With `-WBWebGPU YES` the page says `navigator.gpu: missing`, and the log says `WebGPU probe: WebGPUEnabled off by default, on now` and lists `WebGPUHDREnabled off` and `WebXRWebGPUBindingsEnabled off`. So this TV (Apple TV 4K 2nd generation, tvOS 27.2) has no `navigator.gpu` even with the feature on: no adapter, no triangle. The simulator differs: it has `navigator.gpu` and no adapter. Relaunched without the flag, the page says `navigator.gpu: missing` and the log has no probe line. |
| Open in YouTube | Pass | The YouTube app was installed and already running in the background. On a public YouTube watch page the page menu offered Open in YouTube. tvOS asked "Web Browser wants to open YouTube" (Open, Cancel); Open started the YouTube app on that video and it played. Back closed the player, and the browser came back to the front. The video played for a few seconds in the owner's YouTube app, so it may show in that app's history. |
| Open in Infuse | Pass | Infuse was installed and not running. On the local `/video` page the page menu offered Open in Infuse ("Without the site's sign-in"). tvOS asked "Web Browser wants to open Infuse"; Open started Infuse, which first showed its own "Cloud Backup Unavailable" alert (tvOS had removed its data to free space); after that was dismissed Infuse played the test video, and the server saw `GET /test.mp4` from `Infuse/8.5.5815`. Infuse was ended afterwards. The start position was not checked. The menu offered Open in Infuse on the YouTube watch page too. |

Things that got in the way, for the next run on the TV:

- The screen saver sends the app to the background the moment it launches,
  and `atv.py` presses do not wake it, so `wb launch` failed with "The app
  did not start its remote server". Launching again after the TV had woken
  worked.
- A profile with a PIN or a pattern gives the agent no answer unless the
  launch has `-WBPhoneRemoteSessionUnlocked YES`, and not even then while
  the locked picker or a pad is showing. Read the pad from screenshots.
- The Mac's test server stopped answering requests over the LAN address
  partway through (loopback still worked, connections piled up in
  CLOSE_WAIT); restarting it fixed it. Cause not found.

TV checks of the 2026-12-04 items (2026-12-05, same TV, tvOS 27.2.1). The
build on the TV was left as it was: `e1e80cf1` (main, with a logging flag
added on a fix branch), which holds the three fixes these items check. The
app was only relaunched, with `wb launch`. Every page opened in Guest
(`-WBProfile guest`, pages in private tabs, nothing kept), and the test
rule, the site CSS, My Filters and the site with blocking off came in as
launch arguments, so no setting or tab of the owner's changed. The test
server ran on the Mac with the fix of
[`test-server-other-name-on-lan`](bugs/2026-12-05-test-server-other-name-on-lan.md)
(`c098eb16`); before it, neither item could reach a second site.

| # | Result | What was seen |
| --- | --- | --- |
| 81 | Pass | Test page 36 steered, launched with `-WBTestAdvancedRules '<mac-lan-ip>#$#.wb-promo { display: none !important; }'`. Control, without `&leave=1`: `promo-hidden`, the log's `Advanced rule guard: asked about 1 rule on this site`, and the TV asked "A block list rule may be breaking <mac-lan-ip>." (answered Keep Blocking, in Guest). With `&leave=1`, twice: `promo-hidden`, then `Advanced rule guard: a report from a page that is not the one on screen, dropped`; the tab showed the `.local` name loading, `slow-arrived` came 8 s later, and `wb ui` read no alert every 2 s for 30 s from the launch. With the server's old name, whose load never answered, no question came in 30 s either. Test page 12k with the colour sheet and the `url()` sheet stored for the LAN address (`-addOns.siteRules`): `color=rgb(1, 2, 3)`, `image=none`, and the server log has `/site-css` and its report but no `/site-css/seen`. |
| 82 | Pass | No `WebKit bridge` line in the diagnostics log, over the 14 launches it holds; the check logs only what is missing, so `_setContentRuleListsEnabled:exceptions:` and `_committedURL` are there. Test page 12l in Guest by the Mac's LAN address, with My Filters blocking `/pending-blocking/target` and blocking off for the Mac's `.local` name (`-blocking.myFilters`, `-blocking.offSites`, as `PageIsolationTests` passes them). `?wait=0`, the LAN address to the `.local` name, twice: no `a`, `a-fetch` or `a-frame`; `b-first` and `b-late` got through. `&start=other`, the `.local` name to the LAN address: `a`, `a-fetch` and `a-frame` got through; no `b-first` or `b-late`. |

Things that got in the way:

- The test server's other name (the bug above): 36's `&leave=1` load never
  left the TV, and 12l's `&start=other` stayed on one site.
- A blocking-off list given as a launch argument must be lowercase. The
  list keeps its hosts as decoded, while a page's site is lowercased, so
  `{"hosts":["Example-Mac.local"]}` matched nothing and the `.local` page
  was blocked too. The app itself always stores them lowercased; write
  `scutil --get LocalHostName | tr A-Z a-z`.
- The first `wb launch` came up without agent access ("The TV refused the
  connection"), and once later; launching again worked.
- Each `--terminate-existing` relaunch logs "Previous run ended
  unexpectedly while in front": that is the kill. `crashes.sh` found no new
  crash report. Afterwards the app was launched normally, with no flags,
  and opened the owner's profile with its tabs.

TV check of item 83 (2026-12-05, same TV, tvOS 27.2.1, build `6702a985`,
v0.2.0, which holds
[`playlist-named-as-a-file`](bugs/2026-12-05-playlist-named-as-a-file.md)'s
fix). The app was only relaunched, with `wb launch`, in Guest
(`-WBProfile guest -WBTestPrivate YES -WBMediaAddressLog YES`): every page
in a private tab, opened by deep link, nothing kept. The off run added
`-settings.checkVideoStreams NO`, which overrides the setting for that
launch and is never stored, so no setting of the owner's changed. Seeks
came from the phone remote's media commands (`skip`, `seek`, `toggle`,
which act on the native player) and the position from the state it
publishes; no Siri Remote press was made. Presses through pyatv were
refused by the agent's permission check, twice, the second time after the
owner had allowed them, so the clickpad, scrubbing, the subtitle menu,
Picture in Picture and the TV's Settings app were out of reach. The test
server ran on the Mac's LAN address.

First picture (`Native player: first picture after N ms`):

| Video | Check Video Streams on (`loaded through the browser`) | Off (`loaded by AVFoundation`) |
| --- | --- | --- |
| Test page 1 (`/video`) | 3103 ms | not run |
| 1p `kind=live` | 278 ms | not run |
| 1p `kind=stream-subtitles` | 230 ms | not run |
| 1x `/frame-rate` | 216 ms | not run |
| The film site, source A (master named `.txt`) | 1324 ms | 1527 ms |
| The film site, source B (master `.m3u8`, with an I-frame playlist) | 1710 ms, 869 ms on a later open | 1157 ms |
| YouTube's 360p stream (a Blender short film's watch page) | 388 ms | 535 ms |
| A public live stream (a news channel's HLS) | 1314 ms | 684 ms |

| # | Result | What was seen |
| --- | --- | --- |
| 83a | Pass, in part | Page 1: seek 2 s, skip 10, skip -8, seek 20 moved the position to 2, 14.5, 8.8 and 20 s, and it played on; the picture showed. Page 1p `stream-subtitles`: seek 1, skip 10, and the picture's counter read 15; its English subtitle playlist was never requested, because no subtitle was chosen. Page 1p `live`: plays (the counter showed), but the phone's skips of -10, -3 and -2 s did nothing; the playlist's window is three segments; not followed up. Not run: the clickpad's edges, scrubbing, AVKit's subtitle menu and "First subtitle line", Picture in Picture (all need presses). |
| 83b | Not run | Every player logged `match frame rate on, the TV's Match Content off`, `/frame-rate` included. Turning Match Content on needs the TV's Settings app, so no switch to 50 Hz was tried. |
| 83c | Pass | `kind=files`: Can't Play This Video, and the log says `a playlist named 2 addresses the browser does not load (file)`, then `refused an address a playlist named`, NSURLErrorDomain -1002; the server saw no `?via=file-` request. `kind=data-key`: the same alert, `a playlist named 1 addresses the browser does not load (data)`, the key rewritten to `wbmedia-refused:`. |
| 83d | Fail (source B, both ways) | Source A, YouTube and the live stream each played, skipped forward and back and played on, with the check on and off (A: +600, -300, seek 2400, then 2400 to 2407 in 7 s; YouTube: +120, -60, seek 500; live: -30, then the position moved 62 s in about a minute). The live stream played for nine minutes with the check on, its playlist and segments fetched every few seconds to the end, and 1.5 minutes with it off. Source B froze after a long seek with the check on (twice in three tries) and also with it off: [`film-source-stalls-after-seek`](bugs/2026-12-05-film-source-stalls-after-seek.md). With the check on, the loader's trace then showed AVFoundation asking for the same four I-frame byte-range segments about 55 times a second until the player closed. Nothing played only with the check off. |

Things that got in the way:

- That request loop filled both 128 KB diagnostics files in about 20 s
  with `-WBMediaAddressLog`, so the lines before it were lost; copy the
  whole `Diagnostics` folder (`wb.1.log` too) right after each step.
  `scripts/device/log.sh` reads only `wb.log`.
- The toolbar stayed up with focus on the address after the native player
  closed, and `wb key menu` will not close it ("Menu on a page goes
  back"), so the page could not be scrolled or clicked; opening the page
  again by deep link gave a new private tab without it.
- A phone-remote session held open for minutes stopped receiving the
  state the TV publishes (its time froze while the stream played on), and
  its later commands seemed to do nothing; a new session read the right
  position. The phone sends keep-alives; the script did not.
- The screenshots crop the bottom of the screen, where subtitles and
  AVKit's transport bar are.
- `crashes.sh` found no new crash report. Afterwards the app was launched
  normally, with no flags, and opened the owner's profile and its tabs.

Item 84 on 2026-12-05, build 564f6ea1, installed over 0.3.0, which
listened on 47801 with the owner's phone paired. The owner opened the app
and scanned the code.

| # | Result | What was seen |
| --- | --- | --- |
| 84 | Pass, in part | The first launch logged "Paired phones forgotten", then "Phones paired on the old shared port forgotten", then "New port base … drawn and kept" with a base inside 20000 to 44997, and "Server listening" on that base. The owner scanned the new code: "Phone paired over the home network (1 paired)", and the phone then pressed a listed control. From the Mac the new port answered 200 and 47801 gave no answer. A relaunch two minutes later (`devicectl --terminate-existing`) logged "Ports from" the same base and listened on it, with no new base drawn and no phone forgotten. Not run: `wb -- launch --device` on 47801, and adding the Open on TV Shortcut again. |

Items 88 and 89 on 2026-12-17, same TV, tvOS 27.2.1, build `6831e53f`
(main), launched with `wb launch` and `-WBTestPrivate YES`: every page in
a private tab, opened by deep link. Presses came from `atv.py` and
`wb press`/`wb click`. The 3-second holds went through pyatv's Companion
button press with a 3 s delay (a scratch script; `atv.py`'s `:hold` lasts
1 s, which also gave 2×). The test server ran on the Mac's LAN address
and the TV reached it at once. Subtitle lines were read with `wb ui --all`
(`player.subtitle`), since the screenshots crop the bottom of the screen.

| # | Result | What was seen |
| --- | --- | --- |
| 88a | Pass | `/wrapped-player?decoy=1`, Full screen: the log said `Page full screen on a frame's wrapper: took the video of a frame inside`, and the native player asked the server for `test.mp4?wrapped=frame`, never the decoy's address. `1 page subtitle track(s), starts on one: the page shows it`; the player drew "First subtitle line", then "Second subtitle line, still from the WebVTT file". One Menu press went back to the page. |
| 88b | Pass, in part | `/fetched-subtitles`, Play Video: `the page fetched 1 subtitle file(s); 1 offered beside 0 track(s) of its own`, `starts on one: the file the page drew`, and "Fetched line one" drew. `?framed=1&via=xhr&file=srt`: the same two log lines, and "Fetched SubRip line" drew. Not seen: the Subtitles menu. AVKit's transport-bar buttons sit in the cropped bottom of the screenshots and `wb ui` does not list them. |
| 88c | Pass, in part | The film site, Full Screen Like an iPhone on (the default), started from the site's play button: `1 page subtitle track(s), starts on one: shown on begin`, no fetched file, and Turkish lines drew. The menu itself was not seen (as 88b). With This Site > Full Screen Like an iPhone > Off, the page reloaded, and the play button again opened the player: `1 subtitle track(s) arrived after it opened (1 fetched), turned on`, and Turkish lines drew from the fetched file. One of them read as two sentences with a literal `BR` between them, where a line break belongs; the file itself was not read, so whether the site's file or our reading leaves it is open. The setting was put back to Default (On). |
| 88d | Pass | When You Start a Video was already Open the Native Player (the owner's default), so nothing changed. The site's play button opened the player 33 ms after the click (`A video that started opens in the native player (play, 33 ms after the click)`), and the log said `Native player: 1 page subtitle track(s), starts on one: shown on begin`. No `, over a remembered Off`: the TV had no Off remembered for this site. Turkish lines drew within the first minute without the Subtitles menu being opened. |
| 89a | Pass | `/video`, Play Video, transport bar gone, Select held 3 s: `wb ui` listed `player.speedBadge` "2×" in the top-right corner for the whole hold and not after; the log said `Native player: 2× while Select is held`, then `Select let go, back to 1×`. A 1 s hold gave the same two lines. |
| 89b | Pass | A short click paused with the transport bar up (the elapsed time stayed at 00:19). A 3 s hold while paused: no badge, no log line, still paused at 00:19. Select to play again, then at once a 3 s hold while the bar showed: no badge, no log line, and the time ran at normal speed (19, 21, 22 s over three seconds). |
| 89c | Not run | The speed menu is one of AVKit's transport-bar buttons, which the screenshots crop and `wb ui` does not list, so 1.5× could not be picked; no other way sets the rate in a private tab. |
| 89d | Pass | Right held 3 s on a playing video with the bar hidden: AVKit scanned forward (the elapsed time went from 14 to 24 s within a second), with no badge and no `2×` line. Left held 3 s at the end of the video: it scanned back from 24 to 1 s, again with no `2×` line. Held through the Companion arrow commands, the remote's clickpad edges. |

Things that got in the way:

- AVKit's own controls (the Subtitles and speed menus, the transport-bar
  buttons) are neither in `wb ui` nor in the cropped screenshots, so a
  check that reads one of those menus needs a person or a screenshot that
  is not cropped.
- `key:home` from the browser opened the TV app's splash screen, not the
  Home screen, and a second press left it there; the TV was then put to
  sleep from that screen.
- `crashes.sh` found no new crash report. Afterwards the app was launched
  normally, with no flags, which dropped the private tabs.

Item 92 on 2026-12-17, same TV, tvOS 27.2.1, build `69fdd60a` (main),
launched with `wb launch` and `-WBTestPrivate YES`, so the page was in a
private tab. The notice was brought up with `wb click` on the text; every
press on it came from `atv.py`. Popup Blocker and, for one round, Trusted
Clicks were turned on for the run and off again afterwards; both were off
before it. The simulator (WB-Pool-tv1, Debug, the same commit) gave the
same results with `wb click` on each control.

| # | Result | What was seen |
| --- | --- | --- |
| 92a | Pass | Held Select, Up, Right: the ring on the shield; Down: on Continue Blocking; Left: on Options. Reached within the notice's 10 s. |
| 92b | Fail | Select on Continue Blocking: it turned green (Hover) and the notice was still there 8 s later. In the simulator close and the shield did nothing either. With Trusted Clicks on, the same Select removed the notice at once (and in the simulator close and the shield worked). Trusted Clicks is on by default since that day: [`popup-blocker-notice-ignores-remote`](bugs/2026-12-17-popup-blocker-notice-ignores-remote.md). |
| 92c | Fail | Show `http://<mac-lan-ip>:8620/popups?n=1&hijacked=1` chosen in the browser's list: the menu showed it, no tab opened, and the server never got the address. |
| 92d | Fail | Allow popups chosen: no toast, the notice stayed, and after a reload the click was blocked again (`returned=object`). Nothing was stored, so the reload and relaunch parts could not be checked. Same in the simulator with Trusted Clicks on: a menu choice is the script's `change`, and tvOS 27.2's WebKit has no trusted one (see the bug). |
| 92e | Not run | Same `change` handler as c and d. |

Things that got in the way:

- `key:menu:hold` (held Back), meant to reach the Home Screen, showed the
  same full-screen Apple TV logo as `key:home` did in items 88 and 89;
  the TV was put to sleep from there.
- `crashes.sh` found no new crash report. Afterwards the app was launched
  normally, with no flags, which dropped the private tab.

Later the same day Trusted Clicks became the default, and a click WebKit
sends on a link now tells the pop-up guard whether the page cancelled it.
Both were checked in the simulator only (`TrustedClickTests`,
`PopupGuardTests`); 92b with the new default, and a cancelled link
(`/popup-guard?kind=ad-cancel`) with it, were not run on the TV (owner
away).

Still open: 8 (a real purge needs the TV's storage filled), and the parts
marked "in part" above. 18 waits for an explicit App ID. From the
2026-11-15 run: 22b with a person's thumb, 66 after a sleep and a
restart, 67, the swipe-after-click rule in 68, and 69's five-minute
default. From item 83: 83a's presses (clickpad, scrubbing, subtitle menu,
Picture in Picture), 83b, and source B's stall. From item 84: the test
launch on 47801, and the Shortcut. From items 88 and 89: the Subtitles
menu in 88b and 88c, where 88c's `BR` comes from, and 89c. Item 92b with
the new default, and 92c to 92e once tvOS has a trusted menu choice.

TV checks of 2026-12-22 (same TV, tvOS 27.2.1, build `70ccaf23`, main,
unless a row says `b6d8875b`, the build found on the TV). Every page opened in
Guest (`-WBProfile guest -WBTestPrivate YES`), so in a private tab with
nothing kept. Presses, holds and swipes came from `atv.py`, reads and clicks
from `wb`. The owner asked for a silent TV during the run, so the test pages
came from a copy of the test server whose videos carry a silent audio track;
nothing was judged by ear. "+mute" marks rows run on `ca8905d3f842`, the same
main plus the `-WBMuteMedia` flag, with the flag on.

| # | Result | What was seen |
| --- | --- | --- |
| 22e | Pass, in part (`b6d8875b`) | On `/audio?autoplay=1`, Play/Pause twice, 0.2 s apart: the first reached the page's media session (`Media session pause (the browser's handler)`), the second the app (`Play/Pause twice over page media, the second to the app: the toolbar`); the toolbar was up and the audio played on. The same with `&handlers=1` (`the page's handler`). Not run: a real site's player. |
| 22f | Pass (`b6d8875b`) | The link menu over Target one shows its address and opens at the release; Open in New Private Tab opened `Link target one`, Back returned; the shadow-root link gave the same menu with `n=two`; a hold on the script link switched to the pointer. `/link-carousel`: held still, Card B's menu; held and moved, `Select hold moved: a grab, not the link menu`, Drag mode, and Select dropped it (`drags=1`) with no card opened. Hold Select, Back, 1 s, Select: the first Select acted in 18 of 18 tries over All Tabs, the sidebar (Move too) and the link menu ([bug](bugs/2026-11-14-select-lost-after-held-menu.md), closed). Not run: a real site's headlines, the phone's screen list. |
| 24a | Pass (`b6d8875b`) | `/dark-mix`: dark grey page, light text, pictures and icon in their colours, the other origin's white card dark; no log line names `WebKitColorFilterSwitch`. |
| 24d | Pass (`b6d8875b`, and +mute) | `/dark-mix?slow=4`: five screenshots during the load, the first with the loading bar up, all dark. The Guardian, one screenshot a second: dark from the first frame it drew; its light blue masthead stays light, also once loaded. |
| 90a | Pass | `/popup-window?other=1` and `?kind=blank&other=1`: `opened returned=object`, `message data=signed-in fromWindow=true`, `closed` and `visible` in both, about a second after the window opened, and the opener was back on screen. b to d are the owner's (an account). |
| 91a | Pass | The refresh after the launch fetched `urlhaus-1` (47 KB) and `curben-phishing` (1.9 MB); `badware` converted in 2.7 s and compiled 72,177 rules in 3.4 s, inside the 2.9 to 4.0 s estimate (on `b6d8875b`; the lists and the group are the same on `70ccaf23`, which read them from the store). |
| 93a-c | Pass | With no `rel`: `method=POST`, `body=item=remote-batteries&qty=2`, `opener=null`, and Back closed the tab onto the Pay page. `rel=opener` and `target=shop`: `opener=object` and `data=posted`. `rel=noreferrer`: an empty `referer` and `opener=null`. d not run. |
| 96a | Pass | With blocking off `source=[]`, `names`, `handlers`, `plain` and `events` empty, `webkit=undefined`, `open=native`. With blocking on, `source` and `replaced` also name `navigator.getBattery` and `navigator.privateAttribution`: the privacy list's scriptlets, as `PageIsolationTests` expects. `?video=1`: `now=yes` under the native player, `now=no` after Menu, `expando=[]`, and `pip=false` on the TV too. |
| 96b | Pass, in part | `/shadow-video?kind=closed`: Play Video opened the film in the native player (first picture after 452 ms) and Menu brought the page back. Select plays it in the page, Guest's When You Start a Video being off; Play/Pause then paused it, and the next press raised the toolbar, as over any paused media. Not run: Now Playing on the phone, a minute awake. |
| 97b | Pass | `/lazy-video?kind=nested`: Play Video opened the clip in the native player (first picture after 276 ms), the page reported `clicked=inner`. |
| 102a-c | Pass | Each arrow one keydown and one keyup, trusted. Down held for 2 s: 15 whole presses, the second 0.43 s after the first and then one about every 0.11 s, the last at the release and none after. Swipes: 200 units gave no arrow, 500 units three. Select clicked the focused button once; Play/Pause raised the toolbar and sent no key; a held Select brought the pointer; the next page was in Keyboard again. d not run. |
| 103 | Pass | The pointer was gone 7 s after the last move (`The pointer faded after 5 s without a move`); Select brought it back with `clicks` still 0 (`Select brought the faded pointer back, no click`) and the next Select clicked once; after another fade a swipe brought it back where the thumb took it. No fade line in 10 s under the page menu. Whether 5 s feels short is the owner's. |
| 117a | Pass | `/small-targets` in a new web view read `innerWidth` 1097, the width at 175%, as it was parsed. b not run. |
| 118 | Pass | On the test server's two names, one at 300%: a link from the 300% site was parsed at 1097, a link that redirects to the 300% site at 640, and Forward showed 1097. Back to the 300% site ended at 640 in 4 of 4 tries (a click at 300 points read `clientX` 100). There, 3 of 4 times, a second `resize` event read 1097 for a moment after the first read 640; only a page's own `resize` handler could notice. |
| 119a-c | Pass | `data.json`: four rows under Tree, Pretty and Raw; Down walks them, Select opens `items`, Show More drew rows 100 and on; the ID keeps all its digits. `large.json`: text on screen about 10 s after the open, from a busy Mac, with the note "This JSON is too large to fold, so it shows as text."; the toolbar opened in 1.8 s meanwhile and the log said `too-large`. `notes.txt` in the system font, `server.log` monospace, both wrapped. |
| 99a | Pass | In a throwaway test profile, the server's `https://` `/cert-visit`: "This Connection Is Not Secure" with Go Back focused, Show Details, then Visit This Website Anyway; the page read "Reported." and the toolbar said Not Secure with the warning sign. Whether the clickpad makes either press by mistake is the owner's. |
| 99b | Pass | The same address in a private tab: Go Back only. |
| 99c-d | Pass (+mute) | After Clear History & Website Data in the test profile (`Certificate exceptions ended; network process ended`) the address asked again, and again after the app was ended and opened. Go Back kept the focus after Show Details. The page was opened anew, not reloaded. |
| 100a | Pass | `/stream-choice`: Video Streams first in the page menu, above Zoom; the sheet opened in under 2 s with `1:30:00 · 720p` and `2:00`, no pre-roll. The film opened in the native player, first picture after 522 ms. The long row scrolls sideways while it has focus. |
| 100b-c | Not run | b needs AVKit's transport bar, which the screenshots crop and `wb ui` does not list; c is a real site. |
| 101a | Pass, in part | `/player-captions?framed=1` with `jw`, `videojs` and `playerjs`: each started on "Turkish player line", and the log said `the page's player (…) lists 2 subtitle file(s); 2 offered`. The Subtitles menu itself was not seen (as in 88b). |
| 101c | Pass | `/skip-controls?framed=1`: Skip Intro and Next Episode offered, no Skip Ad; Skip Intro reported `pressed=frame-intro`. |
| 104a | Pass | `-WBThirdPartyProbe YES`: one site's list 38 ms (the first compile of the launch), the video preset with ten hosts 7 ms, one list for 1, 100 and 1,000 sites 2, 63 and 435 ms. One site's list stays under 100 ms. |
| 104b-c | Pass | `/third-party`: Block gave `blocked` for the picture, script, fetch and playlist; Hosts listed the Mac's other name, and switching it on gave four `ok`. Block, Allow Video with the host off: the playlist `ok`, the rest `blocked`. d not run. |
| 108 | Pass, in part | A search link opened Google's results for "weather today", an open link its page, and `search?q=` nothing (still three tabs). The wait behind the profile picker was not run. |
| 114 | Pass, in part | On Hacker News the lens shows the page at 2×, text sharp in the 3440 x 1440 capture, the ring in its middle; at three corners and on the right edge it stays clear of the pointer (the fourth is cropped). The same 200-unit swipe moved the pointer 293 points with the lens and 955 without. On `/small-targets`, Select with the ring on `t1` and `t-2` hit exactly those. Back closed it and stayed on the page; the page menu closed it too. Snapshots, about ten a second: 4.3 ms on average and 17.7 ms at most on Hacker News, 4.8 and 12.5 ms on the targets, 3.3 and 12.9 ms over a playing video, which the lens showed (its motion was not judged). Legibility from the sofa is the owner's. |
| 5d | Pass (+mute) | `/advanced-css/a?undo=1`: `site=none leak=0` in the `load` and the `undone` report. `/advanced-css/a?go=…b?back=1`: the page came back from the cache (`step=pageshow persisted=1`) with `site=none`. |
| 26 | Pass, in part (+mute) | `/popups` opened nothing by itself, and one click opened exactly one tab. `/browser-names?click=blank` and `?click=open`: Select opened the tab. `?prepared=1`: `marked=1` on all three steps, a different channel on each, no toolbar. `/dialogs`: alert, confirm and prompt each native and titled with the host; `?frame=1` titled with the frame's host. The double press over media: 22e. Not run: a real site's full-screen button, Autoplay on Block. |
| 76 | Pass (+mute) | Find on Page, `wbfindsecret`: "1 of 3" with the page dimmed, the matches clear in white edges and the current one in the accent ring; Next twice, "3 of 3" with the bar moved to the top; Done took both off. `/find-watch/state` gained only `scroll`. Dark Pages not run. |
| 79 | Pass (+mute) | Blocking off for the server: `clicked choice=reject banner=0 filter=0`, `shown`, `done visible=0`, no style added or removed (`Onetrust rejected in 510 ms`). `?kind=cosmetic`: `cosmetic display=none`, then `restored display=none`. |
| 91b | Pass (+mute) | In the test profile, off: uBlock Badware risks, Online Malicious URL Blocklist and Phishing URL Blocklist went off, every other list stayed, 435,936 rules became 363,760. On again: the three came back and `badware` loaded from the store. |
| 91c | Pass (+mute) | A host from the day's phishing list, opened in a private tab: "This Website Was Blocked" leads with "This website is on a list of sites that spread malware, steal passwords or cheat people." and names the three lists; Go Back has the focus. |
| 92b | Pass, in part (+mute) | With Trusted Clicks at its default, the pointer on Continue Blocking and Select on the remote: the notice went at once. Close and the shield were not tried (cropped in the capture). `/trusted-select` still reports `trusted=false` for a menu choice on tvOS 27.2.1, so c to e keep waiting ([bug](bugs/2026-12-17-popup-blocker-notice-ignores-remote.md)). |
| 120a | Pass (+mute) | One public YouTube video, signed out, Play Video: first picture after 1.1 s, `SponsorBlock: 4 segment(s) for this video`, `2 of 4 … to skip`. Reaching the reminder at 987 s it logged `skipped interaction from 987 s to 1023 s`; Undo Skip had the focus at the bottom right, "Skipped: Interaction Reminder" stood at the top right. The sponsor read, marked 1105 to 1133 s in a video of 1120 s, was skipped to the end, which closes the player at once, with no Undo Skip to choose. |
| 120b-e | Pass (+mute) | b: Select on Undo Skip logged `undone, back to 987 s`, and it played through to 1038 s without skipping again. c: a seek to 1000 s, inside the part, in a newly opened player: it played on. d: with `-settings.sponsorBlock NO` it played past 987 s and logged no `SponsorBlock` line. e: YouTube's own player in the page played through the part, as expected. |
| 95a | Pass (+mute) | `/iframe-seek`: +600, -300, then 3000, 1000 and 3300 s, sent as the phone's commands. Each had played on past its target when read 8 to 10 s later; no `the same segment` line. |
| 95b | Pass (+mute) | The film site's source B with `-WBMediaAddressLog YES`: +600, -300, 3000, 1000 and 3300 s, three rounds, 15 of 15 played on past the target; no freeze, no loop line, no failure. The stream is the newer shape (a `.txt` master, segments over five hosts), not the `.urlset` one that froze on 2026-12-05. |
| 95c | Pass (+mute) | The same with Check Video Streams off (`loaded by AVFoundation`), one round: 5 of 5 played on. |
| 97a | Pass, in part (+mute) | Source B chosen, Select on the cover, Play Video: the native player opened on the film, first picture after 1.1 s. The cover's Select had already started the film in the page, so the state with the big play icon and a film not started did not come up. |
| 101b | Pass, in part (+mute) | Source A, started with the site's play button (it plays in the page in Guest), then Play Video: `the page's player (jw) lists 5 subtitle file(s); 5 offered beside 0 other track(s)`, and lines drew from the first one on. The menu's names and a switch to English were not seen. |
| 80 | Fail, in part (+mute) | Read from the page's position, not by ear: `/audio?autoplay=1` stopped under the picker and never moved again after Test's card, and the log said `Old profile's tabs: 0 of 3 web views still in memory 2 s later`. But after a page had played media, WebKit's GPU process still ran 5.0 s after the switch (3 of 3) and 45 s after it, and Guest's shader took 4 ms in the next profile against 108 to 188 ms the first time. Without media it ended within 77 ms and the shader took as long again (71 and 72 ms). [Bug](bugs/2026-12-22-gpu-process-outlives-switch-after-media.md). By ear, Control Center and the iPhone's remote are the owner's. |
| 85 | Pass, in part (+mute) | No `WebKit bridge` line. `/pending-blocking?s=12`: the surface named the LAN address until the other site's page showed, about 13 s later. `/audio?go=20`, Home from the phone's command: the audio paused, the start page was still there 24 s later, Back brought the page and the sound's position moved on. `/fields?only=date`: the prompt's placeholder is `2027-03-25`; `2027 3 5` through the TV's keyboard gave `2027-03-05`. Not run: a typed address that redirects, the iPhone keyboard. |
| 87c | Pass (+mute) | `/faults?mode=live` with `-WBPlayerPause 120`: `the live window moved on in a 120 s pause; to the live edge`, and it played on. |
| 87e | Pass (+mute) | `/faults?mode=codec`: "Can't Play This Video", "Apple TV can't play this video's format."; Play in the Page closed the player. The dialog also offers Open in Infuse. |
| 87f | Pass (+mute) | `player-only`: the server answered 403 for the loader, then `playing without the browser's loader, once`, first picture after 1.4 s, no alert. a, b and d not run (the router, a signed stream's 15 minutes, a paid service). |
| 72 | Pass (+mute) | `wb vision --width 960`, five runs each: canvas 687 ms the first time, then 391 to 479; image 420 to 447; WebGL 340 to 500; small 358 to 396. Footprint 53 to 61 MB before, 78 to 88 at its peak, 66 to 70 after; every label read right. With Text in Pictures on, Up from All test pages was on Quit when read 2 s later, and Up then Select gave `clicked=High Scores`. |
| 98b | Pass (+mute) | `/test.mp4`, sent as the phone's Play Stream Address: the native player opened it, and Back closed it with the page as it was. The first picture took 8 and 20 s: the Mac was slow to answer over the LAN. a and c not run. |
| 105a-c | Pass (+mute) | In the test profile with `example.com` allowed: Wikipedia and a search link showed "This Website Isn't Allowed" with Go Back and Edit Address, `www.example.com` opened, and a private tab followed the same list. The footer says no PIN guards the switch yet and names the owner profile. d and e need that profile's PIN and a phone. |
| 106 | Pass, in part (+mute) | A favourite marked Open as App filled the screen with no pill; Up and Left raised neither toolbar nor sidebar; Back raised the toolbar and a second Back left the browser. The held menu offers Open as App on another tile and a tick on the app's. Opened again after a new tab, it came back without a load. On Launch lists it by name, and the next launch opened it with the other tabs still there. d and f not run. |
| 107a-b | Pass, in part (+mute) | `/spa?views=4` entered by a link from the server's other name: Back walks the views; the profile's list of hints shown gained `leaveSiteFromTabHistory` (the toast sits in the cropped bottom, so its text was not seen). A held Select on Back opened Tab History with Leave This Site beside the search field; it went to the page before the site, and Back from there returned. c not run. |
| 112a-b | Pass (+mute) | GitHub's blog: Latest from This Site named its feed, the list showed title, date and summary, Select on a title opened the article; Reader's Theme > Serif set it in the serif face. Read Aloud's mark and the look from three metres are the owner's; c not run. |
| 24b | Fail, by the page's figure (+mute) | `/heavy`, scrolled down and up three times: "Longest frame since" read 660, 663 and 664 ms with Dark Pages off and 1646 and 1648 ms with it on ([bug](bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md)). How smooth it looks is the owner's; Wikipedia not run. |
| 24c | Pass, in part (+mute) | With Dark Pages on, `/dark-mix?images=40` and BBC News, scrolled for under a minute each: no "Web content process ended". Not run for minutes, nor with it off. |
| 73 | Pass, in part (+mute) | In Guest with three private tabs: Left along the toolbar reached Sidebar, then the profile row at the top, with no other row between. From the start page's first tile (3 of 3) Left landed on Bookmarks, from the first tile of the next row, scrolled up, on the last tab's row, from a link low on a page on Bookmarks: the row level with the tile and its label each time. How it feels is the owner's. |
| 75 | Pass, in part (+mute) | `/languages`: automatic, every request `en-GB,en;q=0.9` and every `nav-` `en-GB\|en-GB`. Launched with `-settings.websiteLanguage tr-TR`, page, frame, image, fetch and worker all said `tr-TR` and the menus stayed English, so the TV starts WebKit's processes after the app's launch call. Quit Now, App Language and two TV languages not run: they change settings the whole app shares. |
| 77 | Pass, in part (+mute) | In the test profile, `kind=steered&again=1`: "A block list rule may be breaking …" with Keep Blocking focused; title and message fit. Menu kept blocking, with no reload. After a relaunch, Turn Off on This Site reloaded to `promo-shown`, and after another relaunch it was `promo-shown` with no question. The format migration and the phone's answer were not run. |
| 78 | Not run | Installing the test extension asks a question that agent access refuses ("only the Siri Remote answers"); it was left to a person. |

Things that got in the way on 2026-12-22:

- The Mac's test server stopped answering over the LAN for seconds to a
  minute at a time while the Mac built (load averages over 100), as on
  2026-11-15; loopback answered meanwhile and no firewall prompt waited. It
  came back by itself. A page still loading after 10 s was this.
- The screenshots show the top left 1720 by 720 points of the screen: small
  image pixels times 1.79 are screen points. Toasts, AVKit's transport bar
  and Control Center's right edge fall outside.
- `front`, `ui` and `press` leave the toolbar up when a key goes the wrong
  way; read `wb ui` before each press rather than counting presses.
- Back on a favourite opened as an app leaves the browser, and the Home
  Screen is then in front.
- A profile past the fifth cannot be made: `-WBProfile <new id>` then opens
  the last profile used. Read `sidebar.profile` before acting in it.

Afterwards the test profile was deleted, from Recently Deleted too, main
`70ccaf23` was installed again and the TV put to sleep. `crashes.sh` found no
new crash report.

### 2027-01-02, by script

tvOS 27.3.1, main `94eff752` (42: `81b21c6f` too), in Guest, private tabs and a
test profile that was deleted afterwards. Scripts:
[`research/2027-01-02-open-bugs-on-the-tv/`](research/2027-01-02-open-bugs-on-the-tv/).

| Item | Result | What was seen |
| --- | --- | --- |
| 41 | Pass (+mute) | Source A played in the page; 35 s after Play it stood at 34.4 s ([bug](bugs/2026-11-08-source-a-stuck-at-zero.md)). The sound was not checked. |
| 42 | Done (+mute) | Five endings in an hour of visits, `crash` in the log and `highwater` in tvOS's reports, at 841 to 850 MB ([bug](bugs/2026-11-07-page-process-keeps-ending.md)). |
| 80 | Pass, but for the ear and the iPhone (+mute) | The old page stood still under the picker and sent nothing after the choice; GPU process ended within 117 ms; the program compiled anew; the link during a switch opened in the next profile only ([bug](bugs/2026-12-01-profile-switch-old-audio.md)). |

## Not on this TV

- The tvOS 26 floor: neither a tvOS 26 device nor a tvOS 26 simulator is
  available. Until one runs the app, the floor is a claim.
- Larger text: most of the app's text uses fixed point sizes and the 27.2
  simulator has no dynamic text, so it stays unchecked.
- Swift Testing on the TV itself: the BrowserCore tests pass on the Mac and
  in the tvOS simulator; a device run needs a test host app, which the
  project does not have.
