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

Ways to compare, not measured yet:

- `__wbVideo` as a script-local binding (`let`) of the bridge's source, as
  userscripts' hooks have been since 2026-11-21: the browser's scripts that
  call it (`PageScripts.pickVideo` and the others) run in the page's world
  and can name a top-level `let` there. But a frame's bridge reaches the
  bridges of its same-origin frames through their `window`
  (`child.__wbVideo`), which a `let` does not allow.
- The handler looked up once at document start and held in a closure, so
  a page cannot watch its name go by; the name itself still answers a page
  that asks for it, unless it is random per launch, which links visits if
  it ever leaks.
- What must stay in the page's world: catching the page's own full-screen
  calls means replacing those methods there. A `Proxy` over WebKit's
  function still gives itself away (`toString` names no function).
