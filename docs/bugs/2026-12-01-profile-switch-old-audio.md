# After a profile switch the old profile's audio played for a moment

Status: fixed (f3550e25, ca60646d, 14acf256)

On the owner's Apple TV (build `87c47ac`), sound from the profile being
left played for a moment after a switch, as if the old profile's pages had
not gone. The owner calls it minor and asked why, and whether a private
profile is well sandboxed. The simulator reproduced it the same day
([Fixed so far](#fixed-so-far-f3550e25)).

**Not verified on the device or in the simulator.** This file comes from
reading the code at `87c47ac`; main at `19567a8c` changes nothing under
`Browser/` or `Packages/` since then, so the line numbers hold for both. No
build, test or log run stands behind it. A claim that rests on WebKit's
behaviour rather than on this repository's code says so. "Read from the
code" marks what the source shows; "inferred" marks what follows from it
and still needs a run.

## What a switch does today

Every switch inside the app ends in `ProfileSwitch.open`
(`Browser/Profiles/ProfileSwitch.swift:27-40`). It awaits `leaveProfile()`
on the old browser (line 33), then `show` activates the new profile's
context and puts a new `BrowserViewController` in the window (lines
65-75). The callers:

- the picker over a page, from the sidebar's profile row:
  `presentProfilePicker` (`Browser/Browser/BrowserViewController.swift:901-908`),
  then a card, then `ProfileActions.open`
  (`Browser/Profiles/ProfilePicker.swift:321-330`);
- a phone: `PhoneRemote.switchProfile`
  (`Browser/Remote/PhoneRemote.swift:1034-1049`) calls `ProfileActions.open`
  at once, or after the TV's PIN pad, which it shows with a plain `present`
  (line 1077);
- deleting the open profile, from Settings, the picker, the phone or iCloud
  (`ProfilePicker.swift:356-381`);
- a restore, a copy or an iCloud change to the open profile, through
  `ProfileSwitch.reopen` (`ProfileSwitch.swift:47-60`), which calls the same
  `leaveProfile`.

The picker at launch takes another path: `ProfilePickerHost.atLaunch` calls
`show`, not `open` (`ProfilePicker.swift:300-312`,
`Browser/App/SceneDelegate.swift:31-37`). No browser and no web view exist
before it, so it leaves nothing playing.

`leaveProfile()` (`BrowserViewController.swift:915-943`), in order:

1. Ends the native player: dismisses it when it is full screen (917-922),
   then calls `player.end()` (923).
2. Dismisses what is presented, the picker included, and waits (925-929).
3. Awaits the session storage of each live normal tab, one after another
   (930).
4. Saves the session, the library and the store (931-933), and awaits the
   Keychain cookie copy (934), which reads the cookies from WebKit and may
   write the Keychain (`Browser/Store/CookieVault.swift:144-161`).
5. Cancels the observations and invalidates the display link (935-939).
6. Calls `tabManager.closeForProfileSwitch()` (940).
7. Tells the old `PageMediaCenter` that no tab plays (941), which lets go of
   the app's own mixable audio session.

`TabManager.closeForProfileSwitch()` (`Browser/Browser/TabManager.swift:364-380`)
calls `stop()` (only `stopLoading`, `BrowserTab.swift:819-823`),
`discardDocument()` and `webView?.removeFromSuperview()` on each tab, then
empties `tabs`. It does not pause or suspend media, exit page full screen,
set the tab's `webView` to nil or clear the web view's delegate.
`ProfileContext.activate` (`Browser/Profiles/ProfileContext.swift:51-72`)
then drops the app's references to the stores and stops the extension
background pages.

A search for `pauseMedia(`, `suspendMedia(`, `pauseAllMedia`,
`setMediaSuspended`, `setAllMediaPlaybackSuspended`,
`closeAllMediaPresentations`, `exitFullscreen`, `about:blank`,
`readAloud.stop` and `_close` counts 0 matches in `leaveProfile`,
`closeForProfileSwitch`, `ProfileContext.activate` and `ProfileSwitch.swift`
(46 lines match elsewhere in `Browser/`). The app registers remote commands
only in the Now Playing trial (`Browser/Video/AppNowPlaying.swift`, the one
file with `addTarget`), which is off by default. Page media's Now Playing
belongs to WebKit's GPU process (`Browser/Video/PageMediaCenter.swift:13-19`).

So the old page falls silent when WebKit closes it: when the last reference
to its `BrowserWebView` goes, `deinit` runs
(`Browser/Engine/BrowserWebView.swift:299-325`), the `WKWebView` goes with
it, and WebKit tears the page down in its own processes. Taking a web view
out of the window leaves its sound on: the simulator measured a hidden
tab's audio playing on, which Keep Playing depends on
([`engine.md`](../engine.md), "Keep Playing" and the paragraph after it).

The design asked for more. [`design/profiles.md`](../design/profiles.md),
Switching, step 3: "page media is paused, Now Playing is cleared". The code
pauses no page media at a switch.

## Why the old profile was heard, most likely first

### 1. Closing the picker lets the old page play again before its tabs go

Read from the code:

- The picker is a panel: `presentPanel` makes it the covering screen
  (`BrowserViewController.swift:3908-3917`).
- On every frame the display link calls `followCoveringScreen` (`tick`,
  2986-2993). While a covering screen is up, it suspends the shown tab's
  media for `.covered`; once the screen is gone, it lifts that suspension
  (3924-3943, the lift at 3938-3940). Under the picker the old page is
  silent.
- `leaveProfile` dismisses the picker in step 2 (925-929) but stops the
  display link only in step 5 (938-939). In between it awaits a
  session-storage read per live tab and the cookie copy. Each `await` lets
  the run loop turn; the next frame finds no covering screen, and the old
  page plays on from where it stopped.
- Step 6 then takes the web views off the screen without pausing them, so
  the sound lasts until they are released (mechanism 2).

Inferred: you hear silence while you choose, then the old page for the
length of steps 3 to 6 and WebKit's teardown. That fits "for a moment"
after the switch. Any covering screen that `leaveProfile` dismisses does the
same, and so does the PIN pad inside the picker, since the picker stays the
covering screen under it.

How to confirm without a new build: the diagnostics log writes `Page media
stopped … (WebKit: suspended)` when the picker covers a playing page, and
`Page media playing … (WebKit: playing)` when the page resumes
(`PageMediaCenter.swift:65-68`). Switch from the sidebar while a page
plays sound and read the log: a `Page media playing` line between opening
the picker and `Switched to profile N` confirms it. The log keeps whole
seconds, so it shows the order, not the length.

### 2. Nothing bounds how long a removed web view lives

With mechanism 1 fixed, a page that still plays at the switch plays until
its web view is released, and the old side holds tabs (and their web views)
for a while. Read from the code:

- A tab that plays behind the shown one (Keep Playing,
  `TabManager.swift:256-260`) is never suspended by the picker, which
  suspends `currentTab` only (`BrowserViewController.swift:3936-3937`), so
  it plays through the whole switch.
- `updateMedia()` holds the tab in a `Task` (`BrowserViewController.swift:5585-5600`).
  When the page's reports and WebKit disagree, as right after a resume,
  `PageMediaSession.verdict` asks for a second look after up to
  `settleTime`, 5 seconds
  (`Packages/BrowserCore/Sources/BrowserCore/PageMedia.swift:195`,
  `239-241`), and the task sleeps that long holding the tab and the old
  browser. `leaveProfile` calls `mediaCenter.update` itself (941) and does
  not bump `mediaUpdate`, so such a task can also apply a late answer after
  the clear: the old center can set the app's audio session active again,
  and no code releases it after that.
- The old browser holds tabs in `scrollLookup`, `linkFocus`, `visionFocus`
  and `linkHover` (lines 305, 324, 329, 344) for as long as it lives.

Inferred: this decides how long the moment lasts once the new profile
shows. To measure it, add a temporary `deinit` log line to `BrowserWebView`
and `BrowserViewController` with the time since `Switched to profile N`.

### 3. A video in the native player goes back to the old page

Read from the code: `NativePlayerSession.handle(.profileSwitched)` ends the
session without setting `ownerIsGone`, so `handsBack` stays true
(`Packages/BrowserCore/Sources/BrowserCore/NativePlayerSession.swift:50`,
`97-109`). The player's `onFinish` lifts the `.nativePlayer` suspension and
hands the time back to the old page in a `Task` that holds the tab
(`BrowserViewController.swift:4863-4886`). For a live stream that was
playing, the hand-back ladder plays the page's own stream
(`Packages/BrowserCore/Sources/BrowserCore/HandbackReattach.swift:40`,
`wantsPlay = live && o.play`; `BrowserTab.swift:1519-1544`). Only a phone
or iCloud can start a switch over the full-screen player; no screen covers
the page then, so the ladder runs at once. In Picture in Picture the
picker's `.covered` suspension stops the ladder at step 0, but the picker
closes a moment later, and a player that restarts a paused video
(docs/bugs/2026-11-08-watchdog-replay-under-player.md) would play it again.

Inferred: a live stream, or a page with such a watchdog, in the native
player at the switch would be heard from the old page. The log shows it as
`Native player ended by the browser: profileSwitched` followed by a
`Hand-back:` line.

### 4. A switch from the phone or iCloud never silences the page first

Read from the code: the phone's switch calls `ProfileActions.open` with no
screen over the page, and its PIN pad is not a panel
(`PhoneRemote.swift:1047`, `1072-1077`); an iCloud delete or change of the
open profile has no screen at all. The page is never suspended, so the old
audio plays through `leaveProfile` and after it. This fits the report less
well: you would hear the old page all along, not only after the switch.

### Ruled out, and how

- **A background tab restored in the new profile.** The new profile's tabs
  come after `ProfileContext.activate`, from its own store
  (`ProfileSwitch.swift:71-75`, `TabManager.swift:69-73`), and a restored tab
  gets a web view only when shown (`BrowserTab.swift:277-310`). Its sound
  would be the new profile's.
- **The picker at launch.** No old browser exists (above).
- **A remote command handler of the app's, bound to the old page.** Only
  the trial `-WBAppNowPlaying` registers handlers. It is off by default,
  holds its tab weakly and clears on `update(tab: nil)`
  (`AppNowPlaying.swift:29`, `51`, `59-64`, `81-91`), which `leaveProfile`
  calls.
- **The native player's own sound.** `finish()` pauses the `AVPlayer`
  before anything awaits (`Browser/Video/NativeVideoPlayer.swift:438-458`);
  only the hand-back of mechanism 3 is left.

Not ruled out: **a Play/Pause press reaching the old page.** On the TV a
Play/Pause press goes to WebKit's Now Playing player while page media plays
(docs/bugs/2026-11-08-held-play-pause-missed.md), and WebKit's Now Playing
picks among every web view of the app ([`engine.md`](../engine.md), "Keep
Playing"). While an old web view lives (mechanism 2), a press can toggle
its element.

## What else a switch leaves running

- **Read Aloud.** `leaveProfile` does not stop it, and
  `closeForProfileSwitch` skips `onClose`, the hook that stops it when a tab
  closes (`TabManager.swift:62`, `BrowserViewController.swift:513-518`). The
  old browser's `AVSpeechSynthesizer` (`Browser/Browser/ReadAloudPlayer.swift:40`)
  keeps its queue until the browser goes. Whether a released synthesizer
  stops speaking is not checked.
- **Page full screen.** WebKit moves the page's view into a full-screen
  window of its own (`BrowserWebView.swift:372-374`), and the browser raises
  its window above it (`BrowserViewController.swift:5505-5519`).
  `leaveProfile` neither exits full screen nor puts the window level back,
  and the new browser starts with `isOverPageFullscreen` false, so nothing
  resets either. Inferred, not checked: WebKit's window keeps the old page's
  view, and the web view with it, alive and audible behind the new profile.
- **Closing a single tab** has the same hole: `TabManager.close` and
  `closeTabs` also stop loading and remove the view, nothing more
  (`TabManager.swift:282-284`, `320-322`). A closed tab that plays sound
  waits for the same release.

## How well a private profile is kept apart

"Private profile" here means Guest, whose tabs are all private, and the
private tabs of any profile. A profile with a PIN keeps its data on disk as
any profile does: the PIN is a lock ([`privacy.md`](../privacy.md), Profile
PINs).

| Area | What the code does | Promise kept |
| --- | --- | --- |
| WebKit store | Private views take the non-persistent store and refuse a persistent one (`BrowserWebView.swift:154-159`, `241-242`; `WebsiteData.swift:207-215`). Guest has no persistent store (`WebsiteData.swift:76`). Normal profiles get a configured store in their own folder, never `dataStoreForIdentifier:` | yes, but gap 1 below: the old store lives on with its pages |
| Cookies, cache, localStorage | In the non-persistent store's memory; one store for a session's private tabs, dropped at the switch (`TabManager.swift:378`) | yes |
| History, suggestions | `recordVisit` and the icon fetch run for normal tabs only (`BrowserTab.swift:1779-1783`); the search screen passes `isPrivate` to suggestions (`AddressSearchView.swift:307`) | yes |
| Tabs and session on disk | The saved session leaves private tabs out (`TabManager.swift:193`); Guest's store and settings are memory (`ProfileStorage.swift:64-65`, `96-101`), its snapshots too (147) | yes |
| Downloads | Only PDFs: a private tab's file sits in `tmp/PDFs/` until the download is checked | as documented, but gap 5 (2026-12-03: nothing left after a switch, [The leftovers, measured](#the-leftovers-measured-2026-12-03)) |
| Userscripts, extensions | Guest has no folder, so an install throws (`UserscriptLibrary.swift:406`). Private values end at the switch (`ProfileContext.swift:55`) | yes |
| Content blocker | The compiled lists are shared and name no site; a private tab's per-site choices stay in `PrivateSession`, ended at the switch | yes |
| Now Playing | WebKit publishes it; for a private tab it sends an empty document title (measured, [`engine.md`](../engine.md), "Now Playing has one owner"). Hide What's Playing is off for Guest | gap 2 (2026-12-03: not a leak, [The leftovers, measured](#the-leftovers-measured-2026-12-03)) |
| App switcher snapshot | `PrivacyCover.isNeeded` covers a private tab on screen (`Packages/BrowserCore/Sources/BrowserCore/PrivacyCover.swift:41-44`), and every Guest tab is private | yes |
| Top Shelf | Cleared for Guest and for a PIN profile at each switch (`ProfileContext.swift:80-86`) | yes |
| Logs | `DiagnosticsLog.page` writes "(private tab)"; a search of the log lines that name a host found none for a private tab outside test flags | none found (a search, not a proof) |
| Phone remote | The state leaves private tabs and their pages out ([`privacy.md`](../privacy.md), Phone remote) | not audited beyond the docs |

### Gaps between the promise and the code, most serious first

1. **The previous person's pages keep running after a switch, private ones
   included.** [`privacy.md`](../privacy.md) (Profiles and Guest) says a
   switch "closes every tab, private ones included, drops the private
   store", and that private tabs never carry from one person to another.
   The code takes the tabs off the screen and drops the app's reference to
   the private store. The old private store lives as long as an old private
   web view does (`WebsiteData.swift:217-219` says so), and the pages keep
   their sound (this bug), timers and network requests until WebKit closes
   them. With page full screen or a held tab, that can last beyond a
   moment. The next person hears the previous person's private audio.
2. **Media Session metadata in Guest and private tabs, not measured.** Hide
   What's Playing is on by default only for a profile with a PIN
   (`BrowserSettings.swift:249-251`, `NowPlayingPrivacy.swift:17-19`). Guest
   has no PIN, so its web views keep the Media Session API
   (`BrowserWebView.swift:203-207`). The empty-title measurement covered the
   document title. In WebKit's source as I recall it
   (`MediaElementSession::computeNowPlayingInfo`), the Media Session branch
   sends the page's title, artist and artwork with no check for a
   non-persistent session. If that holds, a Guest's song title reaches the
   TV's Control Center and every iPhone remote in the house. Measure it with
   `scripts/sim/now-playing.py` and a Media Session test page in a private
   tab. Also, a change of Hide What's Playing reaches open normal tabs only
   (`BrowserViewController.swift:504`). **2026-12-03: not a leak.** WebKit
   blanks the Media Session title, artist and artwork for a non-persistent
   store, so the open private tabs the setting misses publish nothing of
   the page either; measured in [The leftovers, measured](#the-leftovers-measured-2026-12-03).
3. **Read Aloud of the old profile's article** may go on after the switch,
   a private tab's included (above).
4. **WebKit's GPU shader cache** (`Library/Caches/com.apple.WebKit.GPU/`,
   [`storage.md`](../storage.md), Files) is one folder for every profile and
   Guest. What it holds was not examined; probably low. **2026-12-03:
   real, and not low.** It held Guest's WebGL source, and a page in the
   next profile could time it; fixed, [The leftovers, measured](#the-leftovers-measured-2026-12-03).
5. **"Guest writes nothing"** ([`storage.md`](../storage.md),
   [`privacy.md`](../privacy.md)) leaves out the PDF that sits in
   `tmp/PDFs/` while it downloads. The private-tab section says it; the
   Guest sentences do not. **2026-12-03:** the sentences now say it, and a
   switch leaves no file ([The leftovers, measured](#the-leftovers-measured-2026-12-03)).

## Proposed fix (not built)

- `BrowserViewController.leaveProfile()` silences everything before its
  first `await` or dismissal: a leaving flag that `followCoveringScreen`
  obeys (or stop the display link first); for every tab with a web view,
  suspend its media for a new reason `.leaving` that nothing lifts, with
  `pauseMedia()` as the fallback; exit page full screen and put the window
  level back; stop Read Aloud; cancel the hand-back and `updateMedia`
  tasks. Then save, then dismiss.
- `NativePlayerSession.handle(.profileSwitched)` and `.profileLocked` set
  `ownerIsGone`, so the session ends without a hand-back.
- One teardown for every way a tab ends: `BrowserTab.tearDown()` suspends or
  pauses its media, cancels its tasks, clears the web view's delegate,
  removes the view and sets `webView` to nil; `BrowserWebView.close()` asks
  WebKit to pause, close its media presentations and close the page
  (WebKit's `_close`, behind a `WebKitRuntime` check) instead of waiting for
  the release. `close`, `closeTabs` and `closeForProfileSwitch` all call
  it.
- `updateMedia()` holds the tab weakly, and `leaveProfile` bumps
  `mediaUpdate`, so no old task keeps a tab alive or writes media state
  after the switch.
- [`design/profiles.md`](../design/profiles.md), Switching, step 1 says a
  video keeps playing under the picker; since covering screens suspend
  media ([`engine.md`](../engine.md), "Suspended, not paused") it is
  silent there. Correct the step with the fix.

## Tests that would have caught it

- **BrowserCore:** after `handle(.profileSwitched)`, a
  `NativePlayerSession` has `handsBack` false. It fails today
  (`NativePlayerSession.swift:50`, `106-107`).
- **BrowserCore:** move the order of a profile leave into a value type
  (`ProfileLeave.steps(tabs:)`, say) and test that "silence every tab"
  comes before the first step that waits, and that it covers the shown
  tab, the tabs playing behind, background tabs and private tabs.
- **UI, simulator:** `ProfileTests.testSwitchSilencesTheOldProfile` opens
  `/audio?autoplay=1` in the default profile, waits for its `audio=playing`
  beacons, switches to the alpha profile through the sidebar's picker, and
  fails on any beacon from that page after the card was chosen. `/audio`
  beacons every 2 s, which can miss a short burst, so the page needs a
  shorter interval for this test (`scripts/test-server.py`). Two variants:
  the switch from the phone (`BrowserUITests/PhoneClient.swift`), and Keep
  Playing with the audio in a background tab.
- **Debug check:** count live `BrowserWebView`s (in `init` and `deinit`) and
  log `Old profile: N web views still alive` two seconds after `Switched to
  profile N`. The UI test above fails when N is not 0. It catches any later
  reference that keeps an old page running.

## Side findings

- Each `PageMediaCenter` adds an audio interruption observer and never
  removes it (`PageMediaCenter.swift:91-109`). Each switch makes a new
  center, so after N switches one interruption writes N log lines.
  **2026-12-17:** fixed, [The interruption observer](#the-interruption-observer-2026-12-17).
- The old browser's idle-tab timer is never invalidated
  (`BrowserViewController.swift:599-603`). It holds the browser weakly, so it
  only keeps firing.

## Fixed so far (f3550e25)

Mechanisms 1 to 4, Read Aloud, page full screen, closing a single tab and
gap 1 above. The design chosen and the ways compared are in
[`engine.md`](../engine.md#closing-a-page), "Closing a page".

What each path does now (read from the code; the tests below ran):

- **Any switch** (the picker, the phone, a deletion, iCloud, a restore
  through `ProfileSwitch.reopen`) runs `leaveProfile` in the order of
  `ProfileLeave` (BrowserCore). Its first step, `silenceForLeave`, waits
  for nothing: the display link stops, so no closing screen lifts its
  suspension; every tab's media is suspended for `closing`, which nothing
  lifts; page full screen ends and the window goes back to its level; Read
  Aloud stops; the native player ends with no hand-back
  (`NativePlayerSession.handle(.profileSwitched)` now marks the owner as
  gone). Then the screens close, the session, the store and the cookie
  copy are saved, and every tab closes.
- **A tab close** (Close, Close All, the phone's Close, a script closing a
  tab) and the switch share `BrowserTab.close`: `silence`, then the web
  view leaves the screen and `BrowserWebView.close` asks WebKit to close
  the page (`_close`, checked by `WebKitRuntime` as `WebKitWebViewClose`,
  on the next turn of the run loop). Without `_close` the page ends with
  the view, its media already suspended. A dropped engine (idle tab,
  memory warning, cleared website data, a background tab's ended process)
  lets go of its view the same way.
- **A lock**: every tab's media is suspended for `locked` until the right
  PIN, the tabs playing behind included, Read Aloud stops, and a video in
  Picture in Picture ends with no hand-back (`.profileLocked`).
- `updateMedia` holds its tab and the browser weakly, and the leave drops
  an update already asked of WebKit before it clears Now Playing. The old
  browser's idle-tab timer stops at the leave.
- Two seconds after a close or a switch the diagnostics log says how many
  of the closed web views are still in memory ("Old profile's tabs: 0 of 1
  web views still in memory 2 s later").

Reproduced in the simulator (tvOS 27.2, Debug) with
`BrowserUITests/ClosedPagesTests`, run against main at b3c1e97c and with
the fix; `/audio?report=<id>` reports each play and pause and its position
every 0.25 s to the test server:

| Test | main | with the fix |
| --- | --- | --- |
| `testPickerSwitchSilencesTheOldProfile`: the page's `play()` is held under the picker, then a card is chosen | the log reads "Page media playing after durationchange (WebKit: playing)" after the choice, in the same second as "Switched to profile 2" (three runs) | no sound and no such line |
| `testPhoneSwitchSilencesTheOldProfile`: a private tab plays, the phone switches | the page still played 3.5 s and 4.2 s after the switch (two runs), no pause ever came | one pause, then nothing |
| `testClosingAPlayingTabSilencesIt`: the phone's Close on the playing tab | still playing 3.2 s and 3.4 s after the close | one pause, then nothing |
| "… web views still in memory 2 s later" | no such check on main | "0 of 1" in each test |

In the picker test the resume lasted under a second, too short for even a
keepalive report to leave the page before it went: "for a moment", as the
owner heard it. The BrowserCore tests: `NativePlayerSessionTests` "A
profile switch or lock hands no time back" failed on main (4 issues) and
passes; `ProfileLeaveTests` (4 tests) is new with `ProfileLeave`.

With WebKit's `_close` turned off for one run (the release fallback, not
committed) the three tests passed as well: the suspension is what silences
the pages, and in these cases nothing else held their web views. `_close`
stays for the cases the tests do not reach: a view WebKit's own
full-screen window holds, a task or callback that keeps one. That part is
read from WebKit's structure, not measured: a probe that closed a tab in
element full screen did not get the page into full screen from the phone.
On tvOS 27.2 in the simulator the bridge check passed `_close` (no
`WebKit bridge (WebKitWebViewClose)` line in the log).

No UI test covers Read Aloud, page full screen or the native player at a
switch, nor the lock: those parts are read from the code, with the
hand-back's rule tested in BrowserCore.

## The leftovers, measured (2026-12-03)

The three gaps that stayed open after f3550e25, each checked in the tvOS
27.2 simulator (Debug, main at `00282b28`) before any change, and the rest
of the class looked for. "Measured" means a run in the simulator; "read"
means WebKit's source (main at `c72cd68cd37d`,
[`research/2026-12-03-profile-leftovers-webkit.md`](../research/2026-12-03-profile-leftovers-webkit.md)),
which may differ from the WebKit tvOS 27.2 ships.

| What | Real? | How we know | Now |
| --- | --- | --- | --- |
| Guest's or a private tab's Media Session title, artist and artwork in Now Playing | no | measured: `/audio?autoplay=1&session=1` in Guest gave WebKit's player an item with `title = ""`, `trackArtistName = ""` and no artwork, while the same page in the default profile showed "Secret Song". Read: WebKit drops the metadata for a non-persistent store (280914@main), unless the app sets `_allowPrivacySensitiveOperationsInNonPersistentDataStores`, which it never does | not a leak; `ClosedPagesTests.testNowPlayingIsClearAfterASwitch` checks it |
| Any page's Now Playing item after a switch, a tab close or a lock | no | measured: after the phone's switch WebKit set `CanBeNowPlaying` false and the item to null within 0.5 to 1 s, and removed its player 2 s later; the same within a second after the phone's Close and after Lock After (a profile with a PIN and Hide What's Playing off). Read: a suspended element is no longer eligible for Now Playing, and the leave suspends every tab first | not a leak; `ClosedPagesTests` checks the switch and the lock |
| The native player's Now Playing item after a switch | no | measured: AVKit's player (`avkit-…` under the app) set `CanBeNowPlaying` false a second after the phone's switch | not a leak |
| The PDF in `tmp/PDFs/` after a switch | no | measured, four ways: Guest's PDF in the reader (in memory, never in `tmp/PDFs/` once checked), Guest's download on its way (589 KB of 3 MB when the switch came), a normal tab's PDF in the reader, and a normal tab's download on its way: `tmp/PDFs/` was empty 1 s after the switch every time. The tab's close cancels the download and removes the file; the reader's file goes when the last owner lets it go. Read: a cancelled `WKDownload` leaves its partial file for resuming, which is why the app removes it itself | not a leak at a switch; still on disk while it downloads, and after a crash until the next launch (as documented). `ClosedPagesTests.testGuestLeavesNothingBehindAfterASwitch` switches with a download on its way |
| WebKit's GPU shader cache | yes | measured, below | fixed: ended and removed at every switch, removed at every launch |

### The shader cache

WebKit runs one GPU process for the app. Metal keeps what it compiles for
that process in `Library/Caches/com.apple.WebKit.GPU/com.apple.metal/`
(and `com.apple.metalfe/`), and the process keeps more in memory (read:
ANGLE's program cache, keyed by the shader's source). Nothing in either
knows the profile or the store. `/shader-cache?mark=<mark>` compiles a
WebGL program named after the mark and reports how long the compile, the
draw and a pixel read back took:

| Run | First compile | The same program again |
| --- | --- | --- |
| Guest, then the default profile after the phone's switch | 1614 ms in Guest | 28 ms in the default profile |
| a second program in the default profile | 1072 ms | 25 ms |
| after the app was killed and launched again (a new GPU process) | | 21 to 29 ms |
| the folder deleted while the app was not running, then launched | | 1445 ms |
| the folder deleted under the running GPU process, then the switch | 1577 ms in Guest | 40 ms in the default profile |

The mark itself was in `functions.data` and `libraries.data` after
Guest's compile. So a page in the next profile, or after a relaunch, could
tell by timing which programs the previous person's pages had compiled,
and a site could plant one in Guest and look for it from the owner's
profile (the method of the ShaderGhost write-up and of arXiv 2606.26412,
neither tried on private modes). Guest's "writes nothing" was untrue for
it: the page's shader source stayed on disk until tvOS emptied Caches.

The GPU process ends by itself once no web content process needs it.
After a switch to a start page with no web view it ended within 2 s, and
the next program was cold. But in two other runs a web content process of
Guest's lived on after its page closed (WebKit's process cache), and the
GPU process with it: deleting the folder then freed nothing of what the
process held. Killing that web content process by hand ended the GPU
process 3 s later, and with the folder deleted the next profile compiled
Guest's program cold again (1889 ms).

Ways compared:

| Way | Closes the disk part | Closes the memory part | Cost | Risk |
| --- | --- | --- | --- | --- |
| Leave it, a known limit | no | no | none | the timing link stays within a run and across launches |
| Remove the folder at each launch | across launches | no | the first WebGL program and WebKit's own shaders compile again once per launch | none: no GPU process runs at launch |
| Remove the folder at each switch, under the live process | partly (what is written later may come back) | no (measured: still 40 ms) | as above, per switch | unknown what Metal does when its folder goes under it; it did not crash in the simulator |
| End the web content processes at a switch; the next profile's first web view waits for the GPU process to end and the folder to go | yes | yes | the next profile shows at once; its first page, its extensions' background pages and the PDF reader wait for the GPU process, beside the cookie restore that already holds them (1 to 3 s by hand, at most 5 s); every switch starts the next profile with a cold cache | private API (`_terminateAllWebContentProcesses`, `_gpuProcessIdentifier`), checked by the bridge, so a WebKit without them leaves things as before; a web view still alive would lose its process, and at that point the old profile has none |
| The same, but the leave itself waits for the GPU process before the next profile shows | yes | yes | the switch takes 1 to 3 s longer (at most 5 s), with the old profile's browser on screen meanwhile: its pages gone, a start page and its favourites still drawn, the picker already closed | as above |
| Kill the GPU process from the app | yes | yes | as the two above | no API for it; a sandbox may refuse the signal; WebKit would treat it as a crash |
| Turn WebGL off for Guest | for Guest's own programs | for Guest's own | WebGL sites break in Guest | leaves the other direction open: a Guest page can still time the owner's programs |
| A cache per profile | yes | yes | none | not possible: WebKit has no setting for the GPU process's folder, and one GPU process serves every store |

Chosen (coordinator, 2026-12-03): the fourth, with the second for a
launch. The runner-up is the fifth, the same privacy with a slower
switch: it was built first, and moved behind the next profile's gate so
that the old profile's start page does not stay on screen for seconds.
The cheapest, the second alone, costs nothing at a switch but leaves the
within-run link (below). Chromium does the like for Incognito (no GPU
disk cache for an off-the-record profile); WebKit and Safari have
nothing per store (read).

What the leave does now. Its last step (`ProfileLeave.Step.endProcesses`,
`WebKitProcesses.beginEnding`) stops the extensions' background pages,
ends every web content process in the pool of each web view made since
the last leave (each configuration the app makes has a pool of its own;
`WebKitProcesses.didMakeWebView` keeps them, weakly), and
goes on: the next profile shows at once. In the background it waits up
to 5 s for the GPU process to end (`ProcessExit` in BrowserCore, asking
`_gpuProcessIdentifier` and `kill(pid, 0)` every 100 ms), removes the
folder and logs "WebKit's GPU process ended within N ms of the old
profile's pages; its shader cache was removed". Meanwhile no web view is made:

- the new browser's engine gate (`isEngineReady`), which already waits
  for the cookie restore, waits for it too (`WebKitProcesses.ended()`),
  so the new profile's start page and toolbar show at once and its first
  page loads once the cache is gone;
- the extensions' background pages (8 s after a switch) and the PDF
  reader wait for it as well; an extension's popup or options page does
  not open while it runs (`isEnding`; a few seconds after a switch);
- every web view of the app is made by `WebKitRuntime.makeWebView` (the
  bridge's web view class is private to it, so the compiler holds every
  later one to it). One made while the end runs is logged as "A web view
  (…) was made before WebKit's GPU process of the old profile had ended",
  and the folder is removed at once. `ClosedPagesTests` fails on that
  line and on a warm compile in the next profile.

The upper bound: 5 s from the leave. A GPU process that still runs then
is not waited for further: the folder is removed anyway (removing it
under a live process frees the disk but not its memory, and Metal did not
mind in the simulator), the log says "still ran … its folder was
removed, and what it compiled stays in its memory until it ends", and the
next profile's pages go on. That much the code can guarantee; it cannot
end a process WebKit keeps. A launch removes the folder before the first
web view (`WebKitProcesses.removeShaderCacheAtLaunch`).

A switch to a profile that opens locked behind the picker (a deletion of
the open profile, a restore, iCloud) runs the same leave and the same
gate, so it ends with the cache removed. A lock does not end WebKit's
processes, by choice: the locked profile's pages stay behind the picker,
suspended, and ending their processes would reload every tab after the
PIN. Nothing runs a page for anyone else until a profile is chosen, and
choosing another profile is a switch, which removes the cache; the right
PIN brings back the same person.

What the runner-up that costs nothing at a switch (the folder removed at
launch only) would leave open: until the app quits, and tvOS can keep it
for days, any page in any later profile or in Guest can time whether a
WebGL program was compiled since the launch (measured: 28 ms against
1614 ms). A site can plant a program of its own for each visitor in
Guest and find it again from the owner's profile, which links the two,
and a page can test for the programs of sites that use WebGL (maps,
games, some players) to learn that the previous person visited them.
Guest's shader source also stays on disk until the next launch. Sites
without WebGL leave nothing to find.

Still open (known limits, [`ROADMAP.md`](../ROADMAP.md#known-limits)):
within one profile, normal and private tabs share the cache while the
GPU process lives; and a WebKit without the two private methods, or a GPU
process that outlives the 5 s, keeps it in memory until it ends.

### The rest of the class

Checked after a Guest session that loaded pages, played audio with Media
Session metadata, compiled WebGL, opened PDFs and switched away:

| Where | Found | Verdict |
| --- | --- | --- |
| `tmp/` | `PDFs/` empty after the switch; `com.apple.WebKit.WebContent`, `.Networking` and `.GPU` with no files, only empty `BlobRegistryFiles-…` folders (read: WebKit unlinks each blob file right after mapping it; a non-persistent store keeps blobs in memory) | not a leak |
| `Library/Caches` | the profiles' own folders, the shared block lists and the reader's rule list (no site), the diagnostics log (a private tab as "(private tab)"), `Favicons/` (written by normal tabs only; Guest added none), the app's own Metal cache for its interface (`Library/Caches/<bundle id>/com.apple.metal`), and the GPU process's folder | only the GPU folder was a leak (above) |
| `Library/Cookies`, `Library/WebKit`, `Library/HTTPStorages` | no cookie file for Guest; the other two absent | not a leak |
| Now Playing | above | not a leak |
| Tab pictures and Tab History's snapshots | Guest's and private tabs' stay in memory (`PageSnapshots`, `BrowserTab.snapshot`) and go with the old browser; `Library/Caches/Profiles/<id>/TabSnapshots` exists only for normal profiles, none for Guest | not a leak |
| The system's picture of the app (`Library/SplashBoard/Snapshots`) | one `.ktx`, black: `PrivacyCover` covered the profile with a PIN when the app left the front (one sample; tvOS did not take a new one for a Guest session in the same run) | not a leak as far as seen; its file is the system's |
| The pasteboard | tvOS has no `UIPasteboard` (unavailable in the SDK); the app keeps no copied text of its own | not a leak |
| The keyboard's learned words | measured: two made-up words typed into a Guest page's field through the app's prompt; the simulator's keyboard store (`Library/Keyboard/user_model_database.sqlite`, the system's, outside the app) gained counts only (`tium.wordsTyped`, `tium.totalWordsTyped`) and neither word, and no suggestion row showed | not a leak in the simulator; the TV's keyboard not checked |
| Downloads | only PDFs exist, above; Guest's PDF places (`PDFPlaces`) are `PrivateSession`'s and end with it, normal ones are emptied at every switch (`ProfileContext.activate`) | not a leak |
| Memory of the app | the Keep Blocking answers, private site choices, private values of userscripts and extensions and the private store end at the switch (`ProfileContext.activate`); the old browser and its web views go ("0 of N web views still in memory") | not a leak (read from the code, the web views measured) |

The class check is `ClosedPagesTests`: after Guest's session and the
switch it lists every file of the app's container written since Guest's
launch and fails on any outside the device's places, the next profile's
places, the log, the block lists and the system's picture of the app;
it fails when the next profile compiles Guest's WebGL program from a
cache; and with the test server reading the simulator's Now Playing
(`--now-playing-sim`, which `mise run ui:only` passes) it fails when
anything of the old page is still published after a switch or a lock.

Runs on this branch (2026-12-03): the Debug build of the app and the UI
tests for the simulator passed (build-for-testing), for the blocking
version and again for the gated one; `ProcessExitTests` (3) and
`ProfileLeaveTests` (5) passed. The measurements above were taken by hand
on main's build, with the test server's `/shader-cache` and `/pdf/slow.pdf`
pages and its Now Playing reader that the tests use.

The first UI run (2026-12-04, at 090766a5, tvOS 27.2 simulator, Debug):
`ClosedPagesTests` passed 5 of 6. `testGuestLeavesNothingBehindAfterASwitch`
failed on its timing check: the default profile compiled Guest's program
in 4.0 ms against 1898 ms the first time, and the log read "WebKit's GPU
process ended 0 ms after the old profile's pages". lldb on the running app
showed why. Each `WKWebViewConfiguration` the app makes has a process pool
of its own, and the leave asked WebKit's `_sharedProcessPool`, yet another
pool: it answered GPU process 0 while the GPU process ran, and its
`_terminateAllWebContentProcesses` ended nothing; the tab's own pool
named the GPU process. So the leave waited for nothing and removed the
folder under a live process, whose memory still held the program.

How the hand measurement missed it: it never ran the app's code. The
web content process was killed with `kill -9` from the Mac and the folder
deleted by hand, so what was measured was the remedy, not the calls the
app makes; and the bridge check only proves that a selector exists, not
that it acts on the pool the pages run in. The fix (aaa971fd and the
commit after it): every web view's pool is kept, weakly, as it is made
(`WebKitProcesses.didMakeWebView`), the leave ends the processes of each
and asks them for the GPU process, and pages that ran in pools naming no
GPU process are a logged fault ("None of the old profile's N process
pools named WebKit's GPU process"), never an end (`LeaveGPUProcess` in
BrowserCore, with its tests). The test fails on that line too.

The runs after the fix (2026-12-04, tvOS 27.2 simulator, Debug, load
about 10 to 30): `testGuestLeavesNothingBehindAfterASwitch` alone passed
at `1339395a`, then the whole class, `ClosedPagesTests`, passed 6 of 6 at
`3f0cdfdd`. On the way three failures came from the test, not the app, and
were fixed in it: run alone after a fresh install it read a stale
container before the first launch; WebKit's content rule list compiler
leaves `tmp/SerializedNFA…` while it compiles the block lists (no page in
it, deleted afterwards); and cfprefsd wrote the previous test's default
profile suite during Guest's session, so the window now opens once the
suites are still. The log's "ended within N ms" read 50, 67, 60, 63 and
61 ms in five switches; no "named WebKit's GPU process" or "made before"
line. `ProcessExitTests`, `LeaveGPUProcessTests` and `ProfileLeaveTests`
passed (11 tests).

## The leave's waits (2026-12-17)

`leaveProfile` awaited three things with no limit: the dismissal of the
screens over the page, each live normal tab's session storage from WebKit
(one tab after another), and WebKit's cookies for the Keychain copy
(`CookieVault.backUpNow`). Read from the code at `037feb4a`, a wait that
never ended did more than hold the switch:

- `ProfileSwitch.isSwitching` stayed set, and `open` and `reopen` return at
  once while it is set, so no later switch, restore or iCloud reopen ran.
- `ProfileActions.delete` and `deleteForGood` call `leave` (which calls
  `open`) and then delete the profile whether or not the switch ran. With
  `isSwitching` stuck, deleting the open profile from Settings, the phone
  or iCloud deleted it under its own browser.
- The Keychain write itself (`SecItemDelete`, `SecItemAdd`) is synchronous
  on the main thread, so no async limit can cover it; one that hung would
  stop the whole app, not only the switch. What the backup awaits is
  WebKit's `getAllCookies`.

### Ways compared

What is at stake if a wait gives up: the session storage of a tab that
did not answer (the copy read at the last save stays; sites treat it as
per-tab and losable, and every browser drops it when a tab closes), and
the Keychain copy of the cookies, a backup against tvOS emptying WebKit's
files (WebKit's own store keeps the cookies; the copy is the last one the
5 s debounce wrote, and the next open of the profile backs up again once
its restore is done). Nothing else waits: the session, the library and the
store are written synchronously.

| Way | Ends the hang | Data kept | Cost and risk |
| --- | --- | --- | --- |
| A. A limit per wait; past it the switch goes on, the log says which wait gave up, and each late answer is made harmless | yes | everything but the newest session storage of a tab that did not answer, and a Keychain copy newer than the last backup | a stuck switch takes at most 8 s; the work that timed out runs on in the background and holds the old browser until it answers |
| B. A limit per wait; past it the switch is cancelled and the profile stays | yes | the same on disk; the stuck tab's session storage stays in its live page and could be saved later if WebKit recovers | the leave is one-way after its first step: every tab's media is suspended for `closing`, which nothing lifts, the native player ended without a hand-back, the display link stopped, the picker or PIN pad closed. Undoing each is new code that runs only on a fault. The next save waits on the same stuck call. The person who asked to leave stays in the previous person's profile, Guest's private tabs and a PIN profile included. A deletion of the open profile would go on to delete it under its browser unless every caller learned to check |
| C. One limit for the whole leave, the leave going on in the background past it | yes | as A | the steps that wait for nothing would run late, after the next profile is active: `closeForProfileSwitch` removes private tabs' snapshots from `ProfileStorage.current`, which would then be the next profile's; a late save of the old session races the new browser |
| D. Leave it unbounded (main) | no | as A while it waits | the switch, restores and deletions of the open profile are stuck until the app is killed |

Chosen: A. It is the only way that ends the hang without new undo paths
and without keeping one person in another's profile, and it loses nothing
that WebKit does not still hold. B's one gain, the stuck tab's session
storage, is per-tab data every browser loses at a close. The runner-up is B
for a profile with no private tabs and no PIN, which is not worth a second
path.

### What the leave does now

`ProfileLeave.run` (BrowserCore) runs the steps in order. A step that
waits gets at most `Step.limit`: 2 s for the screens (a non-animated
dismissal ends on the next frame), 3 s for the session storage and 3 s for
the cookies (the launch restore's limit). Past it `Deadline.wait` gives up
without cancelling the work, the switch goes on, and the log says
"Profile leave: … within N s". Steps that wait for nothing run in line, so
the save and the close are done before the next profile is made. The
total is at most 8 s.

How each late answer is made harmless:

- **Session storage.** The tabs are read all at once, so a page that never
  answers costs only its own tab's newest copy. A late answer finds its
  tab closed (`refreshSessionStorage` checks that the web view is still the
  tab's) and is dropped; the save already wrote the copy read before.
- **Cookies.** `CookieVault.abandonBackup` bumps the backup's generation, so
  the read still waiting writes nothing when it answers. Without it, a late
  answer that came after the deletion of the open profile
  (`ProfileActions.delete` deletes its Keychain items once the switch
  returns) and before the next profile's restore started a new generation
  would put the deleted person's cookies back into the Keychain. The
  Keychain keeps the last copy written whole.
- **The screens.** Nothing waits on a late dismissal. Not checked: whether
  a screen that never finished its dismissal stays over the next profile's
  browser when the window's root changes.
- **The old browser.** The work that timed out holds the old browser until
  it answers. Its notification observers were never removed, so on the
  next trip to the background it would have run
  `applicationDidEnterBackground` and saved its emptied tab list over its
  profile's session. Its six observers are now `NotificationObservation`s,
  dropped in the close step. The diagnostics line "… web views still in
  memory 2 s later" will count a tab held by a session storage read that
  never answered.

Tests (`ProfileLeaveTests`, BrowserCore, a 1-minute time limit on the
suite): stand-ins for UIKit, WebKit and the Keychain whose waits answer
only when the test lets them, or when the test is cancelled. Four are new:
a leave where no wait answers still ends, with every save and close done
before it returns and each wait reported; a leave whose waits answer in
time ends at once and reports nothing; with the steps' own limits, a
screen that never closes is given up on (2 s); and the limits add up to
at most 10 s. Run on 2026-12-17 (macOS, `mise run test:only`):

| Runner | Result |
| --- | --- |
| main's loop (`for step in steps { await perform(step) }`, put back for one run) | the first two of those fail: "Time limit was exceeded: 60.000 seconds", then nothing timed out and the saves had not run (6 issues, 64 s) |
| the same, with stand-ins that ignore cancellation | the time limit is recorded at 60 s, then the run hangs: Swift Testing waits for every task of a test, and one suspended in a continuation nothing resumes never ends (stopped by hand after 7 minutes) |
| with the limits | `ProfileLeaveTests` 9 of 9, `NotificationObservationTests` 2 of 2, `DeadlineTests` 2 of 2 |

The second row is why the stand-ins answer on cancellation: a suite time
limit catches a test that waits too long only if the test can stop.

## The interruption observer (2026-12-17)

`PageMediaCenter.init` added a block observer for the audio session's
interruptions and dropped the token, and a notification center keeps a
block until `removeObserver` is called with its token. Each switch makes a
new center, so after N switches one interruption wrote N log lines. The
center now holds a `NotificationObservation` (BrowserCore), which removes
the observer when released. The browser's six observers had the same
shape; they held the browser weakly and did nothing once it was gone, but
see the old browser above.

The class check: `mise run lint:observer-tokens`
(`scripts/lint/observer-tokens.py`) fails on a block observer whose token
is dropped, unless `scripts/lint/observer-tokens.allow` lists it as made
once per launch with why (12 entries: the app delegate's, the singletons'
and the static ones). On `037feb4a` it fails on seven: the media center's
and the browser's six. `NotificationObservationTests` (2) shows the
premise (a dropped token's block runs on, three runs for three dropped
observers) and the fix (dropped observations run 0 times, a held one once,
then 0 after its owner goes). The app has no unit test target, so no
package test drives `PageMediaCenter` itself.

Commits: `64004827` (the observers and their lint), `ca60646d` (the
leave's limits). In the simulator (tvOS 27.2, Debug) the switch still
passes `ProfileTests/testPickerSwitchesProfiles` and the two switch tests
of `ClosedPagesTests`, and `e2e:quick` passed 85 of 85. No run reached a
timed-out wait outside the stand-ins.

## On the TV, by script, 2027-01-02

Device checklist item 80 on the Apple TV (tvOS 27.3.1, main `94eff752`),
between Guest and a test profile that was made for it and removed. The page
(`/audio?report=`) sends every play and pause at once and its position four
times a second, with requests that outlive the page, so a sound of a quarter of a
second after the switch would show.

| Switch | Under the picker | Last report after the choice | GPU process ended after | The same WebGL program, before and after |
| --- | --- | --- | ---: | --- |
| Guest to the other, picker | stood at 5.75 s for 5 s | none | 114 ms | 204 ms, 72 ms |
| The other to Guest, picker | stood at 5.74 s for 5 s | none | 115 ms | 69 ms, 72 ms |
| Guest to the other, phone | | its `pause`, 0.05 s | 111 ms | 70 ms, 70 ms |
| The other to Guest, phone | | its `pause`, 0.10 s | 110 ms | 74 ms, 71 ms |

- **No sound of the old page.** No `play` and no position came after any choice. The
  old page processes and the GPU process were gone from the TV's own list of
  processes, and the log counted 0 web views left 2 s later.
- **No compiled program left.** A program out of the cache takes 4 ms there
  ([measured](2026-12-22-gpu-process-outlives-switch-after-media.md)); each was
  compiled anew.
- **The next profile's page plays,** in a new GPU process.
- **A link that comes during a switch** (`-WBTestSlowSwitch 2`) opened in Guest,
  and was not among the other profile's tabs at its next launch.
- **Control Center** showed no card before or after a switch, and neither "Secret
  Song" nor "Secret Artist". It shows none for any page
  ([why](2026-11-08-control-center-no-audio.md)), so this says little. What Now
  Playing holds cannot be read on the TV by script; in the simulator it is empty after a
  switch (`testNowPlayingIsClearAfterASwitch`). Two more switches, with the page not
  muted, were made for this, and ended like the four above.

Not checked: by ear, and the iPhone's remote. The owner can do both any time, and
neither keeps this open. Script: `profile-switch.mts`
([scripts](../research/2027-01-02-open-bugs-on-the-tv/)).

What stays as a known limit ([`ROADMAP.md`](../ROADMAP.md#known-limits)): the
shader cache within one profile, and a WebKit that cannot end its processes.
