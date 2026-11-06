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
  per-tab private mode stays a global setting as in Webby.

## 3. Privacy

- Google stays the default search engine (owner's choice); the other engines
  remain in Settings.
- Search suggestions off by default (opt-in) and sent only to the chosen
  engine; no requests in private tabs.
- Favicons from the site itself instead of Google.
- Password AutoFill tied to the page's site.
- https by default for typed addresses; LAN addresses keep http.

## 4. Video and input

- Native player from Nebula: scrubbing, WebVTT subtitles; probe Picture in
  Picture.
- Hold Play/Pause to open the native player; "Send Enter" for search fields.
- Keep remote input on UIKit presses and touches, with no `sendEvent:`
  swizzling.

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
Picture, site-bound AutoFill, Swift Testing on the TV itself (it
passes in the simulator), what storage survives. The tvOS 26 path has no
device or simulator to run on.

## Ongoing

- Review new Webby and Nebula commits line by line before taking anything
  from them.
- A fixed list of test pages (video, sign-in, heavy JavaScript, forms) to run
  on the TV after engine and input changes.
- An on-device diagnostics log for engine and video failures, read back with
  `devicectl`.
- CI waits until hosted runners carry an Xcode with the tvOS 27 SDK.
