# Crash audit, 2026-11-07

Roadmap step 3c. On 2026-11-07 the app crashed three times in 17 s on the
owner's Apple TV: MediaPlayer called Now Playing's artwork handler on its own
queue, the handler had been made in main-actor code, and Swift's isolation
check stopped the app (docs/bugs/2026-11-07-page-media-crash.md in `fc6de83`). This audit looked for
the rest of that class and for other ways the app can trap. Thread Sanitizer
and the monkey test are agent S's half of 3c and are not covered here.

What was read: every Swift file in `Browser/`, `Shared/`, `TopShelf/` and
`Packages/BrowserCore/Sources` (about 29,000 lines), and the seven crash
reports of the app the TV held on 2026-11-07.

## Why this class exists

The app, Top Shelf and UI test targets build with
`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` (project level); the package's
targets are nonisolated. A closure written in main-actor code is main-actor
code. When an Apple framework declares its handler type in Objective-C
without `Sendable`, the compiler accepts the closure and Swift 6 adds a
runtime check at its entry instead: called on any other queue, the app stops
in `_dispatch_assert_queue_fail` under `swift_task_isCurrentExecutor`. The
same check guards every `@objc` method of a main-actor class, so a delegate
called off the main thread traps the same way. `MainActor.assumeIsolated`
traps there by design.

A closure is safe when it is made in a `nonisolated` function (or type), or
when the API's queue is the main one and says so (`queue: .main`), or when
its type is `@Sendable` (then it is not main-actor code and must hop itself).

## Callbacks from system frameworks

| Where | What calls it, and on which queue | Verdict | Commit |
| --- | --- | --- | --- |
| `Browser/Video/PageMediaCenter.swift:125` `MPMediaItemArtwork` handler | MediaPlayer, its own queue (the crash) | Fixed: made in a `nonisolated` function | `fc6de83` |
| `Browser/Video/PageMediaCenter.swift:149` six `MPRemoteCommand` handlers | MediaPlayer; no queue is documented | Risk: main-actor closures calling `assumeIsolated`. Fixed: made in a `nonisolated` function, hop when off the main thread, and log it | `1de2f42` |
| `Browser/Video/NativeVideoPlayer.swift:131` `addPeriodicTimeObserver` | AVPlayer, `queue: .main` | Safe | |
| `Browser/Video/NativeVideoPlayer.swift:141` `AVPlayerItem.status` KVO | any thread; the SDK types the handler `@Sendable` | Safe: hops with `Task { @MainActor in }` | |
| `Browser/Video/NativeVideoPlayer.swift:153` `failedToPlayToEndTimeNotification` | `queue: .main` | Safe | |
| `Browser/Video/NativeVideoPlayer.swift:333` caption style notification | `queue: .main` | Safe | |
| `Browser/Video/NativeVideoPlayer.swift:549` `AVPlayerViewControllerDelegate` | AVKit, main thread | Safe | |
| `Browser/Engine/BrowserWebView.swift:190` selector observers of `.contentBlockerDidChange`, `.addOnsDidChange` | every poster is main-actor code (ContentBlocker, AdvancedBlocker, ExtensionLibrary, UserscriptLibrary, PageAddOns) | Safe | |
| `Browser/Engine/BrowserWebView.swift:531` KVO of `WKWebView` title, URL, progress, history | WebKit, main thread | Safe (`assumeIsolated`, allowlisted) | |
| `Browser/Engine/BrowserWebView.swift:526` navigation, UI and script message delegates | WebKit, main thread | Safe. The JavaScript panels' completion handlers go through `OnceReply`, so each is called exactly once even when the dialog is never shown | |
| `Browser/Extensions/ExtensionSchemeHandler.swift:31` `WKURLSchemeHandler` | WebKit, main thread | Safe: answers inside `start`, so nothing is sent to a stopped task (which raises) | |
| `Browser/Engine/ContentBlocker.swift:250` rule list store completions; cookie store, data store, snapshot and `evaluateJavaScript` completions | WebKit, main thread | Safe | |
| `Packages/BrowserCore/Sources/BrowserRemote/RemoteServer.swift` `NWListener`, `NWConnection`, `DispatchSource` handlers | Network and GCD, the server's serial queue | Safe: nonisolated package code, all state on that queue, commands reach the app through `DispatchQueue.main.async` | |
| `Browser/Remote/PhoneRemote.swift:98` observers, `:172` timer | `queue: .main`; `RunLoop.main` | Safe | |
| `Browser/Browser/BrowserViewController.swift:300` four app observers, one of them `UserDefaults.sizeLimitExceededNotification` | `queue: .main` | Safe | |
| `Browser/Browser/BrowserViewController.swift:327` `CADisplayLink` | main run loop | Safe | |
| `Browser/Store/BlocklistLibrary.swift:96` foreground observer | `queue: .main` | Safe | |
| `Browser/Extensions/ExtensionBackground.swift:96` idle `Timer` | main run loop | Safe | |
| `Browser/Browser/BrowserViewController.swift` idle tabs `Timer` (`viewDidLoad`) | main run loop | Safe | |
| `Browser/Userscripts/UserscriptHost.swift:398` `URLSessionTaskDelegate` | URLSession's delegate queue | Safe: a `nonisolated` `Sendable` class. Every other session uses the async API | |
| `Browser/App/SiriIntents.swift` `perform()`, `FavoriteQuery` | App Intents, any executor | Safe: `perform` is `@MainActor`, the query is `nonisolated` and reads favourites through a `@MainActor` function | |
| `TopShelf/ContentProvider.swift` | TVServices | Safe: `nonisolated` class | |
| `Browser/Store/Diagnostics.swift` | its own serial queue | Safe: `nonisolated` enum | |
| `Task.detached` in CookieBanners, TrackingParameterRemoval, BlocklistLibrary | the global executor | Safe: nonisolated closures, `Sendable` results | |
| Keychain (`CookieVault`, `PairingKeychain`), the store (`BrowserStore`, `@MainActor`; its writer queue gets copies of the rows, `StoreWriter`), `AVAudioSession` (no notifications observed), memory warnings (`didReceiveMemoryWarning`) | synchronous, main thread | Safe | |

