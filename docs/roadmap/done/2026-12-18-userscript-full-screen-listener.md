# Userscript full-screen listener (C44)

Rank 17 of the 2026-12-17 candidate ranking, the part not built:
userscripts can now run code when the page or the browser's video player
enters or leaves full screen.

- `GM_addFullscreenListener(fn)` calls `fn({ fullscreen, kind })`: `kind`
  `page` for the page's element full screen, from the document's own
  events, and `player` for the native player opening, closing, going to
  Picture in Picture or coming back. `GM_removeFullscreenListener(id)`
  removes one; `GM.addFullscreenListener` and
  `GM.removeFullscreenListener` are the promise forms.
- No userscript manager has such an API, so the name is this browser's
  own, shaped like `GM_addValueChangeListener`. The comparison with
  dispatching `fullscreenchange` and with a `@run-at`-like key is in
  [`c44-userscript-full-screen-triggers.md`](../candidates/c44-userscript-full-screen-triggers.md).
- The player's changes reach each script that grants it through its own
  hook (`UserscriptHost.playerFullscreen`), in the main frame and the
  video's frame; the page gets no event. The grant is page-safe, and the
  document listener a page might see is native code to it.

Checks: `UserscriptRuntimeTests` (both kinds, each change once, a forged
answer ignored, promise forms; a page that replaced `addEventListener`
reads native code; no grant, no listener), `UserscriptTests` (the grant
keeps a script in the page's world),
`PageIsolationTests.testAUserscriptHearsThePlayerAndThePageGoFullScreen`
(WB Full Screen Sample on `/fullscreen?anyclick=1`: the player and the
page each enter and leave once).

Commits: `88e2c2e1`, `8bd8590d`.
