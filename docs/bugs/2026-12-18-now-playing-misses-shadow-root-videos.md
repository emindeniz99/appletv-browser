# Now Playing and the phone miss a video in a web component's shadow root

Status: fixed (4274f30e)

Since 261d2874 the native player finds a video inside a shadow root (the
Internet Archive's `<play-av>`,
[`2026-12-06-play-video-misses-internet-archive-player.md`](2026-12-06-play-video-misses-internet-archive-player.md)).
Two other readers of the page's media kept looking at the document alone,
and that bug's notes listed them as not covered:

- `PageScripts.mediaState`, the media report behind Now Playing, the
  screen staying awake, Keep Playing, This Site > Autoplay > Block and
  the Siri seek. It listened for media events on the document. Media
  events are not composed: one at a video in a shadow root stops at that
  root. So a film playing in a web component sent no report, the TV could
  fall asleep during it, and Autoplay > Block let it play.
- `PhoneMediaScript`, the phone remote's video controls. It asked
  `document.querySelectorAll('video')`, which does not enter shadow roots,
  so the phone showed no video, or the page's other one, and Play on the
  phone missed the film.

Both ran in WebKit's default client world. Even with a walk of its own,
that world reads open shadow roots only, while the native player's finder
runs in the bridge's world, which reads closed ones on tvOS 27.

## Reproduced

- `ShadowVideoTests.nowPlayingHearsTheShadowFilm`: the document listener
  hears the light-DOM trailer and nothing of the film in the component.
- `ShadowVideoTests.phoneFindsTheShadowFilm`: the phone's script picks the
  film only through the native player's finder.
- The phone remote's e2e (`mise run e2e:quick`) opens a page whose clip
  sits in an open shadow root, then a closed one: "a video in a … shadow
  root appears in Now Playing", and the phone plays and pauses it.

## Fix

Both now use the native player's finder instead of a second walk:

- `mediaState` runs in the bridge's world, after the bridge
  (`BrowserWebView.BaseScripts.videoClient`). It listens through
  `PageFunctions.mediaEvents`, on the document and on every shadow root
  the bridge's sweeps find, which the bridge hands it with
  `__wbVideo.watchRoots`. A video slotted in from the light tree reports
  once, at the document. The app sends its commands, the undo and the
  Autoplay pause there too (`BrowserWebView.evaluateVideo`).
- `PhoneMediaScript` picks among `PageFunctions.deepVideos(document)` and
  runs in the bridge's world (`BrowserTab.evaluateVideo`).

What stays out, as for the native player: a component whose root appears
after the click's 3 s look and starts with no click in between, a frame
inside a shadow root, and closed roots on tvOS 26. The Left and Right skip
(`screenVideo`) still runs in the client world and reads open roots only.
