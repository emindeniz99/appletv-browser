# Bugs

Problems the owner hit while using the browser, newest first. Each entry
says what happened, what we know, and its status. A fixed bug keeps its
entry with the commit that fixed it. Planned features live in
[`ROADMAP.md`](ROADMAP.md); this file is only for things that misbehave.

## Open

### A held Play/Pause over playing media often never reaches the app (2026-11-08)

`FocusTransitions.testHoldPlayPauseOpensMenuWhileMediaPlays` fails in
many runs in the tvOS 27.2 simulator: the menu does not open and the
page's audio pauses, as if Play/Pause had been tapped. On one simulator
it failed 5 of 6 runs on `a576970` (before the profiles merge) and 2 of
8 on `03b54f4` (main after it); runs of `fix/comparison-bugs` fail and
pass the same way. It is a regression of neither.

What happens, from an `os_log` probe in `pressesBegan`, `pressesEnded`,
`pressesCancelled` and the hold recognizer (simulator, 2026-11-08): in a
passing run the app gets `pressesBegan` for Play/Pause, the hold
recognizer begins 0.6 s later and cancels the press, and the menu
opens on its end. In a failing run the app gets no Play/Pause event at
all: tvOS gives the whole press to the Now Playing player (WebKit's, for
the page's `<audio>`), which pauses. So nothing in the browser's own
press handling can fix it; opening the menu on the press's end instead
of its start did not change the failing runs.

Open: whether the Apple TV routes the press the same way (the owner
asked for this hold on 2026-11-08, so it worked there at least once),
and what makes tvOS choose. The phone's held Play/Pause
(`openMenuKeepingMedia`) does not depend on it.

### Possible: Safari may drop a phone's pairing after a week without a tap (2026-11-08)

Possible, not observed: the owner has never lost a pairing this way.

WebKit announced in March 2020 (Safari 13.1, iOS 13.4) that Safari
deletes "all of a website's script-writable storage after seven days of
Safari use without user interaction on the site". That covers
`localStorage`, IndexedDB, sessionStorage and service worker
registrations, and cookies a page sets from script; cookies a server sets
are not capped. Only days Safari is used count, and WebKit's
tracking-prevention page defines interaction as "a user click, tap, or
keyboard entry", not scrolling. Home Screen web apps keep their own count,
and since iOS 14 WebKit exempts their first-party domain.

The loader keeps the phone's pairing in `localStorage` ([`remote.md`](remote.md),
Pairing), so a phone that does not tap the remote's page for a week of
Safari use could lose it. It would then scan the code again and the TV
would list it twice. Open on TV's Shortcut keys live in the same storage
([`design/open-on-tv.md`](design/open-on-tv.md)).

Not confirmed for iOS 27: how the days are counted now and how Home Screen
copies behave. Reports conflict: in WebKit bug 211775 a reporter saw
Safari keep `localStorage` past the cap while cookies went, and the bug
was closed as a duplicate with no statement on the storage.

Mitigations:

- Any tap on the remote's page counts, so regular use never triggers it.
- The Home Screen copy has its own count and the exemption.
- The TV could mark a phone not seen for weeks as stale in Settings, so
  the duplicate is easy to remove.

Sources: <https://webkit.org/blog/10218/full-third-party-cookie-blocking-and-more/>,
<https://webkit.org/blog/11338/cname-cloaking-and-bounce-tracking-defense/>,
<https://webkit.org/tracking-prevention/>,
<https://mjtsai.com/blog/2020/03/26/safari-13-1-third-party-cookie-blocking-and-7-day-script-writeable-storage/>,
<https://bugs.webkit.org/show_bug.cgi?id=211775>.

### A scriptlet exception written with another alias turns nothing off (2026-11-08)