Not used anywhere, so not at risk today: `AVAssetResourceLoader`,
`NWPathMonitor`, URLSession completion handlers, `WKHTTPCookieStoreObserver`,
`UserDefaults.didChangeNotification`, `UNUserNotificationCenter`, Darwin
notifications, `DispatchSource` in the app. The lint below flags the first
use of most of them.

## Constructs that trap or switch checks off

Counted by `scripts/lint/concurrency-callbacks.py` before the fixes; every one
left is in its allowlist with the reason it cannot fire. The phone remote's
screen list, merged from main afterwards, added one more `assumeIsolated` (a
focus observer on the main queue); the lint flagged it on the merge and it
is listed too.

| Construct | Count | Verdict |
| --- | --- | --- |
| `MainActor.assumeIsolated` | 16 | 15 run only on the main thread (main-queue observers, main run loop timers, WebKit KVO, `RemoteServer`'s main-queue delivery); 1 changed (`1de2f42`), now behind `Thread.isMainThread` |
| `@unchecked Sendable` | 6 | Safe: immutable after init (`AdvancedRulesEngine`, `CookieBannerRules`, `TrackingParameters`), one serial queue (`RemoteServer`, its `Client`), WebKit's main-thread completions (`MainThreadValue`) |
| `nonisolated(unsafe)`, `@preconcurrency import`, `unowned`, `as!` | 0 | |
| `try!` | 0 | The one there was went with the SwiftData store (2026-11-12) |
| `fatalError` | 8 | Safe: all in `required init?(coder:)` marked unavailable; the lint skips that idiom |
| `precondition` | 1 | Safe: `SecretBox`'s fixed nonce and key lengths, set by its callers |
| force unwraps | 11 | Safe: literal URLs, `allCases.firstIndex(of:)`, a key set two lines above, a value behind `== nil ||`, a fixed-length random secret, a non-zero port |

## Numbers that trap

`Int(_: Double)` traps on NaN, on infinity and past `Int`'s range, and `Int`
arithmetic traps on overflow. Numbers from a page, a media file or UIKit can
be any of those.

| Where | Input | Verdict | Commit |
| --- | --- | --- | --- |
| `Packages/BrowserCore/Sources/BrowserCore/WebVTT.swift:98` | a page's subtitle file: hours times 3600 in `Int` | Bug: an hour count past 2.5e15 overflowed and stopped the app with the native player open. Fixed: the time is computed in `Double` | `23a8cec` |
| `Packages/BrowserCore/Sources/BrowserCore/CookieBanners.swift:167` | a duration posted by the cookie banner script in the page | Bug: 1e300 or an infinite value trapped `Int(_:)`. Fixed: `Int(saturating:)` | `d6b79c1` |
| `Packages/BrowserCore/Sources/BrowserRemote/AgentAccess.swift:111` | focus item frames from UIKit for the phone's screen list | Bug: `CGRect.null` is infinite and NaN is possible; both trapped. Fixed: 0 for those, held to a billion points so `intersection` cannot overflow | `89ed0a5` |
| `Packages/BrowserCore/Sources/BrowserCore/PlaybackResume.swift:137` `minutesLeft` | a stored video length, read for every Continue Watching card at each launch | Latent: today's lengths come from `CMTime`, at most 9.2e18 s, which fits. `WatchEntry` is public with any `Double`, and a trap here would crash every launch, so it saturates now | `23a8cec` |
| `Browser/Video/NativeVideoPlayer.swift` log lines | a page's `currentTime`, which a script sets to any number on a video that has loaded nothing, and a segment's end from SponsorBlock | Bug, found by the review of 2026-12-22: 1e300 trapped `Int(_:)`. Fixed: `Int(saturating:)` throughout `Browser/Video/`, and a position or a segment past a week (`PageVideo.longestPosition`) is none | [`numbers-from-outside-stop-native-player`](bugs/2026-12-22-numbers-from-outside-stop-native-player.md) |
| `Packages/BrowserCore/Sources/BrowserCore/AppLinks.swift` Infuse's `position` | the same `currentTime`, read when the page menu makes the link | Bug, found with the one above and fixed the same way | the same |
| `MediaSeek.clock`, `AdvancedRuleGuard.verdicts`, `StoredTime.seconds`, `PhoneLibrary`'s dates | a finite but huge time, a share of a viewport of no size, a date from a backup file | Latent. Saturate now | the same |
| Zoom percentages (`PageMenuView`, `SettingsView`, `SiteSettingsView`, `BrowserViewController`) | the tab's zoom | Safe: clamped to 0.25 to 10 (`ZoomSteps.clamped`, also for a saved zoom at load); Fit to Width clamps its own and maps NaN to the minimum | |
| `Browser/Remote/AgentInspector.swift:104` pointer | the pointer position, inside the screen | Safe | |
| `ExtensionArchive`, `WebSocketFrame`, `HTTPRequest` offsets | downloaded archives, phone frames | Safe: every offset is checked against the buffer before it is read; `UInt64` shifts do not trap | |
| `Task.sleep(for: .seconds(x))`, `DispatchTime + x` | wall-clock differences and constants | Safe: finite | |

String index arithmetic (`MediaRequest.swift:81`, `UserscriptMatching.swift:113`,
`FilterListText.swift:71`, `RuleListIdentifier.swift:34`) and array indexes
in hot paths (`NativeVideoPlayer`'s subtitles, fixed at init; `TabManager`)
were read: each index is checked or found first.

## Crash reports on the Apple TV

`scripts/device/crashes.sh --all` on 2026-11-07, seven reports of the app:

| When | What | Verdict |
| --- | --- | --- |
| 11-07 18:59, 21:41, 21:44 (three) and one more at 21:44 | `PageMediaCenter.artwork` closure, `_dispatch_assert_queue_fail` on MediaPlayer's `accessQueue` | Fixed, `fc6de83` |
| 11-07 19:20 | `NSException` from `-[UISearchController initWithSearchResultsController:]` in `AddressSearchController.init`, opened from the menu's Search, with the accessibility runtime on (an agent run) | Open (docs/bugs/2026-11-07-search-screen-exception.md). The only raise in that method in the tvOS 27.2 simulator's UIKit (24K150) is for a nil results controller, and our code never passes nil. The build's commit is unknown: the reason `install.sh` now records each build's binary UUID |
| 11-06 22:27 | WebCore assertion in `Style::Resolver::~Resolver`, reached from `MediaSessionManagerCocoa::updateNowPlayingInfo` destroying a `Page` | Fixed by the move to WKWebView (docs/bugs/2026-11-06-now-playing-webkit-crash.md). The build ran the UIWebView engine (a `WebThread` in the report): WebKitLegacy tore a page down on its WebThread while the main thread's Now Playing timer walked its media. WKWebView keeps pages out of the app process (`ff23977`, `f575647`) |

## MetricKit

Checked in the tvOS 27.2 SDK: `MetricKit.framework` ships, but every
diagnostic API is marked unavailable on tvOS: `MXMetricManager`,
`MXDiagnosticPayload`, `MXCrashDiagnostic` (`API_UNAVAILABLE(tvos, watchos)`
in the headers), and the new Swift `MetricManager`, `DiagnosticReport` and
`CrashDiagnostic` (`@available(tvOS, unavailable)`, 116 such marks in
`MetricKit.swiftinterface`). The app cannot read its own crash reports on
tvOS. The crash marker below and `crashes.sh` stand in for it.

## What now catches the next one

- `scripts/lint/concurrency-callbacks.py` flags closures given to
  background-queue APIs from main-actor files (artwork, remote commands,
  Network handlers, `DispatchSource`, URLSession delegates and completions,
  resource loaders, observers with `queue: nil`, time observers off the main
  queue), every `MainActor.assumeIsolated`, and the trapping constructs
  above outside tests. It prints nothing when every finding is fixed or in
  `concurrency-callbacks.allow` with its reason. Run against the code before
  `fc6de83`, it names the artwork handler.
- The same lint's `int-of-double` rule (2026-12-22) flags every `Int(` in
  the app, log lines included, that is not `Int(saturating:)` or plainly
  reads text, and in BrowserCore every `Int(` of a `.rounded(` number. It
  cannot see types, so the integers it also finds are in the allowlist
  with the bounded ones, grouped by reason.
- `scripts/device/crashes.sh` reads the TV's reports; `install.sh` prints
  the ones since the previous install and records each build's UUID.
- The crash marker: a launch after a run that ended in front writes
  "Previous run ended unexpectedly" to the diagnostics log
  ([`storage.md`](storage.md#diagnostics-log)).
