# Cookie banner prehide in other hosts

Read on 2026-11-21 from public source only. Nothing was built, installed or
run. Versions, all the default branch on that day unless noted: autoconsent
[`v17.2.0`](https://github.com/duckduckgo/autoconsent/tree/567b836fea941537c11fcc210fe2ff4cfd2903e7)
(the version this browser vendors) and
[`v18.9.0`](https://github.com/duckduckgo/autoconsent/tree/d6cf4b99c96c5209cf5a9f228209fc9612b05e8c)
(`main`); DuckDuckGo
[`apple-browsers` `445b8739`](https://github.com/duckduckgo/apple-browsers/tree/445b873911e81e91403e3a1f605374243288c0ef),
[`Android` `aa98e7cc`](https://github.com/duckduckgo/Android/tree/aa98e7cc1493cfb3f4811cf56fb9df8ce7781669)
and
[`duckduckgo-privacy-extension` `0d8117e8`](https://github.com/duckduckgo/duckduckgo-privacy-extension/tree/0d8117e8cecc877568ab28e31d20fdf7514a66fa);
[Ghostery extension `fa6f1b95`](https://github.com/ghostery/ghostery-extension/tree/fa6f1b95d8448e21d05ad61a5cb34558ffda5621);
[browserless `455a9a64`](https://github.com/microlinkhq/browserless/tree/455a9a645232b5079a2f2a6bb79711f2e0299730);
[Consent-O-Matic `8ca8500d`](https://github.com/cavi-au/Consent-O-Matic/tree/8ca8500d26434c586039e126ad091e1bfccd205d);
[brave-core `c3c2240c`](https://github.com/brave/brave-core/tree/c3c2240ce521c009276c66ccc625b7115c2124b3);
Firefox at three older commits (the feature is gone from `main`, see below);
[FingerprintJS `7a738d0e`](https://github.com/fingerprintjs/fingerprintjs/tree/7a738d0e9920c7431b34aff24b345a21f9054855);
WebKit at
[`944f9ff6`](https://github.com/WebKit/WebKit/tree/944f9ff6726d4f2cb71e39324837b48d5adc947c),
the commit the insertCSS note used. **Read** marks what source says.
**Inferred** marks a conclusion nothing here tested. Line numbers come from
fetched raw files; the function name is the reliable anchor.

## At a glance

| Host | How it hides a banner before answering | Can the page see it? |
|---|---|---|
| autoconsent, every version | `style#autoconsent-prehide` appended to `<head>` | yes |
| DuckDuckGo macOS and iOS | autoconsent's element, unchanged | yes |
| DuckDuckGo Android | the same, from the page world | yes |
| DuckDuckGo extension (also its embedded WebKit build) | the same | yes |
| Ghostery Never-Consent | the same; its ad blocker uses `insertCSS` with origin USER | prehide yes, ad blocker sheet no |
| browserless | the same | yes |
| Firefox (removed) | inline `style.display = "none"` after detection; dropped in 2023 | yes |
| Brave desktop | no prehide; filter-list CSS through Blink's user origin | sheet no, effect yes |
| Brave iOS (WKWebView) | no prehide; a sheet in `document.adoptedStyleSheets` | yes |
| Consent-O-Matic | a class on the banner, CSS from the manifest; inline styles by default | yes |
| Safari, Chrome | no built-in answerer found | n/a |

## autoconsent

### Current code (17.2.0, unchanged in 18.9.0)

Read:

- `getStyleElement(id)` returns `style#id` if one exists, else creates a
  `<style id>` and appends it to `document.head` (or `documentElement`)
  ([`lib/utils.ts` L5-17](https://github.com/duckduckgo/autoconsent/blob/567b836fea941537c11fcc210fe2ff4cfd2903e7/lib/utils.ts#L5)).
- `hideElements` appends `selector { opacity: 0 !important; z-index: -1 !important; pointer-events: none !important; }`
  with `styleEl.innerText += rule` (L19-33).
- `DomActions.prehide` uses the id `autoconsent-prehide`; `undoPrehide`
  calls `existingElement.remove()`
  ([`lib/dom-actions.ts` L149-160](https://github.com/duckduckgo/autoconsent/blob/567b836fea941537c11fcc210fe2ff4cfd2903e7/lib/dom-actions.ts#L149)).
- `prehideElements` joins the `prehideSelectors` of every rule whose run
  context matches, plus a fixed Didomi selector list. It starts a timer that
  undoes the prehide after `prehideTimeout || 2000` ms unless an opt-out or
  opt-in is running
  ([`lib/web.ts` L582-607](https://github.com/duckduckgo/autoconsent/blob/567b836fea941537c11fcc210fe2ff4cfd2903e7/lib/web.ts#L582)).
- It is called from `initialize`, which runs when the host answers the
  `init` message; with no `documentElement` yet it waits for
  `DOMContentLoaded` (L60-73, L99-110).
- Defaults: `enablePrehide: true`, `prehideTimeout: 2000` (`lib/utils.ts`
  L92, L99).
- The `hide` and `stylesheet` rule steps write to a second element,
  `style#autoconsent-css-rules` (the default id), which nothing removes
  ([`lib/dom-actions.ts` L116-126](https://github.com/duckduckgo/autoconsent/blob/567b836fea941537c11fcc210fe2ff4cfd2903e7/lib/dom-actions.ts#L116)).
- 18.9.0 has the same functions at the same lines
  ([`lib/dom-actions.ts` L149](https://github.com/duckduckgo/autoconsent/blob/d6cf4b99c96c5209cf5a9f228209fc9612b05e8c/lib/dom-actions.ts#L149)).

**Inferred:** on every page where autoconsent is enabled, in every frame it
runs in, `#autoconsent-prehide` exists from the init answer until the popup
is handled or 2 s pass. That is the trace present on every page.
`#autoconsent-css-rules` appears only where a cosmetic rule ran, and stays.

### History

Read:

- The oldest tag, `v0.0.6` (published as `@cliqz/autoconsent` 0.0.6), hid
  elements from the content script with a `style#re-consent-css-rules`
  element
  ([`lib/web/content.js` L44-56](https://github.com/duckduckgo/autoconsent/blob/1d1d9ae339ba07ec9df26a54ece9f2b5ac8db890/lib/web/content.js#L44)).
- Prehide arrived on 2022-02-14, still in the Cliqz period, in
  [`fe58a040`](https://github.com/duckduckgo/autoconsent/commit/fe58a040404073958c1dfd18e0f0adbfc1b659c4)
  ("Support for prehide rules"). `prehideElements` called
  `tab.hideElements`
  ([`lib/hider.ts` L3-10](https://github.com/duckduckgo/autoconsent/blob/fe58a040404073958c1dfd18e0f0adbfc1b659c4/lib/hider.ts#L3)),
  which sent a `hide` message to the content script
  ([`lib/web/tab.ts` L114-123](https://github.com/duckduckgo/autoconsent/blob/fe58a040404073958c1dfd18e0f0adbfc1b659c4/lib/web/tab.ts#L114)),
  which appended the style element
  ([`lib/web/content.ts` L50-72](https://github.com/duckduckgo/autoconsent/blob/fe58a040404073958c1dfd18e0f0adbfc1b659c4/lib/web/content.ts#L50)).
  The background had tab access then and still did not use `tabs.insertCSS`.
- [PR #205](https://github.com/duckduckgo/autoconsent/pull/205) (2023-07)
  added the 2 s cancel, because pop-ups unknown to autoconsent stayed hidden.
- [PR #466](https://github.com/duckduckgo/autoconsent/pull/466) (2024-11)
  added an EasyList Cookie fallback that hid through a constructed
  `CSSStyleSheet` pushed onto `document.adoptedStyleSheets`
  ([`lib/web.ts` L486-488 at that commit](https://github.com/duckduckgo/autoconsent/blob/23fc31e4a7c4a46d7514069dd98d6449604a6e65/lib/web.ts#L486)).
  It was never used for prehide.
  [PR #1399](https://github.com/duckduckgo/autoconsent/pull/1399) removed it
  on 2026-06-23. `createOrUpdateStyleSheet` and `removeStyleSheet` are still
  in `lib/dom-actions.ts`; I found no caller in `lib/web.ts` or `lib/cmps/`.
- `insertCSS`: 0 commits in commit search, 0 hits in code search. The MV3
  test extension asks for `scripting` and uses it only for `executeScript`
  in the `MAIN` world
  ([`addon/background.ts` L39-45](https://github.com/duckduckgo/autoconsent/blob/d6cf4b99c96c5209cf5a9f228209fc9612b05e8c/addon/background.ts#L39)).
  Its content script is the library itself
  ([`addon/content.ts`](https://github.com/duckduckgo/autoconsent/blob/d6cf4b99c96c5209cf5a9f228209fc9612b05e8c/addon/content.ts#L1)).
- Issues and PRs searched for `prehide`, `autoconsent-prehide`,
  `fingerprint`, `detect autoconsent`, `style element`, `insertCSS`,
  `flicker`, `Content Security Policy`, `user stylesheet`,
  `adoptedStyleSheets` and `anti-adblock`: none is about pages detecting the
  prehide or autoconsent. Two are related:
  - [PR #1191](https://github.com/duckduckgo/autoconsent/pull/1191)
    (2026-03): on a site whose `style-src-elem` needs a nonce or hash, the
    `hide` step's element was added but had `sheet: null`, so the banner
    stayed. The fix moved that one rule to `setStyle`, which writes the
    `style` attribute, allowed there by `style-src-attr`.
  - [PR #1464](https://github.com/duckduckgo/autoconsent/pull/1464)
    (2026-08) added the `stylesheet` step on the persistent
    `autoconsent-css-rules` element, because a DOM sheet survives a
    back-forward restore.

## DuckDuckGo's own apps

### macOS and iOS (`apple-browsers`)

Read:

- Bundle: a wrapper imports `@duckduckgo/autoconsent` and relays messages
  through `window.webkit.messageHandlers[type].postMessage(...)` with replies
  ([`macOS/DuckDuckGo/Autoconsent/userscript.js`](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/macOS/DuckDuckGo/Autoconsent/userscript.js#L1);
  iOS has the same file). Rollup turns it into `autoconsent-bundle.js`
  ([`macOS/rollup.config.js`](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/macOS/rollup.config.js)).
  The package resolves to `dist/autoconsent.esm.js` through its `exports`,
  not the playwright bundle. Dependency `^18.9.0`, locked at 18.9.0
  ([`package.json` L16-18](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/package.json#L16)).
- World: `AutoconsentUserScript` does not override
  `requiresRunInPageContentWorld`, so the shared `UserScript` protocol puts
  it in `WKContentWorld.defaultClient`
  ([`UserScript.swift` L41-56](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/SharedPackages/BrowserServicesKit/Sources/UserScript/UserScript.swift#L41)).
  Document start, all frames
  ([macOS `AutoconsentUserScript.swift` L47-48](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/macOS/DuckDuckGo/Autoconsent/AutoconsentUserScript.swift#L47)).
  Eval snippets run in `WKContentWorld.page` (L454).
- Config sent in `initResp`: `enablePrehide: true`, `isMainWorld: false`,
  `enableCosmeticRules: true`, `detectRetries: 20`, no `prehideTimeout`, so
  2000 ms
  ([macOS L411-430](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/macOS/DuckDuckGo/Autoconsent/AutoconsentUserScript.swift#L411);
  [iOS L375-378](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/iOS/DuckDuckGo/Autoconsent/AutoconsentUserScript.swift#L375)).
- No override of the prehide: code search in the repository for
  `_WKUserStyleSheet` and `addUserStyleSheet` found nothing; `prehide`
  appears only in those config lines and in tests. The bundled
  `autoconsent-bundle.js` contains the library's `prehide` with
  `autoconsent-prehide`.
- A second path is an embedded web extension,
  [`duckduckgo-embedded-web-extension.zip`](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/SharedPackages/WebExtensions/Sources/WebExtensions/BundledWebExtensions/duckduckgo-embedded-web-extension.zip),
  for macOS 15.4 and iOS 18.4
  ([`AutoconsentWebExtensionMessageHandler.swift` L27](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/SharedPackages/WebExtensions/Sources/WebExtensions/Messaging/MessageHandlers/AutoconsentWebExtensionMessageHandler.swift#L27)).
  When it is available the user script is not added
  ([macOS `UserScripts.swift` L266-268](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/macOS/DuckDuckGo/Tab/UserScripts/UserScripts.swift#L266);
  [iOS L246-248](https://github.com/duckduckgo/apple-browsers/blob/445b873911e81e91403e3a1f605374243288c0ef/iOS/DuckDuckGo/Tabs/Model/UserScripts.swift#L246)).
  **Inferred** from the names: the zip is the privacy extension's
  `browsers/embedded` build (below). I did not open the zip.

### Android

Read: the same wrapper pattern, sending through an `AutoconsentAndroid`
JavaScript interface
([`userscript.js`](https://github.com/duckduckgo/Android/blob/aa98e7cc1493cfb3f4811cf56fb9df8ce7781669/autoconsent/autoconsent-impl/libs/userscript.js#L1)),
rolled up into `autoconsent-bundle.js`, `^18.9.0`
([`package.json` L16](https://github.com/duckduckgo/Android/blob/aa98e7cc1493cfb3f4811cf56fb9df8ce7781669/package.json#L16)).
It is injected with `webView.evaluateJavascript`, so it runs in the page's
world
([`RealAutoconsent.kt` L73-77](https://github.com/duckduckgo/Android/blob/aa98e7cc1493cfb3f4811cf56fb9df8ce7781669/autoconsent/autoconsent-impl/src/main/java/com/duckduckgo/autoconsent/impl/RealAutoconsent.kt#L73)).
Config: `enablePrehide = true`, `isMainWorld = true`, no timeout
([`InitMessageHandlerPlugin.kt` L139-141](https://github.com/duckduckgo/Android/blob/aa98e7cc1493cfb3f4811cf56fb9df8ce7781669/autoconsent/autoconsent-impl/src/main/java/com/duckduckgo/autoconsent/impl/handlers/InitMessageHandlerPlugin.kt#L139)).
The bundle contains `autoconsent-prehide`.

### Windows

Not reachable. `git ls-remote` on `duckduckgo/windows-browser` says the
repository does not exist, and a repository search in the DuckDuckGo
organization found no Windows browser.

### Browser extension (`duckduckgo-privacy-extension`)

Read:

- [`shared/js/cpm.js`](https://github.com/duckduckgo/duckduckgo-privacy-extension/blob/0d8117e8cecc877568ab28e31d20fdf7514a66fa/shared/js/cpm.js#L1)
  (13 lines) wraps `@duckduckgo/autoconsent` 18.9.0. Its comment at L3-4 is
  about WebKit keeping a removed frame alive, so the same file serves the
  embedded WebKit build.
- Content script in the `ISOLATED` world, document start, all frames
  ([`browsers/embedded/manifest.json` L10-23](https://github.com/duckduckgo/duckduckgo-privacy-extension/blob/0d8117e8cecc877568ab28e31d20fdf7514a66fa/browsers/embedded/manifest.json#L10));
  the Chrome build registers the same script at run time
  ([`cookie-prompt-management.js` L147-155](https://github.com/duckduckgo/duckduckgo-privacy-extension/blob/0d8117e8cecc877568ab28e31d20fdf7514a66fa/shared/js/background/components/cookie-prompt-management.js#L147)).
- Config: `enablePrehide: true`, `prehideTimeout: 2000`,
  `isMainWorld: false`, cosmetic rules on
  ([`cookie-prompt-management.js` L642-660](https://github.com/duckduckgo/duckduckgo-privacy-extension/blob/0d8117e8cecc877568ab28e31d20fdf7514a66fa/shared/js/background/components/cookie-prompt-management.js#L642)).
  No prehide override.

## Other autoconsent hosts

### Ghostery Never-Consent

Read:

- The content script runs only when `document.contentType === 'text/html'`
  ([`src/content_scripts/autoconsent.js` L14](https://github.com/ghostery/ghostery-extension/blob/fa6f1b95d8448e21d05ad61a5cb34558ffda5621/src/content_scripts/autoconsent.js#L14)).
- The config omits `enablePrehide`, so the default `true` applies, and sets
  `enableCosmeticRules: false`
  ([`src/background/never-consent/autoconsent.js` L57-75](https://github.com/ghostery/ghostery-extension/blob/fa6f1b95d8448e21d05ad61a5cb34558ffda5621/src/background/never-consent/autoconsent.js#L57)).
  Eval snippets run in the `MAIN` world (L85-93).
- [Issue #983](https://github.com/ghostery/ghostery-extension/issues/983)
  (2023): `<style id="autoconsent-prehide"/>` was inserted into an RSS feed
  and broke Firefox's XML view. The maintainers said the extension must not
  add content to the document and fixed it by skipping non-HTML pages.
  **Inferred:** the `contentType` check above is that fix.
- Ghostery's ad blocker injects cosmetic CSS with
  `chrome.scripting.insertCSS({ css, origin: 'USER', target })`
  ([`src/background/adblocker/cosmetics.js` L182-188](https://github.com/ghostery/ghostery-extension/blob/fa6f1b95d8448e21d05ad61a5cb34558ffda5621/src/background/adblocker/cosmetics.js#L182)),
  and its `annoyances` engine is on by default
  ([`src/store/options.js` L30-33, L44](https://github.com/ghostery/ghostery-extension/blob/fa6f1b95d8448e21d05ad61a5cb34558ffda5621/src/store/options.js#L30)).
  **Inferred:** banners on Ghostery's annoyances lists are hidden through a
  user-origin sheet; autoconsent's own prehide still uses the DOM element.

### Cliqz's original autoconsent

`cliqz-oss/autoconsent` and `cliqz/autoconsent`: repository not found. On npm,
`@cliqz/autoconsent` stops at 1.0.2 (2022-02-16). The Cliqz history lives on
in `duckduckgo/autoconsent` (see History above): prehide was a DOM `style`
element from its first commit.

### Others found

Read: browserless loads `autoconsent.playwright.js`, the same bundle as this
browser, into an isolated world named `browserless_autoconsent`, with
`enablePrehide: true` and `prehideTimeout: 2000`
([`packages/goto/src/adblock.js` L42-47, L56-79, L100](https://github.com/microlinkhq/browserless/blob/455a9a645232b5079a2f2a6bb79711f2e0299730/packages/goto/src/adblock.js#L42)).
GitHub code search for `autoconsent-prehide` and `autoconsent-css-rules`
also lists small browsers and crawlers that vendor the dist files. I did not
read them.

## Other cookie banner answerers

### Firefox

The belief that it used `windowUtils.addSheet` is wrong. Read:

- First version (2022-08-23): after a banner was detected, `#hideBanner`
  saved the element's `style.display` and set `banner.style.display = "none"`
  in a `requestAnimationFrame`; `#showBanner` restored it when the click
  failed
  ([`CookieBannerChild.jsm` L107-108, L251-264](https://github.com/mozilla-firefox/firefox/blob/c79d33334d2f810ab2b8af621b0fca0e8e0593e1/toolkit/components/cookiebanners/CookieBannerChild.jsm#L251)).
  The click rule's `hide` selector is documented as hiding the banner before
  the click "to prevent flickers"
  ([`nsIClickRule.idl` L44-51](https://github.com/mozilla-firefox/firefox/blob/fa5f9508217e306a1ab625fac100d6d066cba30c/toolkit/components/cookiebanners/nsIClickRule.idl#L44)).
- Last version with hiding
  ([`CookieBannerChild.sys.mjs` L522, L768-827](https://github.com/mozilla-firefox/firefox/blob/07b8483db20eca53d86f5775e1c569f0e07938d4/toolkit/components/cookiebanners/CookieBannerChild.sys.mjs#L768)):
  the same inline style.
- [Bug 1865147](https://bugzilla.mozilla.org/show_bug.cgi?id=1865147),
  [`2663a0d0`](https://github.com/mozilla-firefox/firefox/commit/2663a0d0ccff6e1c877ded2e4c550c3cf062c342)
  (2023-11-20), removed the hiding. The bug says polling detection had made
  flicker unavoidable anyway, and that a failing rule could keep a banner
  hidden for 5 to 20 seconds and lock the user out of the site. After that
  the child only clicks
  ([`#clickTarget`](https://github.com/mozilla-firefox/firefox/blob/fa5f9508217e306a1ab625fac100d6d066cba30c/toolkit/components/cookiebanners/CookieBannerChild.sys.mjs#L593)).
- [Bug 2058143](https://bugzilla.mozilla.org/show_bug.cgi?id=2058143),
  [`2213eda3`](https://github.com/mozilla-firefox/firefox/commit/2213eda366ff56e4584d1372a4b975b8cbb2d101)
  (2026-08-05), removed the whole cookie banner handling; `main` has no
  `toolkit/components/cookiebanners`.
- The other mode, `nsCookieInjector`, set consent cookies on HTTP requests
  (`MaybeInjectCookies`, `cookieManager->AddNative`,
  [`nsCookieInjector.cpp` L170, L329](https://github.com/mozilla-firefox/firefox/blob/fa5f9508217e306a1ab625fac100d6d066cba30c/toolkit/components/cookiebanners/nsCookieInjector.cpp#L170)),
  with no DOM change at all.

No `addSheet`, `loadSheet`, `AGENT_SHEET` or `USER_SHEET` appears in the
child, the parent or the service at the last commit.

### Brave

Read:

- Cookie notices are a filter list (`kCookieListUuid`,
  [`brave_shield_constants.h` L117-118](https://github.com/brave/brave-core/blob/c3c2240ce521c009276c66ccc625b7115c2124b3/components/brave_shields/core/common/brave_shield_constants.h#L117)),
  so they are hidden by cosmetic filtering, not answered. There is no
  prehide step.
- Desktop: `CosmeticFiltersJSHandler::InjectStylesheet` calls
  `WebDocument::InsertStyleSheet(..., blink::WebCssOrigin::kUser)`
  ([`cosmetic_filters_js_handler.cc` L470-483](https://github.com/brave/brave-core/blob/c3c2240ce521c009276c66ccc625b7115c2124b3/components/cosmetic_filters/renderer/cosmetic_filters_js_handler.cc#L470)).
  Its comment says these sheets beat in-page `!important` styles and are
  not reverted, because one removable sheet per rule would be too slow. It
  is used for force-hide selectors and, in
  aggressive mode, all hide selectors (L782-822), and for procedural
  `:style` rules from the isolated-world script
  ([`content_cosmetic.ts` L832](https://github.com/brave/brave-core/blob/c3c2240ce521c009276c66ccc625b7115c2124b3/components/cosmetic_filters/resources/data/content_cosmetic.ts#L832)).
  In standard mode generic hide selectors go to an isolated-world script
  first (L792-805).
- iOS, a WKWebView host: `cosmetic_filtering.ts` runs in an isolated world
  at document start in all frames
  ([`cosmetic_filtering_javascript_feature.mm` L150-160](https://github.com/brave/brave-core/blob/c3c2240ce521c009276c66ccc625b7115c2124b3/ios/browser/brave_shields/cosmetic_filtering/cosmetic_filtering_javascript_feature.mm#L150)).
  It creates a `CSSStyleSheet`, appends it to `document.adoptedStyleSheets`,
  and checks every second whether it was removed, re-adding it if so
  ([`cosmetic_filtering.ts` L1221-1242](https://github.com/brave/brave-core/blob/c3c2240ce521c009276c66ccc625b7115c2124b3/ios/browser/brave_shields/cosmetic_filtering/resources/cosmetic_filtering.ts#L1221));
  rules are written with `replaceSync` (L1247-1267). Code search found no
  `_WKUserStyleSheet` or `addUserStyleSheet` in brave-core.
- WebKit keeps one list of adopted sheets per tree scope and gives each
  world a wrapper over it
  ([`TreeScope.cpp` L640-660](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/dom/TreeScope.cpp#L640)).

**Inferred:** pages see Brave iOS's sheet in `document.adoptedStyleSheets`
and can drop it by assigning the array; the re-add timer suggests some do.

### Consent-O-Matic

Read:

- No hiding before detection. After a CMP is detected it runs `HIDE_CMP`,
  `OPEN_OPTIONS`, `HIDE_CMP` again, then `DO_CONSENT`
  ([`ConsentEngine.js` L262-290](https://github.com/cavi-au/Consent-O-Matic/blob/8ca8500d26434c586039e126ad091e1bfccd205d/Extension/ConsentEngine.js#L262)).
- A `hide` action adds the class `ConsentOMatic-CMP-Hider` when
  `hideInsteadOfPIP` (default `false`) or the rule's `forceHide` is set.
  Otherwise it adds `ConsentOMatic-CMP-PIP` and writes inline `!important`
  styles that shrink the banner into a corner
  ([`Action.js` L449-520](https://github.com/cavi-au/Consent-O-Matic/blob/8ca8500d26434c586039e126ad091e1bfccd205d/Extension/Action.js#L449);
  [`GDPRConfig.js` L314-316](https://github.com/cavi-au/Consent-O-Matic/blob/8ca8500d26434c586039e126ad091e1bfccd205d/Extension/GDPRConfig.js#L314)).
- The class rule, `opacity: 0 !important`, is in the manifest's content
  script CSS
  ([`content.scss` L1-3](https://github.com/cavi-au/Consent-O-Matic/blob/8ca8500d26434c586039e126ad091e1bfccd205d/Extension/content.scss#L1);
  [`manifest.chromium.json` L23-37](https://github.com/cavi-au/Consent-O-Matic/blob/8ca8500d26434c586039e126ad091e1bfccd205d/Extension/manifest.chromium.json#L23)),
  which the browser injects as an extension sheet.
- `unHideAll` removes the classes and restores the saved `style` attribute
  ([`CMP.js` L35-90](https://github.com/cavi-au/Consent-O-Matic/blob/8ca8500d26434c586039e126ad091e1bfccd205d/Extension/CMP.js#L35)).
  It also appends `style#consent-scrollbehaviour-override` to the page
  (`ConsentEngine.js` L72-88) and shows a progress dialog in the page.

**Inferred:** the sheet is hidden from the page, but the class names, inline
styles and dialog are not.

### Safari and Chrome

No built-in cookie banner answerer found. Chromium code search for
`cookie banner` and `CookieBanner` found only a comment in the AI actor's
click tool
([`chrome/common/actor.mojom` L47](https://github.com/chromium/chromium/blob/d6ac0cfd7653eef9a5b185f4b3a51640ab37d1b5/chrome/common/actor.mojom#L47)).
For WebKit the same search returned nothing, and GitHub code search may not
index that repository fully. The Safari app itself is not public source. A
[9to5Mac report](https://9to5mac.com/2026/11/11/ios-27-3-adds-new-setting-to-bypass-website-cookie-popups-eventually/)
says iOS 27.3 beta adds a Global Privacy Control setting to Safari; that is
a signal sites may honour, not a banner answerer.

## Pages detecting cookie banner answerers

Read, FingerprintJS `getDomBlockers`
([`src/sources/dom_blockers.ts`](https://github.com/fingerprintjs/fingerprintjs/blob/7a738d0e9920c7431b34aff24b345a21f9054855/src/sources/dom_blockers.ts#L326)):
it runs only on WebKit and Android browsers (L326-329). It inserts bait
elements for selectors taken from filter lists, `easyListCookie` and
`iDontCareAboutCookies` among them (L138, L212), and counts a selector as
blocked when its element has no `offsetParent` (L362). A list counts as
active when more than 60% of its selectors are blocked. This sees
`display: none` from any source, user-origin sheets included.

Searched with no result naming autoconsent: GitHub code search for
`autoconsent-prehide` and `autoconsent-css-rules` (hits only in autoconsent
hosts), CreepJS and FingerprintJS for `autoconsent`, and the issue trackers
of autoconsent, Ghostery and Consent-O-Matic for `fingerprint`, `detect` and
`prehide`.

**Inferred:** autoconsent's prehide uses `opacity: 0`, which keeps
`offsetParent`, so this check misses it. A page could instead read
`getComputedStyle(bait).opacity` for a selector from autoconsent's public
rules during the first 2 s. The `hide` step defaults to `display: none`,
which the `offsetParent` check would catch for a matching bait.

## The prehide element and CSP in WebKit

Read:

- `InlineStyleSheetOwner::createSheet` asks
  `ContentSecurityPolicy::allowInlineStyle` and makes no sheet when refused
  ([`InlineStyleSheetOwner.cpp` L151-155](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/dom/InlineStyleSheetOwner.cpp#L151)).
- `allowInlineStyle` does not look at which world created the element. It
  allows a user-agent shadow tree, a plugin document, and an override flag
  whose callers I did not trace
  ([`ContentSecurityPolicy.cpp` L533-551](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/page/csp/ContentSecurityPolicy.cpp#L533)).
- A violation queues a `securitypolicyviolation` event on the element or
  document and a report; the first 40 characters go in the sample when the
  policy has `'report-sample'` (L943, L1010-1015).
- User style sheets are parsed from their text in
  `createExtensionsStyleSheet`, with no CSP call
  ([`ExtensionStyleSheets.cpp` L66-72](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/dom/ExtensionStyleSheets.cpp#L66)).

**Inferred:** on a page whose `style-src` needs a nonce or hash, the prehide
element hides nothing, and inserting or filling it can fire a violation event
the page sees and send a report to the site, with the start of the selector
list as sample. This matches what PR #1191 saw in an extension. Not tested in
WebKit.

## What this means for a WKWebView host

1. No host found hides autoconsent's prehide from the page. DuckDuckGo on
   every platform, Ghostery and browserless keep the `style` element with
   `enablePrehide: true` and 2 s. Option (a) goes further than any of them,
   option (b) differs from all of them. Neither has an upstream example.
2. Sheets the page cannot list do exist in shipping hosts, but for
   filter-list hiding, not for prehide: Brave desktop (Blink user origin) and
   Ghostery's ad blocker (`insertCSS` with origin USER). Brave's own
   WKWebView app uses `adoptedStyleSheets`, which pages can see. Firefox used
   an inline style and then dropped hiding.
3. A user sheet hides the sheet, not its effect. The prehide selectors are
   public, so a page can test a bait element's computed opacity in the first
   2 s; FingerprintJS already runs the bait test for cookie lists on WebKit.
   (a) removes the cheap signal (`#autoconsent-prehide` in the DOM and in
   `document.styleSheets`). Only (b) removes the prehide signal entirely.
4. On pages with a strict `style-src`, today's element does not hide and can
   report itself to the page and the site. A user sheet skips CSP, so (a)
   also makes the prehide work there; (b) has no element to report.
5. The prehide is the trace on every page, not the only trace. The `hide`
   and `stylesheet` steps keep `style#autoconsent-css-rules`, other steps
   change classes and inline styles, and the clicks are visible. Fixing the
   prehide alone leaves the cosmetic-rule element on pages where a cosmetic
   rule ran.
6. Firefox dropped hiding because a failing rule could hide a banner for
   5 to 20 s and lock the user out. Autoconsent caps the prehide at
   `prehideTimeout`. **Inferred:** a native sheet driven by messages needs
   its own native cap and removal on navigation, so a lost message cannot
   leave a banner invisible.
7. Autoconsent prehides only after the host answers `init`, in each frame
   separately. A page-scoped `_WKUserStyleSheet` reaches the main frame or all
   frames, not one subframe (see
   [`2026-11-21-insertcss-in-safari-and-chrome.md`](2026-11-21-insertcss-in-safari-and-chrome.md),
   points 1, 2 and 6), so per-frame prehides map to an all-frames sheet or to
   the main frame only.
8. The element is an author sheet: a page `!important` rule that wins the
   cascade, or an inline `!important`, beats the prehide. A sheet at
   `_WKUserStyleUserLevel` beats author `!important` rules. **Inferred:**
   (a) at user level hides more reliably than today, a small behaviour change.
9. Ghostery's XML bug shows the element also lands in non-HTML documents. A
   user sheet does not change the document. If the element stays, skip
   documents whose `contentType` is not `text/html`, as Ghostery does.
