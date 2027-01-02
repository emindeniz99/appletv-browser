# Control Center shows nothing for a page's audio

Status: closed

A limit of tvOS as far as we can tell: a bare app of ours gets no card either
([2027-01-02](#a-bare-app-gets-no-card-either-2027-01-02)).

Seen again on 2026-11-15 by the owner on the Apple TV (main `26040fe`):
Radio Garden playing in the browser shows no card in the TV's Control
Center, while the same site on the iPhone does.

On the owner's TV a live radio stream played in a page, kept playing in
the background, and the iPhone's Apple TV Remote showed it as Now
Playing, but the TV's own Control Center (hold the TV button) showed
nothing playing for the app.

Since 2026-11-07 WebKit alone publishes the page's media to Now Playing
([`engine.md`](../engine.md#page-media)), from its GPU process, as a player
under the app (`com.apple.WebKit.GPU/<bundle id>`). WebKit's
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
the app's own player (`<bundle id>`, the app's pid) the active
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

A related finding (simulator, 2026-11-16, C18,
[`engine.md`](../engine.md#siris-skip-and-seek-over-page-media)): a
MediaRemote command sent to "the now playing app" without naming a player
(`scripts/sim/media-command.py --now-playing`) was dropped by
`mediaremoted` with "No now playing client can be found", while the page's
audio played in WebKit's player, in front and in the background. The same
command sent to WebKit's player by name arrived, and PineBoard's own
Play/Pause, which names no player either, was resolved to WebKit's
player. So the system's resolution can find WebKit's player; a client
without PineBoard's entitlements cannot.

**Looked at again on the TV (2026-12-22, tvOS 27.2.1, build `b6d8875b`).**
In Guest, `/audio?autoplay=1&session=1` playing in the page with its sound on
(at 3% volume), then the TV button held: Control Center opens over the page
and the audio plays on (its position kept moving). There is no Now Playing
card, and stepping through its top bar with the
arrows, one page at a time (users, controls, home, HomePods), shows none for
what plays. The capture cuts about 210 points off the right edge, so an icon
past the users' would not show. The bare app with only an `AVPlayerViewController` was not built: it
needs an app ID and a second install on the TV, and it must play with sound.
It is still the next test.

## A bare app gets no card either, 2027-01-02

The test that was left. An app with nothing in it but an
`AVPlayerViewController`, a clip of two minutes with a title and a subtitle as
metadata, and `UIBackgroundModes` with `audio`, signed by hand with the
wildcard profile this Mac already had, so nothing changed in the developer
account. On the same Apple TV, tvOS 27.3.1:

| The bare app | Control Center over it | After the TV button |
| --- | --- | --- |
| as AVKit sets it up (`SoloAmbient`) | its usual first page (Power Off, Audio …); five presses of Right reached the users and stayed there; no card | no card |
| `.playback`, `.moviePlayback`, not mixable, activated before it plays | the same first page, no card (no arrows pressed) | no card |

The clip played each time by the player's own clock, and stopped when the app
left the screen. So nothing in the browser takes the card away: no publisher,
audio session or WebKit rule of ours is in that app. Apple's Music did get one on
this TV (2026-11-08).

**The signal.** The clip's track is real and not muted, a tone with its loudest
sample at -78 dB, too quiet to hear. Whether tvOS asks for louder sound before it
shows a card is not known. The browser's runs of 2026-11-08 and 2026-12-22
played audible sound and got none either.

**What this does not show:**

- Why. A rule for Apple's own apps, or for apps from the App Store, is a guess.
  No App Store app was tried: the TV is its owner's.
- The right edge of Control Center: the capture cuts it off, so an icon in its
  top bar there would not be seen. Presses of Right ended at the users, as in
  the browser on 2026-12-22.
- Another sound output. The app's audio session names an AirPlay output. Which
  one was in use when Music's card was seen is not written down.

The trial switches (`-WBAppNowPlaying`, `-WBExclusiveAudio`,
`-WBNowPlayingSession`, `-WBNativeSessionActive`) have answered what they were
built for and could go. Look again when a new tvOS shows a card for any app that
is not Apple's.

Source and script: `bare-player/`
([scripts](../research/2027-01-02-open-bugs-on-the-tv/)). The app was removed from
the TV.
