# Target: one tvOS browser, the best choice at every layer

Base: this repo (Webby, MIT, history kept). Floor: tvOS 26, with tvOS 27 features
behind `if #available(tvOS 27, *)`. Test device: Apple TV 4K (2nd gen) on
tvOS 27.2; nothing exercises the tvOS 26 path yet. Toolchain and conventions:
[`AGENTS.md`](../AGENTS.md). Sources: [`SOURCES.md`](SOURCES.md).

Status key: **new** = newest Apple API for the job, **current** = supported and
mainstream, **old** = deprecated or superseded. "Probe" means we test it on the
TV before we depend on it.

## Layer by layer

| Layer | Options (newest first) | Age | On tvOS | Pick |
| --- | --- | --- | --- | --- |
| Web engine | `WebPage` + SwiftUI `WebView` (WWDC25) | new | not in the tvOS SDK; probe whether the runtime has the Swift symbols | experiment only |
| | `WKWebView`, system WebKit loaded at runtime | current | works on 27.2 (both our builds run it) | **pick** |
| | `UIWebView` (Webby, AeroTV) | old, deprecated since 2018 | still loads, weaker engine | no; removed in step 2 |
| | BrowserEngineKit (Blink/Gecko) | new | `API_UNAVAILABLE(tvos)` in the 27.0 SDK | impossible |
| | Own engine (Servo, Ladybird) | n/a | no JIT on tvOS, so JavaScript runs slowly | no |
| Engine bridge | Swift with typed `@objc` protocols that mirror the WebKit API, class found at runtime, object cast to the protocol | new | the compiler emits each call from the declared signature, so no hand-written casts | **pick**, in use since step 2 ([`engine.md`](engine.md)); runs in the 27.2 simulator, TV run pending |
| | Objective-C with hand-written `objc_msgSend` casts (Nebula's `BrowserWebView.m`: 1,878 lines, 91 casts in 4 files) | old | one wrong argument type crashes the app | not used |
| UI | SwiftUI with Liquid Glass (`glassEffect`, `GlassEffectContainer`) | new | tvOS 26+, verified; a `Picker`'s pushed list arrives empty on 27.2, so Settings builds its own lists | **pick**, in use for every panel since step 5 |
| | UIKit in code | current | what Nebula does today | kept for the web page host until replaced |
| | Storyboards | old | | no |
| | TVML / TVMLKit | old | Apple has wound it down | no |
| State | Observation (`@Observable`) | new | tvOS 17+; `Observations` needs tvOS 26 | **pick**, in use since step 5 |
| | `ObservableObject` / Combine | current | | no; removed in step 5 |
| | KVO and delegates | old | | only inside the engine bridge |
| Concurrency | Swift 6 strict concurrency, async/await | new | | **pick** |
| | GCD | old | | bridge only |
| Settings, favorites | `NSUserDefaults` | current | persists; on tvOS a warning at 512 KB, the app ended at 1 MB | **pick**, in use; bookmarks, per-site zoom and 21 fallback tabs each kept to a share of 400 KB ([`storage.md`](storage.md)) |
| Cookies and logins | WebKit's persistent store | current | Cookies in `Library/Cookies`, outside Caches; survived a simulated purge in the 27.2 simulator. Site storage sits in `Caches/WebKit/WebsiteData`, the only place it survives a relaunch on the TV | **pick** (step 6); probe a real purge on the TV |
| | Keychain backup of the cookies | current | persists | **pick** (owner, 2026-11-07): a copy restored at launch, since only the Keychain is promised to stay |
| | Cookie copy in `NSUserDefaults` | old | eats the 500 KB budget | no; this app never had one |
| Site data cache | WebKit's HTTP cache and Cache API in Caches | current | tvOS can empty Caches at any time | keep, treat as a cache |
| Bigger local data | SwiftData | new | tvOS 18+ for a custom data store | dropped (2026-11-12): picked on 2026-11-07, then a custom data store over UserDefaults from 2026-11-10; replaced by plain structs in arrays, compressed JSON in UserDefaults suites ([`storage.md`](storage.md#files)) |
| | Core Data | old | | no |
| Sync | CloudKit / iCloud key-value store | current | tvOS yes; needs an explicit App ID with the iCloud entitlement | **later**; Webby's bookmark sync removed in step 6 |
| Remote input | UIKit presses and gestures, no `sendEvent:` swizzling | current | the tvOS 26/27 re-entrancy trap lives in swizzled `sendEvent:` | **pick**, remove swizzling where we can |
| | Game Controller (`GCController`, Siri Remote touch pad) | current | | probe for cursor input |
| Text entry | Native `UITextField` with `textContentType` | current | Continuity keyboard and iPhone password AutoFill (tvOS 15+); sign-in fields also pass the page's origin through UIKit's private `_autofillContext`, which the 27.2 runtime reads ([`privacy.md`](privacy.md)) | **pick**, in use; probe site matching on the TV |
| Video | AVKit `AVPlayerViewController` with Picture in Picture | current | PiP API on tvOS 14+; the 27.2 simulator reports PiP unsupported | **pick**, in use since step 4; probe PiP on the TV |
| | In-page HTML5 video | current | inline playback works in the 27.2 simulator; WebKit's video full screen fails there and goes to the native player; Media Source and ManagedMediaSource are absent, even with WebKit's private preferences on | inline only |
| Ad blocking | `WKContentRuleListStore` (compiled rules) | current | not listed for tvOS in Apple's docs; present and blocking in the 27.2 simulator and on the Apple TV | **pick**, in use: three groups of up to 150,000 rules, compiled once per content digest |
| | Injected JavaScript blocker | old | works anywhere | not built; without the store there is no blocking |
| Top Shelf | `TVTopShelfContentProvider` extension | current | needs an App Group, so an explicit App ID | **later** (owner, 2026-11-06); only Webby has one |
| Phone remote | Our own, on Network.framework | current | Nebula Remote is unauthenticated and cleartext; ours is paired and encrypted ([`remote.md`](remote.md)) | **pick**, in use; the phone panel is being rewritten |
| Tests | Swift Testing (`@Test`) | new | runs in the tvOS 27.2 simulator; not yet tried on the TV | **pick**; page scripts' rules tested in JavaScriptCore |
| Diagnostics | A capped log file in Caches, read with `devicectl` | current | Caches can be purged, which a log may lose | **pick** (step 7, [`storage.md`](storage.md#diagnostics-log)) |
| Strings | String Catalog | new | | **pick**: English and Turkish (step 7) |
| | XCTest | old | | fallback |
| Toolchain | Xcode 27.2, tvOS 27.2 SDK, Swift 6 language mode | new | pinned in `.xcode-version` | **pick** |
| Concurrency defaults | `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` + approachable concurrency (Swift 6.2+) | new | UI code is main-actor by default; background work opts out explicitly | **pick** |
| Liquid Glass placement | Glass from system components only (tab bar, toolbars, sheets); content surfaces stay solid | current Apple HIG | Stack `design.md` rule | **pick**, in use: glass on controls and chrome, solid panels. The rules, colours and radii are in [`DESIGN.md`](../DESIGN.md) (Elevation & Depth, Shapes) |
| Deployment target | tvOS 26.0, tvOS 27 APIs behind `#available` | current | adds Apple TV HD and 4K 1st gen; no tvOS 26 device or simulator to test on | **pick** (owner, 2026-11-06) |
| Project layout | thin app + local Swift packages in Xcode synchronized folders | new | replaces Webby's XcodeGen `project.yml` | **pick** (Stack `apple.md`) |

## Features, pooled from every project

Each source must pass a line-by-line audit before anything comes over.

| Feature | From |
| --- | --- |
| Tabs, history, favorites, start page, find in page, reader view, PiP, private mode | Webby (have) |
| Favorites home grid, themes, 7 search engines | Nebula (taken in step 5: the grid on the start page, 6 of its 10 accent colours, Yahoo and Startpage) |
| Native video player with scrubbing and WebVTT subtitles | ours, behaviour modelled on Nebula's (ideas only; Nebula has no licence) |
| Cursor and scroll modes, user-agent switch, font size | Webby (have); Nebula for refinements |
| Private tabs on a non-persistent data store | ours, from our own earlier tvOS browser work (ported in step 2, per tab since step 3) |
| Privacy fixes: no capture hook, cookie-timeout guard, Clear Cookies clears the copy, https defaults | ours, from `tvos-browser`: https defaults in step 3; the Keychain cookie copy with a 3 s launch guard, deleted by Clear Cookies, in step 7; this app injects no request-capture hook |
| Privacy fixes for Webby: no Google suggestions or favicons by default, AutoFill bound to the site | ours, from the Webby audit (done in step 3) |
| Content blocker | Webby (after audit) |
| Top Shelf (later) | Webby's extension still builds; it needs an App ID and an App Group to show anything |
| Hold Play/Pause for the native player, "Send Enter", re-entrancy guard for the run-loop pump | ideas from PR #2, rewritten by us (step 4; no run-loop pump left to guard) |
| In-page full screen for `blob:` videos | Nebula's CSS fallback, rewritten (step 7) |
| Reader mode | Webby's reader view (have); improvements not planned |
| iPhone password AutoFill into page fields | ours: system fields bound to the page's site (step 3); probe on the TV |
| iCloud sync of favorites and history | new, only with an App ID |

## Open decisions

- ~~Register an explicit App ID?~~ Decided 2026-11-06: stay on the wildcard
  team profile. Changed 2026-11-12 (owner): the owner's build uses an
  explicit App ID set in the gitignored `Config/Local.xcconfig`, never named
  in the repository; Top Shelf works with it, iCloud sync still waits.
- ~~Take Nebula Remote with a pairing code, or leave it out?~~ The app has
  its own phone remote, paired and encrypted ([`remote.md`](remote.md)); its
  phone panel is being rewritten.

## Sources

- Storage limits: Apple Developer Forums thread 16967 (tvOS 9 era, Apple staff).
- `glassEffect` on tvOS 26+: Apple SwiftUI documentation.
- `NSUbiquitousKeyValueStore` on tvOS 9+: Apple Foundation documentation.
- `allowsPictureInPicturePlayback` on tvOS 14+: Apple AVKit documentation.
- BrowserEngineKit availability: tvOS 27.0 SDK headers on this Mac.
