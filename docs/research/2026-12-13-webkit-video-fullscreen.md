# WebKit's own video full screen on tvOS

Date: 2026-12-13. tvOS 27.2 simulator (24K150), WebKit 8625.2.8.13.1, Debug
build of `probe/webkit-video-fullscreen`.

## Answer

**No.** tvOS 27.2 WebKit has no video full screen to finish. For
`webkitEnterFullscreen()` it builds a stub that makes no player, answers "not
supported" and leaves an empty window key on screen. No AVPlayerViewController
exists to present, so there is nothing to swizzle into working. AVKit's
custom playback engine API, which WebKit uses for this on iOS 27, sits in the
tvOS 27.2 runtime but ignores a content source: our attempt showed a spinner
and AVKit never read a property.

What does work, behind `-WBFullscreenLikeIPhone YES`: telling pages that
element full screen is off, as iPhone Safari does. A player that adds its
subtitles as a `<track>` only on an iPhone then adds it, and the native
player's Subtitles menu lists it (measured below).

Recommendation: keep the native player. Offer the iPhone answer as a per-site
choice for players like the film site's. Pages that must keep their own
connection (the 429 case) already have one: Site's Player, which leaves the
video in WebKit's element full screen.

## How WebKit builds video full screen on tvOS

Source: WebKit tag `WebKit-7625.2.8.13.1` (commit `2778d7733e72`). Apple
builds the same source train as 7625 for macOS Safari and 8625 for the
system framework; the simulator's `WebKit.framework` says 8625.2.8.13.1.

1. The UI process picks the platform's interfaces.
   `Source/WebKit/UIProcess/Cocoa/VideoPresentationManagerProxy.mm:726-745`
   returns `VideoPresentationInterfaceTVOS` under `PLATFORM(APPLETV)`
   (line 740), and `PlaybackSessionManagerProxy.mm:611-629` returns
   `PlaybackSessionInterfaceTVOS` (line 625). The branch above both,
   `HAVE(AVEXPERIENCECONTROLLER)` (lines 728 and 613), is how iOS 27 gets its
   AVKit player. tvOS WebKit does not compile it: the runtime has no
   `WKSExperienceController` and no `WKAVContentSource`.
2. `Source/WebCore/platform/ios/VideoPresentationInterfaceTVOS.h:43-65`:
   `avPlayerViewController()` and `playerViewController()` return nil and
   `setupPlayerViewController()` does nothing.
   `VideoPresentationInterfaceTVOS.mm:45-53`: `presentFullscreen` and
   `dismissFullscreen` call their completion with `NO` and
   `NSFeatureUnsupportedError`.
3. `PlaybackSessionInterfaceTVOS.h:43-58`: `playerController()` returns nil
   and every state update (duration, time, rate, text tracks) is empty. No
   WebKit object holds the video's state for a player.
4. The shared base class still runs its setup.
   `VideoPresentationInterfaceIOS.mm:329-343` makes a window named
   `WebCore::VideoPresentationInterfaceIOS` one level under the text effects
   window and calls `makeKeyAndVisible`. Line 456 calls the stub's
   `presentFullscreen`. Line 506, the failure handler, logs
   `-[AVPlayerViewController enterFullScreenAnimated:completionHandler:] failed`
   as a fixed string and returns. That log line is where engine.md's earlier
   account came from; no AVPlayerViewController takes part.
5. The handler returns before it records the mode, so the page keeps
   believing its video is full screen, and the exit path
   (`doExitFullscreen`, lines 546-593) has no full-screen mode to leave.

The video layer itself never moves: the inline `WKVideoView` stays in the
web view, 640 by 360 on the probe page, and the GPU process keeps drawing it
there.

## What the probe measured

Launch with `-WBWebKitFullscreen YES`: the video shim leaves
`webkitEnterFullscreen` and its getters to WebKit, and
`Browser/Video/WebKitFullscreenProbe.swift` writes to the diagnostics log.
Page: `/wk-fullscreen` on the test server, a button that calls
`webkitEnterFullscreen()`, each media event sent to `/beacon`.

