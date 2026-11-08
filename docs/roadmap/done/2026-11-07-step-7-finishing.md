# Step 7, finishing

Step 7, finishing:
- Logins backed up to the Keychain and restored at launch before the
  first page loads, deleted with website data (`ebd7c51`). The owner
  chose this over step 6's measurement, since only the Keychain and
  `UserDefaults` are promised to stay.
- The tab session saved two seconds after any page change, so a kill no
  longer loses the open page; bookmarks and per-site zoom capped inside
  the defaults budget (`a2e5e7a`).
- Send Enter and the prompts' Go and Sign In follow HTML implicit
  submission instead of submitting any form (`cf3b762`).
- Play Video and a held Play/Pause reach videos in same-origin frames;
  a `blob:` video fills the screen inside the page, after Nebula's CSS
  full-screen fallback (`0810776`). A video in a background tab was
  confirmed paused.
- Settings choices push lists built in the app, since SwiftUI's own
  picker list arrives empty on tvOS 27.2 ("Empty list" in the
  accessibility tree, even in a minimal stack); the accent list shows
  its colours; the sign-in prompt is solid like the other panels; Scroll
  Speed shows its value (`19207bb`).
- The last seven swift-format findings cleared (`f6a80f4`).
- A fixed list of test pages and a server for the local ones
  ([`test-pages.md`](../../test-pages.md), `d240d97`).
- An on-device diagnostics log in Caches, capped at 256 KB, read with
  `devicectl`, with its size and Clear Log in Settings > About
  (`5d71068`).
- Every UI string in the String Catalog, with Turkish for all of them
  (`9d9e099`).
- The device checklist ([`device-checklist.md`](../../device-checklist.md),
  `d1a0ad0`).

Not a bug in the app: after a deep link replaced the start page, remote
presses had seemed lost in the simulator. With logging, the presses
reached the app's window as UIKit events but no responder; rebooting the
simulator ended it, and a start page replaced by a deep link then took
every press. The simulator's keyboard input had wedged, not the browser.
