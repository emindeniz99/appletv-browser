# Roadmap

WB (Web Browser) is Webby with a new engine, interface and privacy model.
[`TARGET.md`](TARGET.md) describes the end state; this file gives the order.
Every step ends with a launch on the Apple TV (tvOS 27.2) and its own commit.

## Done

- Webby imported with history; signing moved to `Config/` (wildcard profile,
  bundle id `local.appletvbrowser`, no personal IDs).
- UIScene lifecycle, so it launches on tvOS 26+ SDK builds.
- Renamed to Web Browser, with the name only in `Config/App.xcconfig`; new
  globe-and-pointer icon from `scripts/icon/render.swift`.
- Step 1, toolchain: tvOS 26 floor, Swift 6 mode with MainActor defaults
  (`5a6bbaa`), English String Catalog with `scripts/strings-sync.sh`
  (`a06d94a`), swift-format config and one formatting pass (`afe5318`),
  Xcode 27.2 pinned in `.xcode-version` (`711ed51`), committed Xcode project
  with synchronized folders instead of XcodeGen (`1df90f9`), Top Shelf
  extension building again under MainActor defaults (`f31391d`), local
  package `Packages/BrowserCore` for URL and search logic (`1cf193c`) and its
  first Swift Testing tests (`6556081`). The tests pass on macOS and in the
  tvOS 27.2 simulator. Still open: the launch on the TV (it was off; the
  simulator launch and a signed Release device build pass), and tests for
  settings and the tab session, which wait until those leave UIKit and
  Combine in steps 2 and 5.
- Step 2, engine (details in [`engine.md`](engine.md)): WKWebView loaded at
  run time through typed `@objc` protocols, proven in the simulator first
  (`d4b42d4`); page scripts made async, with coalesced hover queries
  (`95141ce`); tabs on `BrowserWebView` with KVO progress, async snapshots and
  `customUserAgent` per view (`ff23977`); bootstrap as a document-start
  `WKUserScript` with a script message handler instead of the `appbridge://`
  iframe (`c18c4c5`); Private Browsing on one shared non-persistent data store
  that fails closed, and data clearing through `WKWebsiteDataStore`
  (`dbe52c1`); ad blocking with a compiled content rule list (`e785530`);
  WebKit's broken video full screen blocked (`324867f`); UIWebView and the
  bridging header deleted (`f575647`). All of it ran in the tvOS 27.2
  simulator. Still open: the launch on the TV (off again), and on it the
  checks listed in `engine.md`. Deferred: no JavaScript ad-blocking fallback
  (none is needed while the rule list store exists); the private blocked-load
  callback feeds the counter, so a WebKit without it hides the counter;
  per-tab private mode stays a global setting as in Webby (done in step 3).
- Step 3, privacy (details in [`privacy.md`](privacy.md)): search
  suggestions off by default, sent only to the chosen engine from an
  ephemeral session and never from a private tab (`95a1be2`); site icons from
  the site itself with a small cache in Caches, none for private tabs
  (`848c124`); private tabs per tab instead of the global setting, with a
  Private pill and tint, no history, no saved session, and the store dropped
  with the last private tab (`08ea8fa`); sign-in prompt that shows the page's
  host and binds its fields to the page's origin for AutoFill (`73caa20`);
  https for hosts that only start with "localhost" (`fd6f363`); Clear
  Cookies & Website Data covering the icon cache, the app's sessions and
  Webby's leftovers (`4a2877c`). Google stays the default engine. All of it
  ran in the tvOS 27.2 simulator against a logging HTTP server. Still open:
  the launch on the TV, and on it whether AutoFill offers the logins saved
  for the page's site. Deferred: the sign-in detection skips fields whose
  form uses `position: fixed` (it tests `offsetParent`); the Settings panel
  has no backdrop and is hard to read over a bright page; `.local` hosts get
  https like any domain; WebKit's fraudulent-website warning keeps its
  default and is unmeasured.
- Step 4, video and input (details in [`engine.md`](engine.md#video)):
  page videos play in AVPlayerViewController from the page's full-screen
  button, Play Video, or a held Play/Pause, start at the page's time and
  hand the time back, with the page's Referer and cookies only on its own
  site (`024e93e`); WebVTT subtitles over the native player with a track
  menu in the transport bar (`49b3a5b`); Send Enter in the menu, and sign-in
  detection for fields that are `position: fixed` (`01eeb28`); a clearer
  toast for videos without a source (`57a7751`). Remote input stays on
  UIKit presses, touches and gesture recognizers, with no `sendEvent:`
  swizzling. Media Source is absent on this WebKit even with Nebula's
  private preferences, so no MSE switch was added; YouTube plays only from
  its mobile site (iPhone or iPad user agent) at 360p. All of it ran in the
  tvOS 27.2 simulator. Still open: the launch on the TV, and on it Picture
  in Picture (the simulator reports it unsupported), touch-surface
  scrubbing, and subtitle size at TV distance. Deferred: the transport bar
  covers the subtitle line while it shows; Play Video and holding
  Play/Pause reach only the main frame's videos (framed players use their
  own full-screen button); a `blob:` video gets a toast, not Nebula's CSS
  full-screen fallback; Send Enter submits any form, without the browser
  rule that skips forms with several fields and no submit button; Find on
  Page still skips `position: fixed` text (it tests `offsetParent`); the
  same-site test approximates the Public Suffix List; no resume positions
  are kept between sessions; a video in a background tab keeps playing.

## 5. Interface

- `ObservableObject` to `@Observable`.
- SwiftUI screens with Liquid Glass from system components only.
- From Nebula: favorites home grid, themes, more search engines.
- System text fields everywhere, so dictation and the iPhone keyboard work.
- Strings in a String Catalog (`Localizable.xcstrings`), English as the
  development language. Set it up early so every new string lands in it;
  Turkish translations come last.
- VoiceOver labels and larger text checked on the TV.

## 6. Storage

- Logins (cookies) in Keychain, settings and favorites in `UserDefaults`
  within its budget; treat Caches as disposable. Measure what survives a
  restart on the TV.

## Later

- Top Shelf and iCloud sync (both need an explicit App ID).
- Phone remote with a pairing code.
- Reader mode improvements.

## Open checks

Each needs a probe on the TV before we rely on it: `WKContentRuleListStore`
and its blocked-load callback, the non-persistent data store, Picture in
Picture (the 27.2 simulator reports it unsupported), the Referer sent through
the undocumented `AVURLAssetHTTPHeaderFieldsKey`, site-bound AutoFill (UIKit
reads the context in the simulator; the TV must show the site's saved
logins), Swift Testing on the TV itself (it passes in the simulator), what
storage survives. The tvOS 26 path has no
device or simulator to run on.

## Ongoing

- Review new Webby and Nebula commits line by line before taking anything
  from them.
- A fixed list of test pages (video, sign-in, heavy JavaScript, forms) to run
  on the TV after engine and input changes.
- An on-device diagnostics log for engine and video failures, read back with
  `devicectl`.
- CI waits until hosted runners carry an Xcode with the tvOS 27 SDK.