### Question 1: what WebKit builds

- lldb breakpoints: `VideoPresentationManagerProxy::setupFullscreenWithID`,
  then `VideoPresentationInterfaceIOS::doSetup`, then
  `VideoPresentationInterfaceTVOS::presentFullscreen` called from
  `doEnterFullscreen`. `VideoPresentationInterfaceAVKitLegacy::create` never
  ran.
- `AVPlayerViewController` on tvOS 27.2 has no
  `enterFullScreenAnimated:completionHandler:` at all. A swizzle of its
  `viewDidLoad` saw no instance made.
- The page heard `webkitpresentationmodechanged` and `webkitbeginfullscreen`,
  then read `webkitDisplayingFullscreen` true and
  `webkitPresentationMode` `fullscreen`, while the video played on inline
  with WebKit's dimmed inline controls on top.
- The window: `UIWindow level=9.0 name=WebCore::VideoPresentationInterfaceIOS`,
  key, holding one empty `UIView`. It takes the remote's presses: the window
  engine.md's Page full screen section found blocking Back.
- `video.webkitExitFullscreen()` from the browser afterwards changed nothing:
  the page still read `mode=fullscreen` and got no `webkitendfullscreen`.

### Question 2: supplying the missing step

Nothing to supply in WebKit's place. The stub passes a constant `NO` to its
completion handler in C++, and the only Objective-C it touches is
`+[NSError errorWithDomain:code:userInfo:]`. Swizzling cannot change the
answer. Making it succeed would mean replacing C++ virtual functions of
`VideoPresentationInterfaceTVOS` and `PlaybackSessionInterfaceTVOS` in
WebCore's vtables (code patching, signed pointers on the TV's arm64e system
libraries), and then writing the player those stubs leave out.

The next step was AVKit's own route. The runtime lists
`AVPlayerViewController.contentSource`, `AVPlayerViewControllerContentSource
initWithVideoPlaybackControllable:` and the protocol
`AVPlaybackUserInterfaceVideoControllable`: the custom playback engine API
that the tvOS 27.2 SDK headers mark `API_UNAVAILABLE(tvos)`
(`AVKit/AVPlaybackUserInterfaceControllable.h`) and whose Swift
`AVExperienceController` the SDK's `AVKit.swiftinterface` also marks
unavailable on tvOS. The attempt, kept outside the build in
[`2026-12-13-webkit-video-fullscreen/WebKitFullscreenPlayer.swift`](2026-12-13-webkit-video-fullscreen/WebKitFullscreenPlayer.swift),
presented an AVPlayerViewController in WebKit's empty window with a content
source backed by the page's `<video>` (play, pause, seek, speed and text
tracks through JavaScript, the picture mirrored from `WKVideoView` through a
portal layer). AVKit kept the content source (`contentSource` read back,
`avkit_contentSourceType` 0, `player` nil) and showed a spinner. It observed
no key on the source and called none of its methods; Play/Pause from the
remote reached nothing.

### Question 3: playback in WebKit's full screen

Not measurable: no full-screen player appears. Picture, sound, remote,
transport bar, subtitles menu, Menu, `webkitendfullscreen`, Picture in
Picture and Now Playing all depend on a player tvOS WebKit does not build.

### Question 4: element full screen plus our own controls

Element full screen works today: Full-Screen Player > Site's Player puts the
page's element full screen in WebKit, on the page's own connection, cookies
and tokens, and Left and Right already seek it (C19). Native transport
controls over it would have to be ours. AVKit's transport bar needs an
AVPlayer on tvOS 27.2 (question 2), so a transport bar driven through the
page's `<video>` means a SwiftUI overlay we build and maintain.

| | Gives | Leaves out |
| --- | --- | --- |
| Element full screen + our overlay | No second fetch, no 429; the page's tokens and cookies; the page's text tracks, which WebKit draws in the page | AVKit's transport bar, its Subtitles and Audio menus and subtitle styles, our resume, speeds, Skip Intro and subtitle delay (each rebuilt against the element), Picture in Picture |
| Native player (today) | All of AVKit; our resume, speeds, subtitle styles, Skip Intro | A second client: rate limits (429), tokens bound to the page's session, tracks the page draws itself |

