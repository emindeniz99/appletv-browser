# Every page can tell it is in this browser from the video bridge's names

Status: open

Found on 2026-11-21 by the agent fixing
[`bootstrap-names-identify-browser`](2026-11-21-bootstrap-names-identify-browser.md),
low: once the start script's names were gone, these were what
`/browser-names` still found (docs/test-pages.md, row 12h).

Seen in the code and in that page's report: `PageScripts.videoBridge` and
`PageScripts.mediaSessionChain` run at document start in every frame, in
the page's own world, so every page sees what they leave:

- `window.__wbVideo`, the object the browser's scripts call to find,
  pause, fill and hand back a frame's videos;
- the script message handler `__wbVideo`: `window.webkit.messageHandlers`
  answers a page that asks for it by name (it lists no names), and
  `window.webkit` exists at all only because a handler is in the page's
  world;
- the replaced `webkitEnterFullscreen`, `webkitEnterFullScreen`,
  `webkitSetPresentationMode` and `webkitSupportsPresentationMode` of
  `HTMLVideoElement.prototype`, the `webkitSupportsFullscreen` and
  `webkitDisplayingFullscreen` getters, and the full-screen requests of
  `Element.prototype` and `Document.prototype`
  (`PageFunctions.fullscreenRequests`): `Function.prototype.toString`
  gives their source, not `[native code]`;
- `__wbNative` on a video while the native player shows it;
- `MediaSession.prototype.setActionHandler`, wrapped, and the
  `__wbMediaSession.<action>` events it fires on `window` when a page sets
  or removes a handler;
- the handler's name, looked up each time a video starts or asks for full
  screen, after the page's scripts ran: a page that replaced the getter of
  `webkit.messageHandlers` (WebKit lets it) sees `__wbVideo` go by.

As with the start script's names, these are the same for every user and
launch, so they link no visits; any page can tell it runs in this browser.

## Reproduced

