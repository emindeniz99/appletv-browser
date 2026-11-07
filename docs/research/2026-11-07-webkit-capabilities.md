# WebKit API we could use on tvOS

Research, 2026-11-07. The owner asked what WebKit offers that the browser
does not use yet. This page lists the public API, and the private API other
browsers reach for, with what each one does on tvOS 27.2 and which ones are
worth building. Nothing here changes the app.

## How it was checked

The tvOS SDK has no WebKit headers, and Apple's documentation lists no tvOS
availability for any WebKit symbol (the JSON at
`developer.apple.com/tutorials/data/documentation/webkit/<symbol>.json` names
iOS, iPadOS, Mac Catalyst, macOS and visionOS only, for `WKWebView` itself
too). So the list came from the iOS 27.2 SDK headers in Xcode 27.2, and the
answers came from the simulator.

1. A clang AST dump of `iPhoneOS.sdk/.../WebKit.framework/Headers` gave
   690 public selectors in 59 classes and protocols, each with its header
   availability.
2. A throwaway Objective-C app (ad-hoc signed, never in this repository)
   loaded WebKit with `dlopen` from
   `/System/Library/Frameworks/WebKit.framework/WebKit`, as
   `WebKitRuntime` does, and asked each class for each selector with
   `class_respondsToSelector`. It also listed the private `_` selectors of
   `WKWebView`, `WKContentView`, `WKPreferences`, the configuration and the
   data store.
3. The same app then ran a behavioural check for each candidate against a
   local test server on the Mac (pages, a header echo, a cookie setter, a
   download) and, for the proxy, a logging HTTP CONNECT proxy.

Simulator `WebBrowser-Testbed-U`, Apple TV 4K (3rd generation) at 1080p,
tvOS 27.2. The Apple TV was not used. Labels in the tables:

- **M**: measured in the simulator, with the result.
- **S**: sourced from a header, Apple's documentation or this repository's
  own device notes.
- **I**: inferred, not checked.

### What the runtime has (M)

Of the 345 public selectors on classes outside the WebExtension family, 337
answer on tvOS 27.2. The eight that do not: `findInteraction`,
`isFindInteractionEnabled` and its setter (`UIFindInteraction` is absent
too), `conversationContext` and its setter (the header marks it unavailable
on tvOS), `writingToolsBehavior` and its setter, and `-[WKWebsiteDataStore
new]` (unavailable everywhere). Everything new in the iOS 27 headers answers:
`WKContentWorldConfiguration`, `+[WKContentWorld worldWithConfiguration:]`,
`WKJSHandle`, `WKDOMNodeSnapshot`, `WKFormInfo`, `-[WKWebView loadURL:]`,
`-[WKHTTPCookieStore getCookiesForURL:completionHandler:]`,
`-[WKUserContentController addBuffer:name:contentWorld:]` and the new
`WKWebpagePreferences` properties (`globalPrivacyControlEnabled`,
`overrideReferrer`, `alternateRequest`, `securityRestrictionMode`).