Not measured: whether WebKit draws `<track>` cues inside element full screen
on tvOS.

### Acting like an iPhone

The coordinator asked for this after a film site's subtitles went missing
(the 2026-12-13 bug on script-drawn subtitles). Its player adds a
`<track kind=subtitles>` only when the device looks like an iPhone or iPad
(MacIntel with touch points counts), `document.fullscreenEnabled` and
`webkitFullscreenEnabled` are both false, and the video has
`webkitEnterFullscreen`. Elsewhere it fetches the WebVTT file and draws the
cues itself.

`/iphone-subtitles` on the test server copies that rule. `-WBFullscreenLikeIPhone
YES` makes both getters answer false in the page's world and changes nothing
else; `webkitEnterFullscreen` still opens the native player.

| Launch | Page's choice (`/beacon`) | Native player's Subtitles menu |
| --- | --- | --- |
| no flag | `drawn`, `fullscreenEnabled=true`, 0 tracks | not opened |
| `-WBFullscreenLikeIPhone YES` | `track`, both flags false, 1 track | Off, Türkçe; choosing Türkçe showed "Turkish subtitle" |

The menu started on Off. The page makes its track `hidden` and turns it to
`showing` on `webkitbeginfullscreen`, and our shim never fires that event,
so the native player saw a hidden track. Firing `webkitbeginfullscreen` and
`webkitendfullscreen` around the native player in this mode would let such a
page choose. Built the same day, with the setting below
([`engine.md`](../engine.md#video), "Full Screen Like an iPhone"); the
launch flag is gone.

The native player still fetched `/test.mp4` a second time (three requests
without the page's `Sec-GPC`, after the page's own). The iPhone answer fixes
the subtitles and leaves the 429 risk where it was.

## What shipping would take

- **WebKit's full screen:** wait for Apple. Revisit when a tvOS SDK makes
  `AVExperienceController` or `AVPlaybackUserInterfaceControllable` available
  on tvOS, or when the probe's first log line shows `WKSExperienceController=yes`.
  Run `-WBWebKitFullscreen YES` on `/wk-fullscreen` after each tvOS update.
- **The iPhone answer as a per-site choice:** a This Site row next to
  Full-Screen Player, off by default. Risks: a player that hides its
  full-screen button when `fullscreenEnabled` is false; a page that reads
  the two getters and sees their source differ from WebKit's (the shim's
  known exposure, `docs/bugs/2026-11-21-video-bridge-names-identify-browser.md`).
  Keeps resume, speeds, subtitle styles, Skip Intro and every other native
  player feature. Needs the `webkitbeginfullscreen` pair above so a page's
  track starts in the state the page chose.
  Shipped on 2026-12-13 as Full Screen Like an iPhone, on by default for
  every site with a per-site Off: the video players measured kept their
  buttons, and only a page that checks `fullscreenEnabled` for non-video
  full screen lost it.
- **Private API:** the probe reads class lists and swizzles
  `-[UIWindow makeKeyAndVisible]` only with its flag. The kept AVKit attempt
  calls unannounced initialisers by selector and would break silently when
  AVKit changes them; it is not in the app.

## Files

- `Browser/Video/WebKitFullscreenProbe.swift`: the probe, off without
  `-WBWebKitFullscreen YES`.
- `Browser/Browser/PageScripts.swift`, `Browser/App/TestMode.swift`: the two
  flags' hooks in the video shim.
- `scripts/test-server.py`: `/wk-fullscreen` (`?src=hls` for an HLS stream
  with a subtitle rendition) and `/iphone-subtitles`.
- [`2026-12-13-webkit-video-fullscreen/WebKitFullscreenPlayer.swift`](2026-12-13-webkit-video-fullscreen/WebKitFullscreenPlayer.swift):
  the AVKit content source attempt, outside the build.