Found by the rule comparison ([`testing.md`](testing.md#comparing-the-conversion-with-ubos-and-adguards-reading)),
not on a page. uBO and AdGuard match a scriptlet exception to its rule by the
scriptlet and its arguments, whatever name either uses. The engine matches
them by text (`RuleFactory.filterOutExceptions`, keyed on the rule's
content), and the converter keeps each rule's own alias: an exception
written `site.example#@#+js(set, Object.prototype.x, undefined)` becomes
`//scriptlet("ubo-set", …)`, while the rule it should turn off, written
`+js(set-constant, …)`, becomes `//scriptlet("ubo-set-constant", …)`, so the
scriptlet still runs on that site. 8 exceptions in `ads` on the 2026-11-08
lists, on 7 sites (`set`/`set-constant`, `aopr`, `acis`, `google-ima` and
`prevent-fetch` aliases). Open: the
fix is to match exceptions by the library's canonical name (the comparison's
`canonical()` does that) where the engine applies them, or to write every
uBO alias as its canonical name in the rewrite.

### Control Center shows nothing for a page's audio (2026-11-08)

On the owner's TV a live radio stream played in a page, kept playing in
the background, and the iPhone's Apple TV Remote showed it as Now
Playing, but the TV's own Control Center (hold the TV button) showed
nothing playing for the app.

Since 2026-11-07 WebKit alone publishes the page's media to Now Playing
([`engine.md`](engine.md#page-media)), from its GPU process, as a player
under the app (`com.apple.WebKit.GPU/local.appletvbrowser`). WebKit's
source (`MediaElementSession::computeNowPlayingInfo`, main branch) sets
`allowsNowPlayingControlsVisibility = !page->isVisibleAndActive()`, and
`MediaSessionManagerCocoa` turns it into MediaRemote's client visibility:
`AlwaysVisible`, or `NeverVisible` while the page is visible in a window
that is active. The behaviour comes from Safari on the Mac, where the page
in front needs no Now Playing controls.

Measured in the simulator (tvOS 27.2, `WebBrowser-Testbed-MH`,
`/audio?autoplay=1`, 2026-11-08): `mediaremoted` logged the player as
`NeverVisible` while the app was in front, and `Visibility changed from
NeverVisible to AlwaysVisible` in the same second the app went to the
background. Control Center opens over the app without sending it to the
background, so over the app in front WebKit's player is hidden. The
iPhone's remote evidently ignores the flag. Not checked: Control Center
itself (the simulator here runs without a screen, so it cannot be opened),
and whether it shows the player once the app is in the background.

What does not help: `MPNowPlayingInfoCenter.playbackState` alone (documented
for macOS only, and it adds a second player with no metadata);
`MPNowPlayingSession` (takes `AVPlayer`s, not WebKit's player);
`-[WKWebView _requestActiveNowPlayingSessionInfo:]` (in WebKit's testing
category; tvOS 27.2's WebKit does not respond to it, so it cannot even be
logged).

On the TV (owner, 2026-11-08, radio.garden): TV button once, so the app
went to the Home Screen and WebKit's player became visible by the rule
above, then Control Center: still no Now Playing tile. So visibility is
not the whole story on the device.

What else stands out: before the app published anything,
`mediaremoted` in the simulator logged `activePlayerPath changed from
<(null)>` only when the app's own player appeared; WebKit's player sits
under its GPU process (`com.apple.WebKit.GPU`, its own pid) with the app
as parent. Apple names two conditions for an app to become the now
playing app (WWDC22, session 110338): a remote command handler, and an
audio session that is not mixable. The app's own session has been
mixable since the source A change above, and the app registers no
command.

A trial to compare on the TV, built and off by default:

- `-WBAppNowPlaying YES` (`AppNowPlaying`): while the shown tab, or the
  tab playing behind it, has a page element that played sound, the app
  publishes `MPNowPlayingInfoCenter` itself, in front and in the
  background: the title and site (in a private tab "Private Tab" only),
  position, rate 1 or 0, a live stream when there is no duration, and
  `playbackState`; play, pause and toggle commands go to the element
  through `PageMediaCommand.script`. It clears when the page has no such
  element. Every closure given to MediaPlayer is made in a `nonisolated`
  function (docs/crash-audit.md). The log says `App Now Playing:
  published, playing` (or paused) and `App Now Playing: cleared`.
- `-WBExclusiveAudio YES`: the app's audio session without
  `mixWithOthers`. This undoes the source A precaution, so it is a
  separate switch.

In the simulator with both on, `/audio?autoplay=1`: `mediaremoted` made
the app's own player (`local.appletvbrowser`, the app's pid) the active
player path with `playbackState = Playing`, and TVSystemUIService and
PineBoard asked it for its queue. Whether Control Center then shows a
tile, and whether the hardware Play/Pause still pauses the page in front
(the app's command handler may now take it), only the TV can say. Try
`-WBAppNowPlaying YES` alone first, then with `-WBExclusiveAudio YES`.

On the TV (coordinator, 2026-11-08, radio.garden): with
`-WBAppNowPlaying YES` no tile, and a Play/Pause tap still paused the
page; with both switches still no tile. Both stay off by default.

`MPNowPlayingSession` is the one route left untried: it publishes Now
Playing for `AVPlayer` instances, so it would need a silent stand-in
player beside WebKit's real one. Not built, for two reasons: AVKit's own
player, which publishes through it, showed no tile in the TV's Control
Center either on 2026-11-07 (engine.md, Page media), and a silent player
whose state must be kept in step with a page it does not play is a
second source of truth for every command.

Then on the TV (coordinator, 2026-11-08): Apple's Music app playing,
Control Center showed a Now Playing card (artwork, title, artist,
progress, the three buttons) and a waveform in its top bar. So the tile
exists in tvOS 27.2 and ours is missing for a reason on the app's side;
the 2026-11-07 note about AVKit's player deserves a second look (that
player may not have been the active one, or was paused).

A third variant, built and off by default: `-WBNowPlayingSession YES`,
together with `-WBAppNowPlaying YES`, publishes through an
`MPNowPlayingSession` (tvOS's own Now Playing API) around a silent
`AVPlayer` with no item, with `automaticallyPublishesNowPlayingInfo` off,
the info and commands on the session's own centers, the session made
active (`becomeActiveIfPossible`, its completion made outside the main
actor) and `beginReceivingRemoteControlEvents`. In the simulator the log
read `App Now Playing: session active` and `mediaremoted` made the app's
player the active one, `playbackState = Playing`. Suggested TV order: all
three switches (`-WBAppNowPlaying YES -WBExclusiveAudio YES
-WBNowPlayingSession YES`), then without the exclusive session.

On the TV with all three (coordinator, 2026-11-08, private tab,
`/audio?autoplay=1`): still no card. The log at that moment:
`Page media playing`, `Audio session interrupted: began`, `App Now
Playing: published, playing`, `App Now Playing: session active`, and no
`ended`. The interruption is of the app's own session, in the second the
page starts: with `-WBExclusiveAudio` the app's non-mixable session and
the one WebKit's GPU process plays under compete, and the app's loses. An
interrupted session is not playing, and Apple's rule wants the now
playing app's session active and not mixable; a mixable one, the other
way out, is not eligible at all. That looks like a dead end for any
publisher in the app's own process while WebKit plays the sound in
another: the eligible session is WebKit's, and WebKit hides its player
while the page is visible and active (above). Private tabs are not left
out by the app (its trial publishes "Private Tab"); WebKit does publish
an empty title and no parent application for a private tab's
non-persistent store, which would leave its own player with nothing to
show either way.

Later the same day (owner, main `a8633ce`): a page video in our own
`AVPlayerViewController` (Play Video) showed no card either, so the cause
is app-wide, not WebKit's. Audit: the native player sets the session to
`.playback`/`.moviePlayback` with no options but never activates it,
leaving that to AVPlayer, right after the page media it replaces was
paused, which can make `PageMediaCenter` deactivate the app's mixable
session; nothing else clears Now Playing or turns commands off, and
`UIBackgroundModes` has `audio`. Trial switch `-WBNativeSessionActive
YES`: the native player activates its non-mixable session itself before
it starts. Every native player start now logs `Native player audio
session: <category>, <mode>, options <n>`; options 1 would mean
`mixWithOthers` carried over into the player.

Parked (2026-11-08). The interruption line now logs its reason
(`AVAudioSessionInterruptionReasonKey`), whether the app was suspended
and whether other audio plays, for the next look. The switches stay off.
Next steps if this is picked up again: try a normal tab with all three
switches (the TV run used a private tab), and read the reason the new log
line gives; then check whether WebKit's
`_allowPrivacySensitiveOperationsInNonPersistentDataStores` and a
`WKWebView` kept out of the "visible and active" state while Control
Center is up change WebKit's own player, rather than publishing a second
one.

TV run of the native-player switch (main `24aca9d`, private tab, `/video`,
hold Play/Pause, then hold the TV button): with `-WBNativeSessionActive
YES` and without it, the video played in the native player with
subtitles and Control Center showed no Now Playing card. Both runs logged
`Native player audio session: AVAudioSessionCategoryPlayback,
AVAudioSessionModeMoviePlayback, options 0`, so the session was
non-mixable either way and activating it early changes nothing. (The first
switch-on run showed the player paused at 00:00; a clean rerun played, so
that pause is not attributed to the switch.) The next test is the one the
audit left: a bare tvOS app with only an `AVPlayerViewController`,
installed on the same TV, to learn whether any app of ours gets a card.

### The film site's source A stays at 00:00 in the page on the TV (2026-11-08)

On the Apple TV (private tab, build `9f8e6b0`), a click on source A's
player (JW Player in a frame from `embed.example`) started playback: the
frame probe logged `video ev=play` and `ev=playing` at `ready=4`, then the
app logged `Page media playing (WebKit: playing)` and, in the same second,
`Page media stopped (WebKit: playing)`, then `ev=suspend` with the network
idle. JW showed 00:00 and did not move; a second click did the same. Play
Video plays source A in the native player, and source B plays in the page.

What the log says: WebKit still called the page's media playing, so the
"stopped" came from the page's own report: a `pause` (or the element
muted, or `emptied`) right after `playing`. The probe did not log `pause`
then, and the app's line did not say which report it was.

What is different about source A: its video is loaded before Play
(`readyState` 4 and a `stalled` before the click), so WebKit starts the
sound at once; source B starts loading on Play (`readyState` 0). The app
activated its own non-mixable `.playback` audio session on the "playing"
report, within milliseconds of WebKit activating the session it plays
under in its GPU process. A non-mixable activation interrupts another
non-mixable session, and WebKit pauses its media on an interruption.
Source B's sound only starts a second later, after the app's activation.
That would explain a pause that only the TV shows: the simulator's audio
sessions never interrupt each other (its log had no interruption at all).
It is the likely cause, not a proven one.

Ruled out in the simulator (`WebBrowser-Testbed-BG`, Debug, the same
lists): blocking (no rule in the six built lists blocks the playlist or
the `.jpg` segments: the one `.mp4` rule for the site's frames is
first-party only, and the segment hosts are third parties); the click
(it reaches JW, as on the TV); the app's autoplay rule, menu suspension
and page full screen (each would have logged). Source A plays in the page
in the simulator, before and after the change.

Changed (branch `fix/open-bugs`): the app's audio session mixes with
others, so it cannot interrupt WebKit's; interruptions of the app's own
session are logged; the "Page media" line names the report behind it
(`Page media stopped after pause (WebKit: playing)`); the frame probe also
logs `pause`, `ended` and `volumechange`, with the time and whether the
element is muted. Open until the TV shows source A playing in the page;
if it still stops, those lines say what stopped it.

### Three phone remote e2e checks failed once under load (2026-11-08)

A run of `scripts/remote/e2e.mts` (and the old `e2e.mjs`) on main
`f75edca`, Debug, in a fresh simulator, gave 50/53: "Menu opens the menu,
and the phone lists its controls in sections" (no focused control), "a
tap on a listed control presses it" and "Select presses the focused
control". The Mac was building and testing for three or four other agents
at the time. Not reproduced on `68e5b6c` with this branch: 53/53 five
times (Debug three times, Release once, and Release in a freshly erased
simulator). Suspected load: the three checks waited at most 8 s for focus
to land in a new screen, and printed nothing about what they saw. They now
wait up to 20 s and print, pass or fail, what the phone last saw: the
screen's id, its sections and controls, the focused control and the
elapsed time (`after 1218 ms: screen 3, 4 sections, 33 controls, focused
button …`). Open until a failing run's lines say more.

### WebKit stopped the app while updating Now Playing (2026-11-06)

Found in the TV's crash reports: at 22:27:36 on 11-06 a WebCore assertion in
`Style::Resolver::~Resolver` stopped the app. The stack runs from WebKit's
own Now Playing timer (`MediaSessionManagerCocoa::updateNowPlayingInfo`)
through `HTMLMediaElement::isNowPlayingEligible` into `Page::~Page`: a page
was destroyed while its media session was still being listed, so the last
reference to it went inside that loop. That points at a web view released
while its page still had media. Not reproduced. Open: close a tab, or let
a page process end, while its video or audio plays, and read the crash
reports afterwards; if it repeats, pause the page's media before the web
view goes.

Tried on 2026-11-08 (simulator `WebBrowser-Testbed-BG`, branch
`fix/open-bugs`, Debug with Address Sanitizer), with `/audio?autoplay=1`
playing each time: Close Tab from the menu four times (the menu suspends
the page's media first, since `7abc25a`, after this crash), a tab closed
from the phone remote's tab list four times with nothing in between (the
log shows the audio playing until the close), and the page's web content
process killed (`kill -9`) three times. No crash, no crash report, no
sanitizer report; the app played the next tab or the reloaded page each
time. Address Sanitizer instruments the app, not WebKit, whose own
assertion this was, and the simulator's WebKit is a release build, so a
miss here says little. Still open; nothing changed for it.

### kur.doviz.com's page process ends every minute or two (2026-11-07)

The diagnostics log shows `Web content process ended on
https://kur.doviz.com/serbest-piyasa/amerikan-dolari; reloading` three
times between 16:03 and 16:06 UTC, while the owner was on the page; the app
reloaded it each time. That was G's build at `03da5f5`.

Traced in the simulator (`WebBrowser-Testbed-BG`, main `7d3a4b5`, Debug,
blocking on, 2026-11-08): the page's web content process grew without
pause, 945 MB after 30 s, 1.7 GB after 2 min, 2.8 GB after 6 min, and the
page navigated its own main frame again after about 2 min without giving
any of it back (WebKit's log: 2.1 GB "after the page load"). The
simulator's processes have no memory limit (RunningBoard: "not jetsam
managed"), so it never ended there in 7 minutes. An Apple TV gives a web
content process far less, so the TV's endings every minute or two fit
WebKit killing it at its memory limit, over and over, as the page grows
again after each reload. That is the page's own memory, not the app's.

The app's part: the log could not say why a process ended. WebKit says
it only through a private delegate call
(`_webView:webContentProcessDidTerminateWithReason:`), which it calls
instead of the public one when both exist (a `kill -9` of the process in
the simulator reached only the private one, as reason 3, a crash). The tab
now gets the reason and the line reads `Web content process ended on …
(memory limit); reloading` (or `crash`, `CPU limit`). The reload keeps the
place: scrolled to 2,000 points on `/readability`, the process killed, the
page came back at 2,000. Open until a TV log names the reason for this
page; if it is the memory limit, the page needs blocking of whatever grows
(its chart and ads were not separated here), not a change to the reload.

## Fixed

### A page's watchdog replayed its video under the native player (2026-11-08)

Found in the comparison with other TV browsers
([`research/2026-11-08-comparison.md`](research/2026-11-08-comparison.md),
C10): a Nebula fork's author measured players with a resume watchdog that
restarted the page's video within a second of the pause, so it played and
decoded alongside the native player, with the sound doubled and stutter on
1 GB Apple TVs.

Cause: opening the native player only paused the page's video (a script's
`pause()`, or WebKit's pause-all for a video in another origin's frame).
Nothing stopped the page from calling `play()` again. Reproduced by
`PlayerAndSignIn.testWatchdogStaysPausedUnderTheNativePlayer` on `/watchdog`,
whose script plays the video 300 ms after any pause: before the fix the
page reported `paused=false` with its time running under the player.

Fixed in the commit that adds `MediaSuspension.nativePlayer`: after the
pause, the page's media is suspended (`setAllMediaPlaybackSuspended`, as
for the menu) until the player closes, Picture in Picture included, and
the suspension ends just before the page's video is moved to the player's
position. The test now finds the video paused with its time still under
the player, and at the player's position after Menu. Keep Playing is not
affected ([`engine.md`](engine.md#page-media)).

### HTTP sign-in and certificate errors showed nothing useful (2026-11-08)

Found in the comparison (C24, two user requests to another tvOS browser).
A site behind HTTP Basic or Digest authentication showed only the
server's 401 text, and a page with a certificate WebKit refused ended in a
three-second toast with the system's error text over a blank tab.

Cause: the navigation delegate had no
`webView:didReceiveAuthenticationChallenge:completionHandler:`, so WebKit
went on without credentials, and a TLS failure fell through to the
generic error toast. Reproduced by `PlayerAndSignIn.testBasicSignIn`,
`testDigestSignInAsksAgainAfterAWrongPassword` (no prompt) and
`testCertificateErrorNamesTheHost` (no screen), against the test server's
`/auth/basic`, `/auth/digest` and its self-signed HTTPS port.

Fixed in the commit that adds `HTTPSignIn`: a Basic or Digest challenge
from the page's own host asks for a user name and password with the TV
keyboard (a challenge from another host, such as a frame or an image,
goes on without asking); a wrong password asks again, three times at
most. The credential goes to WebKit for the session only, in the tab's
own data store, so a private tab's ends with the private store; the
browser stores and logs neither. The certificate check stays WebKit's: a
refused certificate stops the load, the tab stays on what it showed, and
"This Connection Is Not Secure" names the host and what failed, with Go
Back only. There is no way to open such a page anyway; the app has no
policy for one ([`engine.md`](engine.md#sign-in-and-certificates)).

### Agent access read "no window" under the native player (2026-11-08)

Found while fixing the privacy cover: `AgentInspector.capture` started
from `browser.view.window`, which is nil while the native player is full
screen (UIKit takes the presenting view out of its window). So `wb -- ui`
and the phone remote's screen list read nothing exactly while a video
played. Reproduced by
`PlayerAndSignIn.testAgentReadsTheScreenUnderTheNativePlayer`: the test
phone's `ui` answered `screen: no window`.

Fixed in the commit that makes `capture` start from the scene's window
(`SceneDelegate.window`, as the phone's press watcher does since the
profiles branch). The test now reads
`BrowserViewController > AVPlayerViewController`. The concurrency lint's
`view-window` rule, which refused attaching views and gesture recognizers
to `.view.window?`, now also refuses reading `browser.view.window`; it
flagged the old line, and `PhoneScreen.start()`'s fallback is in its
allowlist.

### Any paired phone could drive a profile with a PIN while it was open (2026-11-08)

Found by the owner: while a profile with a PIN was active and unlocked on
the TV, any paired phone, another family member's too, could read its
tabs and pages and control it. The phone remote respected the PIN only
while the TV itself was locked behind its picker; a phone's session had no
lock of its own. Fixed on `fix/phone-pin-per-session`: every phone session
to a profile with a PIN starts locked (`SessionLocks`, per session, in the
server), gets only the locked state and its own pad, and is refused every
other command until that phone types the PIN; switching to a profile with
a PIN, a new PIN, Lock After and the TV's sleep lock every session again
([`remote.md`](remote.md#profiles)). Tests: `SessionLocksTests`,
`RemoteServerTests.sessionLocks` (a second session stays locked while the
first is unlocked, over real sockets), e2e.mts and e2e-secure.mts (connect,
locked, the PIN in the panel, controls work).

### Settings > Profiles: a profile's row closes Settings (2026-11-08)

Found by the phone remote's e2e on `feat/profiles-phone` in the tvOS 27.2
simulator: Select on a profile's row (or Add Profile) in Settings >
Profiles closed Settings and showed the start page, instead of opening
Edit Profile; a real Select (`axe key 40`) did the same as an agent press,
with and without a phone connected. The launch had the phone remote's test
secret, so the accessibility runtime was running. The picker's long press
opens Edit Profile normally, so the e2e goes that way. Not yet checked
without the remote, or on the TV; `ProfileTests` reach Edit Profile through
Settings and would show it.

Fixed on `feat/profiles`: Edit Profile (and its PIN pad) is now pushed in
Settings' own navigation (`NavigationLink`, `navigationDestination`) instead
of a full-screen cover presented from a row of the Form, and
`ProfileTests.testAddAndDeleteProfileInSettings` and
`testPINLocksAndUnlocks` go through Settings > Profiles to Edit Profile, the
PIN pad and Delete. Why the cover closed Settings was not found.


### A paired phone could open a locked profile without its PIN (2026-11-08)

Found while building the phone's profiles (step 6): after Lock After, the
picker covers a profile's pages until its PIN, but a paired phone still
got that profile's tabs, page and favorites in its state, and its Back
(`PhoneScreen.back`, which closes the screen on top) or Home (which
dismisses what is presented first) closed the picker and left the pages
open without the PIN. Fixed on `feat/profiles-phone` (6c87bc5): while
`ProfileLockState.isLocked`, `RemoteState.make(locked:)` drops the pages,
tabs, favorites, prompt, Now Playing and This Site (tested in
`ProfilesRemoteStateTests`), and `PhoneRemote` answers `locked` to every
command but a switch, a PIN key, a listed control and Select. The e2e
locks a profile in the simulator and checks both.

### A fresh install crashed at its first launch, and hid it (2026-11-08)

Found by `ProfileTests` in the simulator after deleting the app, and by
the block list agent on its fresh simulator: the first launch died with
SIGSEGV on a WebKit work queue inside `removeDataStoreWithIdentifierImpl`.
The profiles build removed the feasibility probe's identifier store from
`AppDelegate`, before WebKit had made any data store. The flag that runs
the removal once was set before it, so every later launch skipped it and
nothing reported the first (the crash marker's line in the diagnostics log
was the only trace). Fixed on `feat/profiles`: the probe's folders go with
the old layout's at launch without WebKit; the identifier store goes only
once a profile's store exists, only when `fetchAllDataStoreIdentifiers:`
lists it, and the flag is set after WebKit answered. The class: a launch
that runs only once must not be the only launch a test sees, so the profile
UI tests run on a fresh install (testing.md, Profile tests).

### The phone missed presses while the native player was full screen (2026-11-08)

`PhoneScreen.start` attached its press watcher to `browser.view.window`,
which is nil while the native player is presented full screen (the
browser's view leaves its window, as the privacy cover found). A phone
that connected then never had its screen list refreshed by a Siri Remote
press. Fixed on `feat/profiles`: the watcher goes on the scene's window
(`SceneDelegate.window`), which also stays the same across a profile
switch. The concurrency lint now refuses `.view.window?.addGestureRecognizer`,
`addSubview` and `insertSubview` (rule `view-window`).

### Two test profiles opened as one (2026-11-08)

`-WBProfile` named a profile it made "Test" and the id's first four
digits, so `aaaaaaa1` and `aaaaaaa2` got the same name; the second was
refused as a duplicate and the launch opened the last profile instead.
`testProfilesKeepSiteDataApart` failed with the second profile reading the
first one's data. The name now carries the whole id, and a refused profile
is logged.

### The hosts group stayed pruned against lists that were off (2026-11-08)

Found while making block list choices per profile, not on a page. The
`hosts` group (AdGuard DNS filter) drops every `||host^` rule another
group already blocks (`HostPruning`), so its JSON depends on which other
lists are on. The app chose a group's JSON by the group's own lists only
(`BlocklistPlan.entries`, `needsConversion`), so with EasyPrivacy (or any
list of another group) turned off it kept the bundled hosts group, pruned
against that list: hosts only that list and the DNS filter named went
unblocked though the DNS filter was still on. With profiles, two profiles
with different lists would also have shared one hosts group. And when the
TV did convert the hosts group, it pruned only against the lists it had
fetched itself: in the simulator, with uBlock quick fixes off, the group
came out at 144,349 rules instead of 33,942, near WebKit's 150,000.

Fixed in e542a14: the lists a hosts group is pruned against are part of the
group (`BlocklistGroup.prunedAgainst`, kept in the index of converted
groups), so a change in another group converts it again, and the TV
fetches the pruning lists it has not cached before it prunes. Test:
`BlocklistSharingTests` "The hosts group is converted again when the lists
it is pruned against change".

### The app switcher showed a private tab's video (2026-11-08)

On the owner's TV (main at 178592f or later), a private tab's video
playing in the native player showed on the app's card in the app
switcher. Device checklist item 25 had passed for a private page, whose
card is black.

Cause: `coverIfPrivate()` added a black view to the browser's own
`view.window` and returned silently when that was nil. The native player
is presented full screen, and UIKit then takes the presenting view out of
the window, so under the player there was no window to cover. Measured in
the simulator (tvOS 27.2, Release) with a log line in the new cover: over
a private page "browser's view in a window: yes", over the player "no",
with one window in the scene both times (AVKit presents in the app's
window, not its own). Reproduced by
`FocusTransitions.testPrivacyCoverOverPrivatePageAndNativePlayer`: before
the fix it found the cover over the private page and failed with "no
cover over a private tab's native player".

The same check missed two more ways private content reaches the screen:
Picture in Picture keeps a private tab's player while a normal tab shows,
and the menu's tab thumbnails and All Tabs show private tabs' snapshots
and titles over a normal tab.

Fixed in the commit that adds `PrivacyCover`: on resigning active the app
shows a black window of its own, one level above the scene's highest
window, so it covers the browser's window, the native player and WebKit's
page full-screen window alike, and needs no `view.window`. It is shown
without being made key, so focus stays where it was, and hidden again on
becoming active. `PrivacyCover.isNeeded` (BrowserCore, tested) decides:
the shown tab is private, the native player's tab is private (kept apart
from the tab, which may close during Picture in Picture), or a screen
other than the player is over the page while any tab is private. The
same UI test now passes, and `testNoPrivacyCoverOverNormalTab` checks
that a normal tab's page and player are not covered. App switcher
screenshots in the simulator: black over the private tab's player, the
video over a normal tab's. Not yet checked on the TV; the menu and
Picture in Picture cases are checked by the unit test only.

### "Not protected" banner sat under the status bar (2026-11-08)

On the owner's iPhone (Safari, iOS 27.2), the yellow "Not protected"
banner at the top of the phone remote's page ran under the status bar;
the iOS simulator did not show it. The loader put it as a bare `div` at
the top of the body, and nothing in the page used the safe areas, though
the viewport asked for `viewport-fit=cover`. The owner chose to leave it
for the React rewrite of the page.

Fixed by the React panel (`abf8991`): the banner is part of the panel's
column, which pads itself with `env(safe-area-inset-*)`, and the
loader's own screens do the same. In Safari on the iOS 27.2 simulator
(iPhone 17) the banner sits below the status bar in light and dark. Not
checked on the owner's iPhone yet, which is where the bug showed; it
stays to be confirmed there.

### Tab History showed a private tab's earlier pages to the phone (2026-11-08)

Found while adding the phone's held Back, which opens Tab History. Over a
private tab the phone's screen list keeps only the browser's own controls,
those with an accessibility identifier, and Tab History's rows have one
(`tabHistory.page`). The texts the list hides named only each private
tab's current page: its title, address, host and site. A row for an
earlier page on another host (a search before the result, say) reached a
paired phone with its title and full address. It could be reached before
the phone command too, by opening Tab History with the Siri Remote while
a phone was connected.

Fixed in `a7faa1d`: `PrivateTabs.revealingTexts` adds every page of the
tab's navigation tree, and `PhoneScreen.privateTexts` uses it. The test
`PrivateHistoryTests` reproduced it first: with the old texts the earlier
search page's row was listed; with the fix only Close is. Not checked on
the TV.

### Menu buttons flashed white as focus moved (2026-11-08)

On the owner's TV (build 24aca9d), moving focus in the Play/Pause menu
made other buttons turn white for a moment, seemingly at random.

Reproduced in a simulator (tvOS 27.2, Release) by filming the menu with
`simctl io recordVideo` and reading every frame. Two glitches:

- **A whole row lit up.** On the first press after a pause, or on Up or
  Down into or out of a row, every other button of the row turned white
  with its white label on it, then faded out. Seen on PAGE,
  LIBRARY and THIS SITE (from Find to Reader, PAGE's other four buttons
  went white), in 7 to 13 frames of every run. Two things cause it: the
  `GlassEffectContainer` around each row, and `.glassProminent` with a
  clear tint (commit 5dd978a made every menu button one). On PAGE sweeps,
  taking out either was enough (none in two runs each); Up through the
  rows still lit rows with either one left, and stopped only with both
  gone (none in three runs). A darker backdrop, a container spacing of 0
  and no focus sections changed nothing.
- **The button focus left went blank white.** `ChromeButtonLabel` turns
  its label white when `isFocused` goes false, at once; the glass behind it
  stays white for one to two frames, and once 0.4 s. With `.glass`, which
  fades instead, a plain switch would have made it 4 to 6 frames.

Fixed in the commit that adds `scripts/ui/menu-flash.py`: the menu's rows
are plain stacks; `ChromeButton` and This Site's quick buttons use
`.glass`, tinted with the accent while a switch is on (`chrome(isOn:)`,
still one style type, so a switch stays one button); and the label turns
dark at once on focus and fades back to white over 0.35 s, as the glass
does (a fade in as well left the button gaining focus blank for two frames
on a move down a row). Screenshots look the same as before.
`mise run menu-flash -- <sim-udid>`
([`testing.md`](testing.md#menu-buttons-flashing-white)) films the presses
that showed both and fails on more than two light buttons in a frame or a
white button with no label: before the fix, 43 frames with a row lit and
115 blank buttons; after it, none in three runs. Not checked on the TV.

### A list turned on in Settings never took effect, and nothing said so (2026-11-08)

The owner turned on Fanboy's Annoyances (catalog list `adguard-122`) on
the TV (main `aa29d66`). The log showed the fetch, `Block list adguard-122:
new text, 2131 KB in 0.4 s` at 11:58:13 UTC, and then nothing about block
lists while the app stayed in front and played video: no `Converted block
list group …` line, no new `Block lists ready`, and no error in Settings.

Cause: a minute earlier the owner had also turned on Web Annoyances
Ultralist (`adguard-201`), whose fetch the log showed as `fetch failed`.
Its address in AdGuard's catalog is a file of 33 lines with no rule in it,
only eight `!#include filters/<name>.txt` lines. The app took that for an
error page (`looksLikeFilterList` wanted at least one rule), and would have
refused the includes anyway (`FilterListText.includeURL` allowed no folder
in the name; uBlock Origin allows any file below the list's folder). Both
lists are annoyances, so they share a group. Converting the group fetched
the Ultralist again, found it "not a filter list", and returned nil with no
log line, so Fanboy's Annoyances, in the same group, never converted
either. The over-limit exit first suspected was not it: with Fanboy's
Annoyances the annoyances group is 31,769 rules.

Reproduced in a simulator (Release build of main, both lists turned on in
the choices): `Block list adguard-201: fetch failed in 0.6 s`, then only
the bundled annoyances group compiled, as on the TV. With Fanboy's
Annoyances alone the group converted in 1.1 s and compiled in 3.2 s.

Fixed in the commit that adds `BlocklistConversionTests`:

- a list of only `!#include` lines counts as a filter list, and an include
  may name a file in a folder below the list's (never `..`, an absolute
  path or a `%`);
- every way a conversion stops is a `ConversionFailure` that the log
  writes with the group, the step and the numbers, and Settings > Ad
  Blocking shows under the compiled lists; `convert` throws instead of
  returning nil, so a new exit cannot be silent;
- the log also names the groups a refresh converts and why, the start of
  each conversion, a fetch failure's reason, and the app leaving the front
  in the middle of a conversion.

Checked in the same simulator with the fix, in the state the TV was in
(Ultralist's fetch failed and backed off, Fanboy's Annoyances waiting):
`Block list groups to convert: annoyances (no JSON made from exactly its
lists; new text in adguard-122)`, `Converting block list group annoyances:
lists adguard-4, fanboy-cookiemonster, adguard-122, adguard-201,
ublock-unbreak; 6188 KB of filters`, converted to 34,864 rules in 1.4 s,
compiled in 4.0 s, `Block lists ready: 369607 rules`. With an HTML page
put in place of the Ultralist's cached text, the log said `Block list group
annoyances was not converted (reading the lists): adguard-201 is not a
filter list (42 bytes); it keeps its last good JSON` and Settings > Ad Blocking
showed the same line under the compiled lists. Not yet seen on the TV.

Still true after the fix: one list that cannot be read holds back its whole
group, the other new lists in it included. Settings and the log now say
which list and why.

### During and after page full screen, the menu opened with nothing focused (2026-11-08)

Found checking Site's Player in the simulator (tvOS 27.2): once a page had
gone full screen, the menu, This Site and every other screen opened over
the page (during the full screen, or after Menu brought the page back)
showed with no button focused, the focus guard logged `Focus was on a
covered view; handed back to …` to no effect, arrows did nothing, and Menu
sent the app to the background. `/page-fullscreen` shows it without any
video, so it was there before Site's Player; with Native Player the
player's own presentation moved focus off the page and hid it.

Cause, read with `UIFocusDebugger` and lldb: while WebKit's full-screen
window was key, UIKit had the browser's window remember its focused item,
the page's surface (`_rememberedFocusedItem`, nil before full screen), and
the window kept it after it was key again, since focus never left the
surface. Every later focus update from the window was sent there, so a
screen presented over the page left focus on the surface under it; the
guard's request from that screen was refused because it did not hold
focus ("This environment does not contain the currently focused item").
Making the surface refuse focus under a presented screen did not help (the
debugger still called it focusable) and broke focus after Find and the
search screen. Hiding the surface for one focus update did: focus moved
into the menu and the window forgot the item.

Fixed (`98415a8`): each time the browser's window takes the key status
back from WebKit's (going full screen, during it, and coming back),
`BrowserViewController.takeFocusBack` hides the surface for one focus
update, then hands focus to the screen on top. UI test
`testSitesPlayerKeepsThePageFullScreen` opens the menu during and after
full screen; it failed on the menu during full screen before the fix.

### One hiding rule WebKit could not parse took up to 249 others with it (2026-11-08)

Found by the rule comparison (`mise run rule-compare`,
[`testing.md`](testing.md#comparing-the-conversion-with-ubos-and-adguards-reading)),
not on a page. The converter sends an element hiding rule (`##`) to WebKit's
JSON unless it sees an Extended CSS operator at the top of the selector, and
it joins up to 250 hiding selectors of the same sites into one JSON rule.
WebKit drops a `css-display-none` rule whose selector list does not parse,
with every selector in it (WebCore's `ContentExtensionParser.cpp`: "Skip
rules with invalid selectors"). On the 2026-11-08 lists 344 selectors WebKit
rejects went into the JSON: uBO-only operators (`:remove-attr()`, `:others()`,
`:remove-class()`, `:matches-path()`, `:shadow()`, `:watch-attr()`), uBO's
HTML filters (`##^script:has-text(…)`), Extended CSS operators nested in
`:has()`, a `:has()` inside a `:has()`, and EasyList's `##selector { style }`
rules. WebKit skipped 313 JSON rules (229 in `ads`, 14 to 24 in each other
group), and 520 valid selectors of other rules went with them.

Cause: ours, in what reaches the converter. Fixed in `b519419`
(`ConverterInput.hidingRule`): before conversion, a hiding rule with an
Extended CSS operator anywhere, or a nested `:has()`, gets the Extended CSS
marker (`#?#`); `##selector { style }` becomes a CSS rule (`#$#`, or `#$?#`
for `remove: true`), as uBO reads it; a rule with an operator only uBO has,
or uBO's HTML filtering, is dropped, since neither WebKit nor Extended CSS
can apply it. The comparison then finds no JSON rule WebKit skips in any
group. `SafariListConverterTests` takes such rules through the converter and
fails without the change. The EasyList style rules (39 `#$#`, 3 `#$?#` with
`remove: true`) now apply as uBO applies them.

### A scriptlet emptied every inline script with an "x" in it (2026-11-08)

On a site (simulator, lists ready, Web Inspector), the page stayed blurred
with no age dialog: of its 65 inline scripts, 38 were emptied, and none of
the 65 contained an "x". uBlock filters has a rule for the site,
`+js(rmnt, script, /\/interstitial\?|\\x/)`, meant to empty a script that
contains a literal backslash-x. It reached the page as `/\/interstitial\?|\x/`,
where `\x` means a plain "x", and remove-node-text emptied every script with
one, the one that builds the dialog among them.

Cause: two places in the vendored SafariConverterLib (audit finding 16).
`ScriptletParser` turned `\\` inside a quoted argument into `\`; AdGuard's
own parser removes a backslash only before the argument's own quote. And the
converter's rewrite of uBO rules split on `", "` and put each piece in
double quotes as it was; uBO splits on unescaped commas, reads `\,` as a
comma and keeps every other backslash. Both are unchanged upstream.

Fixed in the commit that adds `ScriptletArgumentTests`: the parser keeps
`\\`, and the uBO rewrite reads arguments as uBO does and quotes them for
the parser. The test takes rules with `\\`, `\"`, `\'`, `\/` and `\,` in
both syntaxes through the whole pipeline to the arguments the scriptlet
function receives; all six cases fail with the vendored files as they were.
On `/scriptlet-escapes` with the site's rule for 127.0.0.1
(`-WBTestAdvancedRules`, simulator, Release): before, `plain=emptied
escape=emptied`; after, `plain=ran escape=emptied`; without the rule, both
ran.

Scan of the six groups' input (2026-11-08 lists): 776 scriptlet rules have
a backslash in an argument (382 uBO, 394 AdGuard syntax). 149 now reach the
scriptlet with other arguments:

- 73 uBO rules were dropped before (a `"` inside an argument broke the
  rewrite) and now apply;
- 17 keep a double backslash (12 uBO, 5 AdGuard syntax), the bug above;
- 51 uBO rules with `\,` now get a comma instead of `\,`;
- 8 others, such as `/x/g,_` now split into two arguments as uBO splits it,
  and `\"` in a uBO argument keeping its backslash (in a regular expression
  `\"` and `"` match the same).

Two rules are still dropped, as before: one whose domain part is a regular
expression (the rewrite takes the first `(` of the whole line) and a generic
one with exceptions.

For the next rule that is too broad for a page, whatever the cause, the
advanced rule guard ([`engine.md`](engine.md#the-advanced-rule-guard))
stops a remove-node-text rule that empties more than 30% of a page's inline
scripts, or a hiding rule that takes out an element over half the screen
and leaves the page scroll-locked or blurred, on that site, and reloads the
page once without it. With the old parser it would have caught this one:
on `/rule-guard` the same kind of rule emptied 10 of 11 scripts and was
stopped.

### Dark Reader's popup stayed on "Loading, please wait" (2026-11-08)

Found when extensions' popups became reachable (Settings > Extensions >
Popup): Dark Reader 4.9.135's popup never drew its panel in the
simulator, though `runtime.sendMessage` to its background answered.

Cause: `fontSettings` is one of the namespaces whose calls do nothing,
and the shim answered every call but `getAll` with `undefined`. The popup
calls `chrome.fontSettings.getFontList(list => list.map(…))`, so the
callback threw and the promise its start waits for never settled.

Fix: a list getter (a name ending in `getAll` or `List`) of such a
namespace answers an empty list (`be0d6de`). Test:
`ExtensionPortShimTests.emptyLists`.
Checked in the simulator: the popup shows Dark Reader's panel with the
page's host.

### Pages loaded ads for 8 minutes after a new build (2026-11-08)

After an install whose bundled block lists differed from the compiled
ones, the TV's log showed `Block list ads: compiled 117992 rules in
482.5 s`, then the other five groups in 0.9 to 9.9 s. No list was
attached until the first one compiled, so pages loaded with ads.

Cause: two things. A launch attached only lists compiled under their new
names, though the store still held the six lists the last run used (the
log removed them at the end, `Removed old block list
wb-blocklist-ads-9d8f6d2a743820ac` and five more); with every group's
JSON new, nothing was attached until ads compiled. And the 482.5 s was
not a slow compile: the app went to the background one second after
launch and stayed there 468 s (`App in the background` 08:59:30 to
`App in front` 09:07:18), suspended, and the compile finished 14 s after
it came back. The log's clock counted the suspension. The JSON is not
slow to compile: the same file compiles in 5.0 s on a Mac (264 MB
footprint), and the earlier build's ads group compiled in 9.9 s on the TV.
The first launch of that build had ended 12 s in, during the ads compile
(a relaunch), and its temporary file was swept at the next launch.

Fixed in `b2d5db1`: a launch attaches each group's
previous list from the store before anything compiles, swaps in each new
list as it compiles, and removes the old ones only when every group is
done, so a relaunch in the middle finds them again; with no previous list
(first install) the smallest groups compile first; the update runs in a
background task; the compile time leaves out time the app was suspended
and logs the peak footprint. Tests: `BlocklistSwapTests`. In the
simulator, a list change now has the old lists attached within the launch
second instead of nothing for 7 s, and a first install blocks with its
first group after 2 s instead of 10 s ([`engine.md`](engine.md#compiling-once)).
Not yet seen on the TV.

### The screen saver came on while a page video played (2026-11-08)

On the owner's TV a page's video was playing when tvOS showed the screen
saver. The diagnostics log around it read `Page media stopped after pause
(WebKit: playing)`, then `Page media playing after volumechange`, back
and forth: the page's own player sent `pause` and `playing` reports while
WebKit said the media played the whole time.

Cause: the screen-awake flag and the audio session followed the page's
reports, and WebKit's state only overruled them when it said "none" or
"suspended" (`PageMediaSession.confirmed`). Each flapped `pause` let the
idle timer run. tvOS counts idle time from the last press, not from the
moment the flag goes off, so during a film watched without touching the
remote one flap was enough for the screen saver (the last part is
inferred, not measured).

Fixed in the commit that adds `PageMediaSession.verdict`: WebKit's
"playing" keeps the screen awake and the audio session active whatever
the reports say (unless what plays by the reports is only muted loops);
only WebKit's "none" or "suspended", or its "paused" (or no answer) with
reports saying nothing plays for 5 s, let the screen sleep. The app asks
WebKit again when that grace runs out, since WebKit does not say when its
state changes. Test `flappingReportWhileWebKitPlays` flaps a report every
10 s for 10 minutes and checks the screen is never released; with the
old rule the first `pause` released it (worked out from the old
`confirmed`, which returned the reports unchanged for "playing"; the old
code was not run against the new test).

### The menu's PAGE row ran off both screen edges (2026-11-08)

On the owner's TV the Play/Pause menu was cut off left and right. Pause
Blocking had been added to the PAGE row inside `if let blocking =
state.siteBlocking`, which made nine buttons (the menu's rule is eight at
most) and removed the button where it did not apply (the rule is to dim
it). Fixed in the commit that adds `testMenuRowsFitTheScreen`: Scroll Mode
moved to the GO row, Pause Blocking is always in PAGE and dimmed without a
site. The test opens the menu on a page and on the start page and checks
every row for at most eight buttons, all inside the screen; with the fix
taken out it fails at "menu.toggleMode on /find is cut off".

### Menu in a choice list in This Site closed the whole panel (2026-11-08)

Found while regrouping This Site: Menu in a choice row's list (Pointer
Mode, and the new quick row's Request As) closed This Site instead of
going back to it. Settings' lists went back as expected. The focus UI
test `testThisSiteListsAndPrivacyRows` reproduces it: with the fix taken
out, it fails at "Menu in Pointer Mode's list left This Site" on code
that was unchanged from main. Why This Site differs from Settings was not
found; both close on Menu with an `onExitCommand` around their navigation
stack (`PanelContainer` and `SettingsView`). Fixed in `b4a9f86`: the list
(`ChoiceList`) handles Menu itself and goes back. A page of its own for
This Site's Privacy & Security rows had the same problem even with its
own handler, so those rows unfold in place instead.

### The TV could sleep while source B's film played (2026-11-08)

Found while tracing source A in the simulator: source B's video played in
the page, yet the log said `Page media stopped (WebKit: paused)` a second
after Play and never said "playing" again. The screen-awake flag and the
audio session follow that state, so the TV could have gone to sleep, and
background audio would have stopped, during the film.

Cause: the app trusted WebKit's own playback state over the page's reports,
and WebKit answered "paused" for this video (an HLS stream that starts
loading on Play) from its first frames on: twelve requests a second apart,
all "paused", while the time advanced. After `playing` the page sends no
more reports, so nothing corrected it. Fixed (`d118412`): WebKit's state
still wins when it says the page has no media or its media is suspended,
but not "paused"; a real pause reaches the reports as a `pause` event
(`PageMediaSession.confirmed`, test `webKitPausedIsNotTrusted`). After the
fix the same steps logged `Page media playing after play (WebKit:
playing)` and nothing else while the film played.

### The app quit when a page's video went full screen (2026-11-08)

The TV's crash report at 06:34:45 (build `7e2ff19`): an Objective-C
exception from UIKit's `_screenBasedFocusUnsupported`, raised by
`requestFocusUpdate(to:)` in `BrowserViewController.followPageFullscreen()`
as WebKit reported the page entering or leaving full screen. The request
asked to move focus into the screen on top, whose view was in no window at
that moment (a screen mid-presentation), and UIKit aborts for that.
Fixed: every focus request in the app goes through
`BrowserViewController.requestFocus(into:)`, which does nothing while the
view is outside a window, and `scripts/lint/concurrency-callbacks.py`
flags any other `requestFocusUpdate(to:)`.

### Play Video did nothing after the phone closed the player (2026-11-08)

Found checking the film site on the TV with agent access: Play Video on
the "Close" source played, the player was closed with Menu over agent
access, and every Play Video after that logged `Play Video skipped: the
tab changed or something is on screen` until the app restarted. AVKit
calls `playerViewControllerDidEndDismissalTransition` only when the
remote's own Menu closes the player. The phone remote's Back, agent
access, and opening an address while the player was up all closed it with
`dismiss`, so the session never ended: the position was not saved, the
page's video did not resume, and the stale player blocked the next one.
Fixed: `BrowserViewController` overrides `dismiss` and ends the session
after any dismissal that takes the player off screen (not for Picture in
Picture), and Play Video ends a stale one before it checks.

### A film site's framed player failed in the native player with a 404 (2026-11-07)

On a film site the video player is a frame from source B, whose file
sits on `s230.media-b.example`. The page showed the player (1:33:49), but
Play Video failed: the diagnostics log said `Native player failed:
NSURLErrorDomain -1100 The requested URL was not found on this server.`
The same site plays inline on an iPad (its WebKit has Media Source; tvOS
WebKit has none, so the native player is the only way here).

Cause: the native player took the Referer from the top page and sent it
only to the page's own site, so a video on another site went with no
Referer at all. A browser sends the requesting document's origin
cross-site (strict-origin-when-cross-origin), and the requesting document
of a frame's video is the frame, not the top page. Hosts with hotlink
protection answer 404 to anything else.

Evidence: `/hotlink` on the test server reproduces it in the simulator
(the page on 127.0.0.1 frames a player on localhost whose files answer 404
unless the Referer has the frame's origin). WebKit's own requests from the
frame carried `Referer: http://localhost:8270/` and got 200; Play Video
before the fix sent none, got 404 and logged the same `-1100`.

Fix (branch `fix/media-referer`): `MediaRequest` follows
strict-origin-when-cross-origin exactly, from the frame's address as
WebKit reports it (`WKFrameInfo`) for a video or captured stream in a
subframe; cookies still go only when the video, its frame and the page
are one site; the player sends the page's user agent. After it, `/hotlink`
(HLS and `?kind=mp4`) played with the frame's address as Referer and no
cookie, in the simulator and on the TV (private tab, build `727d74948ba1`).

The site's other source (source A, JW Player in a frame on
`embed.example`, found by agent AB with Web Inspector) serves its HLS
master as `master.txt` in text/plain and its segments as `.jpg`. AVPlayer
refused that even with the right Referer (`AVFoundationErrorDomain
-11850` on `/hotlink?kind=txt`); the player now reads the first bytes of
such an address and plays a playlist as HLS (`PlaylistSniff`), which
played. Whether that is all that site needs is for the owner's
retest on the TV.

### Five focus UI tests fail on main (2026-11-07)

`BrowserUITests/FocusTransitions` failed 5 of 21 on unmodified main
(`332fe39`, simulator, agent V): `testNativePlayer` ("Focus is wrong on the
native player: browser.surface … holds it"), `testContextSlotPlaysVideo`,
`testContextSlotSendsEnter`, `testFitToWidthInThisSite` and
`testPageDialog`. They passed when they were written.

Neither the app nor the tests had regressed. No test server answered on
`127.0.0.1:8200` during that run, so every page loaded empty (the tree
dump shows a blank document). These five are the only tests that need a
page's content; the other sixteen need only a page to exist, so they passed
and hid the cause. Per test:

- `testNativePlayer`: no video, so a held Play/Pause found nothing to play
  (the code's "No video on this page" path) and focus stayed on the
  surface.
- `testContextSlotPlaysVideo` and `testContextSlotSendsEnter`: no video
  and no active field, so the menu's context slot stayed empty.
- `testFitToWidthInThisSite`: no 1000-pixel column, so the zoom stayed at
  100%.
- `testPageDialog`: no script, so no alert.

Checked in the simulator (agent W, `WebBrowser-Testbed-W`): with the server
up, all 21 pass on main `2eda268` and the five pass on `332fe39`. With
`TEST_RUNNER_WB_SERVER` pointed at a closed port, the same five fail with
V's five messages, word for word. No bisect was needed: no commit broke
them.

Fixed in the test (`0eec3b0`): a test that opens a page first asks the
server for `/` and stops with "No test server answers at …"
([`testing.md`](testing.md#focus-tests-in-the-simulator)). With it, on
`fix/focus-tests` merged with main `b4f43a1`: the class passed 21 of 21
twice in a row, and against a closed port two tests stopped after 5 s with
that message.

### The search screen threw an exception as it opened (2026-11-07)

Found in the TV's crash reports by `scripts/device/crashes.sh`, not seen by
the owner: at 19:20:52 the app stopped with an `NSException` raised in
`-[UISearchController initWithSearchResultsController:]`, called from
`AddressSearchController.init` when the menu's Search ran `presentSearch()`.
The accessibility runtime was on, so it was an agent's run (agent access or
the phone's screen list). The report holds no exception message. In the
tvOS 27.2 simulator's UIKit (24K150; the TV runs 24K122) the method's only
raise is for a nil results controller, and `AddressSearchController` always
passes a new `UIHostingController`. The build's commit is unknown (binary
`c4915d74`, launched 19:17); `install.sh` now records every build's UUID so
the next report names its commit. Open: try the menu's Search with agent
access on in the simulator, several times and right after another panel
closes.

Explained (coordinator, 2026-11-07): that build was the coordinator's
typing experiment, not a product build. Its fourth search-screen variant
("bare") passed a nil results controller to see whether the iPhone
keyboard's echo came from the results; tvOS refuses nil there, which is
the raise above. The experiment was never committed, and the shipped code
always passes a results controller. Closed.

### A thumb brushing the touch surface moves the pointer (2026-11-07)

Pressing the edges of the Siri Remote's clickpad to move the pointer step
by step, the thumb also touches the touch surface, and the pointer slides
away from where the arrows put it.

- Fixed in code, waiting for the owner's thumb: an arrow press
  undoes the touch moves of the 0.15 s before it, touch moves nothing while
  an arrow is held, and for 0.5 s after one it needs 60 touch points of
  travel instead of 8 (`ArrowTouchGuard`, [`engine.md`](engine.md#moving-the-pointer)).
  Settings > Siri Remote > Touch Surface > Clicks Only stops touch moving
  the pointer at all.
- On the Apple TV (2026-11-07, pyatv, `/heavy`): five `key:right` taps
  moved the pointer about 90 points in a straight line; a 150-unit swipe
  still moved it about 500 points; a 20-unit swipe sent right after
  `key:down` moved nothing, and the same swipe a second later moved it
  about 23 points.
- pyatv cannot brush the surface the way a thumb does, so this stays open
  until the owner has run this on the TV:
  1. Open a page with small links close together (a news site's list).
     Settings > Siri Remote: Arrow Buttons Move Pointer, Touch Surface
     Move Pointer.
  2. Tap the clickpad's right edge ten times, the way you did when the
     pointer slid. The pointer should move in even 18-point steps, in a
     straight line, and not drift up or down between taps.
  3. Hold the right edge for a second with the thumb resting on the
     surface. The pointer should glide straight, and stop where you let go.
  4. Right after letting go, brush the surface lightly: the pointer should
     stay. Then swipe on purpose: it should move as usual.
  5. Set Touch Surface to Clicks Only. Swipe: the pointer stays. Click a
     link: it opens. Hold Select on empty page space: Scroll mode starts,
     and a swipe scrolls the page.
  6. Say which steps failed; for a drift, say whether it came at the press,
     during the hold or after.

The owner tried it on the TV on 2026-11-07 (main with `7a8b67e`, the stuck
arrow fix): taps step evenly and the pointer stops. Closed.

### Debug builds stopped at launch reading the block lists' rule files (2026-11-07)

Found by the first Thread Sanitizer run in the simulator (step 3c): every
launch of the Debug build trapped within a second with `Fatal error: load
from misaligned raw pointer`, in `FilterRuleStorage.readHeader` (AdGuard's
FilterEngine, vendored), called from `AdvancedRulesEngine.make` on its
large-stack thread. It reads the rule count out of a 4-byte `Data` with
`load(as: UInt32.self)`; such a small `Data` keeps its bytes inline with no
alignment, and `load` requires it. Release builds compile the check out,
which is why the Apple TV never showed it, but the read was undefined
behaviour there too. Fixed by `loadUnaligned` at all six such reads in
FilterEngine (a local change to the vendored copy,
`Vendor/SafariConverterLib/README.md`); `FilterEngineAlignmentTests` fails
if an update brings an aligned load back. Three launches before the fix
crashed three times; after it, the app ran the monkey test.

### Numbers from a page could stop the app (2026-11-07)

Found by the crash audit ([`crash-audit.md`](crash-audit.md)), before
anyone hit them; each test trapped before its fix.

- A subtitle file's hours were multiplied by 3600 in `Int`: hours past
  2.5e15 overflowed with the native player open. Fixed in `23a8cec`, which
  also clamps Continue Watching's minutes left (`Int(saturating:)`), read on
  every launch.
- The cookie banner script's duration went through `Int(_:)`, which traps
  on NaN, infinity and huge values. Fixed in `d6b79c1`.
- The phone's screen list converted UIKit frames with `Int(_:)`;
  `CGRect.null` is infinite. Fixed in `89ed0a5`.
- Now Playing's remote commands were main-actor closures with no documented
  queue, the shape of the artwork crash below. They now hop to the main
  queue when called elsewhere, and log it (`1de2f42`).

### The app quit while page media played (2026-11-07)

The owner was thrown out of the app three times in 17 seconds (21:44,
build `05f2418`). The crash reports stop in `PageMediaCenter.artwork`'s
handler with Swift's isolation check (`_dispatch_assert_queue_fail` under
`swift_task_isCurrentExecutor`): MediaPlayer calls the artwork handler on
its own queue, and the handler, made inside the main actor (the module's
default isolation), was main-actor code. Fixed by building the artwork in
a `nonisolated` function. Checked the other callbacks Apple's frameworks
call: the player's time observer runs on the main queue, its status KVO
hops to the main actor, and the phone remote's server runs on its own
queue outside the main actor.

### The phone remote's field prompt and typing fail in the e2e test (2026-11-07)

`scripts/remote/e2e.mts` failed two checks on main: "clicking a field
announces a prompt" and "text typed on the phone fills the field". The app
was not broken; the test page was out of date.

- `git bisect run` over app builds (Debug, simulator, the same e2e script
  each step) from `a10e56d` (the phone remote branch, passing) to
  `97b43c3` (failing) named `26b9ab2`, Page Margins: pages now fill the
  screen instead of starting below the TV's 60-point top inset.
- The test moves the pointer to screen y 754 and clicks. The field sat at
  page y 636 to 707. With the inset that click reached page y 694, inside
  the field; without it, page y 754, on the form under the field, where no
  prompt is right.
- Fixed in `71a0c83`: the field fills its quadrant, so the click lands in
  it under either Page Margins setting. 32 of 32 in the simulator with Full
  Screen and with Safe Area.
- Also fixed, `c5ec96e`: simulators share the Mac's loopback and the
  remote has three ports. Other agents' simulator apps held all three, so
  the app under test could not open a server, and with one free the
  script could pick another simulator's app. The script now keeps only
  the port that accepts its own token, and closes the simulator app when
  it ends.
- `57bc5c4`: on the Apple TV the script opened its pages in the owner's
  tab on screen. It now works in a tab of its own, closes it, and checks
  that the tab list is the one it found. `7d7b425`: a relaunch that serves
  nothing is a failed check, not a crash; one device run hit it once, and
  three probe relaunches and the next run answered within 2 s.
- On the Apple TV (branch at `a916c8a`, 2026-11-07): 34 of 34. Main was
  installed again afterwards.
- One simulator run in eight after the merge of `7a8b67e` still failed
  both checks in another way: the field click landed in quadrant A, as if
  the pointer had not moved down. It did not repeat in the next 15 runs;
  watch for it.

### The pointer glided on after quick taps on the clickpad's edge (2026-11-07)

The owner tapped the clickpad's right edge about ten times quickly on a
page (Arrow Buttons: Move Pointer, Touch Surface: Move Pointer, build
`4498349`), and the pointer then glided on by itself, as if the edge were
still held.

- Cause, from the code: the browser kept the held arrows as a set of
  button types, filled when a press began and emptied only when its
  release reached `BrowserViewController`. A release that went elsewhere
  (a screen presented during the press, a press set whose first press was
  another button, which `pressesBegan` and `pressesEnded` looked past) left
  the arrow held for good, and `tick` glides the pointer while any arrow is
  held. A held arrow also stops touch from moving the pointer
  (`ArrowTouchGuard`), so the touch surface could not stop it either.
- Not reproduced: in the simulator, 30 quick `axe` taps moved the pointer
  18 points each and nothing glided; on the Apple TV, three rounds of ten
  pyatv `key:right` taps (old build) moved it about 180 points each and it
  stayed put. pyatv and `axe` send one press and its release at a time, so
  they cannot overlap presses the way a fast thumb can.
- Fix: held arrows are kept per press (`HeldPresses`). A new press of an
  arrow drops an older press of the same arrow (a button cannot go down
  twice without coming up); every frame, a held press that UIKit reports
  as ended or cancelled is dropped; a screen over the page lets go of every
  arrow; and every press in a set is handled, not only the first. A
  dropped press is logged (`An arrow's release never arrived; let go of
  it`), so the diagnostics log shows whether this happens on the TV
  (`7a8b67e`).
- With the fix on the Apple TV (`4b0b459`, the same pyatv taps): 180
  points per round of ten, no glide, and no `release never arrived` line.
- To check on the TV: tap the clickpad's right edge ten times as fast as
  you can, then let go. The pointer stops within a frame; if it glides,
  copy the diagnostics log.

### Typing from the iPhone keyboard loses characters (2026-11-07)

**Reopened 2026-11-07 evening, then found to be the wrong build.** The
owner saw the text jump back again, and a passive recorder (`atv.py`
`listen:` step) showed the TV sending each key's text back twice, the
second copy up to 0.9 s late, while Apple's Search app on the same TV sent
none. That build was G's branch at `03da5f5`, installed at 18:39, which did
not contain `98c3fa4` (committed 18:40): the check that said it did looked
at the branch as it was later. On a build from main with `98c3fa4`
(19:17), three search sessions typed from the iPhone got no text back from
the TV at all, like Apple's app. The owner confirmed on that build that typing
from the iPhone works (2026-11-07).


Typing into the search screen from the iPhone's Apple TV keyboard lost
characters at normal speed. The cursor jumped back and forth, and on the
phone, text just typed disappeared and came back. Slow typing worked. The
phone remote's panel was not involved.

- Cause: SwiftUI's `.searchable` set the search bar's text from its
  binding on every update, and the binding lagged the field, so it wrote
  an older string and then the newer one. The iPhone keyboard edits the
  field through a remote text session, and every write sent the field's
  text back to the phone: about two updates per key, some of them older
  than what the phone already showed.
- Evidence: in the simulator, a breakpoint on `-[UISearchBar setText:]`
  logged 20 writes while 85 characters went in
  (`scripts/typing/field-writes.sh`). On the Apple TV, 207 keys sent like
  the iPhone keyboard at 30 ms each made the TV send 279 updates back, 7
  of them to an older text (`scripts/touch/atv.py`, `keys:` step).
- Fix: the search screen uses UIKit's `UISearchController`, and the text
  flows one way, from the field to the results; nothing writes the field
  while you type (`98c3fa4`). After it: no writes in the simulator, no
  updates at all on the TV, and all 207 characters landed.
- The page text prompt (`PageEntryViewController`) never had this: the
  system keyboard edits its own field and the app writes nothing until
  Done (checked with the same breakpoint).
- Find on Page's field and Settings' Home Page field were checked the same
  way (2026-11-07, simulator, the same breakpoints driven by
  `RemotePresses`): each got one write, SwiftUI setting the new field up
  before the keyboard opened, and none while the text went in. The Home
  Page text landed whole. Nothing to fix there.

### Top Shelf extension carried AdGuard's page scripts and did not build (2026-11-07)

Found by agent D. The project's "Exceptions for Browser folder in TopShelf
target" set listed AdGuard's `extended-css.min.js`,
`scriptlets.corelibs.json`, both licences and the README. For a target that
does not own a synchronized folder, that list *adds* files, so the Top
Shelf extension took about 710 KB of page scripts it never runs, and the
two files named `LICENSE` collided: building the TopShelf target alone
stopped with "Multiple commands produce .../TopShelf.appex/LICENSE". Only
`Localizable.xcstrings` belongs in that list. After the fix the target
builds (Release, simulator) and `TopShelf.appex` is 3.8 MB: the binary,
the strings and swift-psl's bundle, no AdGuard files. Nothing embeds the
extension yet (Top Shelf waits for an App ID), so the app was not affected.

### Peter Lowe's hosts not blocked: ads.tiktok.com, ads.pinterest.com (2026-11-07)

On adblock.turtlecute.org two hosts that Peter Lowe's list names were not
blocked. The cause was uBlock Unbreak, which joins every group:

- `||ads.pinterest.com^$badfilter` followed by `||ads.pinterest.com^$3p`
  means "block it only as a third party". The converter's `$badfilter`
  matching ignores the party options, so it cancelled the `$3p` rule as
  well and the host was blocked in no group. Fixed in `8800fc1`:
  `Badfilter` applies `$badfilter` before conversion with the options the
  converter leaves out (audit finding 15), with tests.
- The same shape covers 46 hosts in Unbreak, `analytics.google.com` among
  them: it stays allowed as a first party, as Unbreak intends, and is
  blocked again as a third party.
- `||ads.tiktok.com^$badfilter` cancels the block on purpose (uAssets
  #13655: TikTok's advertiser site), with no replacement. Left as it is;
  AdGuard Base's rule for the test page blocks it there (turtlecute 132 of
  132 on the TV).

Neither the list's `hostformat=adblockplus` lines nor the hosts-group
pruning was involved.

### The TV ignored every press after an install (2026-11-07)

Two processes of the app ran at once after installing over a running app;
the stale one sat in front and ignored input. Not a code bug: the install
procedure now stops the running app first (`9a7e2c4`, `docs/testing.md`).

### Nothing focused after Home in the menu (2026-11-07)

The start page opened with no visible focus and no press moved. Focus had
stayed on the browsing surface under the fading-in start page. Fixed in
`b239828` and properly in the focus work merged in `50d70da` (the covered
surface refuses focus, a guard checks where focus is, 16 simulator focus
tests).
