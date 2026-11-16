# Website languages and app language (2026-11-16)

The owner's Apple TV runs in English with region UK, so websites open in
English: the browser tells them the TV's language. The owner wants two
settings that do not affect each other:

1. **Website Languages:** the ordered list the browser tells websites.
   Automatic follows the TV's languages; otherwise a list the user picks
   (for example Türkçe, then English).
2. **App Language:** the language of the browser's own menus. Automatic
   follows the TV; otherwise English or Türkçe.

No app code changed for this note. It compares the ways to do each,
measures what a site receives under each, and recommends one.

**The owner's decision (2026-11-16):** option 1 below, with one website
language rather than a list, both applied at the next launch, and a Quit
Now button in Settings ([Quitting to apply](#quitting-to-apply) compares
the ways to quit). Built as
[`2026-11-16-language-settings.md`](../roadmap/done/2026-11-16-language-settings.md).

**Verdict: the two can be separated completely, but only with one WebKit
SPI**, a C function Playwright relies on. Every way without SPI is partial
(it misses requests, or the menus follow the website language). By the
brief that was the owner's call, so nothing was built before the
owner chose. A second finding
changes the first setting: **WebKit tells sites only the first language of
any list**, so an ordered list has no effect past its first entry.

## The recommendation

1. **Recommended: the override SPI for websites, `AppleLanguages` for the
   app.**
   - Website Languages: at engine load, before the first web view,
     `WKContextConfigurationSetOverrideLanguages` with the chosen language,
     or with the TV's languages when it is Automatic. Every WebKit helper
     process then starts with that list, and the app's own `AppleLanguages`
     no longer reaches sites.
   - App Language: the app's `AppleLanguages` default (Apple's per-app
     language on iOS writes the same key). Removing the key is Automatic.
   - Measured: menus in Turkish with every request and every
     `navigator.languages` in English (UK), and the reverse. Private tabs
     included. Nothing about sites is stored.
   - Cost: both settings apply the next time the browser opens. WebKit
     reads the list when it starts a helper process, and on Apple platforms
     a running network process never takes a new one (measured below). On
     tvOS an app reopens only after it is quit from the app switcher, or
     when the system ends it.
   - Risk: SPI. See [What could break](#what-could-break-with-the-spi).
2. **Runner-up, no SPI: `AppleLanguages` for websites, our own string
   lookup for the menus.**
   - Website Languages writes `AppleLanguages`. WebKit already follows it
     on every request (measured), next launch.
   - App Language: every string the app shows is looked up in the chosen
     `.lproj` instead of the system's choice. SwiftUI `Text` follows
     `.environment(\.locale, …)` live (measured). The 648
     `String(localized:)` calls in the app and BrowserCore, and the
     `UIAlertController`s (28 mentions), need a helper that takes the bundle.
   - Partial in two ways. tvOS's own controls (the keyboard, system
     buttons and alerts, the search controller) follow `AppleLanguages`,
     that is the website language. And `Locale.preferredLanguages` becomes
     the website list for the whole app: the read-aloud voice default,
     extensions' UI language, userscript locale.
   - No SPI, but a large change touching most UI files, and the menus would
     still show the website language in system parts.

The two are not close. Option 1 is a small change (one call at engine load
plus one key) and separates fully; option 2 is a large change and separates
only partly. Option 1's only question is whether SPI is acceptable. The app
already loads WebKit at run time with no SDK headers, and uses two private
classes (`_WKWebsiteDataStoreConfiguration`, `_WKContentRuleListAction`).

For the first setting, the owner also decides between:

- **One language** ("Website Language: Automatic, English, Türkçe, …"):
  what sites receive. Recommended, because the UI then says the truth.