The WebExtension classes answer 231 of 232 selectors, and
`[WKWebExtensionController new]` still returns nil, as
[`engine.md`](../engine.md#userscripts-and-extensions) says.

A selector that answers proves little: Safe Browsing and form submission
below answer and do nothing. The behavioural column is the one to trust.

Delegate protocols cannot be checked this way: the runtime had no protocol
object for `WKUIDelegate`, `WKDownloadDelegate` or `WKScriptMessageHandler`,
although WebKit calls all three. Their rows rely on behaviour.

## The table

Ranked by what a TV user would gain. "We use it" is checked against
`Browser/Engine/WebKitBridge.swift` at `332fe39`.

| # | Capability | API | On tvOS runtime | Works? (how verified) | We use it? | Feature it enables | Effort | Risk |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Page full screen | `WKPreferences.isElementFullscreenEnabled` (header: tvOS 17.0), `WKWebView.fullscreenState`, `closeAllMediaPresentations` | yes (M) | **Yes** (M): off by default; with it on, `requestFullscreen()` from `callAsyncJavaScript` resolved, `fullscreenElement` set, `fullscreenState` 2, WebKit showed the element full screen in its own window with an × button; `closeAllMediaPresentations` brought it back to 0 | no | Fixes the known limit "a page's full-screen request never makes the page itself full screen" ([`ROADMAP.md`](../ROADMAP.md)): players that wait for `fullscreenchange` get it | M: remote focus and Menu inside WebKit's full-screen window | low |
| 2 | Tab history across relaunch | `WKWebView.interactionState` (iOS 15); `-[WKWebView fetchDataOfTypes:completionHandler:]` and `restoreData:` for session storage (iOS 26) | yes (M) | **Yes** (M): after p1 → p2, `interactionState` was a `WKNSData` of 1,107 bytes that `NSKeyedArchiver` wrote with secure coding; a new web view given it showed p2 with `canGoBack` true. Session storage came out as 103 bytes and a new web view read `sessionStorage` back | no | Back and Forward survive a relaunch, a dropped engine (past four live tabs) and a content-process crash; session storage too, so a half-filled form or a sign-in step can survive | S to M: store the blob with the tab in SwiftData | low |
| 3 | Clicks inside closed shadow roots | `WKContentWorldConfiguration.allowAccessingClosedShadowRoots`, `+[WKContentWorld worldWithConfiguration:]` (iOS 27) | yes (M) | **Yes** (M): on a page with `attachShadow({mode: 'closed'})`, the page world read `shadowRoot` null and a world with the switch on read the button inside | no | `deepElement` hover, click and Snap to Links reach elements that today stop at the host ([`engine.md`](../engine.md#what-the-pointer-reaches)) | S: one more world for the pointer scripts | low; 27.0 API with a tvOS 26 floor, so an optional bridge part |
| 4 | HTTPS first for every navigation | `WKWebpagePreferences.preferredHTTPSNavigationPolicy` (iOS 18.2) | yes (M) | **Yes** (M): automatic fallback opened `http://example.com/` as `https://example.com/` (`hasOnlySecureContent` true); `http://httpforever.com/` (no https) fell back to http in 1.0 s; "error on failure" gave "A TLS error caused the secure connection to fail" in 1.1 s | no (we upgrade typed hosts ourselves, `URLResolver`) | Links and redirects get https too, and an HTTPS-Only setting becomes possible with the error policy | S | low |
| 5 | Media control for tabs and menus | `setAllMediaPlaybackSuspended:`, `requestMediaPlaybackStateWithCompletionHandler:` (iOS 15) | yes (M) | **Yes** (M): playing audio reported state 1; suspended reported 3, `currentTime` stayed at 1.47 s for 1.5 s; unsuspended it played on. Media Session also works: `navigator.mediaSession` exists (`MediaSessionEnabled` 1), and the system log showed tvOS MediaRemote take "Probe Song" from the page's `MediaMetadata` through WebKit's GPU process | `pauseAllMediaPlayback` only | Suspend (not pause) media under the menu or in a background tab, and resume it exactly; read real playback state instead of the page script's reports. WebKit already publishes Now Playing from Media Session, alongside our own `MPNowPlayingInfoCenter` | S | low; check the two Now Playing publishers do not fight |
| 6 | Per-site strict security | `WKWebpagePreferences.securityRestrictionMode` (iOS 26.4) | yes (M) | **Yes** for mode 2 (M): WebAssembly, WebGL, Gamepad, speech synthesis, MathML, `AudioContext` and `FileReader` went undefined, and WebKit started a `com.apple.WebKit.WebContent.EnhancedSecurity` process. Mode 1 changed nothing a page script can see (it turns off JIT, per the header). `isLockdownModeEnabled` changed nothing (M) | no | "Strict security" in This Site for sites the owner distrusts | S | low; sites break by design |
| 7 | Global Privacy Control | `WKWebpagePreferences.globalPrivacyControlEnabled` (iOS 27) | yes (M) | **Yes** (M): the server saw `Sec-GPC: 1` and the page read `navigator.globalPrivacyControl` true | no | A Settings switch, like Safari's | XS | low; 27.0 API |
| 8 | Profiles (separate sign-ins) | `+[WKWebsiteDataStore dataStoreForIdentifier:]`, `fetchAllDataStoreIdentifiers:`, `removeDataStoreForIdentifier:` (iOS 17) | yes (M) | **In the simulator** (M): a store wrote a cookie and localStorage, and after a kill and relaunch read both back; the default store saw neither. **On the TV, probably not** (I): WebKit puts such a store under `Library/WebKit/<bundle>/WebsiteDataStore/<uuid>`, and `-[_WKWebsiteDataStoreConfiguration initWithIdentifier:]` refuses other folders ("Cannot set generalStorageDirectory on a _WKWebsiteDataStoreConfiguration created with identifier", M). WebKit cannot write under `Library` on the TV (S, [`storage.md`](../storage.md)) | no (one persistent store, private `_WKWebsiteDataStoreConfiguration` in Caches) | Profiles: two YouTube or Netflix accounts, a guest profile that keeps its data | M to L | medium: needs the private configuration path per profile, see below |
| 9 | Web Inspector | `WKWebView.isInspectable` (iOS 16.4), `WKContentWorldConfiguration.isInspectable` | yes (M) | **In the simulator** (M): the simulator's inspector socket (`RWI_LISTEN_SOCKET`, `_rpc_forwardGetListing:`) listed the inspectable page and not the other one. Safari's Develop menu on the TV: not checked | no | Debugging pages and our scripts from the Mac's Safari; no user feature | XS (debug builds or a hidden switch) | low |
| 10 | Page zoom without CSS zoom | `WKWebView.pageZoom` (iOS 14); private `_setViewScale:`, `_setMinimumEffectiveDeviceWidth:` | yes (M) | **Partly** (M): `pageZoom` 2 doubled what the screenshot showed (a 400-pixel box drew 800 wide), but `innerWidth` stayed 880 and `devicePixelRatio` went to 2, so the page did not reflow. Private `_setViewScale:` 0.5 gave a reflowed layout 1,760 wide; `_setMinimumEffectiveDeviceWidth:` 1600 laid the page out 1,600 wide | no (CSS `zoom` on the root) | A zoom that leaves page geometry alone, which would retire the frame-coordinate special cases in `deepElement`; a "desktop width" for sites that serve a narrow layout | M: `PageGeometry` and Fit to Width depend on CSS zoom | medium; public `pageZoom` does not reflow, the reflowing ones are private |
| 11 | Larger text | `WKPreferences.minimumFontSize`; private `_setTextAutosizingEnabled:` | yes (M) | **Only with text autosizing off** (M): `minimumFontSize` 40 left 16-pixel text at a computed 16 px and the same box (226×19). With the private `_setTextAutosizingEnabled:NO` on the configuration first, the same text computed 40 px (565×45). `TextAutosizingEnabled` defaults to on (`+[WKPreferences _features]`) | no (agent T is adding it) | Minimum Font Size in Settings | S | low for the setting, medium for the private switch it needs |
| 12 | Cookie blocking | `-[WKHTTPCookieStore setCookiePolicy:completionHandler:]` (iOS 17) | yes (M) | **Yes** (M): with disallow, a `Set-Cookie` and `document.cookie = …` left the store empty; with allow, `getCookiesForURL:` (iOS 27) found the cookie | no | "Block All Cookies" for a store (the whole store, not per site) | S | low |
| 13 | Referrer control | `WKWebpagePreferences.overrideReferrer` (iOS 27) | yes (M) | **Yes** (M): the server saw the override in `Referer` | no | Trim the referrer to the origin, or drop it, per site | S | low; 27.0 API |
| 14 | Site colour | `WKWebView.themeColor`, `underPageBackgroundColor` (iOS 15) | yes (M) | **Yes** (M): `theme-color` `#ff0000` read back red about a second after the load finished (nil right at `didFinish`; observe it with KVO) | no | Tint the menu's header or the status capsule with the site's colour | S | low |
| 15 | Web app manifest | private `-[WKWebView _getApplicationManifestWithCompletionHandler:]` | yes (M) | **Yes** (M): returned the manifest's name, short name, start URL, theme colour and icons | no | Better names and icons for Favourites. A page script can fetch `<link rel=manifest>` without private API | S | low with the script, medium with the SPI |
| 16 | Native Find | `findString:withConfiguration:completionHandler:` (iOS 14) | yes (M) | **Yes** (M): `matchFound` true for a word on the page, false for one that is not. No match count, and no find bar (`UIFindInteraction` is absent) | no (Find is a page script) | Little over today's Find; maybe frames and shadow roots our script misses (not checked) | S | low |
| 17 | Promise-returning scripts | `callAsyncJavaScript:arguments:inFrame:inContentWorld:completionHandler:` (iOS 14) | yes (M) | **Yes** (M): `await` with an argument returned 42 | no | Simpler round trips for scripts that wait (fill, stream capture) | S | low |
| 18 | Save a page | `createPDFWithConfiguration:`, `createWebArchiveDataWithCompletionHandler:` (iOS 14) | yes (M) | **Yes** (M): 18,034-byte PDF, 359-byte web archive of a small page | no | Offline copies for a reading list; tvOS has no Files app to put them in | M | low |
| 19 | Downloads | `startDownloadUsingRequest:`, `WKDownload`, `WKDownloadDelegate`, `navigationAction:didBecomeDownload:` (iOS 14.5) | yes (M) | **Yes** (M): a 102,400-byte attachment landed in Caches under its suggested name | no | Open a downloaded video, subtitle file or userscript in the app; nothing else on tvOS can open a file | M | low |
| 20 | Per-store proxy | `WKWebsiteDataStore.proxyConfigurations` (iOS 17) with `nw_proxy_config_create_http_connect` (in the tvOS SDK) | yes (M) | **Yes** (M): a page in a store with the proxy loaded `https://example.org/`, and the proxy on the Mac logged `CONNECT example.org:443` | no | A proxy setting, or a profile behind a proxy | M (settings UI) | low |
| 21 | Site data backup | `-[WKWebsiteDataStore fetchDataOfTypes:completionHandler:]`, `restoreData:` (iOS 26) | yes (M) | **localStorage only** (M): cookies, session storage, IndexedDB, disk and fetch caches each failed with "This API does not support fetching: …"; a 107-byte localStorage blob restored into a fresh store, which read the value back | no (the Keychain backup holds cookies) | Back up localStorage beside the cookie backup | S | low |
| 22 | Mobile or desktop sites | `WKWebpagePreferences.preferredContentMode` (iOS 13) | yes (M) | **Yes** (M): recommended and desktop sent the Mac agent; mobile sent `iPad; CPU iPhone OS 18_6` with `navigator.platform` iPad | no (`customUserAgent` per site) | Nothing new: Request As already does this | — | — |
| 23 | Background web view scheduling | `WKPreferences.inactiveSchedulingPolicy` (iOS 17) | yes (M) | **No difference** (M): a 100 ms timer ran about once a second in a web view taken out of the window, for 30 s, under suspend, throttle and none alike; a hidden view in the window ran it about 10 times a second under all three. The device may differ (I) | no | Less CPU for background tabs; `LiveEngines` already drops tabs past four | S | low |
| 24 | Fraudulent site warning | `WKPreferences.isFraudulentWebsiteWarningEnabled` (iOS 13) | yes (M) | **No** (M): on by default, but Google's Safe Browsing test pages (`testsafebrowsing.appspot.com/s/phishing.html` and `/s/malware.html`) loaded with no warning (screenshot). The tvOS 27.2 runtime has no `SafariSafeBrowsing.framework`; both iOS 27.2 runtimes here do | no | Nothing; the `badware` block list remains the protection | — | — |
| 25 | Form submission hook | `webView:willSubmitForm:submissionHandler:` (iOS 27) | in the protocol (M) | **No** (M): never called, for `requestSubmit()` or a button click, although the POST reached the server | no | Would have caught logins natively for saving | — | — |
| 26 | Text zoom | private `_setTextZoomFactor:` | yes (M) | **No** (M): `_supportsTextZoom` answered YES, but factor 2 left the computed size, the text box and the screenshot unchanged | no | — | — | — |
| 27 | Media Source Extensions | private `_setMediaSourceEnabled:`, `_setManagedMediaSourceEnabled:` | yes (M) | **No** (M): `MediaSource` and `ManagedMediaSource` stay undefined with both on; MSE is compiled out | no | Inline adaptive video stays impossible; the native player remains the way | — | — |
| 28 | Trusted clicks | private `-[WKWebView _simulateClickOverFirstMatchingTextInViewportWithUserInteraction:completionHandler:]`; private `-[WKContentView _attemptSyntheticClickAtLocation:modifierFlags:]` | yes (M) | **First one yes, second crashes** (M): the first found a button by its text and the page saw `mousedown`, `mouseup` and `click` with `isTrusted` true (no pointer events). The second stopped the app with `EXC_BREAKPOINT` inside WebKit | no (clicks are synthetic, `isTrusted` false) | Sites that ignore untrusted clicks would work, for elements with unique visible text | M | high: testing SPI, text-matched not positioned, can click the wrong element |

Not useful on a TV and left out of the ranking: `dataDetectorTypes`,
`isTextInteractionEnabled`, `shouldPrintBackgrounds`,
`limitsNavigationsToAppBoundDomains` (needs an Info.plist list of domains),
camera and microphone capture, `allowsInlinePredictions`,
`showsSystemScreenTimeBlockingView`, the iOS 27 `WKJSHandle`,
`WKDOMNodeSnapshot` and `addBuffer:` (present, not exercised).

Defaults on a fresh configuration (M): `inactiveSchedulingPolicy` none,
fraudulent-site warning on, element full screen off, site-specific quirks on,
`javaScriptCanOpenWindowsAutomatically` off, `minimumFontSize` 0,
`preferredContentMode` recommended, `preferredHTTPSNavigationPolicy` keep as
requested, `securityRestrictionMode` none, GPC off,
`upgradeKnownHostsToHTTPS` on, AirPlay on, Picture in Picture on (yet a page
sees `webkitSupportsPresentationMode('picture-in-picture')` false and no
`requestPictureInPicture`).

What a page sees (M, `+[WKPreferences _features]` lists 552 features): no
`MediaSource`, `PaymentRequest`, service workers, `Notification`, WebGPU or
`navigator.mediaDevices`; it has Media Session, Gamepad, speech synthesis,
Remote Playback and CSS `zoom`.

## What to build next

1. **Page full screen** (row 1). Turn on `isElementFullscreenEnabled`
   for every web view and handle the window WebKit presents: Menu should
   call `closeAllMediaPresentations`, and the pointer surface has to reach
   the full-screen element (WebKit's window sits over ours). This removes a
   roadmap limit and helps every site whose own player waits for
   `fullscreenchange`. Measured in the simulator; the TV is unchecked.

2. **Restore each tab's history** (row 2). Save `interactionState` with the
   tab in the SwiftData store and give it back when a tab's engine comes
   back, after a relaunch, a memory drop past four live tabs or a crash.
   Add session storage with `fetchDataOfTypes:` on the web view. The
   simulator restored both into a new web view. The blob is WebKit's own
   format, so keep it per WebKit version and fall back to the URL when a
   restore fails.

3. **Pointer into closed shadow roots** (row 3). Run `deepElement` and the
   click script in a world made with `allowAccessingClosedShadowRoots`.
   It is a few lines in the bridge and a world swap in `PageFunctions`, and
   it widens what the pointer reaches on component-heavy sites. Gate it on
   `worldWithConfiguration:` answering, since tvOS 26 lacks it.

4. **HTTPS first for links, and an HTTPS-Only mode** (row 4). Set
   `preferredHTTPSNavigationPolicy` per navigation in the decide-policy
   delegate the app already has. Automatic fallback replaces the typed-host
   logic in `URLResolver` and extends it to links and redirects; "error on
   failure" gives an HTTPS-Only switch whose error page can offer "Open over
   HTTP".

5. **Suspend media, and check Now Playing** (row 5). Use
   `setAllMediaPlaybackSuspended:` when the menu or another tab covers a
   page, so playback resumes where it was, and `requestMediaPlaybackState`
   for the menu's play state. Then check on the TV whether WebKit's Media
   Session publisher and `PageMediaCenter` both claim Now Playing; the
   simulator log shows WebKit publishing on its own.

6. **Privacy switches** (rows 6, 7, 12, 13). Global Privacy Control as a
   setting, Strict Security (`securityRestrictionMode` 2) and a referrer
   trim per site in This Site, and Block All Cookies for the private store.
   Each is one property in the decide-policy delegate or on the cookie
   store, and each was measured working. GPC and the referrer need tvOS 27,
   strict security 26.4.

7. **Profiles, on the private store** (row 8). The public identifier stores
   persist in the simulator, but they live under `Library`, where WebKit
   cannot write on the TV, and they refuse other folders. Build profiles the
   way the normal store works today: one `_WKWebsiteDataStoreConfiguration`
   per profile with its folders under `Caches/WebKit/Profiles/<id>`, and
   `_setCookieStorageFile:` (it answers, untested) for its cookies. Check
   on the TV that cookies survive a relaunch before building the switcher.

8. **Web Inspector in debug builds** (row 9). Set `isInspectable` when the
   app runs with a debug flag. It costs one line and makes page and script
   bugs debuggable from the Mac; whether Safari's Develop menu lists the
   Apple TV needs one try with the device.

Minimum Font Size (row 11) is agent T's: it needs the private
`_setTextAutosizingEnabled:NO`, or the setting does nothing.

## Surprises

- Apple's documentation lists no tvOS for any WebKit symbol, yet 337 of 345
  public selectors answer, and the iOS 27 API works the day it ships.
  `isElementFullscreenEnabled` is the one header entry that names tvOS
  (17.0).
- The fraudulent-website warning is on by default and does nothing: the
  framework behind it is missing from tvOS.
- `minimumFontSize` does nothing on tvOS until text autosizing is off.
- `isLockdownModeEnabled` changed nothing a page can see;
  `securityRestrictionMode` 2 did, with its own content process.
- `pageZoom` magnifies without reflowing: the page keeps its width in CSS
  pixels and gets twice the device pixel ratio.
- A testing SPI produces trusted clicks; the positional one crashes the app.
- `WKWebsiteDataStore.fetchDataOfTypes:` accepts only localStorage.

## Repeating it

The probe app is not in the repository. To check a selector on a new tvOS,
the bridge's `BridgeCheck` already does the existence part; for behaviour,
add a launch-argument hook in a throwaway branch, as this round did in a
scratch app, and use a dedicated simulator. Launch with plain `simctl
launch`: with `--console-pty` the app went to the background within half a
second, every page reported `visibilityState` hidden, and full screen and
timer checks gave wrong answers until the run was repeated without it.
