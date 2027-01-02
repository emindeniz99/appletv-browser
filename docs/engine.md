# Engine

WB shows pages in the system `WKWebView`. The tvOS SDK has no WebKit headers,
so the app loads WebKit at run time and calls it through Swift protocols. This
page explains that bridge, what each part does, and what the simulator has and
has not proven.

## Loading WebKit

`WebKitRuntime` (`Browser/Engine/WebKitBridge.swift`) checks for `WKWebView` by
name. On tvOS 27.2 the class is missing at launch, so it calls `dlopen` on the
first path that works:

1. `/System/Library/Frameworks/WebKit.framework/WebKit` (the one that loads in
   the tvOS 27.2 simulator; the binary lives in the dyld shared cache)
2. `/System/Library/PrivateFrameworks/WebKit.framework/WebKit`

Nebula and jvanakker also try `/System/Library/StagedFrameworks/Safari/...`;
we dropped it because nothing on 27.2 uses it.

For each class it needs, `WebKitRuntime` adds our protocol to the class with
`class_addProtocol` and casts the class to the protocol's metatype with `as?`.
A missing class gives `nil`, never a crash. Calls then go through the protocol,
so the compiler emits each message send from the declared signature. The app
has no hand-written `objc_msgSend`.

### Checking the bridge

Nothing checks the protocols' selectors at build time, so a tvOS update that
renamed or dropped one would crash at its first call. At engine load,
`WebKitRuntime.requirements` pairs every WebKit class the app calls (or gets
handed, like `WKNavigationAction`) with its protocol, and `BridgeCheck` in
BrowserCore reads each protocol's required selectors from the Objective-C
runtime (`protocol_copyMethodDescriptionList`: methods, property getters and
setters, initializers and class methods) and asks the class for each one
(`class_respondsToSelector`, on the metaclass for class methods). The
protocols are the list, so a selector added to one is checked from then on.
Only a class that passes adopts its protocol.

- A required part (`WKWebView`, its configuration, the user content
  controller, user scripts, and the navigation action, frame, security
  origin and script message WebKit hands to delegates) that fails makes
  the engine unavailable: no web view is made and the app shows "Web
  Engine Unavailable".
- An optional part turns off its feature: `WKWebsiteDataStore` (private
  tabs fail closed, clearing website data and the cookie backup do
  nothing), `WKHTTPCookieStore` (no cookie backup, no cookies for the
  native player), the controller's rule list methods, `WKContentRuleListStore`
  and `WKContentRuleList` (no ad blocking; the setting says it is not
  supported), the store's lookup, list and remove methods (every launch
  compiles the block lists), `_WKWebsiteDataStoreConfiguration` and
  `-[WKWebsiteDataStore _initWithConfiguration:]` (normal tabs use the
  default store, whose site storage does not survive a relaunch on the TV),
  `_WKContentRuleListAction` (no blocked counter),
  `WKContentWorld` (click and fill scripts run in the page world, no
  scripts in frames), `WKWebViewConfiguration`'s `_setColorFilterEnabled:`
  (Dark Pages inverts pages instead of filtering their colours), `WKSnapshotConfiguration` (no tab thumbnails),
  `WKPreferences` and the configuration's `preferences` (the reading
  script draws the minimum font size instead), the
  configuration's URL scheme handlers and `WKURLSchemeTaskImpl` (no
  extensions and no PDF reader), `WKWebView`'s `themeColor` and `underPageBackgroundColor`
  (the menu's header keeps its default look), `WKWebpagePreferences`'
  `securityRestrictionMode` (Strict Security dimmed) and `overrideReferrer`
  (Referrer dimmed), `WKHTTPCookieStore`'s `setCookiePolicy:` (Block
  All Cookies dimmed), the configuration's `preferences`, `WKPreferences`'
  element full screen and `WKWebView`'s `fullscreenState` and
  `closeAllMediaPresentationsWithCompletionHandler:` (no page full
  screen: full-screen requests go to the native player alone, as before),
  `WKContentWorldConfiguration` and `+[WKContentWorld
  worldWithConfiguration:]` (tvOS 27; the pointer stops at closed shadow
  roots), `WKWebView.interactionState` (tabs come back without Back and
  Forward) and its `fetchDataOfTypes:` and `restoreData:` (tvOS 26; no
  session storage after a relaunch), `WKWebpagePreferences`'
  `preferredHTTPSNavigationPolicy` (tvOS 18.2; links and redirects load as
  asked, no HTTPS-Only) and `globalPrivacyControlEnabled` (tvOS 27; no
  Global Privacy Control, and its Settings row is hidden),
  `WKWebpagePreferences`' `_setContentRuleListsEnabled:exceptions:` (the
  block lists follow the page being loaded, so the page on screen takes
  its choice while a load waits: [Blocking on This Site](#blocking-on-this-site)),
  `WKWebView`'s `_committedURL` (the address at the last commit, not moved
  by `pushState`),
  `WKNavigationResponse` and `WKDownload`, and the URL scheme handlers or a
  non-persistent store (no PDF reader: a PDF link shows WebKit's blank page,
  [PDFs](#pdfs)), `WKWebView`'s `_countStringMatches:options:maxCount:` and
  `_hideFindUI` (Find on Page rings the current match but draws no other,
  [Find on Page](#find-on-page)), `_WKUserStyleSheet` and the controller's
  `_addUserStyleSheet:` and `_removeAllUserStyleSheets` (no site rules, no
  Dark Pages colour filter, no extension CSS, no block-list CSS rules,
  rather than any of them going into the page's DOM;
  `-WBTestNoUserStyleSheets YES` acts so), the controller's
  `_removeUserStyleSheet:` (the style sheets are put back whole, and
  extensions' `insertCSS` fails, [Extensions' CSS](#extensions-css)),
  `WKWebView`'s `_close` (a closed tab's page ends when its web view is
  released, [Closing a page](#closing-a-page)).
- Optional protocol members (`pauseAllMediaPlaybackWithCompletionHandler:`,
  per-frame `evaluateJavaScript`, `setWebsiteDataStore:`,
  `nonPersistentDataStore`, `defaultClientWorld`, `worldWithName:`) are not
  part of the check; each call site asks for them and does without (without
  `worldWithName:`, userscripts that need their own world and extensions do
  not run).

Each failure writes one `engine` line to the diagnostics log naming the
class, the protocol, the missing selectors and what was turned off.

## The protocols

Each one restates the members we call, copied from the iOS 27.2 SDK headers,
with the selector spelled out:

| Protocol | WebKit type | Used for |
| --- | --- | --- |
| `WebKitWebView` | `WKWebView` | create, load, history, KVO state, `customUserAgent`, `evaluateJavaScript` (also in one frame), `takeSnapshot`, `scrollView` |
| `WebKitWebViewPageColors` | `WKWebView`'s `themeColor`, `underPageBackgroundColor` (iOS 15) | the site's colour in the status capsule |
| `WebKitWebpageSecurityRestriction`, `WebKitWebpageReferrer` | `WKWebpagePreferences`' `securityRestrictionMode` (iOS 26.4), `overrideReferrer` (iOS 27) | This Site's Strict Security and Referrer, per navigation |
| `WebKitHTTPCookiePolicy` | `-[WKHTTPCookieStore setCookiePolicy:completionHandler:]` (iOS 17) | Settings > Privacy > Block All Cookies |
| `WebKitWebViewConfiguration` | `WKWebViewConfiguration` | content controller, data store, inline media, autoplay |
| `WebKitUserContentController` | `WKUserContentController` | user scripts, script message handler, content rule lists |
| `WebKitUserScript` | `WKUserScript` | scripts at document start |
| `WebKitWebsiteDataStore` | `WKWebsiteDataStore` | default and non-persistent stores, clearing data |
| `WebKitHTTPCookieStore` | `WKHTTPCookieStore` | the tab's cookies for the native video player |
| `WebKitContentWorld` | `WKContentWorld` | the page world, for scripts run in one frame; named worlds for userscripts and extensions |
| `WebKitURLSchemeHandlers`, `WebKitURLSchemeTask`, `WebKitURLSchemeHandler` | `WKWebViewConfiguration`'s `setURLSchemeHandler:forURLScheme:`, `WKURLSchemeTaskImpl` (`WKURLSchemeTask`), `WKURLSchemeHandler` | extensions' `wbext:` files |
| `WebKitColorFilterSwitch` | `WKWebViewConfiguration`'s `_setColorFilterEnabled:` (private) | Dark Pages' colour filter |
| `WebKitContentRuleListStore`, `WebKitContentRuleList` | `WKContentRuleListStore`, `WKContentRuleList` | compiling the block lists |
| `WebKitContentRuleListCache` | `WKContentRuleListStore` | looking up, listing and removing compiled lists |
| `WebKitWebsiteDataStoreConfiguration`, `WebKitWebsiteDataStoreWithConfiguration` | `_WKWebsiteDataStoreConfiguration`, `-[WKWebsiteDataStore _initWithConfiguration:]` (private) | the persistent store with site storage in Caches |
| `WebKitSnapshotConfiguration` | `WKSnapshotConfiguration` | thumbnail width |
| `WebKitConfigurationPreferences`, `WebKitPreferences` | `WKWebViewConfiguration`'s `preferences`, `WKPreferences` with its private `_setTextAutosizingEnabled:` | Reading > Minimum Font Size |
| `WebKitNavigationAction`, `WebKitFrameInfo`, `WebKitSecurityOrigin`, `WebKitScriptMessage` | `WKNavigationAction`, `WKFrameInfo`, `WKSecurityOrigin`, `WKScriptMessage` | objects WebKit hands to delegates |
| `WebKitContentRuleListAction` | `_WKContentRuleListAction` (private) | the blocked-load counter |
| `WebKitWebViewFind` | `WKWebView`'s `_countStringMatches:options:maxCount:` and `_hideFindUI` (private) | Find on Page's highlight of every match |
| `WebKitWebViewClose` | `WKWebView`'s `_close` (private) | ending a closed tab's page at once ([Closing a page](#closing-a-page)) |
| `WebKitNavigationDelegate`, `WebKitUIDelegate`, `WebKitScriptMessageHandler` | `WKNavigationDelegate`, `WKUIDelegate`, `WKScriptMessageHandler` | delegates we implement |

WebKit calls delegates through `respondsToSelector:`, so our delegate objects
only need the right selectors; they never claim Apple's protocols.

## BrowserWebView

`BrowserWebView` (`Browser/Engine/BrowserWebView.swift`) is the view a tab
shows. It wraps one `WKWebView` and gives `BrowserTab` a small Swift API:

- Loading, history, `stopLoading`, `reload`. Title, URL, loading state,
  `estimatedProgress` and back/forward come from key-value observation.
- Navigation policy: every navigation reaches `BrowserTab` as a
  `NavigationKind` plus a `NavigationTarget`: the main frame, a subframe, or
  a new window (WebKit gave no target frame). Schemes the TV cannot open
  (tel:, mailto:, app links) are cancelled, and so is `file:`: the browser
  shows no local files. A new-window navigation leaves the tab's address
  and user agent alone; WebKit then asks for a web view, and that request
  opens a new tab.
- A web content process that ends (often memory on Apple TV) is logged to
  Diagnostics with WebKit's reason (memory limit, CPU limit, crash), from
  the private `_webView:webContentProcessDidTerminateWithReason:`, which
  WebKit calls instead of the public `webViewWebContentProcessDidTerminate:`
  when both are there. The tab on screen reloads its page by itself, within
  a budget (`CrashRecovery.Budget` in BrowserCore, after tvOSofaBrowse's
  idea):
  - Two reloads per burst. Endings less than 60 s apart are one burst, and
    the third ending of a burst leaves the page stopped. A minute with no
    ending starts a new burst.
  - At most five reloads of one page in ten minutes, whatever the bursts.
    With bursts alone, a page whose process ends a little over a minute
    after each reload would start a new burst every time and reload for
    good. With the cap it stops at its sixth ending (about 5 minutes in).
    A page that lasts two minutes or more each time goes on reloading, at
    most once every two minutes on average, where it was (the open bug
    [`2026-11-07-page-process-keeps-ending.md`](bugs/2026-11-07-page-process-keeps-ending.md)
    names that as one of the owner's choices for its page).
  - A stopped page shows the error screen ("This Page Stopped Working",
    Reload and Edit Address; [The error screen](#the-error-screen)) until
    the user reloads. A reload by hand does not refill the budget, so a
    page that keeps ending stops again at once. An ending on another page
    (the fragment aside) starts from nothing.

  The page comes back drawn with one pixel a point instead of a 4K TV's two
  (`PagePixels` in BrowserCore, WebKit's private
  `_setOverrideDeviceScaleFactor:`), which took 32 to 60% off the peak of the
  pages [measured on the TV](research/2027-01-01-fewer-pixels.md). Text and
  pictures look softer; a video stays sharp. It lasts for that site in that tab, until the
  tab opens another site or the app starts again, and every other page stays
  sharp. It follows a memory limit and a crash alike: a page that tvOS ends at
  its limit reaches the app as a crash. Only an ending of the page on screen
  counts, with the app in front for three seconds or more: what tvOS ends out
  of sight it ends to make room for something else
  ([bug](bugs/2027-01-02-page-comes-back-softer-from-the-background.md)). On a
  1080p TV, which has one pixel a point, nothing changes.

  A page the viewer chose while the old one was still there goes on loading
  when the old one's process ends (`ChosenLoad` in BrowserCore): WebKit drops
  that load, and a reload would bring the old page back
  ([bug](bugs/2027-01-02-chosen-page-dropped-when-the-old-one-ends.md)). A load
  the page started itself and a sent form do not go on.

  A background tab drops its web view and loads the page again when it is
  next shown; its endings use none of the budget. The log line says
  `reloading` (`, drawn with fewer pixels` when it is) or `stopped until the
  user reloads`, with the reason. Before
  2026-11-07 every crash reloaded, so a page that crashed while loading
  reloaded forever; until 2026-11-15 the tab reloaded once, and a second
  ending within 30 s stopped it.
- `alert`, `confirm` and `prompt` arrive through the three `WKUIDelegate`
  panel methods and show as native alerts titled with the host of the
  frame that called them, so an ad in a frame cannot pass for the page.
  A tab in the background, or a page while a menu, prompt or the player
  is on screen, gets none: the call returns at once (`confirm` false,
  `prompt` null). Each completion handler sits in a `OnceReply`
  (BrowserCore), which answers exactly once, and answers "dismissed" by
  itself if the alert goes away unanswered.
- `customUserAgent` per view, chosen per page (see YouTube under Video).
  Switching the user agent reloads the page. What each choice sends is
  under [User agent](#user-agent).
- `evaluate(_:) async -> String?` wraps `evaluateJavaScript`. Strings come back
  as they are, numbers and booleans as text, anything else as `nil`.
- `snapshot(maxWidth:) async` wraps `takeSnapshot` for tab thumbnails.

Only the four most recently used tabs keep a web view (`LiveEngines` in
BrowserCore). A tab whose web view is dropped, or which comes back after a
relaunch or a crash, gets its Back and Forward list and session storage
back (`WKWebView.interactionState`, `fetchDataOfTypes:` and `restoreData:`,
each an optional bridge part; [`storage.md`](storage.md#tab-history)). A tab past the limit that is still loading keeps its web
view for now but stays in the order, and is suspended on the next tab
switch or when its page finishes loading. Four kinds of tab keep their
web view past the four, up to six web views: the native player's tab,
media left playing, typed text and the opener of an open window
([Idle tabs](#idle-tabs)). Idle tabs
give theirs up sooner.

### User agent

Settings > General > Request Websites As, and This Site's Request As,
choose what the browser says it is. Desktop is the default. The strings
are `SafariAgent` in BrowserCore (`UserAgent.swift`); measured in the
tvOS 27.2 simulator on 2026-11-15 with the test server's `/agent` page
([`test-pages.md`](test-pages.md), row 16u):

| Choice | `User-Agent` and `navigator.userAgent` (tvOS 27.2) | `navigator.platform` |
| --- | --- | --- |
| Desktop | `Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Safari/605.1.15` | `MacIntel` |
| iPad | `Mozilla/5.0 (iPad; CPU OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1` | `iPad` |
| iPhone (and YouTube under Desktop or Apple TV) | `Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1` | `iPhone` |
| Apple TV | WebKit's own: `Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)` | `MacIntel` |

- **The version comes from the running system.** Since Safari 26 (2025)
  Safari's version is the OS release's, and tvOS 27.2's WebKit
  (8625.2.8.13.1) is the same branch as iOS 27.2's Safari (8625.2.8.10.7),
  so `Version/` is `ProcessInfo.operatingSystemVersion` as major.minor,
  with the patch when there is one (`26.0.1`). Until 2026-11-15 the
  strings were constants that said 18.0
  ([bug](bugs/2026-11-15-stale-safari-version.md)).
- **The rest is frozen, as Safari freezes it.** `Mac OS X 10_15_7` on
  every Mac since macOS 11 ([WebKit bug 217364](https://bugs.webkit.org/show_bug.cgi?id=217364));
  `AppleWebKit/605.1.15` and `Safari/605.1.15`, never the real build
  ([WebKit bug 278284](https://bugs.webkit.org/show_bug.cgi?id=278284));
  on iOS `Mobile/15E148` and `Safari/604.1`, and since iOS 26 the iOS
  version itself: 18_6 in Safari 26.0, 18_6_2 from 26.1
  ([WebKit bug 298473](https://bugs.webkit.org/show_bug.cgi?id=298473)),
  `18_7` in iOS 27.2 Safari (measured in the iOS 27.2 simulator,
  2026-11-15). Strings of Safari 26: [Niels Leenheer](https://nielsleenheer.com/articles/2025/the-user-agent-string-of-safari-on-ios-26-and-macos-26/).
  `SafariAgentTests` hold each string character for character.
- **What can be read from WebKit, and why the strings are built
  anyway.** Read with lldb in the running app: WebKit's bundle version
  (`CFBundleVersion`, 8625.2.8.13.1, which `WebKitRuntime.version` already
  reads for tab history); `applicationNameForUserAgent`, `Mobile/15E148` by default on
  tvOS; and `-[WKWebView _userAgent]`, `Mozilla/5.0 (iPad; CPU iPhone OS
  18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko)
  Mobile/15E148`. Neither is what a page gets: WebKit picks the desktop
  content mode per navigation, and every request then carries the Mac
  string in the table. Its iOS version is 18_6, not iOS 27.2 Safari's
  18_7, so the iOS strings cannot come from WebKit either.
  `applicationNameForUserAgent` set to `Version/27.2 Safari/605.1.15`
  makes WebKit build Mac Safari's string itself, but it is set once per
  configuration, so it cannot follow This Site's choice per page, and it
  would make Apple TV the same as Desktop. `customUserAgent` per view
  stays. `-[WKWebView customUserAgent]` answers an empty string, not nil,
  for WebKit's own; `BrowserWebView` turns that into nil
  ([bug](bugs/2026-11-15-apple-tv-agent-load-loop.md)).
- **`navigator.platform`** is "MacIntel" in WebKit on tvOS whatever the
  string. Each main-frame navigation sets it to what that Safari says
  (`SafariAgent.navigatorPlatform`) through
  `WKWebpagePreferences._customNavigatorPlatform` (private); the page and
  its frames, of any origin, read it (workers not checked). Set on a
  subframe navigation, WebKit raised an exception in the decision handler
  and the app ended, so it is never set there. Without that selector the
  bridge turns it off and logs it.
- **What stays as WebKit has it.** `maxTouchPoints` is 5,
  `ontouchstart` exists and `pointer: coarse` matches in every mode, as
  on an iPad or iPhone. With the Mac string that is exactly what iPad
  Safari sends by default (desktop websites), so Desktop reads as an iPad
  asking for desktop sites. CSS media queries cannot be changed from the
  app, so making it look like a real Mac (no touch points) would leave
  `pointer: coarse` contradicting it. `navigator.userAgentData` is
  absent and no Client Hints header is sent, even when a page's
  `Accept-CH` asks: Safari supports neither.
- **Requests the app makes for a page** carry the page's agent, so the
  server sees one browser: the native player (`AVURLAssetHTTPUserAgentKey`),
  its subtitles, the playlist sniff and the redirect probe, and
  `GM_xmlhttpRequest`. In Apple TV mode that agent is read from the page
  (`navigator.userAgent`), since `_userAgent` answers the iPad string
  above.
- **Extensions** see the browser's agent: their background and popup
  pages get the Settings choice's string, and a background `fetch` sends
  it too (in Apple TV mode, which has no string outside WebKit, the
  app's own).
- **The app's own requests** say what they are: `WebBrowser/0.1.0 (tvOS
  27.2)`, the app's name from `APP_DISPLAY_NAME` without its space,
  `MARKETING_VERSION` from `Config/Version.xcconfig`, and the system
  (`AppAgent.running`, sent by the shared `browserEphemeral` session
  configuration in `CappedFetch.swift` and by the add-on download
  session). That is the update check, block lists and their catalogs,
  userscript and extension downloads, search
  suggestions, site icons and manifests, and the Now Playing image. Until
  2026-11-15 they sent CFNetwork's default, `Browser/1 CFNetwork/…
  Darwin/…`. Icons, manifests and the Now Playing image go to the sites a
  person visits; they carry no cookies, and a site sees a separate app
  request, not a page load.
- **Checked by** `SafariAgentTests`, `AppAgentTests` and
  `UserAgentSwitchTests` in BrowserCore, and the UI tests
  `UserAgentTests` (each mode on `/agent`, page and frame) and
  `UpdateCheckTests/testAnEqualVersionShowsNothing` (the update check's
  agent).

### Languages

Settings > General has Website Language and App Language, which do not
affect each other ([research](research/2026-11-16-language-settings.md)).

- **Website Language** is what sites are told (`Accept-Language`,
  `navigator.language` and `navigator.languages`, in pages, frames and
  workers, private tabs too). Automatic is the TV's languages, read from the
  global domain (`CFPreferencesCopyAppValue` with any application), because
  the app's own `AppleLanguages` may hold App Language. At launch, before
  WebKit starts any process, `LanguageSettings.applyAtLaunch` hands the list
  to WebKit's C SPI `WKContextConfigurationSetOverrideLanguages`
  (`WebsiteLanguages.swift`). WebKit gives it to every helper process it
  starts and sends only its first language (`tr-TR,tr;q=0.9`), so the
  setting is one language: the TV's or one of 26 (`WebsiteLanguage.choices`).
  A running network process keeps the list it started with, so a change
  waits for the next launch. Without the function the row is dimmed and
  sites get the app's language; the launch line says so.
- **App Language** is Automatic, English or Türkçe. A choice writes the
  app's `AppleLanguages` (the standard suite), which the system reads at the
  next launch; Automatic removes it.
- **Quit Now** shows under the two rows while either differs from what the
  running app uses (`Languages.needsRelaunch`): choosing what Automatic
  already gives shows nothing. It sends the app to the Home screen through
  UIKit's `-[UIApplication suspend]`, which runs the whole background path
  (the tabs, bookmarks and store are saved, the crash marker is removed),
  waits for the cookie backup at most 3 s, and ends the process
  (`QuitToApply`). The next launch is an ordinary one. Without `suspend` the
  row's note says how to quit from the app switcher.
- Extensions' `i18n.getAcceptLanguages` answers what sites are told in this
  run; `getUILanguage` the menus' language.
- **Checked by** `LanguagesTests` (BrowserCore), `ExtensionTests`
  (`getAcceptLanguages`) and the UI tests `LanguageTests`: `/languages`
  (test page 16l) names the chosen website language in every request and
  scope while Settings stays English, and the reverse through Quit Now, with
  the tab back and no crash line after the quit.

### Idle tabs

A tab nobody has looked at for five minutes gives up its web view too, as
a memory warning makes every background tab do (`IdleTabs` in BrowserCore,
`TabManager.freeIdleTabs`). The browser looks every 30 s, so a tab goes
between 5:00 and 5:30 after it was left. A tab that was never shown counts
from when it opened. The log says `Freed 2 idle tabs' engines (unseen for
300 s)`. Shown again, the tab loads its page as a tab past the four live
engines does: its address, Back and Forward, session storage and scroll
position come back, and its picture stays in the sidebar and All Tabs
meanwhile.

Why five minutes, and why at all:

- Every web view has a web content process of its own, a few hundred MB
  for a busy page: the currency page of the open bug started at 375 to
  506 MB in the simulators and grew 60 to 145 MB a minute
  ([`2026-11-07-page-process-keeps-ending.md`](bugs/2026-11-07-page-process-keeps-ending.md)).
- A background page keeps running. In a web view out of the window WebKit
  still ran a 100 ms timer about once a second
  ([`research/2026-11-07-webkit-capabilities.md`](research/2026-11-07-webkit-capabilities.md),
  row 23), so a page that grows keeps growing behind the shown tab.
- The four-engine cap does nothing for a viewer with two to four tabs, and
  that is already too many on the TV: its log of 2026-11-07 has memory
  warnings with 2, 3 and 4 tabs open (device checklist 4, heavy pages).
  The app's own footprint in that log is 9 to 127 MB, so the memory is the
  pages'.
- Five minutes is what tvOSofaBrowse keeps an inactive tab's page
  ([research](research/2026-11-08-comparison.md), its Stability notes). A
  freed tab costs a reload when it comes back, so a shorter time would
  reload tabs a viewer flips between to compare two pages or look
  something up.

It is a constant (`IdleTabs.limit`), not a setting: nothing in
[`DESIGN.md`](../DESIGN.md) asks for one, and the cap and memory warnings
still apply. `-WBIdleTabSeconds <n>` shortens it for a test.

What keeps its web view however long it waits:

- The tab on screen.
- A page still loading. It goes at a later look, once loaded.
- Sound that goes on behind the shown tab (When You Switch Tabs > Keep
  Playing).
- Media that was playing when the tab was left: the page's media is
  suspended with the tab and plays on from there when it is shown, and a
  reload would start it again from nothing.
- The tab whose video the native player shows, full screen or in Picture
  in Picture: when the player closes, the page takes the video's time back
  ([Picture in Picture](#picture-in-picture)).
- Text the user typed into a field of the page through the app's prompt
  (a field or a sign-in form), until the tab shows another document. A
  reload would empty the field. The app writes every typed text into
  pages itself (`PageFill`), so it knows without asking WebKit; text a
  page script put there, or a choice in a `<select>`, does not count.
- A tab whose page opened a window with `window.open` while that window
  is open (`TabOpeners.hasOpenWindow`, kind `window`): a sign-in or
  payment page in the window finishes, and the page that opened it is
  still there, with its state, when Back on the window's first page
  closes it. A form's window counts too (New windows, below). A
  `target=_blank` link does not: other browsers open those without an
  opener (`noopener`), and a tab the user
  opened from the link menu is theirs, not the page's. TV Bro spares such
  a tab for the same reason (`fac7dd5`, idea only).

  Since 2026-12-17 the window is a real one, with `window.opener`
  ([Page scripts](#page-scripts), New windows): a sign-in page in it
  answers by `postMessage` and closes itself, and the opener, kept here,
  is the page that hears it. Before, the window was a tab that loaded the
  address itself, `window.open` returned null and many pop-up sign-in
  libraries took that for a blocked pop-up.

The four-engine cap keeps the last four too, within a ceiling
(`IdleTabs.capKeep`, `LiveEngines.trim`, `TabManager.suspendSurplusEngines`).
Until 2026-12-08 the cap took them: after four other tabs, a page whose
video played in Picture in Picture could not take its time back
([bug](bugs/2026-12-07-engine-cap-drops-kept-tabs.md)).

- A kept tab inside the four takes one of the four places.
- Past the four, at most two kept tabs (`TabManager.maxKeptPastLimit`)
  hold a web view, six in all. With more, the oldest kept one goes, as any
  tab past the four did before.
- The native player's tab keeps its web view even past the six, since the
  player hands the video's time back to it. There is one player, so the
  browser holds at most seven, besides pages still loading.
- A memory warning frees every background tab, kept ones included.

Why two: the TV warned of memory with two to four tabs open (its log of
2026-11-07, above), and a heavy page's web content process reached 375 to
506 MB in the simulators. Without a ceiling, a viewer who watched one video
after another kept an engine for each until a memory warning took them
all, the player's tab with them. Two covers the usual cases (a video left
playing, a form left half-filled, a page waiting for its sign-in window)
and stops the growth. The numbers are
estimates, not measured on the TV; the app's own footprint stays small (9
to 127 MB in that log), and under pressure the system ends page processes
first. A background tab whose process ended loads its page again when
shown.

Private tabs are freed like the others, and nothing about them reaches the
disk. Their Back and Forward list (`interactionState`) waits in the tab's
memory for its next web view and goes with the tab; session storage is not
kept for them, so a private page that kept a form step only in session
storage starts that step again. Their cookies and site storage stay in the
private store, which lasts while any private tab is open. Before this
change a private tab that lost its engine (past the four live ones, or a
memory warning) came back without Back and Forward.

The engine view has `isUserInteractionEnabled = false`. The browser moves its
own pointer and sends clicks into the page with JavaScript, as Webby did.

### Page scripts

One `WKUserScript` of the browser's runs in the page's own world, at
document start in every frame: `PageScripts.videoShim`, the full-screen
methods a page calls and the wrapped media session `setActionHandler` (see
Video and Page media). It puts no name on `window` and has no message
handler in the page's world, so the page has no `window.webkit`. It tells
the browser with an event whose type starts with a channel made at random
for each main-frame navigation (`PageWorldNames`), dispatched at the video
or element in question. The video bridge (`PageScripts.videoBridge`) listens for it in a
world of the browser's (`BrowserWebView.videoWorld`: the pointer world,
which reads closed shadow roots, where WebKit can make it, else the
default client world), from document start, so before any listener of the
page's, and stops it there; it posts to its `__wbVideo` handler, which only
that world has and which takes messages from subframes too. The media
session events go to `mediaState`, which runs beside the bridge in its
world (`BrowserWebView.BaseScripts.videoClient`), the same way. The
other scripts every page gets run in WebKit's default client world, which
shares the page's DOM but none of its JavaScript (`BrowserTab.baseScripts`).
Until 2026-12-01 the whole video bridge ran in the page's world
([bug](bugs/2026-11-21-video-bridge-names-identify-browser.md)).

A page can reach a frame's window before the browser's scripts do: a
frame whose `src` is still loading holds WebKit's first empty document,
which gets no user scripts, and WebKit keeps its window for the frame's
page. The shim there takes the page's `Event` and the rest, so the page
reads the channel, and a page-world userscript's binding there shows the
page its handler's name. WebKit's switch that would give the first empty
document the user scripts (`ShouldInjectUserScriptsInInitialEmptyDocument`)
is a WebCore setting no `WKPreferences` key reaches. So nothing a page-world
script holds may outlast the load: `BrowserWebView` makes new
`PageWorldNames` at each main-frame navigation that leaves the document
(`willLoadPage`; a fragment step keeps them) and gives WebKit its base
scripts again with them, and nothing the page's world tells counts as an
act of the user's (Page media). `scripts/lint/page-world.py` lists every
script that reaches the page's world with the test that tries it in such a
frame ([bug](bugs/2026-12-03-prepared-frame-reads-launch-names.md)).

- **New windows are WebKit's own.** `window.open`, `target=_blank` links
  and forms reach the UI delegate
  (`webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:`)
  at an http(s) address or a blank one, and the pop-up rules below decide.
  What they let through opens as `PageWindow` (BrowserCore) says:
  - A `window.open` after a click is a real window. The tab's web view is
    made from the configuration WebKit passed, which links it to its opener
    (`BrowserWebView.init(window:…)`), and goes to WebKit before the tab
    loads anything: WebKit loads the window's page into it. `window.open`
    returns the window and its page has `window.opener`, so a sign-in or
    payment page answers its opener by `postMessage`
    ([research](research/2026-12-17-popup-windows.md)). The tab opens
    after its opener and shows at once, with opener kind `window`
    ([Idle tabs](#idle-tabs)). A blank window (`window.open('')`) works
    too: the opener writes into it or sends it on.
  - WebKit requires that configuration as it is: the opener's process pool
    and data store (a private tab's window is private, a profile's stays
    in the profile) and its URL scheme handlers, which cannot be set
    twice. It shares the opener's user content controller, so the window
    gets a new one, with the base scripts, handlers, block lists and
    add-ons any tab gets; the opener's scripts and handlers stay the
    opener's. The preferences object stays shared; what the browser sets
    on it is app-wide.
  - `window.close()` in the window (`webViewDidClose:`) closes its tab on
    the next turn: on screen, its opener shows again, as after Back on the
    window's first page; behind another tab it just closes. Only a tab
    whose web view WebKit asked for closes: WebKit also asks for a page
    with one entry in its history, and a page in a tab the user opened
    must not close it. A window's tab whose web view an idle tab or a
    memory warning freed loads its page again in a view of its own,
    without the opener.
  - A form whose target is a new window (`target=_blank`, or the name of a
    window that does not exist yet) is a real window too, since
    2026-12-17 (`PageWindow.Source.form`, from WebKit's navigation type):
    WebKit posts the form, body included, into the view, and gives or
    withholds `window.opener` by the form's `rel` as the HTML standard says
    (`_blank` implies `noopener` unless `rel=opener`; `noreferrer` also
    drops the `Referer`). A payment provider's legacy cart button posts
    into a named window this way
    ([research](research/2026-12-17-form-popup-windows.md)); before, its
    POST arrived as a GET with no body. Its tab has opener kind `window`
    whether WebKit gave it an opener or not: the browser cannot tell.
  - A `target=_blank` link still opens as a tab that loads the address
    itself, without an opener, as other browsers open those (`noopener`).
    A window This Site > Pop-ups > Allow lets through without a click
    stays such a tab in the background, which loads when shown, so a page
    that opens itself again cannot fill the memory. With Settings > Open
    Pop-ups in New Tabs off, the address loads in the tab itself, and a
    blank window opens nothing. In both, a form's POST arrives as a GET
    with no body. Before 2026-12-17 every window was such a tab, and
    `window.open` returned null.
  - Until a page of its own commits, a window is named `about:blank`, Not
    Secure: its first document has the opener's origin, and the opener can
    write into it. Only the commit gives the tab the address
    (`ShownAddress`, `TabAddress`), whoever started the load. A window sent
    from a site to `about:blank` or a `blob:` page loses the site's name.
    From 2026-12-17 to 2026-12-22, in v0.7.0 and v0.8.0, the tab was named
    for the address asked for ([bug](bugs/2026-12-22-window-names-uncommitted-address.md);
    `WindowNameTests`).
  - The phone remote lists a window's tab as any other tab.

  `javaScriptCanOpenWindowsAutomatically` is
  on (`WebKitPopupPreference`), so WebKit asks for every window, with a
  user gesture or without one, and the browser decides. A WebKit without
  it drops a window no gesture opened before the browser hears of it;
  windows after the browser's click still open. Until 2026-11-21 a script
  in the main frame's own world replaced `window.open` and cancelled clicks
  on `target=_blank` links to post them to a `__wbBridge` handler, which
  told every page that it ran in this browser
  ([bug](bugs/2026-11-21-bootstrap-names-identify-browser.md)); subframes
  already used WebKit's.
- A page gets a window only within 2 s of a click the browser itself sent
  into it, and one window per click (`PopupPolicy` in BrowserCore); after
  a click on a link, only a window to that link's address
  ([Pop-ups and tab-unders](#pop-ups-and-tab-unders)). The
  check is native and covers every frame's new-window requests alike.
  Other requests are dropped with a "Blocked a pop-up" toast; the rest of
  a burst after an honoured window is dropped quietly. Since WebKit asks
  for every window, a subframe's window without a click gets the toast
  too; before 2026-11-21 WebKit dropped it unseen.
- Tabs have no limit, and none closes by itself. New Tab and an honoured
  window open a new tab; an `appletvbrowser://open` or `search` link does
  too ([README](../README.md#links-into-the-app)), unless
  the current normal tab shows the start page, which then loads it. Close
  All in the Tabs screen clears them. At most four tabs keep a live engine
  (`LiveEngines`); a memory warning suspends the others and drops their
  thumbnails.
- **Page changes.** `PageScripts.pageChanges`, in the client world of the
  main frame, watches the page's DOM and its scrolls and posts to
  `__wbChanges`, a handler only that world has, so the hover test and
  smart focus's ring look again (Hover refresh, below). A WebKit without
  the client world sends no such notices.

### Pop-ups and tab-unders

Ad sites rode on the one-window-per-click rule. A press on a video
thumbnail (a link) let the page's click handler open an ad window on top
(a pop-under), or open the real page in the new tab and send the user's
own tab to an ad (a tab-under). The rule since 2026-12-05 (the owner's,
`PopupGuard` in BrowserCore):

- **A click on a link** (an `a` or `area` with an `href`, the element
  clicked or an ancestor, through shadow roots and slots) lets the page
  open one window, and only to that link's own address, the fragment
  aside. A `target=_blank` link and a handler that opens the link's
  address work; a window anywhere else, another page of the same site
  included, is refused with the "Blocked a pop-up" toast, and the link
  opens as it would. Only a web address that leaves the document counts as
  a link: `href="#"` and `javascript:` links are buttons in all but name,
  and many sign-in buttons are written that way.
- **The page cancelled the link** (its handler called `preventDefault` and
  only tried to open the ad): the browser opens the link in the tab
  itself, as a load of its own, unless the page already shows that address
  (its own router moved there). The owner was told "the link opens"; with
  the link cancelled, nothing would. It happens once per click, and only
  when a window elsewhere was refused for that click: a cancelled link
  with no window is a page's router at work.
- **A click on anything else** (a button, a `div`) keeps the old rule: one
  window within 2 s, wherever it goes. Sign-in pop-ups and share buttons
  open as before.
- **Tab-unders.** For 10 s after the page opened a window, or had one
  refused by the link rule, a main-frame navigation of its own tab to
  another site is refused, with the same toast when the tab is on screen.
  What the user started goes through: the clicked link and its server
  redirects, the browser's own loads (typed, a bookmark, the link it opens
  for a cancelled click), Back, Forward and Reload. Moves within the page's
  own site go through. The guard ends early at the user's next click into
  the tab and when a load the user started commits. A window refused for
  want of a click does not start it, so a sign-in that falls back to a
  redirect when its pop-up is blocked still works.
- **This Site > Pop-ups.** Block and Allow are unchanged: Block refuses
  every window, the link's own too (a plain link still navigates), and
  opens nothing for a cancelled link; Allow takes every window. Allow also
  turns the tab-under guard off: the user trusts that site's windows, and
  a site that opens a window and moves its tab on purpose gets a way out.
- **Unchanged:** a userscript's `GM_openInTab` (one tab right after a
  click, wherever it landed), extensions' tab APIs, and private tabs,
  which follow the same rule with the guard in the tab's memory.

**Where the click landed.** Every click (Select in smart focus or with the
pointer, Tap to Click, the phone remote's clicks, a page offer's control)
goes through `BrowserTab.click`, which runs the click script twice: first
without dispatching, which answers what is under the pointer and the link
around it (`PageFunctions.clickedLink`), then to click, which also answers
whether the page cancelled the click (`dispatchEvent` returned false,
`PageFunctions.mouseClick`). A frame from another origin gets the same two
runs. Both run in the browser's own content world (the pointer world, else
the client world, as the click always has), so the page sees neither the
lookup nor its answer and cannot move the link between the two. The window
request reaches the browser during the second run, after the link is
known. With Trusted Clicks the lookup is the same, but WebKit sends the
click. On a link the lookup also adds a capture listener for `click` to
the link's window in the browser's world, which keeps the event; once
WebKit's click is done, `PageScripts.clickCancelled` reads
that event's `defaultPrevented`. When the listener saw nothing, the
browser cannot tell and does not open a cancelled link itself.

Known limits:

- A page that rewrites a link's `href` in its `mousedown` handler (some
  search engines do, for tracking) and opens that address in a window has
  it refused; the `href` is read after WebKit's own mouse move, so one set
  in `mousemove` counts.
- While the clicked link or a browser load is in progress, a navigation
  to another site passes as its server redirect, as in Block Automatic
  Redirects (`RedirectGuard.loadWindow`): WebKit does not tell a server
  redirect from a script's navigation in its public API. A page that sends
  its tab away while the link it did not cancel is loading can still get
  through.
- A tab-under that waits longer than 10 s, while the user stays in the new
  tab, gets through. Chrome's experiment held until the user's next
  gesture instead; see below.

**How others decide, and what we chose.**

| Browser | Which window a click may open | Tab-unders |
| --- | --- | --- |
| Safari (WebKit) | One while the page handles a real user gesture; WebKit carries the gesture through a short timer. Where the click landed does not matter. Per-site Allow, Block, Block and Notify | No rule found |
| Chrome | One per transient user activation (HTML's, 5 s), which `window.open` uses up; where the click landed does not matter. Per-site allow; sites on Google's abusive-experience list get none | An experiment (2017, `BlockTabUnders`): a cross-site navigation with no gesture, in a background tab that opened a pop-up since the user's last gesture there, was blocked with the redirect-blocked notice. No timer. It never shipped; today's code only measures it |
| Firefox | One per event from a list (click, mouseup, submit and others); where it landed does not matter | Bug 1406886, still open; nothing shipped |
| sofa-tv-browser `63e7fff` (Android, GPL-3.0) | WebView's own hit test names the pressed link (for a picture link, the link around it); a window is allowed when it goes to the link's address or the link's host; a link whose address is unknown allows nothing | Not in that commit |
| Nebula fork `d4b63bc`, `70b407a` (no licence) | A page-world script records the clicked `a`; a window within 800 ms goes through when its origin is the link's; a refused one makes the script follow the clicked link if it is the page's own origin. Windows that pass ask "Open in new tab?" with "Stay on this page" focused | Not handled |

The pick is the owner's: the link's exact address. The runner-up is the
link's host or origin, as both TV browsers do. It would let a site's own
`mousedown`-rewritten link through (above), but also any window to the
link's host, and on sites that serve their own ad pages it would let the
ad through; the owner chose the address. A prompt per window (Nebula)
costs a press on every honest window. The lookup in the page's world
(Nebula) would tell every page the browser is there and let it change the
answer; ours runs where the page cannot see it. For the tab-under time we
took a timer and the next click rather than Chrome's "until the next
gesture": a person finishing a sign-in or a payment in the new tab takes
longer than 10 s, so the opener's own move at the end of such a flow is not
caught, while a tab-under fires in the click's handler or a moment after.

`PopupGuardTests` (BrowserCore) covers the decisions;
`BrowserUITests/PopupGuardTests` runs the test pages
([`test-pages.md`](test-pages.md), row 10c) in the simulator.

### Async JavaScript and the pointer

Every script call is async. Nothing waits for the page on the main thread or
runs the run loop, which tvOS 26 and 27 punish with re-entrant event delivery.

The click script and the scripts that act on what it found (filling a
field or sign-in form, choosing a `<select>` option, Send Enter) run in
WebKit's default client world through
`evaluateJavaScript:inFrame:inContentWorld:completionHandler:`. They share
the page's DOM but not its JavaScript, so a page cannot replace
`JSON.stringify` to forge the click's answer or plant the field the fill
writes into. A WebKit without content worlds runs them in the page world.
On tvOS 27 they, the hover test and Snap to Links run in the pointer world
instead, which shares the page's DOM the same way and reaches closed shadow
roots ([What the pointer reaches](#what-the-pointer-reaches)). Dark Pages'
script runs in the client world too; zoom and the video scripts stay in the
page world.

The display link asks the page what is under the pointer at most about 8 times
a second, and only after the previous answer came back. An answer for a tab
that is no longer shown is dropped. Click, hover and form filling each take one
round trip.

The pointer position becomes page coordinates in Swift: convert the screen
point into the scroll view, then divide by `scrollView.zoomScale`
(`PageGeometry` in BrowserCore). The page script subtracts `scrollX/scrollY`
before it looks for the element under the point.

## Remote input

`BrowserViewController` turns the Siri Remote (and a keyboard) into a mouse.
The rules are pure functions in BrowserCore, each with tests; the numbers here
are their constants. [`remote-controls.md`](remote-controls.md) maps every
remote input against every screen, with the free slots.

### Moving the pointer

- **Touch surface** (`TouchPointer`). The gain depends on the swipe's speed,
  smoothed over a few events: 0.35 below 200 touch points per second (a
  precision zone, after Eugene's `BrowserCursorSpeedScale`), rising to 1 at
  900 and to 1.7 at 3,900 and above. Pointer Speed multiplies it (Normal is
  1.6). The first 8 touch points after the thumb lands move nothing, so
  pressing the clickpad does not nudge the pointer. The old curve was 1 to 2.6
  with no dead zone. On the Apple TV, a pyatv swipe of 100 units in 1 s moved
  the pointer 118 points (the old curve gives about 360), and 250 units in
  0.3 s moved it about 1,000 points.
- **Arrow buttons** (`PointerKeys`, after TV Bro; `ArrowPress`). With
  Pointer Mode > Pointer the thumb already moves the
  pointer, so the clickpad's edges and a keyboard's arrows scroll instead
  (owner, 2026-11-08): each press jumps what scrolls under the pointer, a
  panel first, then the page (`jumpScroll`).
  With Click Only they are the only way to move the pointer and move it
  while Settings > Siri Remote > Arrow Buttons is Move Pointer (the default): 18 points at once, and held past 0.25 s a glide from
  320 points per second, gaining 1,500 per second, up to 1,500. A held arrow
  crosses a 1920-point screen in about 1.9 s; Pointer Speed scales it. Every
  new press starts over from a step. A keyboard's two arrows together glide
  diagonally at the same speed. A keyboard's Page Up and Page Down jump the
  page; Scroll Page in the setting makes the arrows jump it in Cursor mode
  too. Held arrows are kept per press
  (`HeldPresses`): a press whose release never reached the browser is let
  go when the same arrow goes down again, when UIKit reports it ended, or
  when a screen comes up over the page. Before, one lost release kept the
  pointer gliding for good ([`2026-11-07-pointer-glide.md`](bugs/2026-11-07-pointer-glide.md)).
- **A thumb on the surface while the arrows move** (`ArrowTouchGuard`). The
  owner's thumb brushed the touch surface while pressing the clickpad's
  edges, and the pointer slid off where the arrows put it. When an arrow
  press begins, the touch moves of the last 0.15 s are undone (the thumb
  rolls before the press reaches the app); while an arrow is held, touch
  moves nothing; for 0.5 s after the last arrow comes up, touch must travel
  60 touch points (a fresh touch needs 8) before it moves the pointer.
  Settings > Siri Remote > Pointer Mode > Click Only stops touch moving
  the pointer at all, in Cursor and Drag mode: the clickpad still clicks,
  holding still grabs or switches the page to smart focus, and the arrows
  move the pointer. A resting thumb then does not drive Scroll at Screen
  Edges either.
- **Screen edges.** A pointer pushed to an edge, by touch or a held arrow,
  scrolls the page (Scroll at Screen Edges).
- **Snap to Links** (`PointerMagnet`, on by default). 0.18 s after the
  pointer stops, the page reports the boxes of clickable elements (the hover
  test's selector) at 17 points within 28 points of it
  (`PageFunctions.clickableBoxes`), and the pointer eases onto the nearest:
  a small element's middle, or the nearest point 10 points inside a long
  one. It stays put when it is already on one, never pulls toward an element
  behind its last move (a row of arrow taps was pulled back after every tap
  on the TV), and drops an answer that comes back after the pointer moved.
- **Hover refresh.** Besides after each move, the hover test (the
  pointer's tint over something clickable) is checked
  again after a navigation, a tab switch, the end of an animated scroll, and
  when the page reports a change: `PageScripts.pageChanges`, in the client
  world, watches DOM mutations and scrolls anywhere in the page and sends
  one message per burst,
  300 ms after it ends, or 1 s after it began for a page that never goes
  quiet (`PageFunctions.changeNotifier`). No timer runs while nothing
  changes.

### Scrolling what is under the pointer

The remote scrolled only the page's own scroll view, so a panel that
scrolls inside the page could not be scrolled at all (owner, on the TV,
2026-11-08: a station list in an `overflow: auto` box beside a map). Now a
scroll goes to what scrolls under its anchor, as a desktop wheel does
(`PageScroll.swift` in BrowserCore):

- **The anchor** is the pointer's position; in smart focus the hidden
  pointer sits on the highlight. Scroll mode kept the position it began at,
  marked by a ring, until it was removed on 2026-11-15 (ROADMAP 6i).
- **What scrolls there.** At the first scroll after the anchor or the page
  changed, the page is asked once
  (`PageScripts.scrollAnchor`, in the pointer world): `deepElement` finds
  the element at the anchor through shadow roots and same-origin frames,
  and `PageFunctions.scrollChain` walks up from it (through slots,
  shadow hosts and frame elements) to every element that scrolls on an
  axis: overflow `auto`, `scroll` or `overlay` and content larger than its
  box. A same-origin frame's own page counts; the top page's root and body
  do not, since the scroll view scrolls them. The chain stays on that
  world's `window`. On a frame from another origin the anchor goes into it
  with the click's frame routing (`FrameClickTarget`), and the chain lives
  in that frame's client world.
- **Each scroll.** The phone's `s` messages go to the chain one step at a
  time, in CSS pixels (points over
  the scroll view's `zoomScale`, so reflow zoom is accounted for).
  `PageFunctions.scrollAlong` gives each element what it has room for,
  nearest first, and what is left goes to the page's scroll view: a panel
  at its end hands the scroll on. Steps are `instant`, so a page's
  `scroll-behavior: smooth` does not hold each one back; parts of a pixel
  are kept per element, so a slow swipe still moves a panel. Arrows and
  Page Up or Down jump the first element that scrolls on that axis by the
  same share of its box as of the screen for the page, and the page jumps
  only when no element moved.
- **Fallbacks.** Nothing scrollable at the anchor scrolls the page as
  before. A page that has not answered the lookup within 0.3 s, or a step
  within 0.5 s, gets its scroll view moved instead. Elements that left the
  page make the next scroll look again. Edge scrolling (the pointer pushed
  against the screen's edge) still moves the page.

In the simulator (tvOS 27.2, 2026-11-08), on `/scrollers` with the pointer
over the panel: phone scrolls of 320 points moved the panel 320 pixels and
the page not at all; 1,920 more filled the panel's remaining 656 and moved
the page the other 1,264. Scroll Mode (since removed) entered with the
pointer over the page beside it scrolled only the page. On `/scrollers?cross=1` the box
inside the other origin's frame, then that frame's own page, scrolled 320
each. At 200% reflow zoom, 320 points moved the panel 160 CSS pixels. A
focus UI test (`testArrowsScrollWhenTheTouchSurfaceMovesThePointer`) jumps
the panel with Down in Pointer mode and checks the page moves only once the
panel is at its end. A frame's chain hands what it
cannot take straight to the page, not to the elements around the frame.

### What the pointer reaches

`PageFunctions.deepElement` finds the element under a point for hover, click,
Snap to Links and drag. It looks into open shadow roots (a shadow root's
`elementFromPoint` takes the same viewport coordinates as its document, so
nothing is subtracted) and into same-origin frames: there it subtracts the
frame's box, border and padding and divides by the frame's scale. With the
CSS page zoom (the fallback, see [Page zoom](#page-zoom)) the parent's boxes
are zoomed while the frame's document keeps its own pixels; on the TV at 200%
a frame's box was 1864 wide for an `innerWidth` of 900 plus 32 of border and
padding. Under reflow zoom both are CSS pixels and the scale is 1.
A frame from another origin stops the walk at the frame. After Nebula's
`resolvedElementScriptForPoint`. A click goes on into a frame from another
origin (next section); the hover test, Snap to Links and drag still stop
at it. [Hover](#hover) itself is WebKit's and reaches into such frames.

Closed shadow roots: on tvOS 27 the pointer scripts (the hover test, Snap
to Links, the click and the fill, select and Send Enter scripts that act on
what it found, and Drag mode) run in a content world made with
`WKContentWorldConfiguration.allowAccessingClosedShadowRoots`
(`WebKitRuntime.pointerWorld`, made once with `+[WKContentWorld
worldWithConfiguration:]`). There `shadowRoot` answers for a closed root
too, so the walk goes on inside it. The world shares only the page's DOM,
like the client world. It also exposes the user agent's own roots inside
`<input>`, `<textarea>`, `<video>` and the like, which are no target: a
click on a field there opened no keyboard. So `deepElement` enters only a
host a page may give a root (a custom element, or an element
`attachShadow` accepts). Both classes are iOS and tvOS 27 API and the
floor is tvOS 26, so they are an optional bridge part; without them the
hover test and Snap to Links run in the page world and the rest in the
client world, as before, and a closed root stops the walk at its host.
Reader's own closed root is the exception: the client world keeps it on
`window.__wbReader`, and `deepElement` and `linkTargets` enter it from
there ([Reader](#reader)).

In the simulator (tvOS 27.2, 2026-11-07), on `/shadow`: the pointer turned
blue over the button inside the closed root, Snap to Links moved onto it,
and a click reached it (`shadow=closed-click`); the field inside the closed
root opened the keyboard prompt and the fill reached it
(`shadow=closed-input`; the typed text was lost to the simulator keyboard,
so the value was empty).

### Clicks

- The click script sends what a mouse sends, at the pointer
  (`PageFunctions.mouseClick`, after Eugene's AppleTVBrowser): pointerover,
  mouseover, pointermove, mousemove, pointerdown, mousedown, focus,
  pointerup, mouseup, then a `click` MouseEvent with `clientX` and `clientY`.
  `buttons` is 1 on the down events, pointer events are mouse-type and
  primary, events compose out of shadow roots and come from the frame's own
  constructors. Before, `element.click()` gave a click without a position.
  The mousemove before the press matters: some sites set a link's address in
  a mousemove handler.
- A second click within 300 ms and 10 points of the first is a double click
  (`ClickCounter`): its mousedown, mouseup and click carry `detail` 2, and a
  `dblclick` follows. The first click is never delayed.
- From Select's press until the click script has run, touch moves are
  ignored and Snap to Links waits (`PointerFreeze`, after Nebula's
  `BrowserRemoteInputController`), so a thumb that slides while pressing
  cannot move the click off its target. A hold releases it, a press without
  a click 0.35 s after it ends, and anything else after 1.2 s.
- A click that lands on a frame from another origin goes into it. The
  page's script cannot enter such a frame, so the click script answers with
  the frame's path in the frame tree (each frame's index in its parent's
  `frames`, which every origin can read: `PageFunctions.framePath`) and the
  point relative to the frame's content box (`framePoint`, border and
  padding scaled with the page zoom). Every subframe reports its path to a
  client-world handler when it loads (`PageScripts.frameRegistry`), so the
  tab holds a `WKFrameInfo` per path, and runs the same click script in that
  frame (`PageScripts.frameClick`) through
  `evaluateJavaScript:inFrame:inContentWorld:`. The frame checks its own path
  first (a frame added beside it shifts the indexes; the tab then tries the
  other frames) and scales the point by its `innerWidth` over the box's
  width. Nested frames from yet another origin repeat this, up to four deep
  (`FrameClickTarget` in BrowserCore). Only the browser's own script runs
  there, and only at the pointer. A field in such a frame gets focus and the
  click but no text prompt, since the fill targets the main frame. Before,
  the click went to the `<iframe>` element and the frame saw nothing: on
  a film site the JW Player embedded from another origin never
  started ([research](research/2026-11-07-film-site-players.md)). In the
  simulator, `/frames?cross=1` and the nested `?cross=2` reported their
  buttons' clicks, and at a page zoom of 150% the click landed 3 points from
  the button's centre.
- Text fields, sign-in forms, `<select>`, Send Enter, the client world and
  the pop-up rule work as before; a field in a same-origin frame now opens
  the prompt and is filled.
- Date and time fields (`date`, `time`, `datetime-local`, `month`, `week`)
  and every editable element open the text prompt too (since 2026-12-08;
  before, they got the mouse events and nothing else:
  docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md). An element
  is editable when the clicked element or an ancestor `isContentEditable`,
  so `contenteditable` with no value and `plaintext-only` count, and the
  prompt fills the outermost editable ancestor. Selectors use
  `PageFunctions.editableSelector` (any value but `false`). `lint:editable`
  fails on a script that looks for `contenteditable=true`, or for a bare
  `[contenteditable]` that would take `false` too. tvOS has no date
  picker (UIDatePicker, UIPickerView and SwiftUI's DatePicker are
  unavailable in the tvOS 27.2 SDK). One built from SwiftUI's `Picker` (a list
  per part) or from steppers takes a press per day or per year, so the
  prompt asks for text: its
  placeholder is an example in the field's form (`2027-03-25`, `14:30`,
  `2027-03-25 14:30`, `2027-03`, `2027-W12`), with the day above 12 so the
  order is plain. It takes the digits in that order with any separators
  (`2027 3 5`) and writes the field's own form (`DateFieldText` in
  BrowserCore); a value the field would drop (`25.03.2027`, 31 April, week
  53 of 2027) keeps the prompt open with the example in a line under the
  field. The prompt takes the phone's typing and dictation, which a picker
  would not. The value goes in through the `value` setter with `input` and
  `change`, as for a text field (`PageFieldTests`, test page 10f).
- Since 2026-12-05 each click first runs the click script without
  dispatching, to learn the link it lands on before the page acts on it,
  then clicks ([Pop-ups and tab-unders](#pop-ups-and-tab-unders)).

### Tap to Click

Settings > Siri Remote > Tap to Click, off by default. What a tap does on
each screen is in [`remote-controls.md`](remote-controls.md#tap-to-click);
this is how it is wired (`TapToClickInput`, `TapToClick` in BrowserCore).

- **Two recognizers on the window.** One takes the clickpad's touches
  (indirect touches) and no presses; the other takes every remote press
  and no touches. Neither ever recognizes, prevents another recognizer or
  can be prevented, so no view loses a touch or a press (the pattern of
  `PressLog`'s observer). Both feed one `TapToClick`, so the timing rule
  (0.18 s, 8 touch points, no press, the quiet times) is the same on every
  screen. Before, the browser's own `touchesBegan` fed the rule, and only
  the page got taps.
- **What the screen is** when the touch lifts (`TapToClick.Screen`): AVKit's
  player on top, the pattern pad (`PinPadModel.active` asks for a
  pattern), the keyboard (the search screen, a page field's prompt, or a
  presented controller whose type names a keyboard), the page (nothing over
  it, the toolbar down: `BrowserViewController.tapScreen`), else a
  focus-engine screen. The page's case carries the pointer mode, a drag and
  whether the page's own media plays (`isPlayingMedia`: its reports,
  without the 5 s grace, so a pause takes taps again at once).
- **The page** runs `handleSelectTap`, as a Select press does.
- **Every other screen** activates the focused control as the phone
  remote's Select does (`PhoneScreen.select`, `AgentInspector.activate`):
  the accessibility element under focus gets `accessibilityActivate`, a
  `UIControl` its primary action, and a system alert's button chooses its
  action (`SystemAlertPress`). `UIFocusSystem`'s focused item is matched to
  the element by identity, else by its frame. SwiftUI's buttons, toggles,
  navigation links and list rows answer `accessibilityActivate`; a made-up
  press reaches nothing, since SwiftUI's focus items are not responders
  (simulator, 2026-11-07). A collection or table view's cell is reached
  the same way, through its accessibility element, not the view's
  delegate.
- **The accessibility runtime.** SwiftUI makes those elements only while it
  runs, and only in hosting views made after it started
  (`AgentInspector.startAccessibility`). The scene starts it before the
  first view when any profile has Tap to Click on; Settings starts it when
  the switch turns on, and so does the first tap. A hosting view made
  before that, such as the toolbar when the switch was turned on in this
  launch, may not answer until the next launch. Not measured: XCUITest
  runs the accessibility runtime itself.
- **Which profile's setting.** The open profile's. At the profile picker
  at launch, before a profile opens, the PIN pad's profile, else the
  default profile.
- **Tests.** The simulator sends no clickpad touches, so agent access's
  `key tap` (`mise run wb -- key tap`) runs one tap of 0.08 s through the
  same rule and dispatch. `TapToClickUITests` and the two Tap to Click
  tests in `ProfileTests` use it.

### Smart focus

What a new profile gets since stage 6c (owner, 2026-11-13; DESIGN.md,
"Smart focus and the pointer"). It was built on 2026-11-09 as link mode
(candidate C1) and made the default; in the code it is `isSmartFocus` and
`LinkNavigation`. The pointer is hidden; the arrows, and
swipes on the touch surface, move a highlight from one link, button, field
or player to the next in that direction, as tvOS moves focus. Where nothing
lies that way the page scrolls. Select clicks what the highlight holds. No
mode is named on screen: the status capsule shows no mode word and no
toast says it. While VoiceOver runs, every page is in smart focus.

- **Which mode a page is in** (`PageMode.resolve`, BrowserCore): what a
  held Select switched this page to, else the site's Pointer Mode (the page
  menu), else the profile's, Settings > Siri Remote > Pointer Mode
  (`settings.pointerMode`; Touch Surface, `settings.touchSurface`, before
  2026-11-16). Its default is Smart Focus; putting the pointer back as
  the default is the one line in `BrowserSettings.register`.
- **Held Select over a link opens the link menu** (`LinkActions`, C5,
  [`remote-controls.md`](remote-controls.md#link-actions)): the browser asks
  the page, in the pointer world or a frame's client world, for the link
  around the highlighted element or the one under the pointer, and opens
  the menu for an http or https link. Its last row is the switch below;
  anywhere else the hold makes the switch itself. The menu opens on the
  release; with the pointer, a move past `LinkActions.grabDistance` before
  it grabs what is under the hold's starting point instead
  (`grabIfHeldLinkMoved`, `beginGrab(at:)`), so a carousel of links still
  drags.
- **Held Select switches this page** (`HeldSelect`): smart focus to the
  pointer, which starts where the highlight was, with a toast naming it
  ("Pointer", or "Click Only" when the site or the profile chose that);
  from the pointer, a grab of what can be dragged under it, else back to
  smart focus, with no toast. The switch lives in the tab
  (`BrowserTab.pagePointer`), so each tab keeps its own, and every new
  document forgets it: a link, Back, a reload. A same-document navigation
  (`pushState`, a fragment) keeps it. Nothing is written to Settings or the
  site. Back keeps its meaning in both. In Drag mode a hold drops. Before stage 6c the hold walked
  pointer, links, Click Only and Scroll mode and wrote the choice into
  Touch Surface, or into the page while its site had a Pointer Mode until
  the tab opened another site.
- **Scroll mode folds into smart focus.** A move with nothing that way
  jumps the page as the pointer's arrows do. Scroll mode itself, reached
  last only from Settings > Switch Modes With > Double Click, was removed
  on 2026-11-15 (ROADMAP 6i).
- **Where the highlight starts.** When a page has finished loading, or
  another tab comes up, the highlight goes to the element on screen nearest
  the screen's top leading corner, where reading starts, and the page does
  not scroll for it. (The middle band's corner was tried first: on Hacker
  News it started on the third story's vote arrow.) Entering smart
  focus from the pointer starts at the element nearest the pointer.
- **The focus click.** tvOS plays its focus sound only for a focus update
  of its own focus engine: an app chooses the sound for such an update
  (`soundIdentifierForFocusUpdate(in:)`, `UIFocusSoundIdentifier.default`
  or `.none`) or registers a file for one (`UIFocusSystem.register(_:
  forSoundIdentifier:)`), and has no call that plays the sound by itself
  (tvOS 27.2 SDK headers, `UIFocus.h` and `UIFocusSystem+UIKitAdditions.h`;
  `UIDevice.playInputClick` plays only with an input view on screen). The
  highlight is drawn by the browser over one focused view, the surface, so
  no focus update happens and the highlight moves in silence. Moving real
  focus between hidden views to get the sound was weighed and left out:
  the surface's single focus is what `FocusGuard`, the press recognizers
  and every focus UI test rely on.

- **What the ring reaches** (`PageFunctions.linkTargets`, run in the
  pointer world on every move, so a page that changed is read afresh):
  links, buttons, fields, `<select>`, `<summary>`, `<video>`, `<audio
  controls>`, editable elements and the clickable ARIA roles; elements with
  `onclick` or a `tabindex` of 0 or more; and the outermost element with a
  pointer cursor (a card made clickable by script). Open shadow roots,
  closed ones in the pointer world, and same-origin frames are walked. Left
  out: disabled and `inert` elements, ones not drawn (`visibility: hidden`,
  an opacity under 0.05 on them or an ancestor, no box of 2 by 2 pixels),
  ones an `overflow: hidden` ancestor clips away entirely (a closed menu, a
  carousel's other slides), a `<label>` whose control is drawn, elements
  with `pointer-events: none` (a click goes through them; a `<video>` is
  kept, since its controls layer takes the click), and elements on screen
  that something else covers. Covered by a fixed or sticky bar under 40% of
  the screen's height (a header, a cookie bar) does not count: a scroll
  brings the element out. A `<video>` under a layer that lies within its
  own box (its controls) does not count either. Elements in a box that
  scrolls on its own but scrolled out of it are kept, as are elements off
  screen. Only two screens above and three below are listed.
- **The scan's cost.** At most 6,000 elements are looked at, in document
  order, so a long page costs about the same as a short one. A `display:
  none` subtree counts as one, however large: it draws nothing and is
  skipped whole (`display: contents` has no box either but draws its
  children, so the style decides). Before the owner's trial (2026-11-14)
  the walk was `querySelectorAll('*')`, and on a page with a hidden menu of
  about 4,900 items the budget ran out before the first content tile.
- **Large elements.** An `onclick`, `tabindex` or pointer-cursor element
  larger than 60% of the screen is a page wrapper when it holds other
  targets (or a frame), and stays out; one that holds none is a play
  surface and is a target: a click-to-play poster over a player, or a
  player frame from another origin whose whole frame is the play layer,
  where the frame's own scan measures it against the frame's viewport.
  Before the trial every such element was left out, so Down jumped past a
  full-width player.
- **Players.** A `<video>`, a box that clicks and holds a `<video>`, and a
  play surface are players (kind `m`). Up or Down from an element inside a
  player's box goes to the player before anything past the player's middle
  (`LinkNavigation.playerStep`): on a video page Down from the links over
  the top of the picture went straight to the progress bar under it (second
  trial, 2026-11-15). Only Up and Down, so Left and Right still walk a row
  of links over a picture; a card is no player, so Down from a link in a
  card still goes to the card's next link or the next card. A player with
  no name of its own reads as its frame's title, else its video's label or
  title (`PageFunctions.playerName`), else "Video".
- **Under a modal** only the modal's targets are listed, on screen and off:
  the page round it is under it, and the page below would scroll under it
  (Down used to go to cards below the screen, and Select then clicked the
  modal's link there). The modal is an open modal `<dialog>`, else the
  nearest `position: fixed` element round the element at the screen's
  middle that covers 85% of the screen, or a third of it clear of every
  edge. It is found by that hit test, so a layer that lets clicks through
  round its panel (`pointer-events: none`) is found by the panel, and a
  fixed layer drawn under the page's content (a background) is not. A
  fixed layer that holds no target is no modal; a sheet fixed to the
  bottom edge, such as a large cookie bar, is not one either
  (`PageFunctions.linkModal`). A modal that comes up after the ring has
  landed (a popup a moment after the page loads) takes the ring: when the
  page reports a change, or at Select, the ring's element is checked
  against it (`linkOutsideModal`), and if the modal covers it the ring
  moves onto the modal's `autofocus` element or the page's focus, else its
  first target (`LinkNavigation.modalStart`), and Select clicks nothing
  that time. Before, the ring stayed on the covered logo until an arrow.
- **Frames from other origins.** The main frame lists each one near the
  screen with its path and content box; the tab asks up to six of them for
  their own list in their client world (`frameLinkTargets`, through the
  frame registry the click uses) and maps their boxes into the page
  (`LinkTargets.map`), nested ones too.
- **The next element** (`LinkNavigation.step`, in BrowserCore with
  tests): only elements whose near edge is past the ring's far edge (less
  30% of the smaller height or width) and whose middle is past its middle
  count, so a neighbour on the same line is not "below". The score is the
  CSS Spatial Navigation draft's distance with Chromium's weights: a
  sideways offset costs 30 times its size moving left or right, twice
  moving up or down. Left and Right leave out elements more than a quarter
  of the screen's height above or below (`LinkNavigation.sideReach`): on a
  comments page Right at the end of a line went to the login link at the
  top and scrolled the page up to it (stage 6c trial). With nothing else
  that way, a target nested with the ring's element (inside its box, or
  holding it) is next when its middle lies that way from the element's
  middle (`LinkNavigation.nestedStep`): a modal's close button in the
  corner of the panel's one big link was out of reach of every arrow. A
  target outside still comes first, so on a grid of cards with links
  inside them Down goes to the next card. Nothing that way, or the best more than half a screen
  past the edge: the page jumps as the pointer's arrows do (`jumpScroll`),
  so text between distant links is shown on the way. With no ring yet, or
  the ring's element off screen, the move starts from the hidden pointer,
  which stays where the ring was last.
- **A field the page focused** (a sign-in page's `autofocus`) loses its
  focus when the highlight moves to another element
  (`PageFunctions.leaveField`, in the move's reveal): WebKit draws its own
  ring on a focused field, and two rings showed at once. Buttons and links
  keep their focus, since WebKit draws no ring on them; a field the
  highlight lands on keeps its focus for its keyboard prompt.
- **Keeping it in view.** The page's own scrolling boxes around the element
  scroll first, just enough to show it 24 pixels inside
  (`PageFunctions.revealInside`, instant); then the browser scrolls the
  page so the ring sits in the middle band of the screen, a fifth of the
  height off the top and the bottom (`LinkNavigation.safeArea`), out from
  under sticky headers. A list then scrolls under a ring that stays put.
- **The highlight** (`LinkRingView`): a 6-point frame drawn right against
  the element, accent-coloured with a 2-point white line on its inner edge,
  a dark line on its outer edge and a shadow. The white line keeps it apart
  from a button in the accent colour, WebKit's default button on tvOS:
  accent on accent read as a fatter button (stage 6c review). It takes the
  element's shape: its corner is the element's own radius plus the ring's
  6 points, concentric (`PageFunctions.linkCorner` reads
  `border-top-left-radius` as a share of the element's shorter side,
  `LinkNavigation.ringCorner` scales it to the screen), so a square link
  gets a 6-point corner and a pill button a pill. A button left to WebKit's
  own look has no radius in its style but is drawn as a capsule, so it
  counts as one.
  It slides from one element to the next and takes the new shape on the way
  (0.18 s); under Reduce Motion the old one fades out where it was while the
  new one fades in. It is drawn by the browser over the page, so no page
  style hides it and it reaches frames from other origins. Its
  accessibility label is the element's name (`PageFunctions.linkName`; a
  `<select>`'s is its chosen option, not every option's text);
  under VoiceOver each move also posts it as an announcement. It follows
  its element when the page reports a change (`PageScripts.pageChanges`),
  goes when the element does, and hides when the element is
  scrolled off screen. A new address takes it away with the page, but
  only a new path or query counts: a new fragment is the same page
  (`samePage`, after `PopupGuard.sameAddress`). A page that writes its
  reading place into the fragment every few seconds lost the ring each
  time until 2026-12-17.
- **Select** acts only on a ring the viewer can see. With no ring on
  screen, or when the ring's element has scrolled off screen since, it only
  shows the ring on the element nearest the hidden pointer. An arrow with
  nothing that way scrolls the page and can take the ring's element off
  screen; the next Select used to click where that element had been, on
  whatever the scroll had brought there, with no ring drawn (owner's trial,
  2026-11-14). Keeping the ring on its element while it stays on screen
  was already the rule (`refreshLinkRing`); the gap was Select ignoring
  that the ring had gone. Otherwise Select checks where the element is now
  and clicks the middle of its first line box (its own middle also when
  part of it is off the screen, `LinkNavigation.aim`; a video's play button
  is there) through the pointer's click (`performClick`), so a text field
  opens the keyboard prompt, a `<select>` its sheet, and a frame from
  another origin gets the click by its path. The hidden pointer sits on the
  element, so a held Play/Pause plays a ringed video and a held Select
  grabs a ringed slider (Drag mode shows the pointer until the drop).
- **After Select** (`followSelect`), for about two seconds, unless the
  ring moves or the page goes: when the clicked element went away and
  something took its place (`LinkNavigation.replacement`: a box sharing at
  least half of their joint area, such as the player frame a play poster
  became), the ring moves onto it, so a film starts with two Selects, not
  three; when the element now holds targets it did not hold when the ring
  came (`LinkNavigation.added`: a player that showed its controls), the
  ring moves onto the new one nearest the hidden pointer, which sat on the
  element's middle, its play button. When the element went away and
  neither applies, the ring moves onto the target the page focused
  (`LinkNavigation.focusTaken`, the scan's `fo`): YouTube's mobile site
  turns a click on its search box into a search bar at the top of the
  page and focuses its field, far from the box (new-user walkthrough,
  2026-12-17, finding 2). That click also adds `#searching` to the
  address; a new fragment does not end the look. With nothing focused,
  it moves onto the smallest
  target that now lies under that middle (`LinkNavigation.successor`): a
  search button the site turned into its search bar. Before 2026-12-17 the
  ring was simply gone, and the next Select only brought it back
  (first-time walkthrough, finding 6). A target beside the spot does not
  count. A ring moved in any
  of these ways takes Select only once it has shown for 0.5 s
  (`LinkNavigation.movedRingSettle`): a Select that comes sooner, perhaps
  pressed before the move could be seen, leaves it where it is.
  Whether a site's player then starts on the browser's click is the
  site's: a player that ignores untrusted clicks needs Trusted Clicks.
- **Hover on Select** (owner's rule A,
  [bug](bugs/2026-11-14-hover-menu-traps-down.md)). With [Hover](#hover)
  on, Select on an element WebKit's mouse is not over first scans the page
  (`scanLinks(hoverBase: true)`: each frame keeps its targets on `window`
  as what was there, and the ring's element as the trigger), moves the
  mouse there, waits 0.2 s (`LinkHover.settle`) and scans again; every
  target not there before comes back marked (`PageFunctions.linkHoverMarks`).
  If one of them is on screen in the trigger's frame (`LinkHover.opened`),
  a menu opened: Select stops there and clicks nothing. The mouse then
  follows the ring while it stays on the trigger or among the targets that
  appeared (`followLinkHover`), so the arrows walk the open menu and a
  nested one; a move anywhere else sends the mouse off the page and the
  menu closes. A second Select on the trigger, or Select on an item of the
  open menu, clicks at once, since the mouse is already there. When
  nothing appeared, Select clicks right after the probe and the mouse
  stays on the element until the ring moves. WebKit on iOS does the same
  for a tap on an element whose hover changes the page. The cost is the
  wait: Select on a plain link clicks about 0.23 s later than before
  (median of 8 Selects in `SmartFocusTests`, 229 to 246 ms, tvOS 27.2
  simulator, the test server's small pages: the wait 210 ms, the hover
  call 10 to 28 ms, each scan 1 to 9 ms; a large page's scans take
  longer). Not yet measured on the TV. A hover that brings out a target for another
  reason (a card whose preview player appears) takes two Selects; one that
  changes only what is not a target (a caption) takes one. A menu that
  waits longer than 0.2 s for the mouse to rest opens too late, and Select
  clicks its trigger.
- **Holding an arrow** moves the ring again every 0.16 s after 0.45 s,
  one move at a time; a swipe of 260 touch points along one axis (about a
  fifth of the surface) is one move (`LinkSwipe`).
- **Text in Pictures** (Settings > Siri Remote, `settings.pictureText`, off
  by default; 2026-11-16, [research](research/2026-11-16-vision-smart-focus.md)).
  `linkTargets` also reports the drawn surfaces on screen (`pics`:
  `<canvas>`, `<img>`, `<svg>`, `<video>`, `<embed>`, `<object>`, at least
  40 × 16 pixels). With the switch on, a move that finds nothing the page
  lists that way, or whose next target lies past a drawn surface, reads
  the screen when such a surface lies that way and no single target covers
  80% of it (`VisionText.worthReading`); so does Select with no highlight.
  The highlight a page gets as it opens never reads. A reading
  (`PageTextRecognizer`) snapshots the web view at one pixel per point and
  runs Vision's accurate `RecognizeTextRequest` off the main actor, about
  a second in the simulator. The lines kept (`VisionText.targets`: at most
  32 characters, at least 10 points tall, inside a surface, not inside a
  listed target) join the page's targets for `LinkNavigation.step`. The
  reading (`VisionText.Reading`) lives in memory for that tab, page, scroll
  position and zoom, 10 s at most; a click on a label ends it for moves.
  The ring on a label is drawn around its box; Select clicks its middle
  with the pointer's click, and does nothing while a reading runs. Nothing
  is logged, kept on disk or sent, private tabs included.

Arrow Buttons does not apply in smart focus, and Snap to Links and the hover
test are off. The ring moving does not hover its element: until
2026-11-15 WebKit's mouse followed it, so a navigation link's `:hover`
menu opened under the passing ring and Down walked every item before it
reached the page (eight presses on one of the owner's sites). Hover now
happens on Select, above. A menu whose trigger is no link, button or
field is not reachable this way. The
phone's touchpad shows the pointer for the page, as a held Select does
(not under VoiceOver): moving the hidden pointer, its clicks landed on the
highlighted element, since the pointer went back to the highlight
whenever the page changed. The per-site choice C1 suggested is the page
menu's Pointer Mode.

### Drag mode

Click & hold on something that is dragged grabs it: a range input,
`[role=slider]`, `[draggable=true]`, a canvas, a Leaflet, Google Maps,
Mapbox or OpenLayers map, an SVG, or an element whose cursor is `grab`,
`grabbing` or `move` (`PageFunctions.grabKind`; a page's listeners cannot be
read). The grab sends pointerdown and mousedown at the pointer and enters
Drag mode: the pointer shows four arrows and a toast says "Dragging — click
to drop". Moves, by touch, arrows or edge scrolling, send pointermove and
mousemove with `buttons` 1, one at a time with the newest position next, to
the element under the pointer when it is in the grabbed element's document.
A click or Menu drops it with pointerup and mouseup. A range input also gets
its value from the pointer, with `input` and, on the drop, `change`: untrusted
mouse events do not move a native slider. A navigation, a tab switch, the
menu, Play Video and the app leaving the screen drop the grab; so does a page
that no longer holds it. With the pointer, holding anywhere else returns
the page to smart focus; in smart focus a hold shows the pointer
([Smart focus](#smart-focus)).

Settings > Siri Remote > Switch Modes With > Double Click, where a double
click cycled Cursor, Scroll and Drag, was removed on 2026-11-15 (ROADMAP 6i,
[`design/2026-11-15-old-input-modes.md`](design/2026-11-15-old-input-modes.md));
a double click is always the page's now.

Every event the browser's scripts send is untrusted (`isTrusted` false). A
site that checks this ignores the clicks and drags, and HTML drag and drop
(`dragstart`, `drop`) never starts from synthetic mouse events. The clicks
still count as the user's activation: WebKit runs `evaluateJavaScript` with
a user gesture, so after a script click `navigator.userActivation.isActive`
is true, WebKit's own `window.open` goes through and `requestFullscreen`
resolves, in the page and in frames from another origin (measured in the
tvOS 27.2 simulator,
[research](research/2026-11-09-trusted-click.md)). Trusted Clicks, below,
makes the click itself trusted; drags stay synthetic. Hover, below, is
WebKit's own mouse move, so its events are trusted.

### Trusted clicks

Settings > Siri Remote > Trusted Clicks (per profile, on by default) has
WebKit click at the pointer as the user would. The click script runs
without dispatching (`PageScripts.click(…, dispatch: false)`); when it
found a button, a link, a checkbox or a frame from another origin
(`TrustedClick` in BrowserCore), `BrowserWebView.clickAsUser(at:)` passes
the pointer, in the web view's coordinates, to
`-[WKWebView _performInteraction:completionHandler:]` with a click
`_WKTextExtractionInteraction` (private API). WebKit hit-tests the point,
enters frames from other origins itself and sends `pointerdown`,
`mousedown`, `mouseup` and `click` with `isTrusted` true.

- Fields, sign-in forms and `<select>` keep the browser's prompt, as before.
  The option chosen there still reaches the page as the script's untrusted
  `change`: WebKit's select-menu-item interaction can name the `<select>`
  (a text extraction gives its node identifier), but tvOS 27.2's WebKit
  only sets the value by `value` attribute and sends no `input` or `change`
  event. WebKit made it choose by label and send trusted events on
  2026-12-03 (`328554@main`); a tvOS whose WebKit has that can take it
  ([bug](bugs/2026-12-17-popup-blocker-notice-ignores-remote.md)).
- The second click of a double click is the script's: WebKit's click has
  `detail` 1 and sends no `dblclick`.
- A WebKit without the three classes (`WebKitWebViewInteraction`,
  `WebKitTextExtractionInteraction`, `WebKitTextExtractionInteractionResult`,
  optional bridge parts) hides the setting; an interaction that reports an
  error is logged (`Trusted click failed`) and the script clicks instead.
- In the simulator, 20 of 20 clicks on `/trusted-click` were trusted, half
  of them in a frame from another origin, on a scrolled page and at 150%
  page zoom too. The touch routes other browsers tried crash the app on
  tvOS 27.2 ([research](research/2026-11-09-trusted-click.md)). On the
  Apple TV (tvOS 27.2.1) it closed AdGuard Popup Blocker's notice, which
  ignores the script's click.
- After such a click, WebKit (tvOS 27.2) leaves a page's `position: fixed`
  elements where they were when the browser scrolls it in one step, until
  `PageFunctions.settleFixed` runs: once the page rests, and before a click
  ([bug](bugs/2027-01-01-fixed-elements-missed-after-a-click.md)).
- Off by default until 2026-12-17, when the owner turned it on for every
  profile after that first run on the TV. Only the registered default
  changed: a profile that turned it off keeps it off.

### Hover

Settings > Siri Remote > Hover (per profile, on by default; shown only on a
WebKit that has it). The pointer is a picture the browser draws, so before
this the page never learned where it was: CSS `:hover` menus, `mouseenter`
menus, tooltips and players that show their controls on `mousemove` stayed
shut. Now WebKit moves its own mouse to the pointer:
`BrowserWebView.hoverAsUser(_:)` hands
`-[WKWebView _performInteraction:completionHandler:]` (private API, the
route Trusted Clicks use) a `_WKTextExtractionInteraction` whose action is
hover (7, `PointerHover` in BrowserCore) and whose location is the pointer
in the web view's coordinates. WebKit runs `EventHandler::handleMouseMoveEvent`
there with no button down, as for a real mouse.

- The page gets `pointerover`, `pointerenter`, `mouseover`, `mouseenter`,
  `pointermove`, `mousemove` and the matching out and leave events, all with
  `isTrusted` true, and `:hover` follows, in frames from another origin too.
  After a scroll under a resting pointer WebKit sends its own move, as on a
  desktop.
- **Pacing** (`HoverPacer`): one call at a time, at most 20 a second, of the
  newest position, from the display-link tick; none while the pointer rests,
  so a player's controls hide when it stops on them. Never one per touch and
  never synchronous: another tvOS browser that checked hover synchronously on
  every touch crashed on tvOS 27. A call took 17 ms (median; 22 ms at the
  95th percentile) in the simulator.
- **Leaving.** When the pointer goes (the start page, the
  setting turned off, the ring hidden or moved in smart focus) the mouse moves to a
  point outside the web view (`PointerHover.outside`), where nothing is hit:
  everything loses `:hover` and gets its out and leave events. A new page or
  another tab under a resting pointer is told where it is. Drag mode sends
  nothing: the drag's own moves carry the button, and a leave would tell the
  grabbed element the mouse went away.
- **Clicks.** Before a click the mouse moves to the click point if the last
  report was elsewhere (`hoverBeforeClick`), as a real mouse has moved before
  it presses. The click script's own over and move events still follow
  (untrusted); Trusted Clicks' WebKit click moves the mouse itself.
- **Smart focus**: the highlight hovers nothing as it moves; Select hovers
  its element first and stops there if a menu opened
  ([Smart focus](#smart-focus), Hover on Select).
- tvOS 26 has no hover action (WebKit's header says 27.0), so
  `WebKitRuntime.hoverInteraction` is nil there, the setting is hidden and
  pages get no hover, as before. A failing call is logged once per launch
  (`Hover failed`).
- WebKit writes a `TextExtraction` line to the system log for each
  interaction, so up to 20 a second while the pointer moves.

Why on by default, with a switch: it is what a mouse does, and in the
simulator 358 of 358 moves in a stress run completed with no error or crash.
The switch is there because the route is private and new in tvOS 27, and has
not been tried on an Apple TV; and because a page that opens a large menu
under a resting pointer now does so, as it would for a mouse. Measured in the
tvOS 27.2 simulator ([research](research/2026-11-09-pointer-hover.md));
`/hover` on the test server and `mise run wb -- hover-check` check it.

### The start page, launch and the error screen

Stage 3 of the redesign ([`DESIGN.md`](../DESIGN.md), The start page).

**The start page** is what a tab with no page shows: shelves on the grid,
over a solid backdrop (`surface-private` in a private tab). The wordmark,
greeting, clock, Browse row and the glow behind them are gone, and so is the
purple of a private tab's page. Which shelves show, and how many items each
holds, is `StartPageShelf` in BrowserCore (tested there):

1. **Continue Watching**, first when it holds anything: page cards, 410 × 231
   (16:9) with the title under them, in one row that scrolls. A card shows the
   page's picture while an open normal tab still holds one (the Top Shelf
   uses the same picture), else the site's tile; a white progress bar runs
   along its foot, and the second line says the site and the minutes left.
   Hold Select on a card for Remove. Play/Pause on a card no longer removes
   it: it opens the menu, as everywhere else on a page.
2. **Favorites**: site tiles, six to a row, two rows at most. Hold Select on a
   tile for Move and Remove from Start Page ([Move](#move-on-a-grid-of-tiles)).
3. **From Your Phone**: text cells, three to a row, two rows at most, for the
   newest six pages a phone sent (`SentPages` in BrowserCore, tested there).
   `PhoneRemote` marks the tab (`BrowserTab.isSentFromPhone`) for a shared link
   and for an address from the Type tab; when the page has loaded and history
   keeps it, `LibraryStore.recordSent` does too. Any other load of the
   browser's, or a clicked link, ends the mark. So a private tab, Guest, a page
   Allowed Websites Only refused and a page that never loaded add nothing.
   While Allowed Websites Only is on, the shelf shows only pages it lets open.
   Remove from Start Page waits until the held menu has given focus back,
   moves it to the next cell and then takes the page away: removed at once, the
   second of two cells kept the focus and nothing on screen had it
   (`StartPageView.removeSentOnceFocused`).
4. **Frequently Visited**: site tiles, one row that scrolls.
5. **Recently Closed**: text cells, three to a row, two rows at most, for the
   tabs closed since launch (`TabManager.recentlyClosed`). Choosing one
   opens it in this tab and takes it off the list.

**Suggested Sites** sits between From Your Phone and Frequently Visited: the app's
list (`SuggestedSites` in BrowserCore, tested there), less every site that
is a favourite (the same host without `www.`, any Wikipedia language),
until `settings.showSuggestedSites` is off. A new profile's library gets
the list's first eight as favourites, once, into an empty library and
never in Guest (`SuggestedSites.seedsStarters`, `LibraryStore`); they
replaced the ten Webby seeded. A profile seeded on one Apple TV and then
merged with iCloud's copy of the same starters keeps one of each, as a
restore's Merge skips an address the profile has
(`SuggestedSitesTests.mergeKeepsOneOfEach`). Held Select on a tile adds it
to Favorites (`LibraryStore.addFavorite`) or turns the setting off; both are
the tile's accessibility actions too, for VoiceOver and the phone.

At the accessibility text sizes a row drops a column and each cell takes the
room (`GridCell` in BrowserCore, tested there): site tiles six to four, page
cards four to three, text cells three to two, here, in Bookmarks, on the search
screen and in All Tabs. The favourites' limits keep counting the default
columns.

The profile can change the order (`BrowserSettings.shelfOrder`, Move in Settings >
Search). `settings.shelfOrder` holds the shelves' names with commas between
them, and nothing while the order is the one above. A shelf the text does not
name, one that came with a later version, stands right after the shelf it
follows above, wherever that one was moved; a name the build does not know is
passed over (`StartPageShelf.order(stored:)`). A `Form` gives the arrows and
Back to itself and not to its rows, so `SettingsView.settingsForm` carries the
row.

A shelf with nothing in it is not drawn, and neither is one turned off in
Settings > Search (`BrowserSettings.hiddenShelves`; Suggested Sites has its
own setting above). The switches change the start page only: the search
screen still lists favourites and recent pages before you type, and Top Shelf
keeps its own setting. A private tab shows Favorites and Suggested Sites only,
under "Private Browsing" and two lines that say what the tab does not keep. An
item cut off at the trailing edge of a scrolling row says "this shelf
scrolls": the rows run to the screen's edge from the safe area's 80 points.
The toolbar stands over the start page, expanded, and the shelves start
under it ([The toolbar](#the-toolbar)); its address took the place of the
search field the page had until stage 6a.

**Home shows this page over the tab's page** when no home page is set (Siri's
Start Page, the phone's Home): the page stays in the engine, so Back shows it
again where it was (`BrowserTab.showStartPage`, `resumeFromStartPage`). Since
2026-12-08 it waits there quietly. Its media is suspended for the start page
(`MediaSuspension.startPage`), lifted by Back or the next document's commit,
and a main-frame load the page starts by itself (a meta refresh, a script
redirect, a player's next item) is refused; only the browser's own loads go
ahead (`ShownAddress`). Before, Webby's start page left the page playing under
it, and the page's own navigation took the start page away
(docs/bugs/2026-12-07-start-page-over-live-page.md;
`ClosedPagesTests/testStartPageFromHomeHoldsThePageUnderIt`).

**A new tab shows this page, not the search screen,** with focus on the first
item of the first shelf (design stage 4): the item carries the identifier
`start.first`, which the focus UI tests and `wb` name; with no shelf, focus is on
the toolbar's address, `toolbar.address`. Until stage 6a the page had its own
search field at the top, which the focus engine picked by position, so the page
asked for the first item 350 ms after it showed. With the field gone the toolbar
lives in its own host, the browser prefers the start page's host and then the
toolbar's (`preferredFocusEnvironments`), and the page's `defaultFocus` names the
first item: no timer. A private tab's new start page works the same.

**A site tile** (`SiteTile`, `FaviconView`) is the same on the start page and
in Bookmarks: the icon at 132 points with the title and the host under it;
the system lifts the icon alone on focus (`hoverEffect(.highlight)` on the
icon, so a letter lifts as an image does). Without an icon, a site shows the
first letter of its host on one of the eight monogram colours, in black or
white by contrast; an address that is not a name (an IP address,
`localhost`) shows a globe on the neutral grey (`SiteMonogram`, tested in
BrowserCore). Before, the letter was always white (1.6:1 on the yellow), a
digit stood for an address, and the tile was a gradient. A small favicon is no
longer enlarged onto the white plate (stage 4): the tile draws it at its own
size at most in the middle of a white plate that is the whole tile (a fitted plate left
a frame of the host's unrelated monogram colour), and one under 64 pixels gives way to the
monogram, as the Top Shelf does with its own plate rule (`FaviconView.smallIconsGiveWay`,
`SiteMonogram.iconSide`). Lists keep drawing their small icons as before.

#### Move on a grid of tiles

Move on a favourite (the start page, and Bookmarks' Favorites) or on a
bookmark (Bookmarks' own section) rearranges the grid as the Apple TV Home
Screen does (DESIGN.md, Edit in place; owner, 2026-11-15). `TileCarry` holds
the carry for a screen, `TileMove` in BrowserCore says which cell a step
reaches and `TileJiggle` how a tile shakes, both tested there.

- **Arrows and swipes alike.** A swipe on the touch surface never reaches
  `onMoveCommand`: it goes to the focus engine, which would move focus to the
  next tile. So the screen's host, `TileCarryHost` (the start page's cover and
  every panel `presentPanel` shows), refuses each focus move that has a
  direction while a tile is carried and hands the direction to the carry. A
  press goes to the focus engine first as well; where the engine finds nothing
  that way (Down from the last column onto a shorter row) the press itself
  still arrives in `pressesBegan`, and the host takes it there. A refused move
  makes the engine try the next candidate at once and ask again: one Right
  carried the tile four cells until the host took one step per turn of the
  run loop (simulator, 2026-11-15). A move with no direction (Play/Pause
  raising the toolbar) goes ahead, and the tile drops where it is once focus
  has gone to something outside the screen. The held menu closing after Move
  reports focus going nowhere, from a menu cell that counts as inside, and
  that does not drop it.
- **Focus stays on the carried tile.** A step into another row made the grid
  build the tile again, and focus fell to the first tile; the carry asks for
  focus back after each step and again once the slide is over
  (`TileCarry.focusRequests`). The start page's first-item binding stays on
  the favourite that was first when the page showed: bound to whichever tile
  was first, it pulled focus onto the tile a step had just put there.
- **Each step moves the bookmarks; the drop writes them.**
  `LibraryStore.moveFavorite` (the favourites' places among the bookmarks,
  `FavoriteOrder`) or `moveBookmark` (the other bookmarks' places) puts the
  new order in memory, so the others slide to their places under the step's
  animation and the phone's Library sees it. Dropping the tile writes it to
  the keep suite (`LibraryStore.dropped`), and so does a second without a
  step or the app leaving the front; the profile's iCloud copy follows the
  write. A step does not write: each write compresses the whole list again
  ([`storage.md`](storage.md#the-keep-suites-shares)). Back therefore has
  nothing to undo: it drops the tile where it is.
- **The jiggle** is the carried tile's alone, as on tvOS (owner, 2026-11-15;
  the whole grid jiggled at first): a `TimelineView` in the tile, paused
  unless it is lifted and under Reduce Motion. Nothing is published for
  tvOS. The first numbers were iOS's, reverse-engineered by others and
  published (±0.0353 rad, a 1 pt shake, a 0.25 s cycle); on the TV they
  were too strong from the couch (owner, 2026-11-15), so the jiggle is half
  of each at half the speed: ±0.0176 rad (about 1°), a 0.5 pt shake, a
  0.5 s cycle.
- **A tile keeps its identity as it moves.** Its Move Left and Move Right
  (`OptionalAction`) come and go with its place, and were once applied
  under an `if` with the bare tile in the `else`: SwiftUI took the two
  branches for two views, so a tile whose Move Left changed (places 1 and
  2) or whose Move Right did (the last two) was removed and inserted
  instead of moved, and cross-faded where the others slid (owner, on the
  TV, 2026-11-15;
  [`2026-11-15-edge-swaps-no-slide.md`](bugs/2026-11-15-edge-swaps-no-slide.md)).
  The condition now sits inside `accessibilityActions`, and
  `mise run lint:conditional-modifier` refuses the old shape anywhere in
  the app.
- **Move to Front is gone** from both held menus: Move covers it.
- **The host is a subclass, and the names see through it.** The phone and
  agent access name a screen by its controller's type, and the phone's Back
  closed a SwiftUI panel through its own dismiss only for a type named
  `UIHostingController<…>`. Every panel's host reads `TileCarryHost<…>`, so
  All Tabs was named "TileCarryHost" and the e2e's All Tabs check failed
  (merge gate, 2026-11-15). `AgentSnapshot.shortTypeName` takes
  `TileCarryHost<` off as it takes `UIHostingController<` (tested), and the
  phone's Back knows the host by its `SwiftUIPanelHost` conformance.
- **VoiceOver and the phone.** Move Left and Move Right are the tile's
  accessibility actions, one place through reading order across rows
  (`TileMove.step`); the phone lists them as rows under the tile, as it lists
  the sidebar's Move Up and Move Down. Lifting announces how to go on, a step
  its place ("Place 3 of 10."), the drop the title and its place.
- **UI tests** cannot open a held menu, so `-WBTestMove favorites|bookmarks`
  lifts the first tile when the grid shows, and `-WBTestBookmarks <n>` adds
  bookmarks that are not favourites (`RearrangeTests`).

**Left from the shelves opens the sidebar** (owner, 2026-11-15). A 2 pt strip
along the screen's leading edge, under the toolbar, takes focus only while
focus is in the start page's shelves and the toolbar alone is up
(`StartPageLeftCatcher`). Left from a shelf's first item, pressed or swiped,
finds nothing else that way and reaches it, and the browser hands
`.leftAtEdge` to `ToolbarMachine`, which opens the sidebar beside the toolbar
on the start page too. While a tile is carried the host refuses that Left
and the carry takes it.

**Launch.** The app opens on the last tab; the start page shows only in a new
tab. That is On Launch's default, Last Session (`OnLaunch.default`, tested in
BrowserCore). Home Page, the other choice in Settings, opens one new tab as
before. Checked in the tvOS 27.2 simulator: with a page open, a relaunch came
back on that page, not the start page.

**The Top Shelf** draws a site as a tile on the site's colour (its manifest's
`theme_color` when the site gave one, else its monogram colour) with its icon
at its own size, never a small icon enlarged: `SiteMonogram.iconSide` gives a
site icon its pixels at most (a large manifest icon takes the room), and an
icon under 64 pixels gives way to the monogram. The room is the share of the
tile that a 132-point icon takes in a 260-point cell. A video is a 16:9 card:
the page's picture, else the same tile; tvOS draws the progress bar and the
title. The carousel's caption uses the text styles (Title 1, Headline,
Callout, with the size pinned so Larger Text does not redraw a picture that is
drawn once) and takes its ink from the tile's colour by contrast. For the same
reason a picture is drawn in one appearance, `Theme.topShelfAppearance` (Dark),
whatever the app's windows draw, now that they follow the system's appearance: the tokens' colours are dynamic and would otherwise take
the renderer's.

#### The error screen

A page that cannot load, or has stopped working, gets a native screen in place
of the blank page: a symbol, the reason in Title 3, the address in
`secondary`, and Reload and Edit Address (`LoadFailureView`). `PageFailure` in
BrowserCore decides the reason from the error (offline, server not found,
cannot connect, timed out, connection lost, secure connection failed, bad
address, stopped, other; tested there). The system's own text goes to the
diagnostics log, as before, and not to the screen. The tab keeps the failure
(`BrowserTab.failure`), clears it when a load starts, and the screen covers
the page the way the start page does (`BrowserViewController.setCover`): the
pointer, the page's presses and the phone's page commands rest while it
shows.

- Reload loads the address that failed; for a stopped page it reloads the page.
- Edit Address opens the search screen with that address in the field.
- Back goes back one page: with a page behind the failed address (a failed
  load leaves the page before it in the engine) it shows that page; with none,
  it goes back or closes the tab as it does on any first page.
- Not shown here: a certificate problem the app asks about (its own dialog,
  `CertificateProblem`), HTTPS-Only's refusal and the search offered for a
  name that does not resolve. They keep their toasts and dialogs.
- A page a block list or My Filters stopped gets its own version of this
  screen: "This Website Was Blocked", what blocked it, and Go Back, Allow
  This Website and Edit Address in place of Reload
  ([A blocked page](#a-blocked-page)).

**An error status with nothing to show** (2026-12-05). A main-frame answer
with a status of 400 or more whose page shows nothing gets this screen too:
"The Server Answered with an Error", the status and its name ("Error 503:
Service Unavailable"), a sentence, the address, and Reload and Edit Address.
Before, an empty 503 left the tab blank. `HTTPErrorPage` in BrowserCore
decides it (tested there); the idea is mrowser's
([`SOURCES.md`](SOURCES.md)).

- **What counts.** The main frame only, and only 400 or more: a frame's 404,
  a 204 and an empty 200 stay as they are. The status comes from WebKit's
  navigation response (`decidePolicyForNavigationResponse`), which the tab
  keeps until the load ends.
- **When the page shows nothing.** An answer that declares an empty body
  (`Content-Length: 0`) gets the screen at the load's end. Any other is
  looked at twice, 1 s after the load's end and 1 s later; the screen comes
  only when both looks found the page empty. A look runs
  `HTTPErrorPage.contentCheck` in WebKit's default client world, never the
  page's: the page shows something when its body has rendered text
  (`innerText`), an image, picture, SVG, video, audio with controls,
  canvas, frame, embed, object, form field or button with a box, or an
  element with a CSS background image, or when the document is not HTML.
  A look with no answer (a WebKit without the client world, a page with more
  than 3,000 elements, an error) leaves the page alone.
- **A site's own error page stays**, and so does a JSON or text body: it is
  rendered text. A body a script fills 300 ms after the load shows by the
  first look; a page that draws only into a canvas shows by its canvas,
  drawn or not.
- **The status name** is ours, in the app's language, for the fifteen
  statuses a person meets (400, 401, 403, 404, 405, 408, 410, 429, 451, 500
  to 504, 511); any other shows its number alone ("Error 418").
  `HTTPURLResponse.localizedString(forStatusCode:)` was not used: it gives
  lowercase English whatever the language ("service unavailable"; measured
  with Foundation on macOS 27.2, `AppleLanguages` German), and a class
  name for many statuses ("client error" for 429).
- Back, Reload and Edit Address work as for a failed load. The page behind
  the screen is the error answer itself (it committed), so Back goes to the
  page before it. A new load, the start page or a page that showed
  meanwhile ends the looks.
- The diagnostics log gets the status and the address
  (`DiagnosticsLog.page`, so "(private tab)" for a private one).
- `/http-error` on the test server serves each case
  ([`test-pages.md`](test-pages.md), row 12n), and `HTTPErrorPageTests`
  runs them in the simulator. The ways to tell an empty page that were
  compared, and why this one:
  [`2026-12-05-error-status-screen.md`](roadmap/done/2026-12-05-error-status-screen.md).

#### The search screen

The system's search screen (`UISearchController`, `AddressSearchController`),
opened from the address or the start page's field, in the order DESIGN.md gives
(design stage 4):

- **Before anything is typed:** Recent Searches, then Favorites as site
  tiles (the start page's cell), then Recent, the pages visited last. A
  private tab shows the Favorites only: its tiles fetch no icons.
- **Recent Searches** (owner, 2026-12-05; `RecentSearches`, tested): what a
  normal tab submitted on this screen that went to an engine as a search (a
  keyword search, or words the default engine searches for; never an
  address typed or a site picked), the newest five, one row each, a search
  made again moving to the top. Choosing one searches it again; Clear
  Recent Searches, the last row, empties the list at once, without a
  question, as Safari's Clear does. Five is what fits under the keyboard
  beside a row of Favorites, and nothing older is kept, since it would
  never show. Safari's own count was not found in Apple's documentation.
  A private tab and Guest neither keep nor show them. They are cleared with
  history and follow Remove History Items
  ([`storage.md`](storage.md#the-churn-suite)).
- **While typing** (`SearchSuggestions.rows`, tested): the row Return acts
  on (Quick Website Search for an engine's keyword, else Go to for an address
  or a search of the default engine), the top hit (a bookmark or visited page
  whose host or title starts with the text: icon, title, host), Bookmarks and
  History, the engine's suggestions, then Find on This Page when a page is
  open, with how many times the words are on it (`PageScripts.findCount`,
  which marks nothing; the count runs 300 ms after typing stops). The engine
  echoing the typed words is dropped. The person's own sites come before the
  engine's guesses.
- **Switch to Tab** (`SearchSuggestions.openTabs`, tested): a page open in
  another tab gets a row under the one Return acts on, when the text is in
  its title or host or starts its address. Those that start with the text
  come first, then the tab shown last; at most three, and one for a page
  open in several. A page with such a row gets no top hit, Bookmarks or
  History row. The tab on screen is not offered, a normal tab's search
  never names a private tab, and a private tab's names private tabs only.
  Nothing leaves the TV for it. A tab closed meanwhile (by the phone) opens
  its page in the current tab.
- **An address in spoken form** (C8): dictation, on the TV's keyboard or
  the phone's, writes an address as it heard it. Go to and Return take the
  address it means (`SearchSuggestions.submission`,
  `SpokenInput.typedAddress`, the rules Siri's addresses use): "example dot
  com" and "example nokta com" are `example.com`, "w w w example dot com" is
  `www.example.com`, a full stop after an address goes, "İnstagram" lowers
  to `instagram`. The field itself is never rewritten. Only text that came in
  as dictation, or that reads as spoken (a spoken dot that makes an address,
  a spelled-out "w w w", Voice Control's tokens such as `w\letter` and
  `\dot`, a full stop after an address), is changed, and
  only when the result is an address; a search stays a search. Dictation is
  a change that puts in two characters or more at once
  (`SpokenInput.isDictatedChange`): keys add one at a time, and the field
  turns autocorrection off, the phone's keyboard too. Then capitals go, and
  up to three words before the first dot run together ("Hacker news.com" is
  `hackernews.com`) when nothing after the dot has a space. A keyword
  search keeps its text. What tvOS 27 dictation writes into the field is a
  device check ([`device-checklist.md`](device-checklist.md)).
- **Find on This Page** closes the screen and opens the Find bar with the words
  already in it and searched (`FindBarView(initialText:)`). It is not offered
  on the start page, on the error screen, or when editing an address that
  did not open.
- **Every row is a system card button,** so it lifts on focus; the list is a
  1160-point column with its leading edge on the safe area.
- **One line before anything is typed,** on the phone remote: "Type on
  your phone with the phone remote." while a phone is paired and the remote
  is on (`PhoneRemote.phoneCanType`), else "To type on your phone, choose
  Pair a Phone in Settings > Phone Remote." Guest's Settings has no Phone
  Remote, so Guest without a paired phone shows none. A line on dictation
  ("Hold the Siri button to dictate.") was dropped the day it came (owner,
  2026-12-05): tvOS's own field already says "Hold [microphone] to dictate
  in <language>".
- **Suggestions** are on by default, in private tabs too (owner,
  2026-12-05), with a 10-minute back-off after a 429 or 403 and at most 30
  requests a minute (`SuggestionThrottle`;
  [`privacy.md`](privacy.md#search-suggestions)).
- **A private tab's screen** is on the private surface, says "Private" and
  shows no Recent.

### Focus

While a page shows, focus sits on `RemoteSurfaceView`, a clear full-screen
view over the web view that takes the touches and presses. The start page,
the error screen, the toolbar, the menu and the panels are SwiftUI in hosting
controllers on top; the toolbar's is a child of the browser, not presented
([The toolbar](#the-toolbar)).

After Home in the menu, the start page once showed with nothing highlighted
and no press moved. In the simulator (UIFocusDebugger from lldb,
2026-11-07) focus had not gone: it stayed on the surface, now under the
start page. The start page fades in from alpha 0, the focus engine skips a
transparent view, so the update when it appeared found nothing better, and
the surface kept focus. Closing a screen presented over a start page that
appeared meanwhile (the search screen of a new tab) did the same: UIKit
hands focus back to the item focused before the presentation. Every press
then went to a view nobody could see. The first guard looked for "nothing
focused", so it never fired on these paths.

Three things now hold focus where it can be seen:

- The surface refuses focus while the start page or the error screen covers
  it (`RemoteSurfaceView.isCovered`).
- The cover asks for focus again when its fade-in ends (`setCover`).
- Twice a second a guard checks where focus is (`FocusGuard`). It belongs
  inside the layer on top (`FocusGuard.layers`, tested): the newest presented
  screen; else the expanded toolbar over a page; else the start page and its
  toolbar, which share focus (the guard hands it back to the shelves); else
  the error screen; else the surface. The pill never takes focus. Focus on
  nothing, or outside those layers, for 0.4 s (longer than the fade) is handed
  back with a focus request to the first of them, and logged once ("Focus was
  on a covered view; handed back to …"). Nothing is checked while the app is
  inactive or a screen is being presented or dismissed. With the first two
  removed, the guard alone recovered every transition in the focus UI tests
  ([`testing.md`](testing.md#focus-tests-in-the-simulator)).
- While the toolbar is raised over a page the surface refuses focus too
  (`RemoteSurfaceView.isUnderToolbar`): full screen, it would otherwise catch
  a move meant for the toolbar's next control, and Down, not the focus
  engine, takes focus back to the page.

### The toolbar

Design stage 6a (DESIGN.md, The toolbar and When the toolbar shows). One
glass capsule, 1244 × 90 points, centred, its top on the safe area at 60:
Sidebar, Back, Forward; the address field (720 points, a darker well) with
the page menu at its leading end, the address (the lock or the warning,
"Private", the host), the page's offer (Play Video, Send Enter or Undo Skip, asked of
the page each time the toolbar comes up, as the menu's context slot was) and
Reload, or Stop while loading; Share, New Tab, All Tabs. Icons only; the
focused control's name shows under the toolbar on a small capsule of the
same glass (bare white text did not read over a white page). The order, what
is dimmed and the width are `ToolbarControl` and `ToolbarLayout` in
BrowserCore, tested there; `ToolbarView` draws them, every control named
`toolbar.<name>` for the UI tests, `wb` and the phone.

- **Not presented.** It is a hosting controller added to the browser's view
  under the toasts and the pointer, so a page's media plays on under it and
  the browser's Play/Pause recognizers still see every press.
- **The address while a load waits** names the page on screen unless the
  browser started the load (`ShownAddress` in BrowserCore, tested there;
  Chromium's `GetVisibleEntry` rule). WebKit's `url` names the address
  being loaded as soon as a load starts, while the old page stays on screen
  and keeps running until the next one commits. A typed address, a
  bookmark, the phone's link, a new tab's page, and Back, Forward or Reload
  from the remote are named at once, through their server redirects
  (`-[WKNavigationAction _isRedirect]`; without it a redirect leaves the
  page on screen named). A load the page starts, a link click included, is
  named once it commits, and the pill shows its progress meanwhile: the
  browser's click is a script's `click()`, which WebKit cannot tell from a
  page's own. Before 2026-12-08 a page that sent itself to a host that never
  answered sat under that host's name and lock
  (docs/bugs/2026-12-07-toolbar-names-pending-load.md;
  `PageIsolationTests/testThePageOnScreenKeepsItsNameWhileItsOwnLoadWaits`).
- **What belongs to a page goes with it.** The title is the one the
  document on screen gave (`TabTitle` in BrowserCore, tested there): it goes
  when another document commits, and already when the tab names an address
  still on its way, since WebKit gives the old page's title until then
  (`TabAddress.names`). A page without a title (JSON, text) is named by its
  host, in the sidebar and in History
  ([bug](bugs/2026-12-23-untitled-page-keeps-the-last-pages-title.md)). A
  reload and a restored tab keep their name until the page has loaded. The
  blocked count follows the same rule, and the pill takes the site's colour
  only from a page of the site it names.
- **A page with no site** shows `about:blank`, `blob:` or `data:` in the
  address's place and is never secure (`TabAddress.unnamed`). A page's
  window is such a page until its own first page commits, even for a typed
  address or Reload (New windows, above). It has no page menu, Share or This
  Site, and nothing keeps it: `BrowserTab.url` is nil, and that is what
  those read. `BrowserTab.address` is set only from what WebKit has on
  screen or for the browser's own load.
- **The page's offer** is `MenuContext.pick` in BrowserCore, from what
  `ActiveField.offer` finds: Send Enter for a text field with the page's
  focus; Undo Skip for 30 s after Skip Sponsored Segments skipped a part in
  the page's player; Play Video for a video; Send Enter for a field the user filled
  through the prompt that has lost the focus, unless a video plays. The
  click script remembers the field with the page's address
  (`ActiveField.remember`), and the record counts only while the field is in
  the document and the page is on that address: a single-page site that
  searched with the History API kept its search box, and before 2026-12-17
  the box held the offer on Send Enter while the video played, with no way
  into the native player
  (docs/bugs/2026-12-16-stale-field-hides-play-video.md;
  `PageFieldTests/testSearchThatPlaysAVideoOffersPlayVideo`). It is not
  cleared on `blur`: WebKit blurs the focused element whenever the web
  view loses focus, which it does each time the prompt comes up, and the
  fill needs the record.
- **When it shows** is `ToolbarMachine` in BrowserCore (`ToolbarState.swift`):
  hidden, the pill, expanded, expanded with the sidebar; the remote's inputs
  and the page's changes are its events, each giving the next state and
  where focus goes. No idle timer. Play/Pause raises it on the address; the
  next opens the sidebar beside it ([The sidebar](#the-sidebar)); the next
  ends the cycle on the page. Down or Back takes focus back to the page, and so does a swipe
  down: the browser takes the Down press itself, while a swipe goes to the focus engine, which
  reaches a strip under the toolbar (`ToolbarDownCatcher`, active only over a page) and closes it. On the start page it always
  shows: Down goes into the shelves, and Play/Pause moves focus between the
  shelves and the address.
- **Up at the top** raises it only when the page is already at its top: in
  smart focus an Up (arrow or swipe) that finds nothing above the highlight,
  when the press or swipe began at the top and no move came before it in the
  same press; with the pointer an Up arrow whose jump would go up.
  "The top" is the page's scroll view and every element under the pointer
  that scrolls up and down (`PageFunctions.scrollAtTop` over the anchor's
  chain, the lookup a scroll makes, kept for the scrolls after it); in smart
  focus the pointer sits on the highlight, so it is the highlight's scroller.
  An Up that scrolls the page to its top stops there, and so does a held Up
  that walks links to the top. The pointer's own swipe (which moves the
  pointer) raises nothing.
- **Back** (`BackPress`, tested): the page's own layers first (the element
  picker, page full screen, an enlarged video, an error screen over an older
  page, Scroll and Drag mode); then the raised toolbar collapses; then back a
  page. On a tab's first page a tab another tab opened closes and that tab
  shows again; any other tab raises the toolbar, and a Back right after it
  leaves the app. An empty tab returns to its opener, else closes to the tab
  used before it, else leaves the app. After a relaunch the tab on screen
  counts as used: until 2026-12-08 it did not, and Back on a New Tab showed
  the tab beside the new one
  ([bug](bugs/2026-12-07-launch-tab-not-recently-used.md)). Which tab opened which
  (`TabOpeners`, in `TabManager`) is kept in memory only: a link in a new
  tab and `window.open` keep their opener while the tab stays on its first
  page, a New Tab only until it loads a page. Before, Back on a first page
  closed the tab whenever another was open. The phone's Back lowers the
  toolbar, then stops at the tab's first page as before.
- **Stage 6b's additions.** Share opens a glass menu under the toolbar's
  trailing end, drawn as the page menu (`ShareMenuView`: Add Bookmark, a
  bookmark that is not a favourite; Add to Favorites; Send to Phone; QR
  Code), each row `share.<name>`. The control whose screen is open (the
  sidebar, the page menu, Share) shows the selected look and the
  accessibility trait (`ToolbarModel.openControl`). Back is a stop on a
  first page another tab opened, and returns there, as the remote's Back
  does. Up from the start page's first shelf goes to the address: a focus
  guide (`shelvesToAddress`) in the strip under the toolbar hands focus to
  the toolbar's host, whose default is the address, and is on only while
  focus is in the shelves, so Down from the toolbar still reaches them.
  When the toolbar comes up and focus stays on the page's surface, which
  may not take it then, the browser hides the surface for one focus
  update so the window lets go of it (`releaseFocusFromSurface`;
  [`2026-11-15-toolbar-focus-held-on-surface.md`](bugs/2026-11-15-toolbar-focus-held-on-surface.md)).
- **Held Select:** Back and Forward, Tab History; New Tab, New Private Tab and
  Reopen Closed Tab; All Tabs, New Private Tab, Close This Tab and Close
  Other Tabs (a menu opens on its first row, so the safe one comes first;
  it opened on the red Close This Tab until 2026-12-17). Each is also an
  accessibility action, so VoiceOver lists it and the phone presses it.
- **Glass.** Tinted as the page menu that hangs from it (`chrome-tint`, the
  private grey in a private tab) over a page; `surface-raised-2` over the
  start page, where the dark tint on the dark backdrop left it no visible
  body and untinted glass little more (1.17:1). Since
  design stage 7 part B every chrome surface draws through one helper,
  `chromeSurface`, or its UIKit twin `ChromeBackdropView` for the pill and
  the toast: the one tint (`Theme.chromeTint`), a `hairline` edge
  (`hairline-contrast`, 2 pt, under Increase Contrast) and, under Reduce
  Transparency, `chrome-opaque` in place of the glass. The toolbar is three
  glass groups by default and one capsule as the other Design Option
  (TEMPORARY, Settings > Advanced); `ToolbarLayout.groups` places them so
  every control keeps its point.
- **Focus.** A focused control gets `FocusPlatter`: `platter-focus` with a
  shadow, and in Light a `hairline-contrast` edge; it no longer grows under
  Reduce Motion. A control whose screen is open gets `SelectedWash`.

**The pill** (`ReadingPillView`) replaced the status capsule: a 48-point glass
capsule, top centre with its top on the safe area (the capsule sat at 36,
above it), with the lock or the warning, "Private" with the hand symbol in a
private tab (grey glass, no purple), the host, and a 3-point line in the
accent on a track inside it while the page loads (DESIGN.md, Colors: the
glass renders mid-grey over a white page in Dark, where the line alone was
1.28:1); the full-width progress bar at the top of the
screen went with it. The blocked count and the mode name left it; VoiceOver,
which reads the pill's sentence on the page's surface, still hears a mode other
than smart focus ("Pointer mode"), as stage 6c's rule names the default
nowhere. It shows
while a page loads and for 4 s (`MotionToken.readingPillVisible`) after the
load ends or the site changes (another host, or another tab shown), never
over a playing video (`PageMediaSession.isPlayingVideo`, a muted loop does not
count) or page full screen, and never over the start page or the error
screen. It takes the site's colour as the capsule did, with white or black
text by that colour (`PillInk`), and keeps its plain glass where neither
reads over a white and a black page.

**Still loading** (owner, 2026-12-17). A load that stops moving looks like
one still working: the line sits where it was. After 15 s with no change in
the shown tab's progress (`StalledLoad` in BrowserCore, tested there) the
pill adds "Still loading. Press Play/Pause for Stop." after the host, and
VoiceOver hears it in place of "Loading". Play/Pause raises the toolbar,
whose Reload is Stop while the page loads. The note goes as soon as the
progress changes, the load ends, or another tab is shown, whose own load
counts from its start. Not while the page's media plays
(`BrowserTab.isPlayingMedia`): a stream can hold a load open as long as it
plays. The browser looks again when the 15 s are up, so the note comes
even when nothing else changes. The log says `Still loading: no progress
for 15 s`, without the address. The idea is sofa-tv-browser's (`3641a4b`,
GPL-3.0, idea only), which says it of a full-screen video; the native
player has AVKit's spinner and its own stall watchdog and recovery
(`PlaybackRecovery`), so it is said of the page here. In the simulator,
`/hang?s=30` on the test server holds its answer for 30 s
(`StalledLoadTests`).

### The old menu and where its buttons went

Until design stage 6d (2026-11-15) a full-screen Play/Pause menu held the
browser's controls in rows (TABS, GO, PAGE, LIBRARY, THIS SITE); the
toolbar's temporary More opened it during stage 6. Stage 6d removed it,
with `BrowserMenuView`, `MenuRows` (its eight-a-row wrapping), `RecentTabs`
(its four tab thumbnails) and its THIS SITE switches. Every button has a
home (the plan's table, [`design/2026-11-12-safari-for-tvos.md`](design/2026-11-12-safari-for-tvos.md#what-each-of-todays-46-menu-buttons-becomes)):

| The old menu | Now |
| --- | --- |
| Address bar; Back, Forward, Reload and Stop; New Tab, All Tabs | The toolbar |
| The page's offer (Play Video, Send Enter) | The toolbar's address field (`MenuContext`) |
| The four tab thumbnails | The sidebar's tab rows |
| Close Tab | Held Select on a sidebar row, an All Tabs card or the toolbar's All Tabs; ⌘W |
| Private Tab | New Tab held; the Private side of the sidebar and All Tabs |
| Tab History | Back or Forward held in the toolbar; the phone's held Back |
| Find, Reader, Zoom, Top, Bottom, Clear Overlays, Dark, Block Ads and the blocked count | The page menu |
| Request As, Pop-ups, Autoplay, JavaScript, Site's Player | Website Settings (the page menu's last row); Request Desktop Website in the page menu |
| Favorite | Share: Add to Favorites (removing one: Bookmarks) |
| QR Code, Send to Phone | Share |
| Bookmarks, History, Settings; the profile picture | The sidebar (the profile row from the second profile on, and in Guest) |
| Mobile (every site) | Settings > General > Request Websites As |
| Phone Remote | Settings > Phone Remote > Pair a Phone; Send to Phone with no phone connected |
| Help | Settings > Siri Remote > Remote Controls Guide |
| Home | Gone (owner, 2026-11-13): New Tab opens the start page, and the search screen shows Favorites. Siri's start page and the phone's Home still run it |
| Scroll Mode | Gone: smart focus scrolls where no link lies that way. Scroll mode itself, then reached from Settings > Siri Remote > Switch Modes With > Double Click, was removed on 2026-11-15 (ROADMAP 6i) |

`BrowserAction` keeps the actions something still sends; the menu-only ones
(Scroll Mode, Mobile, Help, next and previous tab, the THIS SITE steps) went
with it. `MenuFocusMemory` is the page menu's alone.

The site's colour (`SiteColor`) tinted the menu's header; the status capsule
and the pill still take it.

A new profile no longer opens on the Remote Controls Guide. The install's
first launch opens a short guide over the start page instead, once per
install (`FirstLaunchGuide`, the device's `remoteGuide.shown`; C58): four
of the guide's rows, drawn by the same code. Test launches skip it with
`-WBTestNoRemoteGuide YES`. In each profile, the first web
page that finishes loading shows "Press Play/Pause for the toolbar" once,
as a 6 s toast (`TeachingHint.playPauseForToolbar`, `FirstPageHint` in
BrowserCore; not in Guest, not behind the profile lock, not under a screen,
and not with `settings.showHints` off, which the UI tests set; no one-time
hint shows with it off, `SeenHints.takeFirstTime(_:hintsOn:)`). The guide
is in Settings > Siri Remote, over Settings, so Done and Back return to
its row; its rows follow the code
(`ControlsGuide`: the held Select's modes, the Play/Pause cycle from
`ToolbarMachine`, the held Play/Pause's two cases).

### All Tabs

In All Tabs (`TabSwitcherView`, design stage 4) a tab closes through the
card's held menu: holding Select offers Close Tab first, then Close Other
Tabs and Add Bookmark (the last for a normal tab with a page that is not a
bookmark yet). Play/Pause no longer closes a card, it returns to the page,
and no swipe closes one: Up reaches the header (owner, 2026-11-12 and
2026-11-13). Before, Play/Pause or a swipe up closed the card; on the Apple
TV (2026-11-07) Play/Pause closed two cards in a row, which is why a slip
there must not cost a tab. The first time All Tabs opens, a 6 s hint says
"Hold Select to close a tab" (`HintToast`; `TeachingHintStore` keeps the
shown names per profile, `SeenHints` in BrowserCore decides). A closed card
fades out and focus moves to the card that takes its place. The same actions
are accessibility custom actions on the card, in the held menu's order, so
VoiceOver lists them and a paired phone, which cannot hold Select, presses
them as rows under the card ([`remote.md`](remote.md#the-screen-list)).
All Tabs draws its header through `PanelLayout`, stage 2's one panel style (the
title on the safe area's top leading corner, the controls trailing on its line,
the grid on the full 1760 pt), on its own background so the private side can
take `surface-private`; Tab History, Bookmarks and History use `PanelContainer`,
so every panel has one header position and one inset. Bookmarks is the start
page's site tile on the shared cell (six 260 pt columns, host under the title),
and the star on a favourite sits on `badge-disc`, a token (black 60%) in place
of a typed literal. History is a list in the 1160 pt column, its group headers in Settings' look
(uppercase, secondary, 29 pt, room above the first row); with nothing to
list, its message is drawn over the whole panel and centres on the screen.
The header has the "N Tabs | Private N" switch (`SegmentSwitch`: buttons over a
list of segments, so the sidebar of stage 6 uses the same control and a tab
group can join it), New Tab (a private one on the Private side) and a More
menu: Reopen Closed Tab, and Close All 2 Tabs ("Close All Private Tabs" on the private
side), which names what it closes, asks first and closes only
the side on screen. The switch is not the system's segmented picker: on tvOS
that selects as focus moves over a segment (simulator, 2026-11-14), so Right
from the switch to New Tab flipped the side on the way and New Tab opened a
private tab. Here Select chooses and the selected segment is the accent wash. A
focused segment takes the system's light platter on its own 66 pt capsule with
`label-on-focus` and no wash (the accent on its wash inside the platter was
2.44:1).
The system's More menu cannot be pressed by the phone (activating it does
nothing), so its two items are accessibility actions on More as well. Private
shows no count while no private tab is open. The grid shows one side at a
time, four 410 × 231 cards to a row, and opens on the side and the card of the
current tab. The order is the tab manager's one array (`TabOrder` in
BrowserCore, tested): a side is a view of it, the normal side is what the
saved session writes, and `TabManager.move(_:toPosition:)` reorders within a
side. Nothing in the UI calls Move yet; the sidebar will.

The grid is a `LazyVGrid`: it makes only the cards near the screen. Past 12
tabs the current tab's card was not made when All Tabs opened, so
`defaultFocus` had nothing to land on: focus opened on the first card and the
grid stayed at the top ([bug](bugs/2026-11-14-held-menu-rows-missing.md)). All
Tabs now scrolls the grid to the current card first (`ScrollViewReader`), then
puts focus on it on the next turn of the main loop, on both sides;
`AllTabsTests` checks it with 20 tabs (`-WBTestTabs 20`). A grid that laid out
every card was tried first and dropped after measuring (tvOS 27.2 simulator,
Debug, 2026-11-15; `-WBTestTabs` with `-WBTestTabPages`; time from opening All
Tabs to focus on the card, and the app's footprint before and with All Tabs
open):

| Grid | Tabs | Time to focus | Footprint |
| --- | ---: | ---: | --- |
| Every card laid out | 20 / 50 / 100 | 0.63–0.75 / 0.67–0.75 / 0.74–0.95 s | 49 → 60–62 / 74–81 / 92–106 MB |
| Lazy, never scrolled (focus on the first card) | 100 | 0.62–0.65 s | 49 → 58–61 MB |
| Lazy, scrolled to the current card | 20 / 50 / 100 | 0.64–0.75 / 0.65–0.76 / 0.65–0.71 s | 49 → 60–62 / 61–68 / 67–70 MB |

About 0.6 s of each time is the panel's presentation, the same in every row.
At 100 tabs, laying out every card cost up to 0.3 s more and 43 to 57 MB of
footprint, 20 to 29 MB of it still held after All Tabs closed (the scrolled
lazy grid: 18 to 21 MB, 10 to 13 held); and every card's site icon was requested when the screen
opened (`FaviconView` loads in `.task`), where the lazy grid asks only for
the cards it makes. Page pictures are in memory either way (`BrowserTab.snapshot`,
640 points wide). Before 2026-11-15 only tabs shown since launch had one; now
each normal tab's latest picture is also kept in the profile's Caches and read
back at launch, so the cards show them from the first frame after a restart
([`storage.md`](storage.md#tab-history)). On the Apple TV the costs
would be larger; the TV was not measured.

The grid's scroll view is masked at its top edge and not its sides or foot:
the focused card's lift still draws past the sides, but cards scrolled up no
longer cover the title and the switch. The phone lists the cards the grid has
made, those scrolled out of view too
([`remote.md`](remote.md#the-screen-list)).
### Tab History

Owner's request, 2026-11-08: going A → B, Back to A, then C loses B from
WebKit's back and forward list; the tab should keep it. Each tab now keeps
its history as a tree (`NavigationTree` in BrowserCore, tested). The tree
follows WebKit's list, and Back and Forward follow the tree (owner,
2026-11-09; [Back and Forward follow the tree](#back-and-forward-follow-the-tree)):

- On every change of the page, its title or Back and Forward, the tab
  reads WebKit's list (`backForwardList`, `backList`, `forwardList`, an
  optional bridge part) and the tree lines itself up with the list it saw
  before. Shared entries keep their nodes; new entries become nodes under
  the page they were opened from, or that page's existing child with the
  same address, opened again. A page that rewrites its own address
  (`replaceState`, `location.replace`) keeps its node; entries WebKit drops
  from the front past its limit stay in the tree. Only http and https pages
  count.
- Each node keeps its address, title, when it was first opened and the
  last ten times it was opened again (Back, Forward, a choice in Tab
  History).
- Tab History opens from Select held on the toolbar's Back or Forward, and
  from the phone's held Back (`BrowserAction.tabHistory`); a page chosen
  there goes to the page, as from Bookmarks or History. It
  is a tree map, direction B of the 2026-11-08 mockup with C's search
  (owner, 2026-11-09; [`design/README.md`](design/README.md#tab-history-on-the-tv-2026-11-08)),
  laid out by `TabHistoryMap` in BrowserCore (tested):
  - WebKit's list is the main line (lane 0), solid up to the current page
    and dotted after it. Every other page sits on a branch line: a branch
    starts at a child the earlier lines left out and follows, page by page,
    the child visited most recently. A branch starts one column after the
    page it forked from, on the nearest lane above that fork that is free
    over its columns. A dashed mark and a label ("Today", "Yesterday", the
    weekday, the date) show where the main line's pages change day.
  - A straight run of five or more plain pages (not a line's first or last
    page, not the current page, not a fork) folds into a pill ("··· 5");
    Select unfolds it in place, with focus on its last page.
  - Focus starts on the current page. Left and Right follow a line: Left
    from a branch's first page goes to its fork, Right from a line's last
    page onto a branch that forks there. Up and Down go to the line above
    or below: to what is straight above or below if anything is, else to
    the nearest column. So every item of a column is one press from the
    next, and every page can be reached (a test walks a jumbled 120-step
    tree from the current page and reaches every item). Where nothing is
    in that direction the focused page gives a small bump.
  - The panel under the map shows the focused page: its snapshot (below),
    else the site's colour and letter; its title and address; where it is
    for Back and Forward ("Now", "‹ 2", "1 ›", or a branch chip); when it
    was first opened; and how many visits, with the last. The hint bar
    says what Select does ("Go back 2 pages", "Open this page: Back then
    goes to …", "Show these 5 pages"). The map's colours come from the
    tokens, and a private tab's pages use the accent like any other (no
    purple).
  - Select goes to the page (`NavigationTree.choose`): along WebKit's list
    with `goToBackForwardListItem:` when the list holds it, else by loading
    its address, and the entry that comes in is that node again, with a
    revisit, not a copy under the current page. Holding Select offers Open in
    New Tab: the page opens in a new tab after this one, which becomes the
    current one; from a private tab the new tab is private. Play/Pause
    returns to the page, as everywhere (design stage 4; it opened the new tab
    until then). The phone gets Open in New Tab as an accessibility action on
    each page. The hint bar names the hold ("Hold: Open in New Tab"), not
    Play/Pause.
  - Up from the top line reaches the search field (it takes focus from
    nowhere else, so Up on the map stays on the map). Typing or Siri
    dictation filters the pages by title and site, ignoring case, accents
    and Turkish's dotless ı (`NavigationTree.matches`): the rest dim, runs
    holding a match unfold, and Down (or Done) returns to the map on the
    match visited most recently. While a search is on, every arrow goes to
    the nearest match in that direction. Menu clears the search first, then
    closes Tab History.
  - **Leave This Site** (C9, 2026-12-18) sits beside the search field on a
    site that pushed pages of its own. A single-page site adds an entry
    for every view (`history.pushState`), so Back walks its views one by
    one. The button goes to the first page up the current page's line of
    parents on another site, the page Back would reach last, in one press
    (`NavigationTree.siteExit`, tested). A site is a registrable domain
    (`MediaRequest.site(of:)`), so `www.` and `m.` count as one. It shows
    only where one Back would not already leave the site and the tab has a
    page from before the site; it names no site, so over a private tab the
    phone's screen list learns nothing from it. The first Back in a
    profile that walks a site's pages with three or more Backs left to
    leave it shows the hint "To leave this site at once, hold Select on
    Back in the toolbar, then Leave This Site" (`LeaveSiteHint`), once.
    Firefox for Fire TV had the same need on YouTube and solved it with a
    Back handler for that one site; this works for any site and leaves Back
    as it is. The button always keeps its words: when the line gets short
    the search field gives way, then the summary
    ([bug](bugs/2026-12-23-leave-this-site-button-has-no-label.md)).
  - The map is one focusable button that takes the move commands
    (`onMoveCommand`), so focus moves as `TabHistoryMap` says rather than
    as the focus engine guesses; its accessibility label and value name the
    focused page. Every page is also an accessibility element that can be
    activated, so the phone's screen list can open any of them.
- At most 200 nodes per tab and 64 KB stored: past either, the leaves off
  WebKit's list visited longest ago go. Storage and private tabs:
  [`storage.md`](storage.md#tab-history).
- Each page gets a snapshot, best effort (`PageSnapshots` in BrowserCore,
  tested): the tab's picture made 320 × 180, JPEG at quality 0.6 (some
  15 KB), taken 0.4 s after a load finishes, when the menu or Tab History
  opens, when the tab is left for another, and before Back, Forward or a
  choice in Tab History leave the page. One that WebKit finishes after the
  page changed is dropped. Where they are kept:
  [`storage.md`](storage.md#tab-history).

#### Back and Forward follow the tree

Owner's decision, 2026-11-09: Back and Forward work like git's `HEAD~1`.
Back goes to the current page's parent in the tree (the page it was first
opened from, `NavigationTree.backTarget`); Forward goes to the current
page's child visited most recently (`forwardTarget`). The remote's Back on
a page, the toolbar's Back and Forward, and the phone's Back (the phone has
no Forward) all call `BrowserTab.goBack` and `goForward`, so they follow
the same rule.

How the tab gets there (`NavigationTree.route`):

- When WebKit's list holds the target, the tab steps there on the list:
  `goBack`/`goForward` for one step, `goToBackForwardListItem:` for more.
  The page comes from WebKit's cache, scroll position and form state
  included. The step counts WebKit's own entries, the ones that are not web
  pages too, and the tab checks the entry there is the target's address
  before it steps; when it is not, it loads the address instead.
- Otherwise the tab loads the target's address, and the entry that comes in
  is that node again (a revisit), so the tree keeps its shape.
- A page with no parent in the tree (the first page the tab knows) uses
  WebKit's own Back; one with no child, WebKit's own Forward. The menu's
  Back and Forward are lit when either the tree or WebKit has a target.

Browsing in a line keeps the two the same: a new page's parent is the entry
before it on WebKit's list, so Back is WebKit's Back, from its cache. They
differ only after a page was chosen on another branch. Going A → B, Back,
C, then choosing B in Tab History puts B after C on WebKit's list; WebKit's
own Back would return to C, the tree's Back goes to A (B's parent), two
steps back on the list. Forward from A then goes to B, the child visited
last, not to C. Tested in BrowserCore (`NavigationTreeTests`) and in the
simulator (`TabHistoryTests.testBackAfterBranchGoesToTreeParent`).

### Settings

Settings is a short list of pages, in DESIGN.md's panel style: General,
Search, Appearance, Reading, Tabs, Siri Remote, Profiles, Phone Remote,
Privacy, iCloud, About, and Advanced last (`SettingsPage` in
`SettingsView.swift`; design stage 2, 2026-11-14). Advanced holds what
describes the engine and not a choice: the diagnostics log and Clear Log,
the compiled block lists with their rule counts, compile times and
warnings (`BlockingInternals`), My Filters, and each installed
userscript's and extension's SHA-256 and id (`AddOnInternals`). Ad
Blocking, Website Settings, Userscripts and Extensions are rows of
General that push their own pages. They open General, with Answer Cookie
Banners among them, above the two languages and the page and video rows:
Ad Blocking was row 17 of 21 until 2026-12-17, 16 Downs in (first-time
walkthrough, finding 12).

Each page draws the panel's header (`panelPage` in `Components.swift`):
Title 2 on the safe area's top leading corner, the list in the 1160 pt
column. Back is decided in one place: only the first page has an exit
command, and it closes Settings; every pushed page, and what it pushes,
has none, so Back pops one page as the navigation does. The exit command
used to sit around the whole navigation stack, and Back in any pushed
page closed Settings
([`2026-11-12-settings-pushed-page-back.md`](bugs/2026-11-12-settings-pushed-page-back.md));
`FocusTransitions/testSettingsBackGoesBackOnePage` presses Back in every
page and in the pages they push. A page that pushes something of its own
pushes it in the navigation too (Restore's PIN pad): a
`navigationDestination` inside a Form's section made the whole section
one cell.

A choice row (Search Engine, Pointer Speed, Default Page Zoom and the
others) shows its value and the system's chevron (the ‹ › it showed round
the value while focused went on 2026-11-16: two signs on one row). Left
and Right step it in place, one choice per press, stopping at the first and the
last (`ChoiceStep`; the choices are often a scale, where wrapping from
Very Fast to Slow would surprise). Select still opens the list. The Form
takes the move command, not the row, so the focused row hands the Form
its stepper (after Nebula's adjustable menu rows). In the simulator, Right
on Search Engine chose Bing and Left went back, and moving down from On
Launch through Page Margins to Default Page Zoom, Right set 110%.

### Updates

The app says when a newer release is out on GitHub; it never downloads or
installs anything. The design and its measurements are in
[`2026-11-15-updates-and-versioning.md`](research/2026-11-15-updates-and-versioning.md).
The rules are `UpdateCheck` in BrowserCore; `UpdateChecker` in
`Browser/Store` sends the request and keeps the state.

- **The version** is `MARKETING_VERSION` in `Config/Version.xcconfig`,
  0.1.0 and below 1.0, which release-please bumps (CONTRIBUTING.md,
  Releases). The project file sets no version (`mise run lint:version`).
- **The feed** is `UPDATE_FEED_URL` in `Config/App.xcconfig`, read
  through `WBUpdateFeedURL` in Info.plist: GitHub's
  `GET /repos/{owner}/{repo}/releases/latest`. Empty means no check and no
  request. It stays empty until the repository is public, since GitHub
  answers 404 for a private one. Debug builds ask the test server's mock
  on the Mac ([`testing.md`](testing.md#the-github-mock)).
  `-WBUpdateFeedURL <address>` replaces it for one launch. A Release build
  asks an https feed, or plain http only to the device's own loopback
  (`127.0.0.0/8`, `::1`, `localhost`), which no one on the network can read
  or change; that is the mock in the simulator, so the milestone check runs
  the update tests in Release too (`UpdateCheck.feed`). A Debug build also
  asks any http one.
- **When:** at launch and at every return to the front (from
  `sceneWillEnterForeground`, after the profile lock has decided, so a
  profile that just locked shows the picker and no notice), while Settings >
  About > Check for Updates is on (on by default, `updates.check` in the
  device's suite). At most one request every 5 minutes: the
  unauthenticated limit is 60 an hour for the IP address, which every
  Apple TV, script and simulator behind it shares, and a 304 counts too.
  Check Now skips the 5 minutes. A 403 or 429 stores the later of
  `x-ratelimit-reset` (when `x-ratelimit-remaining` is 0) and
  `retry-after`, or an hour when neither is sent, at most a day; no
  request goes before it, Check Now included.
- **The request** carries `Accept: application/vnd.github+json`,
  `X-GitHub-Api-Version: 2026-03-10` and the last 200's ETag as
  `If-None-Match`, from the app's ephemeral session with no cookies. A 304
  keeps the stored release; a 404 or an answer that is not a release
  changes nothing and shows nothing.
- **What an answer may name:** its `html_url` becomes the QR code and the
  Send to Phone link, so it must be a release page of the feed's own
  repository, `https://github.com/<owner>/<repo>/releases/…` with the
  owner and repository from the feed's `/repos/<owner>/<repo>/releases/`
  path (`UpdateCheck.isReleasePage`: no other host, scheme, port,
  credentials, query, dot segments or percent escapes). An answer naming
  any other page, or a tag over 64 characters, is not kept and counts as
  Couldn't Check. An ETag over 256 characters or a publication time over
  64 is dropped. A stored release that would fail these checks is dropped
  at launch (`UpdateCheck.sanitized`), so a value written into the suite
  by hand never shows.
- **Versions** compare as three numbers (`0.10.0` is newer than `0.9.9`),
  with a leading `v` and a missing patch allowed. A tag with anything else
  (`0.2.0-beta.1`, `nightly`) does not parse and never causes a notice, so
  a fork's own tags stay quiet. A running version at or above the latest
  shows nothing.
- **The notice** is a 6 s toast, "Version 0.3.0 is out. Settings > About
  shows how to update.", the first time a newer version is seen and then
  at most once a day for that version, by the TV's calendar date. A newer
  version than the one shown last shows at once. It shows only over a page
  or the start page, never over the native player, Settings, a question
  or the profile picker; otherwise it waits for the next page load or
  return to the front.
- **Settings > About** has Latest Version (the newer version, Up to Date,
  Not Checked Yet, Couldn't Check or Off), Update Available when a newer
  version is out and not skipped, Check for Updates and Check Now. The
  first page's About row says Update Available then. Update Available
  pushes the update page: the release page as a QR code on the leading
  half with "Version 0.3.0" under it, Send to Phone when a phone is
  paired, and Skip This Version. A skipped version shows no notice and no
  Update Available; a newer one does. Reaching a version forgets what was
  shown and skipped for it.
- **What is kept:** one JSON value, `updates.state` in the device's suite,
  a few hundred bytes: when the last request went and GitHub last
  answered, the ETag, the latest release (tag, page, published time), the
  retry time, the notice shown (version and date) and the version
  skipped. Nothing in it names a page, a tab or a profile.
  `-WBTestFreshUpdates YES` starts a launch from an empty state (UI tests).

`UpdateCheckTests` in BrowserCore holds each rule to its reason;
`BrowserUITests/UpdateCheckTests` runs the app against the mock: a newer
release shows the notice once and About offers it, Skip hides it, an equal
version shows nothing and Check Now sends the ETag, and with Check for
Updates off no request leaves the app.

### Search engines and keywords

Settings > Search > Search Engines (owner, 2026-11-10; ROADMAP step 11, item 5)
lists the built-in engines and the user's own (`SearchEngines` in
BrowserCore). Any of them can be the default, which Search Engine above it
chooses. A press on an engine offers Make Default, Change Keyword… (a
built-in engine) or Edit… and Delete (the user's own). Add Search Engine…
takes a name, an address with `%s` where the words go and an optional
keyword, typed with the remote; the phone's Settings page does the same
faster ([`remote.md`](remote.md#settings-on-the-phone)). Add a Well-Known
Engine adds YouTube (`yt`), Wikipedia (`w`), IMDb (`imdb`) or Vimeo
(`vimeo`) with one press, until added.

**Keywords.** `yt cats` in the address bar, or typed on the phone, searches
the engine whose keyword is `yt` for "cats" (`SearchEngines.keywordSearch`,
then `URLResolver.resolve(_:engines:)` in `BrowserTab.load(input:)`):

- the first word must be a keyword, matched without case, and words must
  follow it; the words keep their case and are encoded as a search's are;
- a keyword alone (`yt`, `yt   `) is typed text: searched with the default
  engine, or opened when it is an address;
- a keyword may look like a site (`example.com`): alone, or with a path,
  it opens the site; only `example.com rain` searches;
- the built-in engines come with `g`, `ddg`, `b`, `br`, `eco`, `y` and
  `sp`, which the user can change or clear; two engines never share one.

A keyword is one word of letters, digits and `. - _ ! @`, at most 24
characters, kept lowercased, so it cannot be told from an address. With
a keyword the address bar's first row reads "Search YouTube for “cats”".
Suggestions still go only to the default engine: for the words after its
own keyword, and never for another engine's keyword, so typing reaches no
engine the user did not choose in Settings (`SearchSuggestions.request(for:
engines:…)`). Engines of the user's have no suggestions.

**Addresses.** An engine's address must be `http` or `https`, with exactly
one `%s`, in the path or the query and never in the host, no user name or
password, no spaces, at most 300 characters (`SearchTemplate.refusal`).
Each refusal has its sentence on the TV and its notice on the phone.
`SearchEngine`'s raw values stay as they were: they are what Search Engine
stored, and still store for a built-in default. Storage and its budget:
[`storage.md`](storage.md#the-keep-suites-shares).

### Page zoom

Page zoom reflows the page, as a desktop browser's does (owner, 2026-11-08).
The page is told its viewport is the screen's width over the zoom, lays out
for that width, and is drawn at the zoom: at 200% on the 1920-point screen
the page is 960 CSS pixels wide, so its media queries and `innerWidth` see
960, a responsive site switches to its tablet or phone layout, and nothing
overflows sideways that would not overflow on a 960-pixel screen.

The mechanism is WebKit's view scale, `-[WKWebView _setViewScale:]`
(private; `WebKitWebViewViewScale` in the bridge, checked at load). On iOS
and tvOS WebKit divides the viewport's layout width by it and multiplies the
initial scale by it, so the scroll view's `zoomScale` becomes the zoom and
WebKit re-renders the page at that scale. It stays on the web view across
loads. The tab sets it when it makes a web view, from the address it is
about to load; when a main frame's answer arrives, from the answer's
address, before WebKit starts on the document; at each main-frame commit,
for a page that had no answer (one from the back-forward cache); and when
the zoom changes. A load that ends before its commit puts the page's own
zoom back. Set only at the commit, the scale reached the web process after
the document had begun, and its scripts read the previous page's width
([`2026-12-18-cross-site-navigation-parsed-at-old-zoom.md`](bugs/2026-12-18-cross-site-navigation-parsed-at-old-zoom.md)).
`ZoomStyle` (BrowserCore) picks it
and splits a zoom into the view scale and the CSS zoom, exactly one of which
carries it.

Where the view scale is missing (a tvOS that drops it), the zoom falls back
to CSS `zoom` on the root element (`PageScripts.setZoom`), as before:
applied after each load, the page keeps its desktop layout, and its
fixed-width parts overflow. `-WBScaleZoom YES` forces the fallback for
testing. A per-site choice between the two was not added: no page tried needed the
old behaviour, and on every one the fallback only loses.

Measured in the tvOS 27.2 simulator (Apple TV 4K, 2026-11-08) on `/reflow`
(a grid of 4, 2 or 1 columns by media query, a 1,800-pixel table in its own
scroll box, buttons that report where a click landed), with each mechanism
set from lldb and read through the Web Inspector. "Sharp" is the mean width
of a glyph edge in a 3840-pixel screenshot (0.88 px at 100%):

| Mechanism at 200% | Media queries, `innerWidth` | `devicePixelRatio` | Layout | Overflow | Sharp |
| --- | --- | --- | --- | --- | --- |
| a. `WKWebView.pageZoom` 2 (public), also after a reload | 960, 960 | 4 | still 1,920 CSS px wide: one column 1,712 px wide | yes, half the page off screen | yes (0.87) |
| b. `_setViewScale:` 2 (private) | 960, 960 | 2 | reflowed: one column 752 px wide | none (`scrollWidth` 960) | yes (0.62) |
| c. web view 960 × 540 points, scaled ×2 by a layer transform | 960, 960 | 2 | reflowed | none | no: blurred (2.75) |
| d. CSS `zoom: 2` on the root (before) | 1,920, 1,920 | 2 | desktop four columns squeezed into the box | at 300%, `scrollWidth` 1,946 | yes (0.83) |

The view scale also gave 1,600 px at 120% (wide layout), 1,280 at 150%
(two columns), 640 at 300% and 480 at 400% (one column), 3,840 at 50%, the
same on `/reflow?meta=0` (no viewport meta tag, like older desktop
sites), and stayed set across a reload. `_setMinimumEffectiveDeviceWidth:`
and `_overrideLayoutParametersWithMinimumLayoutSize:…` exist too, but
make a page wider than the view, or a layout size the scroll view does not
scale; neither was needed. Under CSS zoom the text on `/reflow` hardly grew
at 200% and 300% while the boxes and margins did (screenshots), which
WebKit's text autosizing may explain; under the view scale the text grows
with the page.

With the app's own Zoom In (to 200%, `-WBOpenURL /reflow`): the page read
`narrow fits`; clicks on its buttons landed 186 and 7 CSS px from the
centre where the pointer was put 186 and 7.5 from it, and 64, 6 after the
page was scrolled by 700 (expected 64, 6); on `/frames?cross=1` the click
in the other origin's frame reported `x=494&y=52` for 494, 53. The pointer
needs no change: `PageGeometry.pagePoint` already divides by the scroll
view's `zoomScale`, which is the view scale. Fit to Width on `/narrow`
gave 155%, as under CSS zoom, with the column inside a 1,239-pixel viewport;
under reflow it measures the page at its zoom and scales the result
(`FitToWidth.zoom(for:measuredAt:)`). Clear Overlays at 155% cleared
`/stuck-overlay` as at 100%. Screenshots at 200% and 300%, before (CSS
zoom) and after, were taken for the report; the Apple TV was not tried.

The limit is the app's own, `ZoomSteps.range` (25% to 1000%, also applied
to a saved zoom when a page loads and to Fit to Width): WebKit clamps
neither mechanism. `ZoomSteps.levels` is the one list the menu, This Site,
the phone and Settings' Default Page Zoom use, 120% included since
2026-11-08. At 1000% a page is 192 CSS pixels wide.

Default Page Zoom is 175% (owner, 2026-11-14; 100% before), text sized for
three metres. It is `ZoomSteps.defaultPageZoom`, registered in
`BrowserSettings`, so a profile that never chose a zoom gets it and one that
chose 100% keeps 100%. At 175% the 1,920-point screen is 1,097 CSS pixels
wide.

Each site keeps its own zoom (`SiteZooms`, by host without `www.`), at any
level: Zoom In or Out back to 175% keeps 175% as the site's zoom. Default
(Select on the level in the menu, This Site or the phone, Reset This Site,
Website Settings) forgets it, and the site follows Settings again.

**The automatic fit.** Half a second after a page loads, for a site with no
zoom of its own, the tab measures it (`PageScripts.layoutBoxes`, as Fit to
Width does). If its content is more than 2% wider than the screen at the
zoom it loaded at, the zoom goes down to fit it, in 5% steps, but never
below 100%: a page that needs less stays at 100% and scrolls sideways. The
fit is for that page and that load only (owner, 2026-11-14): it is not
kept as the site's zoom, in UserDefaults or in `PrivateSession`, so the
site's other pages open at 175% and every load is measured again. A site
with a zoom the owner chose is not measured, and a zoom the owner changes
before the measurement wins (`FitToWidth.afterLoad`). At Default Page Zoom 100% or below it does
nothing. Under the CSS zoom fallback a page keeps its desktop width, so only
a fixed column wider than the screen at the zoom is fitted, not a full-width
page that overflows.

A first version kept the fit as the site's zoom. In the tvOS 27.2
simulator (2026-11-14), Wikipedia's "Comparison of web browsers", wider
than the screen at 175%, went to the 100% floor, and every other
Wikipedia article then opened at 100% too; the kept fit also carried into
later UI tests on the test server's host. So the fit became per page.
With it, the comparison article fits at 100% and "Apple TV" on the same
host opens at 175%, in a normal and in a private tab; the saved zoom list
stays empty, and the private visits left no line naming the site in the
diagnostics log. `/narrow` fits to 155% (`narrow-width=1239`) while
`/find` on the same host stays at 175%; Zoom In to 175% on `/narrow`
survives a relaunch (`FocusTransitions`).

### The page menu

The page menu (design stage 5; DESIGN.md, The page menu) holds what can
be changed about the page on screen and its site, in twelve rows: Zoom
(smaller, the level, larger), Show or Hide Reader ([Reader](#reader)), Dark, Hide Distracting
Items (Show Hidden Items once the site has some), Clear Overlays, Find on
Page, Top and Bottom, Block Ads on This Site (with the page's blocked
count), Request Desktop Website, Pointer Mode, Magnifier
([`remote-controls.md`](remote-controls.md#magnifier)) and Website Settings
([This Site](#this-site)). The rows and their order are `PageMenuRow`
in BrowserCore; `PageMenuView` draws them. It hangs from the toolbar: the
page menu control at the address field's leading end opens it
(`toolbar.pageMenu`), under that end, and Back or a row that closes it returns
focus there (stage 6a). Every button
has an identifier, `page.<action>` (`page.zoomIn`,
`page.sitePointerMode.smartFocus`, `page.pointerMode` for the row that
opens the three; `page.siteDarkPages.automatic`, `page.darkPages` for
Dark's row).

- **What the page offers** (2026-11-15). Above Zoom, under a divider,
  the menu lists what the page offers right now (`PageOffer`), in this
  order, each once, and only while it applies: Undo Skip for 30 s after
  Skip Sponsored Segments skipped a part in the page's player
  ([Video](#video)), the site's own Skip Intro,
  Skip Recap, Skip Ad and Next Episode (C23), a stopped redirect's Open
  and Allow Redirects on This Site
  ([Automatic redirects](#automatic-redirects)), and Allow This Website
  over a page a block list stopped (C25). Each acts on the page
  and closes the menu. The menu still opens on Zoom; the offers are one Up
  away. The site's controls take asking the page, so those rows join a
  moment after the menu opens, with focus left where it is. Identifiers
  are `page.offer.<name>` (`page.offer.skipIntro`). A new offer is a case
  of `PageOffer` with its `rank` (the list's order), a line in
  `BrowserViewController.pageOfferRows` that adds it while it applies and
  draws its row, and its action in `runOffer`. Open in YouTube and Open in
  Infuse were offers until 2026-11-15 and are now Share's Open In group
  ([Share](#share)).

### Find on Page

The page menu's Find on Page, ⌘F and the search screen's Find on This Page
open the find bar (`FindBarView`). Nothing of a search goes into the page
(docs/bugs/2026-11-16-find-on-page-shows-query.md):

- **The matches** are found in the main frame's client world
  (`PageScripts.find`, through `BrowserTab.evaluateClientWorld`):
  case-insensitive, inside one text node, rendered text only, at most 500.
  They stay there as ranges (`window.__wbFind` of that world). A WebKit
  without content worlds finds nothing.
- **Every match** is shown by WebKit: `_countStringMatches:options:maxCount:`
  with case-insensitive and show-overlay (`PageFind.overlayOptions`) marks
  them with document markers and draws WebKit's find overlay, a layer over
  the page that dims it and leaves each match clear, in the page's own
  colours, with a white edge. It follows scrolling and fixed elements.
  `_hideFindUI` takes it off when the bar closes or nothing is found; a new
  search marks again without it
  ([why](bugs/2026-12-23-find-again-loses-the-overlay.md))
  (`BrowserWebView.markFindMatches`, `WebKitWebViewFind`). It shows the
  matches WebKit's own search finds, which can include one split across
  elements (`wb<b>find</b>`) that the bar does not count. A WebKit without
  the calls shows only the ring.
- **The current match** has the ring smart focus uses (`LinkRingView`, in
  the accent, `find.match`), a view of the browser over the page. A step
  (`PageScripts.findStep`) scrolls the page's own scrolling boxes around
  the match (`PageFunctions.revealInside`) and answers its box
  (`PageFind.Match`); the browser scrolls the page so the match sits in
  the middle band (`LinkNavigation.safeArea`), which ends above the bar
  (`PageFind.area`), and puts the ring on it. The
  ring follows the match when the page changes or scrolls
  (`tabPageDidChange`, `PageScripts.findRect`).
- **Closing the bar** takes the overlay and the ring off, whoever closes it:
  Done, Menu, or the phone's Back. A search of a large page can still wait
  for its answer then; each opening of the bar is a `PageFindBar`, and an
  answer for one that is over is dropped
  ([bug](bugs/2026-12-23-find-closed-during-a-search-dims-the-page.md)).
  With a match on screen the focus then goes to the page, at the match: the
  pointer onto it, smart focus's highlight onto what is nearest. Without
  one it goes back to the control Find was opened from, as from any screen.
  Over the PDF reader it goes to the document, on the match's page
  ([bug](bugs/2026-12-24-find-closes-away-from-its-match.md)).
- **The bar** stays at the bottom, and moves to the top while the current
  match is at the very end of the page, where no scroll lifts it above the
  bar (`PageFind.barAtTop`). Until 2026-11-21 the find script gave the
  page's root a 45vh bottom padding for that, which the page could read; a
  bottom content inset on the scroll view was tried instead and changed the
  page's `innerHeight` and visual viewport once scrolled into it.

Measured in the tvOS 27.2 simulator on 2026-11-21, over `/find-watch`
(docs/test-pages.md, row 12f), a page that reports its DOM, selection and
custom highlights:

| Highlight | What the page saw |
| --- | --- |
| `mark` elements (before) | the words in each mark, the current one by its class, the style element, the padding on `html` |
| `findString:withConfiguration:completionHandler:` (public, iOS 14) | `getSelection()` reads the match: the words |
| `_findString:options:maxCount:` with the overlay, indicator and highlight | the same selection; it draws WebKit's grey overlay, the yellow and the current match's indicator |
| `CSS.highlights` set from the client world | the page's world lists the highlight and reads each range's text |
| `_countStringMatches:options:maxCount:` with the highlight | nothing |
| `_countStringMatches:options:maxCount:` with the overlay (chosen) | nothing |

The highlight was chosen first and dropped the same day: its yellow keeps
the text's own colour, so on a dark page, or under Dark Pages' colour
filter (which leaves the yellow bright and turns the text light), the
match read light on yellow. Measured on `/find-watch` from the simulator's
screen, text against its background inside a match:

| | Light page | Dark Pages (colour filter) |
| --- | --- | --- |
| The old `mark` elements (black on `#ffd60a`, computed) | 14.9:1 | 14.9:1 |
| WebKit's highlight | 14.6:1 (computed for the page's `#111` text) | 1.3:1 (white on `#ffe438`) |
| WebKit's overlay (chosen) | 18.9:1; the rest of the page dimmed to 10.8:1 | 16.3:1; the rest dimmed to 9.6:1 |

WebKit's find colour cannot be set: no option or preference names it,
`::search-text` is not supported, and the web view already has the dark
appearance (the page reads `prefers-color-scheme: dark`), with the same
yellow; changing the appearance would change what the page reads. The
colour filter cannot be told to leave the matched text dark either: CSS
reaches elements, not WebKit's markers. Showing only the ring under Dark
Pages would leave the other matches unmarked.

tvOS 27.2's WebKit has no `findInteraction` (`UIFindInteraction` is
missing) and no `UITextSearching` on its content view. What is left for
the page to see is the scroll: a step scrolls the page to the match, and
from where it lands the page can tell which part of its text was found
([`privacy.md`](privacy.md#what-a-page-sees-of-find-on-page)).

### Share

The toolbar's Share menu (DESIGN.md, The toolbar: Share) is drawn as the
page menu is. tvOS has no system share sheet (`ShareLink` is
`@available(tvOS, unavailable)` and `UIActivityViewController` is
`__TVOS_PROHIBITED` in the tvOS 27.2 SDK; `UIPasteboard` is unavailable
too), so its rows are the app's own. `ShareMenu.groups` in BrowserCore
decides them: this page (Add Bookmark, Add to Favorites), send (Send to
Phone, QR Code) and Open In (Open in YouTube, Open in Infuse), each row
enabled or dimmed with a note (`ShareMenu.Note`): Guest, not a web page,
the connected phone's name or count, the favourite that Remove Bookmark
takes with it, or the site's sign-in that Infuse does not get. A saved
page gets Remove Bookmark (`share.removeBookmark`: every bookmark of the
page goes) and Remove from Favorites (`share.removeFromFavorites`: the
bookmark stays) in place of the add rows. The Open In rows exist only while
they can work ([Video](#video)).
Infuse's row needs the page's video (`infuseLink`), so it joins after the
menu opens (`ShareMenuModel`). Identifiers are `share.<row>`
(`share.openInInfuse`); each row's accessibility label is its name and its
value the note, which is how the phone's screen list shows it.
- **The site's Skip Intro** (C23). The scan is smart focus's own
  (`PageFunctions.linkTargets`: drawn, on screen, not covered, not
  disabled; under a modal only the modal's) and changes nothing on the page
  (`PageScripts.pageControls`). A button or link is taken when its name
  (`linkName`: `aria-label`, text, title) is one of the kinds in any of the
  twelve languages, whatever the app's language, at most a countdown after
  it ("Skip Ad in 5", "Sonraki Bölüm 5 sn", "Werbung überspringen 5
  Sek."), at most 40 characters, case and accents ignored
  (`PageControl.kind(named:)`): Skip Intro, Skip Recap, Skip Ad, Next
  Episode, İntroyu Atla, Reklamı Atla, Sonraki Bölüm, Intro überspringen,
  Saltar anuncio, 下一集 and the rest of `PageWords/<lang>.json`
  ([localization.md](localization.md#words-matched-on-pages)). A bare
  "Skip" names no kind and is in no list. Only the site's own controls count: the main frame
  and its same-origin frames, and frames of the page's own site, every
  kind; a link to another site is an ad's click-through. Pressing the row
  scans again and clicks the control's middle as Select would, counted as
  the user's click (pop-ups, redirects, the native player). In the
  simulator (`/skip-controls`): Skip Intro, Sonraki Bölüm 5 sn and German
  Rückblick überspringen (in the English app, 2026-12-04) were offered, the
  other site's frame's Skip Ad, the link to another site and the heading
  were not, and the row pressed Skip Intro
  (`testPageMenuPressesTheSitesSkipIntro`).
- **A player in another site's frame** (C23, 2026-12-18). A film site
  embeds its player from another site, so its Skip Intro and Next Episode
  sit in a frame from another site, which until then was never asked: an
  ad's creative runs in such a frame too, with its own "Skip" that opens
  the ad. Now another site's frame counts when it holds the page's player
  (`PageControl.access`): a video with a source covering at least 40% of
  the frame's viewport that no ad name marks (`PageControlScan.holdsPlayer`,
  `looksLikeAdVideo`), in a frame at least 400 by 225 CSS pixels on the
  page, since a creative fills its own 300 by 250 frame with its video
  too. From such a frame only Skip Intro, Skip Recap and Next Episode are
  taken, never Skip Ad, and a link only to the page's site or the frame's.
  The scan follows frames inside frames, up to the six it asks
  (`linkFramesAsked`). A frame checks "on screen" in its own viewport
  only, so a control from any frame must also lie in the main frame's
  viewport (`PageControlScan.shows`): the first test page ran the player
  frame below the screen, and the press clicked nothing. The press is the same click at the control's middle:
  the click script finds a frame from another origin there, so with
  Trusted Clicks on (the default) WebKit enters the frame and clicks as the
  user, and with it off the click script runs in the frame
  ([Clicks](#clicks), [Trusted clicks](#trusted-clicks)); both count as the
  user's click as before. Looked at and not taken: asking the frame that
  reported media to the tab (`mediaFrames`), which counts a video ad's
  frame the same, and a player's own API (JW Player's `skipAd`, `next`),
  which only some players have and which a press on the page's button
  already reaches. In the simulator (`/skip-controls?framed=1`): the
  player frame's Skip Intro and Next Episode were offered, its Skip Ad and
  the small ad frame's Next Episode were not, and the row pressed Skip
  Intro (`testPageMenuPressesSkipIntroInAnotherSitesPlayerFrame`).
- **What stays open.** Zoom, Reader, Block Ads and Request Desktop
  Website keep the menu open with focus on the button; the rest close it
  (`BrowserAction.menuBehavior`, tested over every row). A change that
  needs a reload (blocking, the agent, Show Hidden Items) reloads the page
  when the menu closes, as the Play/Pause menu's do.
- **Where it opens.** On Zoom's larger, or on the button last pressed on
  the page menu if it adjusts, in the same tab on the same page (the
  fragment aside), at most five minutes ago (`MenuFocusMemory`,
  `MotionToken.pageMenuMemory`). A row that goes somewhere forgets it.
  Only the page menu remembers. Zoom's larger, not the level, is where it
  opens with nothing remembered: Select on the level resets the zoom, and
  a stray Select should not.
- **The Zoom row shows the page's own level** (`PageZoomLevel`): the
  site's zoom ("This Site"), Default Page Zoom ("Default", the level then
  dimmed) or the level the automatic fit drew this load at ("Fitted").
  Before, This Site read the site's zoom only and said "Default (175%)"
  over a page fitted to 100%.
- **Request Desktop Website** is checked while the site gets the desktop
  agent. Pressing it switches the site between the desktop agent and what
  Default gives; when Default is the desktop agent too (Settings' Request
  Websites As, Desktop out of the box), off asks as an iPhone, so the site
  serves its mobile page (`SiteSwitches.toggled(requestDesktop:fallback:)`).
  Until 2026-12-08 off asked as an Apple TV, whose agent is a Mac string
  too, so sites kept their desktop page
  ([bug](bugs/2026-12-07-request-desktop-off-stays-desktop.md)).
- **Pointer Mode** opens Smart Focus, Pointer and Click Only beside the
  menu, 8 points from its trailing edge (they overlapped it by 24 until stage
  6a), focus on the site's one; Back returns to the row. A choice equal
  to what Default gives (the profile's Pointer Mode, or a parent site's choice) is
  stored as Default (`SiteSwitches.chosen`). See This Site's Pointer Mode
  below for what it does to a page.
- **Dark** opens Default (naming what it gives), Off, On and Automatic
  beside the menu in the same way (owner, 2026-11-15; it was a switch
  that kept the menu open). The site's own choice is checked and has
  focus; choosing one stores exactly that, Default included, and closes
  the menu. The row names what the site's pages get and is checked while
  the page is dark. See [Dark Pages](#dark-pages).
- **Top and Bottom** share a row, each glyph in the menu's icon column after
  the checkmark column, as every row's is (a centred label put Top's 15
  points off it until stage 6a).
- **In a private tab** every row writes to `PrivateSession`, through
  `SiteSettingsModel`, and the menu's glass is the private grey
  (`chromeTintPrivate`).
- **The phone.** The phone's screen list lists the menu's buttons and
  presses them (in the simulator agent access, which takes the same
  path, read all of them and pressed Zoom, Dark, Pointer Mode and its
  choices); its Back closes the choices first, then the menu
  (`PanelDismissals`).

**Why not the system `Menu`.** Probed in the tvOS 27.2 simulator
(2026-11-14) with a SwiftUI `Menu` holding a `ControlGroup` (smaller,
level, larger), a `Toggle`, a menu-style `Picker` and buttons, with
`menuActionDismissBehavior(.disabled)`:

- tvOS draws the `ControlGroup` as one row, "Smaller / 175% / Larger",
  that opens a submenu of three rows. The styles that keep a group in one
  row (`.palette`, `.compactMenu`) are marked unavailable on tvOS in the
  27.2 SDK. A zoom step took two presses, and the submenu closed after
  each.
- With dismissal disabled the menu stayed open and its labels followed
  the state (175% became 150%), but a press inside a submenu went back to
  the parent row.
- There is no way to choose which row a system menu opens on, so it
  cannot open on the row last adjusted.
- Agent access, which reads and presses the screen the way the phone's
  screen list does (`AgentInspector`), could not open the menu
  (`not-pressed` on the `Menu` button) and listed none of its rows once
  it was open (`_UIContextMenuCell`s, no elements). The phone remote could
  not use it.

So the page menu is the app's own, on the system's glass, drawn as the
probe showed tvOS 27 draws a menu: a checkmark column, the symbol, the
name, a chevron for a row that opens more, a light platter on the focused
row (`FocusPlatter`, with an edge in Light) and a grey one on the row whose
choices are open beside it. It hangs from its button
(`ToolbarLayout.pageMenuLeading`), as Share hangs from its own
(`shareTrailing`). At the accessibility text sizes it is 860 points wide
(`PageMenu.width`), its rows take two lines and scroll inside the safe area,
and Pointer Mode's choices open on the side that has room
(`PageMenu.submenuLeading`).

### The sidebar

The sidebar (design stage 6b; DESIGN.md, The sidebar) is a glass panel on
the leading edge that lists the open tabs. `SidebarView` draws it; its rules
are `SidebarRows`, `SidebarWidth` and `TabMove` in BrowserCore, tested
there. Top to bottom: the profile row, the "N Tabs | Private N" switch, New
Tab ("New Private Tab" on the Private side), the tab rows, then Bookmarks,
History and Settings pinned at the bottom.

- **Beside the toolbar, not presented** (part B). Like the toolbar it is
  a hosting controller added to the browser's view, under the toolbar's,
  and shows while `ToolbarMachine`'s state is `expandedWithSidebar`: the
  Play/Pause cycle's third step, the toolbar's Sidebar button
  (`.sidebarButton`), and Left at the page's leading edge (`.leftAtEdge`:
  smart focus's Left that finds nothing that way, when the press or swipe
  began with the page at its leading edge, as Up at the top; or a Left
  arrow that would jump the page). The toolbar moves beside it
  (`SidebarWidth.toolbarBeside`: 1140 pt from x 700, a 616 pt field).
  Focus goes to the current
  tab's row once SwiftUI has laid the new view out; an update made before
  then put focus on the toolbar. The focus guard knows the sidebar as a
  layer (`FocusLayer.sidebar`). Back goes to the toolbar; Play/Pause, the
  browser's, ends the cycle; a tab chosen in it, or New Tab, is a page
  chosen and closes it. The page's media plays on under it.
  `-WBTestSidebar narrow` opens it at the narrow width, to compare.
- **Right closes it** (owner, 2026-11-15), as the TV app's sidebar does.
  To the right of the rows below the top one lies only the page, whose
  surface takes no focus under the raised toolbar, so the focus engine
  found nothing: focus stayed on the row, and a press went on to the page
  under the sidebar. A 2 pt strip now runs
  down the panel's trailing edge, past the rows, from the toolbar's foot
  to the screen's (`SidebarRightCatcher`, focusable only while the
  sidebar shows). Right from those rows reaches it, and the browser hands
  `.rightFromSidebar` to `ToolbarMachine`, which ends the cycle as
  Play/Pause does: the sidebar and the toolbar raised with it close and
  focus goes to the page, where the highlight was; on the start page the
  toolbar stays and focus goes to the shelves. The strip is the same
  device as the one under the toolbar that a swipe down reaches
  (`ToolbarDownCatcher`), and for the same reason: a touch-surface swipe
  goes to the focus engine and never to the browser's press handling, so
  only something focusable can answer it, for a press, a swipe and the
  iPhone's remote alike. The top row (the switch, or the profile row
  from the second profile on) sits on the toolbar's line, y 72 to 138,
  and its Right goes into the toolbar: the strip takes focus only while
  the focused row's middle lies below the toolbar's foot (y 150), so the
  focus engine never weighs the strip, 12 pt under that row's corner,
  against the toolbar. Under a profile row the switch (y 150 to 216) is a
  lower row, and its Right closes the sidebar. `SidebarTests` checks a
  tab row, the Private side's New Tab, the profile row and the switch
  under it; the switch as the top row needs a simulator with one
  profile, which the pool's are not.
  The highlight stays where it was for another reason too: an arrow
  pressed in the sidebar also reached the browser's own press handling,
  which walked the page's highlight under the sidebar (four Downs and
  three Ups moved it one item, simulator, 2026-11-15). While the sidebar
  is open the browser now leaves arrows and Page Up and Down to the focus
  engine.
- **Rows.** The profile row shows only from the second profile on, and for
  Guest, whose picture is the way back to a profile
  (`SidebarRows.showsProfile`). A side lists only its own tabs, in All
  Tabs' order (`TabOrder`), so a private title never shows on the normal
  side; an empty side shows New Tab alone. A tab row is 66 pt: the site's
  icon at 40 pt, the title on one line (the host without one, "Start
  Page" for an empty tab), and a glyph only while it loads or plays sound.
  A long title truncates: SwiftUI's `Text` has no marquee on tvOS.
- **Size.** The panel is 640 pt wide at x 40 and y 30, its content 560 pt
  from the 80 pt safe area; the narrow one is 490 and 410
  (`SidebarWidth`). The rows are the system's own list rows (`SystemRows`),
  66 pt high and 14 pt apart: the system draws the focus platter, a
  capsule, and the app only the resting content and the current tab's
  accent wash. A list row puts its content 20 pt inside it, so the lists
  sit 20 pt outside the content: rows are 600 pt from x 60, and every icon
  starts on the 80 pt safe area.
  With one profile eight tab rows fit above the pinned block, seven with
  the profile row; one cut off there says the list scrolls.
- **The switch** is All Tabs' `SegmentSwitch`, now on one capsule track
  (`surface-raised`, 66 pt) with each segment a 54 pt capsule inside it,
  and the hand before "Private". In the sidebar the segments share the
  width. Select picks a side; focus stays on the segment.
- **Focus** opens on the current tab's row, which carries the accent wash
  while focus is elsewhere, on the current tab's side
  (`SidebarRows.opening`); VoiceOver starts there too
  (`accessibilityDefaultFocus`). The tab rows are a lazy `List`, so with a
  long list the row was not built yet and focus fell back to the switch
  ([bug](bugs/2026-11-15-sidebar-focus-misses-far-current-tab.md)): the list
  scrolls to the current row first (`ScrollViewReader`), then focus moves to
  it, as All Tabs does; `SidebarTests` checks it with 20 tabs on both sides.
  A Left instead lands on the row nearest, by height, to where it came
  from (owner, 2026-11-16): the toolbar's control, a start page tile, the
  page's highlight or pointer, the PDF reader; on the switch, its selected
  segment. The
  browser finds the rows that take focus and show
  (`BrowserViewController.sidebarRow(nearestTo:)`, the rule in
  `SidebarEntry`) and makes that row its preferred focus for the one update
  that opens the sidebar, and the sidebar moves focus nowhere itself, so
  focus lands once. `SidebarTests` samples focus right after the press.
  After a close it goes
  to the row that took the tab's place, the last row when it was last, and
  New Tab when the side is empty (`SidebarRows.focusAfterClose`); the
  sidebar stays open.
- **The picture behind.** The focused tab's saved picture
  (`BrowserTab.snapshot`, kept across restarts for normal tabs:
  [`storage.md`](storage.md#tab-history)) shows large in the dimmed area,
  from x 700 to the trailing safe area, under where the toolbar will sit. The current tab
  shows none, since its page is the one under the sidebar, and a tab
  without a picture shows nothing there.
- **The held menu** on a tab row: Close Tab, Close Other Tabs, Move (with
  two tabs or more on the side), Add Bookmark (a normal tab with a page
  that is not a bookmark yet) and Show All Tabs. Move lifts the row: every
  other control stops taking focus, so Up and Down reach `onMoveCommand`
  and carry it one place (`TabMove`, `TabManager.move`), and Select or Back
  drops it where it is (owner, 2026-11-15; until then Back put it back where
  it was lifted). Play/Pause leaves it where it was carried and returns to
  the page. `-WBTestMove sidebar` lifts the current tab's row for
  `SidebarTests.testBackDropsACarriedRowWhereItIs`.
- **The phone and VoiceOver** get the held menu as accessibility actions in
  the same order, with Move as Move Up and Move Down: the phone's screen
  list presses a control and cannot press arrows on a screen
  ([`remote.md`](remote.md#the-screen-list)).
- **Bookmarks, History, Settings and the profile row** open their screen
  over the sidebar, which closes back to it; a page opened from Bookmarks
  or History is a page chosen, and the toolbar and the sidebar go.
- **The hint.** The first time the sidebar opens in a profile, a 6 s hint
  says "Hold Select to close a tab" (`TeachingHint.holdToCloseInSidebar`).
- **Checked in the tvOS 27.2 simulator** (2026-11-14, `axe` presses): the
  held menu opens on a row with Close Tab first; Close Tab kept the
  sidebar open with focus on the next row; Move carried a row two places
  down. A paired phone's session listed every row's items under it and
  its press of a row's Close Tab closed that tab, the sidebar still open.
  The first Select after a held menu closes is lost, in All Tabs too
  ([`2026-11-14-select-lost-after-held-menu.md`](bugs/2026-11-14-select-lost-after-held-menu.md)).
- **The glass is a layer behind the rows.** With `glassEffect` on the
  panel itself, its rows inside the glass, a held menu lifted the system's
  copy of a row and left the row drawn as well, so its title showed twice,
  a little apart. With rows the app drew itself and with the system's list
  rows alike; History's rows, on a solid backdrop, never did it. Drawn as a
  background shape (`Color.clear.glassEffect(…)`) with the rows above it,
  the held row is the system's one lifted copy.
- **The rows at the screen's top and bottom.** Two more things the
  simulator showed, whose cause is not known. With the window's safe area
  passed down, the profile row's list, stopping on the top of the safe
  area, was drawn dimmed; the sidebar's host takes no safe area
  (`safeAreaRegions = []`), since the view places everything from the
  screen's edges anyway. And the pinned block's list, ending on the bottom
  of the safe area, dimmed Settings and cut its focus platter off; its list
  now reaches 60 pt past Settings, over the safe area. Each fixed group of
  rows reaches 7 pt past its rows for the platter's lift.

### Dark Pages

Dark Pages darkens a light page with WebKit's colour filter, the way Apple
Mail darkens light mail (`DarkPagesStyle` in BrowserCore; chosen on
2026-11-16 over Dark Reader's dynamic theme and today's inversion, compared
in [`research/2026-11-16-dark-pages-alternatives.md`](research/2026-11-16-dark-pages-alternatives.md)):

- **The filter.** `-apple-color-filter: apple-invert-lightness()
  contrast(1.25)` on the root: WebKit inverts the lightness of every CSS
  colour as it paints and keeps its hue, so white becomes `#202020` and
  black text light, while pictures, video and canvases are painted as they
  are. WebKit parses the property only in a web view made with the private
  `-[WKWebViewConfiguration _setColorFilterEnabled:]` on
  (`WebKitColorFilterSwitch`), which every tab's web view gets; on tvOS
  27.2 `WKPreferences`' own switch is not enough.
- **Out of the page's reach.** The rule is a WebKit user style sheet
  (`_WKUserStyleSheet`, as the sites' rules are; [Hide an
  Element](#hide-an-element)) at the user level, in no element of the page.
  A second one, at the author level and with no specificity, gives the
  root a white background, black text and blue links where the page sets
  none: the filter leaves system colours alone, so the canvas's own white
  stayed white under light text (BBC News did). It sits in a cascade layer
  of its own, the first one, so a page that keeps its colours in a layer
  (`@layer base`) wins over it too. Its white is `#fffffe`, one step off
  white, so the test below can tell it from a page's own.
- **Which page.** Both apply only while the root carries
  `data-wb-dark="on"`. A script in the browser's isolated world sets it
  from document start on a page Dark Pages darkens (`PageAddOns`), so the
  page is never drawn light first; when the document is parsed it tests the
  page and turns the attribute to `own` for a page dark by itself, which is
  then left alone. A page is dark by itself when the first painted
  background of the body, the root, or the lowest element under the
  screen's centre that covers three quarters of the screen (a full-page
  wrapper over a transparent body) is darker than 40% luminance. The
  script fills a 1×1 canvas, which the page never sees, with the computed
  colour and reads the pixel back, so WebKit converts `oklch()`, `lab()`
  and `color(display-p3 …)` to sRGB; reading the first three numbers of
  the computed value as sRGB found every light `oklch()` background dark
  until 2026-12-08 (docs/bugs/2026-12-07-dark-pages-misreads-modern-colours.md).
  A wrapper that a script adds after the document is parsed is not seen:
  such a dark page is darkened, as before.
  The test reads the page as it is marked and writes the attribute only
  when the answer changes. The filter is inherited, so WebKit styles every
  element again each time it goes on or off; until 2026-12-23 the test took
  the attribute off to read and put it back, at `DOMContentLoaded` and
  again when the load finished
  (docs/bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md). A light
  page's attribute is now never touched after document start, and a dark
  page's once. A dark page that nothing had styled when it was parsed is
  styled with the filter and once more without; one that says it is dark
  (`color-scheme`, or the word `dark` in an attribute of the root or the
  body) is first read without the filter, so it is styled once. What it
  says never decides.
  `BrowserTab.applyDarkPages` sets or removes it on the page on screen,
  with no reload. The page can see the attribute, and so learn that Dark
  Pages is on, but not the rule; and since every web view parses
  `-apple-color-filter`, a page can tell this browser from Safari with
  `CSS.supports`.
- **Left alone.** Reader (a root showing `div[data-wb-reader]`) draws its own
  colours. Frames keep their colours, like pictures: only the main frame
  is darkened, as before. A dark logo drawn as a picture stays dark.
- **Find on Page** shows its matches with WebKit's find overlay
  ([Find on Page](#find-on-page)), a layer over the page that the filter
  does not reach: each match keeps the page's darkened colours, light text
  on dark, inside a white edge.
- **Without the filter** (a WebKit without the switch or user style
  sheets, or `-WBTestNoColorFilter`): the old inversion, from document
  start, in a `style` element of the page gated by the same attribute.
  Pictures, media, frames and inline styles with a picture (the
  `background:` shorthand too) are inverted back, also inside
  open shadow roots (a sweep at `DOMContentLoaded`, at the load and 1, 3
  and 6 s after it); a picture from a style sheet cannot be told apart and
  comes out as a negative.

It has three values (`DarkPages` in BrowserCore; owner, 2026-11-15):

- **Off** and **On**, as before.
- **Automatic**: the page is dark while the app is drawn Dark and normal
  while it is Light. The app follows the Apple TV's Appearance (Settings >
  General > Appearance), whose own Automatic is Light by day and Dark at
  night, so a site set to Automatic is dark at night. `-WBAppearance`
  picks the appearance for one launch (docs/testing.md).

Settings > General > Dark Pages is Off, On or Automatic, Off by default.
A site's own choice in Website Settings, the page menu's Dark or the
phone's Page tab is Default, Off, On or Automatic; Default follows
Settings or a parent site's choice (`SitePreferences.darkPages`).

The appearance is the window's (`BrowserSettings.appearance`, one for every
profile), set by `BrowserViewController` at launch and on each change of
its `userInterfaceStyle` trait. On a change, every open tab whose Dark
Pages is Automatic, private tabs included, adds or removes the inversion
at once, with no reload; the page menu, if open, reads it again. While the
app is in the background the window keeps its appearance
(`Theme.holdAppearance`), so the system's snapshots in the other one do
not switch pages; the switch comes as the app returns.

Stored values: Settings keeps the choice's name (`off`, `on`,
`automatic`); a site's record keeps it under `d`. A switch stored before
Automatic (`true` or `false`, in the defaults, a site's record, a backup
file or iCloud) reads as On or Off (`DarkPages(stored:)`,
`BackupSettings.Rule.darkPages`). The phone's protocol uses the same names
(`SiteSetting.dark`, the Settings description's `darkPages` choice).

### This Site

This Site is the full panel of a site's choices, called Website Settings
since stage 5: the page menu's last row opens it, and so does More… in
the menu's THIS SITE row (the menu's header button opened it until stage
5 and opens the page menu now). It holds everything that can differ for
one site, as Safari's Website Settings does (owner, 2026-11-07). It is a
list panel (DESIGN.md, Panels and Settings, 2026-11-14): the title
centred, the site's icon and host on the leading half, a 780 pt list on
the trailing half, and the focused row's explanation under the icon
(`WebsiteSettingsPanel`, its rows `SiteSettingsForm`). Its first rows are
the site's main choices: Block Ads & Trackers, Dark Pages, Request As,
Page Zoom and Fit to Width. They were a row of seven glass buttons until
the page menu took the quick changes; as rows they step with Left and
Right like the others. Page Zoom's list is Default, named for what the
page shows ("Default (175%)", or "Fitted (155%)" over a page the
automatic fit lowered), then `ZoomSteps.levels` (25, 33, 50, 67, 75, 80,
90, 100, 110, 120, 125, 150, 175, 200, 250, 300, 400, 500, 600, 700, 800
and 1000%; the menu's Zoom Out and Zoom In, the phone's and Settings'
Default Page Zoom use the same list), and a zoom of the site's own
between two levels as itself. Below: Page (Go to, Hide an Element,
Pointer Mode, Pop-ups, Autoplay), Reading (the four reading rows),
Privacy & Security (one row; selecting it unfolds Answer Cookie Banners,
Remove Tracking Parameters, JavaScript, Strict Security and Referrer
under it, and it says how many differ from Default) and Data (Show
Hidden Elements Again, Clear Site Data, Reset This Site). The five rows
first had a page of their own, but Menu there closed the whole panel
instead of going back (tvOS 27.2, the focus UI test), so they unfold in
place. Back in a choice row's list goes back one page; only the first
page closes the panel, as in Settings. A site is the host without `www.`
and covers its subdomains, as the per-site switches always have; a
subdomain's own choice wins over its site's, field by field. Default
follows Settings, or a parent site's own choice, and the row names what
that is ("Default (Off)"). Choice rows step with Left and Right like
Settings' (`ChoiceStep`); Select opens the list. Every control has an
identifier (`site.zoom`, `site.requestAs`, …). A choice is written at
once; the page reloads when the panel closes if one needs it, and every
open tab takes a new agent or Dark Pages then.

What each does:

- **Page and the main choices.** Go to and Fit to Width as before. Page
  Zoom writes the per-site zoom list (exact host, as the menu's Zoom In
  and Out write it) and zooms the page at once. Request As:
  Default, Apple TV, iPhone, iPad or Desktop. A site's choice beats
  Settings and the built-in exceptions (`SitePreferences.userAgent`), so
  YouTube can be asked for its desktop page. Dark Pages: Default, Off, On
  or Automatic ([Dark Pages](#dark-pages)); the menu's Dark sets the same
  choice (in a private tab, for private tabs only). Pointer Mode: Default (naming what
  Settings > Siri Remote > Pointer Mode, or a parent site, gives), Smart
  Focus, Pointer or Click Only (owner, 2026-11-13; Cursor and Scroll
  before). It stands in for the profile's Pointer Mode on the site's pages
  (`refreshSitePointer`: when the tab commits a page, when the tab is
  shown, when a choice changes); a new page leaves Drag mode alone. A held Select switches only the page on screen and
  writes nothing ([Smart focus](#smart-focus)); choosing in the page menu
  also undoes that switch. A record stored as "cursor" (Pointer before 2026-11-16) reads as Pointer
  once the suite's step has run, and as Default from an older backup or
  iCloud value ([`storage.md`](storage.md#migrations)); "scroll" reads as
  Default. Any choice whose value the app does not know reads as
  Default for that field alone, and a record that cannot be read is left
  out alone (`SitePreferences.init(from:)`, `SitePreferenceList`): before,
  one such value emptied every site's choices. Minimum Font Size, Text
  Size, Bolder Text and Hide Sticky Bars: Default or a choice of the
  site's own (see [Reading](#reading)); they change the page on screen
  when the panel closes, without a reload.
- **Content (Page, and Privacy & Security).** Hide an Element
  and Show Hidden Elements Again (in Data, dimmed with none), Block Ads
  and Trackers (the quick row; the same list as the header's switch),
  Answer Cookie Banners, Remove Tracking Parameters, then:
  - Autoplay: Allow or Block. There is no Settings value: the browser has
    always let media start by itself (`mediaTypesRequiringUserActionForPlayback`
    is 0), so Default and Allow are the same and the row offers Allow.
    WebKit's own switch is per configuration, fixed when the web view is
    made, and the browser's clicks are synthetic, so WebKit would refuse
    the user's clicks on a play button too. Block works in the app instead:
    the media state script already reports every element's `play` event
    from every frame, and a `play` with no click into the page and no
    media command (Now Playing, the native player's return) in the last
    3 s is paused at once in its frame (`AutoplayGuard`). The page may
    sound for a moment first. On `/audio?autoplay=1` in the simulator the
    page's `audio=playing` reports stopped with Block and came every 2 s
    without.
  - Pop-ups: Default (a window only right after a click, `PopupPolicy`),
    Block (no window, not even after a click: for sites that open an ad on
    every click) or Allow (windows without a click too). Allowed windows
    that came without a click open in background tabs: shown at once, each
    loaded and opened more, and `/popups` reached 221 tabs in 7 s in the
    simulator; in the background a tab makes no web view until it is
    shown, and the same page made 8 tabs in 10 s. AdGuard Popup Blocker
    keeps its own switch (Settings > General > Userscripts).
  - JavaScript: On or Off, through `WKWebpagePreferences.allowsContentJavaScript`
    for each navigation (`webView:decidePolicyForNavigationAction:preferences:decisionHandler:`,
    which WebKit calls instead of the plain one when the delegate has it;
    a subframe follows the page it is in). The app's own scripts still run:
    with it off, `/storage` sent no report while a page-world probe read
    the flag the browser's start script then set (before 2026-11-21).
    `WKWebpagePreferences` is in the bridge check;
    without it the row is dimmed.
  - Strict Security: Default (Off) or On. On loads the site's pages with
    `WKWebpagePreferences.securityRestrictionMode` 2 (lockdown), set for
    each main-frame navigation in the same delegate method; WebKit ignores
    it for subframes, which inherit the page's, and runs such pages in a
    separate `com.apple.WebKit.WebContent.EnhancedSecurity` process. In the
    simulator `/strict` reported WebAssembly, WebGL, `AudioContext`,
    `FileReader`, speech synthesis and `getGamepads` all present before and
    all absent after the reload. tvOS 26.4 API: without it the row is
    dimmed.
  - Referrer: Default (WebKit's policy: the full address within the origin,
    the origin alone across origins), Origin Only or None, through
    `WKWebpagePreferences.overrideReferrer` for each navigation of the
    site's pages (a subframe's value is the origin of what it loads). It
    sets the `Referer` of every load in the frame, the request for the page
    itself included, so the site's own server sees it too. None is an empty
    override, and WebKit then sends an empty `Referer` header: no way to
    leave the header out was found. It changes the header only:
    `document.referrer` still reads what WebKit's policy gives (on
    `/referrer-next` it read the previous page's full address, query
    included, with None set). A link to another site takes that site's
    choice, not this one's. In the simulator `/referrer?go=1` sent `''`
    for the page, its image, its `fetch` and the next page with None, and
    `http://127.0.0.1:8590/` with Origin Only. tvOS 27 API: without it the
    row is dimmed.
  - Per-site cookie blocking is left out: WebKit's cookie policy is per
    store, and a per-site version would need a compiled rule list of
    `block-cookies` actions per change with its own share of the defaults
    budget. Settings > Privacy > Block All Cookies covers the store-wide
    case (see [`privacy.md`](privacy.md#block-all-cookies)).
- **Data.** Clear Site Data asks first, then removes every data type of
  WebKit's records for the site, its parent domain and its subdomains
  (`fetchDataRecordsOfTypes:` and `removeDataOfTypes:forDataRecords:`;
  WebKit names a record by its registrable domain, so clearing
  news.example.com clears example.com's records too). A normal tab clears
  the persistent store and schedules a cookie backup, so the Keychain copy
  forgets the site too; a private tab clears only the private store. In
  the simulator `/storage` read both values empty after it. Reset This
  Site asks first, then removes every choice that applies to the site,
  parent sites' included, from every list (`WebsiteSettings.reset`), the
  block list rules turned off when the TV asked among them
  ([The advanced rule guard](#the-advanced-rule-guard)).

Over a private tab every choice works, Safari-style (owner, 2026-11-08).
Private tabs start from the site's saved choices; a change made there
goes to `PrivateSession` (`PrivateSiteChoices` in BrowserCore), in memory:
it wins over the saved choice in private tabs only, normal tabs never see
it, and nothing about it is written to `UserDefaults`, the store or the
log. A normal tab's change is still saved, and private tabs see it unless
they changed the same thing. This Site's record is copied whole for the
site the first time a private tab changes it, so a field set back to
Default there overrides a saved choice too; zoom, the three switches and
hidden elements (Hide an Element, Show Hidden Elements Again) work the
same way. Reset This Site in a private tab forgets only the private
changes for the site, and Clear Site Data clears only the private store.
Everything goes when the last private tab closes (`TabManager`, with the
private data store) or the app quits. Website Settings lists saved sites
only. The Page footer says changes last until the private tabs are
closed. No row stays dimmed: each applies per navigation or per page
(the agent, `WKWebpagePreferences` for JavaScript, Strict Security and
Referrer, page scripts, the content rule lists, the zoom script), and
none goes through a persisted WebKit object or a process-wide switch.

What the panel reads, dims and writes lives in `SiteSettingsModel`
(`Browser/Store`), which the phone remote's This Site sheet uses too
([`remote.md`](remote.md#this-site-on-the-phone)): the phone changes a choice
through the same writes, and the page reloads at once for a change that
needs it, as the panel does when it closes. The phone lists its rows
itself (`PhonePage`, `RemoteCommand.SiteSetting` and the panel's
`PhonePanel/src/Sheets.tsx`), in This Site's order with its section headings, the reading
rows included; Strict Security and Referrer are not on the phone yet.

On the Apple TV (tvOS 27.2, 2026-11-07, with the choices passed as a
launch argument so nothing was written): JavaScript and Clear Site Data
were enabled, so `WKWebpagePreferences` and the data records passed the
bridge check; `/storage` arrived with the iPhone agent and sent no report
with JavaScript off; Clear Site Data took the test site's session cookie
(the reload after Menu carried none); and Autoplay > Block paused
`/audio?autoplay=1` ("Paused media that started by itself" in the
diagnostics log, no `audio=playing` reports). Whether a click on a page's
play button still plays with Block is unchecked on the TV: a synthetic
click does not start that page's `<audio>` there even without Block (see
[Page media](#page-media)).

Settings > General > Website Settings lists every site with a choice of
its own in any list (This Site's record, zoom, blocking, cookie banners,
tracking parameters, site CSS and hidden elements;
`WebsiteSettingsIndex`; Strict Security and Referrer included), with
what each has, and opens the same sections
without the page (Go to, Fit to Width and Hide an Element dimmed). Long
press a site for Remove. Open tabs take a new agent or Dark Pages when
Settings closes; the rest applies from the next load.

### Favourite icons

A favourite's tile on the start page and in Bookmarks shows its site's
large icon, the one the site draws for home screens, instead of a favicon
on white (`FavoriteIconStore`, `WebAppManifest` in BrowserCore). When a
normal tab finishes loading a page on the origin of a bookmark, once per
site and launch, or when the page is made a favourite, a page script reads
the page's `<link rel="manifest">` and the declared icons (no private API:
WebKit's `_getApplicationManifestWithCompletionHandler:` would also do it).
The app fetches the manifest itself, through the site icons' session (no
cookies), and only from the page's own origin, at most 64 KB; an in-page
`fetch` would run into the page's `connect-src` policy. The icon is the
manifest's best square one of at least 192 pixels ("any" before
"maskable"), else the page's Apple touch icon, else another raster icon of
at least 120; SVG and monochrome icons are skipped. Within each kind the
smallest at or above 256 pixels wins, since that is what is kept. It is
fetched through FaviconStore's path, redrawn at most 256 pixels square and
stored in `Caches/FavoriteIcons` under its hash. Every bookmark on that
origin keeps the file name, the manifest's `theme_color` (drawn behind an
icon with transparent parts) and its short name (else its name), which the
tile shows instead of the page title; budget and sizes in
[`storage.md`](storage.md#the-keep-suites-shares). Nothing changes when the
site has neither a manifest icon nor a touch icon. A private tab never
reads or fetches any of it. In the simulator, favouriting `/manifest`
fetched the manifest and its 512-pixel "any" icon (not the 192 maskable
one, the 48 one, the SVG or the 180 touch icon) and the start page showed
the green icon full size, named "WB Test". WebKit fetched the manifest on
its own as well, with the page's referrer.

## Website data

Normal tabs share one persistent store, `WebsiteData.persistentStore`. On
the Apple TV (tvOS 27.2) WebKit's default store kept localStorage and
IndexedDB in memory only: no `Library/WebKit` folder appeared, and test page
`/storage` found both empty after a kill and relaunch, even a minute after
writing them. Cookies survived. So the app makes each profile's store with
the private `-[_WKWebsiteDataStoreConfiguration initWithDirectory:]` on
`Caches/Profiles/<id>/WebKit` and `-[WKWebsiteDataStore
_initWithConfiguration:]`, its site storage in `WebKit/WebsiteData` there
(general storage in `Default`, the old LocalStorage, IndexedDB and service
worker folders beside it) and its HTTP and Cache API caches in
`WebKit/NetworkCache` and `WebKit/CacheStorage`. `initWithDirectory:` puts
every other folder WebKit keeps for a store (HSTS hosts, HTTP/3 hints,
tracking prevention's database, media keys, the media device id salts…)
in that folder too. The plain `init` gives each of them WebKit's default
folder, the same for every store, and creates those folders: until
2026-11-12 every profile shared its HSTS hosts and HTTP/3 hints that way
([`bugs/2026-11-12-profiles-share-webkit-folders.md`](bugs/2026-11-12-profiles-share-webkit-folders.md)).
Before the store is made, the app reads each folder back from the
configuration and makes no store with one outside the profile's folder
(`StoreFolders` in BrowserCore); the profile's normal tabs then stay
closed. With those folders under `Library/WebKit/WebsiteData`
WebKit wrote nothing and the data was gone after a relaunch; in Caches the
probe read both values back after a kill 2 s after writing them. Cookies
stay in `Library/Cookies`, where WebKit keeps them for the app: a signed-in
test site stayed signed in across a relaunch with the new store. Without the
private API, the default profile's normal tabs use the default store and a
`storage` line says so; other profiles' normal tabs stay closed. A normal
tab never falls back to the default store on its own: with no store for its
profile it gets no web view. The cookie backup and Clear Cookies & Website
Data use the same store.

Private tabs use one shared `nonPersistentDataStore`
(`Browser/Engine/WebsiteData.swift`, from our own earlier tvOS browser work):

- The store goes on the configuration before the web view exists, and every
  private web view shares it, so a sign-in carries from one private tab to the
  next.
- When the last private tab closes, the app drops the store. The next
  private tab starts empty. A suspended private tab loses only its web view;
  the store stays for it.
- It fails closed. If WebKit has no non-persistent store, the configuration
  cannot take one, or the new web view reports a persistent store, the tab gets
  no web view and shows a message.
- A tab is private from the moment it opens and stays so; links it opens in
  a new tab are private too.

Clear Cookies & Website Data removes every data type from the persistent store
through `WKWebsiteDataStore`, empties the site icon cache and resets the app's
own sessions. Every type means `allWebsiteDataTypes` and four private
ones, the HSTS hosts, the HTTP/3 hints, tracking prevention's records and
Private Click Measurement's, each only when this WebKit has it
([`privacy.md`](privacy.md#what-stays-on-the-tv); Clear Site Data takes
them too). It leaves the private store alone. The app keeps no copy of
cookies in `UserDefaults`.

Clear Cache (Settings > Privacy, after Nebula's) asks first, then removes
only WebKit's caches from the persistent store (`WebsiteCaches`: the disk
and memory caches, the offline application cache and the Cache API's
storage) and the app's own `URLCache`, and reloads the page on screen in a
normal tab. Cookies, local storage, IndexedDB, session storage, service
workers and the Keychain copy of the cookies stay, so sites stay signed
in. Nebula's version removes every type except cookies, which signs out of
sites that keep their session in local storage.
[`privacy.md`](privacy.md) lists every request the
app makes outside WebKit and what a private tab changes.

## Content blocking

### The lists

The app bundles six compiled-list inputs, built by
`scripts/blocklists/build.sh` (see [`testing.md`](testing.md#block-lists))
from the default lists the owner chose:

| Group | Lists | WebKit rules | JSON | Advanced rules |
| --- | --- | --- | --- | --- |
| `ads` | uBlock filters (with its 10 `!#include` files), uBlock quick fixes, EasyList, AdGuard Turkish, AdGuard Mobile Ads, AdGuard Base, uBlock Unbreak | 117,654 | 16.2 MB | 22,740 (2.7 MB) |
| `privacy` | EasyPrivacy, uBlock privacy, Peter Lowe's list, uBlock Unbreak | 62,355 | 6.6 MB | 785 |
| `privacy-2` | AdGuard Tracking Protection, uBlock Unbreak | 114,558 | 12.2 MB | 966 |
| `badware` | uBlock badware risks, malware-filter's URLhaus (online hosts) and phishing lists, uBlock Unbreak | 72,566 | 9.1 MB | 439 |
| `annoyances` | AdGuard Social Media, EasyList Cookie List, uBlock Unbreak | 19,400 | 3.5 MB | 3,970 (0.4 MB) |
| `hosts` | AdGuard DNS filter without the hosts the other groups block, uBlock Unbreak | 33,940 | 3.5 MB | 414 |

AdGuard Base, Tracking Protection and Social Media are AdGuard's
Safari-optimized builds. Base fits the `ads` group, so its exceptions sit
with its own rules and with the uBlock and EasyList rules beside it.
Tracking Protection (113,126 rules alone) does not fit next to EasyPrivacy
and continues in `privacy-2`, its exceptions with it. The EasyList Cookie
List hides cookie notices that have nothing to reject, such as NTV's
"OKUDUM" bar, and blocks some banner scripts; it has no scriptlets, so it
accepts nothing. AdGuard's Cookie Notices filter was not used: 2,781 of its
rules are scriptlets that click banner buttons or write consent cookies.

Measured 2026-11-07 with SafariConverterLib v4.3.1 for Safari 26, the
`badware` row on 2026-12-17 with v4.3.3, when malware-filter's two lists
joined it behind Block Malware & Phishing Sites
([Choosing lists](#choosing-lists)). The
converter is vendored in `Vendor/SafariConverterLib` and linked into both
the builder and the app (`SafariListConverter` in BrowserBlocking), so a
group converted on the TV equals the bundled one for the same text. What
WebKit's rules cannot express (scriptlets, extended CSS, cosmetic CSS with
styles) comes out as advanced rules, which the app applies itself
([Advanced rules](#advanced-rules)), the `$removeparam` rules for pages
among them ([The lists' `$removeparam` rules](#the-lists-removeparam-rules));
what neither can (HTML filtering, raw JavaScript), about 3,600 source rules,
is dropped. So are the `$redirect=` and `$redirect-rule=` rules: tvOS has no
way to answer a request with a stand-in, and read as plain blocks they would
add little and stop some players
([measured](research/2026-12-22-removeparam-and-redirect.md#redirect-rules)).

Before conversion, `ConverterInput` drops three shapes of line that crash
the converter or its engine ([audit](audits/2026-11-07-safariconverterlib.md)),
`Badfilter` applies `$badfilter` rules itself, since the converter's own
matching ignores the party options and cancelled uBlock Unbreak's
`||ads.pinterest.com^$3p` with the `||ads.pinterest.com^$badfilter` meant
for Peter Lowe's rule (audit finding 15), and `ScriptletTrust` drops `trusted-` scriptlets from every list its
publisher does not vouch for (uBlock Origin's own lists and AdGuard's
lists of full trust are vouched for; a list added by address is, once the
TV's question was answered Allow,
[below](#trusted-rules-from-a-list-added-by-address)). It judges a rule by
the scriptlet it calls once converted, read with the converter's own code
([below](#trusted-rules-from-a-list-added-by-address)). Conversion runs on a thread with a
64 MB stack, since the engine's tries recurse once per character.

`ConverterInput.hidingRule` also routes the hiding rules WebKit cannot
parse. WebKit drops a JSON hiding rule whose selector list does not parse,
and the converter joins up to 250 selectors of the same sites into one, so
one bad selector took the others with it: 520 valid selectors on the
2026-11-08 lists ([`2026-11-08-hiding-rule-parse-failure.md`](bugs/2026-11-08-hiding-rule-parse-failure.md)). A rule with an Extended CSS
operator anywhere in its selector (`div:has(span:matches-css-before(…))`)
or a `:has()` inside a `:has()` gets the Extended CSS marker and becomes an
advanced rule; EasyList's `##selector { style }` becomes a CSS rule, as uBO
reads it; a rule with an operator only uBO has (`:remove-attr()`,
`:others()`, `:matches-path()` and others) or uBO's HTML filtering
(`##^script…`) is dropped, since neither WebKit nor Extended CSS can apply
it.

A `$popup` rule blocks a window or the page itself, never a frame, unless it
also names `$document` or `$subdocument`: the converter gives it WebKit's
`top-frame` load context, a local change
([bug](bugs/2027-01-02-popup-rules-block-frames.md)). With `third-party` or
`domain=` it does nothing, since a window's page is its own site to WebKit;
[the pop-up guard](#pop-ups-and-tab-unders) judges those windows.

What the whole pipeline makes of each rule is checked against uBO's and
AdGuard's own reading by `mise run rule-compare`
([`testing.md`](testing.md#comparing-the-conversion-with-ubos-and-adguards-reading)):
scriptlet names and arguments, cosmetic selectors, domains and network
options, and every JSON hiding selector against WebKit's own parser. Its
baseline lists the differences still open.

Three WebKit rules decide the grouping (`BlocklistGrouping` in
BrowserCore):

- A compiled list holds at most 150,000 rules.
- An `ignore-previous-rules` exception applies only to the rules before it
  in the same list, and the converter also drops a rule that an exception
  in the same input overrides. So uBlock's own fixes must sit next to the
  EasyList rules they fix: lists of a kind share one group, and the
  exception-only Unbreak list joins every group.
- A trigger takes one of `if-domain`, `unless-domain`, `if-top-url` or
  `if-frame-url`. The converter handles that.

AdGuard's DNS filter (190,000 host rules) and Mobile Ads filter joined the
defaults for the hosts browser lists miss (OEM telemetry, app ad networks;
see [Measured](#measured)). The DNS filter alone is past the limit, so its
`hosts` group comes last and drops every plain `||host^` rule another group
already blocks outright (`HostPruning`). With AdGuard Tracking Protection
on, 158,000 go and about 34,000 rules stay (117,405 before it). A host that
any exception in the other group names stays, since that exception may leave
it unblocked for some loads there. The build prunes against the other
lists with their includes, the TV against its cached list text, which only
changes how many duplicates go. The lists a hosts group is pruned against
are part of what the group is (`BlocklistGroup.prunedAgainst`): with a list
of another group turned off, the TV converts the hosts group again, pruned
against the lists still on, fetching first any of them it has not cached
(a list whose group came bundled). Before 2026-11-08 it kept the JSON pruned
against the list that was off, and hosts that only that list and the DNS
filter named went unblocked ([`2026-11-08-hosts-group-pruned.md`](bugs/2026-11-08-hosts-group-pruned.md)).

A group past 150,000 rules continues in `ads-2` and so on, with Unbreak
again; a single list larger than that gets a group of its own, and
Settings warns that rules past the limit are left out. Kinds map to groups
as ads, regional and other to `ads`; privacy to `privacy`; malware to
`badware`; annoyances and social widgets to `annoyances`; the DNS filter
names `hosts` itself.

uBlock's lists use its preprocessor. The builder and the app read it the
same way (`FilterListText`): `!#include` pulls in a file from the same
folder or one below it on the same server (never `..`, an absolute path or
a `%`), at most two levels deep, and a list whose include fails is not used
at all; `!#if` keeps the branches that are on when only `env_safari` is
true. A list may be nothing but includes: Web Annoyances Ultralist is
eight `!#include filters/….txt` lines.
Without the includes, uBlock filters had 6,072 rules instead of 23,539.

### Compiling once

Each group compiles under `wb-blocklist-<group>-<first 8 bytes of the
SHA-256 of its JSON>` (`RuleListIdentifier`), after Eugene Zimin's
AppleTVBrowser fork. For a bundled group the digest comes from
`blocklist-manifest.json`, so a warm launch never reads the JSON. At launch
`ContentBlocker`:

1. deletes what a compile cut short left behind: in the store's folder every
   file not named `ContentRuleList-<identifier>`, and in `tmp` every file
   starting with `ContentRuleList`;
2. attaches, for each group whose new name the store does not have, the
   list the last run used for that group: the newest `wb-blocklist-<group>-…`
   in the store (`BlocklistPlan.previousLists`). Pages are blocked by the
   old rules from the first load while the new list compiles;
3. for each group, looks the name up (`lookUpContentRuleListForIdentifier:`)
   and compiles only on a miss, one group at a time, with the JSON read off
   the main thread and checked against its digest. Groups with nothing
   attached go first, smallest first (`BlocklistPlan.compileOrder`), so a
   first install blocks something within a second or two instead of after
   the largest group;
4. hands each list to live web views as it arrives
   (`contentBlockerDidChange`); a web view adds new lists before it removes
   old ones, so a swapped list leaves no gap. Open pages are not reloaded:
   their next loads, and the current tab's next page, use the new list;
5. removes our names that no profile uses from the store
   (`getAvailableContentRuleListIdentifiers:` and
   `removeContentRuleListForIdentifier:`; see
   [Block lists and profiles](#block-lists-and-profiles)), the old single
   list `wb-block-list` included, once every group is done, and never
   touches a name that is not ours. A group whose new JSON failed to compile
   keeps its old list attached and in the store.

The old names leave the store only in step 5, so an app that ends in the
middle (a relaunch, a crash) finds them again at its next launch: the
groups it finished come from the store by their new names, the rest from
their old lists, and the compiles start again. WebKit does not resume a
compile cut short; step 1 deletes its temporary file.

An update runs inside a background task (`beginBackgroundTask`), so the
compiles go on for a while after the app leaves the front: in the
simulator, four of six groups compiled in the 30 s or so after Settings
was opened over the app. tvOS then suspends the app, and the compile stops
until the app is back. The log's compile time leaves out the time the app
was suspended, found from gaps of 3 s or more in a 100 ms sampling timer
(`SuspendedTime`), and says so: `compiled <n> rules in <s> s running
(<t> s in all, the app was suspended for the rest)`. With the process
stopped for 30 s in the simulator (`kill -STOP`), privacy-2 logged 4.9 s
running of 35.0 s. Each line also gives the app's footprint before and at
most during the compile, from the same timer.

WebKit runs every compile of a process on one queue. Measured on a Mac
(`WKContentRuleListStore`, the six groups of 2026-11-08): one after another
16.1 s; all six at once 14.0 s; all six at once through six store objects
14.6 s, with each finishing only after the one before it. So the app keeps
compiling one at a time; the order decides when protection arrives, not
how long the whole takes. Splitting a group would not help either: the
compile time grows roughly in proportion to the rules (ads 118,000 rules
5.0 s, privacy-2 115,000 rules 3.8 s, privacy 62,000 rules 2.0 s on the
Mac), the pieces would still compile one after another, and an
`ignore-previous-rules` exception reaches only the rules of its own list.

The three cache selectors form their own protocol,
`WebKitContentRuleListCache`, checked by `BridgeCheck` as an optional part:
without them every launch compiles, as before.

On the Apple TV (tvOS 27.2) the first launch compiled ads in 7.1 s, privacy
in 3.7 s and badware in 0.8 s, and the store then held 48.3, 25 and 3.8 MB.
The next launch found all three by name within the launch second. While
they compile, the first page loads unblocked: after an install or a purge
of Caches, the first 12 s or so of browsing went without blocking (now the
smallest group comes first; see below). The app's
memory footprint went from 9 to 16 MB during the cold compile and from 9 to
10 MB on a warm launch (`memory` lines in the diagnostics log). The web
content processes' memory was not measured: `devicectl` reports no memory
and `xctrace` did not attach to the TV.

With the six groups of 2026-11-07 (354,116 rules), a cold start compiled
ads in 9.9 s, privacy 3.8 s, privacy-2 7.2 s, badware 0.8 s, annoyances
4.1 s and hosts 1.7 s: 27.5 s in all, 28 s from launch to "Block lists
ready" (four groups took 19.7 s before). The footprint went from 16 to
26 MB during the compiles and to 41 MB once the advanced-rules engine was
built (26,896 rules, 4.8 s). The next launch found all six by name within
the launch second, at 17 MB, and loaded the advanced rules in 0.1 s.

On 2026-11-08 a new build on the TV logged `ads: compiled 117992 rules in
482.5 s`: the app had been suspended in the background for 468 s of it,
and nothing was attached meanwhile, though the six old lists were in the
store ([`2026-11-08-ads-after-new-build.md`](bugs/2026-11-08-ads-after-new-build.md)). Measured since in the simulator
(`WebBrowser-Testbed-BL`, Release, the six groups of 2026-11-07 and then
of 2026-11-08; the log has whole seconds):

| | Before | After |
| --- | --- | --- |
| Install with new lists, old ones in the store: first list attached | 7 s (ads compiled) | within 1 s (the six old lists) |
| The same, all new lists in | 19 s | 19 s |
| First install, nothing in the store: first list attached | 10 s (ads, 117,679 rules) | 2 s (badware), hosts by 6 s, privacy by 8 s |
| The same, all in | 23 s | 20 s |
| Relaunch 6 s into a change | the compiles start over, nothing attached | three groups from the store, three old lists, no gap |

The app's footprint peaked at 290 to 395 MB during the ads compile in
the simulator (the compiler works in the app's process; a Mac process
compiling the same JSON peaked at 264 MB), and fell back to 58 to 113 MB
after. The TV's footprint during a compile is still to be read from its
log lines.

The compiled lists live in a store at `Library/Caches/ContentRuleLists`
(`storeWithURL:`), not in WebKit's default store. On the Apple TV the
default store fails every compile with `WKErrorDomain` 6, "Unspecified
error during compile", while the simulator compiles there without
complaint. WebKit's processes cannot write under `Library` on the TV; site
storage hit the same wall ([`storage.md`](storage.md)).

`WKContentRuleListStore` is not in the tvOS SDK. If the run-time lookup
fails, there is no blocking and no fallback: the switch is disabled and
Settings says so.

### Choosing lists

Settings > General > Ad Blocking has the global switch and the lists;
Settings > Advanced shows the compiled groups with
their rule counts and this TV's compile times, and a switch for every list
(all three the active profile's: see
[Block lists and profiles](#block-lists-and-profiles))
in uBlock Origin's `assets.json` and AdGuard's Safari `filters.json`,
grouped by kind (`BlocklistCatalog`). The owner's seventeen lists are on by
default and exist even without a catalog. A list both catalogs name appears
once: uBlock's copy of an AdGuard list gives way to AdGuard's Safari build,
and the same address in both catalogs keeps uBlock's entry. The app bundles
both catalogs and fetches them again every 7 days. The page also has My
Filters, the owner's own rules ([My Filters](#my-filters)), and an Added by
Address section for lists added by their address
([Lists added by address](#lists-added-by-address)).

Each group uses, in order: JSON converted on the TV from exactly its lists,
the bundled JSON built from exactly its lists, or the bundled group of the
same name (`BlocklistPlan`). Turning a list on or off compiles at once from
the closest of those and starts a refresh, which converts the group's new
set of lists on the TV and swaps it in; Settings shows "Converting Ads (1
of 1)…" meanwhile, and until then a list switched off keeps blocking. On
the TV, turning uBlock quick fixes off converted the ads group in 3.8 s
(app footprint 55 MB, at most 127 MB), compiled it in 6.7 s and rebuilt the
advanced rules in 2.3 s; turning it back on went back to the bundled group
(compiled again in 6.6 s, since the swap had removed it from the store). A
group whose lists are all off goes at once.

#### Block Malware & Phishing Sites

Under Block Ads & Trackers, one switch turns three lists on or off
together: uBlock filters – Badware risks, malware-filter's Online
Malicious URL Blocklist and its Phishing URL Blocklist (`UnsafeSites`;
the comparison of lists is in
[`2026-12-17-malware-phishing-lists.md`](research/2026-12-17-malware-phishing-lists.md)).
All three are defaults, so it starts on. It stores nothing of its own:
it shows on when every one of its lists is on, and pressing it sets each
list's choice (`BlocklistChoices.setBlocksUnsafeSites`), one change and one
compile, as one list's switch does. A list turned off by hand below shows
the switch off; pressing it then turns all three on. No other list
changes, CERT Polska's and the other Malware and Scams lists included.
The phone remote shows the switch in its Ad Blocking section
(`SettingID.blockUnsafeSites`, the one id `BrowserSettings` does not store).

The two malware-filter lists keep uBlock's ids (`urlhaus-1`,
`curben-phishing`), so a profile that had turned either on keeps that
choice, but come from fixed addresses, as EasyList's does. uBlock's
catalog points URLhaus at a 25 MB build of full addresses, past the 10 MB
cap, so turning it on only ever logged a failed fetch; ours is the build
of the 2,162 hosts that are malicious whole. uBlock's phishing build writes bare host
names, which the converter turns into text matched anywhere in an address;
ours is the AdGuard build, `||host^$all`, anchored on the host.

### Refreshing

At launch and whenever the app comes back to the front, `BlocklistLibrary`
fetches what is past its interval: a list's own `! Expires:` line (kept
between 1 hour and 14 days), else the catalog's interval, else 4 days;
7 days for the catalogs. A list of Block Malware & Phishing Sites with no
`Expires` line is fetched daily (`UnsafeSites.refreshInterval`, as its
`updateInterval`), since phishing sites come and go within days; the
three say 5 days, 12 hours and 12 hours today, so their own lines
decide. The phishing list's 12 hours make the `badware` group convert
and compile again up to twice a day. A list never fetched on the TV counts from the
build that bundled it. After a failed fetch the next try waits an hour.
Requests go over the app's ephemeral session with `If-None-Match` and
`If-Modified-Since` when a cached copy exists, and refuse bodies over
10 MB (lists) or 1 MB (catalogs), HTML, and text without rules. Any
failure keeps the last good copy (`BlocklistRefresh`). The launch argument
`-WBBlocklistExpiry <seconds>` shortens every interval: with `1`, the TV
fetched both catalogs into `Caches/Blocklists`.

While the system prefers reduced resource usage
([Doing less when the system asks](#doing-less-when-the-system-asks)), a
refresh still fetches, but a group with new text is not converted: its
lists stay in `unconvertedLists`, the log says `Block list groups to
convert left for later: the system prefers reduced resource usage
(privacy)`, and the conversion runs when the preference ends or at the next
refresh without it. A fetch refused because the server offers only TLS 1.0
or 1.1 names that ([Our own downloads and TLS
1.2](#our-own-downloads-and-tls-12)).

Lists refresh the same way. Each due list's text is kept in
`Caches/Blocklists/lists`; a group is converted again when it has a list
with new text, or when nothing (converted here or bundled) was built from
exactly its lists. A list whose new text did not convert stays marked
(`BlocklistChoices.unconvertedLists`) until a conversion takes it in. The
JSON and advanced rules go to `Caches/Blocklists/groups` under the group's
identifier, the list compiles under its new name, live web views add it
before they drop the old one, and only then does the old name leave the
store. Any failure keeps the last good JSON, and the bundled one below it.
One list that cannot be read holds back its whole group, the other new
lists in it included, so every way a conversion stops is a
`ConversionFailure` (`GroupConversion`): the log gets `Block list group
<name> was not converted (<step>): <reason>; it keeps its last good JSON`,
and Settings > Advanced shows the same reason under the compiled lists
until the group converts. The log also says which groups a refresh picked
and why (`Block list groups to convert: annoyances (no JSON made from
exactly its lists; new text in adguard-122)`), when each conversion starts
(`Converting block list group annoyances: lists …; 4568 KB of filters`),
and when the app leaves the front in the middle of one, so a stall reads
as a start with no end. A failed fetch names its reason (`HTTP 404`,
`URL error -1001 (…)`, `not a filter list (41 bytes)`).
The index of converted groups is named after the converter's output format
(`SafariListConverter.outputFormat`), so an app with another converter does
not use groups an older one made.

Forced with `-WBBlocklistExpiry 1` on the Apple TV 4K (2nd generation),
from an empty cache: fetching the nine lists took 0.1 to 0.3 s each once
they downloaded to a file (reading the response one byte at a time had
taken 39 s for EasyList), converting took 4.0 s for ads (footprint 26 MB,
at most 100 MB), 1.7 s for privacy (at most 63 MB) and 0.4 s for badware,
and compiling 6.7, 3.7 and 0.8 s; the log then shows "Removed old block
list" for the three old names. A second forced refresh got 304s for
everything but EasyPrivacy, converted and compiled only privacy, and kept
the old privacy list attached until the new one was in. The fetch of a
group's `!#include` files happens again at each conversion, about 40 s of
the first refresh.

`BGAppRefreshTask` exists on tvOS (BackgroundTasks, tvOS 13 and later) but
is not wired: a conversion takes seconds and up to 130 MB, more than a
background task gets, and a task the system ends mid-conversion starts
over. Refreshing runs at launch, on coming back to the front, and when a
list is turned on or off.

#### Which network lane a refresh uses

A refresh the app starts by itself (at launch, on coming back to the front,
when a profile opens, when the system's reduced-resource preference ends)
has no one waiting for it, and it downloads megabytes at the moment the
owner starts a page. Its requests are sent with
`networkServiceType = .background` (`BlocklistLibrary.fetch`), so they give
way to the page. A refresh the owner starts (turning a list on or off, or
adding, removing or switching a list added by address, from Settings or the
phone) keeps the default lane: `refreshIfDue(startedBy: .owner)`. `RefreshLane`
in BrowserCore decides it, and its tests cover each case: refreshes do not
overlap, so an owner's request that joins a running refresh lifts the rest of
that run to the default lane, and the next run starts in the background again.
The lane is set on each request, not on the session, because one session
serves both kinds and a request's own value takes precedence over the
session's. Not measured on the TV: the effect shows only while a page loads
during a refresh.

### Block lists and profiles

Which lists are on, Block Ads & Trackers and the sites with blocking off
are each profile's own (owner, 2026-11-08: "someone wants it off"); the
fetched lists and everything made from them are the device's, because one
compiled set is 77 MB in Caches and minutes of compiling on the TV:

| What | Kept | Where |
| --- | --- | --- |
| Which lists are on | per profile | `blocking.lists` in the profile's suite; Guest's are the app's defaults, in memory |
| My Filters, lists added by address | per profile | `blocking.myFilters`, `blocking.customLists` in the profile's suite ([My Filters](#my-filters)) |
| Block Ads & Trackers, sites with blocking off | per profile | the profile's settings, `blocking.offSites` |
| Catalogs, raw lists, validators, compile times | the device | `Caches/Blocklists`, `blocking.listState` in the standard suite |
| Converted groups, compiled lists, advanced-rule engines | the device, shared by content | `Caches/Blocklists/groups`, `Caches/ContentRuleLists`, `Caches/Blocklists/advanced` |

A profile's groups follow from its choices alone (`BlocklistGrouping`), and
a group's JSON is the one made from exactly what the group is: its name,
its lists and, for the hosts group, the lists it is pruned against
(`GroupSource.matches`). The compiled list is named after the JSON's digest
(`RuleListIdentifier`), so two profiles with the same choices want the same
names and share them, and different choices make different JSON and
different names. A refresh fetches every list any profile has on and
converts every group any profile wants, but compiles only the active
profile's: another profile's new groups compile when it is opened, and only
when no profile has compiled them by then.

`BlocklistSharing.plan` in BrowserCore decides what stays in the store,
from each profile's plan and what the store has:

- **compile**: the active profile's groups the store has no candidate for;
- **keep**: for every profile, active or not, the first candidate of each
  group the store has; the lists attached now (one may cover a compile);
  and an inactive profile's own old list for a group whose new JSON it has
  not compiled yet, which it gets back first when it is opened again (the
  [swap rule](#compiling-once) per profile; another profile's list of the
  same name stands in only when there is none);
- **remove**: every other name of ours.

It runs at the end of every update, after a list is turned on or off, and
after a profile is deleted (`BlocklistLibrary.profileDeleted`); a profile
with blocking off still keeps its lists, so turning it on compiles nothing.
Converted groups no profile wants leave `Caches/Blocklists/groups` at the
end of each refresh and after a delete.

Opening a profile (`ProfileContext.activate` calls
`BlocklistLibrary.reloadForProfile`) reads its choices and attaches its
groups: a lookup by name for every group another profile compiled, a
compile for the rest. Opening a profile with other choices also stops the
old profile's update after the compile WebKit is running, detaches the old
profile's lists that are not the new profile's (its own old list, if the
store has one, covers a group that compiles), and replaces the advanced-rule
engine at once (next section).

### Advanced rules

Scriptlets and extended CSS are how uBlock's lists block YouTube's ads:
`json-prune` and `set-constant` remove `adPlacements` and `playerAds` from
the player response before the page reads it. No content rule can do that.

The converter writes each group's advanced rules next to its JSON
(`blocklist-<group>-advanced.txt` in the bundle, `<identifier>.advanced.txt`
in Caches, digests in the manifest and the index). `AdvancedBlocker` keeps
one SafariConverterLib `FilterEngine` over the advanced rules of the
groups compiled now (13,855 rules today, the Unbreak list's copies counted
once), rebuilt when they change, the old engine serving until the new one is
ready. Building takes 2.3 to 3.5 s on the TV; the engine's files are then
saved with their SHA-256 (`Caches/Blocklists/advanced`), and the next launch
loads them in 0.17 s. The engine reads its files with unchecked pointers, so
a file that does not match its checksum is rebuilt, never read.

The files are named after a digest of the groups' advanced-rule digests, in
order (`BlocklistSharing.engineKey`), so profiles with the same choices
share an engine, and every profile's engine stays until no profile uses it.
One engine over the union of every profile's lists would not do: a profile
that turned a list off would still get its scriptlets. When a profile with
other choices is opened, the old profile's engine stops at once and the new
one is loaded (or built) from the JSON its groups will use, without waiting
for any compile; pages loaded in that fraction of a second get no advanced
rules rather than another profile's.

At each main-frame navigation, when WebKit asks about it and before the
first request, the web view looks up the rules for the URL and replaces its
user scripts (WebKit can only remove all of them, so the base scripts go
back first):

- scriptlets in the page world at document start, since they patch the
  page's own `JSON.parse`, `fetch` and globals. Each call is composed from
  AdGuard's scriptlet library (`ScriptletLibrary`, from
  `scriptlets.corelibs.json`, 3.0.1) as its own `invoke` writes it, each in
  its own `try`;
- Extended CSS 2.3.0 in WebKit's client world, only for a page with an
  extended rule. The page shares the DOM, so it sees the inline styles the
  library sets on what it matches.

The CSS rules (`#$#` rules with a body) are no script: WebKit applies them
as user style sheets (`_WKUserStyleSheet`; `AdvancedStyleSheets`,
`BrowserWebView.applyStyleSheets`), which are in no element of the page, so
the page can neither read them nor remove them. They sit at the author
level: they cascade as the style element they replaced did, and the rule
guard's inline `display: block !important` still shows what they hide, to
measure it. Each web view keeps one sheet per host for the hosts of its
last 8 pages, gated by WebKit to that host alone (`*://host/*`), set at
the navigation decision: a page of another host never gets it, and the
page being left keeps its own while the next one loads. When the next
page is of the same host and the engine gives it other rules (a `$path`
rule, an exception for one address), the host's sheet holds both pages'
rules until the new document commits, then the new page's alone. A page
that changes its address with `history.pushState` keeps the rules of the
address it loaded, as before. A rule joins a sheet only when it is one
whole rule (`AdvancedStyleSheets.isWholeRule`): in one sheet, a rule that
leaves a block, a parenthesis, a string or a comment open would take the
rules after it. A change of the rules (another engine, a rule the guard
stopped, blocking turned off) reaches the pages already open. Without the
private API the CSS rules do not apply, and nothing of them goes into the
page instead; the content rule lists, extended CSS and scriptlets still do.
How this was chosen, measured in the simulator:
docs/bugs/2026-11-16-page-sees-advanced-css.md.

Only that host's rules go in: 221 KB for `m.youtube.com` (10 scriptlets,
2 CSS, 1 extended CSS; the scriptlets' library code is most of it), 57 KB
for hurriyet.com.tr, 9 KB for BBC, none for most pages. The lookup and the
scripts took 1 to 8 ms on the TV (`Advanced rules for <host>` lines in the
diagnostics log, normal tabs only). Subframes get no advanced rules.

A scriptlet gets its arguments exactly as the list's own syntax means them,
backslashes included. uBO's `+js(name, a, b)` (uBO's `arglist-parser.js`):
arguments split at commas and trimmed, `\,` is a comma, an argument may be
quoted with `'`, `"` or `` ` `` (then `\` before that quote goes), and every
other backslash stays. AdGuard's `//scriptlet('name', 'a')` (AGTree's
`removeQuotesAndUnescape`): only `\` before the argument's own quote goes;
`\\` stays two backslashes. The converter rewrites uBO rules into AdGuard's
syntax, quoting each argument so that parser gives it back unchanged. Both
steps are local changes to the vendored converter
(`Vendor/SafariConverterLib/README.md`); before them, uBO's `/\\x/` (a
literal backslash-x) reached the page as `/\x/` (any "x"), and a
remove-node-text rule emptied every inline script with an "x" in it
([`2026-11-08-scriptlet-backslash.md`](bugs/2026-11-08-scriptlet-backslash.md)). `ScriptletArgumentTests` takes rules in both
syntaxes through the converter, the engine and the page script to the
arguments the scriptlet function receives.

uBO and AdGuard turn a scriptlet off with an exception (`#@#+js(…)`,
`#@%#//scriptlet(…)`) that names the same scriptlet and arguments, whatever
alias or quotes either side uses. The engine pairs an exception with its
rule by text (`RuleFactory.filterOutExceptions`), so `SafariListConverter`
writes every scriptlet call of the advanced rules one way
(`ScriptletNames`): the first name of its entry in the scriptlet library
the app ships (`set`, `ubo-set.js` and `set-constant.js` all become
`set-constant`; uBO reads `google-ima` as `google-ima.js`), and each
argument quoted as the converter quotes uBO's. A name the library lacks
stays as the list wrote it, and so does a call that would not parse back to
the same arguments. Before this, 8 exceptions in the `ads` group turned
nothing off ([`2026-11-08-scriptlet-exception-alias.md`](bugs/2026-11-08-scriptlet-exception-alias.md)).

`-WBTestAdvancedRules '<rule>'` (once per rule) adds a rule in either syntax
to the advanced rules for one launch, through the same converter, for test
pages that need a rule no list has for the test server
([`test-pages.md`](test-pages.md), `/scriptlet-escapes`).

Raw JavaScript rules (`#%#` followed by code) are never run, only counted;
`google-ima3-dai` and `cxense` are left out, the scriptlets that contact
hosts of their own (`ScriptletNetworkTests` catches the next one). About 900 of the 11,348 scriptlet calls name a uBlock Origin
scriptlet AdGuard's library has no alias for (`ubo-rpnt`,
`ubo-trusted-replace-argument`, `ubo-trusted-set-cookie` and others), and
are skipped. The global switch and Blocking on This Site remove the scripts
as they detach the lists; private tabs get them, since blocking keeps
nothing.

Checked on the TV with `-WBPageProbe` ([`testing.md`](testing.md)): on a
YouTube watch page, `ytInitialPlayerResponse` had `adPlacements` and
`playerAds` objects with blocking off for the site, and neither with it on.
No pre-roll showed on the two videos watched either way; mid-rolls were not
checked.

### The advanced rule guard

A rule written for one page can take out far more on another, or reach the
page wrong (the lost backslash above emptied 38 of a site's 65 inline
scripts, its age dialog's among them, and left the page blurred with nothing
to press). `AdvancedRuleGuard` in BrowserCore checks each main-frame load
whose advanced rules include one of two kinds:

- remove-node-text on scripts (`remove-node-text`, uBO's `rmnt`): a script
  in WebKit's client world keeps each inline script's first text, from the
  mutation records, so even text a scriptlet emptied before anything else
  ran. Two seconds after the load event (`checkDelay`) it counts, per rule,
  the inline scripts its pattern matched that are now empty. More than 30%
  of them (`emptiedScriptShare`), on a page with at least five
  (`minimumInlineScripts`), finds the rule;
- hiding CSS (a bare selector, or a rule that sets `display: none`), when
  the page is left scroll-locked (`overflow: hidden` or a fixed body on a
  page taller than the screen) or blurred (a `filter` or `backdrop-filter`
  blur on the page or a layer over half the screen): each element the rule
  hid is shown for one synchronous layout, measured and hidden again, never
  painted. One over half the screen (`coveredViewportShare`) finds the rule.

A rule the check finds is logged as `Advanced rule may break this site:
<what it did>`, with the page's address in a normal tab only, and it keeps
applying: the TV asks. The check measures the page, and the page controls
all of it: it can lock its own scrolling, blur itself, size to the screen
an element a hiding rule hides, or add inline scripts that a remove-node-text
pattern matches. A page that arranges to look broken gets the verdict a
broken page gets, so only the user turns a rule off (owner, 2026-11-21,
after docs/bugs/2026-11-16-rule-guard-steered-by-page.md: "let's not
silently overlook sites tricking us"). The question is a system alert:

- **Title:** "A block list rule may be breaking `<site>`", the site as
  This Site names it.
- **Message:** what the rule did (it hid something that covers the screen
  and left the page blurred or unable to scroll; or it emptied many of the
  page's scripts; or both), that a page can also make itself look like
  this so that its ads show, and "Turn the rule off on this site?"
- **Keep Blocking** holds focus at the start, and Menu answers it: the rule
  stays, and the site (with its subdomains) is not asked again until the
  app quits or another profile opens (`AdvancedRuleGuard.Declines`, in
  memory). A page that reloads itself to ask again gets no question.
- **Turn Off on This Site** turns the rules off on the site and its
  subdomains: a CSS rule leaves the open pages' user style sheets at once,
  and the page reloads once without them. It is the user's choice, kept as
  Pause Blocking and This Site's choices are, so a page the rule broke stays
  fixed after a relaunch: `DisabledAdvancedRules` (a site and a digest of the
  rule) in the profile's keep suite, `blocking.advancedRulesOff`, the newest
  40 in a 2 KB share. A list that changes the rule's text makes another
  digest, so the rule applies again and the TV may ask again. Reset This
  Site, Clear History and Clear History & Website Data take it back. It is in no backup.

The question waits until the page is on screen with nothing over it: not
for a tab in the background, nor over the start page, a reader, Reader,
the toolbar, a panel or sheet, the native player, the text prompt or
another alert. It is asked when that has gone (a dismissal, the toolbar
lowering, the tab shown); meanwhile the rules keep applying. Another
document in the tab drops it, and that one is measured anew. A question
that waited while its site was answered is not asked
(`AdvancedRuleGuard.stillToAsk`). A private tab is asked the same way; its
answers last until the last private tab closes, as its Pause Blocking does.
A paired phone can answer it, as it can press Pause Blocking.

Before 2026-11-21 the guard stopped a rule by itself, for good; storage
step 3 to 4 removes that list (`blocking.disabledAdvancedRules`). For part
of that day it stopped one until the app quit. The ways to close it are
compared in the bug file. The script reports nothing when no rule took
anything out.

The guard covers only the advanced rules. The block lists' plain hiding
rules are compiled into WebKit's content rule lists, which apply them inside
WebKit with no way to drop one for one site short of compiling the group
again (about 10 s); for those, Clear Overlays and Blocking on This Site stay
the remedies.

Checked in the simulator with `/rule-guard` and `-WBTestAdvancedRules`
([`test-pages.md`](test-pages.md)), before the question: `127.0.0.1##+js(rmnt,
script, /x/)` emptied 10 of the page's 11 inline scripts (`remove-node-text
emptied 10 of 11 inline scripts`), and `127.0.0.1#$#.age-gate { display:
none !important; }` hid an age gate over the whole screen and left the page
scroll-locked and blurred (`… over 100% of the screen and left the page
scroll-locked and blurred`); without the rule each page worked. In a
private tab the log line named no address. The page without a test rule
logged nothing. `RuleGuardTests` (BrowserUITests) answers the question both
ways on the scripts page and on `/rule-guard?kind=steered`, a page that
locks itself once its screen-sized promo is hidden: Turn Off on This Site
runs the scripts and shows the promo, also after a relaunch; Keep Blocking
keeps both rules, and the steered page that loads itself again is not asked
again.

### Measured

adblock.turtlecute.org on the Apple TV (`-WBPageProbe` read the test's own
results from its `localStorage`), against AdGuard's 98% on the owner's
iPhone:

| Build | Score | Hosts (of 128) | Cosmetic (of 2) | Ad scripts (of 2) |
| --- | --- | --- | --- | --- |
| Stage 1 lists | 88 of 132, 67% | 87 | 1 | 0 |
| With the advanced rules | 88 of 132, 67% | 87 | 1 | 0 |
| With AdGuard DNS and Mobile Ads | 117 of 132, 89% | 116 | 1 | 0 |
| With AdGuard Base, Tracking Protection, Social Media and `Badfilter` | 132 of 132, 100% | 128 | 2 | 2 |

The last row is AdGuard Base's rules for the test page at work: its
`*$third-party,domain=adblock.turtlecute.org` blocks every host the test
fetches, as on the iPhone. Without that rule, the host rules would still
miss the eight hosts below that are in none of the lists, and
`ads.tiktok.com` has no host rule left, since uBlock Unbreak unblocks it on
purpose (uAssets #13655, TikTok's advertiser site). `ads.pinterest.com` and `analytics.google.com` are blocked
again as third parties: Unbreak replaces their block with a `$3p` one,
which the converter used to cancel together with the original (see
[`2026-11-07-peter-lowe-hosts.md`](bugs/2026-11-07-peter-lowe-hosts.md)).

By category, with the host lists (the row before): Ads 20/20, Analytics 29/30, Error
Trackers 6/6, Social 14/19, Mix 13/19, OEMs 34/34 (before: 18, 29, 6, 11,
7, 16). The host test fetches `https://<host>/fakepage.html` from the page
(a third-party `fetch`), so any rule for the host blocks it; resource types
were not the issue. Of the 12 hosts left, eight are in none of the default
lists (`ads-api`, `ads-sg` and `business-api.tiktok.com`, `udcm`,
`log.fc` and `gemini.yahoo.com`, `adtech.yahooinc.com`,
`metrika.yandex.ru`, `appmetrica.yandex.ru` itself), Peter Lowe lists
`ads.tiktok.com` and `ads.pinterest.com` but the converted privacy group
did not block them (traced later to uBlock Unbreak's `$badfilter` rules,
[`2026-11-07-peter-lowe-hosts.md`](bugs/2026-11-07-peter-lowe-hosts.md)), and Unbreak cancels the lists'
`analytics.google.com` rule on purpose. The
cosmetic and script checks look for rules written for the test page itself:
AdGuard Base has them (`adblock.turtlecute.org##.test_block div[id$="_test"]`,
`||adblock.turtlecute.org/js/*ad`, and `*$third-party,domain=adblock.turtlecute.org`,
which blocks every host the test tries), none of our lists did then, so most
of the gap to the iPhone's 98% was that one list's rules for the test.

d3ward's tester (`d3ward.github.io/toolz/adblock`) is archived: the page
says so and runs no test.

### Blocking on This Site

The blocked count in the menu's header ("12 blocked", or "Blocking Off"
while off) is the switch, and so is Pause Blocking (Resume Blocking) in
the menu's PAGE row (owner, 2026-11-08: one press, spelled out, without
opening This Site): it turns blocking off
for the page's site: its host without `www.`, and its subdomains
(`BlockingOffSites`). The sites live in `UserDefaults` (`blocking.offSites`,
8 KB share). The tab reloads, its count starts again, and the status capsule
shows a crossed-out shield. Clear History empties it.

The count is the page's: it starts again with every document, and an address
still on its way shows 0
([bug](bugs/2026-12-23-blocked-count-carries-to-a-typed-address.md)).

In a private tab the switch makes a choice for private tabs only, kept in
memory like every This Site choice there (see [This Site](#this-site)); the
toast says "in private tabs".

The compiled lists stay on the web view. When WebKit asks about a
main-frame navigation and the browser allows it, the navigation's
`WKWebpagePreferences` say whether the lists apply to the page it loads
(`_setContentRuleListsEnabled:exceptions:`, private), with the extensions'
network rules as exceptions, so they apply either way. WebKit judges every
load by the document that makes it: the page's own request, its
subresources, its frames, and the page again when Back brings it from the
back-forward cache. So the page on screen keeps its site's choice while
another page loads, and the new page has its own from its first request,
also when that request is a document a list blocks and the user allowed
(measured in the tvOS 27.2 simulator:
[`research/2026-12-04-pending-load-blocking-probe`](research/2026-12-04-pending-load-blocking-probe/results.log)).
A change of the switch applies from the page's next load; the tab it was
made in reloads.

Until 2026-12-04 a tab detached its lists when WebKit asked about a
navigation to a site with blocking off, before its first request, and
attached them again for the next site. The page still on screen then made
its own requests under the next site's choice: a page could lift blocking
from itself by starting a load of a site the user had turned it off for
(docs/bugs/2026-12-04-pending-load-reaches-old-page.md). A WebKit without
the private method still works that way. Keeping both pages' lists until
the commit was the other way considered, and would be worse: a site whose
document a list blocks would not open from a page with blocking on,
even after Allow This Website, and the new page's first requests would
take the old page's choice. Appending an `ignore-previous-rules` rule with
`if-top-url` for the allowed sites to every group matches by page inside
WebKit too, but every toggle would change every group's JSON and recompile
about 144,000 rules (12 s on the TV), leaving the old state in force
meanwhile. On the TV, `/trackers` loaded both scripts with blocking off and
blocked both with it on again (before this change).

Per request it costs the app nothing: the choice is made once for each
main-frame navigation. Inside WebKit, a page whose site has blocking off
now has the lists attached and switched off for it. In the simulator a
page of 500 images loaded in a median 647 to 654 ms that way, 662 to
666 ms with no list attached and 648 to 667 ms with the list in use
(30,000 rules, six loads each, in two rounds; the local test server's own
time dominates, so the differences are noise).

### Third-party requests

This Site > Third-Party Requests (C26) stops what a site's pages load
from other sites. It is off by default and set per site: Default,
**Block**, or **Block, Allow Video**. A site is the host without `www.`
and its subdomains, as for every This Site choice, and a subdomain's own
choice wins. "Other sites" means another registrable domain than the
page's (`cdn.example.com` is the page's own site on `example.com`).

**What it blocks.** Every request WebKit lets a content rule list judge
when its registrable domain differs from the page's: pictures, style
sheets, scripts, fonts, fetch and XHR (`raw`), media, frames (a frame of
another site is a third-party `document`), pings, web sockets and SVG
documents. Not pop-ups: a new window is a page of its own, judged by its
own site's choice. The page's own document is never third party, and
the navigation itself goes through as before.

**The way back.** A blocked player or picture needs a host let through:

- Under the row, **Hosts** unfolds the hosts the page's list blocked on
  this page, most blocked first, each with a switch, and the hosts the
  site already allows. One press on a switch allows that host for the
  site (`allowedHosts`, key `ah`), or takes it back off; the page reloads
  when the panel closes.
- **Allow a Host** adds one by name (`cdn.example.com`, or an address
  whose host it takes).
- An allowed host lets everything through from that host and its
  subdomains, and everything a frame from it loads (`if-frame-url`), so
  a player in a frame works with its own CDN.

**Block, Allow Video.** For a video site: media requests from any host
go through, and so do stream files by their ending (`.m3u8`, `.mpd`,
`.m4s`, `.ts`, `.mp4`, `.m4v`, `.m4a`, `.webm`, `.vtt`, `.aac`), so
the player's segments and subtitles load from a CDN nobody named. The
ending counts in the address's path only, so a tracker that is told the
film's address in a query stays blocked. A stream behind an address such
as `/play?file=film.m3u8` then needs its host allowed.
Choosing the preset over a page also allows the hosts the page's player
used, by registrable domain (`VideoHostInference` in BrowserCore):

- the hosts of the streams the page has played (`StreamCapture`'s
  entries) and of the frames they came from;
- the frames on the page that cover at least a fifth of the window,
  since a player in a frame is usually the largest thing on its page
  (read by one script when the preset is chosen);
- the stream files the page's list blocked (its addresses, kept for the
  last 50 blocks).

The page's own site is never added. What the inference misses shows under
Hosts after the reload, where one press allows it. A site can also be
set from the phone's Page tab (Block or Block, Allow Video); its hosts
stay on the TV.

**How it is built.** One small WebKit content rule list per choice
(`ThirdPartyRules` in BrowserCore, `ThirdPartyBlocker` in the app): a
`block` rule for `.*` with `load-type: third-party` and the resource
types above, then an `ignore-previous-rules` rule per allowed host (its
host pattern, and `.*` with `if-frame-url` for its frames), then for the
preset the `media` rule and the stream file patterns. A host pattern ends
in the port and the path's slash: WebKit matches the address with its user
name and password, and `http://allowed.example:x@tracker.example/` once
passed as the allowed host
([bug](bugs/2026-12-22-third-party-block-passed-by-address-with-password.md)).
An extension's network rules end a site the same way. A list is named
`wb-thirdparty-` and 16 hex digits of a SHA-256 over its JSON, so sites
with the same choice share one list, and a new choice is a new name. The
lists compile into a store of their own (`Caches/ThirdPartyRuleLists`),
deleted at launch, so no list outlives the run that made it. A profile's
saved choices compile when its first web view is made; a private tab's
choice compiles when it is made, and its list leaves memory and the
store with the last private tab (`PrivateSession.end`).

Every web view attaches every compiled list. Each main-frame navigation
then turns on the page's own list and no other one
(`_setContentRuleListsEnabled:exceptions:`, the same call as Block Ads on
This Site, see [Blocking on This Site](#blocking-on-this-site);
`ThirdPartyRules.pageLists`): with blocking on, the exceptions are the
extensions' lists and the page's own third-party list; with blocking
off for the site, the same two are the only lists that run. Third-Party
Requests does not depend on Block Ads & Trackers. A WebKit without the
private call attaches only the loading page's list, as block lists were
attached before 2026-12-04.

A navigation to a site with a choice whose list has not compiled waits
for it, at most 2 s (`ThirdPartyBlocker.navigationWait`). WebKit compiles
one list at a time per process ([Compiling once](#compiling-once)), so
during a first launch's block list compiles the wait can run out; the page
then loads without the list, the log says "Third-party list not ready",
and the list applies from the next load. A list WebKit refuses is logged
and not tried again in that run.

**Compared before building** (C26's candidate file has the numbers):

- *A decision in the navigation path* (`decidePolicyFor`): sees only
  main frames and frames, never a picture, script, fetch or media
  request, so it cannot do the job. It is where Allowed Websites decides
  instead ([below](#allowed-websites)).
- *One list for every site*, a `block` rule with `if-domain` per site and
  host exceptions with the same `if-domain`: one more list, but every
  change recompiles all of it while the old one stays in force, the file
  holds every site's name, and a private tab's choice would be written
  into the same list.
- *One small list per choice*, enabled per page: chosen. A change
  compiles a few rules in milliseconds, only the page's list runs, and
  sites with the same choice share one.

`-WBThirdPartyProbe YES` compiles the three shapes into a scratch store
at launch and logs each time ([`testing.md`](testing.md#launch-flags-in-release-builds)).

### Allowed websites

Settings > Privacy > Allowed Websites Only (C36), a profile's setting:
while it is on, the profile's tabs open only the websites on its list,
private tabs included. Off by default.

**What is checked.** Every main-frame navigation, in
`BrowserTab.webView(_:shouldStartLoad:…)` before anything else decides
(`NavigationRules.admission` in BrowserCore): a typed address, a link, a
redirect, a form, the phone's Open, a bookmark, Back and Forward, and a
new window, judged in its own tab. An `http` or `https` address opens
when its host is on the list or a subdomain of one; `data:` and `file:`
never open; `about:`, `blob:` and the app's own schemes go through, as
they load no website. Frames and subresources are not checked, so a
listed site's player, pictures and scripts from a CDN still load. A page
already open is checked at its next load.

**The list** (`settings.allowedSites`) holds sites as typed: `example.com`
(any scheme, any port, and its subdomains), `https://example.com` (only
its secure pages), `example.com:8080` (that port only). `www.` is
dropped. A line with a path keeps only the host; one with a user name or
another scheme is refused (`AllowedSites.entry`).

**A refused page** shows the error screen with a raised hand, "This
Website Isn't Allowed", "This profile opens only the websites on its
list. Search is off unless its engine is on the list.", the address, Go
Back and Edit Address. Nothing reaches the network. There is no Allow
This Website: allowing goes through the list and its lock.

**Search.** A search goes to the engine's address, so it opens only when
the engine's host is on the list; search suggestions are off while it is
not (`BrowserSettings.allowsSearch`).

**The lock.** Turning the switch on asks nothing. While it is on,
turning it off and opening the list ask for the owner profile's PIN
whenever the owner has one, so a child who knows their own profile's PIN
cannot take the fence down. Only while the owner has no PIN do they ask
for the profile's own (`AllowedSitesGate`). Both go through the profile
PIN pad ("Change Allowed Websites"), and the setting's footer names the
profile whose PIN it asks for. Without either PIN nothing is asked: the
lock is only as strong as the PINs. The phone asks for the
same PIN through the profiles' round trip
([`remote.md`](remote.md#settings-on-the-phone)).

**Not covered.** Guest has its own settings and no PIN, and the picker
always offers it, so anyone who can open the picker can browse outside the
list in Guest. Closing that gap needs a way to turn Guest off, which the
app does not have. Three more ways lead out: Add Profile (the picker,
Settings, a paired phone) asks for no PIN and makes a profile without the
fence; another profile without a PIN opens from the picker; and Play
Stream Address from a paired phone plays any address in the native player
(`playStreamAddress` opens no page, so `NavigationRules` is not asked).
Requests of userscripts and extensions are not checked. Whether any of
these should ask for the owner's PIN is the owner's decision
([bug](bugs/2026-12-22-allowed-websites-not-synced-as-documented.md)).

**Not synced.** `settings.allowedSitesOnly` and `settings.allowedSites`
are not in `BackupSettings.rules`, so iCloud, a backup and a copy between
profiles leave them out: another Apple TV has no fence until it is set
there.

### My Filters

Settings > Advanced > My Filters, and Library > My Filters on the
phone ([`remote.md`](remote.md#my-filters-on-the-phone)), hold the owner's
own rules, as uBlock Origin's "My filters" and AdGuard's "User rules" do:
one text in the lists' syntax, comments and blank lines kept. Network
rules, `##` hiding, `#@#` and `@@` exceptions, `$important`, and
scriptlets in either syntax (`##+js(…)`, `#%#//scriptlet(…)`) all work.
The text is a profile's (`MyFilters`, `blocking.myFilters` in its suite,
30 KB of text; [`storage.md`](storage.md#the-keep-suites-shares)), with one
switch for all of it.

A save keeps the text and converts it with the lists' converter and
advanced-rule engine into a group of its own, `mine`, compiled after the
lists (`ProfileBlocklists.groups`), so a rule means here what it means in
a list. The owner's rules are their own: their `trusted-` scriptlets run,
as AdGuard runs a user rule's. Before converting, `MyFiltersCheck` reads
each line as the converter will and names every one it cannot read, by its
line number as written (`||x^$no-such-option`, raw JavaScript, uBO's HTML
filtering); one such line stops the conversion. The text is still saved,
so it can be fixed, but the rules in use stay the last ones that converted
(`MyFilters.applied`), as a list keeps its last good JSON. Settings and the
phone show the line and the converter's reason; the diagnostics log gives
only the line number, since a rule may name a site. The converted JSON,
advanced rules and exceptions live in `Caches/Blocklists/groups` with the
converted groups, named by content and shared by profiles with the same
text. A purge or a restore converts the text again when the profile opens.
Converting a few rules takes milliseconds; compiling `mine` well under a
second in the simulator.

WebKit applies an `ignore-previous-rules` rule only to the rules before it
in the same compiled list. Measured on the Mac's WebKit
(`scripts/blocklists/exception-scope.swift` against the test server's
`/my-filters`), which applies content rule lists with the same code as the
TV's:

| Lists | Blocked script | Hidden line |
| --- | --- | --- |
| A list with a block and a hiding rule | blocked | hidden |
| The same, and the exceptions as a list of their own (either order) | blocked | hidden |
| The exceptions before the rules, same list | blocked | hidden |
| The exceptions after the rules, same list | loaded | hidden (the exception named the page by its address) |
| A hiding rule for those pages only, the exception after it | | shown |
| A hiding rule for every page, the converter's `$elemhide` exception (`.*` with `if-domain`) after it | | shown |

So a group of its own cannot unblock what a list blocks. The `@@` rules of
My Filters convert to `ignore-previous-rules` rules, which also go at the
end of every other group's JSON (`ExceptionTail`); each group then compiles
under a name made of both digests, so the same JSON with other exceptions
is another compiled list, and the old one stays attached until the new one
is in. A save that changes only blocks and hiding rules compiles `mine`
alone; one that changes the exceptions compiles every group again (about
18.5 s until the next load had them, in the simulator; the TV's time is device-checklist item 54). A group
that the exceptions would push past 150,000 rules keeps its JSON without
them, and the log says so. The `e2e-secure` check `checkFilters` shows it
in the simulator with the real compiled lists: `@@/my-filters/custom.js`
lets through what a list added by address blocks, and
`@@||google-analytics.com^` what the default lists block.

What this cannot do:

- A `#@#selector` exception undoes the owner's own `##selector` rules and
  the lists' advanced rules (the engine pairs them over every group), not
  the lists' compiled hiding rules: the converter applies `#@#` by
  rewriting the matching hiding rules' domains, which needs them in the
  same input. `@@||site^$elemhide` (or `$document`) does reach them, since
  it converts to an exception: it turns off all of a site's hiding.
- A list's `$important` block normally beats a user's plain `@@`; here
  the owner's exception comes after it in the compiled list and wins.
- The converter drops a list's rule that an exception in the same input
  overrides; the lists are converted without the owner's exceptions, so
  that pruning does not happen and the exception does the work at load
  time instead. The result is the same.
- A scriptlet exception (`#@#+js(…)`) of the owner's turns off the lists'
  scriptlet with the same call: the engine is built over every group's
  advanced rules, My Filters' last (`MyFiltersTests`).

My Filters follow Blocking on This Site and the global switch as the lists
do: they are one of the compiled lists a tab attaches and detaches.

### Lists added by address

Under Ad Blocking's Added by Address section on the TV, and Library > My
Filters on the phone, a filter list can be added by its https address
and a name (`CustomBlocklists`, `blocking.customLists` in the profile's
suite, ten lists, 4 KB). An address with a user name or
password is refused: lists are fetched without credentials, and one in
the address would sit in the settings and their backups. So is one a
catalog already has (that list has its own switch).

Each becomes a `Blocklist` of the `custom` kind, on only in the profile
that added it, and from there it is a catalog list: fetched, refreshed by
its own `! Expires:` line, checked (size, not HTML, has rules) and
converted on the TV with the same failure handling
([Refreshing](#refreshing)). Its `trusted-` scriptlets run only after the
TV asked ([below](#trusted-rules-from-a-list-added-by-address)).

Only https, for the list and every list it includes; plain http only to
the device's own loopback (`127.0.0.0/8`, `::1`, `localhost`), which
never leaves it, as for the update feed (`CustomBlocklists.isSecure`). A
list's rules reach every page, and its `trusted-` scriptlets run as page
code once the TV allowed them, so over plain http anyone on the network
path could write them: an ordinary scriptlet or a hiding rule at once, a
script on any site after one Allow, and the Allow question cannot tell a
list fetched in clear from one that was not. Safari takes content
blockers only from signed apps; https is the nearest rule for a list
named by an address. An http address is refused when it is typed on the
TV or the phone, when a backup brings one, and when the profile's lists
are read, so one stored before the rule (2026-11-16) is dropped, not
fetched in clear. The second security review found it.

They form a group of their own, `custom`, with uBlock Unbreak as every
group, so adding one converts only that group; the hosts group is not
pruned against them, so the bundled hosts group still matches. The same
address in two profiles is one list on the device. Settings shows when each was fetched, or what
stopped it (`customListProblem`; a server with only TLS 1.0 or 1.1 is named
as such, on the TV and the phone), and holding Select on one offers Remove.

#### Trusted rules from a list added by address

`trusted-` scriptlets act on pages for the user: `trusted-click-element`
clicks a button, `trusted-set-cookie` sets a cookie, `trusted-set-constant`
sets any value, and `trusted-replace-fetch-response` and the other
`trusted-replace-*` change what a page's code gets. They run from the
built-in lists whose publishers vouch for them and from My Filters typed
on the TV; a catalog list its publisher does not vouch for never runs them
(`ScriptletTrust`, in BrowserBlocking). Those a paired phone adds to My
Filters, saved or in a restored backup, wait for the same question as a
list's, about My Filters, and convert only after Allow; Don't Allow removes
them ([`remote.md`](remote.md#my-filters-on-the-phone)). A list added by
address runs them only after the TV asked (owner, 2026-11-12).

`ScriptletTrust` reads each line that has the word "trusted" in it the way
the conversion does: `ConverterInput`, then the converter's
`RuleFactory.createRules`, which turns uBO's `+js()` and Adblock Plus's
snippets into AdGuard's `//scriptlet()`, then `ScriptletParser`, the parser
the engine reads the call with. A line goes when a call it becomes is named
`trusted-…`, in any case, also as `ubo-trusted-…` (with or without `.js`)
and `abp-trusted-…`; exceptions (`#@%#`, `#@#+js()`) go with their rules. A
test of the text used to decide it, and the parser skips commas and spaces
before the name, so `#%#//scriptlet(,'trusted-create-element', …)` ran
from any list (docs/bugs/2026-11-15-trusted-scriptlet-comma.md). A line
another newline splits (`\r`, U+2028) is judged as the pieces the converter
sees. A name the bundled library would map to a trusted one without the
word fails `ScriptletTrustTests` when the library is updated.

- When the custom group converts and a list in it has trusted rules
  (counted after its includes are fetched), and the profile has no answer
  for that list yet, the TV asks once: "Allow Trusted Rules?", with the
  list's name and address, how many rules, and what they can do (click
  buttons, set cookies, change page code, on the sites the list names).
  Don't Allow holds focus at the start; Back answers Don't Allow. The
  question is the TV's alone, as "Allow a new phone?" is: its buttons'
  identifiers start with `tvOnly.`, so no phone lists them, and while it is
  open the phones' commands answer `busy`. A list added from the phone is
  asked about on the TV in the same way, never on the phone.
- Until Allow, the list's trusted rules are dropped before conversion, and
  the log says how many ("Block list custom-…: 3 trusted scriptlet rules
  left out, not allowed on this TV").
- The answer is kept with the list, in the profile's record
  (`CustomBlocklist.trustedRules`, key `t`, true or false, absent until
  asked) in the keep suite. Allow converts the custom group again with the
  rules in; Don't Allow changes nothing. An update of the list keeps the
  answer, whatever its trusted rules become: the owner allowed the list,
  not one version of it ("if the user wants it, allow it"). To answer
  again, remove the list and add it again.
- The answer is the profile's, while the list's text and its converted
  group are the device's. So a custom group names its lists whose trusted
  rules are allowed (`BlocklistGroup.trustedLists`, kept with the
  converted group in its index), and two profiles with the same list and
  different answers get two converted groups.
- A restore or a profile copy never brings an answer in: a list keeps the
  answer it has in the profile, and a list new to it is asked about again
  ([`storage.md`](storage.md#backup)).
- The question waits while the profile is locked behind its picker. If the
  app quits with it open, the next time the profile opens the app counts
  the trusted rules in the cached text of each list with no answer
  (`Caches/Blocklists/lists`, without its includes) and asks again.

### The counter

The count comes from the private
`_webView:contentRuleListWithIdentifier:performedAction:forURL:` delegate
method. WebKit calls it once for each list that blocked a load, and a
tracker is often in two lists (EasyPrivacy and Peter Lowe), so a report for
the URL just counted from a list that has not reported it yet counts as the
same load (`BlockedLoadCounter`). If WebKit stops calling the method, the
counter stays hidden. On the TV: `/trackers` 2, the BBC front page 23, a
YouTube watch page 11, which still played in the native player.

### A blocked page

When a block list or My Filters stops a page's main document (C25), the
page says so. Before, WebKit failed the load with its error 104
(`WebKitErrorFrameLoadBlockedByContentBlocker`, "The URL was blocked by a
content blocker"), and the app showed its general error screen: "Can't
Open the Page", the address, and a Reload that was blocked again. WebKit
itself draws nothing; without the error screen the tab would stay blank.

`PageFailure` now reads error 104 as `blocked`, and the error screen
(`LoadFailureView`) shows a raised hand, "This Website Was Blocked", one
sentence naming what blocked it, the address, and three buttons:

- **Go Back**, with focus at the start: the choice that keeps the block,
  as a warning's safe button is. It does what the remote's Back does on
  the error screen: the page before, or the tab's first-page step.
- **Allow This Website**: turns blocking off for the blocked address's
  site, the same switch as the page menu's Block Ads on This Site
  (`BlockingOffSites`; in a private tab for private tabs only, in
  `PrivateSession`), then loads the address. The toast says "Blocking off
  for ads.example", as that switch's does. The site is the blocked
  address's, which is not always the page the tab showed: a link to
  another site, or a server's redirect to one (`PageFailure.siteToAllow`).
  Nothing else is stored, so a private tab keeps nothing.
- **Edit Address**, as on the error screen. Reload is left out: it would
  only be blocked again.

The page menu offers the same Allow This Website above Zoom while the
screen shows, with "ads.example was blocked" under it, as it offers a
stopped redirect ([Automatic redirects](#automatic-redirects)). That is the
one other place the screen's choice appears; no new place was added.

**Which list.** WebKit's content blocker tells the browser which compiled
list blocked a load: the private
`_webView:contentRuleListWithIdentifier:performedAction:forURL:` call, the
one the counter uses, comes for the main document too, before the failure.
The tab keeps the lists named for its last 16 blocked loads
(`BlockReports`) and looks up the failed address. A compiled list is a
group of lists ([The lists](#the-lists)), so WebKit names the group, never
the list inside it (`PageBlocker.named`):

| Group | The sentence |
| --- | --- |
| One list that blocks (hosts, a list added by address) | "Blocked by the list AdGuard DNS filter." |
| The malware lists (badware) | "This website is on a list of sites that spread malware, steal passwords or cheat people." and then, as for several lists, "Blocked by one of the Malware and Scams lists: uBlock filters – Badware risks, Online Malicious URL Blocklist, or Phishing URL Blocklist." |
| Several lists (ads, privacy) | "Blocked by one of the Privacy lists: EasyPrivacy, uBlock filters – Privacy, or Peter Lowe’s Ad and tracking server list." |
| My Filters | "Blocked by your rule “/landing/*$document” in My Filters." |
| An extension's network rules | "Blocked by the extension WB Extras. Its own settings decide what it blocks." |
| No report came | "Blocked by a block list or My Filters." |

uBlock Unbreak is in every group and holds only exceptions, so it is never
named. Naming the list costs nothing: the identifier comes with WebKit's
report, and the group's lists are already in memory. Naming the exact list
inside a group of several would need each list's rules on their own, which
the TV does not keep: the bundled groups ship as one JSON each, and the ads
group's seven lists would each have to be converted alone, at every
blocked page or once and kept. Converting the whole ads group took 7.4 s
and peaked at 194 MB in the simulator. So the sentence names every list of
the group.

My Filters is short, so its line is found: each network rule is converted
alone with the lists' converter and its JSON read the way WebKit reads it
for a main document (`MyFiltersCheck.blockingRule`, `ContentRuleMatch`:
the URL filter, `if-domain` and `unless-domain`, the resource and load
types, the top URL, and `ignore-previous-rules` in order; a field it does
not know means no match, so a rule is named only when it surely blocks).
That takes a few milliseconds a rule, runs only when My Filters blocked
the page, and only while the saved text is the one in use
(`MyFilters.applied`). The screen shows the group at once and the rule
when it is found.

An extension's network rules follow the extension's switch, not the
site's, so a page only an extension blocked is not offered Allow This
Website. The diagnostics log says `Blocked the page <page> by <groups>`,
through `DiagnosticsLog.page`, with group names only: a My Filters rule
may name a site.

No blocking badge in the address area. The comparison's candidate also
had one, but DESIGN.md's toolbar keeps its places fixed, its address
holds only the lock, the host and "Private", and slot 6 is the page's
offer (Play Video, Send Enter). The blocked count already has its row in
the page menu, and a blocked page has its own screen.

In the simulator (tvOS 27.2, `/blocked-page` on the test server, Guest):
with `/blocked-page/target` in My Filters, the link showed the screen
naming the rule; with `/filters/blocked-page.txt` added by address, "the
list WB blocked page list"; `https://ad.doubleclick.net/ddm/clk/1` with the
default lists, "one of the Privacy lists". Allow This Website, from the
screen or the page menu, opened the target, and Go Back showed
`/blocked-page` again (`PlaybackHardening`
`testBlockedPageNamesTheRuleAndAllowOpensIt`,
`testPageMenuOffersAllowOnTheBlockedPage`,
`testGoBackLeavesTheBlockedPage`).

## Userscripts and extensions

WebKit's own `WKWebExtension` and `WKWebExtensionController` are compiled
out of tvOS: the classes exist, and `[WKWebExtensionController new]`
returns nil. So the browser hosts userscripts and a small subset of
extensions itself, on the same user scripts, content worlds and message
handlers as its own page scripts. Code is in `Browser/Userscripts`,
`Browser/Extensions` and the pure parts in BrowserCore (`Userscript*`,
`Extension*`, `SiteStyleRules`, `ElementPicker`). Kagi's Orion does the same
on WebKit (it reimplements the WebExtensions APIs and says about 70% of
them work); it publishes nothing on how, so none of this comes from it.

### When add-on scripts go in

`PageAddOns.scripts(for:isPrivate:log:)` decides a page's scripts at each
main-frame navigation, before its first request, together with the
advanced block-list rules (`BrowserWebView.applyPageScripts`): WebKit can
only remove all user scripts, so the base ones go back first. Each script
names its world and is never moved to another:

| What | World | Handler |
| --- | --- | --- |
| Answer Cookie Banners (`CookieBanners.script`), where it answers | WebKit's default client world, every frame | `__wbConsent`, set up with the base scripts |
| Advanced rules: scriptlets | page | none |
| Advanced rules: extended CSS | WebKit's default client world | none |
| Reading: Text Size, Bolder Text, Hide Sticky Bars (and Minimum Font Size where WebKit cannot draw it) | WebKit's default client world, main frame | none |
| Userscript with `@grant none` (or no `@grant`), `@unwrap` | page | none |
| Userscript with only page-safe grants (`unsafeWindow` or not, `@inject-into page` or `auto`) | page | `__wbUS_<launch token>_<id>`, page world |
| Any other userscript (one that may send requests, read cookies or open tabs, whatever `@inject-into` says), or `@inject-into content` | `wb-userscript-<id>` | `__wbUS_<launch token>_<id>`, that world only |
| Extension content scripts | `wb-extension-<id>` (or the page for MV3 `world: "MAIN"`) | `__wbExt_<launch token>_<id>`, that world only |
| Extension background page | its own hidden web view | `__wbExtBg`, its page only |
| Extension popup and options page | its own web view in a panel | `__wbExtPage`, its main frame only |

The browser's own isolated scripts (click, fill, the sign-in form's origin
binding, Send Enter, the cookie banner, stream and media scripts) live in
the default client world, which no userscript or extension is given; their
handlers are added only there or in the page world as before. A WebKit
without `+[WKContentWorld worldWithName:]` runs no script that needs its
own world. Settings changes reach pages from their next load
(`.addOnsDidChange`).

The user's site CSS and hidden elements are not a script: every web view
holds them as WebKit user style sheets, which are in no element of the
page, and a change reaches its open pages at once
([Hide an Element](#hide-an-element)). Extensions' CSS is not a script
either ([Extensions' CSS](#extensions-css)), nor are the block lists' CSS
rules ([Advanced rules](#advanced-rules)).

### Userscripts

The metadata block is read as Greasemonkey and Tampermonkey read it
(`UserscriptMetadata`): `@name` (and `@name:<lang>` for the first preferred
language), `@namespace`, `@version`, `@match`, `@include`, `@exclude`,
`@exclude-match`, `@run-at`, `@grant`, `@require`, `@resource`, `@connect`,
`@noframes`, `@inject-into`, `@unwrap`, `@updateURL`, `@downloadURL`.

- **Patterns** (`UserscriptMatching`). `@match` and `@exclude-match` are
  Chrome match patterns: scheme `*` is http and https, a host `*.x.com`
  covers `x.com` and its subdomains and nothing that only ends in it, a
  pattern without a port matches any port, the path is matched against
  path and query, never the fragment. `@include` and `@exclude` are
  Greasemonkey globs (`*` anything, `.tld` a top-level domain such as `com`
  or `co.uk`, case-insensitive) or `/regular expressions/`. No `@match` or
  `@include` means every page; patterns that are all invalid mean none, and
  the sheet lists the invalid ones. Each pattern becomes one regular
  expression that runs the same in Swift and JavaScript: Swift decides for
  the main frame, and each subframe checks its own address with the same
  expressions, since WebKit injects into every frame or only the main one.
- **Timing.** `document-start` is `AtDocumentStart`; `document-body` goes in
  at document start and runs once `document.body` exists; `document-end`
  and `document-idle` are `AtDocumentEnd`, idle one turn of the event loop
  later. `@noframes` is main frame only. `context-menu` never runs.
- **World** (`UserscriptRuntime.runsInPageWorld`). `@inject-into content`
  gives the script its own world even with `@grant none`. The default,
  `auto`, and `@inject-into page` give the page's world when every
  function the script grants only touches its own values, the DOM and the
  browser's UI (`pageSafeFunctions`: values, styles, elements, menu
  commands, resources, notifications, tab objects, `GM_openInTab`), with or
  without `unsafeWindow`; as soon as it grants `GM_xmlhttpRequest` or
  `GM_cookie` (`reachingFunctions`), which reach past the page, it gets its
  own world, whatever `@inject-into` and `unsafeWindow` say, unless the user
  turned on Run Among the Page's Scripts for it (below). A script in the
  page's world sees the page's globals without `unsafeWindow`, and the page
  could reach what it stores. Trusted Types (Safari 26 enforces them in the
  page's world only, WebKit PR 42707) apply to page-world scripts: on
  YouTube, which requires them, a page-world script that assigns `innerHTML`
  a string throws; the same script with `@inject-into content` does not.
  - Why: a script injected at document end (`document-end`,
    `document-idle`, the default) goes in after the page's own scripts ran.
    A page that replaced `Reflect.apply` or another built-in the runtime
    calls is handed the handler with the script's first message, and posts
    whatever the script was granted. With
    `GM_xmlhttpRequest` that was a request to any host the script may
    reach, with the user's cookies; with `GM_cookie`, the site's
    `HttpOnly` cookies (docs/bugs/2026-11-15-page-takes-userscript-bridge.md).
    Violentmonkey and Tampermonkey keep the privileged API in the
    extension's own context for the same reason; here that context is the
    script's own world.
  - `GM_openInTab` counts as page-safe since 2026-11-16. A page that took
    it gets what its own `window.open` gets: one tab right after a click
    into the page or a script command, none from a timer or a load, and
    none on a site whose This Site > Pop-ups is Block
    (`PopupPolicy.allowsScriptTab`; before, a script's tab ignored Block).
    Pop-ups Allow, which lets a page's windows open without a click in
    background tabs, does not apply to it. What it adds: `active: false`
    puts the tab in the background, where it does not load until it is
    shown, with the toast "Opened in New Tab"; the tab has no `opener`, so
    the page holds less than it does with `window.open`. A script's tab
    ignores Settings' choice to open pop-ups in the same tab: it is always a
    new tab, a small extra a page that takes it gets (accepted by the
    coordinator on 2026-11-16, for the owner to revisit; a possible
    follow-up). The URL must
    be http or https. h5player, which grants nothing else beyond the
    page-safe set, runs in the page's world again.
  - **Its own world.** There `unsafeWindow` is that world's window, the
    page's document and elements, with a read-only view of the page's own
    variables. A name the script's world lacks is looked up in the page's
    world by a helper injected there at document start
    (`UserscriptRuntime.pageValueHelper`, one per page, in frames when a
    reading script runs in them): the script's world dispatches a
    `CustomEvent` on the document with the name as its detail, the helper
    answers synchronously with a second event whose detail is a JSON copy
    of the value, and the view returns that copy. Only text crosses.
    Strings, numbers, booleans, `null`, arrays and plain objects are
    copied, eight levels deep and 20 000 values at most, an answer of at
    most 1 MB; page functions and DOM nodes are left out (a function reads
    as missing), cycles are cut. So the script cannot call page functions,
    patch the page's prototypes, or hand the page anything: each read is a
    fresh copy, and a write (`unsafeWindow.x = 1`) lands in the script's
    own world, where a later read finds it. Names its world has (the DOM,
    built-ins, what it set itself) are its own world's; its own window
    methods called on the view keep their window. `Object.keys` and
    `hasOwnProperty` see only its world. The event's name is random per
    launch, so a page cannot tell from a fixed name that such a script is
    installed; it is not a secret. A script with `@inject-into content` gets
    no view: it asked for its own world.
  - **Run Among the Page's Scripts**, a switch on the install sheet and in
    the script's settings, off by default, offered only for a script that
    asks for the page's world (`unsafeWindow` or `@inject-into page`) and
    is kept out of it (`offersPageWorldChoice`). On, the script runs in the
    page's world, as Tampermonkey's and Violentmonkey's page injection
    does, and `unsafeWindow` is the page's own window: RU AdList's wrappers,
    h5player's hooks and AdsBypasser's settings page need that. The page
    can then take the script's handler and use its grants as its own; the
    warning under the switch lists what that is (`UserscriptPageWorldRisk`:
    the hosts its requests may reach without asking, `@connect *` and
    `self`, asking the user in the script's name for others, the site's
    cookies, tabs). The switch lives in the script's record
    (`InstalledUserscript.runsAmongPageScripts`), apart from its code, and
    only the TV sets it: its controls are `tvOnly.installSheet.pageWorld`
    and `tvOnly.userscript.pageWorld`. An update or an edit keeps it only
    when it changes none of the patterns, grants or `@connect` hosts the
    warning was about, and a look-alike from another source starts with it
    off (`InstalledUserscript.keepsRunningAmongPageScripts`); the install
    sheet shows it as the install would keep it. A record from a backup,
    another profile or iCloud comes with it off (`RestoredAddOns.arriving`).
- **Code.** The `@require` files and the script run inside one function
  that takes the granted names, `GM`, `unsafeWindow`, `cloneInto` and
  `exportFunction` (Firefox's helpers, which here return what they are
  given) as parameters, with `this` the window of the script's world
  (which also gets `unsafeWindow` when granted, for bundles that test
  `this.unsafeWindow`). The runtime's own variables live in another
  function, so the script cannot see or shadow them. `@unwrap` runs the
  code as written at the top level of the page's world, with no GM API,
  after a check that throws in a frame the patterns do not match. A thrown
  error, at run time or in a callback, is logged to the diagnostics log
  through the handler (`Userscript <name> stopped with an error`; without the
  name or the error in a private tab).
- **GM API** (`UserscriptRuntime`; the promise forms under `GM.*`).
  `GM_info`; `GM_getValue`, `GM_setValue`, `GM_deleteValue`,
  `GM_listValues`, `GM_getValues`, `GM_setValues`, `GM_deleteValues`;
  `GM_addValueChangeListener` (changes in the same frame, and `remote` ones
  from the same script in other tabs of the same kind, normal or private;
  the app sends them to each tab's main frame) and
  `GM_removeValueChangeListener`; `GM_addStyle`; `GM_addElement`;
  `GM_log`; `GM_xmlhttpRequest`; `GM_registerMenuCommand` and
  `GM_unregisterMenuCommand` (below); `GM_getResourceText` and
  `GM_getResourceURL` (a `blob:` address, or `data:` when the second
  argument is false); `GM_openInTab`; `GM_notification`; `GM_getTab`,
  `GM_saveTab`, `GM_getTabs`; `GM_cookie` and `GM.cookie`; `window.onurlchange`;
  `GM_addFullscreenListener` and `GM_removeFullscreenListener` (below).
  - `GM_addFullscreenListener(fn)` (C44, this browser's own: Tampermonkey,
    Violentmonkey, Greasemonkey, ScriptCat and Userscripts for Safari have
    no full-screen API) calls `fn({ fullscreen, kind })` on each change:
    `kind` is `page` when the page enters or leaves element full screen
    (the document's `fullscreenchange` and `webkitfullscreenchange`, one
    call for both) and `player` when the browser's video player opens full
    screen over the page, closes, goes to Picture in Picture or comes back
    from it. It returns an id for `GM_removeFullscreenListener`; the promise
    forms are `GM.addFullscreenListener` and `GM.removeFullscreenListener`.
    The app tells the player's changes to every script that grants it, in
    the main frame and in the video's frame, through the script's hook; the
    page gets no event for them. A page's `fullscreenchange` could not carry
    the player: the player is no element of the page, and an event on the
    document reaches the page's own listeners too, which would then read a
    `fullscreenElement` of null. A `@run-at`-like key was the third option:
    it would run the whole script again on each change and tell nothing on
    leaving. The grant is page-safe: it tells nothing the page cannot see
    for itself. The document listener is a bound function, so a page that
    replaced `addEventListener` before the script reads native code for it.
  - `GM_openInTab(url, options)` opens a tab after the current one
    (`insert: false` puts it at the end), in the foreground unless
    `active: false` or `loadInBackground`, private when the script runs in a
    private tab. It follows the rule for a page's windows: one tab right
    after a click into the page or a script command, none from a timer or a
    load ("Blocked a tab … tried to open"), and none on a site whose
    Pop-ups is Block. The handle's `close()` closes that tab.
  - `GM_notification` shows the browser's toast, "Script: title: text",
    while the tab is on screen. `onclick` and `ondone` never run.
  - `GM_setClipboard` does nothing: tvOS has no pasteboard
    (`UIPasteboard` is unavailable in the tvOS SDK).
  - `GM_download` refuses: the toast says the TV has nowhere to keep a
    file, and the script's `onerror` gets `{ error: "not_supported" }`
    (`GM.download` rejects).
  - `GM_getTab`, `GM_saveTab` and `GM_getTabs` keep one object per script
    and tab, in memory, for as long as the tab is open; `GM_getTabs` lists
    the tabs of the same kind. Each answers only a script that grants it.
  - `GM_cookie.list` (and `GM_cookie('list', …)`, `GM.cookie.list`) gives
    the cookies the tab would send to the asking frame's own host,
    `HttpOnly` ones included; any other host is refused
    (`CookieMatch.mayList`), so a script running in another site's frame
    cannot read the page's. `set` and `delete` are refused
    through the callback or a rejected promise.
  - `window.onurlchange`: with the grant, `window.onurlchange` starts as
    `null`, and an address change without a load (history calls, the back
    button, a fragment) fires a `urlchange` event (`event.url`) on the
    script's window and calls `onurlchange({ url })`. The Navigation API's
    `currententrychange`, `popstate` and `hashchange` tell at once; a check
    every second catches the rest.
  - `GM_addStyle` falls back to a constructed style sheet
    (`adoptedStyleSheets`) when the page's `style-src` refused the
    `<style>` element (it has no rules); `GM_addElement('style', …)` does
    the same. `GM_addElement('script', { textContent })` hands the code to
    the app, which runs it in the page's world of that frame with
    `evaluateJavaScript`, past the page's `script-src`; the element it
    returns stays empty. A script with a `src` is the page's to allow.
  - Any other granted function (`GM_webRequest`, `GM_audio`…) returns
    `undefined` and writes one line to the diagnostics log per launch; it
    never throws.
- **Menu commands.** `GM_registerMenuCommand` from the main frame adds a
  row to This Site's Script Commands section (the command's title, the
  script's name under it; at most 50 a page), in the order they came; a
  new document clears them. Choosing one closes the panel and runs it in
  the script's world, and counts as a click for one `GM_openInTab`.
- **Storage.** The API is synchronous, so the script starts with a copy of
  its values taken when the page began to load; a write changes that copy
  at once and goes to the store by message. Two frames of one page start
  from the same copy. Values stay within `ScriptStorageBudget` (256 KB,
  64 KB a value, 500 keys), checked in the page and again in the app.
- **`GM_xmlhttpRequest`** goes through the app (`UserscriptHost`), from an
  ephemeral session, with the tab's user agent, at most 5 MB back. Methods
  are GET, HEAD, POST, PUT, DELETE, PATCH, OPTIONS; `Cookie`, `Host`,
  `Content-Length`, `Sec-*` and `Proxy-*` headers from the script are
  dropped.
  - Where it may go (`ConnectPolicy`): the `@connect` hosts (a domain
    covers its subdomains, `self` is the page's host, `*` any host), and
    the domains the script's own `@match` and `@include` patterns name
    (`*://*.youtube.com/*` gives `youtube.com`; a pattern for every site
    gives nothing). Any other host is asked about once per script, in an
    alert ("Let … Reach …?") while the tab is on screen and nothing else
    is; the answer is kept for the script (in memory only from a private
    tab), and Settings' Delete forgets it. A tab in the background asks
    nothing and its request fails. Redirects may go only where the script
    may already reach, and never from https to plain http (`RedirectRule`):
    the request's cookies would go in clear; the script then gets the
    redirect itself as its answer. Tampermonkey asks the same way; Violentmonkey does
    not check at all. We ask because a script that runs everywhere and
    sends cookies would otherwise reach every site with them, and refusing
    outright broke scripts that call their own API without listing it.
  - Cookies: a normal tab's cookies for the request's address go with it,
    chosen as WebKit would (domain, path, `Secure`, expiry), unless the
    script sets `anonymous: true`. A private tab's never do. `Set-Cookie`
    in the answer is not stored.
  - Bodies: a string as it is; `URLSearchParams` as a form; `ArrayBuffer`,
    typed arrays and `DataView` as bytes; `Blob` and `FormData` as bytes
    with their type (a form as `multipart/form-data` with its boundary,
    through `Response`); anything else as JSON. `user` and `password`
    become a Basic `Authorization` header when the script gave none.
  - The answer comes in one piece: `onloadstart` and ready state 1 first,
    then 2, 3 (with one `onprogress`, `loaded` and `total` the body's size)
    and 4, `onload`, `onloadend`. `responseType` `json`, `arraybuffer`,
    `blob` and `document` work; `responseXML` is set for `document` and for
    an XML answer. Text is decoded in `overrideMimeType`'s charset, else
    the server's, else UTF-8.
- **The page's world.** A page-world script's runtime takes its own
  references to the built-ins it calls (`Reflect.apply`, `JSON`,
  `Object.keys`, constructors) when it is injected and posts through the
  handler object its binding found. The binding is a top-level `let` of
  the script's source (`__wbUSHook<random>`, one per script and launch;
  `UserscriptRuntime.binding`): no property of `window`, so
  `Object.getOwnPropertyNames(window)` and every other reflection list
  nothing, and only code that names it reaches it. It holds the handler
  and the hook the app answers through, which ignores any call without the
  script's secret (random per script and launch). The answer script names
  the binding and calls the hook directly, never through
  `Function.prototype`. Before 2026-11-21 the hook was a property of
  `window` named `__wbUSReply_<launch token>_<id>`, the same on every site
  until the app restarted
  (docs/bugs/2026-11-16-userscript-hook-name-links-sites.md).
  - A script injected at document end comes after the page's scripts, and
    WebKit lets a page replace the getter of `webkit.messageHandlers`
    (measured 2026-11-21): the page would see the handler's name looked up.
    So its binding, which looks the handler up, goes into the page's world
    at document start, before the page's scripts, in the same frames
    (`UserscriptRuntime.bindingInjection`). `window.webkit` itself cannot
    be replaced.
  - A page that replaced the built-ins first still takes the handler
    object at document end: it is handed it with the script's first
    message, and the GM functions when the script starts (the test
    `pageTakesTheHandlerAtDocumentEnd` does it). It can then do what the
    script's page-safe grants allow: write its values, add its menu
    commands and notices, read its tab objects, open a tab after a click.
    The app checks every message against the script's grants, so nothing
    more; with Run Among the Page's Scripts on, that is every grant the
    script has. It learns no name of the channel and not the secret, so it
    cannot answer the script as the app (`pageFindsNoReplyHook`). The
    script's address check is strict, so a page that replaced a built-in
    the check calls finds no `caller` past it; until 2026-12-04 the walk
    reached the wrapper's source, which holds the hook's name and the
    secret ([bug](bugs/2026-12-03-userscript-wrapper-source-through-caller.md)).
  - In a frame the page prepared before its first document, a script that
    goes in at document start finds the page's built-ins too: the page
    reads the handler's name and takes the handler there. The name is
    the navigation's token and an HMAC of it and the script's id under a
    key that stays in the app (`UserscriptRuntime.handlerName`), so it
    names that load and nothing else; until 2026-12-04 it held a token
    made once per launch and the script's install id
    ([bug](bugs/2026-12-03-prepared-frame-reads-launch-names.md)). The app
    finds the script by working the HMAC out again
    (`UserscriptRuntime.scriptID(ofHandler:)`). The page-value helper's
    event is the navigation's too.
  - What a page can still tell: that some userscript runs among its
    scripts, by what it does to the page, by `window.unsafeWindow` for a
    script that grants it (defined for bundles that test
    `this.unsafeWindow`) and `window.onurlchange` for one that grants that,
    and, for the built-in pop-up blocker, by the `__PB<number>__` it puts on
    `window` itself. None of these carries anything of the launch.
- **`@connect self`** is the host of the frame the message came from, as
  WebKit reports it with the message (`WKFrameInfo`, its request's address
  or else its security origin), never an address in the message: a page
  holding a handler could name any site there
  (docs/bugs/2026-11-15-connect-self-from-message.md).
- **Installing.** A main-frame load of a `.user.js` address is cancelled
  and the install sheet opens (one at a time; the same address again within
  10 s of closing it is ignored), whether typed, clicked or sent from the
  phone remote; an `appletvbrowser://open` link to one opens the sheet
  without a tab. Focus lands on Cancel, since a page can open the sheet
  by loading the address (the extension sheet too). A script that takes an
  installed one's place by name and namespace alone, from another address,
  a file or the phone's editor, is flagged in the sheet and starts afresh:
  it keeps none of the old one's stored values (`GM_setValue`, in normal
  and private tabs), the hosts the user let it reach, or its private-tab
  switch, since anyone can give a script a popular one's name and what the
  old one saved (a sign-in, a token) must not pass to it (owner,
  2026-11-15; `InstalledUserscript.carryOver`,
  docs/bugs/2026-11-15-install-sheet-focus.md). Its own update, an edit
  on the phone, or the same address again keep all of it. The sheet's rows all take focus, so the remote can scroll
  to every one; a pattern list shows its first eight. The sheet fetches the
  script, its `@require` files and its `@resource` files (https, or http on
  the script's own host) and shows the patterns, timing, frames, world,
  grants (with what `GM_setClipboard`, `GM_download` and unknown ones do
  here), `@connect` hosts, sizes and SHA-256. `@require` and `@resource`
  addresses with `#sha256=` must match. Resources are pinned like
  `@require` files and handed to the script in its injection.
- **From the phone.** Library > Add-ons on the phone remote
  ([`remote.md`](remote.md#add-ons-on-the-phone)) opens the same sheet for
  a pasted address, a `.user.js` file from the phone (installed with no
  address; the record keeps the file's name, and a relative `@require`
  cannot resolve), and New Userscript. Every save of its editor opens the
  sheet too ("Edited on the phone. Check it before you save: none of the new
  code has run."), whose Save Changes keeps the script's id, switches and
  values; only the TV's remote answers it
  ([bug](bugs/2026-11-15-phone-approves-own-addons.md): an edit that kept
  the permissions was saved directly). An
  edited script is marked edited (`InstalledUserscript.edited`) until an
  update or another install replaces its code; the sheet for an update
  says the edits are replaced.
- **Updates.** Check for Updates reads `@updateURL` (or `@downloadURL`, or
  the install address), and a newer `@version` (Greasemonkey's comparison)
  shows the sheet again. Once a day, 20 s after a launch when the last
  check is a day old, the app reads the same address for every installed
  script (one from a file or the phone too, when it names `@updateURL` or
  `@downloadURL`); Settings then shows "Update to <version>" on each that has one,
  and a toast says how many. Nothing installs without the sheet.
- **Built in.** AdGuard Popup Blocker 2.5.120, off by default. It grants
  `unsafeWindow`, so it runs among the page's scripts in every frame. On a
  window asked for without any event it does nothing, and the browser's own
  gate blocks it; it stops windows a click on the document or `body` opens
  (click hijacking), which the gate lets through because they follow a
  click. Checked in the simulator with `/popups?hijack=1`: its notice showed
  and `window.open` returned its stand-in window; `/popups` still opened
  one tab per click. Its notice answers only trusted events, so its
  buttons and Options menu need Trusted Clicks (on by default). Before
  2.5.120 the menu was a `<select>`, whose choice reaches the page as an
  untrusted `change`, and did nothing
  ([bug](bugs/2026-12-17-popup-blocker-notice-ignores-remote.md)). AdGuard Extra is listed and installed from AdGuard's
  server (see [`SOURCES.md`](SOURCES.md)).

How well real scripts run, measured with 30 from Greasy Fork:
[`userscript-compat.md`](userscript-compat.md).

### Extensions

For extensions that are mostly content scripts. Install from a `.crx` or
`.xpi` address or the Chrome Web Store's download address
(`https://clients2.google.com/service/update2/crx?response=redirect&…`;
the sheet opens like a userscript's, and the extension keeps that address,
not the temporary `.crx` one it redirects to), or a `.crx`, `.xpi` or
`.zip` address in Settings > General > Extensions, or from the phone's Add-ons page
by address or as a file of up to 32 MB (`ExtensionArchive.maxFileBytes`,
the same limit as a download). One from a file has no address: its id
comes from its manifest's name (`ExtensionID.forFile`), so a newer file of
the same extension installs over it, and it has no Check for Updates.

- **Archive** (`ExtensionArchive`). A CRX2 or CRX3 header is skipped (the
  signature is not checked); the ZIP is read from its central directory,
  stored and deflated entries only (`compression_decode_buffer`, raw
  DEFLATE), each checked against its CRC-32. A path with `..`, a leading
  `/`, a backslash or NUL refuses the whole file, as does more than 64 MB
  unpacked or 4,000 files. The downloaded file is kept and hashed at each
  launch's first use; the files live in memory while it runs.
- **Manifest** (`ExtensionManifest`), MV2 and MV3: `content_scripts`
  (`matches`, `exclude_matches`, `include_globs`, `exclude_globs`, `js`,
  `css`, `run_at`, `all_frames`, `world`), `background` (`scripts`, `page`,
  `service_worker`), `web_accessible_resources` (MV2 strings, MV3 objects
  with `matches`), `default_locale` with `_locales/<locale>/messages.json`
  (`__MSG_name__`, placeholders, the user's first language then the
  default), `permissions` and `host_permissions`.
- **Content scripts.** The shim goes first in the extension's world, then
  each file as its own user script. A file starts with a guard that throws
  in a frame the entry does not cover, so its top-level declarations keep
  their meaning (a leading `"use strict"` stays first). `document_idle` runs
  at document end. `match_about_blank` is ignored. Scripts registered with
  `scripting.registerContentScripts` (below) follow the manifest's, the same
  way. An entry's CSS is no script but a WebKit user style sheet, as in
  Safari ([Extensions' CSS](#extensions-css)).
- **The shim** (`ExtensionRuntime.shim`), on `chrome` (and `browser` for a
  Firefox build): `runtime.id`, `getURL`, `getManifest` (its `__MSG_`
  values filled in, as Chrome and Firefox do), `sendMessage` (to the
  background and the open popup or options page; the first answer with a
  value wins), `onMessage`, `connect` and `onConnect` (below), `lastError`,
  `onInstalled` (`install`, or `update` with `previousVersion` after
  installing again), `onStartup` (once a launch); `storage.local` and
  `storage.sync` (both on the TV, in the profile's store, separate areas)
  with `get` and its defaults object, `set`, `remove`, `clear`,
  `getBytesInUse` and `onChanged` everywhere the extension runs;
  `storage.session` in memory; `i18n.getMessage`, `getUILanguage`;
  `extension.getURL`. In the background and the extension's own pages also:
  `tabs.query` (`active`, `currentWindow`, `url`), `get`, `sendMessage` (to
  every frame of the tab that has the extension, or `frameId` or
  `documentId`; the first answer wins), `connect`, `create`, `update`
  (`url`, `active`), `remove`, `reload`, `executeScript`, `insertCSS` and
  `removeCSS`, `onUpdated` and `onRemoved`; `windows` as one full-screen
  window (`create` opens a tab); `scripting`, `contextMenus` (`menus` for a
  Firefox build), `notifications`, `permissions`, `webNavigation`, `idle`
  (always `active`), `alarms` (timers in the page),
  `declarativeNetRequest` and `runtime.openOptionsPage` (all below). Content
  scripts get none of these, as in Chrome. `browserAction`, `action` and
  `pageAction` calls do nothing except `onClicked` (This Site's Toolbar
  Button); `commands`, `fontSettings` and `webRequest` calls do nothing
  (callbacks get nothing; `webRequest` listeners are kept and never
  called). Thirty-three other namespaces (`cookies`, `userScripts`, `offscreen`,
  `privacy`, `downloads`…) throw "… is not supported by this browser", as
  does `declarativeNetRequest` in a content script; the remaining `tabs`
  methods (`captureVisibleTab`, `move`…) fail through `lastError` or a
  rejected promise. The methods of `Object.prototype` answer on every such
  namespace, so `chrome.webRequest.X.hasOwnProperty('Y')` is false, not an
  error; unknown names stay undefined, so feature detection works. The
  first call of each missing or do-nothing API goes to the diagnostics log
  once per extension and launch (`Extension <name> called <api>, which this
  browser does not have` or `… which does nothing here`). The install sheet
  lists the permissions as works, does nothing or not supported
  (`webRequest` in orange: a blocker built on it blocks nothing here), the
  namespaces the code calls that would throw, the network rules (how many,
  how many not supported here) and the pages.
- **Scripting** (`ExtensionScripting`, `ExtensionAPI.swift`).
  `scripting.executeScript` takes `files` or `func` with `args` (a
  returned promise is awaited, up to 30 s) and answers
  `[{frameId, documentId, result}]`; `insertCSS` and `removeCSS` take `css`
  or `files`. MV2's `tabs.executeScript` (`code` or `file`), `insertCSS` and
  `removeCSS` take the same path and answer one result per frame. The
  target is the tab (the active one when MV2 leaves it out), its top frame,
  or `frameIds`, `documentIds` or `allFrames`; a subframe can be reached
  once the extension's content script has run in it. The extension needs a
  host permission for the page, or `activeTab` there (a press on its
  toolbar button or menu item in This Site gives it until the tab loads
  another document); else Chrome's "Cannot access contents of the page"
  error. The page checked is the document the code would run in, as that
  frame reports its own address, and a load waiting to replace the tab's
  page must be one the extension reaches too (`ExtensionScripting.mayInject`);
  each frame is checked again right before its code runs. The tab's address
  alone (`WKWebView.url`) is the one being loaded, so an extension could
  load a slow host it may reach and script the page still on screen (second
  security review, 2026-11-16). Code runs in the extension's world, with the shim put there first,
  so it reaches pages the manifest's scripts do not cover and tabs open
  before the install (Dark Reader's case); `world: "MAIN"` runs it in the
  page's, without API, and a promise there answers null. CSS goes in as a
  WebKit user style sheet ([Extensions' CSS](#extensions-css)).
  `registerContentScripts`,
  `getRegisteredContentScripts`, `updateContentScripts` and
  `unregisterContentScripts` keep Chrome's checks (a duplicate id, an id
  starting with `_`, no `matches`, a file the extension lacks: the call
  fails and changes nothing; at most 500); the scripts that persist are kept
  in the store with the extension (a list over 64 KB only for the launch),
  and installing again drops them, as in Chrome.
- **Menus and the toolbar button** (`ExtensionMenus`,
  `ExtensionCommandsSection`). `contextMenus.create`, `update`, `remove`
  and `removeAll` keep the items (at most 100) in the store, across
  launches, as Chrome keeps them; making an id twice fails only within one
  run of the background. This Site lists, under Extension Commands with the
  extension's name, the items for the page: visible, in the `all`, `page`,
  `frame` or toolbar contexts (items only for a selection, a link, an
  image, a video or a field never show), allowed by `documentUrlPatterns`,
  a child as "Parent › Child", a checkbox or radio item with its check. An
  extension with a toolbar button and no popup adds a Toolbar Button row.
  A press closes the panel, gives the extension `activeTab` on the page, and
  fires `contextMenus.onClicked` (and the item's `onclick`) with Chrome's
  info (`menuItemId`, `pageUrl`, `frameId` 0, `checked` and `wasChecked`)
  or `action.onClicked` with the tab, starting the background if it
  stopped.
- **Notifications and permissions.** `notifications.create` shows the
  browser's toast, "Extension: title: message", and answers the id; nothing
  fires its events. An extension holds what its manifest requires
  (`permissions`, `host_permissions`, MV2's host patterns), and each
  optional one (`optional_permissions`, `optional_host_permissions`) only
  once the person turns it on in Settings > General > Extensions > the
  extension, under Optional Access; the install sheet lists them as off
  until then (`ExtensionPermissions`, `InstalledExtension.grantedPermissions`;
  docs/bugs/2026-11-15-extension-optional-permissions-granted.md).
  `permissions.contains` and `getAll` answer what it holds. `request`
  answers true for what it holds, false for an optional one not turned on
  (with a toast naming where to turn it on, once per extension and launch),
  and Chrome's error for anything the manifest does not name ("Only
  permissions specified in the manifest may be requested."). `remove`
  takes back optional ones and refuses required ones ("You cannot remove
  required permissions."). `onAdded` and `onRemoved` never fire; a change
  in Settings reaches the extension's pages and content scripts from their
  next load. Chrome and Safari ask with a dialog when the extension calls
  `request`; that is not built here. A question on the TV would have to be
  the TV's own (no phone may answer it, as with "Allow Trusted Rules?"),
  and the compatibility round saw one extension ask (Consent-O-Matic's
  options page); a switch per permission in Settings is Safari's other
  way, Settings > General > Extensions > the extension's websites.
- **Host access.** Where the extension may reach a page (`executeScript`
  and the other injections, the background's `fetch`, registered content
  scripts) is the hosts it holds: required ones and optional ones turned on.
  A script registered with `scripting.registerContentScripts` runs only
  within them: its patterns are narrowed to the held hosts
  (`ExtensionPermissions.intersect`; `<all_urls>` with a host permission
  for one site runs on that site), and with none it runs nowhere. The
  manifest's own content scripts run where their `matches` say, as in
  Chrome, where a content script's patterns are a grant of their own.
- **Tabs it may see.** A private tab is not there for an extension that is
  off in private tabs: every lookup of a tab by number, the active tab
  when a call names none, and delivery to a frame go through `ExtensionTabs`,
  which leaves it out (docs/bugs/2026-11-15-extension-reaches-private-tab.md).
  A tab's `url`, `title` and `favIconUrl` are in its tab object, its
  `sender.tab` and `tabs.onUpdated` only with the `tabs` permission, a held
  host or a manifest content script for its address, or `activeTab` there,
  as in Chrome; a `tabs.query` by `url` skips a tab whose address it may not
  see. `url` and `title` are the page the tab shows, the last committed one
  (`_committedURL`), checked against that page's address, and a load that
  waits is `pendingUrl`, given only where the extension may see that
  address, as Chrome gives them. WebKit's own `WKWebExtensionTab` defaults
  to the web view's `URL`, which is already the next address, with the old
  page's title, checked against the next address; the app did the same
  until 2026-12-04 (docs/bugs/2026-12-04-pending-load-reaches-old-page.md). `webNavigation` events go only to an extension with that permission
  (docs/bugs/2026-11-15-extension-tabs-without-permission.md), and its
  `getFrame` and `getAllFrames` are refused without it
  (docs/bugs/2026-12-22-extension-reads-tab-addresses-through-webnavigation.md).
  `ExtensionPermissions.namespaces` says what each namespace of calls needs;
  one that is not listed there is refused.
- **Tab and navigation events.** For a tab's main frame:
  `webNavigation.onCommitted` and `tabs.onUpdated` (`loading`, the address)
  when it commits a document, `webNavigation.onDOMContentLoaded`,
  `onCompleted` and `tabs.onUpdated` (`complete`) when it finishes loading,
  `tabs.onRemoved` when it closes. They go to every extension whose
  background added a listener in its last run, starting a stopped
  background as Chrome wakes a service worker; a private tab's go only to
  extensions on in private tabs. `onBeforeNavigate`,
  `onHistoryStateUpdated`, `tabs.onActivated` and frames' events never
  fire. `webNavigation.getFrame` and `getAllFrames` list the top frame,
  with the address of the page on screen, and the frames the extension's
  content scripts reached.
- **Background page** (`ExtensionBackground`): a hidden, one-point,
  transparent web view in the window (WebKit throttles one outside a
  window) with a non-persistent data store. It loads `wbext://<id>/` plus
  the manifest's page, or a page the browser makes for MV2 scripts or the
  MV3 service worker (run as a page script, a module one as a module). A
  classic worker gets `importScripts`: the files it names as string literals
  load before it, in order, and other calls load theirs synchronously; a
  real worker's `navigator.serviceWorker` is not there. It starts right
  after an install (for `onInstalled`), at launch (8 s in, one every 2 s)
  for an extension with no content scripts, at the first message from a
  content script, a page or a This Site press, and for an event it listens
  for. It waits for `load` before taking messages, and stops after five
  minutes without one, persistent or not, so state kept only in memory is
  lost.
  Its `fetch` of an http(s) address within the hosts it holds goes
  through the app without cookies, as an extension's would skip CORS in
  Chrome, and every redirect hop is checked against the same hosts
  (`FetchRedirectGuard`, which `GM_xmlhttpRequest` uses too), and never
  from https to plain http (`RedirectRule`): a refused hop ends the request, and the `fetch` rejects with "<host> is not in the
  extension's host permissions"
  (docs/bugs/2026-11-15-extension-fetch-redirect.md). An http(s) `fetch`
  outside them is refused with the same message.
  Its main frame stays on its own extension's `wbext://` pages; frames may
  load websites. Only that main frame can post to its handler
  (`ExtensionBackgroundPolicy`;
  docs/bugs/2026-11-15-extension-background-navigation.md).
- **`wbext:`** (`ExtensionSchemeHandler`, a `WKURLSchemeHandler` through
  the bridge, checked by BridgeCheck as `WebKitURLSchemeHandlers` on
  `WKWebViewConfiguration` and `WebKitURLSchemeTask` on
  `WKURLSchemeTaskImpl`). A background page's handler serves its own
  extension's files only. Every tab has the shared handler, which serves
  only what an extension lists as web-accessible (MV3: to the pages its
  entry names), and 404 otherwise: the same answer as for an extension
  that is not installed, so a page cannot list the installed ones
  (`ExtensionResourceAccess`;
  docs/bugs/2026-11-15-extension-wbext-fingerprint.md).
- **Senders.** Tabs are numbered from 1 (`ExtensionTabs.id`); the top
  frame is frame 0 and each other frame that says hello gets the next
  number; `documentId` is a random token per frame. The numbers last until
  the page commits a new document. A frame's answer to a
  `tabs.sendMessage` and an injected function's settled value count only
  from the extension that made the call (`ExtensionPendingCalls`;
  docs/bugs/2026-11-15-extension-answers-another.md).
- **Ports** (`ExtensionPorts`, `ExtensionHost`). `runtime.connect` from a
  content script reaches the background's `onConnect` (starting it); from
  the background it reaches the newest open popup or options page, and from
  a page the background. `tabs.connect(tabId, {name, frameId})` reaches that
  tab's top frame, or `frameId`; Chrome connects to every frame when no
  `frameId` is given, here only the top one gets it. Each side keeps its
  own port object under one id; the app passes `postMessage` to the other
  end only if the poster is one of the port's two ends, so one frame cannot
  write into another's port. `disconnect()` fires `onDisconnect` on the
  other end. A port also closes, with `onDisconnect` on the end still
  there, when a tab commits a new document or closes (its frames' ports),
  when the background stops (five idle minutes, half a minute while the
  system prefers reduced resource usage; a port message counts as
  use, an idle open port does not, as for Chrome's MV3 workers) and when a
  page's panel closes. With no `onConnect` listener at the other end, or no
  other end, the opener's `onDisconnect` runs with `lastError` "Could not
  establish connection. Receiving end does not exist." An extension may
  hold 500 open ports.
- **Network rules** (`DeclarativeNetRequest`, `ExtensionRules`). The
  manifest's enabled `declarative_net_request` rulesets, the rules
  `updateDynamicRules` stored and those `updateSessionRules` set in this
  run become one WebKit content rule list per extension, in a store of its
  own in Caches (`ExtensionRuleLists`), named after the extension and a
  digest of its JSON so an unchanged list is looked up, not compiled. Every
  tab where the extension runs attaches it (a private tab only when the
  extension is on in private tabs), whatever Block Ads & Trackers or This
  Site's blocking switch says. WebKit decides by order and Chrome by
  priority, so rules are sorted by `priority`, and within one priority by
  Chrome's precedence (allow, allowAllRequests, block, upgradeScheme), the
  strongest last:
  - `block` is `block`, `upgradeScheme` is `make-https`, `allow` is
    `ignore-previous-rules`, which cancels the extension's earlier rules
    only, never the block lists or another extension's.
  - `allowAllRequests` becomes an `ignore-previous-rules` for every load of
    pages on the sites it names (`requestDomains`, or a `||site^`
    `urlFilter`); WebKit cannot allow everything one frame loads, so other
    forms are skipped.
  - `urlFilter`: `||` is the start of a domain or subdomain, `|` an end of
    the address, `*` anything, `^` a separator or the end;
    `isUrlFilterCaseSensitive` is read (default false). `regexFilter` runs
    as written when WebKit's regular expressions can: no `|`, `{n}`, `\d`
    and other shorthand classes, `(?` groups or back-references; else
    skipped (`isRegexSupported` answers the same).
  - `requestDomains` anchor the address on those domains; an excluded
    request domain adds an `ignore-previous-rules` for it after the rule,
    which also exempts that domain from the extension's weaker rules.
    `initiatorDomains` become `if-domain` and `excludedInitiatorDomains`
    `unless-domain`, both matched against the page's domain (WebKit reads
    the top document, Chrome the frame that made the request).
    `domainType` is WebKit's `load-type`.
  - `resourceTypes` map to WebKit's (`xmlhttprequest` is `fetch`,
    `object` and `other` are `other`); `main_frame` is a document in the
    top frame and `sub_frame` one in a child frame. Without
    `resourceTypes` every type but `main_frame` is covered, as in Chrome.
  - Skipped, with the reason: `redirect` and `modifyHeaders` rules;
    `requestMethods`, `tabIds` and `responseHeaders` conditions; rules past
    30,000 static, 5,000 dynamic or session, or 1,000 regex rules; a rule
    that would take the list past 150,000 WebKit rules (a rule becomes one
    per request domain, and a second for frames), the limit past which
    WebKit refuses the whole list (`WKErrorDomain 6`, simulator,
    2026-11-10). The exceptions (`allow`, `allowAllRequests`) are counted
    first, so the rules past a limit are blocks. uBlock Origin Lite's
    default rulesets fit: 18,450 of 18,845 rules compile. WebKit
    has `redirect` and `modify-headers` actions, and a list made through
    `WKContentRuleListStore` with them compiles, but WebKit does not apply
    them there: in the simulator (tvOS 27.2, 2026-11-08) a script whose
    rule redirected it (by `transform` and by `extensionPath`) loaded
    unchanged, and a `set` request header never reached the server, while
    the same list's block rules worked. They seem to be applied only for
    WebKit's own extension host, which tvOS lacks. The diagnostics log names how many of
    an extension's rules were skipped and why, once per extension and set
    of rules.
  - The API (background and pages): `updateDynamicRules` and
    `getDynamicRules`, `updateSessionRules` and `getSessionRules` (removals
    first; an id used twice refuses the update, as in Chrome),
    `updateEnabledRulesets`, `getEnabledRulesets`,
    `getAvailableStaticRuleCount`, `isRegexSupported`,
    `setExtensionActionOptions` (does nothing); an update answers once the
    new list is attached. `getMatchedRules`, `testMatchOutcome` and
    `onRuleMatchedDebug` (the `declarativeNetRequestFeedback` permission)
    are not provided.
- **Popup and options pages** (`ExtensionPageController`). Settings >
  Extensions has Options and Popup under each extension that has them (and
  on its own page). Each opens the page (`options_ui.page` or
  `options_page`; `action`, `browser_action` or `page_action`
  `default_popup`) in a panel over Settings: a web view on
  `wbext://<id>/<page>` with all the extension's files, a non-persistent
  data store, the shim with the background's API, and a handler that takes
  posts only from that page's main frame on the extension's own origin.
  `runtime.openOptionsPage` opens the same panel. The remote drives it as
  it drives pages: swipes and arrows move a pointer, Select clicks (a text
  field asks for text, a menu shows its choices, through the same scripts
  as pages), moving past the top or bottom scrolls, Menu closes. A link to a
  website closes the panel and opens in a tab. A popup gets a panel of at
  most 1100 by 860 points, an options page nearly the whole screen. A page
  that keeps its settings in `localStorage` instead of `chrome.storage`
  loses them when the panel closes.

Proved with Dark Reader 4.9.135, the unchanged Chrome MV2 release: in the
simulator and on the Apple TV it installed (850 KB, 2 content scripts, a
background page, `alarms`/`storage`/`tabs` working, `fontSettings` doing
nothing) and turned `/article` and the test pages dark. Its popup opens
from Settings > General > Extensions with the page's host, and choosing Light there
with the pointer turned the open `/article` light at once (simulator,
2026-11-08; the popup reaches its background by `runtime.sendMessage`; it
has no options page). Not provided for it: its keyboard shortcuts. Since
the compatibility round its `tabs.executeScript` reaches the tabs open
before the install: two of them turned dark within a second of it
(simulator, 2026-11-10). What it stores lives in the profile's store, with
every extension's storage, registered scripts and menu items; its code
lives in Caches, so a Caches purge leaves it reading Needs Reinstalling.

How 22 popular extensions run, measured before and after that round:
[`extension-compat.md`](extension-compat.md).

### Extensions' CSS

An extension's CSS is a WebKit user style sheet (`_WKUserStyleSheet`, as the
sites' rules are; `ExtensionStyleSheets`, `ExtensionStyles`): in no element
of the page, in neither `document.styleSheets` nor `adoptedStyleSheets`, so
the page can neither read the rules, which would tell it which extensions
are installed, nor drop them. Safari gives its own extensions' `insertCSS`
the same sheets; Chrome puts inserted CSS into the document's style engine,
out of the page's reach. Before 2026-11-21 `insertCSS` adopted a
constructed sheet and a content script's CSS was a `style` element, and the
page read and removed both
(docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md has the
comparison; Safari's and Chrome's code:
[`research/2026-11-21-insertcss-in-safari-and-chrome.md`](research/2026-11-21-insertcss-in-safari-and-chrome.md)).

- **`insertCSS` and `removeCSS`.** One sheet per call (per file with
  `files`), made for the tab's web view (`forWKWebView:`): WebKit puts it
  into the documents the tab shows at that moment and into no later one.
  `origin: "USER"` (MV2 `cssOrigin: "user"`) puts it at the user level,
  where the page's own `!important`, inline included, cannot override it;
  the default is the author level, as in Chrome. `removeCSS` takes out the
  last sheet the same extension inserted with the same CSS or file, origin
  and frames, and nothing else; it needs no access to the page, as in
  Safari. Each sheet has an address of its own under the extension
  (`wbext://<id>/<file>#wb-css-<n>`), since WebKit takes a sheet out of a
  document by its address; a relative `url()` in it therefore names a file
  of the extension, as in Safari, where Chrome resolves one in `css`
  against the page. A tab holds 1,000 at most.
- **Frames.** The top frame (the default, frame 0 or its document id) or
  every frame open at the call (`allFrames`; a frame added later gets
  nothing, as in Chrome). No WebKit sheet reaches one subframe alone, and a
  sheet for every frame ignores match patterns (measured: a frame of
  another host got it), so: `frameIds` or `documentIds` naming a subframe
  fail with "Cannot insert CSS into frame N: this browser puts an
  extension's CSS only into a tab's top frame or all its frames." and
  insert nothing (Safari styles the top frame instead, Chrome that frame);
  `allFrames` from an extension that does not reach every site
  (`<all_urls>`, `*://*/*`, or `http://*/*` with `https://*/*`) styles the
  top frame only, so no frame on a host it may not reach gets the CSS. Both
  go to the diagnostics log once per extension and launch.
- **Lifetime.** A new document in the tab takes the tab's inserted sheets
  out (`ExtensionHost.pageCommitted`), as Safari does and as Chrome's
  inserted CSS ends with its document; a call that waited while the tab
  committed fails ("The tab showed another page before the CSS went in.").
  Back and Forward behave as in Safari (measured in the simulator,
  [`research/2026-11-21-extension-css-probe`](research/2026-11-21-extension-css-probe/)):
  a page of the same site restored from the back-forward cache keeps its
  CSS; one of another site comes back without it, as the removal reaches it
  in its own process. wBlock inserts its CSS again on `pageshow` for this,
  and any extension can. Turning an extension off, off in private tabs, or
  removing it takes its sheets out of the tabs at once.
- **Content scripts' `css`.** One sheet per file at the author level, with
  WebKit's match patterns for the entry's `matches` and `exclude_matches`
  (`<all_urls>` becomes `*://*/*`), for the top frame or, with
  `all_frames`, every frame. Every web view holds the sheets of every
  extension that runs in it (a private one only those on in private tabs),
  and WebKit gives each to the documents its patterns match, from their
  start, as with the site rules. A change (an install, a switch,
  `registerContentScripts`) reaches open pages at once, where Chrome waits
  for the next load. WebKit matches a pattern against the path without the
  query and refuses `<all_urls>` and a port (measured). Where its patterns
  would reach more than the entry's (a pattern that does not end in `*`, a
  query or a port, an exclusion with a `*` before its end, `include_globs`
  or `exclude_globs`), the entry's CSS goes into the top frame when its
  document commits, if the entry's own matcher takes the address, and no
  frame gets it (logged once). That CSS can show a moment after the page
  starts.
- **Without the private API.** Without `_WKUserStyleSheet` or the
  controller's `_addUserStyleSheet:`, no extension CSS applies. Without
  `_removeUserStyleSheet:` alone, content scripts' CSS that WebKit's
  patterns hold still applies, `insertCSS` fails with "insertCSS is not
  supported by this browser." and the CSS that goes in at commit goes
  nowhere, since a sheet WebKit cannot take out would stay in the page; the
  other sheets are put back whole on each change. Extensions' CSS never
  goes back into the page's DOM.

### Hide an Element

This Site > Hide an Element (the menu's LIBRARY and PAGE rows already have
eight buttons each) starts the picker: the element under the pointer gets
a red outline, Up selects its parent (never `body`), Down goes back toward
the element first pointed at, a click asks, Menu stops. The scripts
(`ElementPicker`) run in the main frame's client world, so the page cannot
read or change the picker's state or its answer
([what a page can do to the picker](#what-a-page-can-do-to-the-picker)).
The selector is the shortest path from the element up that
matches only it, at most six parts, using an id or classes unless they look
generated (four digits in a row, hashes, `css-`/`sc-` prefixes), else
`:nth-of-type`. An element inside a frame counts as its frame. The rule
(`site##selector`) joins the site CSS (`SiteStyleRules`, 3 KB in
`UserDefaults`), applies to the site and its subdomains in normal and
private tabs, and hides the element at once on the page and on every later
load. This Site shows the count and
Show Hidden Elements Again; Settings > General > Userscripts lists every rule, and
the phone's Add-ons page lists them by site with Unhide and Unhide All,
beside the site's CSS ([`remote.md`](remote.md#add-ons-on-the-phone)).

The rules reach the page as WebKit user style sheets
(`_WKUserStyleSheet`, private API; `PageStyleSheet`,
`SiteStyleRules.styleSheets`, `BrowserWebView.applyStyleSheets`), which
are in no element, in neither `document.styleSheets` nor
`adoptedStyleSheets`: the page can neither read nor remove them. Each site
gets up to two, with WebKit's match patterns for the site and its
subdomains (`*://site/*`, `*://*.site/*`), so WebKit gives them only to
documents of that site: its hidden elements at the user level, where the
page's own `!important`, inline included, cannot show them, and its own
CSS at the author level, where it cascades as page CSS (it wins by
specificity or `!important`, and loses a tie to the page's sheets). Every
web view holds every site's sheets (a private one, the private tabs'
choices) and replaces them when the rules change, and WebKit restyles the
pages already open, so Hide an Element and a change from the phone show at
once without a script in the page. A WebKit without the private API
applies no site rules, rather than putting them in the page's DOM. How
this was chosen over a content rule list, adopted style sheets or a
shadow root: docs/bugs/2026-11-16-page-sees-site-rules-style.md. The
picker starts over only when the pointer reaches another element: its own
outline is a DOM change that makes the browser check the pointer again, and
on the TV that first undid every Up.

A rule like `example.com##.ad` made here would be cleaner as a line of
My Filters ([My Filters](#my-filters)): one place for every hiding rule,
the lists' syntax, `#@#` exceptions, and WebKit's own hiding instead of an
injected style sheet. It stays in the site CSS for now (not migrated,
2026-11-10): the picker's rules are This Site's to show and undo, and
moving them would change Show Hidden Elements Again and the add-ons'
backup section.

Hit testing (`elementFromPoint`) cannot find three kinds of full-page
backdrop, so pointing cannot select them. A layer with `pointer-events:
none` lets the hit through to the text under it: Up from the top of the
page (the element whose parent is `body`) now offers the largest such
layer over the pointer, and pointing at bare page (only `body` or `html`
under the pointer) selects it directly (`ElementPicker.passThroughLayer`;
`?kind=passthrough` on `/stuck-overlay`). Pointing at bare page with no
such layer now selects nothing, where it used to keep the last element
while hiding its outline, so a click offered an element no longer shown.
Still out of the picker's reach: a backdrop drawn as `html`'s or `body`'s
`::before` or `::after` (the hit is `body`, which the picker never
offers), and a modal `<dialog>`, whose `::backdrop` and box sit in the top
layer above the picker's outline; hiding the dialog with `display: none`
would also leave it modal, the rest of the page inert. Clear Overlays
handles both.

#### What a page can do to the picker

Checked on 2026-11-16 because of uBlock Origin's advisory
[GHSA-cmqw-9r2w-6wv2](https://github.com/gorhill/uBlock/security/advisories/GHSA-cmqw-9r2w-6wv2)
([write-up](https://iter.ca/post/ubo-uxss/)): on Firefox a page learned
the extension's address, sent the element picker forged `postMessage`
messages, and got a line break into the filter the picker wrote, so one
filter became two and the second ran script on other sites. Step by step
here, tried with the test server's `/picker-attack`
([`test-pages.md`](test-pages.md), row 12c):

- **Messages.** The picker has no message handler and listens to no
  `message` event. The app runs each of its scripts with
  `evaluateJavaScript` in the main frame's client world and reads the
  value that call returns (`BrowserTab.evaluatePicker`). A page has
  nothing to post to: its forged messages and its own `__wbPicker`,
  `CSS.escape` and `querySelectorAll` are never read. In a WebKit without
  the client world the picker does not start; it used to fall back to the
  page's own world, where the page could have written the whole answer.
- **The text of the rule.** The page writes every name the selector is
  made of. The tag, the id and each class go through `CSS.escape` (a line
  break becomes `\a `, a comma `\,`), read through the element's
  prototype, so a form control named `id` or `tagName` cannot stand in for
  them. The app then checks the answer itself (`ElementPicker.isSelector`):
  one line, at most six parts joined by ` > `, each `#id` or
  `tag.class:nth-of-type(n)`, names made of letters, digits, `_`, `-`,
  characters past ASCII and CSS escapes. A comma, a brace, `@`, `;`, a
  quote, a bracket, `##`, `+js(`, a line break (`\n`, `\r`, form feed,
  U+0085, U+2028, U+2029) or an invisible format character refuses the
  answer whole, and no question is asked. The same check runs when a rule
  is kept (`SiteStyleRules.add`) and again when the style sheet is made
  (`styleSheetRules`), so a rule from a backup file or kept before the
  check reaches no page unless it is one plain selector. The check allows
  only what the picker writes, so an attribute selector
  (`a[href*="ad"]`), `:has()` or a descendant space is refused for a
  hidden element. Nothing the user could do is lost: no screen takes a
  hidden element's selector as typed text, My Filters' cosmetic rules
  (`example.com##a[href*="ad"]`) go through the list converter and are not
  touched by this check, and a site's own CSS (Settings > General >
  Userscripts, the phone's Add-ons) is still any style sheet. Before this, the
  tag went in as written, so an element named `x,*` gave the rule `x,*`
  and hid the whole site, and the app refused only `{` and `}`
  (docs/bugs/2026-11-16-picker-selector-from-page.md).
- **Which site the rule is for.** The answer carries the address of the
  document the picker read (`location.href` in the client world), and the
  rule is kept only when the tab's address is on that site
  (`Selection.site(inTabAt:)`). The tab's address alone is not enough: it
  moves to a load's target before the new document is there, so a page
  under the picker could start a slow load of another site and have its
  own element kept as a rule for that site
  (docs/bugs/2026-11-16-picker-rule-for-pending-site.md).
- **What the rule can do.** A hidden element is never a line of My
  Filters and never reaches the list converter: it is one selector with
  `{ display: none !important; }` after it, in the site rules' style
  sheet. It cannot be a scriptlet, a network rule or an exception, so the
  trusted-rules question does not arise. Nothing a page writes reaches My
  Filters: its only writers are the TV's keyboard and
  a paired phone, whose `trusted-` rules wait for the TV's question.
  Allow This Website on the blocked page flips the site's blocking switch
  by host and writes no rule text.
- **The question.** The label is the page's text, so it is cut to one
  line of 100 characters; it cannot push the selector or the site's name
  out of the alert.
- **What a page can still do.** It shares the DOM with the client world,
  so it can see the picker's red outline (a `div` under `html`) while the
  picker is up, and change its own markup under it; that changes only a
  rule for its own site, and the question shows the selector. It can tell
  that one of its elements is hidden (`getComputedStyle`), as with any
  blocker, but not read the rules or remove them: they are user style
  sheets, in no element
  ([`privacy.md`](privacy.md#what-a-page-can-see-of-hidden-elements);
  docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Tests: `SiteStyleRulesTests` (the selectors the picker writes, 41 that
are refused, a stored rule that is not injected, the label, the site, each
site's style sheets and their patterns); `PageIsolationTests` in the
simulator (`/picker-attack?undo=1`: the page finds no trace of the rules
and cannot show the element again; a change from the phone reaches the open
page at once).

### Clear Overlays

Clear Overlays in the menu's GO row (dimmed on the start page) is for a
page left unusable by a layer over it, typically a pop-up that a block
list hid while its backdrop stayed, with the page's scrolling still
locked. It acts once, on the page on screen, and remembers nothing; the
toast names This Site > Hide an Element for a rule that lasts. The script
(`ClearOverlays.script`) runs where the pointer scripts run, so it reaches
closed shadow roots on tvOS 27 and open ones on 26; it covers the main
frame only, and a layer inside a frame from another origin stays.

It measures every `position: fixed`, `absolute` or `sticky` element of
the main document and its shadow roots, each modal `<dialog>` (its
`::backdrop` covers the viewport), and `html`'s and `body`'s fixed
`::before` and `::after`, and `ClearOverlays.verdict` decides, in this
order:

- Kept: under 60% of the viewport (a header, a cookie bar, a corner
  player); the page's full-screen element, anything in it or holding it;
  a layer holding the page's largest video (200 by 112 or more) or lying
  on it, like a player's controls; a layer with half the page's text or
  more (at least 200 characters), which is the page itself (an app that
  scrolls inside a fixed shell); a layer that is not on top (a hit test
  inside it finds something else) and has no positive z-index, such as a
  fixed background under the text; a layer with nothing of the page under
  it, such as a large hero picture; an invisible layer (opacity 0) that
  lets clicks through.
- Hidden: a dialog (`<dialog open>`, `role=dialog` or `alertdialog`,
  `aria-modal=true`, or an id or class with modal, overlay, backdrop,
  popup, pop-up, lightbox or interstitial); a near-empty layer (under 100
  characters); a see-through one (opacity under 1, a background with
  alpha under 1 and no image, or a backdrop filter).
- Kept otherwise: an opaque layer with text that is no dialog.

A hidden element gets an inline `display: none !important`; a modal
dialog is closed; a pseudo-element backdrop gets a style rule. A wrapper
and the backdrop inside it count once. After hiding something, `inert`
comes off `body`'s children, as modal libraries set it there.

Scrolling (`ClearOverlays.scrollLock`): `overflow-y: hidden` or `clip` on
`body`, or on `html` unless `body` is the page's own scroller, is lifted,
and a `body` pinned with `position: fixed` goes back to `static`. The
inline styles are removed and a style sheet with `:not(#…)` twice in each
selector overrides the page's `!important` rules. A pinned body's negative
`top` is where the reader was, and the page scrolls back there.

The toast reads "Cleared N overlays", "No overlays found. Scrolling
unlocked." or "No overlays found", and the diagnostics log names the rule
behind each hidden layer.

In the simulator (tvOS 27.2, 2026-11-08), on `/stuck-overlay`: every kind
(a backdrop `div`, a pinned body, a `pointer-events: none` backdrop,
`body::after`, a modal `<dialog>`, a backdrop in an open shadow root) was
cleared with "Cleared 1 overlay", the fixed header bar and the fixed
background under the text stayed, and the page scrolled again; the pinned
body came back at 1500, where it had been. `/readability` (fixed header
and footer, a cookie dialog, a privacy notice, a mini player), `/find` and
`/video` answered "No overlays found" and kept everything. The browser's
own Top and Bottom scroll the web view's scroll view, which moved a page
locked with `overflow: hidden` before Clear Overlays too; a body pinned
with `position: fixed` does not move that way.

### Let Clicks Through

Settings > General > Let Clicks Through, and This Site > Page's row of
the same name (Default, On, Off; a private tab's choice in memory for
private tabs only), off by default (C27, after jacknjill's Nebula
branch). Some pages lay an invisible layer over the whole screen that
takes the first click meant for the page and opens an ad. With the option
on, `ClickCatchers.script` runs in the main frame in WebKit's client world
from the end of the document, at once and every 1.5 s (6 s for a page that
loads while the system prefers reduced resource usage): it hit-tests five
points of the viewport, and each positioned element found there or above
it that covers 60% of the viewport gets `pointer-events: none !important`
when `ClickCatchers.verdict` says it is a catcher. Nothing is hidden; the
layer paints nothing anyway.

The verdict runs Clear Overlays' (`ClearOverlays.verdict`) first and keeps
everything it keeps: small layers, full screen, the page's largest video
and a layer lying on it (a player's own click layer), the page's own
content, layers below the content or over nothing. Then it keeps a modal
by its element or role (`<dialog open>`, `role=dialog` or `alertdialog`,
`aria-modal`, in the layer or inside it; a name like "overlay" does not
count), a layer holding a control (`ClickCatchers.controlSelector`: links,
buttons, fields, labels, players, frames, `[onclick]`, `[role=button]`,
`[tabindex]` and the like), and a layer that draws anything (text, an
image, SVG or canvas, a background colour or image, a border, a shadow, a
backdrop filter, in it or in its first 60 descendants; an `opacity: 0`
layer draws nothing). A dimmed backdrop is visible, so it is Clear
Overlays' job. What is left is defused. Turning the option off stops the
sweep and gives each layer its own pointer-events back; a change applies
to open pages at once. The log says `Let Clicks Through: 1 invisible layer
over the page let clicks through`, without the address.

Off by default because a page may use such a layer on purpose (a click
anywhere to start, a swipe area) and only trying sites would show it is
always safe; none was tried. Frames are not swept, and a layer drawn as a
pseudo-element is not seen. In the simulator (tvOS 27.2, 2026-11-09):
`/click-catcher` with the option on reported `pe=none` and the click
reached the Target button; with it off the layer took the click;
`?kind=dialog` kept `pe=auto` (`PlaybackHardening`, three tests).

### Checked on the Apple TV

Release build `66212df`, tvOS 27.2, 2026-11-07, test server on the Mac's LAN
address: the sample userscript installed from its address through the sheet
and its page logged `us=top-world-isolated`, `bridge-hidden`, `lib-ok`,
`xhr-200-true` and `xhr-other-refused`, the same for the frame; AdGuard
Popup Blocker, switched on in Settings, stopped `/popups?hijack=1`'s window
(`popups-hijack-returned=object`, its notice shown) with Dark Reader on;
Dark Reader turned `/article` dark; Hide an Element hid a paragraph after
the confirmation. Everything was deleted afterwards.

## Video

WebKit's own video full screen does not exist on tvOS 27.2: for
`webkitEnterFullscreen()` WebKit makes `VideoPresentationInterfaceTVOS`, a
stub that builds no player and answers "the feature is not supported"
(`NSFeatureUnsupportedError`). The log line that names
`-[AVPlayerViewController enterFullScreenAnimated:completionHandler:]` is a
fixed string in WebKit's shared failure handler; no AVPlayerViewController is
made. WebKit leaves an empty window of its own key on screen, and the page
believes its video is full screen
([`2026-12-13-webkit-video-fullscreen.md`](research/2026-12-13-webkit-video-fullscreen.md)). Element full screen is on ([Page full
screen](#page-full-screen)), though pages are told it is off unless Full
Screen Like an iPhone is turned off (below). A page's video plays best in AVKit, with
the TV's subtitles, speeds and resume. So the browser plays videos in its
own AVPlayerViewController
(`Browser/Video/NativeVideoPlayer.swift`, behaviour modelled on Nebula's native player):

- `PageScripts.videoShim` runs in every frame, in the page's world. It
  replaces `webkitEnterFullscreen` with a call that tells the video bridge,
  in the browser's world (`PageFunctions.videoRequests`), which posts a
  message to the browser carrying the video's source (`currentSrc`, then
  its `<source>` children), time, duration, play state and text tracks. It
  reports `webkitSupportsFullscreen` as true, so players show their
  full-screen button (WebKit says false until the video has data, measured
  2026-12-01), and `webkitDisplayingFullscreen` as true while the native
  player shows the video, by asking the bridge, which keeps those videos in
  a `WeakSet` (a `__wbNative` mark on the video until 2026-12-01).
- The same shim wraps `Element.prototype.requestFullscreen` (and
  `webkitRequestFullscreen`, `webkitRequestFullScreen`): the element goes
  full screen in WebKit, and the request also posts the same message for
  the video it means
  (`PageFunctions.fullscreenVideo`), so the native player opens over the
  full-screen page and ends its full screen when it closes. The page gets
  `fullscreenchange` both ways and `fullscreenElement` in between, so a
  player that waits for them keeps its button right. A WebKit without
  element full screen gets the old stand-ins instead, after Nebula's
  `BrowserFakeFullscreenScript`: `document.fullscreenEnabled` (true),
  `fullscreenElement` (always null), a no-op `exitFullscreen`, and a
  request that only posts the message. The video it means: the element
  when it is a video, else its only video, else, walking up from what the
  last pointerdown hit, the first ancestor holding exactly one video, else
  the element's first video, else the page's first. Without element full
  screen, `requestFullscreen` resolves when it found a video and rejects
  otherwise. With the browser's double click, a player that goes full
  screen on `dblclick` opens the native player too. A request whose video
  the player cannot open (a `blob:` source, none yet) leaves the page full
  screen with its own player and no in-page enlarging; one toast says why
  (`VideoReason`, C22): protected, only inside the page, or no source. On the TV (`/fullscreen`), player 1's button
  and a double click on it, and a double click on player 2 whose handler
  asks for the container of both players, each opened the player's own
  video. Each video gets an id in a WeakMap
  so the browser can find it again.
- **Full-Screen Player** (owner, 2026-11-08): Settings > General, and per
  site in This Site > Page and THIS SITE's Site's Player button, choose what
  a page's `requestFullscreen` does: Native Player (the default, as above)
  or Site's Player, where the element only goes full screen in WebKit and
  the site's own controls stay (no native player over it). The owner hit
  the native player with every double click on a player that goes full
  screen on `dblclick`. The script posts every request with the API that
  asked (`via`: `element` for `requestFullscreen` and its webkit names,
  `video` for `webkitEnterFullscreen`; `PageFunctions.fullscreenRequests`),
  and the tab decides from the page's site (`FullScreenPlayer`,
  `BrowserSettings.fullScreenPlayer(for:isPrivate:)`), so a change applies
  at once, needs no reload and covers the site's frames from other origins
  too. A video's own `webkitEnterFullscreen` opens the native player in
  both modes: WebKit's own video full screen fails on tvOS (above), so
  there is nothing to leave it to; the rows' "about" line says so. Play
  Video and a held Play/Pause open the native player in both modes too; over
  a page that is full screen with the site's player, closing it leaves the
  page full screen. A private tab's choice is kept in memory for private
  tabs only, like every This Site choice. In the simulator (tvOS 27.2,
  `/fullscreen`): with Native Player, player 1's Full button and a double
  click on it opened the native player; with Site's Player (set from THIS
  SITE), the same button made `p1` full screen with the page's own Play and
  Full buttons and WebKit's ×, a double click on player 2 made `stage` full
  screen, the log said `Page full screen left to the site's player`, the
  pointer clicked Play there (the video played), and Menu brought the page
  back (`element=none`). Play Video from the menu over that full screen
  opened the native player, and closing it left the page full screen.
  `testPageFullScreenOpensTheNativePlayer` and
  `testSitesPlayerKeepsThePageFullScreen` check both modes
  (`/fullscreen?anyclick=1`).
- **When You Start a Video** (owner, 2026-11-15, for film sites):
  Settings > General, after Full-Screen Player, and per site in This Site
  and Website Settings: Play in the Page (the default) or Open the Native
  Player. With the native player, a video the viewer starts opens in it as
  it starts, without Play Video or a held Play/Pause. The video script
  reports each video's `play` and again its `playing`, in every frame
  (`PageFunctions.startedVideos`), with only its size in CSS pixels,
  whether it is muted (or at volume 0) and loops, and an ad mark; the tab
  decides from the page's site (`VideoStart`, `NativeOnPlay`,
  `BrowserSettings.videoStart(for:isPrivate:)`), so a change applies at
  once. It opens when the start comes within 5 s of the browser's click
  (`NativePlayback.pageRequestWindow`, as a full-screen request), and the
  video is at least 200 by 112 CSS pixels, not a muted loop, and not named
  like an ad. The ad test is names only (`PageFunctions.looksLikeAdVideo`):
  an id or class word of the video or its five nearest ancestors below the
  body that is `ad`, `ads`, `advert`, `preroll`, `midroll`, `postroll`,
  `vast` or `ima`, alone or between dashes and underscores
  (`vjs-ad-playing`, `jw-flag-ads`, `ima-ad-container`). Then the tab asks
  for the video (`describe`: source, time, tracks, what a full-screen
  request sends) and hands it to the same player path with the trigger
  `pagePlay`, which plays. A `blob:` video plays the captured stream when
  there is one (`StreamCapture.source`, as Play Video does); with no
  source the player can open, the video stays in the page, with a toast
  saying why only while the page is full screen (as is a clip under a
  minute, C22), and the click is kept for the `playing` that follows, by when the
  player's stream may have been captured. The click is used up once the
  player opens, so a page that starts the video again after the hand-back
  (its own resume, the live stream's ladder) does not open the player
  again; Play Video and a held Play/Pause use it up too, so the play that
  `VideoActivation` gives a `preload=none` video does not open a second
  one. Closing hands back as Play Video does: the page's video paused at
  the player's time.
  **At once on Select** (owner, 2026-11-15, second round: Nebula's speed).
  Before the browser sends a Select's click (the pointer's, or smart
  focus's on the ring), it asks the page what is there (`__wbVideo.at`,
  `PageFunctions.selectedVideo`): the video itself or something inside
  it, or a play control (`looksLikePlayControl`, the control or one of its
  three nearest ancestors) whose nearest container with a video holds
  exactly one. When that video is paused, is no preview or ad, and the
  player can open its address now (its own http(s) source, or the stream
  the page loaded for a `blob:` one), the native player opens at once and
  the page gets no click (`NativeOnPlay.opensAtSelect`). The page is kept
  from the click, as Nebula keeps the press: the click would start the
  page's own copy under the player (sound twice until the browser pauses
  it) and run whatever the overlay does on a click, an ad's pop-up
  included, while the player already has the address and needs nothing
  from the page. A bare overlay over the video, a play button whose
  container holds two videos, a playing video and a video with no address
  yet go to the page as before, and the start decides. On a site set to
  Play in the Page the question is not asked, so Select there costs
  nothing more. Measured in the simulator (tvOS 27.2, `/play-native`
  from the local test server, three runs of each, 2026-11-15): the page
  answered in 2 to 12 ms and the player was presented 101 to 484 ms after
  Select; a film that gets its address on the click, which waits for its
  start, was handed to the player 245 to 563 ms after the click. By the UI
  test's clock (press to focus on the player, AVKit's animation and the
  test's polling included) the ready film took 1.6 to 1.7 s and the one
  that waits 1.1 to 1.4 s. So from a local server, where the page starts a
  video within half a second, Select-first is not faster; what it removes
  is the wait on the page (a slow start, a player's own delays) and the
  page's copy playing under the player. The time against a real film
  site's start is not measured.
  **Pre-rolls** (same round). A video that starts after the click and is
  named like an ad, or is 60 s or shorter (`NativeOnPlay.shortClip`: an ad
  its player does not name), stays in the page and holds the click's
  window open in its frame (`PrerollHold`): 90 s after the latest ad
  there, an ad pod renewing it, and never past 180 s after the click. A
  `play` before the video knows its length waits for its `playing`, so a
  short ad is not taken for the film. That `playing` counts even when it
  comes after the 5 s window, up to 30 s after the click
  (`AwaitedStart`, 2026-12-06): only that video's, in its frame, while
  the click is the last one and unused, and it still passes every other
  test. A film from a slow host starts well after the click: on the
  Internet Archive in the simulator its `playing` came 21 s after it, so
  the film stayed in the page
  ([bug](bugs/2026-12-06-play-video-misses-internet-archive-player.md);
  `testSlowFilmStartedInAShadowRootOpensTheNativePlayer`, `/shadow-video`
  with `&slow=7`). While the hold lasts, a start in the
  same frame that passes the other tests opens in the native player: the
  film after the ad. The ad never does. Opening the player, a new
  document, Play Video and a held Play/Pause end the hold. The cost: a
  short video the viewer starts with a click on a site set to Open the
  Native Player plays in the page, unless Select finds it ready, which
  opens it at once.
  In smart focus Select clicks the ring's element, so on such a site a
  film goes ring, Select, native player. Nebula has the idea as one switch
  for every site, "Full Screen Player: On" (off by default;
  `BrowserVideoPlaybackCoordinator`'s `handleSelectPressForVideoAtDOMPoint`):
  a Select press on a video, or on what looks like its play control, opens
  the native player instead of reaching the page, priming or clicking the
  page's own controls first when the video has no address. We took the
  idea, its default (off), the preview rule its media bridge uses (200 by
  112, muted loops) and, in the second round, the press kept from the page
  for a video that is ready. For a video that is not ready, this browser
  lets the page have its click and follows the start instead, so a player
  that sets its source on the click, plays an ad first or loads lazily is
  followed without the browser driving the page's controls. Not seen: an
  ad over 60 s in a player whose names say nothing, a film whose `play`
  itself comes more than 5 s after the click with no ad before it, a film
  whose `playing` comes more than 30 s after it, and
  a start from a Play/Pause press (only a click counts). A private tab's
  choice is kept in memory for private tabs only, like every This Site
  choice. In the simulator (tvOS 27.2, `/play-native`):
  `PlaybackHardening` `testReadyVideoOpensAtOnceOnSelect`,
  `testStartedVideoOpensTheNativePlayerOnItsSite` (`?kind=lazy`),
  `testFilmAfterANamedPrerollOpensTheNativePlayer`,
  `testFilmAfterAnUnnamedPrerollOpensTheNativePlayer`,
  `testStartedVideoPlaysInThePageByDefault`,
  `testMutedPreviewNeverOpensTheNativePlayer` and
  `testSelectOnThePlayerInSmartFocusOpensTheNativePlayer`.
- Three ways in: the page's full-screen button (either kind of request), Play Video in the
  menu's context slot (shown when the page has a video or a captured stream), and
  holding Play/Pause (the video under the pointer, else the one the user
  means among several: `PageFunctions.chooseVideo` skips videos under
  200 by 112 points and muted loops while another remains, puts a playing
  video before a paused one, then takes the nearest to the pointer by
  edge distance, so a control bar under a video counts, or without a
  pointer the largest; after Nebula. Before, it was the playing one, else
  the largest, so a muted preview loop won. On the TV, `/multi-video`:
  Play Video took the large paused video A over the playing muted loop C,
  and a held Play/Pause on B's control bar took B). A page's request counts only within 5 s of a click the
  browser sent (`NativePlayback` in BrowserCore). Play Video and the held
  button also reach videos in same-origin frames: the main frame's script
  walks into them and hands out ids like `1.0:5` (frame path, then the
  frame's own id), which the pause and handback scripts route back to that
  frame (`PageFunctions.videoRoute`). A frame from another origin is reached
  only through its own full-screen button.
- **Videos in shadow roots** (2026-12-06). A player built as a web
  component keeps its `<video>` in its own shadow root: the Internet
  Archive's `<play-av>` (a Lit element) holds JW Player's video in an open
  one. The document's `querySelectorAll` does not look there, and media
  events are not composed, so a `play` inside the root never reaches a
  listener on the document; Play Video found no video and a started film
  stayed in the page
  ([bug](bugs/2026-12-06-play-video-misses-internet-archive-player.md)).
  The video bridge now walks the shadow roots a page made wherever it
  looks for videos (`PageFunctions.shadowRoots`, `deepVideos`): Play Video,
  the held press, a Select's video, a video's id for pause, describe and
  the hand-back, a full-screen request's video and the hand-back ladder's
  fallback. Walking up (a play control's player, the ad names, the last
  pointerdown's player) steps from a root to its host (`composedParent`),
  and the point test steps into roots. The bridge's world reads closed
  roots on tvOS 27 (`allowAccessingClosedShadowRoots`), so closed ones are
  reached too; only a custom element or an element `attachShadow` accepts
  counts as a host, since that world also answers the user agent's own
  roots inside `<video>` and `<input>` (`PageFunctions.pageShadowRoot`, the
  rule `PagePointer.deepElement` uses). On tvOS 26 the bridge runs in the
  client world, which reads open roots only. For When You Start a Video,
  `startedVideos` returns a `watch(root)` that gives a shadow root the same
  capturing `play` and `playing` listeners as the document, once per root;
  the bridge hands it every root at `DOMContentLoaded`, at `load`, and
  after each pointerdown at once, after the click's handlers (a 0 ms
  timer) and 0.3, 1 and 3 s later, within the 5 s a start counts. A video
  slotted into a root from the light tree passes that root and is reported
  only at the document. The Left and Right skip's video (`screenVideo`)
  looks into open roots too, since `fullscreenElement` names the host when
  an element inside a root went full screen. Each walk is one
  `querySelectorAll('*')` per tree, so it costs in step with the page's
  size, and runs only when the browser asks or after a click, not on every
  change of the page. The ways compared:

  | Way | Reach | Cost per page | What a page could notice |
  | --- | --- | --- | --- |
  | Walk shadow roots from the bridge's world (chosen) | The element itself, before it plays: pause, time, tracks, priming, hand-back. Open roots everywhere, closed ones on tvOS 27 | A walk of the DOM on Play Video and a Select, and five after each click; one listener pair per root | Nothing: the walk, the listeners and the timers live in the browser's world, and nothing is added to the page's |
  | Stream capture: also count media loads (runner-up) | Any frame, any root, also closed on tvOS 26: resource timing lists the film's MP4 with the initiator `video` (measured on the Internet Archive, tvOS 27.2 simulator). Only once the page starts loading it (not a `preload=none` video before play), and only an address: no element to pause or hand back, no tracks, no start event | None beyond the observer the capture already has | Nothing |
  | Ask WebKit about the page's media | `WKWebView` says only whether media plays (`requestMediaPlaybackState`), not which element or address; no API lists the page's media elements | | |

  Not covered: a frame inside a shadow root (`window.frames` lists only
  the document tree's frames), a component whose root appears after the
  click's 3 s look and starts with no click in between, a page that stops
  `pointerdown` at the window before the bridge sees it (the load sweeps
  still ran). Now Playing's media report and the phone remote's video
  (`mediaState`, `PhoneMediaScript`) asked the document only until
  2026-12-18; they now take the bridge's roots and finder
  ([bug](bugs/2026-12-18-now-playing-misses-shadow-root-videos.md)). In
  the simulator (tvOS 27.2, `/shadow-video`):
  `PlaybackHardening` `testPlayVideoReachesAVideoInAnOpenShadowRoot`,
  `…InAClosedShadowRoot`, `…InANestedWebComponent`,
  `testPlayVideoReachesAShadowRootVideoInASameOriginFrame`, and
  `testStartInAnOpenShadowRootOpensTheNativePlayer`, `…InAClosedShadowRoot…`,
  `…InANestedWebComponent…`, `…InASameOriginFrame…` and
  `testStartInAPlayerBuiltOnTheClickOpensTheNativePlayer`.
- A video without a source yet is helped first (`VideoActivation`, after
  Nebula's priming and `activateVideoTargetAtDOMPoint`): a `preload=none`
  video is played and paused, and the browser asks for its source every
  0.1 s for up to 0.75 s; then the play control nearest the video's middle
  among its four nearest ancestors (`PageFunctions.looksLikePlayControl`:
  play, watch or resume in its id, class, label or title, or a player's
  whole label for Play in another language, "Wiedergabe" or "再生"; not
  close or pause, in any language), else what is under the pointer, gets the browser's click, with up
  to 1.5 s for a source. Of two controls one inside the other, the inner
  one gets it: a click bubbles out to the container, never in to a
  listener on the icon, and JW Player listens on the icon
  ([bug](bugs/2026-12-18-play-video-clicks-the-icon-container.md),
  `/lazy-video?kind=nested`). These clicks do not count as the user's for
  pop-ups or full-screen requests. On the TV, `/lazy-video?kind=overlay`
  played after the overlay click and `?kind=preload` after the priming.
- The browser pauses the page video, suspends the page's media so the page
  cannot start it again under the player (Page media, "Suspended, not
  paused"), and starts the native player at the page's time; it plays
  unless the page's own button asked for a paused video. AVKit's
  transport bar gives play, pause, skip and scrubbing with the Siri
  Remote.
- When the player closes (or Picture in Picture ends without coming back),
  the page's media is resumed and the page video moves to the native
  position. For a video in a subframe this runs in that frame through
  `evaluateJavaScript:inFrame:inContentWorld:completionHandler:`.
- Then a short ladder checks that the video came back (`HandbackReattach`
  in BrowserCore, C16, after jacknjill's Nebula branch). Two kinds did
  not: a live stream, left paused at the moment the player opened, and a
  video whose player tore it down when the page went hidden under the
  native player (see Page media, "What the page is told") and loaded it
  again at a moment its host refused it (busy, or a token that ran out):
  the page showed a black box with a load error, and moving its time did
  nothing. A live stream (the player's item had an indefinite
  duration) is not moved to the player's time, which means nothing in the
  page; it goes to its live edge (`seekable.end`) and plays again when the
  player was playing as it closed. Any other video is back once it has its
  picture (`readyState` 2) and stays paused, as before. While it is not
  back, the video is loaded again at about 1.5, 4 and 9 s (a `preload=none`
  one switched to `auto`, a video seeking with its data on the way left
  until the next step) and, once its metadata is in, moved to the player's
  position or the live edge; a last look at 12 s only reports. A video
  gone from the page is replaced by the page's largest one, for a player
  that made a new element. The hand-back also tells the bridge how long the
  player found the video (`PageVideo.lengths`). An element that cannot open
  its source, a DASH manifest, never learns its length, and without one a
  film left at its end does not read as ended
  ([bug](bugs/2026-12-23-dash-film-ends-at-once-when-played-again.md)).
  The ladder stops as soon as the video is back,
  never acts while the page's media is suspended (the menu, another tab,
  the player again), and ends with a new document. The log names the
  outcome without an address: `Hand-back: the page's live stream went to
  its live edge`, `… came back after 2 reloads`, `… did not come back
  after 3 reloads`. In the simulator (tvOS 27.2, 2026-11-09):
  `/reattach?kind=live` stayed paused after the player before, and played
  at the live edge after; `/reattach?kind=reset` (torn down under the
  player while its host refused it for 4 s) showed its picture at the
  player's position after
  (`PlaybackHardening.testLiveStreamPlaysAgainAfterTheNativePlayer`,
  `testBrokenVideoComesBackAfterTheNativePlayer`). A `load()` on a
  `preload=none` video does not free it in tvOS 27.2: WebKit loads it
  again anyway (`readyState` back to 4).
- **Full Screen Like an iPhone** (2026-12-13): Settings > General, on by
  default, and per site in This Site > Page and Website Settings. Pages are
  told that element full screen is off: `document.fullscreenEnabled` and
  `webkitFullscreenEnabled` answer false (`PageFunctions.iPhoneFullScreen`,
  a per-load script in the page's world and every frame, decided by the
  main page's site, so a change reloads the page). `requestFullscreen`
  still works for a page that calls it without asking. A film site's
  player adds its subtitles as a `<track kind=subtitles>` only where the
  device looks like an iPhone or iPad (ours reports MacIntel with touch
  points), both flags are false and the video has `webkitEnterFullscreen`.
  Anywhere else it draws them into the page, where the native player never
  sees them
  ([`2026-12-13-script-drawn-subtitles-not-in-native-player.md`](bugs/2026-12-13-script-drawn-subtitles-not-in-native-player.md)).
  With the setting, the page also gets `webkitbeginfullscreen` when the
  native player opens for its video and `webkitendfullscreen` when it
  closes. `webkitDisplayingFullscreen` and `webkitPresentationMode`
  (`fullscreen`, else WebKit's own) agree with them throughout (the
  bridge's `pause` and `restore`, `PageFunctions.fullscreenEvent`).
  The begin event reaches the video before the player reads its tracks, so
  a track the page shows on begin starts on in the player
  (`PageVideo.startingSubtitles`). It ranks after a track the page already
  showed and the page's own captions button, and after the viewer's
  remembered choice (Off stays off), and before the system's caption
  language. The owner chose this on 2026-12-17: when the viewer picked
  Off, subtitles stay off until they turn them on. For one night before
  that (`cf83ec94`, reverted) a track shown on begin won over a remembered
  Off, because a film site shows its track on begin only while its own
  subtitle switch is on, and an Off picked on some other video left that
  site's Turkish lines off on the play-button path while Play Video after
  the hand-back showed them. A text track WebKit built from the media itself (an HLS
  subtitle rendition: no `<track>` owns it, and it has WebKit's numeric
  `id`) is no page track and takes no part in this
  (`PageTextTrack.isFromMedia`): the player gets that rendition from
  AVFoundation. Counted as the page's, it beat a remembered stream
  subtitle whenever WebKit had shown it and loaded its cues first
  ([`2026-12-14-hls-subtitle-race.md`](bugs/2026-12-14-hls-subtitle-race.md)).
  The end event never goes to the video itself. WebKit's
  `HTMLMediaElement::dispatchEvent` answers a `webkitendfullscreen` there
  with an exit from video full screen (`HTMLMediaElement.cpp`, WebKit
  7625.2.8.13.1), and in tvOS 27.2 the video then stops drawing: blank in
  the page, black when enlarged again, its time still running, until
  `load()`. That is why both events were dropped on 2026-11-07 (dbf03728):
  a test page kept its video through the same CSS without the event and
  lost it with the event alone. Now the end event goes to the video's user
  agent shadow root, `composed`, so it reaches the page's listeners on the
  video with the video as its target, and the media element never handles
  it. The bridge's world reads that root (closed roots, tvOS 27). A video
  that never showed its controls has no root until `controls` is set, so
  the bridge sets the attribute and puts it back at once. With no root at
  all the page gets no end event. The log names the route: `Hand-back: the
  page was told its video left full screen (shadow)`, or `controls`, or
  `none`. In the simulator (tvOS 27.2, 2026-12-13), `/iphone-subtitles`
  added its track, the player started on Türkçe without the Subtitles
  menu, and the page heard both events (`shadow`). `/fullscreen`'s
  videos, which have no `controls`, got the end event by `controls` and
  stayed drawn, without controls.
  On the Apple TV (2026-12-13, ed17b25c) the film site's player showed
  its Turkish subtitles in the native player, and after three skips
  forward the lines matched the subtitle file's cue times (a cue from
  15:53.87 to 15:55.22 showed at 15:54, the next, from 15:56.91, at
  15:57). That player adds its track only after its own play button
  starts it and while its own subtitle choice is on, which it is by
  default for a film in its original language; a dubbed one gets only
  the forced Turkish subtitles. Play Video on a page whose player was
  never started finds no track, so the film starts from the site's play
  button: with When You Start a Video set to Open the Native Player, that
  press opens the player with the track. Play Video reaches a player in
  a frame from another site too: when the main frame has no video, it
  asks the frames that reported media for theirs, a playing one first
  (`BrowserTab.pickFramedVideo`). Before that it played the stream the
  frame had loaded, with no tracks and no events
  (`testIPhoneOnlySubtitlesInAFrameFromAnotherSite`).
  What the answer costs: a page that checks `fullscreenEnabled` before its
  own full-screen button hides the button or does nothing. In the
  simulator (2026-12-13, setting on against off), the screenfull library's
  demo said "Supported/allowed: false" and its Request button did nothing;
  off, it made its container full screen. Video players were not hurt:
  YouTube's mobile page kept its Enter full screen button, which opened the
  native player, and the Internet Archive's embedded JW Player kept its
  button, which made its container full screen through `requestFullscreen`
  and opened the native player. So the default is on for every site, and a
  game, slide show or gallery that loses its button gets it back with This
  Site > Full Screen Like an iPhone > Off. With the setting off, pages see
  element full screen as WebKit has it and get neither event.
  Tests: `PlaybackHardening.testIPhoneOnlySubtitlesShowWithoutTheMenu`,
  `testWithoutIPhoneFullScreenTheFetchedFileStillShows`,
  `testHLSSubtitleRenditionWithIPhoneFullScreen` (WebKit loaded the
  rendition first), `testHLSSubtitleRenditionBeforeWebKitLoadsIt` (it did
  not), and
  `IPhoneFullScreenTests.swift`.
- **A wrapper around another site's player frame** (2026-12-16). A film
  site's page embeds a player from another site in a frame and asks
  full screen for its own wrapper around that frame. The page's document
  holds no video there, so `PageFunctions.fullscreenVideo` fell back to the
  document's first video (a muted preview, or none) and the site's player
  went full screen in WebKit. Now, when the requested element holds no
  video, the bridge names the frames inside it, the largest first
  (`PageFunctions.fullscreenFrames`, at most 8, paths as in
  `PageFunctions.framePath`), and posts them instead
  (`{via: 'element', frames: [...]}`). The tab asks those frames, and the
  frames inside them, for their main video as Play Video does, a playing
  one first (`BrowserTab.pickFramedVideo(inside:)`, frames as they
  reported their path), and opens the native player for it with that
  frame's tracks, Referer and full-screen events. The click rule is the
  same as for any page request. TV Bro has the same case (`e0a6bcc`): it
  asks the frames by `postMessage`; ours sends the page nothing and
  reuses the frames the browser already knows. Tests:
  `FramedFullScreenTests.swift`,
  `PlaybackHardening.testWrapperOfAPlayerFrameOpensTheFramesVideo`,
  `testWrapperOfANestedPlayerFrameOpensItsVideo` (test page
  `/wrapped-player`).
- **Subtitle files the page fetched** (2026-12-16). A player that fetches
  its subtitle file by script and draws the lines itself gives its video
  no track, so the native player had none
  ([`2026-12-13-script-drawn-subtitles-not-in-native-player.md`](bugs/2026-12-13-script-drawn-subtitles-not-in-native-player.md),
  the first option). A page-world hook in the video shim
  (`FetchedSubtitles.hook`) looks at what the page's script reads:
  `Response.text()` and `arrayBuffer()`, and an `XMLHttpRequest`'s
  `responseText` and `response` once it is done. The first 2,048
  characters decide, not the content type or the address: a body that
  starts with `WEBVTT` (a byte order mark allowed) or with a SubRip cue is
  noted with the response's address; seek-preview sprites (`#xywh=`) and
  HLS subtitle segments (`X-TIMESTAMP-MAP`) are not. The hook wraps the
  readers, not `fetch` or `open`, so it reads no body the page did not
  read and returns the page's own promise; its replacements are proxies
  that read as native code, like the shim's (`PageFunctions.replaceBuiltIn`).
  It goes in only once the
  frame has a video: the bridge sees a video's `loadstart`, or finds a
  video at `DOMContentLoaded`, at `load` or after a click
  (`FetchedSubtitles.whenVideo`), and tells the shim with an event of the
  channel. A page without a video finds all four readers WebKit's own; a
  frame with one finds them replaced from then on, beside the shim's
  functions, and a file read before its video came is not seen
  ([`2026-12-17-fetched-subtitle-hooks-on-every-page.md`](bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md)).
  It tells the bridge by an
  event with a random name at the window, which the bridge stops. Each
  frame keeps its last 8 files, the newest last (`FetchedSubtitles.keep`),
  and sends them with its video (`PageVideo.fetchedFiles`). The player
  offers them only when the video has no subtitle track of its own, so a
  page that also adds a `<track>` (with Full Screen Like an iPhone) shows
  each subtitle once. They are fetched again as a `<track>` file is, with
  the video's frame as Referer, and read as SubRip or WebVTT
  (`SubtitleFile.read`). The name is the language an address names
  (`lang=tr`, `film_tr.vtt`, `subs-eng.srt`), else Subtitles, numbered when
  two share one. The newest file starts on, after a track the page shows
  on begin and after the viewer's remembered choice (Off stays off), since
  the page drew that one last. Nothing of it is stored: a private tab's
  files live in the page and the player only, and the log counts them
  without addresses (`Native player: the page fetched N subtitle file(s);
  M offered beside K track(s) of its own`). Only files read before the
  player opens are seen. Looked at and not taken: wrapping `fetch` (a
  well-known fingerprint, and the body would have to be copied), and TV
  Bro's resource timing by extension (`.vtt`, `.srt`), which misses
  tokenised addresses with no extension; WebKit gives no content type
  for an entry. Tests: `FetchedSubtitlesTests.swift`,
  `PlaybackHardening.testSubtitlesThePageFetchedShowInTheNativePlayer`,
  `testSubRipAFrameFetchedShowsWithTheFramesReferer`,
  `testFetchedFileWithAPageTrackIsOfferedOnce`,
  `testWithoutIPhoneFullScreenTheFetchedFileStillShows` (test page
  `/fetched-subtitles`, and `/iphone-subtitles` with the setting off).
  On the Apple TV (2026-12-17, tvOS 27.2), with the film site's embedded
  player and Full Screen Like an iPhone on: after the site's own play
  button and Play Video, the log said `the page fetched 1 subtitle
  file(s); 0 offered beside 1 track(s) of its own`, so the hook saw the
  player's file in a frame from another site and the menu kept one
  Turkish entry. The Turkish lines showed after four long skips forward
  and two back. The first opening, by When You Start a Video 43 ms after
  the play button, had none; the cause turned out to be a remembered Off
  (the next item's Apple TV note). The local test pages were not tried on the
  TV: the Mac's test server got no request over the network that day.
- **Subtitles that come after the player opened** (2026-12-17). When You
  Start a Video opens the player as the page's video starts, and a film
  site's player fetches its file or adds its track only then: on the Apple
  TV the player opened 43 ms after the site's play button, with no
  subtitles. Now, while the native player shows a video, its bridge
  watches it (`LateSubtitles.watch`): a text track added to the video, a
  `<track>` in it that loads, or a subtitle file its frame's script reads
  posts the video again, 300 ms after the last change
  (`{via: 'subtitles', video: {...}}`, only for a video in the bridge's
  `native` set). The player adds what it lacks, named by address, else by
  kind, label and language (`LateSubtitles.plan`). A new track turns on
  only while nothing shows, the viewer has picked nothing in this player
  (Off included, in the menu or from the phone) and the remembered choice
  is not Off, not even for a track the page shows (owner, 2026-12-17);
  which one: the remembered language, else one the page shows, else the
  newest fetched file, else the first. A choice the player made
  this way is not remembered as the viewer's. The page's own track after
  the player took the fetched copy of its file replaces that copy, so the
  menu lists it once. The same covers a track a page adds in or after
  `webkitbeginfullscreen` (Full Screen Like an iPhone): the player read the
  video before it told the page, so even a track added within the begin
  event comes this way. What came between the app reading the video and
  the pause (a file the player fetched as its video started, the first
  thing the Apple TV run found missing) is posted once as the player opens,
  and what the player already has changes nothing. The log
  says `Native player: N subtitle track(s) arrived after it opened (K
  fetched)`, with `the fetched copies gone` and `turned on` or `left off`.
  On the Apple TV the film site's play button opened the player with no
  subtitles (2026-12-17), and nothing arrived late. Nothing had to: in the
  simulator the same film and an episode of a series, in a normal and a
  private tab, on main with and without this item, had the site's track
  in the video as the player opened (hidden, shown on begin), and the
  player started on it and drew its cues. Seeded with a remembered Off,
  the same opening started without subtitles, as on the TV: a remembered
  Off beats a track shown on begin (8686e6e4; the owner kept it so on
  2026-12-17, Full Screen Like an iPhone, above). Play Video after the
  hand-back showed them because the track was then already showing, which
  ranks above the remembered choice. The log names the rule that decided:
  `Native player: N page subtitle track(s), starts on one: shown on
  begin`, or `starts off: remembered Off`, with `, over a remembered Off`
  when a track the page already shows starts on despite one
  (`PageVideo.SubtitleStartRule`;
  `PlaybackHardening.testRememberedOffKeepsTheBeginTrackOff`,
  `testRememberedOffKeepsTracksThePageDoesNotShowOff`).
  Tests: `LateSubtitlesTests.swift`,
  `PlaybackHardening.testFetchedFileAfterTheStartReachesTheOpenPlayer`,
  `testTrackAddedAfterTheStartReachesTheOpenPlayer`,
  `testTrackAddedAfterTheBeginEventReachesTheOpenPlayer`,
  `testOwnTrackAfterTheFetchedFileTakesItsPlace` (test page
  `/late-subtitles`).
- **Caption lists of page players** (C14, 2026-12-18). JW Player and
  video.js with its own text tracks draw the language shown from the one
  file they fetched and give the video no `<track>` for the rest of their
  list; PlayerJS keeps its list in its setup string. The native player
  had at most the fetched file, with no name (the item above). Now each
  frame's bridge asks the shim, in the page's world, for the list of the
  player around a video when the video loads, plays or is read
  (`PlayerCaptions.reader`, an event of the channel at the video, answered
  later at the window): JW Player's `jwplayer(id).getPlaylistItem().tracks`
  (`file`, `label`, `kind`, `default`) and the one `getCaptionsList()` and
  `getCurrentCaptions()` say is shown, and video.js's
  `videojs.getPlayer(element).textTracks()`, the ones with a `src`. The
  bridge reads a PlayerJS list itself, from the frame's inline scripts
  that name `Playerjs`: the `subtitle` string ("[English]address,[Türkçe]
  address") and `default_subtitle` (`PlayerCaptions.playerJSConfig`), so
  the page's world sees nothing of it. The video sends the list
  (`PageVideo.playerTracks`); the player adds each file after the video's
  own tracks, with the player's name, the language from the player or the
  address, read as WebVTT or SubRip and fetched with the frame's Referer as
  any `<track>` file; one whose file or name a track of the video's
  already has is left out, and the fetched files then are too, since the
  list names them. The one the player shows starts, after the remembered
  choice and a track the page shows on begin
  (`SubtitleStartRule.playerShows`). A list that comes after the player
  opened arrives through the late path above. The shim calls each of the
  page's functions from a promise job, bound, so it finds no frame of
  the browser's script in its stack and `caller` null (a getter video.js
  defines on a track, `label` or `mode`, does run from the shim's frame),
  and it replaces nothing; what a page can see is that its player's
  methods were called. For video.js it takes the tracks' `src`, else
  `remoteTextTrackEls()`; the documented API names `src` only as an
  option.
  The log says `Native player: the page's player (jw) lists N subtitle
  file(s); M offered beside K other track(s)`. Plyr is not read: it
  gives the video a `<track>` per language, which the player reads
  already. Not read: a JW Player or video.js inside a closed shadow root
  whose host is outside the player's element, a PlayerJS list in a file
  its script loads or in the video's address, and players with other
  APIs. Full Screen Like an iPhone already brought the film site's shown
  language as a `<track>` (the item on it); the list adds the languages
  not shown. The comparison of ways is in
  [c14-subtitles-page-players.md](roadmap/candidates/c14-subtitles-page-players.md).
  Tests: `PlayerCaptionsTests.swift` (the reader against stand-ins of both
  APIs, in JavaScriptCore, with the stack and `caller` check; the PlayerJS
  setup; the merge),
  `PlaybackHardening.testCaptionsOfAFramedJWLikePlayerReachTheNativePlayer`,
  `testCaptionsOfAFramedVideoJSLikePlayerReachTheNativePlayer`,
  `testCaptionsOfAFramedPlayerJSSetupReachTheNativePlayer` (test page
  `/player-captions`).
- A video opened again from its start (the page at less than 5 s) starts
  where the player last stopped in it, if that was saved (see
  [`storage.md`](storage.md#the-churn-suite)). The position is saved
  when the player closes and every 10 s while it plays, and the key leaves
  out the source's query and host within its site, so a signed or
  rotating address still matches (on the TV, `/video?signed=1`: played
  16 s, killed the app, relaunched with a new token: the player resumed
  at 10 s). AVKit has no public
  Resume / Start Over prompt: the tvOS 27.2 SDK's `AVPlayerViewController`
  has no start-time or resume property, and its info panel's default
  action is "Play From Beginning" (`infoViewActions`). So the player shows
  a Start Over contextual action (`contextualActions`, the control behind
  "Skip Intro") for 12 seconds, and the info panel keeps its own action.
- The transport bar has no skip buttons of ours. AVKit already skips
  10 s on a click on the clickpad's left or right edge; tvOS 27.2's SDK has
  no visible skip control to switch on (`skippingBehavior` and
  `isSkipForwardEnabled`/`isSkipBackwardEnabled` change only what those
  clicks do and their indicator). Skip Back and Skip Forward 10 Seconds
  were two `transportBarCustomMenuItems` actions from 2026-11-15 (C12)
  until the owner had them removed on 2026-11-16: the edge click does the
  same, and Apple's TV app has no such buttons. The phone remote's skip
  still seeks exactly (zero tolerance) within `MediaSeek`'s rule
  (`NativeVideoPlayer.skip(by:)`).
- When AVPlayer cannot play the video (the item fails, or fails to play
  to the end), the player shows "Can't Play This Video" with the error's
  own description and the video's host; OK closes the player. A failure
  that comes while the player is still animating in waits until it shows,
  and one alert is shown per session (`PlaybackFailure` in BrowserCore,
  after Eugene's `pendingFailureError`). Before, failures went only to
  the diagnostics log. On the TV, `/broken-video` showed "Operation
  Stopped" and the Mac's address, and OK returned to the page.
  A format Apple TV cannot decode (an MKV file, a codec it lacks) says
  "Apple TV can't play this video's format." and offers Play in the Page,
  which closes the player and plays the video in the page's own player;
  a network the player waited for in vain says "The network or the
  video's server stopped answering." Other failures keep the system's
  text (2026-12-13, `testAFormatAppleTVCannotPlaySaysSo` on
  `/faults?mode=codec`).
- **Recovery ladder** (2026-12-13,
  [research](research/2026-12-13-player-error-recovery.md)). Before the
  alert, the player tries to recover. `PlaybackRecovery` in BrowserCore
  sorts each failure (network, expired address, server busy, not found,
  media services reset, decoder busy, format, DRM, live behind, stall,
  file changed, other) and returns the next step. One budget covers the
  player: five steps within 45 s of the first failure, time spent
  waiting for the network not counted, renewed after 180 s of playback.
  A broken stream reaches the alert in seconds. The steps:
  - A stream whose segments sit on several hosts moves a refusing host's
    segments to the others (Segments on several hosts, below).
  - Network: the player waits for `NWPathMonitor` and probes the video's
    host (1, 2, 4, then every 5 s, up to 120 s), then makes a new item
    at the position. AVFoundation alone gave up 30 s into an outage and
    stayed paused after the network came back.
  - 401, 403, 410 or 404: the loader loads the stream again from its root
    address with the same request rules, which brings fresh segment
    addresses; if that fails too, the player asks the page for a fresh
    address. The browser reloads the page (or the frame the video came
    from) under the player, takes the first new `<video>` or settled
    playlist from `StreamCapture`, pauses the page and plays the new
    address at the position. AirSurf does the same; the idea is noted in
    [SOURCES.md](SOURCES.md), no code came from it. In the simulator the
    small test page gave its fresh address 337 ms after the reload.
  - 429 or 503 on one host: the server's wait (A host on its own that
    says later, below).
  - Stall: `PlaybackWatchdog` calls a stall when you asked to play and
    the clock has not moved for 20 s, or the clock ran 8 s past what is
    buffered. With the host answering, the player makes a new item at the
    position, then reloads from the root; with the host silent, it waits
    as for the network.
  - Media services reset (`-11819` or the notification): a new player
    and item at the position. Decoder busy (`-11839`): a new item after
    1 s.
  - A live stream played again after a pause, before the start of its
    window plus 10 s, seeks 6 s behind the live edge
    (`MediaSeek.liveResume`).
  - A FairPlay stream (`skd:` or `com.apple.streamingkeydelivery` in the
    playlist) or an EME video (`mediaKeys`, `webkitKeys`, an `encrypted`
    or `webkitneedkey` event) stays in the page's own player: Play Video
    plays it there, and a stream the loader finds protected after the
    hand-off goes back to the page, playing. The log says why.
  - Last, a video the browser's loader loaded plays once with
    AVFoundation's own loading, from the position, past the budget too
    (owner, 2026-12-13). This replaced the alert's Play Without Checking
    button: you had nothing to judge it by, and a file of unknown length
    (`Content-Range: …/*`) always needed it. It never runs after the
    loader refused part of the stream, for a dropped network, or for a
    protected stream.
  The log names each failure and step (`Native player: failure (stall);
  next step recreate(after: 0.0)`), without addresses. The loader retries
  on its own below the ladder: a playlist, key or init section that
  answers 408, 425, 429 or 5xx, or times out, gets two more tries after
  1 s and 2 s (`LoadRetry`, a `Retry-After` up to 10 s honoured), and
  the final error keeps the server's status; a byte range whose
  connection drops before its first byte is asked for once more. The
  test server's `/faults` page has a mode for each class, and
  `PlaybackHardening` a test for each: `testStallWithoutAnErrorPlaysOn`
  (`hang`), `testPlaysOnAfterTheNetworkComesBack` (`outage`),
  `testExpiredSegmentAddressesAreSignedAgain` (`expire`),
  `testAnExpiredPageAddressIsAskedForAgain` (`expire-all`),
  `testAPlaylistThatFailsOnceIsAskedAgain`,
  `testAKeyThatFailsOnceIsAskedAgain`,
  `testALiveStreamResumesAtItsLiveEdge` (`live`, with `-WBPlayerPause 40`
  because the simulator's remote did not pause a live item),
  `testAFairPlayStreamGoesBackToThePage` (`drm`),
  `testAnEMEVideoStaysInThePage` (`eme`),
  `testAFormatAppleTVCannotPlaySaysSo` (`codec`), and
  `testARangeDroppedBeforeItsFirstByteIsAskedAgain`
  (`/hostile-range?mode=nobytes`). Rewritten playlists never get
  `EXT-X-GAP`: the probe's VOD with one never started.
- Open in Infuse (C21, 2026-11-15): with Infuse installed
  (`canOpenURL(infuse://)`; `infuse` is in `LSApplicationQueriesSchemes`),
  Share offers Open in Infuse in its Open In group whenever Play Video has an
  http(s) address to play (the video's own, or the stream the page
  loaded), except on a page where it offers Open in YouTube (owner,
  2026-11-15: YouTube's streams most likely do not play in Infuse). Can't
  Play This Video offers it beside OK, at the player's position. The link is Infuse's documented play link
  (support.firecore.com, article 215090997, Infuse 8.4.7 and later):
  `infuse://x-callback-url/play?url=<address>&position=<whole seconds>`,
  every value percent-encoded (`InfuseLink` in BrowserCore). Only the
  address travels: the site's cookies, Referer and agent stay in the
  browser, so a video behind the site's sign-in or a hotlink check does not
  play there; the row's second line and the alert say so. A `blob:` video
  with no captured stream gets no row. VLC for Apple TV has no such link
  (VideoLAN said so), so it is not offered. In the simulator, which has no
  Infuse, the test opener (`-WBTestAppOpener YES`) showed the link for
  `/video` and for `/broken-video`'s alert
  (`testOpenInInfuseHandsOverTheVideo`, `testCantPlayThisVideoOffersInfuse`);
  Infuse itself is not tried.
- Speed: AVKit's own speed control (`AVPlayerViewController.speeds`, in the
  tvOS SDK since tvOS 16) offers 0.5×, 1×, 1.25×, 1.5× and 2×
  (`PlaybackSpeed` in BrowserCore); a rate in
  `AVPlaybackSpeed.systemDefaultSpeeds` keeps the system's name. The player
  starts at the page video's `playbackRate` when the menu has it, else at
  1×. On the way back the page gets the player's speed only if the user
  changed it there: pressing play in the page then goes on at the chosen
  speed, and a page's own speed control, which follows `playbackRate`,
  shows it. An untouched speed leaves the page's rate alone, so a page at a
  rate the menu lacks (1.75×) keeps it. Resetting to 1× was the other
  choice; it would throw away a speed the user just picked.
- Remembered player choices (C15, 2026-11-15; owner's settings the same
  day): Settings > General > Remember Subtitle Language and Remember Audio
  Language (on by default) and Remember Speed (Per Site by default, All
  Sites or Off). When the player closes, what the viewer changed in it is
  kept for the profile (`PlayerChoices` in BrowserCore,
  `BrowserSettings.playerChoices`, a small JSON value in the profile's
  defaults): the page subtitle track chosen in our Subtitles menu, or Off
  (its `srclang`; a track with no language and a file from the phone are
  not kept); for a video without page subtitles, the stream's own subtitle
  option chosen in AVKit's menu; the stream's audio option; and the speed,
  per site (the site as This Site counts it; normal speed forgets it; the
  newest 60 sites) or for all sites. The next video starts with them where
  it has them: the subtitle track of that language (the same tag first,
  then the same language, so `en-US` finds `en`), the audio option of that
  language once the item is ready (`AVPlayerItem.select(_:in:)`), the speed
  when the menu offers it. A track the page itself shows wins over a
  remembered subtitle choice; one it shows on begin with Full Screen Like
  an iPhone does not (owner, 2026-12-17: a remembered Off stays off); a track WebKit built from the stream's own
  rendition does not count as the page's, so the remembered choice picks
  the stream's option. Forced subtitle options are never chosen. A
  private tab applies what was kept and keeps nothing (owner: private tabs
  store nothing). Clear History empties it; Clear Site Data forgets the
  site's speed. Only the change is kept, read as the player closes, so a
  language AVKit chose by itself (the system's Audio Language, Closed
  Captions) is not taken for the viewer's. In the simulator (tvOS 27.2,
  `/player-choices`, English and Turkish page tracks, neither shown):
  Türkçe chosen and the player closed, the next opening showed "Turkish
  subtitle" by itself (`PlaybackHardening.testChosenSubtitleLanguageIsRemembered`).
  A stream's audio and subtitle options are not tried: the test server has
  no stream with alternative languages, so that path is unverified.
- Match frame rate (C11, 2026-11-09): the player sets
  `appliesPreferredDisplayCriteriaAutomatically` (AVKit, tvOS 11.2+, still
  in the tvOS 27.2 SDK) before it is presented, as the SDK header asks.
  The browser only opts in: with the TV's Settings > Video and Audio >
  Match Content (Match Frame Rate, Match Dynamic Range) on, AVKit gives
  the item's display criteria to the window's `AVDisplayManager` while the
  player is full screen and resets them when it closes; with the setting
  off nothing changes. The cost is the TV's mode switch: about a second of
  black when the player opens, and again when it closes, whenever the
  video's rate or range differs from the TV's current mode. There is one
  `AVPlayerViewController` in the app (`NativeVideoPlayer.controller`), so
  every way in gets it: Play Video, a held Play/Pause, a page's full-screen
  request, a captured stream, Picture in Picture coming back. AVKit reads
  the criteria from the asset: an MP4's video track, and for HLS the
  master playlist's `FRAME-RATE` and `VIDEO-RANGE` attributes, which
  Apple's HLS authoring specification asks for. A playlist without them
  gives AVKit nothing to match. The browser does not set
  `AVDisplayManager.preferredDisplayCriteria` itself: it would have to
  guess the rate from a variant AVKit already chose, and a hand-set value
  fights AVKit's own reset. Each player logs `Native player: match frame
  rate on, the TV's Match Content on` (or `off`, from
  `isDisplayCriteriaMatchingEnabled`). The simulator has no display modes:
  it logged `off` and switches nothing. `/frame-rate` plays a 25 fps
  video for the check on the TV (device checklist 17b).
- Subtitles come from what WebKit has loaded whenever it has them
  (`PageTextTrack.collect`): the cues of a track built in script, and of a
  `<track>` whose file is in (its `readyState` 2), are sent with the video.
  Only a `<track>` without loaded cues (a disabled one) has its http(s)
  file fetched, from an ephemeral session, and parsed by `WebVTT` in
  BrowserCore. Cue text loses its tags and keeps its lines: `<br>`, which
  WebVTT lacks but files converted from SubRip carry, is a line break,
  and a conversion's override blocks (`{\an8}`) go, for a fetched file
  and for the cues WebKit had alike (`WebVTT.plainText`). So are the
  capital letters `BR` where no word has them, alone or glued to the
  words around them (`Fine. BR -Is it?`, `Fine.BRIs it?`, `wordBRword`):
  a film site's file had lost its tags' brackets, and its own player drew
  "BR" as well
  ([`2026-12-17-subtitles-show-bare-br.md`](bugs/2026-12-17-subtitles-show-bare-br.md)).
  A word in capitals (`COBRA`, `BRB`), a name (`SITE.COM.BR`) and a road
  number (`BR-116`) stay (`CueText.bareLineBreaks`, in every format). Before 2026-11-09 every `<track>` file was fetched, so one
  the page made itself (a `blob:` address, which exists only inside the
  page) was not offered while WebKit held its cues
  ([`2026-11-09-blob-subtitles-missing.md`](bugs/2026-11-09-blob-subtitles-missing.md))
  (`/script-cues`, `PlaybackHardening.testBlobSubtitlesShowInTheNativePlayer`).
  Reading cues stops after 250 ms for all tracks together
  (`PageTextTrack.cueBudget`), checked every 50 cues, at most 5,000 cues a
  track: Play Video waits for the answer, and a heavy page must not hold it
  up. A track cut short that has a file is fetched whole instead; one built
  in script keeps the cues read so far; the log says `Reading the page's
  subtitle cues stopped after 250 ms`. Cues a page adds after the player
  opened are not seen. The player draws the current cue over the video
  and adds a Subtitles menu (Off and each track) to the transport bar.
- The cue follows the user's caption style (Settings > Accessibility >
  Subtitles and Captioning > Style), read from MediaAccessibility's
  `MACaptionAppearance` in the user domain when the player opens and again
  on `kMACaptionAppearanceSettingsChangedNotification`: the font, text
  colour and opacity, the background behind each line, the box around the
  lines (the style's window colour, opacity and corner radius) and the edge
  (outline or shadow). The size is 48 points at the system's 100% (about the
  TV app's own subtitles), scaled by the style's relative size and kept
  between 32 and 96 points (`CaptionStyle` in BrowserCore). Text with no
  background, no box and no edge gets a drop shadow, so it stays readable
  over a bright picture. Page subtitles carry no styling of their own
  (WebVTT markup is removed), so the style's "use the content's value"
  choices fall back to the user's values.
- Generated subtitles (tvOS 27, Settings > Accessibility > Subtitles and
  Captioning > Show Generated Subtitles, on by default in the 27.2
  simulator): the system may draw English subtitles of its own when it
  thinks a video has none, and page subtitles are not a player track. While
  one of our tracks shows, a legible option with
  `AVMediaCharacteristic.machineGenerated` is turned off
  (`GeneratedSubtitles` in BrowserCore); a stream's own track, and anything
  with ours Off, is left to the system. The check runs when our track
  changes, when the item is ready and on
  `AVPlayerItem.mediaSelectionDidChangeNotification`, so a viewer who picks
  a generated option in AVKit's menu while ours show loses it again: turn
  ours Off first. Not gated on tvOS 27: a stream tagged as machine
  generated would draw over ours on tvOS 26 too. The log says `Native
  player: generated subtitles turned off under the page's own`, or `the
  system shows generated subtitles` when ours are off. In the simulator
  (2026-11-15, an MP4 of English speech made with `say`, served locally)
  the player's clock stayed at 00:00 and its transport bar offered only
  speed and audio: no generated subtitles and no log line. Whether they
  reach a page's stream at all is the stage 7 TV check.
- The box sits 90 points above the bottom of the picture and is lifted to
  340 points while the transport bar shows (about 300 points tall at
  1080p), in step with its animation. The lift is measured to the box's
  bottom, so a larger font grows the box upward and never under the bar;
  its top stays at least 60 points below the top of the picture. A jump in
  the playback time (more than 1.5 s beyond what playback at the last rate
  explains) lifts it for 5 s too (`SubtitleLift`): in the simulator the
  short progress bar AVKit shows when a finished video plays again came
  without the transport-bar callback.
- Subtitle Delay (C13, 2026-11-09; the step and limit are mrowser's
  `SubtitleSyncController`, MIT, taken as an idea, no code): a second
  transport-bar menu beside Subtitles, shown whenever the video has page
  subtitles. Earlier and Later move the cues 0.5 s a press, up to 30 s
  either way (`SubtitleDelay` in BrowserCore), and Reset, whose second
  line shows the current delay ("Now -1.5 sec"), sets it back to 0. The
  browser draws the page's cues itself, so the delay only moves the time
  they are looked up at: a positive delay shows each cue later, and the
  change shows on the paused picture at once. AVKit closes the menu after
  each choice (tvOS has no `keepsMenuPresented`, and the menu's own
  subtitle line is not drawn), so a further step is Select twice: focus
  comes back on Subtitle Delay. A stream's own text tracks (an HLS
  playlist's subtitles in AVKit's own menu) are drawn by AVKit with no
  hook for their timing, and the delay does not touch them; drawing them
  through `AVPlayerItemLegibleOutput` would be the way, not built. The
  delay is kept per video under the same key as the resume position
  (`PlaybackOrigin.key`: the page address without
  its fragment, or a phone's sent address without its query, and the source's site and path without its query, so a
  signed source address matches and its token is not kept): in the
  profile's store for a normal tab (`SubtitleDelayRecord`, the newest 500,
  a delay of 0 removes the record), in memory for a private tab
  (`PrivateSession.subtitleDelays`, gone with the last private tab). Clear
  History clears the delays with the positions. The log says `Subtitle
  delay -2.0 sec` at each change. In the simulator (tvOS 27.2,
  `/subtitle-delay`, cues 2 s late): paused on "At 9 s", Earlier four
  times showed "At 11 s"; closed and opened again, the player came back
  at -2.0 sec and Reset took the cue 2 back
  (`PlaybackHardening.testSubtitleDelayMovesTheShownCue`); a private tab's
  delay came back in that tab and was not in the store after a relaunch
  (`testSubtitleDelayInAPrivateTabIsNotStored`).
- A subtitle file from the phone (roadmap step 11, item 3; owner,
  2026-11-10; VLC and Infuse do the same): the phone remote's Media >
  Add Subtitles… sends an `.srt`, `.vtt`, `.ass` or `.ssa` file from
  Files to the video in the native player
  ([`remote.md`](remote.md#subtitles-from-the-phone)). The phone sends the
  file's bytes and the TV reads them (`SubtitleFile` in BrowserCore): the
  encoding first (`SubtitleText`), then the format by the content, not the
  name (`WEBVTT` is WebVTT, `[Script Info]` or `[Events]` SubStation, the
  rest SubRip). The cues become the player's own track, last in its
  Subtitles menu under the file's name, shown at once; a second file
  replaces the first. Subtitle Delay applies to it like any track, and
  its menu shows once the video has a track, so a video without page
  subtitles gets it too. The file is at most 2 MB (a two-hour film's
  SubRip file is 50 to 150 KB, twice that in UTF-16; the limit keeps a
  wrong pick, a video or an archive, out of the TV's memory).
  - Encoding: a byte order mark says UTF-8 or UTF-16 (little- or
    big-endian); bytes that are valid UTF-8 are UTF-8; anything else is a
    Windows code page. Windows-1254 (Turkish) and Windows-1252 (western
    European) differ in six letters: `D0 DD DE F0 FD FE` are `Ğ İ Ş ğ ı ş`
    in 1254 and `Ð Ý Þ ð ý þ` in 1252, and 1254 lacks `Ž ž` (`8E 9E`). A
    file with any of the six and neither of those two is read as 1254;
    without them the text is the same either way. ISO-8859-9 files read
    correctly as 1254. Icelandic and Faroese files, which use `ð þ ý`,
    would read as Turkish. The code pages are tables in the code, not
    CoreFoundation's converters, which refuse a byte a page leaves
    undefined. UTF-16 without a byte order mark is not recognised and
    fails as unreadable.
  - SubRip is read as players read it: numbers missing or wrong, blank
    lines missing between blocks or doubled inside one, Windows line ends,
    a fraction after a comma or a full stop with one to three digits,
    hours past 99, SubRip's `X1:… Y1:…` positions after the end time.
    `<i>`, `<b>`, `<u>`, `<s>` and `<font …>` and override blocks
    (`{\an8}`) go, `\N` and `<br>` (any case, `<br/>`, `<br />`) are line
    breaks, character references (`&amp;`, `&nbsp;`, `&rsquo;`) are
    decoded, any other `<` or `{` stays as text. Overlapping cues both
    show, one per line. A cue that ends before
    it starts, or has no text, is left out. SubStation (`.ass`, `.ssa`)
    reads the `[Events]` section's `Dialogue:` lines by its `Format:`
    line, with override blocks removed; a cue in drawing mode (`\p1`) is
    a shape and is left out; styles, layers and positions are not read.
    That conversion took about 60 lines, so it is in.
  - The file is remembered under the video's key (`PlaybackResume.key`,
    the same as its position and its delay): in the profile's store for a
    normal tab (`SubtitleFileRecord`, the newest 20 and 8 MB in all), in
    memory for a private tab (`PrivateSession.subtitleFiles`, gone with
    the last private tab; Guest's tabs are private). When the same video
    plays again the file is back as its track and shown, ahead of the
    page's own starting choice. Clear History, Clear History On Exit and
    the Library's history deletes take it with the positions
    ([`storage.md`](storage.md#the-churn-suite)). Remove on the phone
    takes it out of the player and forgets it.
  - The site's own player gets no file. A `<track>` (or `addTextTrack`)
    added to the playing video shows only where the site's player draws
    the video's tracks; players that draw their own captions, or set every
    track's mode themselves, would not show it, a video in another
    origin's frame cannot be reached, and Subtitle Delay and Off live in
    the native player. So the TV shows a toast, "To add subtitles from the
    phone, play the video with Play Video.", and the phone hears
    `subtitles-no-player`. Opening the native player by itself for the
    file would be the next step (not built).
  - The log says `Subtitles from a phone: SRT, Windows-1254, 812 cues`,
    never the file's name, which names the film.
  - In the simulator (tvOS 27.2, 2026-11-10, `/subtitle-file`, through
    `e2e-secure.mts`): before Play Video the file was refused with
    `subtitles-no-player`; in the player a UTF-8 SubRip file of 30 cues
    was added and shown, and paused at 8.33 s the TV showed "Cue 8"
    without its italics; Later twice from the phone (+1.0 s) showed
    "Cue 7", a tap on the delay "Cue 8" again; the switch hid and showed
    the line; a Windows-1254 file replaced it and showed "Şişli 8 ığdır
    İğne"; closed and played again the video had that file back, shown;
    after Remove, played again, it had none. The seek asked for 10.3 s
    and the player stopped on the key frame before
    ([`2026-11-10-phone-seek-keyframe.md`](bugs/2026-11-10-phone-seek-keyframe.md)).
- A player that hides the video's tracks and draws the cues itself shows
  that captions are on only on its own button. When no track shows and the
  page has a captions button marked on (`PageVideo.pageCaptionsSelector`:
  a class containing `subtitles-button--enabled`, `subtitles--on`,
  `subtitles-on` or `captions-on`, or `.ytp-subtitles-button[aria-pressed=true]`,
  after Nebula), the player starts with the first subtitle track. On the
  TV, `/site-captions` started with "First subtitle line" and
  `/site-captions?button=off` without it, with the system setting off.
- With the system's Closed Captions and SDH on
  (`MACaptionAppearanceGetDisplayType` is `.alwaysOn`), a page video starts
  with a subtitle track on even when the page shows none: the first in one
  of the user's caption languages (`MACaptionAppearanceCopySelectedLanguages`,
  matched on the language alone), else the page's `<track default>`, else
  the first (`PageVideo.startingSubtitleIndex`). A track the page shows
  always wins. With the setting off, the page's `<track default>` starts,
  as HTML shows a default track, unless Remember Subtitle Language holds
  Off (the viewer's last choice in the player, for every site). WebKit on
  a fresh tvOS left such a track disabled, so before 2026-12-17 the player
  started with Off on `/video`, whose test page expects "First subtitle
  line" (first-time walkthrough, finding 3).
  AVKit's `appliesMediaSelectionCriteriaAutomatically` covers
  only a stream's own text tracks, not the page's WebVTT drawn here.
- Requests (`MediaRequest`): the video and subtitle requests carry what
  the browser's own request would have. The Referer follows
  strict-origin-when-cross-origin, WebKit's default policy: the full
  address of the document that loaded the video for that document's own
  origin, its origin and a slash for any other origin (of the same site or
  another), nothing from https to http. That document is the video's frame
  when it sits in a subframe: the frame whose full-screen button asked, or
  the frame WebKit says loaded a captured stream (`WKFrameInfo`'s request,
  else its security origin; never what the page says about itself);
  otherwise the tab's page. The tab's cookies for that URL go only when the
  video, its frame and the page are one site (registrable domain) and
  without an https to http drop, as with WebKit's third-party cookie
  blocking. The user agent is the one the page's requests carry: the
  custom one, else WebKit's own (`-[WKWebView _userAgent]`), not
  AVFoundation's `AppleCoreMedia`. The Referer goes through
  `AVURLAssetHTTPHeaderFieldsKey`, an undocumented AVFoundation key, and
  applies to every request of the asset, a playlist's variants, keys and
  segments included, so a segment on another origin than the playlist gets
  the same Referer as the playlist; cookies go through
  `AVURLAssetHTTPCookiesKey`. Before 2026-11-07 the Referer came from the
  top page and went only to the page's own site, so a hotlink-protected
  host behind another site's player frame answered 404 (`docs/bugs/2026-11-07-framed-player-404.md`). In the
  simulator, `/hotlink` (a page whose video sits in a frame on the server's
  other host and answers 404 to any other Referer) failed with
  `NSURLErrorDomain -1100` before and played after, with the frame's origin
  as Referer and no cookie. A video in a same-origin frame that Play Video
  reaches from the main frame still takes the page as its document: same
  origin, so only the path differs from a browser's.
- Redirects (C17, after jacknjill's Nebula branch, `MediaRequest.redirectHeaders`,
  `MediaRedirects`): no media request carries `Origin`, and once a
  redirect goes to another host the requests carry no Referer and no
  cookie matched to the first host. Hosts that hand out signed media
  addresses behind a redirector refuse a request with either. A hop from
  https to plain http counts as another host (`RedirectRule`), so the
  Referer and the cookie never go in clear. A redirect
  within the host keeps everything, so hotlink protection there still sees
  the page. AVFoundation sends the asset's header option with every
  request, redirects included: in the simulator (tvOS 27.2, 2026-11-09,
  `/redirect-video?to=other`) the MP4 on the other host got the page's full
  address as Referer. AVPlayer has no redirect callback short of a resource
  loader, so with Check Video Streams off the browser asks for the first
  byte itself before playing
  (3 s at most, the request cancelled once its headers are in): same-host
  hops are followed, and at the first hop to another host the player gets
  that address, with the headers and cookies for it. With the setting on
  (2026-12-13) the browser makes no such check: the loader follows every
  hop with the same rule and keeps the page's address, so each range goes
  through the redirector afresh. When the address answered from another
  host (`PlaybackLoader.rootAddress`), the asset's headers and cookies, which
  AVFoundation sends with the segments it fetches itself, take the rule
  for that host. A target on another host of the page's own site gets no
  cookie on the loader's hop, where the check gave it the site's cookies.
  Playing without the loader runs the check when it starts. After that hop the
  chain is AVPlayer's, without a Referer to carry; a playlist on the first
  host whose segments redirect elsewhere one by one still sends the
  Referer there. The subtitle and playlist-sniff requests (URLSession,
  which keeps hand-set headers on a redirect too) apply the rule on every
  hop through a task delegate. No `Origin` was seen from AVFoundation or
  URLSession. `PlaybackHardening.testRedirectToAnotherHostDropsTheReferer`
  and `testRedirectWithinTheHostKeepsTheReferer` read what the test server
  received.
- **Check Video Streams** (Settings > Advanced, on by default,
  `PlaybackLoader`, 2026-12-04): every address the native player loads goes
  through the browser first. Before, only the video's own address had to be
  http(s); AVFoundation loaded what a playlist named itself, and read
  `file:` and `data:` variant and subtitle playlists, keys and
  `#EXT-X-MAP` sections
  ([`2026-12-04-playlist-file-addresses.md`](bugs/2026-12-04-playlist-file-addresses.md)).
  Now AVFoundation gets the video under a scheme of the loader's own
  (`MediaLoaderAddress`: `wbmedia-<kind>-<http|https>`, the rest of the
  address kept), so it asks the loader for each address instead of
  loading it.
  - The loader fetches with the same rules as the player's own request:
    the asset's Referer, the cookies of the video's host that apply to the
    address (as AVFoundation matched them), the page's user agent, and
    `MediaRedirects`' rule on every hop, plus a refusal of any hop that is
    not http(s) (`MediaRedirects.LoaderHops`, one per loader). Playlists are held whole,
    at most 8 MB, keys and initialization sections at most 16 MB, each
    within 20 s (`PlaybackLoading`); a progressive file is streamed in the
    byte ranges AVFoundation asks for, ended only by 30 s of silence.
  - Every playlist, master or media, is rewritten before AVFoundation reads
    it (`PlaylistRewrite`): each address is made absolute against the
    playlist's own address after redirects and handed back as a loader
    address, variants, subtitle and I-frame playlists and rendition
    reports as playlists, keys, `#EXT-X-MAP` and session data as
    resources, segments and parts as segments. Any address that is not
    http(s) with a host becomes `wbmedia-refused:`, which the loader fails;
    the log says `Native player: a playlist named 2 addresses the browser
    does not load (data, file)`, without the addresses.
  - Plain http in an https playlist (mixed content) is upgraded to https,
    as Safari, Firefox and Chrome upgrade mixed video: only the scheme
    changes, port 80 becomes 443 (`PlaylistRewrite.upgraded`, 2026-12-05).
    A host that is an IP address is refused, as browsers block it. It is
    never loaded over http: AVFoundation would send the asset's Referer,
    the page's address, with every segment, and the page's cookies that
    are not Secure, in clear. A stream whose http host has no https does
    not play through the loader, as in Safari; the recovery ladder's last
    step, one try without the loader, is the way out
    ([`2026-12-05-mixed-content-in-streams.md`](research/2026-12-05-mixed-content-in-streams.md)). Interstitials
    (`EXT-X-DATERANGE` with `X-ASSET-URI` or `X-ASSET-LIST`), content
    steering and any tag that carries an address the rewrite does not know
    (a lower-case spelling of a known one too) are left out. The log names
    what was left out by the specification's own tags; any other is "other
    tag", since a page chooses the name. `EXT-X-DEFINE`
    variables are substituted before the check and the tag left out;
    `IMPORT` needs the master's, which a media playlist is fetched
    without, so an address using one is refused. A value goes in once and
    as it is, as AVFoundation does it, and a playlist has limits
    (`PlaylistRewrite.maxVariables` and the three beside it: 1,000
    variables, 64 KB for an address with its variables in, 1 MB a line,
    32 MB rewritten), far under what AVFoundation takes
    ([measured](research/2026-12-22-hls-variable-limits.md)); 3 KB of
    variables that named each other used up the app's memory before. A playlist with tags of a
    master and of a media playlist together, or with neither, is not read,
    since AVFoundation and the rewrite could take its address lines
    differently.
  - The video's own address is a playlist when its path ends in `.m3u8`
    or `.m3u`; otherwise the loader reads its first 1 KB once and decides
    by the type or the first bytes (`PlaylistSniff`), so a playlist behind
    an `.mp4` address is rewritten too. It reads them before the player is
    made (`PlaybackLoader.prepare`) and, for a playlist, sets
    `AVURLAssetOverrideMIMETypeKey` to the HLS type on the loader's asset:
    AVFoundation decides how to read the asset's address from its
    extension or that key alone, and read a playlist named `.txt`, `.php`,
    `.mp4` or nothing as a file's bytes (-11828), whatever type the loader
    answered with
    ([`2026-12-05-playlist-named-as-a-file.md`](bugs/2026-12-05-playlist-named-as-a-file.md)).
    The playlists a master lists load under any name. A file's first request (its type,
    its length and a byte or two) is answered from those bytes. A file
    whose first bytes open a playlist, or whose type is a playlist's, is
    refused: the loader never hands AVFoundation a playlist it has not
    rewritten.
  - **DASH films** (2026-12-22,
    [research](research/2026-12-18-videos-the-native-player-cannot-take.md),
    [done entry](roadmap/done/2026-12-22-dash-films.md)). AVFoundation
    cannot read a DASH manifest, so the loader writes it as HLS
    (`DashStream` in BrowserCore). It knows one by the `.mpd` ending, the
    type `application/dash+xml`, or `<MPD` in the first bytes. The master
    playlist answers the video's own address; each track's playlist comes
    back as `wbmedia-dash-https://<host>/<number>.m3u8` and is written then,
    from a `SegmentTemplate` (`$Number$`, `$Time$`, `SegmentTimeline`), a
    `SegmentList`, or the file's `sidx` index, hierarchical ones too, which
    the loader reads with range requests. Sound goes into one group per
    codec and channel count, WebVTT files and CEA-608 channels come along,
    and what the TV cannot decode (`isPlayableExtendedMIMEType`, `hev1`,
    VP9, Opus) is left out while something else remains.
    - The manifest is a stranger's file. A document type or an entity is
      refused; bytes (8 MB), elements, an element's children and
      attributes, depth, reading time (8 s), segments (100,000 a track,
      200,000 in all lists together) and index boxes are bounded; numbers
      are checked against overflow. What a set declares is copied into each
      of its representations, so the totals count
      ([bug](bugs/2026-12-23-dash-manifest-uses-up-memory.md)). An address a
      template fills in is at most 8 KB, checked before it is written
      (`DashTemplate`, [bug](bugs/2026-12-23-dash-initialization-uses-up-memory.md)). A track's playlist holds the manifest's addresses
      and goes through `PlaylistRewrite` as any playlist does, and an
      index's address through the same check (`PlaylistRewrite.address`),
      so `file:`, `data:` and http from https end as they do in HLS.
    - Refused before the player opens, with the reason in a toast: a live
      stream, several periods, encryption (`ContentProtection`), no codec
      the TV has (`DashRefusal`, `VideoReason`). Subtitles in TTML or in
      MP4 are left out and the film plays; when it has no others, a line
      says so for 8 s.
    - Select on a video whose own address is a manifest opens the player,
      1.5 s after the page got the click and did nothing with it
      (`NativeOnPlay.opensAfterSelect`,
      [the bug](bugs/2026-12-24-select-on-a-dash-video-does-nothing.md)).
    - A DASH video uses the loader with Check Video Streams off too, when
      its address ends in `.mpd`, and is never tried without it.
    - A manifest opened by its own address (typed, or a link) is a page
      without a player: WebKit shows an HLS address in a player of its own
      and draws a manifest as the text between its tags. The tab counts
      the address among its streams (`PlaylistSniff.isDASHDocument`), so
      the toolbar and the page menu offer Play Video
      ([bug](bugs/2026-12-24-typed-dash-address-shows-file-names.md)).
  - Segments are the one thing the loader does not fetch. AVFoundation
    takes a segment from a resource loader only as a redirect
    (`CoreMediaErrorDomain -12881`, "custom url not redirect", for TS and
    fMP4 segments and WebVTT subtitle segments; macOS 27.2, 2026-12-04,
    `docs/research/2026-12-04-playlist-schemes-probe/Loader.swift`), so the
    loader answers with the segment's http(s) address and AVFoundation
    fetches it with the asset's options, as before: the same Referer to
    every host, the cookies it matches, the page's agent. That server's
    own redirects are AVFoundation's: it refuses one to `file:` (-1102),
    and one to another host keeps the Referer, as a segment did before. An
    initialization section is fetched by the loader (AVFoundation takes it
    as data). A segment named as a byte range (`#EXT-X-BYTERANGE`) keeps
    its range across the redirect: AVFoundation asks the target for exactly
    that range, and the loader fetches an `#EXT-X-MAP` range as a resource
    (simulator, tvOS 27.2, 2026-12-18,
    `PlaybackHardening.testByteRangeSegmentsKeepTheirRangesThroughTheRedirect`;
    [research](research/2026-12-18-videos-the-native-player-cannot-take.md#4-measured-2026-12-18)).
  - **Segments on several hosts** (2026-12-13,
    [bug](bugs/2026-12-13-segment-mirror-rate-limited.md)). A film site's
    embedded player spreads one media playlist's segments over nine hosts
    that hold the same files under the same path, and its own player
    fetches a refused segment from another host. One host answered 429
    (rate limited) to every request. AVFoundation has no such fallback: it
    ended playback at the first segment there with `NSURLErrorDomain -1008`,
    and a 404 gives `-1100`, "The requested URL was not found on this
    server", under the video's host. The rewrite now notes the hosts each
    media playlist puts its segments on (`PlaylistRewrite.Result.segmentOrigins`),
    and the loader keeps them as groups (`SegmentMirrors`). A segment on a
    host of a group waits for a check of that host: the loader asks for its
    first byte (`Range: bytes=0-0`, the player's request rules, 6 s), once
    per host, and every segment on that host waits on the same check.
    A host that answers outside 2xx, or not at all, has failed; its
    segments go to the same path and query on the next host of the group
    that answered, then on one not checked yet. Only hosts the playlist
    named count, with the segment's own scheme, so the player contacts no
    host the stream did not name and never drops from https to http. When
    every host failed, the segment keeps its address and AVFoundation
    meets the server's answer. A stream on one host gets no check and no
    wait.
    A host that starts refusing later (a rate limit reached midway) fails
    the player once: the player reads the failed request from the item's
    error log, the loader marks that host failed
    (`PlaybackLoader.segmentFailed`), and the player makes a new item
    through the same loader and plays on from where it stopped, once per
    host. When AVFoundation meets the refusal only once playing, it
    retries the segment quietly, writes nothing to the item's error log,
    and fails the item about 9 s after the picture stopped on it; the move
    to the other hosts comes then (simulator, 2026-12-13, `?bad=later`:
    both orders occur, and this branch hit the late one in 5 runs of 6).
    The log says `Native player: one of the stream's segment hosts
    answered 429; its segments come from the others` and `playing on from
    <n> s with the stream's other hosts`, without hosts or addresses.
    Simulator (tvOS 27.2, `/mirrors`, segments alternating between the test
    server's two names, the other one refusing):
    `PlaybackHardening.testSegmentOnARefusingHostPlaysFromAnother`
    (`?bad=429`, `?bad=404`), `testHostThatStartsRefusingMidwayPlaysOn`
    (`?bad=later`), `testSeekIntoASegmentOnARefusingHostPlays` (`&start=17`)
    and `testCantPlayThisVideoSaysWhatTheServerAnswered` (`?bad=single`).
    AirSurf reopens a stream that broke off at the same position, the
    first time with a fresh address from the page, for signed links that
    expire. This site had none (its first master address still answered
    five minutes later); the recovery ladder above now asks the page for
    one after a 401, 403, 404 or 410.
  - **What the server answered** (same day). AVFoundation reports a failed
    segment as a generic URL error and keeps the HTTP status in the text of
    the error it wraps (`CoreMediaErrorDomain -16845`, "HTTP 429:
    (unhandled)") and in the item's error log. Can't Play This Video now
    reads it (`PlaybackFailure.httpStatus`) and shows "The server answered
    429: too many requests." over the host that answered, which for a
    segment is not the video's own host. The log says `Native player: the
    server answered 429 for a segment`. The loader logs its first 12 data
    requests (range asked, status, range answered, bytes) and after that
    only unusual ones: an error, a range other than the one asked, fewer
    bytes than asked. A film makes hundreds of requests and the log keeps
    128 KB. No line names an address.
  - **Byte ranges answered badly** (2026-12-13,
    [research](research/2026-12-13-native-player-loading.md), gaps 3 and 4).
    A server may answer part of a range, or drop the connection midway, and
    AVFoundation takes a request finished early as the end of the file. The
    loader asks for the rest from the next byte, for as long as each answer
    brings some bytes, and logs `asking for the rest` for each one. It
    sends `Accept-Encoding: identity`, as Fetch does with a Range, because
    a compressed answer's length is not the file's. A `/*` total in
    Content-Range leaves the length unknown. Before, the loader gave
    AVFoundation the part's length as the file's, so the film would stop
    after its first part; AVFoundation cannot stream a file of unknown
    length, so the recovery ladder plays it once without the loader,
    by itself. A 200 answer to one
    range no longer tells AVFoundation the whole file has no byte ranges:
    the loader answers each range anyway, skipping to the offset in a 200.
    `PlaybackHardening.testRangeAnsweredShortPlaysOn`
    (`/hostile-range?mode=cap`, 64 KB per answer, from the start and from
    100 s, and `mode=drop`, which closes halfway through each range over
    64 KB, from the start: WebKit's own player does not get past it to
    100 s) and
    `testLengthAndRangesStayRightOnOddAnswers` (`mode=gzip` and `ignore`
    play from the start and from 100 s; `mode=star` plays without the
    loader and shows no alert).
  - **Smaller loader rules** (2026-12-13, gap 5).
    - A chunk is handed to AVFoundation inside the stream's lock, and a
      cancel marks the stream done under the same lock, so no byte reaches
      a request AVFoundation cancelled.
    - 404 and 410 give different errors (`PlaybackFailure.loaderError`):
      HLS treats a 404 as temporary and a 410 as gone. AVFoundation hands
      the player its own copy of the loader's error, without anything the
      loader added, so the loader keeps the last refused status
      (`PlaybackLoader.lastStatus`) and Can't Play This Video names it
      when nothing else does (`testGoneAndNotFoundStayApart`).
    - Each answer's file length must match the first answer's; a file
      replaced while it plays stops with Can't Play This Video instead of
      handing AVFoundation bytes of two files. AVFoundation asks for a
      failed range again and again without failing the item, so the
      loader tells the player (`whenFileChanges`) and the player stops
      (`testFileThatChangesWhilePlayingStops`, `mode=swap`, whose second
      half answers with another length). Another ETag with the same length
      is only logged: a CDN's servers may each give the same bytes their
      own ETag.
    - At most four range requests are open at once
      (`PlaybackLoader.maxStreams`); the rest wait for one to end
      (`testRangeRequestsStayWithinTheLimit` reads the server's count over
      `mode=slow`, 64 KB a second: three and four in two runs, so the test
      does not show AVFoundation asking for more than four).
    - `testSegmentsCarryThePageCookieWithAndWithoutTheLoader` measures
      whether AVFoundation's own segment requests carry the page's cookie
      with the loader's `wbmedia-` asset address and without it. Measured
      2026-12-13: every segment on the page's host carried it both ways.
  - **A host on its own that says later** (2026-12-13). A stream on one
    host has no other host to move to when that host answers 429 or 503.
    The player reads the status from the item's error log, the loader asks
    the refused segment's first byte again and waits what `Retry-After`
    says (`SegmentRetry`: seconds or an HTTP date, 1 s without one, at most
    10 s, twice), and the player plays on from where it stopped through the
    same loader, three times at most within the recovery ladder's budget. A longer wait, or any other
    status, ends in Can't Play This Video with the status. The log says
    `Native player: the segment's host said later; waiting <n> s` and
    `playing on from <n> s after the server's wait`.
    `PlaybackHardening.testOneHostThatSaysLaterPlaysOnAfterItsWait`
    (`/mirrors?bad=429-once` and `503-once`, from the start and after a
    seek into the refused segment). The film site's rate limit asked for
    115 s, so on its own it would still fail.
  - **The hand-off's own requests** (2026-12-13,
    [research](research/2026-12-13-native-player-loading.md), gap 2). Before,
    the browser used the address twice before AVFoundation asked anything:
    the first-hop check, then the sniff. It then played the redirect target
    it found, and Play Without Checking (since replaced, see the recovery
    ladder) played that target again. A counted
    token ran out at open, and a target signed for a short time expired
    before a later range. Now, with the setting on, there is no check, the
    loader keeps the page's address, and a root playlist with an `.m3u8`
    name is fetched once in `prepare` and handed to AVFoundation's first
    request for it. A progressive file still costs the sniff plus
    AVFoundation's ranges. Folding the sniff into the first range would need
    a held, suspended stream and was left out. Following that first hop itself
    exposed an older bug in every redirect the app follows: setting
    `allHTTPHeaderFields` on the next request adds and replaces fields but
    removes none, so the Referer and the cookie went on to another host.
    `MediaRequest.redirected` now removes each dropped field by name.
    `PlaybackHardening.testCountedAddressIsNotSpentBeforePlayback`
    (`/hostile-range?mode=token&uses=100`, which counts the browser's own
    requests in the server's list) and
    `testShortLivedRedirectTargetIsFetchedAfresh` (`mode=redirect&ttl=5`, a
    target that serves slowly so the player asks after it expired, from the
    start and from 100 s).
  - **Seek fuzz.** `PlaybackHardening.testSeekFuzzNeverEndsInAnAlert` skips
    Right and Left five times in an order drawn from a fixed seed
    (`WB_SEEK_SEED` replays another), two seconds of playback after each,
    over `/mirrors?bad=429` and `/hostile-range?mode=cap`, and fails on any
    alert.
  - Off, the player loads as before: AVFoundation fetches the playlist and
    everything in it, and the playlist sniff below gives a playlist served
    as text its type. Turning it off is for a site whose video breaks with
    it; the log's first picture line says which way a video loaded.
  - **Playing without the loader** (2026-12-05; automatic since
    2026-12-13): when a video the loader loaded fails and the recovery
    ladder has nothing else left, the player plays it once more with
    AVFoundation's own loading, as with the setting off: the same
    Referer, cookies and agent, the HLS type when the loader found a
    playlist, from where it failed. Until 2026-12-13 Can't Play This
    Video offered this as Play Without Checking, and you had to press it.
    The setting stays on and nothing is remembered, so the next Play
    Video goes through the loader again. The player skips it when the
    loader refused something the stream named: an address that is not
    http(s) or is http to an IP address from https, a redirect to one,
    playlist bytes where a file was, or a playlist with tags of both
    kinds or none (`PlaybackLoader.hasRefused`,
    `PlaybackRecovery.Context.canPlayDirectly`). For those, playing
    without the check is the attack the check stops, and the log says
    `not played without the loader, which refused part of the stream`. A
    body that is not a playlist at all (an error page) does not count:
    AVFoundation would not read it as one either.
    `PlaybackHardening.testAFailingLoaderPlaysDirectlyOnceAndKeepsTheSetting`,
    `testNoDirectPlayAfterARefusal`, and the `star` case of
    `testLengthAndRangesStayRightOnOddAnswers`.
  - Measured in the simulator (tvOS 27.2, 2026-12-04, `/playlist-schemes`,
    test page 1p): with the loader no `file:` playlist was read (`?kind=files`,
    `disguised`, `subtitles`), a `data:` key left the encrypted video at
    its start (`data-key`), a live playlist was read through the loader on
    every reload (`live`), and the three-minute film started at 90 s
    (`mp4`) after a range request partway in, whose start AVFoundation
    chooses and which varies from run to run, with or without the loader
    ([`2026-12-05-progressive-middle-test-flake.md`](bugs/2026-12-05-progressive-middle-test-flake.md)). On main, which the setting off
    still is, `files` and `disguised` read the `file:` variant,
    `subtitles` read the `file:` subtitle playlist once English subtitles
    were chosen, `data-key` played, and an https master's http variant
    (`mixed`, with the test certificate trusted) was loaded with the
    page's address as Referer over http. The first picture came about
    30 ms later for HLS and 5 ms later for an MP4 than without the loader
    (medians of four, local server; the bug file has the table). Picture
    in Picture is not in the simulator ("not supported on this device"):
    device checklist 83.
- With Check Video Streams off, an address whose path names no media type
  (`.txt`, `.php`, none) is read first: up to 1 KB (`Range: bytes=0-1023`), with the same Referer, cookies
  and agent, from an ephemeral session, 4 s at most. When it opens with
  `#EXTM3U` the player gets `AVURLAssetOverrideMIMETypeKey`
  `application/vnd.apple.mpegurl` (`PlaylistSniff`). JW Player on
  a film site's source A loads its master from
  `…/master.txt?s=<token>` as text/plain, with segments named `.jpg`;
  AVPlayer refused that with `AVFoundationErrorDomain -11850`. In the
  simulator, `/hotlink?kind=txt` (the same, on the test server) failed so
  before and played after: the override reached the variant playlist and
  the `.jpg` segments too.
- Only http(s) sources open natively. A `blob:` source (a file the page
  fetched, or a Media Source stream) exists only inside the page, but the
  page usually fetched a playlist or a file to fill it. The stream
  capture (`PageScripts.streamCapture`, after Eugene's
  `BrowserMediaStreamCaptureScript`) runs at document start in every
  frame, in WebKit's default client world, and posts `{url, kind}` to a
  handler (`__wbStreams`) that exists only in that world, so the page can
  neither see the script nor post to its handler. It reads `fetch` and
  `XMLHttpRequest` loads from their resource timing entries
  (`PerformanceObserver`) and the `src` of `<video>` and its `<source>`
  children from a `MutationObserver` (the `src` property sets the
  attribute, so property, attribute and parser all show), rather than
  wrapping `fetch`, `XHR.open` and the `src` setters, which would put the
  handler in the page's world. Addresses whose path ends in `.m3u8`,
  `.mpd`, `.mp4`, `.m4v` or `.mov` count; segments do not. The tab keeps
  the newest 50, a repeat within 1 s once, and clears them when a
  navigation commits (`StreamCapture` in BrowserCore). For a video whose
  source is `blob:` or missing, and for Play Video on a page whose video
  sits in another origin's frame, the player takes the newest `<video>`
  source, else the first playlist of the newest burst (within 3 s: the
  master, not its variants), else the newest whole file, else the newest
  DASH manifest. Its Referer and cookies follow `MediaRequest` from the
  stream's own address and the frame WebKit says loaded it. On the
  TV, `/stream` played `/hls/master.m3u8` with the page as Referer, and
  `/stream?frame=1` (the same page in a frame on the Mac's `.local`
  name) played it without a cookie; since 2026-11-07 its Referer is the
  frame's address, as the frame's own request had it. Without a captured
  stream, the page's own video is enlarged to fill the screen instead, after Nebula's
  CSS full-screen fallback: fixed position, the viewport's size divided by
  the page zoom, the web view's safe-area insets dropped meanwhile, and
  every same-origin frame on the way enlarged too. Back puts it all back,
  scroll position included, and pauses the video (see the next point). A
  `blob:` video in a frame from another origin, with no captured stream,
  gets a toast. A video with no source gets a toast that says so. The
  enlarged video's toast says why first, on a line of its own: protected,
  or only inside the page.
- **Why a video stays with the site** (C22, `VideoReason` in BrowserCore).
  One set of reasons for both ends: Can't Play This Video's format and
  network messages, and the line shown when the native player never
  opens. `VideoReason.staying` reads it from what the browser found
  (`StreamCapture.source`): a protected video (EME) is `protected`, with a
  captured stream too, since that stream is protected as well; a `blob:`
  video with nothing captured is `pageOnly`; no source is `noSource`. Of
  the starts that stay in the page (`NativeOnPlay.skip`), only a clip
  under a minute gets a line. The line shows in the page's full screen,
  where the viewer asked for a full-screen video and sees the site's
  player, and in the toast of Play Video's enlarged video; a video that
  plays in the page with the page around it gets none, as before. The
  words live once in the app (`VideoReason+Text.swift`).
- **Play Stream Address** (C22) from the phone's Media tab: the address
  plays as if the page on screen had `<video src>` with it
  (`startNativePlayback` with a chosen stream), so the Referer, the cookies
  and Check Video Streams' loader follow the same rules as a captured
  stream from the main frame. It opens only with nothing covering the
  browser and no player open ([remote.md](remote.md#play-stream-address)).
- **Video Streams** (C20, `StreamChooser` in BrowserCore): the streams
  the page loaded, to pick the film when the browser's own pick (the
  newest stream) is a pre-roll or a trailer. The page menu offers it
  above Zoom while the page has two streams, and the native player's transport bar has it while the page
  has one besides the stream playing. Both open one system sheet. Before
  it opens, the browser reads each stream once more through Check Video
  Streams' loader, with the player's Referer, cookies and agent
  (`StreamProbe`, at most 12 streams, 4 s in all): its length, and its
  largest picture from a master playlist's variants or a file's track.
  Rows go live first, then longest first, then those that did not answer
  in time. A stream of a minute or less is left out, by When You Start a
  Video's length for a pre-roll (`NativeOnPlay.shortClip`), unless it
  plays now. Streams from one host whose lengths differ by under a second
  are one film (a master and its variants and audio) and get one row,
  the one the page loaded first, HLS before DASH. A DASH film's length
  and size come from its manifest. A row reads "1:30:00 · 720p · host" and
  never shows the address's path or query. A pick from the page plays
  like Play Video with that stream; a pick in the player closes it
  without handing the time back to the page and opens the next player,
  which starts the stream where it stopped before or at its start, not at
  the page video's time. The log gets the counts only.
- While a page's video plays, the Apple TV sends the Siri Remote's
  Play/Pause to that video, not to the browser: no press reaches the app
  (`pressesBegan` sees nothing, the hold gesture never begins), and the
  video pauses. The next press, with the video paused, reaches the
  browser. Measured with a held press on tvOS 27.2 and a video with
  sound. A muted looping video playing on the page (`/multi-video`) did
  not take the held press: it reached the browser. A short press was not
  tried. The simulator's
  keyboard press always reaches the app. So a held Play/Pause over a page
  video that is already playing pauses it, and only the second hold
  plays it.
- A tab that leaves the screen has its media suspended, and it plays on
  from where it was when the tab is shown again ([Page media](#page-media)).
  A WebKit without suspension pauses it instead: in the simulator a muted
  autoplaying video reported `paused=true` at 7.5 s once another tab was
  selected, and stayed there. That uses WebKit's
  `pauseAllMediaPlayback`. Without it, a script in the client world
  (`PageFunctions.pauseEverything`) pauses the media of the page and its
  same-origin frames and sends YouTube embeds (`/embed/` on youtube.com
  or youtube-nocookie.com, which listen only with `enablejsapi=1`) and
  Vimeo's (`player.vimeo.com/video/`) their own `postMessage` pause
  command, addressed to that player's origin; other players in frames
  from another origin keep playing. The `-WBScriptMediaPause YES` launch
  argument takes this path on a WebKit that has the call. On the TV,
  `/embeds` with the argument: both embeds played, a new tab paused both
  (YouTube state 2, Vimeo `pause`), and the log read "media,embeds: 0,2".

Media Source Extensions are not available. `MediaSource`,
`ManagedMediaSource` and `WebKitMediaSource` are all undefined in the 27.2
simulator, and on the Apple TV (`/codecs`, 2026-11-07). On the TV the
page's media stack answers `canPlayType` with "probably" for H.264, HEVC
(`hvc1`, Main and Main 10; `hev1` gets no answer), AAC, Opus in Ogg and
FLAC in MP4, and with nothing for AV1, VP9 in WebM and Opus in MP4 or
WebM. VP9 in MP4 gets "probably" from `canPlayType` but "not supported"
from `mediaCapabilities.decodingInfo`; HEVC is supported there but not
"smooth" at 1080p30. The full table is in
[`device-checklist.md`](device-checklist.md#results). WKPreferences answers `_mediaSourceEnabled` and
`_managedMediaSourceEnabled` with NO; setting both to YES and turning on the
`MediaSourceEnabled` feature through `_setEnabled:forFeature:` (what Nebula
does) left all three undefined, so the browser sets none of them. HLS
(`canPlayType` "maybe") and MP4 ("probably") play inline.

YouTube: the desktop site (the default Mac user agent, and the Apple TV
setting's system agent) shows "Your browser can't play this video" and
leaves `<video>` without a source. With the iPhone or iPad user agent the
mobile site plays inline, from a progressive 360p MP4 (`itag=18` on
googlevideo.com), and Play Video or holding Play/Pause plays that file in
the native player. Nothing higher than 360p plays,
since every other YouTube format needs Media Source.

So youtube.com and its subdomains get the iPhone agent whenever the
setting is Desktop or Apple TV (`SiteUserAgent` in BrowserCore); an iPad
or iPhone choice stands. A load the browser starts sets the agent first.
A link or redirect into YouTube from another agent is cancelled and sent
again with the new one, so the server answers with the mobile page; going
back or forward, reloading and requests with a body change the agent
without a restart.

Open in YouTube (2026-11-15): on a YouTube video page (`watch?v=`,
`youtu.be/`, `/shorts/`, `/live/`, `/embed/`, youtube-nocookie.com too) the
Share offers Open in YouTube in its Open In group when the YouTube app is
installed (`canOpenURL(youtube://)`), and it opens the app at that video
with `youtube://www.youtube.com/watch?v=<id>` (`YouTubeLink`). That link is
community-reported; YouTube documents no scheme for tvOS. A page's own
Open App button, which navigates to `youtube:`, `vnd.youtube:` or an
`intent:` address for the YouTube app or a YouTube page, opens the app the
same way (the video's link when the address names one, else the app),
only when the user pressed it (`RedirectGuard.isUserActivated`): a page
cannot switch apps by itself. Any other address with a scheme that is not
http(s), `about:`, `data:` or `blob:` (`tel:`, `mailto:`, `itms-apps:`,
other apps' links and `intent:` addresses) is cancelled by
`NavigationPolicy`, silently: no toast, no log line, the page stays. That
is unchanged. The simulator has no YouTube app, so the test opener
(`-WBTestAppOpener YES`) stands in: on `/youtube-open` the button opened
`youtube://www.youtube.com/watch?v=dQw4w9WgXcQ`, and the same address from
a timer opened nothing (`testYouTubeOpenAppButtonOpensTheApp`). The real
app is not tried.

Skip Sponsored Segments (2026-12-18, SponsorBlock): when the native player
opens a YouTube video page's video, the browser asks SponsorBlock's server
for the bucket of the first four hex digits of the SHA-256 of the video's
id, keeps this video's skip segments of the kinds that are on (Sponsor,
Unpaid or Self Promotion and Interaction Reminder by default; Settings >
General lists the others), and the player skips each one as playback
reaches it (`SponsorBlock`, `SponsorSkipper` and `SponsorSegmentCache` in
BrowserCore; `SponsorBlockLookup`; `NativeVideoPlayer.skipSponsorSegments`).
The player's contextual action "Undo Skip" shows for 8 s, with a badge at
the top right that names the kind skipped ("Skipped: Sponsor"); choosing
Undo Skip goes back to the segment's start and plays it. AVKit fits about
210 points of title and cuts the rest without scrolling, so the kind is
not in the title. A segment
the viewer seeks into plays, a segment's last second is never skipped,
and back-to-back segments go in one jump. One lookup per video per run,
8 s at most; a failure is not asked again for 5 minutes
([done entry](roadmap/done/2026-12-18-sponsorblock.md)).

Two rules hold in both players since 2026-12-23
([bug](bugs/2026-12-22-sponsor-skip-to-the-end-has-no-undo.md)):

- **The end waits for Undo Skip.** Many videos end on their sponsor read.
  Both players stop 1 s before the end. The native player holds the picture
  still at 0.01 times the speed while Undo Skip shows
  (`PlayerNotices.holdEnd`), at most 10 s: paused or ended, AVKit shows its transport
  bar, which hides the action. Only Undo Skip holds the end, no other line
  over the picture ([bug](bugs/2026-12-23-film-stands-still-before-its-end.md)). The page's
  video is paused there while the toast shows, 6 s, and
  longer while the toolbar or a menu is up. Then each plays on, ends by
  itself, and the site's next video or the playlist's next item starts as
  it would have (`PageSponsorSkipper.release`).
- **Only parts marked in this cut** (`SponsorBlock.segments(_:markedIn:)`).
  A segment whose `videoDuration` is more than 2 s from the video's length
  is left out. So is one with no known length that ends more than 2 s past
  the video's end.

In the page's own player (2026-12-22) the same rules skip in YouTube's
site and in YouTube embeds in frames of other sites:

- **The time.** When a video starts in a frame whose origin is YouTube's
  (youtube.com, youtube-nocookie.com and their subdomains) and the setting
  is on, the app calls `__wbVideoTime` there, in the video bridge's world.
  From then on `PageScripts.mediaState` posts each video's time on
  `timeupdate` (about four a second) with the frame's address, the source's
  length and whether YouTube marks an ad. `PageSponsorSkips` (one per tab)
  hands it to that frame's `PageSponsorSkipper`, which runs
  `SponsorSkipper`, and a skip goes back as the seek Siri's commands use.
  Other pages post no times. Nothing reaches the page's world.
- **Which video.** The frame's address names it, read with each sample, so
  a page that changes its address without a load gets the next video's
  segments. In an embed the player's title link wins over the address: a
  playlist keeps its address while its videos change.
- **Ads, and the last video.** They play in the same element. A sample
  counts only while YouTube's player has no `ad-showing` or
  `ad-interrupting` class and the source is as long as the video was when
  the segment was marked (SponsorBlock's `videoDuration`, 2 s of slack).
  Any other sample is dropped with its time, so an ad shifts nothing. A
  segment with no known length relies on the class, and on the element
  having taken a new source since the address changed.
- **Undo Skip** is in the toolbar's offer slot for 30 s (before Play
  Video, after Send Enter for a field being typed in) and at the top of the
  page menu. A 6 s toast names the kind and says so. It takes no focus and
  no press.
- An embed that is only shown asks nothing; the lookup goes when it plays.
  A video that plays behind another tab (Keep Playing) is skipped too,
  without a toast.

([done entry](roadmap/done/2026-12-22-sponsorblock-in-page.md))

### Picture in Picture

Decided by the owner on 2026-11-12: a video in the native player can move
to a corner of the screen while the viewer browses another page or tab
under it. It plays on from where it was, comes back full screen at the same
position, and closing it ends the session as Menu does.

The owner's decisions on how it behaves (2026-11-12), each described in the
points below:

- Closing the owning tab ends Picture in Picture for a private tab; a
  normal tab's video keeps playing.
- A new video replaces the one in Picture in Picture.
- A menu or panel over the page closes when the video swaps back to full
  screen.
- A PIN lock is checked when the app comes back, so a PIN profile's video
  keeps playing in the small window over the Home Screen until then.

What tvOS gives an app, read from the tvOS 27.2 SDK's AVKit headers and
Apple's documentation ("Adopting Picture in Picture in a standard player";
"Control what's playing on Apple TV", support.apple.com/HT210525):

- `AVPlayerViewController` has had Picture in Picture on tvOS since tvOS 14
  (`allowsPictureInPicturePlayback`, on in the player, and the delegate's
  will start, did start, failed, will stop, did stop and restore calls), so
  the app's tvOS 26 floor and the 27.2 SDK offer the same API. It needs the
  audio session's `.playback` category, which the player sets before it
  opens (`.moviePlayback` mode), and `audio` in `UIBackgroundModes`; both
  were in place.
- The viewer starts it from the player's transport bar (rest a finger on
  the clickpad, then the Picture in Picture button). While the small window
  plays, the TV button shows its options: move it to the next corner, Full
  Screen, and close; the small window's own transport bar has swap and
  close. All of it is the system's. The SDK has no call that starts Picture
  in Picture from a player view controller or brings it back full screen;
  `AVPictureInPictureController` has `stopPictureInPicture`, but only for a
  controller the app makes around its own player layer, which
  `AVPlayerViewController` does not hand out.
- The 27.2 simulator answers `isPictureInPictureSupported()` with false and
  its transport bar has no Picture in Picture button (2026-11-12: Subtitles,
  Subtitle Delay, speed and audio only). Nothing below can be seen there.
  Each player logs `Native player: Picture in Picture supported` (or not),
  so the TV's log shows which it is.

How the browser handles it:

- **One session, two places.** `NativePlayerSession` (BrowserCore) says
  whether the player is full screen or in Picture in Picture and when the
  session ends. AVKit dismisses the full-screen player as the small window
  starts; the will-start call comes first, so that dismissal does not end
  the session: the player is not paused, its 10-second position
  checkpoints go on, the page's media stays suspended, and Now Playing
  stays AVKit's. Full Screen presents the same player again, without
  animation as Apple asks, over whatever tab is shown; a menu or panel over
  the page is closed first, and a profile that locked meanwhile gets
  nothing back. Closing the small window ends the session: the position is
  saved for a normal tab (`PlaybackResume.closing`), the page's media is
  resumed and its video moves to the player's time, as after Menu. The log
  says `Picture in Picture started`, `… back full screen`, `… closed` and
  `… failed to start` with the error's domain and code.
- **The page that owned the video.** While another tab is shown, the owner
  tab is a background tab as any other. Shown again with the same page, its
  media stays suspended for the player until the session ends, so the
  page's own copy of the video cannot play beside the small window. When the
  owner tab commits another document (a link, the address bar, a script),
  the video plays on, the new page's media is no longer held, and the end of
  the session saves the position but hands nothing back: the video it would
  move is gone (`BrowserTab.documentCount`). A change of address within the
  document (`pushState`) is not a new document; the hand-back ladder finds
  a replaced video there as before.
- **Closing the owner tab.** A normal tab's video plays on: the player needs
  nothing from the page, and the position is saved when the small window
  closes. A private tab's video ends with its tab (next point).
- **Private tabs.** Picture in Picture is allowed and saves nothing, like
  the private tab's full-screen player: no resume key, so no checkpoint, no
  position and no Continue Watching (`NativePlayerSession.savesPosition`);
  Now Playing and the phone see "Private Tab"; the subtitle delay and a
  phone's subtitle file stay in `PrivateSession`. Closing the private tab
  ends the small window: the private session may end with that tab, and
  the player would otherwise keep writing its choices into a session that
  has gone, and keep a private video on screen after the viewer closed the
  tab it came from. The app switcher's card is covered while a private
  tab's video plays, wherever it plays (`PrivacyCover`).
- **Profiles.** A profile switch ends the session wherever the player is
  (`leaveProfile`). A profile with a PIN that locks again on the app's
  return (Lock After, or the TV's sleep) ends it before
  the picker comes up: whoever unlocked the profile may have left. While
  the app is away the small window plays on over the Home Screen and other
  apps, and the lock is checked only on return, as for the pages.
- **Ending it from the browser** (the lock, a closed private tab, another
  video): AVKit has no stop call for it either. The player stops and saves
  as a close does, then `AVPlayerViewController.player` is set to nil,
  which leaves the small window nothing to show. Whether tvOS then closes
  it at once is for the TV to show (device checklist 14a). The log says
  `Native player ended by the browser: profileLocked, in Picture in
  Picture` (or `ownerTabClosed`, `anotherVideo`, `profileSwitched`).
- **Another video.** Play Video, a held Play/Pause or a page's full-screen
  request while the small window plays ends that session (its position
  saved, its page given the time back) and opens the new video full
  screen. tvOS can show two videos, one full screen and one small, and swap
  them, but the browser keeps one player; two would be a feature of its own.
- **A held Play/Pause** over a page while the small window plays opens the
  menu, as over playing page media. Whether the tap and the hold reach the
  app at all while the small window's player is the one playing is for the
  TV to show ([`remote-controls.md`](remote-controls.md#while-picture-in-picture-plays)).
- **Page full screen.** A player opened over an element full screen (a
  page's request with Native Player) ends the page's full screen when its
  video goes into the small window, so the browser is usable under it.
- **WebKit's own Picture in Picture** is never reached. The web view's
  configuration turns it off (`allowsPictureInPictureMediaPlayback`), so
  WebKit itself answers `webkitSupportsPresentationMode('picture-in-picture')`
  with false and ignores `webkitSetPresentationMode('picture-in-picture')`;
  where a WebKit has the standard API, the video shim makes
  `requestPictureInPicture` reject and `document.pictureInPictureEnabled`
  false. WebKit's small window would be a second AVKit player the browser
  knows nothing about: no media suspension, no saved position, no end on a
  lock or with a private tab. Until 2026-12-01 the video script replaced
  the two presentation mode methods instead, which every page could see
  ([bug](bugs/2026-11-21-video-bridge-names-identify-browser.md)). In the
  27.2 simulator WebKit answers false for Picture in Picture with the
  setting and without it, and has no `requestPictureInPicture` or
  `pictureInPictureEnabled`; the device was not checked
  ([`device-checklist.md`](device-checklist.md), item 26).
  `FullScreenRequestScriptTests.pagePictureInPicture` checks the shim, and
  `PageIsolationTests.testTheNativePlayerLeavesNoTraceOnThePagesVideo` the
  page's answer in the simulator.
- **Subtitles.** The page's subtitles are a view in the player's content
  overlay, which the small window does not carry, so they do not show
  there; they are back with Full Screen, at the same delay. A stream's own
  text tracks are AVKit's.
- **Page sound under the small window** is not handled: a page on screen
  that starts sound plays it beside the small window's. The player's audio
  session is not mixable, and WebKit's own session may interrupt it, as
  the trials in
  [`2026-11-08-control-center-no-audio.md`](bugs/2026-11-08-control-center-no-audio.md)
  saw for the app's session; then the small window pauses. Which happens is
  for the TV to show.

`NativePlayerSessionTests` covers the rules: Picture in Picture keeps the
session and its position, Full Screen brings the same session back,
closing ends it once, a PIN lock and a profile switch end it, a private
tab's video saves no position and ends with its tab, a normal one plays
on, another document in the owner tab drops the hand-back and frees its
media, and another video replaces it.

## Page full screen

Element full screen (`WKPreferences.isElementFullscreenEnabled`) is on for
every web view, so a page's `requestFullscreen` works: a game, a slide
show, a map or a player's container fills the screen, and the page sees
`fullscreenElement`, `:fullscreen` and `fullscreenchange` as in any
browser. By default pages are told it is off, as on an iPhone, and only a
page that asks anyway gets it; a page that checks `fullscreenEnabled` first
needs This Site > Full Screen Like an iPhone > Off ([Video](#video)). Before, the preference was off and the request went to the
native player alone; the page never saw full screen, so a player that
waits for `fullscreenchange` could leave its button in the wrong state.

WebKit shows the element in a window of its own over the browser's, with
an × button, and makes that window key: the remote's presses would reach
WebKit's window, not the browser, and Menu left the app. So while
`fullscreenState` is not 0 (observed with KVO), the browser's window goes
back over WebKit's, one level higher, with its own background clear and
the web view's container hidden (WebKit leaves a snapshot of the page
there, which would cover the element). The pointer, clicks, Snap to Links,
Menu, the menu and the panels then work as on any page; the pointer turns
screen points into page points through both windows. Back ends the full
screen first (`closeAllMediaPresentationsWithCompletionHandler:`, which
fires the page's `fullscreenchange`), so does switching tabs, and a tab in
the background that asks for full screen is sent out of it at once. Other
windows can take the key status back after the browser's window took it:
WebKit's own at the end of its animation, and an empty window at level 9
when the element holds a video and the native player opens over it
(simulator, tvOS 27.2); with that one key, Back reached nothing and tvOS
sent the app to the background. The display link makes the browser's
window key again whenever it loses it during full screen.

WebKit's window taking the key status had one more effect: the browser's
window remembered the page's surface as its focused item and sent every
later focus update there, so the menu or a panel opened during or after
full screen showed with nothing focused, and Menu then left the app. Each
time the browser's window takes the key status back, the surface is hidden
for one focus update, which makes the window forget it
(`takeFocusBack`; [`2026-11-08-menu-unfocused-after-full-screen.md`](bugs/2026-11-08-menu-unfocused-after-full-screen.md)). Scrolling works
in a full-screen element that scrolls: on `/page-fullscreen?long=1` (a box
taller than the screen) the arrows scrolled it to its last line
(`pfs=scroll&top=…` up to 2894), simulator, 2026-11-08.

**Left and Right skip a full-screen video** (C19,
[`remote-controls.md`](remote-controls.md#seeking-in-full-screen)). Each
time `fullscreenState` changes, and when a video reports during full
screen, the browser asks the page whether the full-screen element shows a
video (`PageScripts.screenVideo`, in the client world, in the main frame
and in every frame that reported media, since a player in another origin's
frame goes full screen inside its own document). While one does, Left and
Right do not reach the highlight or the pointer: the same script finds the
video (the full-screen element if it is one, else a video inside it, the
playing one first, then the largest), keeps it in the client world and
answers its time, duration and seekable ranges; `MediaSeek.target` in
BrowserCore picks the time, and `seekScreenVideo` sets `currentTime`. The
in-page enlarged `blob:` video ([Video](#video)) gets the same, with the
video that covers most of its frame's viewport. Clicks that arrive while
one is applied add up. A held arrow takes another step every 0.5 s from
the display link (`MediaSeek.HeldSkip`), and stops at the release or once
a step cannot move the video.

In the simulator (2026-11-07), on `/page-fullscreen`: Full Screen filled
the screen with the box (`pfs=change&element=box`), WebKit's × showed at
the top left under the browser's pointer, a click on Click me inside the
full-screen box reached the page (`pfs=click&full=true`), and Back brought
the page back (`element=none`). On `/fullscreen`, player 1's Full button
made `p1` full screen and opened the native player over it; Back closed the
player and the page left full screen (`fs=change&element=none`).

## Cookie banners

Answer Cookie Banners (Settings > General: Off, Reject, the default, or
Reject or Dismiss; This Site in the menu turns it off for one site in every
mode) runs DuckDuckGo's autoconsent
(`Browser/Resources/Autoconsent`, MPL-2.0). `CookieBanners.script` is a
sender bound to the `__wbConsent` handler followed by autoconsent's own
`autoconsent.playwright.js` bundle. It runs at document start in every
frame, in WebKit's client world, so the page can neither see it nor post to
its handler.

It goes only into pages it can answer on. The script is a page add-on
([When add-on scripts go in](#when-add-on-scripts-go-in)): each main-frame
load gets it only when `CookieBanners.answers` holds for its address, that
is, the setting is not Off and the site is not switched off (in a private
tab, This Site's choice there comes first). A site's switch can only turn
it off, so with the setting Off no page gets it. Its handler is set up with
the base scripts, once per web view, since a web view's handlers cannot
change with each load; a handler that no script posts to does nothing. A
change reaches a page with its next load: This Site reloads the page when
it closes (the phone's switch at once); a change in Settings waits for the
next load. Until then a page keeps the script it got, its `init` gets no
answer, and autoconsent does nothing. Before 2026-12-17 every frame of
every page got the script, 205,797 characters, about 3 ms a frame and
18 ms in the main frame in the simulator, Off or not
([measurement](research/2026-12-17-injected-script-size.md)). A WebKit
that cannot remove user scripts (`removeAllUserScripts`) gets no add-ons,
and so no answers; tvOS has it. The frame probe's `dom` report says whether
a frame got the script (`consent=yes`, `-WBFrameProbe`).

The app plays the part of autoconsent's background worker:

- `init`: the app answers with its settings and the rules for that frame,
  picked from `compact-rules.json` as autoconsent's `filterCompactRules`
  does (`CookieBannerRules` in BrowserCore): a main frame gets every
  generic rule plus the site rules whose pattern matches its address, a
  subframe the frame rules that match. The 600 KB set is read and its
  about 870 patterns compiled once, off the main thread, at launch. With
  the setting or the site off there is no answer (only a page loaded
  before the change still has the script), and autoconsent does nothing.
- The settings opt out on their own (`autoAction: optOut`), hide what
  cannot be answered (cosmetic rules), and run the heuristic for pop-ups no
  rule knows in "reject" mode: it clicks a button only when it reads as a
  rejection. Its `tier1` and `tier2` modes would click "accept".
- Notices that offer no choice. Some rules "reject" a notice by pressing
  its only button: OK, Got it, the close button or a lone accept, which
  acknowledges the notice and on some sites stores consent (the generic
  `cookie-disclaimer-close` presses a close button that carries the
  banner's accept class). The heuristic refuses to do that (NTV, below),
  so Reject, the default, does too: the `init` answer lists those rules
  in `disabledCmps` (`CookieBannerMode.disabledRules`), and such a notice
  stays on screen unless the EasyList Cookie List hides it. Reject or
  Dismiss lists none and lets them press it. A rule counts when what its
  opt-out clicks, one way through its opt-in clicks too (steps that wait
  are left out; an `if` gives one way per branch): 192 rules in 18.15.0, 65
  of them generic. `rules.json` holds the opt-in and the app does not ship
  it, so `scripts/vendor/autoconsent_notices.py` writes the names into
  `CookieBannerNotices.swift` at each update with the SHA-256 of the
  compact set, and `CookieBannerNoticesTests` fails when the compact set
  changed without it. The list costs 3.1 KB in every `init` answer. A rule
  that presses the same button under another selector is missed
  (`remove-cookie-notice` names its OK button by XPath in the opt-out and
  by CSS in the opt-in). Hiding such a notice instead of leaving it was
  weighed and dropped
  ([`2026-12-04-cookie-notice-rules.md`](research/2026-12-04-cookie-notice-rules.md)).
- The settings leave out autoconsent's scan of the page's whole text
  (`enableHeuristicDetection`): it kept a new page busy
  ([bug](bugs/2026-12-23-cookie-text-scan-keeps-the-page-busy.md)), and its
  result only fills the `report` message, which the app drops. The heuristic
  that answers a pop-up no rule knows is `heuristicMode`, which stays on.
- The settings turn on `detectMultipleCmps`, which is off in the library.
  Some sites show their own banner and then Google's Funding Choices
  dialog. Until 19.4.0 those sites' rules answered both; since then they
  answer the first, and this setting looks for the second for 5 s more and
  rejects it ([audit](audits/2027-01-01-autoconsent-19.6.0.md)).
- `eval`: a rule asks for one of its 113 snippets (a consent manager's own
  JavaScript API, say `Didomi.setUserDisagreeToAll()`) in the page's world.
  The app runs it in that frame's page world and answers `evalResp` with
  its truth in the client world.
- `wbPrehide` and `wbUndoPrehide`: the prehide, which hides a pop-up a rule
  knows from the load until it is answered, or for 2 s
  (`prehideTimeout`) when none shows. As published, autoconsent puts it in
  the page as `style#autoconsent-prehide`, so any page that watched its DOM
  or `document.styleSheets` learned that the setting was on
  ([`cookie-answerer-prehide-visible`](bugs/2026-11-21-cookie-answerer-prehide-visible.md)).
  The bundle's one local change (its README) sends the rule to the app
  instead. The app gives it to WebKit as a user style sheet bound to the
  web view, at the user level (`BrowserWebView.addCookiePrehide`, through
  `insertDocumentStyleSheet`), so it goes into the top document open at
  that moment and into no later one, and `wbUndoPrehide` takes it out
  (`CookieBannerSheets` in BrowserCore). autoconsent sends one
  `:is(<1,042 selectors>)` rule, which WebKit tries whole on every element;
  the app gives it one rule for each selector
  (`CookieBannerPrehide.ruleForEachSelector`,
  [bug](bugs/2026-12-24-cookie-prehide-rule-keeps-the-page-busy.md)).
  A main-frame load of another
  document takes it out before the old page can go into the back-forward
  cache, where nothing would remove it; a prehide that arrives while the
  page is being left, or from a page whose host is no longer the tab's, is
  dropped. Only the main frame prehides (`enablePrehide` is false in a
  subframe's answer), because a sheet bound to the web view reaches the top
  document or every frame, never one subframe. The main frame's rules hide
  the containers of the consent frames they know (Sourcepoint's, TrustArc's);
  5 of the 16 frame rules have prehide selectors of their own, and those
  banners can show until they are answered. Without user style sheets (or
  with `-WBTestNoUserStyleSheets`) there is no prehide, rather than a style
  element.
- `wbHide`, `wbStylesheet` and `wbUnhideAll`: where a rule can only hide a
  pop-up (a cosmetic rule's `hide` and `stylesheet` steps, and TrustArc's
  and Evidon's own code), autoconsent hides it for the page's life. As
  published it put the rules in `style#autoconsent-css-rules`, which stays
  and tells a page also which consent manager matched. The same local
  change sends them to the app, which puts each in a sheet bound to the web
  view like the prehide (`BrowserWebView.addCookieBannerHiding`): `hide`
  rules, all `!important`, at the user level the page cannot beat;
  `stylesheet` rules at the author level, as the element was; a rule with
  the same key goes in once. They last as long as the document: they stay
  while the page is being left and come out when the next one commits, and
  `wbUnhideAll` (TrustArc's, 10 s after it opens its settings) takes them
  all out. WebKit keeps them in a page of the same site in the back-forward
  cache and takes them out of one of another site, so the content script
  keeps what it sent and sends it again on `pageshow` with `persisted`. No
  frame rule has a `hide` or `stylesheet` step (0 of 16,
  `CookieBannerRulesTests`), and such a message from a subframe is dropped,
  as the sheet would land in the top document.
- `optOutResult` (failed) and `autoconsentDone` go to the diagnostics log:
  "Cookie banner on <page>: <CMP> rejected in 812 ms, 2 clicks" or
  "hidden"; a private tab's page is "(private tab)".

On the Apple TV (2026-11-07, autoconsent 17.2.0): theguardian.com/uk
("sourcepoint-top", then "Sourcepoint-frame" rejected with 1 click in
0.8 s), didomi.io ("didomi" rejected, 1 click) and the local
`/cookie-banner` page ("HEURISTIC-REJECT", 1 click) were answered.
bbc.co.uk/news, hurriyet.com.tr and sozcu.com.tr logged nothing: no
banner a rule or the heuristic recognised showed from Turkey. ntv.com.tr
shows a notice whose only button is "OKUDUM" (I have read it); with no
reject button, the "reject" heuristic leaves it, as designed.

What a page can still learn of the answerer: an element with a consent
manager's id or class (the rules are public) has opacity 0 in its first
seconds, or `display: none` for good where a cosmetic rule matched it; and
the answer itself, a click on Reject. No other autoconsent host
hides the prehide from the page; DuckDuckGo's own apps keep the element
([`2026-11-21-cookie-prehide-in-other-hosts.md`](research/2026-11-21-cookie-prehide-in-other-hosts.md)).

## Tracking parameters

`TrackingParameterRemoval` takes tracking parameters out of an address
before it loads, with ClearURLs' rules (`Browser/Resources/ClearURLs`,
LGPL-3.0; `TrackingParameters` in BrowserCore) and then with the block
lists' own ([below](#the-lists-removeparam-rules)). It covers what the user
opens: a typed address, a deep link, a favourite, a history row, a new
tab's page, and a link clicked in the main frame (the navigation is
cancelled and the cleaned address loaded). Redirects and script
navigations are left alone, so a server that adds a parameter back cannot
make a loop. A script can also click a link, and WebKit reports that as the
user's click: a page that wants its parameter back could load for ever. So
a link that would open an address a cleaned link opened in the last 10
seconds loads as it is written (`CleanedClicks`, one per tab, in memory).
Known redirectors (Google's `/url?q=`, and the others in the
rules) open their target directly.

The cleaning follows ClearURLs' own, provider by provider: raw rules on the
whole address, then each query parameter whose name matches a rule. Three
differences keep pages working: the fragment is never touched (it is often
a page's own route), the referral marketing rules (`ref`, `referrer`) are
not applied, and the ten complete providers (whole tracker domains) are
skipped. Parameters that stay keep their exact text, encoding and order.
This Site in the menu keeps a site's parameters. The rules load at launch
off the main thread; an address opened before that loads as it is.

A cleaned click loads as a new navigation, so it carries no Referer.
On the Apple TV a deep link to `/tracking-links?utm_source=tv&fbclid=x`
loaded `/tracking-links`, and a click on its first link loaded
`/find?id=5`.

### The lists' `$removeparam` rules

uBlock Origin's and AdGuard's lists name parameters to remove with
`$removeparam`: `$removeparam=ysclid` everywhere,
`||x.com/*/status/$doc,removeparam=a` on some addresses. WebKit's content
rules cannot change an address, so the converter dropped them. The app now
applies those that can apply to a page (`RemoveParamRules` in BrowserCore),
after ClearURLs' rules. The rest name requests a page makes (`$xhr`,
`$script`), which nothing in WebKit lets an app change. Numbers and the
choices are in
[`2026-12-22-removeparam-and-redirect.md`](research/2026-12-22-removeparam-and-redirect.md).

- **Where they come from.** The conversion sets them aside
  (`SafariListConverter`) and appends them, as written, to the group's
  advanced rules. So they follow the lists each profile has on, refreshes,
  lists added by address and My Filters with no file of their own.
  `AdvancedBlocker` takes them out again before it builds the engine.
- **When they apply.** Only with Block Ads & Trackers on and blocking not
  paused for the site being opened, in private tabs by the private choice.
  Remove Tracking Parameters under This Site turns off both sets for a
  site.
- **How a rule is read** (`RemoveParamRule`), as uBlock Origin reads a page
  load: a plain value is a parameter's exact name; `/…/` is a regular
  expression tried on `name=value` with the value decoded; no value removes
  every parameter; `~` removes every other one. `domain=`, `from=` and `to=`
  all name the page being opened, with what is below it, `~` and `name.*`.
  A page is its own first party, so a `3p` rule never applies to one.
- **Exceptions.** `@@…$removeparam` keeps every parameter from the lists'
  rules on the addresses it names, `@@…$removeparam=x` cancels the rules
  with that value, and `$badfilter` cancels the same rule. ClearURLs' rules
  have exceptions of their own and do not read these.
- **What is refused.** A rule with an option the app cannot honour
  (`denyallow`, `method`, `important`, a negated type, a regular expression
  as address or domain, any name it does not know) is not used at all, since
  a rule applied without its condition would break the pages the condition
  protects. My Filters names such a line and the option.
- **A list cannot hang the app.** A short regular expression can keep a
  backtracking engine busy for years. ICU reports its progress when asked
  and can be stopped there (`BoundedRegex`): a test ends after 10 ms of
  processor time, and that expression is then off until the lists are
  loaded again, with a line in the log. All rules together get 50 ms for one
  address; past that it loads as it is.

## Automatic redirects

Block Automatic Redirects (C55; owner, 2026-11-15) stops a main-frame
navigation to another site that no user action started: a timer, a script
or a refresh tag sending the page to an ad host. It is off everywhere by
default. Settings > General > Block Automatic Redirects turns it on for
every site, and Website Settings > Page > Automatic Redirects (Default,
Block, Allow) per site; a private tab's choice stays in `PrivateSession`.
The rule is `RedirectGuard` in BrowserCore, one per tab, asked from
`BrowserTab.shouldStartLoad` before anything else can load the address.

- **What counts as the user's.** WebKit cannot say: the browser's clicks
  are synthetic, so WebKit sees no user gesture on any of them, and a
  page's timer that calls `click()` on a link reports a link activation
  (`WKNavigationTypeLinkActivated`) exactly as the user's click does. So
  the browser keeps its own record, as for pop-ups: its last click into
  the page (the pointer's, smart focus's, the phone's, the page menu's
  Skip Intro), Send Enter, and every load it starts itself (a typed
  address, a favourite, a phone's link). A navigation within 5 s of that,
  before the next page commits, is the user's: the HTML standard's
  transient activation, which Chrome and Firefox keep for 5 s and which
  ends with the document it was given to.
- **What else goes through.** Back, Forward and Reload; a navigation
  within the page's own site (registrable domain, `MediaRequest.site`);
  the tab's first page; a server redirect of a load the user started,
  however slow; a form the page posts by itself (SAML, OpenID Connect's
  `form_post` and 3-D Secure hand back that way); and a navigation back to
  a site the user came through since their last action, which is how a
  signed-in provider returns the user with no click. A load the page
  started passes nothing on: its server's next hop is judged on its own,
  so a page cannot step onto its own site and have the server send it on.
- **Search engines' bounce pages.** A result on Bing or Brave Search goes
  through the engine's own page (Bing's `/ck/a`, Brave Search's `/go/`),
  whose script sends the tab on once the page is up, after the click's
  activation ended with the results page. Such a page may send the tab
  on when a load the user started brought it there
  (`RedirectGuard.isSearchBounce`, reason `searchBounce`); a results
  page's own timer that steps onto its bounce page gets no pass. X's
  `t.co` is one of them: every outside link on X goes through it, and it
  forwards a browser by script
  ([bug](bugs/2027-01-01-links-from-x-stop-at-t-co.md)).
  DuckDuckGo's `/l/` counts too, though link cleaning usually unwraps it
  on the click, as it does Google's `/url`. The idea and the paths come
  from wBlock's redirect guard (GPL-3.0, idea only), which lets those
  pages through whoever opened them.
- **What the viewer sees.** The page stays where it is, a toast says
  "Stopped a redirect to ads.example. The page menu can open it.", and the
  page menu offers two rows above Zoom: Open ads.example (loaded as the
  browser's own load, so without the page's Referer) and Allow Redirects
  on This Site (sets the site to Allow, then opens it). The rows go when a
  new page commits. The log says `Stopped an automatic redirect from <page>
  to <target>`, both through `DiagnosticsLog.page`, so a private tab's
  sites are not named.
- **Why off by default.** The owner's choice. The code would allow it on:
  the sign-in returns and posted forms above go through, and a stopped
  redirect is one press away. What it would still stop is a sign-in
  provider that sends the user on to a third site with no click, a
  payment page that hands off by `location` rather than a posted form,
  and a page that waits more than 5 s after a click before it navigates.
  Safari has no such switch.

In the simulator (tvOS 27.2, `/redirects` on the test server, whose other
name is another site): with the setting on, `?kind=timer`, `timer-click`,
`script` and `meta` stayed on the page with the toast, Open in the page menu loaded the
target, and `click`, `signin` (the provider returns by script) and
`signin-post` (by a posted form) reached their pages; with it off the
timer's redirect went through (`PlaybackHardening`
`testTimerRedirectIsStoppedOnlyWhenBlocking`,
`testScriptAndRefreshRedirectsAreStopped`,
`testClickAndSignInRedirectsGoThrough`). The log (`Redirect check`, `Stopped an
automatic redirect`) shows why WebKit's navigation type cannot decide: the
timer's, the script's and the refresh tag's navigations were `other`, and
so was the user's click whose handler set `location`; the timer's
`click()` on a hidden link was `linkActivated`, as the user's click on a
link was. The provider's posted form was `formSubmitted`.

## HTTPS first

Every main-frame navigation to an http address, a link or a redirect as
much as a typed address, is tried over https first: the navigation
delegate sets `WKWebpagePreferences.preferredHTTPSNavigationPolicy`
(iOS and tvOS 18.2 API, an optional bridge part) to automatic fallback,
so WebKit loads the https address and, when that fails, the http one
(`HTTPSFirst` in BrowserCore). WebKit applies it to the main frame only.
Local hosts (localhost and `*.localhost`, IP addresses, `.local` names and
names without a dot) load as asked: LAN devices rarely serve https.

A host typed without a scheme still opens over https directly
(`URLResolver.resolve`), since an explicit https address gets no help from
WebKit's upgrade. If that load fails because the server refused or dropped
the connection, did not answer, or its TLS failed (no certificate, an
untrusted or expired one), the tab loads the same address over http and
shows "<host> has no secure connection. Opened over HTTP." That http load
is marked as the tab's allowed http host, so WebKit does not try https a
second time. A host that does not exist fails the same way over http, so
it does not fall back. `localhost`, IP addresses (IPv6 with or without
brackets: `[::1]:8080`, `fe80::1`), `.local` names and a single name with a
port (`nas:5000`, `homeassistant:8123/lovelace`) typed bare open over http
directly. A single name without a port (`nas`) is a search, and so is text
whose part after the colon is not a port (`note:to self`, `time:10:30`).
When a name with a port turns out to be a search (`psalm:23`), the host is
not found and the error offers a search for the typed text
(`URLResolver.searchOffer`).

Settings > Privacy > HTTPS-Only (off by default) asks WebKit for an error
instead of the fallback. A page without https then does not open: an
alert says "<host> has no secure connection", explains that over HTTP what
is sent and shown can be read and changed on the way, and offers Open over
HTTP Once (a tab in the background, or under a screen, gets a toast). The
choice holds for that host in that tab until the tab commits a page of
another host. A typed bare host whose https fails gets the same alert
instead of the fallback.

In the simulator (2026-11-07), with `-WBPageProbe location.href`:
`http://example.com/` loaded as `https://example.com/`,
`http://httpforever.com/` (no https) fell back to http, and
`http://127.0.0.1:8470/find` stayed http. With HTTPS-Only on,
`http://httpforever.com/` failed with -1200 (a TLS error) and showed the
alert; Open over HTTP Once loaded it over http.

Only the unit tests cover the fallback itself. On the Apple TV,
`neverssl.com` typed bare opened without needing it (its https answers),
and `<ip>.nip.io` does not resolve there (the network's DNS drops names
that point at private addresses), so no host on the LAN could fail https
on purpose.

A typed address whose host cannot be found, or where nothing answers
(after the http fallback, when there was one), asks "Search for '…'
instead?" with a button for the search engine from Settings, since a word
that looks like a host ("node.js") opens as an address
(`URLResolver.searchOffer`). Other failures, a search that fails and a
link that fails keep the error toast; a tab in the background gets a toast
instead of the question. In the simulator, `nosuchhost.invalid` typed in
the search screen showed the question over the page.

## Sign-in and certificates

The navigation delegate answers WebKit's authentication challenges
(`webView:didReceiveAuthenticationChallenge:completionHandler:`, an
optional bridge method; `HTTPSignIn` in BrowserCore decides):

- **HTTP Basic and Digest** (and the default method) from the host of the
  page the tab is loading or shows: a Sign In alert titled with the host,
  quoting the server's realm (control characters removed, at most 80
  characters), with User Name and Password fields for the TV keyboard.
  Basic over http adds that the password is sent unencrypted. A wrong
  password asks again with "The user name or password was not accepted",
  three times at most; then, or on Cancel, the load goes on without
  credentials and the server's own 401 page shows.
- **Another host's challenge** (a frame, an image, a script) goes on
  without asking, so a third party cannot put up a prompt that looks like
  the page's. A tab in the background, or one with a screen over it, does
  not ask either; a reload asks again.
- **The credential** goes to WebKit with `.forSession` persistence, for
  that protection space. WebKit keeps it in the tab's data store's session:
  the app's for normal tabs, the private store's, in memory, for private
  tabs, so it ends with the last private tab. The browser writes nothing
  and logs only `HTTP sign-in asked by <host>` (no host for a private tab).
  There is no Keychain save: nothing in the app's storage rules needs one
  yet.
- **A certificate the user accepted** with Visit This Website Anyway
  (below) passes for its host and port: the handler answers the server
  trust challenge with that trust (`URLCredential(trust:)`).
- **Everything else**, the certificate check (server trust) first, gets
  WebKit's own handling.

A certificate WebKit refuses ends the load with an error
(`CertificateProblem`: untrusted, unknown authority, expired, not yet
valid, a client certificate asked for, or a failed handshake). Unless the
https-first fallback above applies (a bare typed host, or HTTPS-Only), the
tab goes back to what it showed (the start page for a new tab) and "This
Connection Is Not Secure" names the host and what failed, with Go Back;
a tab in the background, or under a screen, gets a toast.

### Visit This Website Anyway

For a NAS, router or printer on the home network that serves https with
a certificate it made itself (C24, 2026-12-18;
[`roadmap/candidates/c24-http-auth-prompts-certificate.md`](roadmap/candidates/c24-http-auth-prompts-certificate.md)
compares the other browsers). The screen above then also offers Show
Details. Go Back keeps the focus, so a stray Select opens nothing. Show
Details opens "Visit This Website Anyway?": the certificate's subject,
the warning that someone posing as the host could read and change what
is sent and shown, and how far the exception reaches, with Go Back
focused and Visit This Website Anyway. That button records the exception
and loads the address again.

Show Details appears only when all of these hold
(`CertificateExceptions.refusal` in BrowserCore; the log names the
reason when one fails, never the host):

- **A normal tab.** A private tab gets Go Back only, and the handler
  never applies an exception in a private tab, even one granted in a
  normal tab.
- **HTTPS-Only is off.** Turning it on also stops exceptions granted
  before.
- **The certificate is the problem**: untrusted, an unknown authority,
  expired or not yet valid. A client certificate or a failed handshake
  has no certificate to accept.
- **WebKit's error names the certificate**
  (`NSURLErrorFailingURLPeerTrustErrorKey`, or the older
  `NSErrorPeerCertificateChainKey`). The exception holds for that
  certificate's SHA-256, so a certificate that changes asks again.
- **The host is not known to use HSTS** (`CertificateSession.knownHSTS`).
  WebKit has no public call for it, so two checks run, and either one
  missing from a tvOS release refuses: CFNetwork's private
  `_CFNetworkIsKnownHSTSHostWithSession` with no session, which answers
  from the preload list (true for `.dev` and `.app` names, github.com
  and paypal.com on macOS 27.2; false for example.com, IP addresses and
  `.local` names), and the profile store's HSTS records
  (`_WKWebsiteDataTypeHSTSCache`), which hold the hosts that sent
  Strict-Transport-Security. WebKit lists those by site, so a site any
  of whose hosts sent the header counts for all of them.
- **WebKit can end its network process** (the private
  `-[WKWebsiteDataStore _terminateNetworkProcess]`, below).

The exception (`CertificateSession`, memory only) covers one host and
port with that one certificate. Nothing is written to disk. It ends when
the app quits, at a profile switch (`ProfileContext.activate`), and with
Clear Cookies & Website Data and Clear History & Website Data
(`DataCleaner`). While a page's host and port have one, the toolbar, the
pointer's pill and the autofill prompt show it as not secure, whatever
the scheme. The log writes `Certificate exception for <host>:<port>`.

The delegate is asked about a certificate only when a connection opens.
Removing the exception alone left the connection it had opened in
WebKit's network process, and the page went on loading over it: in the
simulator the test server, which keeps connections alive, served four
more loads in the eight seconds after Clear History & Website Data. So
when exceptions end and there was one, the app also ends the network
process. WebKit starts a new one for the next load, whose connection asks
again. One network process serves every store, so private tabs lose
their sign-ins at that moment too. That happens only in a run that used
Visit This Website Anyway.

In the simulator (tvOS 27.2, Debug, 2026-12-18), against the test
server's `/cert-visit` on its self-signed port, `PlayerAndSignIn`'s C24
tests: Show Details and Visit This Website Anyway opened the page, its
own fetch passed and the toolbar read Not Secure; the same page under
`localhost` failed and asked again; a private tab offered Go Back only;
after a relaunch the address failed again; after Clear History & Website
Data a page that opened itself every two seconds stopped.

In the simulator (tvOS 27.2, Release, 2026-11-08), against the test
server's `/auth/basic`, `/auth/digest` and its self-signed HTTPS port:
`PlayerAndSignIn` signed in with Basic, with Digest after one wrong
password, and showed the certificate screen for `127.0.0.1`.

## Page margins

Pages reach the screen's edges: the web view's scroll view uses
`contentInsetAdjustmentBehavior = .never` (`BrowserWebView.fillsScreen`).
Settings > General > Page Margins > Safe Area puts back the automatic
adjustment (about 90 points at the sides and 60 at the top and bottom on
a 1080p TV), for a TV that overscans. Only the page moves: the status
capsule, toasts, the pointer's edge margins and the menu stay where they
were. The in-page video fill (`reachesScreenEdges`) still forces the
edges and puts back whichever behaviour was set when it ends.

On the Apple TV: hurriyet.com.tr and `/find` (a fixed banner) reached all
four edges, and the pointer reached the top-left corner and opened
hurriyet's menu from the button there. Switching to Full Screen applies to
the page on screen at once. Switching to Safe Area insets the top and
bottom at once, and the sides only from the next page a web view loads.

## Page media

`PageScripts.mediaState` runs at document start in every frame, in the
video bridge's world after the bridge, and posts each `<audio>` and
`<video>` element's `play`, `playing`, `pause`, `ended`, `seeked`,
`ratechange`, `volumechange`, `durationchange` and `emptied` events, and
`unload` when the document goes, to the `__wbMedia` handler. Media events
neither bubble nor leave a shadow root, so it listens on the document and
on each shadow root the bridge's sweeps find (`PageFunctions.mediaEvents`,
`__wbVideo.watchRoots`): a film in a web component reports like any other
([bug](bugs/2026-12-18-now-playing-misses-shadow-root-videos.md)). The tab keeps the latest report per element in memory
(`PageMediaSession` in BrowserCore) and forgets them with each new
document. `PageMediaCenter` turns that into:

- The screen stays awake (`isIdleTimerDisabled`) while something plays on
  the shown tab and the app is in front. A muted loop (a page's moving
  background) does not count. Pausing, the end, another tab or the
  background lets the TV sleep again.
- Now Playing is WebKit's (decided 2026-11-07, see below). In a profile
  with Hide What's Playing on (`NowPlayingPrivacy`, [`privacy.md`](privacy.md)),
  its web views have the Media Session API off (`_setMediaSessionEnabled:`,
  an optional bridge part; a change of the setting reaches live web views
  at once) and `PageAddOns` adds a client-world script, in every frame,
  that sets each media element's `title` to the app's name: WebKit's
  `mediaSessionTitle` takes the element's title before the document's
  title and the source's site, so that is what it publishes.
- The audio session is `.playback`, mixable, and active while something
  audible plays, and is let go when nothing does, so audio can go on in the
  background (`UIBackgroundModes` has `audio`). Mixable because the sound
  is WebKit's: its GPU process plays it under an audio session of its own,
  which WebKit activates as the element starts, and the app's activation
  right after it must not compete with it (docs/bugs/2026-11-08-source-a-stuck-at-zero.md, source A at 00:00).

Every update weighs the script's reports against WebKit's own state
(`requestMediaPlaybackStateWithCompletionHandler:`, an optional bridge
part; `PageMediaSession.verdict`):

- WebKit says the page has no media, or its media is suspended: nothing
  plays, whatever a report the page left behind says (an element
  suspended without a `pause` event, a frame that went without
  `unload`). The screen may sleep at once.
- WebKit says "playing": the screen stays awake and the audio session
  active, even when the reports say everything stopped. On the owner's TV
  (2026-11-08) a page's player sent `pause` and `playing` back and forth
  while its video played, and the screen saver came on. The one exception
  is a page whose playing media, by the reports, is only muted loops:
  WebKit's state covers the whole web view, so its "playing" is then that
  loop, and the reports decide as below.
- WebKit says "paused", or cannot tell: the reports decide, and the
  screen may sleep only after they have said nothing plays for 5 s
  (`PageMediaSession.settleTime`). WebKit's "paused" alone does not
  count: for the film site's source B it answered "paused" for 12 s while
  the video played (simulator, 2026-11-08). A real pause reaches the
  reports as a `pause` event.

WebKit says nothing when its own state changes, so while the verdict
leans on WebKit or on the 5 s of grace, the app asks again after the
grace (or every 5 s while WebKit and the reports disagree).

The log line for a change names the report that caused it: `Page media
stopped after pause (WebKit: playing)`, with `, muted` when the element is
muted; `Screen saver held off …` and `Screen saver allowed …` say when the
idle timer changes. Interruptions of the app's audio session are logged
too.

**Suspended, not paused.** A tab that goes to the background, and the page
under the menu, a panel, the search screen or the start page from Home, have
their media suspended
(`setAllMediaPlaybackSuspended:completionHandler:`): it stops where it is,
the page cannot start it again, and it plays on from there when the tab is
shown or the screen closes. Before, a background tab's media was paused
and stayed paused, and the menu left the page playing under it. A text
prompt and an alert do not suspend. The native player pauses the page's
video and then suspends the page's media until it closes (Picture in
Picture included): some players have a watchdog that plays a paused video
again within a second, which played and decoded it under AVKit with the
sound doubled (docs/bugs/2026-11-08-watchdog-replay-under-player.md). The pause comes first, so the video
stays paused when the player closes and is moved to the player's position
as before; the suspension ends before that move. Suspensions come in pairs:
the tab keeps its reasons (background, covered, native player, Reader, the
start page, a locked profile, closing) and resumes when none is left, so a menu opened
and closed during Picture in Picture does not wake the page. Nothing lifts
closing ([Closing a page](#closing-a-page)). Keep Playing is not affected: the player's tab
reports nothing playing while suspended, so it is never kept playing
behind, and other tabs keep their own reasons. A WebKit
without the call, or a launch with `-WBScriptMediaPause YES`, pauses a
background tab as before and leaves the menu alone. In the simulator
(2026-11-07), `/audio?autoplay=1`: under the menu for 7 s its reports
stopped at 5.2 s and went on at 7.9 s after it closed; with a new tab in
front for 8 s they stopped at 21.9 s and went on at 23.2 s when the tab
closed.

**Keep Playing** (owner, 2026-11-08). Settings > Tabs > When You
Switch Tabs: Pause the Media (the default, as above) or Keep Playing; This
Site > Page has the same row per site (in a private tab for private tabs
only, in memory, like every This Site choice). With Keep Playing, a tab that
plays sound when another tab is shown is not suspended and goes on behind
it (`BackgroundMedia` in BrowserCore, `TabManager.playingBehind`); its
engine is never dropped as one past the four live ones, and a page process
that ends still reloads as before. A tab with nothing audible playing is
suspended as before, so a hidden page cannot start a sound unseen. Rules:

- Sound in the shown tab stops the sound behind it (that tab's media is
  suspended, as if Keep Playing were off); a muted or silent tab on either
  side stops nothing.
- The screen saver, the audio session and Now Playing follow the shown
  tab when it has media, else the tab playing behind it that was left
  last (`BrowserViewController.mediaTab`). WebKit's own Now Playing
  picks the playing element across all web views itself, so the remote's
  Play/Pause reaches the tab that plays. The phone's media buttons and its
  Now Playing read act on the same tab (`PhoneRemote` uses `mediaTab`).

In the simulator (2026-11-08) `/audio?autoplay=1` in one tab kept sending
`audio=playing` reports with `hidden=true` after `/find` opened in a new
tab; with Pause the Media its reports stopped when `/find` opened.

**What the page is told about its visibility.** jacknjill's Nebula branch
holds `document.hidden` false on video pages and replays
`visibilitychange`, for players that tear their stream down when the page
goes hidden. Measured in the simulator (tvOS 27.2, 2026-11-09, `/visibility`,
a playing muted video): under the native player the page gets
`visibilitychange` with `hidden=true` (AVKit's full-screen presentation
takes the browser's view out of the window) and `hidden=false` when it
closes; under the menu it gets nothing; with the app in the background
`hidden=true`, and `hidden=false` back in front. A tab behind another is
hidden too, and WebKit plays its sound on regardless (the measurement
above), which is what Keep Playing needs. So nothing pretends the page is
visible: under the player the page's media is suspended anyway, and a
player that tore its video down there is what the hand-back ladder brings
back ([Video](#video)). Left open: a site that pauses its own audio on
`visibilitychange` stops under Keep Playing; no such site was found or
tried.

**Now Playing has one owner: WebKit.** WebKit's GPU process publishes the
page's media to MediaRemote on its own, as a player under the app
(`com.apple.WebKit.GPU/<bundle id>` in the simulator's
`mediaremoted` log): the document's title, or the page's Media Session
metadata and artwork when it sets them, the duration, position and the
real playback state, and the remote's commands go straight to the element
(which is why a held Play/Pause over a playing page video pauses it, see
Video). Until 2026-11-07 the app published a second player from the page
script's reports (`MPNowPlayingInfoCenter`, with the site and the page's
`og:image`, and `MPRemoteCommandCenter` commands through a page script).
The simulator's log showed both setting a Now Playing item for one sound,
and the system UI resolving to the app's own player, which it reported as
"Paused" while the page played: tvOS reads the state from
`MPNowPlayingInfoCenter.playbackState`, which the app never set. Only
WebKit knows the element's real state, honours the page's Media Session
actions and already gets the hardware button, so the app's publisher is
gone; the system UI then saw "Playing" from WebKit's player alone. For a
private tab WebKit publishes an empty title (checked in the log with
`-WBTestPrivate YES`), so no page title leaves the tab; before, the app
showed "Private Tab". The TV's Control Center shows no card for either
publisher, nor for a bare app with only Apple's player
([bug](bugs/2026-11-08-control-center-no-audio.md)).

On the Apple TV the media reports arrive (the diagnostics log reads "Page
media playing" for `/audio?autoplay=1`; before 2026-11-07, "Now
Playing: the page's audio"), and the audio went on
after the TV button took the app to the home screen, `document.hidden`
true, until the app was stopped. tvOS 27.2's Control Center showed no
Now Playing tile, neither for the page's audio nor for AVKit's own
player, so what the system shows from Now Playing is unchecked; the
iPhone's remote needs the owner's phone. A synthetic click on the page's
own Play button did not start the `<audio>` element; autoplay did.

While the native player is on screen, AVKit keeps the screen awake,
publishes Now Playing from the item's metadata and answers the remote
commands itself, so the page's part steps aside. The player's metadata
carries the title (in a private tab "Private Tab"), the site as subtitle
and the page's image or icon.

### Play/Pause twice over page media

What it does: [`remote-controls.md`](remote-controls.md#playpause-twice-over-page-media).
While page media plays, tvOS turns the Siri Remote's Play/Pause into a
MediaRemote command for WebKit's Now Playing player
([the bug](bugs/2026-11-08-held-play-pause-missed.md)), and WebKit calls the
page's `navigator.mediaSession` action handler for `play` or `pause` when
one is set, in place of playing or pausing the element itself.

- **The browser's handlers.** `PageScripts.mediaState` sets both, in every
  frame, in the client world, where the page cannot see them. Each does
  what WebKit does without a handler: `pause` pauses every playing element
  of the frame that is not a muted loop, `play` plays those again (else
  the element that played last). Then it posts `{event: "session"}` to the
  app. `MediaDoublePress` takes two within 0.5 s as a double press: the
  toolbar comes up (`raiseToolbarKeepingMedia`), and the media, toggled
  twice, is as it was. A Play/Pause press that reaches the app less than
  0.5 s after a command is the same double press: the app raises the
  toolbar and plays or pauses the media back (`window.__wbMediaUndo`).
  A command counts as the user's media gesture, so This Site > Autoplay >
  Block lets the media play.
- **A page's own handlers.** A page may set its handlers in its own world,
  and there the last one set wins: before, a page's handler replaced the
  browser's and the app heard nothing. `PageFunctions.mediaSessionChain`
  runs first in the page's world (in `PageScripts.videoShim`) and replaces
  `MediaSession.prototype.setActionHandler` for `play` and `pause`: the
  page's handler is kept in the page's world and WebKit's slot keeps the
  browser's. The chain tells `mediaState` that the page has one, or no
  longer has one (`session.set.<action>`, `session.unset.<action>`). On a
  press WebKit calls the browser's handler, which posts to the app as
  always and, when the page has its own, sends `session.run.<action>` on
  the window instead of playing or pausing itself; the shim stops it and
  runs the page's handler a microtask later. Run at once, the page's
  handler read the event's type from `window.event` (measured in tvOS
  27.2, docs/research/2026-12-03-prepared-frame-fix). The page's handler
  gets what WebKit would give it (`{action}`, no `window.event`, its
  exception on the page's `error` event), within the same task as
  WebKit's call: under 1 µs per press in the Mac's WebKit (the bug file
  has the numbers and what else changed for such a site). The events' type
  starts with the navigation's channel and the listening world stops each
  before any listener of the page's (until 2026-12-01 they were
  `__wbMediaSession.<action>`, which a page could hear and send). A page
  that read the channel in a frame it prepared can send them, but each
  only sets, drops or runs its own handler: only a function of the
  browser's world that WebKit called tells the app of a press. Until
  2026-12-04 the page's handler sat in the slot inside a wrapper that told
  the app, so a page that sent the wrapper's event itself pressed Play/Pause
  for the user ([bug](bugs/2026-12-03-prepared-frame-reads-launch-names.md)).
  A call from another frame's session, or one WebKit would refuse, goes to
  WebKit's own function. The page can still see that `setActionHandler` is
  not the native function.
- **Hide What's Playing** turns the Media Session API off
  (`NowPlayingPrivacy`), so neither script finds `navigator.mediaSession`,
  and a press only plays or pauses, as before. Keeping the double press
  there needs another way to blank Now Playing's metadata (the bug's open
  question).
- **Seen in the tvOS 27.2 simulator** (2026-11-15,
  `FocusTransitions.testDoublePlayPauseRaisesTheToolbarWhileMediaPlays`
  and `testDoublePlayPauseKeepsThePagesOwnMediaHandlers`): in 2 of 6
  launches the first press went to WebKit's player and reached the
  browser's handler, and on the page with its own handlers, the page's
  handler through the wrap; the second press reached the app, which
  raised the toolbar and played the audio again. In the other 4 both
  presses reached the app, the old cycle. Two commands in a row, the TV's
  case, were not seen in the simulator; `MediaDoublePressTests` covers
  them, and the TV check is item 22e of
  [`device-checklist.md`](device-checklist.md).

### Siri's skip and seek over page media

What it does: "skip forward 30 seconds", "go back 10 seconds" and "skip to
5 minutes" from Siri, and the skip buttons of Control Center or the
iPhone's remote, move the page's playing audio or video, by the same rule
as Left and Right in full screen (`MediaSeek.target`): within 0 and the
duration, a live stream within what it can seek in. The shown tab gets the
same position toast ("0:52 / 3:00"). C18; measured in the tvOS 27.2
simulator on 2026-11-16 with `scripts/sim/media-command.py`
([`testing.md`](testing.md#media-commands)).

**What reaches the app, and what does not.**

- The commands go to WebKit's Now Playing player
  (`com.apple.WebKit.GPU/<bundle id>`), never to the app's own
  `MPRemoteCommandCenter`: the app is not a player, and it registers no
  command (`-WBAppNowPlaying` is off, see
  [the Control Center bug](bugs/2026-11-08-control-center-no-audio.md)).
  `MPSkipIntervalCommand` and `changePlaybackPositionCommand` exist on
  tvOS 27.2, but only for a player of the app's own.
- WebKit's player tells `mediaremoted` it supports Play, Pause,
  TogglePlayPause, SkipForward and SkipBackward (with a 15 s interval),
  SeekToPlaybackPosition and the begin and end of fast forward and rewind.
  The browser's media session handlers do not change that list.
- WebKit maps SkipForward, SkipBackward and SeekToPlaybackPosition to the
  page's media session actions `seekforward` (with `seekOffset`),
  `seekbackward` and `seekto` (with `seekTime`). With no handler set on
  the page at all, the element moves itself (WebKit's default, 15 s when
  the command names no interval), as measured with Hide What's Playing,
  which turns the Media Session API off: +10, -5 and "to 20" all moved the
  audio. **With the browser's play and pause handlers set (Play/Pause
  twice, above) and none for these actions, tvOS 27.2's WebKit dropped
  every skip and seek**: the command was delivered (`mediaremoted` logged
  it sent to WebKit's player, success) and nothing moved. WebKit's main
  branch now falls back to the element in `MediaSession::callActionHandler`;
  tvOS 27.2's evidently does not. So since 2026-11-15 the browser had
  broken Siri's seeking on every page where the Media Session API is on.
  Two clean runs showed it (a fresh launch each, app in front). One earlier
  run in the same session saw the seeks work with the handlers set, after
  a Pause and a Play command had gone to the browser's handlers; it was
  not reproduced and is not explained.

**What the browser does.** `PageScripts.mediaState` sets `seekforward`,
`seekbackward` and `seekto` handlers too, in every frame, in the client
world. Each picks the element WebKit would act on (the frame's last played
element while it plays, else another playing one that is not a muted loop,
else the last played) and posts where it stands to the app (`event:
"seek"`), with the offset or the time. `BrowserTab` reads the command
(`MediaSeek.RemoteSeek`: no interval means 15 s, the one WebKit offers the
TV), works out the target with `MediaSeek.target`, seeks the element
through `__wbMediaCommand` and logs `Media command seekforward: now at
0:16`. A command that cannot move the media (at an end, a live stream with
nothing to seek in) moves nothing and logs that. A page's own handler for
one of these actions replaces the browser's, so the page decides, as in
Safari; one the page removes brings the browser's back
(`PageFunctions.mediaSessionChain`). Hide What's Playing keeps the API off,
and WebKit's default does the seeking there.

Measured in the simulator (`/audio?autoplay=1&seeks=1`, 30 s file): with
the app in front, skip forward 10 from 7.2 s landed on 17.3 s, skip back 5
on 14.4 s, seek to 20 on 20.0 s, seek to 3 on 3.0 s; skip forward with no
interval and seek to 300 went to the end (then the loop started over), and
skip back 30 from 4 s to 0. With the app in the background, skip forward
10 and seek to 25 worked the same. With the page's own `seekforward`
handler, skip forward reached the page's handler and moved nothing, and
skip back still moved the audio; with the handler set and removed, skip
forward moved it again. Play and pause commands still reached the
browser's handlers.

**How a command finds the player** is still for the TV to show. In the
simulator, a command sent to WebKit's player by name arrived. One sent to
"the now playing app" without naming a player, from the test tool, was
dropped by `mediaremoted` ("No now playing client can be found"), in front
and in the background. Yet PineBoard's own Play/Pause command, which names
no player either, was resolved to WebKit's player during
`FocusTransitions.testDoublePlayPauseRaisesTheToolbarWhileMediaPlays`. So a
system sender is resolved to the page's player, as the remote's Play/Pause
on the TV shows; whether Siri's commands take that route is the TV check,
item 74 of [`device-checklist.md`](device-checklist.md).

### Closing a page

A tab that closes (Close, Close All, the phone's Close, a script closing
its tab) and every tab of a profile being left go through one path,
`BrowserTab.close`:

1. `silence`: the page's media is suspended for `closing`, a reason
   nothing lifts (paused on a WebKit that cannot suspend), and its element
   full screen ends (`closeAllMediaPresentationsWithCompletionHandler:`).
   A profile switch runs this for every tab first, before anything waits
   (`ProfileLeave` in BrowserCore), and closes the tabs only after the
   saves, which read the live pages.
2. The web view leaves the screen, its delegate is cleared and WebKit's
   `_close` closes the page in WebKit's own processes, on the next turn of
   the run loop, so never inside one of WebKit's callbacks.
3. The tab drops the web view. A dropped engine (an idle tab, a memory
   warning, cleared website data, a background tab whose process ended)
   lets go of its web view the same way.

Before 2026-12-01 a close only took the view off the screen, and the page
played on until the last reference to the view went
([bug](bugs/2026-12-01-profile-switch-old-audio.md)). Two seconds after a
close the diagnostics log says how many of the closed web views are still
in memory: "Closed 1 tab: 0 of 1 web views still in memory 2 s later",
"Old profile's tabs: 0 of 3 …" for a switch.

A switch then ends WebKit's processes too (`WebKitProcesses`, the last
step of `ProfileLeave`). WebKit's GPU process is one for the app, and its
shader cache, in memory and in `Library/Caches/com.apple.WebKit.GPU`, is
shared by every profile: in the simulator a WebGL program Guest compiled
took 28 ms in the next profile, against 1614 ms the first time, so a page
could tell what the previous person's pages compiled. WebKit has no
setting for the folder. The process tries to end by itself only once,
when WebKit tells it to prepare for suspension, and stays if a web content
process's connection is still open then; on the TV it stayed after media
([bug](bugs/2026-12-22-gpu-process-outlives-switch-after-media.md)). So the
step ends every web content process (`_terminateAllWebContentProcesses`, a
private `WKProcessPool` method checked as `WebKitProcessPoolProcesses`) in
the pool of every web view made since the last leave: each configuration
the app makes has a pool of its own, and WebKit's `_sharedProcessPool` is
yet another, which knew no GPU process and ended nothing. Then it ends the
GPU process with WebKit's C SPI `WKContextTerminateGPUProcess` and goes on;
in the background the app waits up to 5 s for the process to be gone
(`_gpuProcessIdentifier`), then removes the folder. The
next profile shows at once, but makes no web view before that: the new
browser's engine gate waits for it beside the cookie restore, and so do
the extensions' background pages and the PDF reader. Every web view is
made by `WebKitRuntime.makeWebView`, which logs one made too early. After
5 s the folder goes whether or not the process has ended; removed under a
live process it frees nothing of what the process holds in memory
(measured: the same program was still warm). A launch removes the folder
before the first web view. The log line is "WebKit's GPU process ended
within N ms of the old profile's pages; its shader cache was removed".

Why this way, of the ways a page can be stopped:

| Way | Stops | Public | Notes |
| --- | --- | --- | --- |
| `pauseAllMediaPlaybackWithCompletionHandler:` | media, until the page plays it again | yes (iOS 15) | a page with a watchdog plays again within a second ([bug](bugs/2026-11-08-watchdog-replay-under-player.md)) |
| `setAllMediaPlaybackSuspended:completionHandler:` | media, until the app resumes it | yes (iOS 15) | already used under screens and for background tabs; held `play()` calls play once resumed, so nothing may resume it |
| `closeAllMediaPresentationsWithCompletionHandler:` | element full screen, Picture in Picture | yes (iOS 15) | not a silencer by itself |
| Load `about:blank` | the document, by navigating away | yes | a navigation the tab would see, `pagehide` and `unload` run the page's script, the old page may go into the back and forward cache, and it must come after the saves |
| Release the web view | everything, when the last reference goes | yes | WebKit's full-screen window, a task or a callback in flight can keep the view |
| `_close` | everything, now | no (WebKitWebViewClose) | what WebKit does when the view is released, without waiting for that |

All of them are asynchronous: the call returns and WebKit's processes act
on it. The suspension is sent before the leave waits for anything, and the
close after the saves; the release stays the fallback where `_close` is
missing.

## Keyboard shortcuts

With a Bluetooth or other hardware keyboard: ⌘L the address bar, ⌘T a new
tab, ⌘W close the tab, ⌘R reload, ⌘[ and ⌘] back and forward, ⌘F Find on
Page (`UIKeyCommand`s on the browser, ahead of the system's own handling).
They do nothing while a panel is open. Arrow keys still move the pointer,
and Page Up and Page Down still jump the page.

## Fit to Width

Some sites (hurriyet.com.tr among them) centre a fixed column about 1,000
CSS pixels wide, so on a TV most of the screen is empty margin. Fit to
Width zooms such a page until its column fills the screen's width. The
page reports its layout at zoom 1 (`PageScripts.layoutBoxes`, run in the
client world: it sets the root's zoom to 1, measures and puts it back in
one run, so nothing is drawn in between): the viewport, the document's
scroll width, and the boxes of the elements up to six levels under the
body. The column is the widest box that is centred, 30 to 95% of the
viewport wide and at least half its height; a page wider than the screen
uses its scroll width and zooms out. The zoom is the viewport's width
times 0.98 over the column's width plus the margins and padding of its
full-width ancestors (the body's margin grows with the zoom too), in 5%
steps, between 50% and 300% (`FitToWidth`).

- This Site > Fit to Width applies it and keeps the zoom for the site, as
  Zoom In and Out do; a page that already fills the width says so in a
  toast.
- Settings > General > Fit Narrow Pages to Width (off by default) fits
  every page that would grow by 15% or more, half a second after it loads,
  unless its site has a zoom of its own. It never shrinks a page and is not
  remembered, so the page is measured on every load. It shares that
  measurement with the automatic fit of a page too wide for its zoom (Page
  zoom), which runs with the setting on or off and is not remembered
  either.

In the simulator (2026-11-07), `/narrow` (a 1,000-pixel column in a body
with margins) went to 155% automatically and its column ended inside the
screen; before the margins were counted, 185% pushed it past the right
edge. A focus UI test chooses Fit to Width in This Site. On the Apple TV
(2026-11-07), This Site > Fit to Width took hurriyet.com.tr's front page
(a centred column about 1,230 points wide at 100%) to 150%, with the
column across the whole screen and nothing cut off; the zoom was then
reset to 100%.

## Reading

Settings > Reading has four choices for sites that are hard to read from
the couch, and This Site's Page section has each again for one site
(`ReadingOptions` and `SitePreferences.reading(settings:)` in BrowserCore;
Website Settings lists them):

- **Minimum Font Size**: Off, 12, 14, 16, 18, 20, 22, 24, 28, 32, 36, 40,
  48, 56, 64, 72 or 96 CSS pixels (`ReadingScale.minimumFontSizes`, the one
  list Settings, This Site and the phone use). Text drawn smaller grows to
  it, in every frame.
- **Text Size**: 50% to 800% (`ReadingScale.textSizes`: 50, 75, 90, 100,
  110, 125, 150, 175, 200, 250, 300, 400, 500, 600, 800).
  Every text grows or shrinks by that much and the layout keeps its
  widths: lines wrap sooner, boxes of fixed height can cut text off.
  Unlike Page Zoom, the page never gets wider than the screen. Below 100%
  is for sites made for a TV whose type is too big (after Nebula's 50 to
  200); Minimum Font Size still holds there.
- **Bolder Text** (off): text lighter than regular weight (300, 200) is
  drawn at 400, and text whose contrast with the colour behind it is under
  4.5 to 1 (WCAG AA) is moved towards black, or towards white on a dark
  background, only as far as that takes. Text over an image keeps its
  colour.
- **Hide Sticky Bars** (off): a bar fixed or stuck along the top of the
  screen scrolls away with the page (`position: absolute`, or `relative`
  for a sticky one), so the site's menu is still there at the top; one
  along the bottom is hidden. A bar is at least half the screen wide and at
  most 30% of its height. Kept as they are: dialogs (`role=dialog`,
  `aria-modal`, `<dialog>`, or one inside), consent banners (cookie,
  consent, privacy, GDPR, KVKK, a known consent platform, or a language's
  word for cookies or privacy such as çerez, Datenschutz or 개인정보, in
  the bar's id, class or text), anything holding a `<video>`,
  `<audio>` or a player's frame, a bar with the focused field in it, the
  full-screen element, and the browser's own `__wb` elements.

What WebKit offers did not work, measured in the tvOS 27.2 simulator on
`/readability` (a 12-pixel sample 93 points wide):

| Tried | Result |
| --- | --- |
| `-[WKWebView _setTextZoomFactor:]` (private; the selector exists), 1.5, also after a reload | no change: 12px, 93 points |
| `-webkit-text-size-adjust: 150%`, `text-size-adjust: 150%` on `html` | no change |
| `WKPreferences.minimumFontSize` 20, set on a live view or before the view was made | no change |
| the same with the private `-[WKPreferences _setTextAutosizingEnabled:NO]` before the view was made (agent U found it) | every sample at 20px, and at 30px when the minimum was raised to 30 on the open page, without a reload |

So Minimum Font Size is WebKit's own: at each main-frame navigation
(`BrowserWebView.willLoadPage`) and when a choice changes, the web view's
`WKPreferences` (shared with the configuration it was made from, so a
change reaches the page at once) gets the minimum, and text autosizing
goes off only while a minimum is set. Pages without one stay as WebKit
draws them. Turning autosizing off changed nothing measurable on desktop
pages (news.ycombinator.com, en.wikipedia.org, bbc.com, theguardian.com,
example.com: the same average text size and page height either way), nor
with the iPhone agent (en.wikipedia.org then served its mobile site, the
same either way). Where Text Size is set too, WebKit gets the minimum
divided by it (`ReadingOptions.engineMinimumFontSize`): the script scales
text measured with WebKit's minimum already applied, so 18 px at 150%
gives WebKit 12 and lands 12-pixel text at 18, not at 27. Both members are in the bridge check; a WebKit without them
leaves the minimum to the script below. The private switch is the risk: a
tvOS that drops it turns WebKit's minimum off (logged as a bridge line),
and the script takes over.

The rest is `ReadingScript` (BrowserCore), one script in WebKit's default
client world in the main frame: added at document start with each page's
add-on scripts (`PageAddOns`), and run again with the new choices on the
page on screen when Settings or This Site closes (`BrowserTab.applyReading`,
no reload). It never runs for standard choices, and a run with standard
choices undoes everything. It marks elements with `data-wb-fs`,
`data-wb-bold`, `data-wb-c` and `data-wb-bar` and styles them from one
style sheet (`#__wb-reading`); its state lives on the client world's
`window`, out of the page's reach.

- Text: once the document is parsed it reads every element that draws
  text of its own (and every field) with its own sheet switched off, so it
  sees the page's sizes, and gives each a size of `max(size × Text Size,
  the script's minimum)` in pixels, its line height scaled too when the
  page set one in pixels. An element whose size comes from its parent in
  `em` gets the same size either way, so overrides never compound. New
  elements (a `MutationObserver`, 0.4 s after the last change) are read
  the same way.
- Bars: on load, on scroll and after changes (at most every 0.4 s) it
  looks at what is drawn at 20 points along the top and bottom edges and
  takes the outermost fixed or sticky ancestor of each. Only what covers
  an edge now is checked, so a header that turns fixed after a scroll is
  caught then, and the work does not grow with the page.

In the simulator (2026-11-07), `/readability` with 18 px, 150%, Bolder
Text and Hide Sticky Bars: 12 → 18px, 14 → 21px, 18 → 27px, rem and em
text likewise, the page 1,920 pixels wide before and after; thin grey
`#aaa` at weight 300 became weight 400 in `rgb(102,102,102)`, the bold
sample stayed 700. Scrolled to 1,500, the fixed header, the sticky
sub-navigation, the bar added after 3 s and the header that turns fixed
after a scroll were all off the screen and the footer hidden, while the
privacy notice and the mini player stayed. This Site > Text Size 200%,
Minimum Font Size Off and Bolder Text Off then changed the open page
without a reload (12 → 24px, the thin sample back to 300 and `#aaa`):
"Reading on 127.0.0.1: text 77, bars 4, 23 ms". With WebKit's minimum: a
site's own 24 px with Text Size 100% drew every sample under 24 at 24 from
the first paint, and changing it to 16 px in This Site turned them to 16
on the open page (18 stayed 18), again without a reload. On real pages (the same
settings, a probe 8 s after the load): text under 18 pixels went from 507
to 127 elements on news.ycombinator.com, 321 to 123 on bbc.com/news,
1,135 to 517 on edition.cnn.com, 808 to 536 on theguardian.com and
3,715 to 888 on en.wikipedia.org (the rest are elements whose text sits
in a child that grew), no page got wider than the screen, and the bars at
the screen's edges went from two to none on bbc, cnn and the Guardian.
A full run on edition.cnn.com (831 text elements) took 268 ms in the
simulator.

On the Apple TV (tvOS 27.2, 2026-11-07; private tabs, the four choices
passed as launch arguments, so nothing was written): no bridge line, so
`WKPreferences` and the private switch passed the check. `/readability`
read as in the simulator: 12 → 18px, 14 → 21px, 18 → 27px, the page 1,920
pixels wide; the thin sample at 400 in `rgb(102,102,102)`; scrolled to
1,500, the header, the sub-navigation, the late bar and the header that
turns fixed were off the screen and the footer hidden, while the privacy
notice and the mini player stayed. On news.ycombinator.com text elements
under 18 pixels went from 318 to none and 270 grey ones got their
contrast, and the page stayed 1,920 pixels wide.

Limits: text in frames gets WebKit's minimum but not the script's size,
weight or colours; an element whose page script changes its class keeps
the size it was given; the script reads each element once, so text the
page later restyles is not read again. Reader's article sits in a shadow
root the script does not enter: Reader has a text size of its own
([Reader](#reader)).

## Reader

Reader shows the page's article as a clean page: its title, byline, text
and pictures, in the app's type or a serif one, in a column about 70
letters wide, centred (owner, 2026-11-15; C49). The article comes from Mozilla's Readability
0.6.0 ([`Browser/Resources/Readability`](../Browser/Resources/Readability/README.md),
Apache-2.0), run as a page script in WebKit's default client world, where
the page can neither see it nor forge its answers.

- **When it is offered.** After each load, and again 1.5 s later for pages
  that build their article late, `isProbablyReaderable` decides whether the
  page has an article (`BrowserTab.checkReaderable`). The page menu's second
  row is Show Reader then, Hide Reader while Reader shows, and Show Reader
  dimmed in its place otherwise (`ReaderOffer.row`). Opening the menu asks
  again.
- **Drawn over the page, in the same web view.** `ReaderScript.show` runs
  `Readability` on a copy of the document, cleans the article (no scripts,
  frames, forms, styles or event handlers), and puts it in a closed shadow
  root on a `<div data-wb-reader>` at the end of `<html>`. A style sheet
  hides the page's `<body>` and anything else under the root, so the page
  keeps its scripts, its state and its scroll position underneath. The page
  cannot restyle the article, and smart focus reaches its links through the
  shadow root (`PageFunctions.linkTargets`). A page that removes the
  element, or moves it into its body, while Reader shows gets it back (a
  `MutationObserver`). The page's media rests while Reader shows
  (`MediaSuspension.reader`).
- **Out of the page's reach, in its DOM.** Only the client world holds the
  root (`window.__wbReader.root`), so the page cannot read Reader's style
  sheet (the accent, the text size, Larger Text), change the article, or
  change what Read Aloud reads
  ([`bugs/2026-11-16-reader-open-shadow-root.md`](bugs/2026-11-16-reader-open-shadow-root.md)).
  The element is a `div`, not a custom element: the page's own
  `customElements.define('wb-reader', …)` ran on the element the client
  world made, and its `ElementInternals` handed out the root. The `:host`
  rule is `!important`, which inside a shadow root beats the page's inline
  `!important` too, and the sheet holds no custom property: the scripts
  write the point length into it (`ReaderStyle.point`). The pointer world
  reaches the closed root on tvOS 27; without it the click and smart focus
  reach it through `__wbReader` in the client world, and the hover test and
  Snap to Links stop at the element. The page can still draw over the view
  and learn the theme ([`privacy.md`](privacy.md#what-a-page-can-see-of-reader)).
- **Back and Hide Reader** take the element away and scroll the page back to
  where it was (`ReaderScript.hide`). No load, no history entry: Back on a
  tab's first page closes Reader first. Reload under Reader reloads the page
  from the page's place. A new document ends Reader.
- **Why not a document of its own.** Until this change Reader loaded a
  reader document into the web view (`loadHTMLString`), and Hide Reader
  loaded the page again from the network, at its top. A second web view per
  tab, as Safari keeps, would have meant moving smart focus, scrolling and
  the pointer between two views.
- **Its look.** Settings keeps Reader's look (`settings.readerTheme`:
  Automatic, Light, Sepia, Gray, Dark), typeface (`settings.readerFont`:
  System or Serif) and text size (`settings.readerTextSize`, 70% to 200%)
  for the profile; private tabs
  keep theirs in memory (`PrivateSession.readerAppearance`). Automatic is
  Dark where Dark Pages would darken the page or the app is drawn Dark, else
  Light (`ReaderTheme.resolved`), and follows a change of either at once.
  The colours are the article page's own (`ReaderTheme.palette`), held by
  `ReaderTests` to 7:1 for the text and 4.5:1 for bylines, captions, links
  and the paragraph Read Aloud marks, under every accent. Sizes are the
  app's text styles in points (`ReaderStyle.css`): Headline for the text,
  Title 2 for the title, never under Caption 2, times the text size and
  Larger Text. A point is measured on the page (`--wb-pt`, the page's width
  in CSS pixels over the screen's in points, through the root's CSS zoom),
  since a page is drawn larger than its pixels by the site's zoom and by its
  own viewport: Wikipedia lays out at 1,120 pixels over 1,920 points, and
  its article came out 1.7 times too large while Reader divided by the zoom
  alone (`ReaderTests`). Serif is a font stack (`ReaderFont.cssFamily`):
  `ui-serif`, the system's serif face, then New York and Georgia, ending in
  the generic `serif`, so any WebKit draws serifs. Code stays monospaced.
- **The page menu in Reader.** Zoom steps Reader's text size (the level
  reads "Reader"), Read Aloud joins under Reader, Theme takes Dark's place
  with Automatic (naming what it gives), Light, Sepia, Gray and Dark, then
  the typefaces, System and Serif, each drawn in its own letters, as Safari
  puts its fonts beside its themes. Hide Distracting Items, Clear Overlays
  and Find are dimmed: they act on the page under the article
  (`PageMenu.rows(inReader:)`). Identifiers: `page.readAloud`,
  `page.readerTheme`, `page.readerTheme.<theme>`, `page.readerFont.<font>`.
- **Use Reader Automatically** (Website Settings > Reading; Default Off, as
  in Safari): the site's articles open in Reader once they load, and the
  article on screen opens when the choice is turned on. After Hide Reader
  the page stays out of Reader until another page loads
  (`ReaderOffer.opensAutomatically`). The choice is `rd` in the site's
  record; the phone's Websites list names it.
- **Latest from This Site** (C49, 2026-12-18): a page that advertises an
  RSS or Atom feed (`<link rel="alternate">`) on its own site gets this row
  with what the page offers, above Zoom, with the feed's title under it.
  It shows the feed's items in Reader, in Reader's view, look and links:
  each item's title as a link, its date and about three lines of its
  summary. Nothing is subscribed to or kept. The page is read when the menu
  opens (`FeedDiscovery.script`, in the client world); the first RSS, Atom
  or RSS 1.0 link wins, as blog engines list the site's feed before the
  comments'. A feed on another site is never offered, and plain http only
  with HTTPS-Only off (`FeedDiscovery.pick`). The app fetches it, not the
  page: an ephemeral session with no cookies or cache, 2 MB at most, every
  redirect on the same site (`CappedFetch`, `FeedDiscovery.mayFetch`).
  `XMLParser` reads it (`FeedParser`): no external entities, and a document
  that declares entities at all is refused. At most 50 items; links other
  than http and https are dropped; every text is escaped into the article
  (`FeedPage`). Back or Hide Reader leaves the list as it leaves an
  article. Over an article in Reader, the feed takes its place. The
  choice of this scope over subscriptions is in
  [`c49-reader-knobs.md`](roadmap/candidates/c49-reader-knobs.md).
  Identifier: `page.offer.showFeed`.

### Read Aloud

Read Aloud reads the Reader article with the system's voices
(`ReadAloudPlayer`, `AVSpeechSynthesizer`), one utterance per heading,
paragraph, list item, quotation or caption (`ReaderScript.paragraphs`).
The block being read gets the accent's wash and scrolls into view when it
is not on screen in full (`ReaderScript.mark`).

- **The language** is the page's `lang` unless the system's language
  detector is at least 90% sure of another one in the text; with no `lang`,
  the detector's; else the app's (`ReadAloudVoice.language`). Pages built
  from a template often keep `lang="en"` over another language.
- **The voice** is the one chosen for the language in Settings > Reading >
  Voices, while the Apple TV still has it. Otherwise it is Best Available:
  premium, then enhanced, then default quality; among equals the page's
  region, then the viewer's region, then the system's own default for the
  language (Samantha for English) (`ReadAloudVoice.choose`). Quality comes
  before region (owner, 2026-11-15: "the voice is pretty bad"), so an
  enhanced British voice reads an American page. Novelty voices (Bubbles,
  Zarvox) are never picked or listed. The log names the voice, its quality,
  whether it was chosen or Best Available, and the speed. With no voice for
  the language it does not read and says "This Apple TV has no voice for
  Turkish": an English voice reads Turkish as noise.
- **The system's list** takes an Apple TV about 120 ms, so it is asked once and
  kept (`ReadAloudVoices.installed`). It is asked again after the system says
  that the voices changed, after a change of region, and when the app comes
  back to the front.
- **Settings > Reading > Read Aloud** (`ReadAloudVoicesView`,
  `SettingsView.readAloudSection`): Voices, a choice row per language the
  Apple TV has voices for, its own language first, each Best Available or
  one of its voices, named with the region where the language has several
  ("Daniel, United Kingdom") and the quality where it is better than
  default ("Ava (Premium)"); Play/Pause on a row plays that language's
  sample. The Form takes the press, not the row: `onPlayPauseCommand` on a
  row inside a `Form` never fired in the simulator, so the Form's handler
  plays the sample for the row that has focus (`@FocusState`). Speed: 0.8×, 0.9×, Normal, 1.1×, 1.25×, 1.5× (`ReadAloudSpeed`).
  Play Sample reads a sentence in the Apple TV's language with its voice
  and speed. The choices are the profile's (`settings.readAloudVoices`, by
  language; `settings.readAloudSpeed`, in percent). A backup carries the
  speed, not the voices, which name this Apple TV's downloads. The phone's
  Settings has Read Aloud Speed under Reading and a Read Aloud Voices
  section of `readAloudVoice.<language>` items (`SettingsDescription`).
- **Speed is not the rate.** `AVSpeechUtterance.rate` runs from 0 to 1 with
  0.5 natural; it slows little below and speeds up steeply above. Rendered
  with `write` in the simulator, one sentence took 6.81 s at 0.5, 8.16 s at
  0.30, 7.48 s at 0.40, 6.31 s at 0.52, 5.51 s at 0.54 and 4.53 s at 0.59,
  so the steps use those rates for 0.8×, 0.9×, 1.1×, 1.25× and 1.5×.
- **VoiceOver.** While VoiceOver is on, its voice and rate win over Best
  Available and Normal (`prefersAssistiveTechnologySettings`), but not over
  a voice or speed chosen in Settings.
- **It stops** when Reader closes, the tab shows another page, another tab
  is shown or the tab closes. The synthesizer keeps its own audio session
  (`usesApplicationAudioSession = false`), so the page media's session,
  which the app lets go when the page stops playing, never cuts it off.
- **Play/Pause** pauses and resumes it while it is on (reading or paused),
  and two presses within half a second raise the toolbar with the reading
  as it was (`ReadAloudPress`, `BrowserViewController.handleReadAloudPlayPause`).
  Reason: on the TV Play/Pause pauses whatever is playing, in every audio
  app and over a video in the page, where tvOS takes the press and the app
  already raises the toolbar on two presses (`MediaDoublePress`). Read
  Aloud is something playing, so it gets the same press; the toolbar stays
  two presses away, as it is over page media, and Up at the page's top
  still raises it. With Read Aloud off, Play/Pause is the toolbar's cycle.
  The page menu's row (Read Aloud, Pause Reading, Resume Reading) does the
  same as one press.

In the simulator (tvOS 27.2, 2026-11-15), `/reader` from the test server:
Readability offered Reader on the article and not on `/find`; Reader drew
the title, byline, text, picture and caption without the page's bars,
navigation, advertisements and related links; Back put the page back at
`scrolled 2460` with no reload; Automatic was Dark with Dark Pages on and
the TV in Light; Sepia changed the page at once; the system's English
voice read it, marking each block in turn; Play/Pause paused and resumed,
and two presses raised the toolbar with the reading as it was. `/reader?lang=tr`
was read with the Turkish voice (`Read Aloud: 17 blocks in tr, voice
tr-TR`). On en.wikipedia.org (Lighthouse) and a BBC News article Reader
showed the title, byline, text and pictures without the sites' menus,
banners and related links.

On 2026-11-21, with the root closed, `/reader-attack` (test page 12e) got
neither the root nor its style sheet, wrote nothing into the article, and
Read Aloud read only the article; smart focus put the ring on the
article's link inside the root and Select followed it (`ReaderTests`).

**The voices tvOS offers apps** (2026-11-15). In the tvOS 27.2 simulator
`speechVoices()` lists 68 voices in 39 languages, every one default quality
(`com.apple.voice.super-compact.*`): 25 English (Samantha, Fred, Junior,
Kathy and Ralph in American English, Daniel, Karen, Moira, Rishi and Tessa
in other regions, and 15 novelty voices), one Turkish (Yelda). Before this
change Read Aloud took the first listed voice among equals, which happened
to be Samantha super-compact. The simulator's Settings has no VoiceOver and
no Spoken Content, so no voice can be downloaded there. On an Apple TV,
Apple's tvOS guide gives Settings > Accessibility > VoiceOver > Voice
(Turkish: Ayarlar > Erişilebilirlik > VoiceOver > Ses), where choosing a
voice downloads it. Whether tvOS then offers that voice to apps, as iOS
does, is not verified on a real Apple TV: Voices lists every voice apps
get, so the list itself shows it. tvOS has no Spoken Content page. The
API has premium (tvOS 16) and Personal Voice (tvOS 17) on tvOS, but
Personal Voice is recorded on iOS and macOS only, and no Siri or neural
voice is open to apps through `AVSpeechSynthesizer` on iOS or tvOS
(developer forum reports; the `siri_*` identifiers some iOS versions
leaked are gone since iOS 18.6 or 26).

## Scroll position

A tab keeps where its page was scrolled when its engine is dropped (a
background tab past the four live engines, or one whose web content
process ended) and when it reloads (Reload, the crash recovery's reload).
Once the same page, fragment aside, has loaded again and taken its zoom,
it is scrolled back, clamped to the page's height (`ScrollRestore`, after
Nebula's `BrowserTabCoordinator`). A page that came back shorter stops at
its end and gets one more try a second later, unless the user scrolled
meanwhile. A page that is already scrolled away from the top when it
loads (WebKit restored it, or a fragment moved it) is left alone. The
position is kept in memory only, not in the saved session.

In the simulator (2026-11-07): `/heavy` scrolled to row 79, four more tabs
opened (so its engine was dropped and the page loaded again on return),
and closing them brought it back at row 79.

## Doing less when the system asks

tvOS 27's `UIApplication.systemPrefersReducedResourceUsage` asks apps to
defer work nobody waits for. `SystemResources` reads it at launch and on
its change notification (false on tvOS 26); `ReducedResourceUse` in
BrowserCore holds the rules, each applied where its work starts:

- No tab snapshots (`BrowserTab.captureSnapshot`): the sidebar, the menu's
  TABS row, Tab History and the Top Shelf keep the last ones.
- An idle extension background page stops after half a minute instead of
  five (`ExtensionBackground.idleLimit`); one waiting for its own answer
  stays.
- Let Clicks Through sweeps every 6 s instead of 1.5 s, for pages that load
  while it holds; an open page keeps its pace until it loads again.
- A block-list refresh fetches but leaves converting and compiling for
  later ([Refreshing](#refreshing)). A list the app already has compiles at
  once; one just turned on or added by address that must first be converted
  waits too.

The header does not say what turns it on for an Apple TV, and the tvOS 27.2
simulator reported it off. `-WBReducedResourceUsage YES` holds it on for a
launch; the log says `System prefers reduced resource usage: on
(held on for testing)`. In the simulator (2026-11-15) with the flag,
two pages opened left no file in the profile's `TabSnapshots` (three
without it), and a forced refresh (`-WBBlocklistExpiry 1`) fetched
EasyPrivacy's new text and left the privacy group for later; the next
launch without the flag converted and compiled it.

## The app's own requests

Everything the app fetches itself, outside WebKit, reads its body through
`CappedFetch` in BrowserCore, over a session made by
`URLSessionConfiguration.browserEphemeral(resourceTimeout:)` (the userscript
and extension session, `UserscriptInstaller.session`, sets the same limits by
hand). Until 2026-11-15 each one called `URLSession.data(for:)`, which reads
the whole body before the caller can look at its size, and set only the
request's timeout, which is the longest silence: a site's icon was held in
memory whatever its size before the 512 KB check refused it, on every
normal page load, and a server sending a byte a second held a request for ever
([`bugs/2026-11-15-app-fetches-read-whole-bodies.md`](bugs/2026-11-15-app-fetches-read-whole-bodies.md)).

`CappedFetch.data(for:session:maxBytes:)` runs a data task with its own
delegate. A declared length over the cap is refused before a byte of the
body comes; a body without one is stopped (the task cancelled) as soon as
it passes the cap; both throw `CappedFetch.Failure.tooLarge`. The body
arrives in the network's chunks, not byte by byte: `bytes(for:)` read one
byte at a time took 39 s for a 2 MB list on the TV. `overflow: .keepPrefix`
answers with the first bytes instead, for the playlist sniff, whose server
may ignore `Range` and send the whole video. A redirect rule (a task
delegate's `willPerformHTTPRedirection`) is passed through. `timeoutIntervalForResource`
bounds the whole request, redirects and body.

A rule on where a fetch may go holds for every redirect, not only for the
address asked for. Until 2026-12-17 the block lists (their `!#include`
files too) and a userscript's `@require` and `@resource` files checked
their https rule on the first address, and URLSession then followed a
redirect to plain http
([`bugs/2026-12-17-https-rule-first-address-only.md`](bugs/2026-12-17-https-rule-first-address-only.md)).
Now a caller with no redirect rule of its own gets one that refuses a hop
from https to plain http, and `CappedFetch.data(onlyTo:)` applies the
caller's rule to the first address and to each hop (`BlocklistRefresh.allows`,
`UserscriptDependency.allows`). Either throws `CappedFetch.Failure.refused`
with the address refused. The native player's requests pass their own rule
(`MediaRedirects`), which treats a hop to plain http as another host.

| Request | Cap | Whole request |
| --- | --- | --- |
| Site icons, a favourite's large icon (`FaviconStore`) | 512 KB | 15 s |
| A favourite's web app manifest | 64 KB | 15 s |
| Now Playing image (`PageMediaCenter`) | 4 MB | 20 s |
| Subtitles for the native player (`NativeVideoPlayer`) | 2 MB, as for a file sent from the phone | 20 s |
| The playlist sniff (`BrowserViewController.sniffPlaylist`, Check Video Streams off) | the first 1 KB, the rest never read | 8 s |
| The native player's loader (`PlaybackLoader`): a playlist; a key, initialization section or session data; the video's first bytes | 8 MB; 16 MB; 1 KB, the rest never read | 20 s |
| The native player's loader: a progressive file's byte ranges | none: the film, streamed to AVFoundation as it comes | 30 s of silence |
| The redirect probe (`MediaRedirects`) | no body: cancelled at the headers | 10 s |
| Search suggestions | 256 KB | 10 s |
| Update check | 1 MB | 30 s |
| Block lists and catalogs (`BlocklistLibrary`) | 10 MB a list, 1 MB a catalog (`BlocklistRefresh`) | 5 min |
| A userscript and its files, an extension (`UserscriptInstaller`, `ExtensionInstaller`) | 5 MB; 32 MB for an extension | 2 min |
| `GM_xmlhttpRequest`, an extension's background `fetch` | 5 MB (`UserscriptResponse.maxBytes`) | 2 min |

`CappedFetchTests` hold it to that against a stub server that counts how
much of its body it sent: a body without a length stops a few chunks past
the cap, a declared one before its body, a trickling server at the resource
timeout. A block list that passes its cap now fails with "over the N KB
cap" without the size, since the rest is never read.

## Our own requests over http

App Transport Security covers every request the app makes itself through
URLSession and AVFoundation: site icons, block lists, userscripts and
extensions, and the native player's streams. The app's Info.plist sets
`NSAllowsArbitraryLoads` alone, which allows http for these and for web
content. Apple ignores that key when `NSAllowsArbitraryLoadsInWebContent`,
`NSAllowsArbitraryLoadsForMedia` or `NSAllowsLocalNetworking` sits beside
it. Webby set the first of them too, so until 2026-12-08 pages loaded over
http while every request of the app's own to a named http host failed with
-1022 (docs/bugs/2026-12-07-ats-blocks-own-http-requests.md). IP addresses,
`localhost` and `.local` names are exempt from ATS, which is why the test
server never showed it. `AppTransportSecurityTests` fails when one of those
keys comes back into either target's Info.plist.

## Our own downloads and TLS 1.2

An app built with the tvOS 26 SDK gets TLS 1.2 as URLSession's lowest
version, whatever `NSAllowsArbitraryLoads` says. Pages are not affected
(WebKit loads them), but the app's own downloads are: block lists and their
includes, userscripts with their `@require` and `@resource` files, and
extensions. Against a local OpenSSL server limited to TLS 1.0, and one
limited to TLS 1.1 (2026-11-15), URLSession failed with
`NSURLErrorSecureConnectionFailed` (-1200) and SecureTransport's -9836
(`errSSLPeerProtocolVersion`), and its only text was "A TLS error caused
the secure connection to fail." Before this change the install sheets showed
that sentence, and a list added by address showed "The list could not be
fetched."

`TLSFloor.isServerTooOld` in BrowserCore recognises that error and nothing
else (an untrusted certificate keeps URLSession's text). The install
sheets for a userscript or an extension now say "127.0.0.1 offers only TLS
1.0 or 1.1, an old security protocol. The app needs TLS 1.2 or later." (seen
in the simulator for both). A list added by address keeps the reason with
its fetch state (`ListFetchState.oldTLS`), so Settings and the phone's My
Filters say "Its server offers only TLS 1.0 or 1.1, and the app needs TLS
1.2 or later."; the diagnostics log and an include's failure give the same
reason in English. The phone gets no reason for an add-on install it asked
for (it hears only that the sheet closed), as for any other install failure.

## PDFs

Candidate C47, built on 2026-11-15
([`roadmap/done/2026-11-15-pdf-reader.md`](roadmap/done/2026-11-15-pdf-reader.md)),
and drawn by PDF.js since the same day
([`roadmap/done/2026-11-15-pdfjs-reader.md`](roadmap/done/2026-11-15-pdfjs-reader.md)).

**What WebKit shows.** On tvOS 27.2 a main-frame PDF loads and commits, and
the page stays blank white. The toolbar shows the address and the load ends.
A PDF served as `application/octet-stream` does the same. Seen in the
simulator with the test server's `/pdf` page, on main before the reader.
WebKit's own PDF.js viewer, which other WebKit ports use, is not in the
tvOS runtime.

**Which responses the browser takes.** The navigation delegate's
`decidePolicyForNavigationResponse:` hands each response to `PDFResponse`
in BrowserCore (tested there):

- A subframe's response stays WebKit's. A frame on a page keeps its PDF.
- A type that says PDF (`application/pdf`, `application/x-pdf` and four
  other names servers send) opens the reader.
- A type that says only "a file" (`application/octet-stream` and its
  kind), or none, opens the reader when the address or the file name
  (Content-Disposition, through `URLResponse.suggestedFilename`) ends in
  `.pdf`. Without a name, a file WebKit cannot show is downloaded and read:
  `%PDF-` in its first 1,024 bytes opens the reader.
- Everything else stays WebKit's, a page named `.pdf` included.

Every downloaded file is read the same way before the reader opens, so a
`.pdf` address that answers with HTML gets a toast, not a broken reader.
Nothing else is checked in the app's process: whether the file is a usable
PDF is PDF.js's question, asked in the web content process. The reader
opens at once, with no screen before it: from 2026-11-15 until PDF.js came
the same day, a PDF first showed an Open PDF screen, a crash marker
remembered a document that stopped the app, and a structure check refused
broken files, all because CoreGraphics parsed the file in the app's process
([`bugs/2026-11-15-pdf-reaches-coregraphics-unasked.md`](bugs/2026-11-15-pdf-reaches-coregraphics-unasked.md)).
With the parsing in WebKit's sandboxed process, a crash ends only the
reader, so those went.

**The download.** The policy turns the navigation into a `WKDownload`
(`PDFDownload`). WebKit fetches it in the web view's own network session,
so the site's cookies, its sign-in and the private store of a private tab
apply, and nothing is requested twice. The navigation then fails quietly
(WebKit's 102), and the page the link was on stays. The toolbar's bar shows
the download's progress. The file goes to `tmp/PDFs/` under a new name.
The download needs no click: it is WebKit's own fetch, and nothing in the
app parses the file.

**The caps: 30 MB and 1,000 pages** (`PDFResponse.maximumBytes`,
`maximumPages`; 100 MB and no page cap until 2026-11-15). What a person
reads on a TV (a menu, a ticket, a paper, a manual) is a few MB; a scanned
book can pass 30 MB, and it would take a long time on the TV's network.
The TV has no place to keep a file, and tvOS may purge an app's temporary
files under storage pressure. A declared length over the cap is refused
before a byte comes. Without one, the download stops once it passes the
cap. Both say "This PDF is larger than 30 MB, too large to open on the
TV." The remote turns one page per press, so a document over 1,000 pages
is not read on a TV, and a page count far past that (PDF.js reads it from
the file's own page tree as it opens the file, before a page is drawn) is
more often a broken or crafted file than a document: "This PDF has more
than 1,000 pages, too many to open on the TV." The whole file goes to the
reader's web content process, so the byte cap also bounds what PDF.js holds
in memory there on the TV.

**Why PDF.js, and why in a web view.** The first reader drew pages with
CoreGraphics in the app's own process. In the tvOS 27.2 simulator
`CGPDFDocumentCreateWithProvider` stopped the app with a pointer
authentication failure for every file it could not make a document of,
and the scan before the repository goes public found a crafted file that
got past the `/Root` check put in front of it (finding S4,
[`bugs/2026-11-15-pdf-parsed-in-app-process.md`](bugs/2026-11-15-pdf-parsed-in-app-process.md)).
The app's process holds every profile's cookies and the phone remote's
keys. PDF.js (Mozilla's PDF viewer in Firefox, Apache-2.0) parses the
file inside WebKit's web content process, which is sandboxed and holds none
of that; a bug in it is script in a page that can reach nothing, or that
process ending. The comparison with EmbedPDF (PDFium) and mupdf.js, measured
in this app's web view, is
[`research/2026-11-15-pdf-engines.md`](research/2026-11-15-pdf-engines.md).
PDFKit is not an option: its `PDFView` stops the app as it is made (it
sends `-[UIEditMenuInteraction initWithDelegate:]`, which tvOS's UIKit
lacks), and it would parse in the app's process too.

**How PDF.js gets into the app.** It is built in, never fetched at run
time. `Vendor/pdfjs/package.json` names `pdfjs-dist` at an exact version and
`Vendor/pdfjs/bun.lock` pins it with npm's integrity hash
([`Vendor/pdfjs/README.md`](../Vendor/pdfjs/README.md)). `mise run pdfjs`
installs it (`bun install --frozen-lockfile`, optional packages off, so
`@napi-rs/canvas`'s native builds never come in) and
`scripts/pdfjs/bundle.mts` copies what the viewer loads into
`Browser/Resources/PDFjs.bundle`, which git ignores and Xcode copies into
the app as one folder: the display layer and its worker
(`build/pdf.min.mjs`, `build/pdf.worker.min.mjs`), `cmaps/` and
`standard_fonts/` for fonts a file does not embed, the WebAssembly
decoders for JPEG 2000, JBIG2 and colour profiles (`wasm/`), the CMYK
profile (`iccs/`) and the licences, 4.6 MB in all. Not the scripting
sandbox (`pdf.sandbox.mjs`, QuickJS), not the JavaScript fallbacks for a
WebKit without WebAssembly, not Mozilla's viewer UI. `scripts/xcodebuild.sh`
runs `mise run pdfjs` before every build it makes (the merge gate's Release
build, `build:sim`, `ui:only`, `install.sh`), and the app target's "Check
PDF.js" build phase stops a build whose folder is missing or holds another
version than `package.json` names. A new release comes as a Dependabot pull
request seven days after it is published (`.github/dependabot.yml`,
`cooldown`), and merges through `mise run gate` like any branch.

**The reader** (`PDFReaderViewController`) covers the page as the error
screen does (`BrowserViewController.setCover`), so the pointer and the
page's presses rest. Its web view (`PDFViewerEngine.swift`) is its own, not
the tab's:

- **Its own scheme.** `wbpdf://viewer/` serves the reader's page
  (`Browser/Resources/PDFViewer`: `pdf-viewer.html`, `pdf-viewer.js`,
  `pdf-viewer.css`, `pdf-layout.js`), PDF.js from `PDFjs.bundle`, and the
  document's bytes as `document.pdf` (`PDFViewerSchemeHandler`). The bytes
  come from the downloaded file; the page never fetches the site.
  `PDFViewer.resource(for:)` in BrowserCore decides what an address may
  have and refuses any path with `..`, an empty part, a backslash or a
  control character, escaped or not.
- **No network.** Every answer carries a Content-Security-Policy
  (`PDFViewer.contentSecurityPolicy`): `default-src 'none'`, scripts,
  workers and fetches from `'self'` only, WebAssembly allowed
  (`'wasm-unsafe-eval'`), no `eval`, no inline script, no frames, no forms.
  It goes with the worker's own answer too, since a worker takes its policy
  from its script's response. A content rule list of its own
  (`PDFViewer.ruleList`, compiled once per run into `Caches/PDFViewerRules`)
  blocks every `http`, `https`, `ws`, `wss` and `ftp` address under that.
  The navigation delegate lets the page go nowhere else.
- **No scripting.** `getDocument` runs no PDF JavaScript, and the app
  bundles neither the scripting sandbox nor QuickJS, so a document's
  scripts never run (CVE-2026-16633 needed scripting on). XFA forms are off.
  `isEvalSupported: false` is passed although 6.5 no longer has the option:
  since 4.2.67 PDF.js has no `eval` left to turn off.
- **Nothing kept.** Each reader gets a store of its own in memory
  (`nonPersistentDataStore`); nothing the page does is written to disk, in
  a private tab or a normal one. Without such a store WebKit would use its
  default one, so a WebKit without it opens no reader
  (`WebKitRuntime.canOpenPDFs`).

The page draws one page at a time, fitted to the screen, white on the
reader's backdrop, turned by its `/Rotate` (PDF.js's viewport does that).
A page's picture keeps the screen's detail up to 4,096 pixels on its
longest side (`pdf-layout.js`, tested by `scripts/pdfjs/layout.test.mts`).
The next page is drawn on a new canvas and swapped in when it is done, so a
turn shows no blank. The title (the document's own, else the file's name,
else the address's last part) and "Page N of M" show in a native capsule at
the bottom on opening and after each turn, then fade after 6 s.

**What the app and the page say to each other.** The app calls
`viewer.show(page, zoomed)`, `viewer.scrollBy(dx, dy)`,
`viewer.find(id, query)` and `viewer.findStep(id, delta)`. The page posts
`opened` (pages and title), `failed` (locked or not, and PDF.js's error),
`shown`, `moved` and `reply` to the `pdf` handler, which takes messages only
from the reader's own page's main frame (`PDFViewer.Message` reads them,
field by field). A page silent for 30 s after it loads is taken as stuck
(`PDFViewer.openTimeout`).

**The remote** ([`remote-controls.md`](remote-controls.md)) stays native:
the reader's own view keeps focus, and the web view takes no input. Right
and Down the next page, Left and Up the previous one (`PDFPageTurn`). Up at
the first page raises the toolbar and Left there opens the sidebar, as at a
page's top and leading edge. Select zooms the page to twice its fitted
size, top first, and back; while zoomed, a swipe scrolls the page, which
follows the finger. Back closes the reader onto the page the link was on,
with the highlight back on the link. Play/Pause raises the toolbar, which
shows the document's address; Back from the toolbar returns to the reader.
The toolbar's Back closes the reader and Reload fetches the document again.

**Find on Page.** Over the reader the page menu has one row, Find on Page.
The find bar searches the text of every page (PDF.js's `getTextContent`,
lines joined with a space, case folded with İ and I as i), counts the
matches, goes to the first one at or after the page shown, and marks the
matches on the page in yellow, the current one stronger; Next and Previous
go round the document, turning to the match's page. A scanned page without
a text layer has nothing to find.

**The place.** Each document opens at the page the reader last showed
(`PDFPlaces`, keyed by the address without its fragment, 100 documents at
most). Normal tabs keep it in memory for the app's run, emptied when
another profile opens; private tabs keep it in `PrivateSession`, which ends
with the last private tab. Nothing is written to disk.

**Files and private tabs.** The tab's document, the reader on screen and
its scheme handler share the file (`DocumentFile`), which removes itself
when all let go: when the reader closes, the tab goes elsewhere or closes.
A private tab's file is read into memory and removed as soon as the
download is checked, so it is on disk only while it downloads (at most
30 MB in memory while its reader is up); the scheme handler serves those
bytes.
Every launch empties `tmp/PDFs/` first, so a crash leaves nothing for long.
The diagnostics log names the address through `DiagnosticsLog.page`, so a
private tab's never appears.

**What it says when it cannot.** "This file is not a PDF, and the TV cannot
show it.", "The PDF could not be downloaded.", "This PDF is locked with a
password, which the TV cannot open." (PDF.js opens a file encrypted only
against changes with the empty password), "This PDF has more than 1,000
pages, too many to open on the TV." (PDF.js counts the pages as it opens
the file, before one is drawn) and "Can't Open This PDF" (PDF.js found no
document, the reader's web content process ended, or the page was silent
for 30 s). The diagnostics log has PDF.js's error. The tab then shows the
page the link was on, or the start page for an address typed into an empty
tab. The files that stopped the app in CoreGraphics (a `%PDF-` header and a
line of text, a header and zeros, a trailer with no root, and the scan's
two crafted files, `/Root` only in a comment and a `/Size 1` trailer with
`%/Catalog`) each end in `InvalidPDFException: Invalid PDF structure.` and
that message, with the app up (`PDFReaderTests`). A file cut before its
cross-reference table opens: PDF.js rebuilds it.

**The phone remote.** Its Back closes the reader and its Menu raises the
toolbar, as the Siri Remote's do; Home leaves for the home page. Its
touchpad, clicks and Page tab rest over the reader, as over the error
screen, and it has no page buttons yet.

**Checked** in the tvOS 27.2 simulator: `PDFReaderTests` (the reader, the
page turns, Back and the place, Up to the toolbar, the cookie, the toasts
for HTML, 31 MB and 1,001 pages, the five malformed files, Find on Page, a
private tab's place) and by hand the malformed files' log lines. Not
checked: the Apple TV (device checklist 71), tvOS 26 (no runtime on this
Mac), a locked PDF, a large scanned document's drawing time and the web
content process's memory on the TV, VoiceOver.

## JSON and text

Built on 2026-12-18
([`roadmap/done/2026-12-18-json-text-viewer.md`](roadmap/done/2026-12-18-json-text-viewer.md)).

**What WebKit shows.** A main-frame `application/json` or `text/plain`
answer becomes a text document: one `<pre>` in a body, in a small
monospace font. On the TV a large JSON answer is a wall of small text with
no structure.

**Which answers get the viewer.** `TextViewer.kind` in BrowserCore (tested
there) reads the main frame's answer in
`decidePolicyForNavigationResponse:` (`BrowserTab`,
`willShowMainFrameAnswer`):

- `application/json`, `text/json`, `application/x-json`, `text/x-json`
  and any `+json` type: JSON.
- `text/plain` under a `.json` address: JSON if it parses, else text.
- Other `text/plain`: text.
- Anything else, a subframe, and an HTML page whatever its text: nothing.
  Only the declared type counts, never the bytes.

Settings > Reading > Format JSON and Text (`settings.textViewer`, on by
default, also in the phone's Settings) turns it off: every answer then
stays as WebKit draws it. It is read as each page loads.

**What it does.** When the page has loaded, `BrowserTab.showTextViewer`
gives the document `text-viewer.css` as a user style sheet for that
document only (a page's `Content-Security-Policy` cannot refuse one), then
runs `text-viewer.js` (`Browser/Resources/TextViewer`) in WebKit's default
client world, which shares the DOM and none of the page's JavaScript. The
script checks `document.contentType` and the text document's shape again,
so a page that is not WebKit's text document is left alone. A WebKit
without the client world shows the raw text, since the script would
otherwise run in the page's world.

- **JSON:** Tree, Pretty, Raw and Collapse All buttons over a tree. An
  answer of at most 100 rows opens fully, seven levels deep; in a larger
  one the top level is open, every object and array below it is a folded `<details>` row
  showing `{count}` or `[count]`, and every value is a row with
  `tabindex=0`, so smart focus walks the rows and Select opens one. Once
  the tree is drawn the tab asks for a fresh first highlight
  (`tabDidRedrawPage`), which lands on Tree: the one placed at load time
  had only WebKit's `<pre>` to choose from. A
  row's children are drawn the first time it opens, 100 at a time, with a
  Show More button after each hundred. Collapse All closes every open row.
  It shows only in Tree, for an answer with something to fold, and is
  dimmed while every row on screen is folded
  ([bug](bugs/2026-12-24-collapse-all-offered-with-nothing-open.md)). Pretty writes the value with two
  spaces a level; Raw is WebKit's own `<pre>`, as the server sent it. An
  integer past 2^53 keeps its digits where the engine's `JSON.parse`
  gives a reviver the source text.
- **Past 10 million characters** (`TextViewer.maximumTreeCharacters`),
  or when an answer that says JSON does not parse, the text wraps in
  monospace under a one-line note. WebKit has drawn the text by then; the
  cap bounds what one `JSON.parse` holds in the web content process, which
  is where all of this runs: the app's process never reads the answer.
- **Plain text** wraps at 15 pixels in monospace when it reads as code or
  a log (a source or log file name, or a third of its first 200 lines
  indented or starting with a time, or one character in 25 a bracket or
  operator), else at 18 pixels in the system font in a column of 46 em.
  Sizes are CSS pixels, so the page zoom scales them.

**What stays the same.** The answer is WebKit's page: Back, Forward,
Reload, the address bar, history, Send to Phone and Find on Page work as
on any page. The log line `Text viewer on
<page>: <mode>` says what the script did (`tree`, `text`, `too-large`,
`not-json`, `left`).

**Find on Page in Tree** searches the parsed answer, not the drawn rows.
The viewer leaves a function in the client world
(`window.__wbTextViewerFind`); `PageScripts.find` and `findCount` ask it
first, and it answers only while Tree shows. A match is a path of places
from the top level. A step (`PageScripts.findStep`) opens the rows on that
path and draws the hundred rows around each place on it; the rows between
them and the ones above stay one Show More button, which says which places
are missing. The step then hands Find the match's range, so the scroll and
the ring work as on any page. WebKit's overlay marks only what was drawn
when it was asked, so a step that drew or opened anything
(`PageFind.Match.openedRows`) asks again.

- It finds what a row says: a key with its colon, a value as JSON writes
  it, a folded row's count, and an array's places.
- The TV's web content has no JIT
  ([`research/2026-11-17-tv-jit.md`](research/2026-11-17-tv-jit.md)), so
  a look at every row of a 10 MB answer takes many seconds. Find asks the
  JSON text of each run of 1,000 siblings first (`JSON.stringify` and
  `indexOf`, both native) and looks only at the runs that can hold the
  words. The slowest search measured on the Mac takes about a second
  ([done entry](roadmap/done/2026-12-22-json-viewer-leftovers.md)).
- It looks 200 levels deep. WebKit lays out nested boxes recursively, so
  opening the way under thousands of brackets could end the page's
  process. Raw holds all of it.

- The page gets taller in its own process, so a step that opened rows waits,
  at most 2 s, until the scroll view holds the match, and then scrolls. The
  viewer turns WebKit's scroll anchoring off (`overflow-anchor: none`): rows
  opened above the screen moved the page once more after that scroll.

**Checked** in the tvOS 27.2 simulator by `TextViewerTests` (test page 56)
on 2026-12-23, Find in Tree, Collapse All and the switch included. Not
checked: the Apple TV (device checklist 119 and 123).

## The scroll edge effect under the toolbar

tvOS 26's `UIScrollView.topEdgeEffect` with the soft style, and a
`UIScrollEdgeElementContainerInteraction` on the toolbar's host view and
on the reading pill so UIKit knows what floats over the shown web view's
scroll view (`BrowserViewController.applyScrollEdgeEffect`). Off unless
the launch flag `-WBScrollEdgeEffect YES` asks for it.

In the simulator (tvOS 27.2, 2026-11-15, `-WBScrollEdgeEffect YES`,
pages scrolled 600 points so text sits under the bar): the effect draws
over WebKit's tiles. On a white and on a dark page of text the lines under
the toolbar and under the reading pill blur and fade into the page's own
background, as in the system's apps. On a page with its own fixed header
(a red bar 120 points tall) it looks wrong: the top of the header washes
out to pink, and the header's own words show through the toolbar's glass,
which without the effect hides them. UIKit treats the fixed header as
content scrolled under the edge. With the toolbar and the pill hidden the
effect is gone, so it never blurs a page nobody covers.

For the tint (DESIGN.md, `chrome-tint`): the effect fades what is under
the bar into the page's background colour; it does not change that colour.
A white label over a white page is the case the tint is measured for, and
it stays as it was, so the effect does not let the tint go lighter. It does
take the page's text out from behind the labels. Whether it ships, and
what to do about fixed headers, is the owner's pick in stage 7; the
comparison shots are outside the repository.

## Gamepad API

Read in WebKit's source (main, 2026-12-18) for candidate C46: whether a
paired game controller reaches `navigator.getGamepads()` in this app's web
views. It does not, so the browser bridges it.

- **Built and on.** `ENABLE_GAMEPAD` is 1 on every Cocoa platform but
  watchOS (`Source/WTF/wtf/PlatformEnableCocoa.h`, lines 416 to 417), and
  the `GamepadsEnabled` preference is on by default for WebKit, off in
  Lockdown Mode (`Source/WTF/Scripts/Preferences/UnifiedWebPreferences.yaml`,
  line 2954). A web view needs no setting: `getGamepads` is there, and
  Strict Security takes it away (above).
- **Only for the first responder.** On iOS and tvOS the UI process passes
  a controller's input to a page only when the key window's first
  responder is that web view's `WKContentView`
  (`UIGamepadProvider::platformWebPageProxyForGamepadInput`,
  `Source/WebKit/UIProcess/Gamepad/ios/UIGamepadProviderIOS.mm`, lines 38
  to 44); with no such page it does not even start watching controllers
  (`UIGamepadProvider.cpp`, lines 175 to 201). This app never makes the
  content view first responder: focus belongs to the browser's own
  surface, which takes the remote's presses. So pages get an empty list,
  as luna-atv's README reports for its WKWebView and the web platform
  probe found ([`2026-11-15-web-platform-support.md`](research/2026-11-15-web-platform-support.md):
  present, 0 pads). Another tvOS project reported the Siri Remote in the
  list ([`2026-12-08-tracked-sources.md`](research/2026-12-08-tracked-sources.md)),
  which fits an app whose content view is first responder: WebKit does
  not leave the Siri Remote out.
- **The bridge** (`PageFunctions.gamepadBridge`, in the page world's video
  shim, only once a controller has been used) gives `getGamepads()` what
  WebKit would: one pad in the standard mapping, its `id` the vendor's
  name and ` Extended Gamepad` as `GameControllerGamepad.mm` line 86 makes
  it, shown after its first button press as WebKit shows pads, with
  `gamepadconnected` and `gamepaddisconnected` events. A press let go
  between two reads still reads once as pressed. Where WebKit's own list
  has a standard pad, the bridge adds none. Reads are told to the
  browser's world at most every 0.2 s; that tells the browser a game
  polls, and the browser then sends the state to the frames that read.
  How the pad and the pointer share the controller is in
  [`remote-controls.md`](remote-controls.md#game-controllers).
- **Why the browser reads the controller rather than setting handlers:**
  WebKit sets `valueChangedHandler` on every button and axis of the pad
  when it watches it, and sets them to nil when it stops
  (`GameControllerGamepad.mm`, lines 110 to 213). Handlers of the
  browser's on the same elements would be replaced by WebKit's or wiped.
- **On the TV:** the log says on each connection whether a content view
  is first responder (`WebKit's own Gamepad API path: open` or `closed`),
  so a TV run shows whether WebKit's path could ever carry a pad here
  (device checklist 116).

## WebGPU (a probe)

tvOS's WebKit has WebGPU built in but off: `+[WKPreferences _features]`
lists `WebGPUEnabled`, off by default, and a page sees no `navigator.gpu`
([`research/2026-11-07-webkit-capabilities.md`](research/2026-11-07-webkit-capabilities.md)).
The launch flag `-WBWebGPU YES` turns it on in every web view of that
launch through the private `-[WKPreferences _setEnabled:forFeature:]`
(`WebKitPreferenceFeatures` and `WebKitFeature`, optional bridge parts).
The log says once a launch what it found: `WebGPU probe: WebGPUEnabled off
by default, on now; other GPU features: …` with the other features whose
key names the GPU, or that this WebKit has no such feature. Nothing else
changes, and nothing in Settings shows it. Test page 45 (`/webgpu`) says
whether `navigator.gpu` exists, asks for an adapter and a device, draws an
orange triangle and reads its middle pixel back.

In the simulator (tvOS 27.2, 2026-11-15):

- Without the flag: `navigator.gpu: missing`.
- With it: `navigator.gpu: yes; adapter: none`. `requestAdapter()`
  answers null, so nothing draws. The log line: `WebGPUEnabled off by
  default, on now`; the GPU process already does the page's canvas, DOM,
  WebGL and media (`UseGPUProcessFor…Enabled` on), and `WebGPUHDREnabled`
  and `WebXRWebGPUBindingsEnabled` stay off.
- Safari in an iPhone simulator (iOS 27.2), where WebGPU is on by
  default, answers the same: `navigator.gpu` and no adapter. So the
  simulators give no adapter whatever the platform, and only the Apple TV
  can say whether tvOS gives one. The tvOS 27.2 simulator runtime has
  `WebGPU.framework` and `Metal.framework`.

The screenshots are outside the repository.

What it would give a TV browser: pages that need WebGPU would run at all
(three.js and Babylon.js renderers that ask for it, WebGPU games and
demos), and in-browser machine learning (transformers.js, WebLLM) could
use the GPU instead of the CPU. Few sites need it: those that use it fall
back to WebGL, which the TV already has.

What it would cost, not measured since the simulator has no adapter:

- Memory: what a page allocates on the GPU (buffers, textures) comes out of
  the same memory the web content processes use, and the TV has a few
  GB in all ([Idle tabs](#idle-tabs)). One page that asks for a large
  texture or a model's weights could push the app into memory warnings or
  end its own process at WebKit's limit.
- GPU time: a page drawing every frame competes with the app's own glass
  and focus animations and with video decoding.
- A private API call, and a large new surface for pages to reach the GPU
  through. WebKit ships WebGPU on by default on iOS, iPadOS, macOS and
  visionOS 26, which says the engine is ready, not that tvOS is.

The probe stays off by default. On the TV: launch with `-WBWebGPU YES`,
open `/webgpu`. "triangle drawn" means it works there; the owner decides
then whether it becomes a setting.

## What the simulator proved

On the `WebBrowser-Testbed` simulator (Apple TV 4K 2nd gen, tvOS 27.2, runtime
24K150), Xcode 27.2:

- WebKit loads from `/System/Library/Frameworks/WebKit.framework/WebKit`, and
  a `WKWebView` built through the protocols renders Google, Wikipedia, a
  w3schools video page and the GitHub sign-in page.
- Clicks land on the element under the pointer before and after scrolling.
  Every page tested laid out at 1760 CSS px with a zoom scale of 1, so only the
  unit tests cover a zoom scale other than 1.
- The start script of the time ran before page scripts: a `window.open`
  from an inline `<head>` script opened a new tab. (Since then windows
  need a click, `PopupPolicy`, and since 2026-11-21 they are WebKit's own,
  with no script of the browser's in the page's world.)
- Private pages got an ephemeral WebKit session (ID 9223372036854775810), never
  saw normal cookies or storage, shared a cookie between two private tabs, and
  started empty after a relaunch or after the last private tab closed.
  Clearing website data emptied the persistent store.
- The block list compiled and blocked googletagmanager.com and
  google-analytics.com loads from a local page, in normal and private tabs.
  The counter showed 2 there and 28 on the w3schools page.
- Inline video played. The native player took over from the page's
  full-screen button, Play Video and a held Play/Pause, for a local MP4,
  Apple's HLS sample, the w3schools video and mobile YouTube, and gave the
  position back (page 8.1 s in, native closed near 47 s, page at 47.2 s).
  WebVTT subtitles showed and switched from the transport bar.
- WebKit's default user agent on tvOS is a Mac Safari string without a
  version.

## What still needs the Apple TV

[`device-checklist.md`](device-checklist.md) turns these into ordered checks
with the test page and the expected result for each.

- The same `dlopen` path on hardware (tvOS 27.2 device build 24K122 ran
  `WKWebView` in the earlier `tvos-browser` project, not this code).
- The non-persistent store on the device, and what the persistent store keeps
  under storage pressure (it keeps cookies and site storage across restarts;
  site storage now sits in Caches).
- The native player on the device: touch-surface scrubbing (the simulator
  was driven with arrow presses), subtitles at TV distance, and whether
  Picture in Picture starts.
- Memory with four live web views, and web content process crashes.
- Hover on the device: the WebKit move per pointer report, and that menus
  open and close under real touches ([Hover](#hover)).
- Remote input timing: hover and click latency with real touches, and the
  Select freeze with a real thumb (pyatv cannot slide while it presses).
- The tvOS 26 floor: no tvOS 26 device or simulator exists here.
- Extensions after the compatibility round: compiling a list near 150,000
  rules (uBlock Origin Lite) and several background pages started at launch,
  in the TV's memory; This Site's Extension Commands with the remote
  ([`extension-compat.md`](extension-compat.md)).

Everything here uses private API, and a tvOS update can remove or change any of
it. If WebKit, a required class or a method the app calls on it disappears,
the app shows "Web Engine Unavailable" and logs what was missing (see
[Checking the bridge](#checking-the-bridge)); a missing optional piece turns
off only its feature.

## Siri

The app offers five App Shortcuts (`Browser/App/SiriIntents.swift`), with
phrases in every language of the app (`Browser/Resources/AppShortcuts.xcstrings`).
They need no App ID, entitlement or setup: tvOS registers them when the app
is installed.

| Shortcut | English phrases | Turkish phrases |
|---|---|---|
| Open Favorite | "Open *favourite* in Web Browser", "Go to *favourite* in Web Browser", "Open a favorite in Web Browser" | "Web Browser ile *favori* aç", "Web Browser ile *favori* sitesine git", "Web Browser ile bir favori aç" |
| Search the Web | "Search in Web Browser", "Search the web in Web Browser", "Search Web Browser" | "Web Browser ile ara", "Web Browser ile web'de ara", "Web Browser ile arama yap" |
| Open Website | "Open a website in Web Browser", "Go to a website in Web Browser" | "Web Browser ile bir web sitesi aç", "Web Browser ile bir siteye git" |
| New Private Tab | "Open a private tab in Web Browser", "New private tab in Web Browser" | "Web Browser ile gizli sekme aç", "Web Browser ile yeni gizli sekme" |
| Go to Start Page | "Go to the start page in Web Browser", "Go home in Web Browser" | "Web Browser ile başlangıç sayfasına git", "Web Browser ile ana sayfaya git" |

**On the Apple TV (owner, 2026-11-07, tvOS 27.2):** saying "Open YouTube
in Web Browser" to the Siri Remote did not open anything: Siri on Apple TV
does not run third-party App Shortcuts, as the open developer forum threads
reported. A single press of the Siri button while the app is in front opens
the app's own search screen, which the owner likes; that is the in-app
search intent (`ShowInAppSearchResultsIntent`). The shortcuts stay: they
cost nothing and start working if a tvOS update lets Siri run them.

App Intents accept only an entity in the first sentence, so a favourite's
name can be said there and a search or an address cannot: for those Siri
asks a second question ("What do you want to search for?", "Which
website?"). Search the Web adopts the system's in-app search intent
(`ShowInAppSearchResultsIntent`), in case Siri takes "Search for … in Web
Browser" in one sentence. The app gives Siri the favourites' names at
launch and whenever the bookmarks are saved
(`updateAppShortcutParameters`).

Every intent ends in `SiriRouter`, which calls `BrowserViewController.perform`.
A favourite, an address or a search opens like an `appletvbrowser://open`
link (the start page's tab, or a new tab). New Private Tab and Go to Start
Page run the menu's own actions, so a private tab from Siri records no
history, as from the menu. If an intent launches the app, the command waits
until the scene has its browser. `SpokenInput` (BrowserCore) turns what Siri
heard into an address: "YouTube dot com", "youtube nokta com" and
"youtube Punkt com" open `https://youtube.com` (each language's word for
the dot, when the result is an address), other words search, and favourite names match without
case, accents, spaces or punctuation.

What the simulator showed (tvOS 27.2, 2026-11-07): `linkd` indexed the five
shortcuts and the entity, built 30 phrases in English and in Turkish (ten
favourites × two phrases, plus ten fixed ones) and donated them to Siri. Each
intent's `perform`, run in the app at launch, opened the page, the private
tab or the start page. Nobody has spoken to Siri on the Apple TV yet. Apple
documents App Shortcuts as available on tvOS 16 and later and says nothing
about whether the Siri Remote runs third-party phrases. The Apple TV User
Guide's Siri page lists no third-party actions, and two 2026 forum threads
(developer.apple.com/forums 836636 and 821708) report custom intents on tvOS
that Siri never reached. tvOS has no Shortcuts app. The newer
`AppSchema.browser` and assistant schemas are unavailable on tvOS.

