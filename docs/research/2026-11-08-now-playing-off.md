# Now Playing off: can the app publish nothing?

Research, 2026-11-08. Hide What's Playing from Other Devices
([`privacy.md`](../privacy.md)) makes Now Playing show "Web Browser" in a
PIN profile. The owner now wants nothing at all published while the
setting is on: no player for the app, playing or paused. The question: can
page media (WebKit's GPU-process player) and the native player be kept out
of Now Playing without breaking playback, background audio or Keep
Playing?

## Verdict

No clean way, for either player. Nothing was implemented.

- **Page media: no switch found.** WebKit decides in the web content
  process whether an element is Now Playing eligible and only relays the
  result to the GPU process. The audio session category plays no part in
  that decision: with the app's session and WebKit's own session both
  `ambient`, WebKit still published "Web Browser" as playing. Media in the
  web content process instead of the GPU process does not play at all.
  No preference in tvOS 27.2's WebKit turns Now Playing off.
- **Native player: only by leaving AVKit.** On tvOS AVKit always publishes.
  `setUpdatesNowPlayingInfoCenter:` exists but throws. An
  `MPNowPlayingSession` of our own around the player changes nothing.
  Giving `AVPlayerViewController` no player and drawing the video with an
  `AVPlayerLayer` of ours publishes nothing and plays, but it loses all of
  AVKit's UI and remote handling, which the app would have to rebuild.
  And WebKit's player for the page video stays published, paused.

## How it was measured

Simulator only (Apple TV 4K (2nd generation), tvOS 27.2), Debug build of
main `4cbd16f` plus launch-argument switches, all on the local branch
`spike/now-playing-off-code` (`a2ed5dc`, not for merge). Each trial launched
the app in a PIN profile (`-WBProfile bbbbbbb1 -WBProfilePIN 1234`, so the
setting is on), opened `/audio?autoplay=1&session=1` (or `/video` and held
Play/Pause for the native player), and read `mediaremoted`'s log with
`scripts/sim/now-playing.py`. That branch's version of the script reads
`mediaremoted`'s current log format (the old `playerPath = …; title = …`
dumps did not appear on a fresh simulator, so main's version printed "no
title reached Now Playing" while a player was publishing), counts a WebKit
player that never got the app as its parent, and with `--absent` fails
when any player of the app shows up:

```bash
/usr/bin/python3 -I scripts/sim/now-playing.py --sim <sim-udid> \
  --url 'http://127.0.0.1:8200/audio?autoplay=1&session=1' --absent \
  -- -WBProfile <pin-profile-id>
```

Playback in front and in the background came from the test page's
`/beacon?audio=playing&hidden=…` lines, with the app sent to the background
by launching the Settings app (`axe button home` ended the app instead).
The native player's state came from `AVPlayer.timeControlStatus` and its
time, logged 4 s and 8 s after it opened.

## Results

| Trial | Switch | The app in Now Playing | Playback | Background |
| --- | --- | --- | --- | --- |
| Baseline, PIN profile | none | WebKit's GPU player, "Web Browser", playing, the now playing app | plays | plays |
| Baseline, default profile | none | the same player, "Secret Song" | plays | not measured |
| App's session `ambient` | `-WBNPAppCategory ambient` | unchanged | plays | plays |
| WebKit's session `ambient` | `-WBNPAudioType ambient` (`navigator.audioSession.type`) | unchanged | plays | plays |
| Both `ambient` | both switches | unchanged | plays | plays |
| Media in the web content process | `-WBNPFeatures UseGPUProcessForMediaEnabled=0` | a WebContent player, never playing | broken: `MEDIA_ERR_SRC_NOT_SUPPORTED` | none |
| Session manager in the UI process | `-WBNPFeatures RemoteMediaSessionManagerEnabled=1` | WebKit's player as before, plus a second player in the app's process | plays | not measured |
| Muted element routed through Web Audio | a page script: `createMediaElementSource`, element muted | WebKit's player, paused | silent (analyser peak 0.000) | interrupted |
| Native player, baseline | none | AVKit's player, "Web Browser"; WebKit's page player, paused | plays | not measured |
| `setUpdatesNowPlayingInfoCenter:NO` | `-WBNPNative updates`, sent through the method's implementation | none: the app ends | crash | none |
| `MPNowPlayingSession`, not publishing | `-WBNPNative session` | AVKit's player as before | plays | not measured |
| No player for AVKit, our `AVPlayerLayer` | `-WBNPNative bare` | no app player; WebKit's page player, paused | plays | not measured |

Remote Play/Pause, Keep Playing and AirPlay were not measured: no trial
got far enough to be worth it, and the simulator has no AirPlay route.
Background playback in the simulator is weak evidence for the device:
the `ambient` trials kept playing there, which an `ambient` session on the
TV might not.

Notes on single rows:

- **WebKit's session `ambient`.** WebKit took it: the web content process
  logged `MediaSessionManageriOS::updateSessionState(0) setting category =
  AmbientSound`. WebKit sets the category itself and forwards it to the GPU
  process, so the app's own category does not reach the session that plays.
- **The setter that throws.** The exception is `NSGenericException`,
  "setUpdatesNowPlayingInfoCenter is not available on this platform". So
  the crash in
  [`2026-11-08-kvc-now-playing-crash.md`](../bugs/2026-11-08-kvc-now-playing-crash.md)
  was not KVC's: AVKit's setter itself raises on tvOS, however it is
  called. Answering a selector does not make it usable.
- **Session manager in the UI process.** This unstable feature adds a
  player rather than removing one.
- **Web Audio.** Same-origin media only (cross-origin media gives Web Audio
  silence anyway), and it was silent here even so.

## What the WebKit source says

From WebKit's `main` branch, which matched what the simulator did:

- `MediaElementSession::canShowControlsManager` (purpose `NowPlaying`)
  rules an element out only when it is suspended, not in an active
  document, muted, an audio element too short for main content, or (tvOS
  only, with `RequiresPageVisibilityForVideoToBeNowPlaying`) a video in a
  page that is not visible. `HTMLMediaElement::isNowPlayingEligible` adds
  the page's media being suspended. Every one of these also stops the
  sound or applies only off screen.
- `MediaSessionManagerCocoa::updateNowPlayingInfo` publishes whenever an
  eligible session exists. The category it computes in `updateSessionState`
  is never consulted for Now Playing.
- With media in the GPU process, `WebMediaStrategy::createNowPlayingManager`
  only forwards the info (`SetNowPlayingInfoForPage`), and the GPU process
  picks the owner among its candidates (`GPUProcess::recomputeNowPlayingOwner`)
  with no filter of its own.

`+[WKPreferences _features]` lists 891 features on tvOS 27.2. The only ones
about Now Playing are `MediaSessionEnabled` (already off with the setting:
it removes the page's metadata, not the player) and
`RequiresPageVisibilityForVideoToBeNowPlaying`, which is not in that list
and has only a testing getter on `WKPreferences`. `WKWebView` answers
`_hasActiveNowPlayingSession`, `_setHasActiveNowPlayingSession:`,
`_pauseNowPlayingMediaSession:` and
`_playPredominantOrNowPlayingMediaSession:`, none of which stops publishing.

## What is left

- Keep today's neutral title. It is the most the app can do without
  giving up WebKit's media or AVKit's player.
- A native player of our own on `AVPlayerLayer` would keep the native
  player out of Now Playing, at the cost of rebuilding the transport bar,
  scrubbing, the info panel, speeds, Picture in Picture and remote
  handling. Page media would still publish, so on its own it does not meet
  the goal.
- An embedder switch from WebKit (a preference that keeps a web view's
  media out of Now Playing) is the clean fix, and only Apple can ship it.
