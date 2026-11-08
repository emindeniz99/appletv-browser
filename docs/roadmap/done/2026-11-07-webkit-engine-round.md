# WebKit engine round

WebKit engine round (2026-11-07, branch `feat/webkit-engine`, from the
measured table in
[`research/2026-11-07-webkit-capabilities.md`](../../research/2026-11-07-webkit-capabilities.md)):
- Page full screen: element full screen on, with the browser's window
  kept over WebKit's full-screen window so the pointer, Back and the
  menu work there; a video player's full-screen button makes its
  container full screen under the native player, so `fullscreenchange`
  fires both ways ([`engine.md`](../../engine.md#page-full-screen)).
- Tab history across a relaunch, a dropped engine and a crash: each
  normal tab's `interactionState` (secure-coded, per WebKit build, 64 KB
  at most) and session storage in the store
  ([`storage.md`](../../storage.md#tab-history)).
- The pointer inside closed shadow roots: hover, Snap to Links, clicks,
  fields and Drag mode run in a world with
  `allowAccessingClosedShadowRoots` on tvOS 27, unchanged on 26
  ([`engine.md`](../../engine.md#what-the-pointer-reaches)).
- HTTPS first for every navigation (WebKit's automatic fallback), and
  Settings > Privacy > HTTPS-Only with an Open over HTTP Once alert
  ([`engine.md`](../../engine.md#https-first)).
- Media suspended, not paused, in background tabs and under the menu
  and panels, resuming where it was; WebKit's playback state checks the
  page script's reports; Now Playing left to WebKit alone, after the
  simulator showed two publishers for one sound
  ([`engine.md`](../../engine.md#page-media)).
- Global Privacy Control, on by default, in Settings > Privacy (tvOS 27)
  ([`privacy.md`](../../privacy.md)).
