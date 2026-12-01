# After a profile switch the old profile's audio played for a moment

Status: open

On the owner's Apple TV (build `87c47ac`), sound from the profile being
left played for a moment after a switch, as if the old profile's pages had
not gone. The owner calls it minor and asked why, and whether a private
profile is well sandboxed. Nobody has reproduced it.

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
| Downloads | Only PDFs: a private tab's file sits in `tmp/PDFs/` until the download is checked | as documented, but gap 5 |
| Userscripts, extensions | Guest has no folder, so an install throws (`UserscriptLibrary.swift:406`). Private values end at the switch (`ProfileContext.swift:55`) | yes |
| Content blocker | The compiled lists are shared and name no site; a private tab's per-site choices stay in `PrivateSession`, ended at the switch | yes |
| Now Playing | WebKit publishes it; for a private tab it sends an empty document title (measured, [`engine.md`](../engine.md), "Now Playing has one owner"). Hide What's Playing is off for Guest | gap 2 |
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
   (`BrowserViewController.swift:504`).
3. **Read Aloud of the old profile's article** may go on after the switch,
   a private tab's included (above).
4. **WebKit's GPU shader cache** (`Library/Caches/com.apple.WebKit.GPU/`,
   [`storage.md`](../storage.md), Files) is one folder for every profile and
   Guest. What it holds was not examined; probably low.
5. **"Guest writes nothing"** ([`storage.md`](../storage.md),
   [`privacy.md`](../privacy.md)) leaves out the PDF that sits in
   `tmp/PDFs/` while it downloads. The private-tab section says it; the
   Guest sentences do not.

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
- The old browser's idle-tab timer is never invalidated
  (`BrowserViewController.swift:599-603`). It holds the browser weakly, so it
  only keeps firing.