`PageIsolationTests.testThePageFindsNoNameOfTheBrowsersStartScript` and
`testTheNativePlayerLeavesNoTraceOnThePagesVideo` (BrowserUITests) open the
test server's `/browser-names` (docs/test-pages.md, row 12h). Its first
script now also looks for any trace of a script of the browser's, whatever
its name: whether `window.webkit` exists, data properties of `window` that
are not WebKit's, `window`'s own symbols, every function that is not
WebKit's own on `window`, on each interface object and its prototype, and
on `document`, `navigator` and its media session (judged with the
`Function.prototype.toString` of a frame the page makes, so a `toString`
replaced in the page's window cannot hide one), and the media session
events after it sets and removes its own handlers. `?video=1` adds a video
whose `webkitEnterFullscreen` a covering button calls, and reports whether
the page believes it is full screen, its own properties and its Picture in
Picture answer. On main (19567a8c), in the tvOS 27.2 simulator on
2026-12-01, both tests failed:

- `names=["__wbVideo"]`, `plain=["__wbVideo"]`, `handlers=["__wbVideo"]`,
  `webkit=object`, `symbols=0`;
- `events=["reset.play","reset.seekto"]`: the page heard the chain's
  events;
- `replaced`: the video and full-screen methods and getters,
  `MediaSession.prototype.setActionHandler`, and also
  `webkitSupportsPresentationMode` and `webkitSetPresentationMode`;
- with `?video=1`, under the native player: `now=yes` (the request reached
  the browser), `expando=["__wbNative"]`, `pip=false`.

`PlaybackHardening.testPlayVideoReachesAVideoInASameOriginFrame`, new with
it, checks the other thing that must keep working: Play Video finds the
video in a same-origin frame of `/frame-video` and the hand-back puts it at
the player's time. It passed on main.

## The ways compared

Measured with `docs/research/2026-12-01-video-bridge-names-probe`, a
one-file app that loads WebKit as the browser does and opens a probe page
in each setup, in the same simulator (its `results.log`, two runs), and with the app.
What must keep working: a page's full-screen requests reach the native
player, also from a same-origin frame and from a video in a shadow root;
Play Video, Select and the hand-back reach a video in a same-origin frame;
the page believes its video is full screen while the native player shows
it; a Play/Pause press over a page with its own media session handlers
reaches the app.

| Way | What a page still learns | Video | Cost and risk |
| --- | --- | --- | --- |
| The bridge as it was, in the page's world | everything above (measured) | all | none |
| `__wbVideo` as a top-level `let` | the name: a top-level `let` is a binding every script of the realm can name (`typeof __wbVideo` gave `object` in the Mac's JavaScriptCore; it is not a property of `window`) | a frame's bridge cannot reach its frames' (`child.__wbVideo`) | the same tell under another check |
| The bridge in a world of the browser's; a page-world shim that posts to a page-world handler held in a closure, its name fixed | `window.webkit` (measured: `object` with a page-world handler, `undefined` with none); the handler answers by name; the shim's replaced functions | all | small |
| The same, the handler's name random per launch | `window.webkit`, which tells an app's web view from Safari; a page cannot guess the name, but one that learned it could post to it and link its visits within the launch | all | small |
| **The bridge in a world of the browser's; the shim tells it with an event of a type made at random per launch, which that world stops first (chosen)** | the shim's replaced functions only. The page's own listeners on `window` (capturing and not) and on the video heard nothing; the shim got its answer back through `preventDefault` (measured: `heard=[]`, `cancelled`). The two worlds' document-start scripts ran in either order, both before the page's first script, which is all the listener needs (measured) | all on tvOS 27; on tvOS 26 see What is left | small: one listener per kind in the bridge's world |
| The same, the event's type fixed | a page that names the type sees its own event of that type vanish and come back cancelled (measured: `returned=false`, `defaultPrevented=true`, `heard=[]`) | all | none: random costs nothing, as the type never reaches the page |
| Methods of an object literal for the replacements, not `function` expressions | name, `length`, own properties (`length,name`), no `prototype`, `new` refused and enumerable attributes, as WebKit's (measured); the source and a stack through it still differ (`webkitEnterFullscreen@user-script:1:8:21`) | all | none |
| `Function.prototype.toString` replaced to show them as native | the method shows `[native code]`, but a frame's `toString` on it gives its source, and on the replaced `toString` too, since each frame's replacement knows only its own functions; a stack through it names `toString@user-script:5:15:88`; and every page's `toString` goes through it. The browser's page-world script runs in a fresh `about:blank` frame before the page can touch it (measured: its mark was there), so a frame is no cleaner, but its `toString` map is its own (measured). That holds for a frame with no `src`; a frame whose first load is still on its way holds WebKit's first empty document, which gets no user scripts, and WebKit keeps that window for the load, so there the page touches it first (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md) | all | swaps one tell for two, on every function of every page |
| `requestFullscreen` left alone; the bridge's world listens for `fullscreenchange` and `fullscreenerror` instead | three functions fewer, but the browser stays identifiable by the five left | the native player would open later: over two runs the change came 258 and 1215 ms after the request in the main frame and 98 to 304 ms in a frame, where the wrapper tells at 0 ms; a request with no user gesture gave `fullscreenerror` at the element after 8 to 10 ms; the parent of a frame sees the `iframe` element; `document.fullscreenElement` is a shadow root's host, not the element in it (measured) | a slower, less exact path for every site's own full-screen button, for no gain while the rest stays |
| `webkitEnterFullscreen` left to WebKit | one function fewer | WebKit's own video full screen fails on tvOS 27.2 and leaves the page believing its video is full screen (docs/engine.md, Video); without a user gesture it throws (measured) | breaks video |
| WebKit's own `webkitSupportsFullscreen` | one getter fewer | false for a video with no source or `preload=none` (measured), so players hide their full-screen button | breaks players |
| WebKit's own Picture in Picture methods, turned off with `allowsPictureInPictureMediaPlayback`, for the shim's replacements | nothing: they are WebKit's | in the simulator WebKit answers false for Picture in Picture with and without the setting, and has no `requestPictureInPicture` or `pictureInPictureEnabled` (measured) | the TV must confirm the setting refuses it there |

Which world the bridge runs in: the probe dispatched the shim's event
inside an open and a closed shadow root. The default client world got the
video from the event's composed path for the open root and only the host
for the closed one; a world made with `allowAccessingClosedShadowRoots`
got the video for both (measured). So the bridge runs in that world
(`WebKitRuntime.pointerWorld`, tvOS 27) where WebKit can make it, else in
the default client world. Both reach a same-origin frame's bridge through
its window: the probe's main frame read every frame's mark in its world,
`about:blank` frames included (measured in the default client world; in
the closed-root world by the frame test above). A `CustomEvent`'s string
`detail` crosses worlds too (measured), but nothing needs it.

Runner-up: the handler in a closure under a random name. It keeps the old
message path, but leaves `window.webkit` in every page.

## Fixed so far (07ee67d3)

- The bridge (`PageScripts.videoBridge`) and its handler `__wbVideo` live
  in the browser's world (`BrowserWebView.videoWorld`): no `__wbVideo` on
  the page's `window`, no handler in its world, so no `window.webkit` and
  no name for a replaced getter to watch go by. The bridge takes its
  handler once, at document start. The app runs the bridge's scripts there
  (`evaluateVideo`).
- The videos the native player shows are a `WeakSet` in that world; the
  shim's `webkitDisplayingFullscreen` asks it. No `__wbNative`.
- The shim (`PageScripts.videoShim`) tells the bridge, and the media session
  chain tells `mediaState`, with an event of a type made at random per
  launch (`PageScripts.videoChannel`), at the video or element in question,
  composed; the listening world stops it first (`PageFunctions.videoRequests`).
  No `__wbMediaSession.*` events. "Per launch" did not hold up: in a frame
  the page prepared before its first document the page reads the channel,
  so since 2026-12-04 it is made per main-frame navigation
  (`PageWorldNames`), and the chain no longer tells of a press at all: the
  browser's world keeps WebKit's handlers
  (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
- WebKit's own Picture in Picture is off in the configuration
  (`allowsPictureInPictureMediaPlayback`), so `webkitSupportsPresentationMode`
  and `webkitSetPresentationMode` are WebKit's own again.
- Each function the shim still replaces is a method or getter of an object
  literal, defined with WebKit's attributes.

Measured with the fix, the same tests and simulator, 2026-12-01: both
`PageIsolationTests` cases passed, so the page found `names=[]`,
`handlers=[]`, `webkit=undefined`, `plain=[]`, `symbols=0`, `events=[]`
with `session=object`, and in `replaced` exactly the eight functions below;
with `?video=1`, Select opened the native player, the page reported
`now=yes` under it and `now=no` after Menu (the shim's question reached the
bridge's set), with `expando=[]` and `pip=false` throughout.
`testPlayVideoReachesAVideoInASameOriginFrame` passed: the bridge in the
closed-root world reached the frame's bridge and put its video at the
player's time. The package tests of the shim, the bridge's listener and
the chain (`FullScreenRequestScriptTests`, `MediaSessionChainScriptTests`,
`StartedVideoScriptTests`) check each kind of request and answer, that the
page's side hears none of them, and the replacements' shapes.

## What is left

- **The shim's eight functions**, which must stay in the page's world to
  catch the page's own calls: `webkitEnterFullscreen`, `webkitEnterFullScreen`
  and the getters `webkitSupportsFullscreen` and `webkitDisplayingFullscreen`
  of `HTMLVideoElement.prototype`, `requestFullscreen`,
  `webkitRequestFullscreen` and `webkitRequestFullScreen` of
  `Element.prototype`, and `MediaSession.prototype.setActionHandler`.
  `Function.prototype.toString` gives their source, which names this
  browser once the repository is public, and an error thrown through one
  names a `user-script:` frame. The comparison above says why each stays.
  The bug stays open for them.
- **The subtitle hook's four readers** (since 2026-12-16):
  `Response.prototype.text` and `arrayBuffer`, and the getters
  `responseText` and `response` of `XMLHttpRequest.prototype`
  (`FetchedSubtitles.hook`), the same shape and the same tell. Only in a
  frame that has a video, from when it has one
  ([`2026-12-17-fetched-subtitle-hooks-on-every-page.md`](2026-12-17-fetched-subtitle-hooks-on-every-page.md)).
- **On tvOS 26**, which has no world that reads closed shadow roots, a
  video inside a closed shadow root that asks for full screen does not
  reach the native player: the default client world sees only its host.
  Before, the page-world script had the video itself. Not seen on a site.
  The same holds on any tvOS for a video outside the document, whose event
  reaches no window (from how events travel; not tried, and WebKit shows
  no such video full screen either).
- The TV must confirm that WebKit refuses Picture in Picture with the
  setting off (docs/device-checklist.md, item 26).