- **An ordered list** as asked. Only its first entry reaches sites: WebKit
  sends `tr-TR,tr;q=0.9` for the list `tr-TR, en-GB`, and
  `navigator.languages` is `["tr-TR"]`. A document-start script could put
  the whole list in `navigator.languages` of pages and frames, but not of
  workers, and the header would still name one language. Websites would
  see two different answers, which WebKit itself calls a bug
  ([bug 262403](https://bugs.webkit.org/show_bug.cgi?id=262403)).

## What a site receives, measured

The simulator's languages set to English (UK) (`defaults write -g
AppleLanguages -array en-GB`, `AppleLocale en_GB`), like the owner's TV.
"All requests" means the page, a frame from another origin, an image, the
page's `fetch`, a worker's script and the worker's `fetch`: in every run
they carried the same header unless the row says otherwise.
`navigator` is `navigator.language|navigator.languages` in the page, the
frame and the worker.

| # | Candidate | Menus | `Accept-Language` | `navigator` |
| --- | --- | --- | --- | --- |
| 1 | Nothing set (today) | Menu | all requests `en-GB,en;q=0.9` | `en-GB\|en-GB` in all three |
| 2 | `-AppleLanguages (tr-TR, en-GB)` at launch | **Menü** | all `tr-TR,tr;q=0.9` | `tr-TR\|tr-TR` in all three |
| 3 | `AppleLanguages` `(tr)` stored in the app's defaults (what an App Language setting writes) | **Menü** | all `tr-TR,tr;q=0.9` | `tr-TR\|tr-TR` |
| 4 | SPI `tr-TR, en-GB` before the first web view | Menu | all `tr-TR,tr;q=0.9` | `tr-TR\|tr-TR` |
| 5 | Row 3 plus SPI with the TV's list (`en-GB`) | **Menü** | all `en-GB,en;q=0.9` | `en-GB\|en-GB` |
| 6 | Row 4 in a non-persistent data store (a private tab) | Menu | all `tr-TR,tr;q=0.9` | `tr-TR\|tr-TR` |
| 7 | SPI `tr-TR` at launch, `en-GB` 6 s later, then a second web view | Menu | second page: all still `tr-TR,tr;q=0.9` | second page: `en-GB\|en-GB` in all three |
| 8 | `AppleLanguages` put in the argument domain after the menus' first lookup ("late") | Menu | all `tr-TR,tr;q=0.9` | `tr-TR\|tr-TR` |
| 9 | Main-frame navigations re-issued with `tr-TR,tr;q=0.9,en-GB;q=0.8,en;q=0.7` | Menu | page: that header; frame, image, both fetches, worker: `en-GB,en;q=0.9` | `en-GB\|en-GB` |
| 10 | Document-start script in all frames setting `tr-TR, en-GB` | Menu | all `en-GB,en;q=0.9` | page and frame `tr-TR\|tr-TR,en-GB`; worker `en-GB\|en-GB` |
| 11 | SwiftUI `Text("menu")` under `.environment(\.locale, tr)` | Text: **Menü**, live; `NSLocalizedString` in code: Menu | — | — |

What the rows show:

- **Rows 2 and 3 are the coupling.** One key moves the menus and every
  request together.
- **Row 5 is the separation.** The menus follow the app's `AppleLanguages`;
  sites follow the SPI. The TV's own list is still readable while the app
  overrides its key: `CFPreferencesCopyAppValue("AppleLanguages",
  kCFPreferencesAnyApplication)` returned `["en-GB"]` with the app's key set
  to `tr` (`CFPreferencesCopyValue` with any host returned `nil`, so not
  that one).
- **Row 7: a change needs a relaunch.** New web content processes take the
  new list (`navigator`), the running network process keeps the old one
  (the header). A page would then contradict itself.
- **Row 8 works, but only by order.** The bundle has already picked its
  localization, and WebKit reads `AppleLanguages` later, at its first
  helper process. From then on `Locale.preferredLanguages` in the app is
  the website list too. It depends on which runs first, and would break
  silently if anything looked up a string later or WebKit read earlier.
- **Rows 9 and 10 are partial.** The header reaches the page's own request
  only; the script reaches pages and frames, not workers or any header.
- **Only one language reaches sites on any WebKit path** (rows 2 to 6):
  the list's first entry and its base language.

## How it was measured

- A throwaway one-file tvOS app,
  [`2026-11-16-language-settings-probe/Probe.swift`](2026-11-16-language-settings-probe/Probe.swift),
  built and installed by `build.sh` next to it (bundle
  `dev.example.languagesprobe`, outside the Xcode project) and run by
  `run.sh`. It loads WebKit at run time from the same path as the browser,
  makes a `WKWebView` through `@objc` protocols as `WebKitBridge.swift`
  does, and has one string, `menu`, in English ("Menu") and Turkish
  ("Menü"). Each run shows the menus and the sites side by side. Launch
  arguments pick the candidate; the file's header lists them.
- The test server's new `/languages` page
  ([`test-pages.md`](../test-pages.md), row 16l) keeps each request's
  `Accept-Language` in `/test-state`'s `languages`, and each scope reports
  its `navigator` values. The probe reads `/languages/state` 2.5 s after
  the page loads.
- A temporary Apple TV 4K (2nd generation) simulator, tvOS 27.2 (24K150),
  Xcode 27.2, deleted afterwards (the pool was full).
- WebKit's source on `main` (2026-11-16), and the iOS 27.2 SDK. The tvOS
  SDK has no WebKit headers at all
  ([`engine.md`](../engine.md#loading-webkit)).

## How WebKit picks the languages

- `AuxiliaryProcessProxy::populateOverrideLanguagesLaunchOptions` gives
  every helper process it launches (web content, network, GPU) one list.
  It takes WebKit's process-wide override list if one is set, otherwise
  the app's `AppleLanguages`, read once per launch into a static
  (`AuxiliaryProcessProxyCocoa.mm`, `platformOverrideLanguages`).
- Each helper writes the list into its own argument domain's
  `AppleLanguages` at start (`XPCServiceMain.mm`, `LanguageCocoa.mm`). The
  web content process answers `navigator.language` from it; the network
  process's requests carry an `Accept-Language` made from it.
- `WKContextConfigurationSetOverrideLanguages` ignores its configuration
  argument and sets that process-wide list. Upstream's comment on it: SPI
  "only (supposed to be) used for testing. However, playwright automation
  tests rely on it."
- A change at run time reaches running web content and GPU processes only
  through the C++ `WebProcessPool::setOverrideLanguages`. The network
  process gets it only on GTK and WPE (`#if USE(SOUP)`). Row 7 matches.

## Ways to set what sites see

| Way | Reaches | Separate from the menus | Applies | Notes |
| --- | --- | --- | --- | --- |
| Public `WKWebView` or `WKWebsiteDataStore` API | — | — | — | None exists. The iOS 27.2 SDK's WebKit headers and `.swiftinterface` have no language member; the only matches are web extensions' `defaultLocale` and `detectWebpageLocale`. tvOS has no WebKit SDK at all. |
| WebKit SPI `WKContextConfigurationSetOverrideLanguages` | every request and `navigator` in every scope, private tabs too | yes (row 5) | next launch (row 7) | Exported: present in the tvOS 27.2 simulator's WebKit and listed in the iOS 27.2 SDK's `WebKit.tbd`. No Objective-C selector in WebKit contains "anguage" on tvOS 27.2 (the probe's `-inventory`), so this C function is the only lever. |
| `AppleLanguages` in the app's defaults | everything (rows 2, 3) | no: it also sets the menus | next launch | Apple calls the key an implementation detail ([forum 769769](https://developer.apple.com/forums/thread/769769)), but its own per-app language writes it. |
| `AppleLanguages` in the argument domain after the menus' lookup | everything (row 8) | yes, by ordering | next launch | A hack: relies on two caches filling in a set order, and changes `Locale.preferredLanguages` for the whole app. |
| Re-issuing main-frame navigations with a header | the page's own request only (row 9) | yes | at once | Misses frames, images, scripts, `fetch`, XHR and workers. Also cannot keep a POST body, and a redirect or Back reloads without it unless caught again. |
| Document-start script for `navigator.language(s)` | pages and frames (row 10) | yes | at once | Not workers, not headers. Needed only if the header and `navigator` came from different sources; with the SPI they already agree. |

## Ways to set the app's own language

| Way | Covers | Applies | Notes |
| --- | --- | --- | --- |
| `AppleLanguages` in the app's defaults | all our strings, UIKit, tvOS's own controls, formats' language | next launch | What iOS's per-app language does. tvOS has no per-app language in Settings ([Apple TV languages](https://support.apple.com/en-ca/guide/tv/atvbc08190a2/tvos)). Device checklist row 24 already ran the app with `-AppleLanguages (tr)`. Couples with the websites unless the SPI is used. |
| Our own lookup in a chosen `.lproj` | our strings only | at once | SwiftUI `Text` follows `.environment(\.locale)` (row 11); 648 `String(localized:)` calls and the alerts need a bundle passed in; tvOS's own controls stay in the TV's (or the website) language. |
| Swapping `Bundle.main`'s class to redirect lookups | our strings, probably | at once | A known hack (`object_setClass`); not measured; tvOS's own controls unchanged. |

## What other browsers do

Only desktop browsers keep a website language list separate from the menu
language. No browser built on `WKWebView` offers one.

| Browser | Website languages | App language |
| --- | --- | --- |
| Chrome (desktop) | Settings > Languages > Preferred languages, ordered ([help](https://support.google.com/chrome/answer/173424?hl=en)) | Windows: "Display Google Chrome in this language", then restart; Mac: the system's |
| Chrome (iOS) | a list in Settings > Languages ([help](https://support.google.com/chrome/answer/173424?hl=en&co=GENIE.Platform%3DiOS)); in Chromium's code it feeds translation and Chrome's own network stack, and nothing passes it to `WKWebView` ([source](https://github.com/chromium/chromium/blob/main/ios/chrome/browser/net/model/ios_chrome_http_user_agent_settings.h)), so pages likely do not see it (not verified) | the system's |
| Firefox (desktop) | Settings > General > Language > Choose…, ordered, separate from the menu language ([help](https://support.mozilla.org/en-US/kb/choose-display-languages-multilingual-web-pages)) | its own setting |
| Firefox (iOS) | none; the system's | the system's |
| Edge (desktop) | Settings > Languages > Preferred languages, ordered ([help](https://support.microsoft.com/en-us/help/4532129)) | "Display Microsoft Edge in this language", then restart |
| Brave | Chromium's list; Shields sends only the first language by default against fingerprinting ([post](https://brave.com/privacy-updates/17-language-fingerprinting/)) | Chromium's |
| Orion (macOS) | one language picker; an open request for more ([feedback 7652](https://orionfeedback.org/api/discussions/7652)) | not confirmed |
| Safari | the system's; macOS has a per-app language in System Settings ([help](https://support.apple.com/en-al/guide/mac-help/mh26684/mac)) | the system's or per-app |

Chrome and Edge restart to change the menu language, as option 1 would.
Brave sends one language on purpose, as WebKit does anyway.

## What could break with the SPI

- **The symbol goes away.** `dlsym` returns `nil`. The engine check would
  log one `engine` line and dim the setting, as Block All Cookies is
  dimmed when its selector is missing. Sites then get the
  TV's language, or the app language if one is set.
- **It stays but does nothing.** Its sibling,
  `WKContextConfigurationCopyOverrideLanguages`, already returns an empty
  array with "FIXME: Delete this function." Nothing would fail visibly:
  sites would get the app's `AppleLanguages`. A UI test that loads
  `/languages` and compares the header with the setting would catch it in
  the simulator on each tvOS update, and a device-checklist row on the TV.
- **The timing changes.** If WebKit started a helper before our call (a
  prewarmed process), that process would carry the old list. The same UI
  test catches it.
- Playwright's WebKit depends on this function, so upstream has a reason
  to keep it working.

## Quitting to apply

Both settings apply when the app opens, and tvOS has no API for an app to
quit or relaunch itself. The ways to get there, compared after the owner
asked for a Quit Now button:

| Way | What the viewer sees | Saved | Risk |
| --- | --- | --- | --- |
| `-[UIApplication suspend]`, then `exit(0)` once in the background (chosen) | the app goes to the Home screen as with the TV button | everything the background path saves: tabs, bookmarks, the store's lists, the add-on copy, the cookie backup, the crash marker removed | private UIKit selector; checked with `responds(to:)`, and without it Settings shows the app switcher steps instead |
| `exit(0)` in the foreground after saving by hand | the picture is cut off as by a crash | only what the quit code remembers to call; each new thing the background path saves would need adding here too, the lost-favourites class of bug | none in API terms |
| The app switcher (TV button twice, swipe up) | three steps of the viewer's own | everything, as any quit | none; it is the fallback note |
| `requestSceneSessionDestruction` | not tried: Apple documents it for closing one of several windows, and a tvOS app has one scene | — | — |
| Relaunching itself | no tvOS API | — | — |

The suspend path reuses exactly what runs when the viewer presses the TV
button, so it cannot save less than a normal trip to the Home screen. The
next launch is an ordinary one: On Launch decides what opens, and the
diagnostics log has no "ended unexpectedly" line, because the crash marker
was removed on the way out. `LanguageTests` checks both in the simulator.
There the process ended about 2 s after Select, most of it the wait for
the cookie backup (the diagnostics log's two `Quit Now` lines).

## Not verified

- The Apple TV itself: everything above is the simulator. The TV may
  launch WebKit's helpers at a different moment.
- Whether a list of two languages ever sends two on the TV. The simulator
  sent one; the survey reports iOS sending several
  ([bug 262403](https://bugs.webkit.org/show_bug.cgi?id=262403)).
- The `Bundle.main` class swap.
- Terminating the network process to apply a change at once: the SPI to do
  it exists in WebKit's source (`-[WKWebsiteDataStore _terminateNetworkProcess]`, `WKWebsiteDataStorePrivate.h`), but it would
  also end private tabs' cookies, which live only in that process. Not
  tried.
