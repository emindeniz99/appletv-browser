# insertCSS and removeCSS in Safari, Chrome and Firefox

Read on 2026-11-21 from public source only. Nothing was built or run.
Versions: WebKit `main` at
[`944f9ff6726d`](https://github.com/WebKit/WebKit/tree/944f9ff6726d4f2cb71e39324837b48d5adc947c)
(2026-11-21), Chromium `main` at
[`4ce56fc34f48`](https://github.com/chromium/chromium/tree/4ce56fc34f48049c580b99d74284c6793b1d292a)
(GitHub mirror of chromium/src, 2026-11-21), Firefox `main` at
[`b8cbe7118bdf`](https://github.com/mozilla-firefox/firefox/tree/b8cbe7118bdf7af47a632105e49472221b9efb32),
wBlock `main` at
[`d9b88f09b73b`](https://github.com/0xCUB3/wBlock/tree/d9b88f09b73b6c2f9509b46dabcb0c8b6f5254c8),
and WebKit Bugzilla. **Read** marks what the source says. **Inferred** marks a
conclusion drawn from it that nothing here tested. Line numbers were counted
by a fetch tool and can be off by a few lines; the function name is the
reliable anchor.

Short links used below: `WK/` is
`https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/`,
`CR/` is
`https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/`.

## Safari (WebKit web extension support)

The path of one `scripting.insertCSS` call, as read:

1. The web process parses the details
   ([`WebExtensionAPIScriptingCocoa.mm`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/WebProcess/Extensions/API/Cocoa/WebExtensionAPIScriptingCocoa.mm#L300)).
2. The UI process runs `WebExtensionContext::scriptingInsertCSS`
   ([`WebExtensionContextAPIScriptingCocoa.mm` ~L162](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/Extensions/Cocoa/API/WebExtensionContextAPIScriptingCocoa.mm#L162)).
3. `injectStyleSheets` builds an `API::UserStyleSheet` bound to the tab's
   `WebPageProxy` and adds it to that page's user content controller
   ([`WebExtensionDynamicScriptsCocoa.mm` ~L153](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/Extensions/Cocoa/WebExtensionDynamicScriptsCocoa.mm#L153)).
4. The web process sees a page ID on the sheet and calls
   `Page::injectUserStyleSheet`, which appends the sheet to each current
   document's `ExtensionStyleSheets` as a "page-specific" sheet
   ([`WebUserContentController.cpp` ~L576](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/WebProcess/UserContent/WebUserContentController.cpp#L576)).

### a. The sheet `insertCSS` builds

Read, `injectStyleSheets` (~L158) and `getSourcePairsForParameters` in
[`WebExtensionDynamicScripts.cpp` ~L41-64](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/Extensions/WebExtensionDynamicScripts.cpp#L41):

| `WebCore::UserStyleSheet` field | Value |
|---|---|
| source | the `css` string, or each file's text (localized) |
| url | empty `URL { }` for `css`; `{ extension base URL, path }` for `files` |
| allowlist / blocklist | `{ }` / `{ }` (no patterns) |
| injectedFrames | from the target, see b |
| matchParentFrame | `Never` |
| level | `parameters.styleLevel` (default `Author`) |
| pageID | `std::nullopt` in the struct; filled in per process when sent, see g |
| persistsAcrossDocuments | not passed, so `false` (default in [`UserStyleSheet.h` ~L46](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/page/UserStyleSheet.h#L46)) |

The `API::UserStyleSheet` wrapper gets the extension's content-script world
and `page.ptr()`, the tab's `WebPageProxy`. The sheet is also appended to the
context's `m_dynamicallyInjectedUserStyleSheets` list (~L163).

Permission: only the tab's URL is checked, through
`requestPermissionToAccessURLs({ tab->url() }, ...)` (~L171). No per-frame
check was found. **Inferred:** with all frames, CSS reaches cross-origin
subframes whose hosts the extension was never granted.

### b. `frameIds`, `allFrames`, `documentIds`

Read, web process parser (`WebExtensionAPIScriptingCocoa.mm` ~L307-375):

- No `allFrames`, no `frameIds`, no `documentIds`: `frameIdentifiers` is set
  to the main frame (~L374).
- `allFrames: true`: `frameIdentifiers` stays unset.
- `frameIds`: each id is validated and stored.
- `documentIds`: stored in `documentIdentifiers`; `frameIdentifiers` stays
  unset.
- `allFrames` with `frameIds`, `allFrames` with `documentIds`, and `frameIds`
  with `documentIds` are errors (~L323, ~L328, ~L333).

Read, UI process (`WebExtensionContextAPIScriptingCocoa.mm` ~L183-184, the same
in `removeCSS` ~L216-217 and in `tabs.insertCSS`/`removeCSS` in
[`WebExtensionContextAPITabsCocoa.mm` ~L810, ~L839](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/Extensions/Cocoa/API/WebExtensionContextAPITabsCocoa.mm#L810)):

```
// FIXME: <https://webkit.org/b/262491> There is currently no way to inject CSS in specific frames based on ID's.
auto injectedFrames = parameters.frameIdentifiers ? ...InjectInTopFrameOnly : ...InjectInAllFrames;
```

(The second line is shortened; the enum is
`WebCore::UserContentInjectedFrames`.)

`documentIdentifiers` is never read in the CSS paths.
[Bug 262491](https://bugs.webkit.org/show_bug.cgi?id=262491) ("Extensions
cannot target specific frames for CSS injections") is NEW, filed 2023-10-02.

**Inferred** from those two pieces:

- `frameIds: [subframeId]` puts the CSS in the **top frame**, not the
  subframe, and returns no error.
- `documentIds: [id]` puts the CSS in **all frames**.
- `allFrames: true` reaches the documents that exist at the call. A frame
  that loads later does not get it, because a page-specific sheet lives in
  each document and is not re-applied (`persistsAcrossDocuments` is false).
- With no patterns and `matchParentFrame: Never`, the sheet matches
  every document, about:blank and srcdoc frames included.

### c. How `removeCSS` finds sheets

Read, `userStyleSheetMatchesContent` and `removeStyleSheets`
(`WebExtensionDynamicScriptsCocoa.mm` ~L63, ~L167): a stored sheet matches
when its **source text** and its **injectedFrames** equal the request. The tab
or page, the level (`origin`), the URL and the world are not compared. Every
matching stored sheet is removed, each through
`removeUserStyleSheet` on the current tab's controller. `removeCSS` skips the
permission check on purpose (comment near ~L836 in the tabs file).

Read, web process: `Page::removeInjectedUserStyleSheet` calls
`ExtensionStyleSheets::removePageSpecificUserStyleSheet` on each current
document, and that matches **by URL only**, first match
([`ExtensionStyleSheets.cpp` ~L209-217](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/dom/ExtensionStyleSheets.cpp#L209)):

```
return styleSheet.url() == userStyleSheet.url();
```

While the page-wide pending list (see i) is non-empty,
`removeInjectedUserStyleSheet` removes the first pending entry with that URL
and returns without touching documents.

**Inferred:** every sheet inserted with `css` has the same empty URL. Removing
one of them removes whichever empty-URL sheet a document holds first, which
can be a different sheet. A `removeCSS` in one tab can also match a stored
sheet from another tab, since the page is not compared.

### d. When inserted sheets are dropped

Read, in
[`WebExtensionContextCocoa.mm`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/Extensions/Cocoa/WebExtensionContextCocoa.mm):

- `didCommitLoadForFrame`: on a **main-frame commit** in a known tab, every
  sheet in `m_dynamicallyInjectedUserStyleSheets` whose `page()` is this page
  is removed from the page's controller and from the list. It does not
  compare the old and new URL or site.
- The web process sends `DidCommitLoadForFrame` from
  `WebExtensionControllerProxy::didCommitLoadForFrame`; it has no
  same-document handler
  ([`WebExtensionControllerProxyCocoa.mm`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/WebProcess/Extensions/Cocoa/WebExtensionControllerProxyCocoa.mm)).
  **Inferred:** fragment and `pushState` navigations keep the CSS; reloads
  and new documents drop it.
- `FrameLoader::commitProvisionalLoad` dispatches a commit for a
  back-forward cache restore too (`dispatchDidCommitLoad(BackForwardCacheCommitData ...)`),
  and it puts the outgoing page in the cache before committing the new one
  ([`FrameLoader.cpp`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/loader/FrameLoader.cpp)).
- `unload()`: `m_dynamicallyInjectedUserStyleSheets.clear()`. No per-sheet
  `removeUserStyleSheet` was found there.
- `didCloseTab`: calls `removeInjectedContent(tab)`, which handles the
  activeTab content; nothing for inserted sheets was found. **Inferred:**
  the list keeps entries with a dead page pointer until unload.
- Process swap: no code specific to it. Cleanup is driven by commits.
- Back-forward cache: nothing in the extension code.

What happens to the documents, **inferred** from d and i:

1. A → B in the same process: A goes into the cache first, then B commits,
   then the removal runs over B's documents. A's cached document keeps its
   sheets.
2. Back to A: A is restored with its sheets. Its commit removes the sheets
   inserted into B. That removal matches by URL (c), so for each B sheet with
   an empty URL, A loses one of its own `css` sheets.
3. Cross-site A → B: A stays in the old process. The removal message goes to
   every process, and the old process's copy carries the old page ID.
   Whether A's document is still in the frame tree when it arrives depends on
   IPC timing. Not determined from source.

### e. `origin` / `cssOrigin`

Read: `scripting` reads `origin`, `tabs` reads `cssOrigin`; both lowercase
the value and accept `user` or `author` (`parseStyleLevel` ~L275-287 in the
web process scripting file; `parseScriptOptions` in
[`WebExtensionAPITabsCocoa.mm`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/WebProcess/Extensions/API/Cocoa/WebExtensionAPITabsCocoa.mm)).
Default: `styleLevel` is `WebCore::UserStyleLevel::Author` in
[`WebExtensionScriptInjectionParameters.h` ~L53](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/Shared/Extensions/WebExtensionScriptInjectionParameters.h#L53).
In WebCore a `User` level makes a user style sheet, anything else an author
one (`createExtensionsStyleSheet`, `ExtensionStyleSheets.cpp` ~L66-74).
`tabs.insertCSS` ignores `matchAboutBlank` and `runAt`.

### f. Manifest content script CSS

Read, `populateContentScriptPropertiesIfNeeded` in
[`WebExtension.cpp`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/Extensions/WebExtension.cpp):
`css` → `styleSheetPaths`; `all_frames` → `injectsIntoAllFrames` (default
false); `match_origin_as_fallback` → `ForOpaqueOrigins` (wins over the next);
`match_about_blank` → `ForAboutBlank`; `css_origin` → `styleLevel` (default
author). `include_globs` / `exclude_globs` are stored as strings, and the
match functions carry "FIXME: Add support for include globs" (and exclude).
I found no code that applies globs, to CSS or to JS.

Read, the core `addInjectedContent` overload in
[`WebExtensionContext.cpp`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/Extensions/WebExtensionContext.cpp):
each CSS file becomes a `UserStyleSheet` with URL `{ base URL, path }`,
allowlist = the `matches` patterns as strings, narrowed to the granted hosts,
blocklist = `exclude_matches` plus revoked patterns, `injectedFrames` from
`all_frames`, `matchParentFrame` and `level` from the manifest, the
content-script world (or the page world for `world: "MAIN"`), and page
`nullptr`. These go into every user content controller (private ones only
with private access). For an activeTab grant the page is the tab and
`persistsAcrossDocuments` is true.

`<all_urls>` is expanded by `WebExtensionMatchPattern::expandedStrings` to
`http://*/*`, `https://*/*`, `webkit-extension://*/*` and any custom schemes;
`file://` only with an option.

Per document, `ExtensionStyleSheets::shouldInjectStyleSheet` (~L146-170)
rejects a top-frame-only sheet in a document with an owner element, takes
the document's URL, substitutes the parent document's URL for about:, blob:
and data: (`ForOpaqueOrigins`) or for about:blank only (`ForAboutBlank`), then
runs `UserContentURLPattern::matchesPatterns`.

### g. Private API

Read,
[`WKUserContentControllerPrivate.h` ~L48-52](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/API/Cocoa/WKUserContentControllerPrivate.h#L48):

| Selector | Availability |
|---|---|
| `_userStyleSheets` (property) | macOS 10.12, iOS 10.0 |
| `_addUserStyleSheet:` | macOS 10.12, iOS 10.0 |
| `_removeUserStyleSheet:` | macOS 10.12, iOS 10.0 |
| `_removeAllUserStyleSheets` | macOS 10.12, iOS 10.0 |
| `_removeAllUserStyleSheetsAssociatedWithContentWorld:` (`WKContentWorld *`) | macOS 11.0, iOS 14.0 |

There is no `...AssociatedWithUserContentWorld:` variant.

Read,
[`_WKUserStyleSheet.h` ~L49-51](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/API/Cocoa/_WKUserStyleSheet.h#L49)
has two initializers and the enum
`_WKUserStyleLevel { _WKUserStyleUserLevel, _WKUserStyleAuthorLevel }`:

- `initWithSource:forMainFrameOnly:`: no URL, no patterns, level **User**,
  page world, not page-scoped.
- `initWithSource:forWKWebView:forMainFrameOnly:includeMatchPatternStrings:excludeMatchPatternStrings:baseURL:level:contentWorld:`
  (macOS 11.0, iOS 14.0): source, `baseURL` as the sheet URL, the two
  pattern arrays as allowlist and blocklist, `matchParentFrame: Never`,
  `pageID: nullopt`, no `persistsAcrossDocuments` (so false). World is
  `contentWorld` or the page world. Page is `webView ? [webView _page] : nullptr`
  ([`_WKUserStyleSheet.mm` ~L54-59](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/API/Cocoa/_WKUserStyleSheet.mm#L54)).

What `forWKWebView:` does, read:

- `API::UserStyleSheet` stores a weak `WebPageProxy` pointer and sets
  `m_isPageScoped = !!page`
  ([`APIUserStyleSheet.cpp` ~L33-39](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/API/APIUserStyleSheet.cpp#L33)).
  No page ID is stored.
- The page ID is computed each time the sheet is sent to a process:
  `pageID = page->webPageIDInProcess(process)` in `dataFromUserStyleSheet`
  ([`WebUserContentControllerProxy.cpp` ~L142-151](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/UIProcess/UserContent/WebUserContentControllerProxy.cpp#L142)).
  That happens on `addUserStyleSheet` (to every known process) and in
  `parametersForProcess` (for a process that joins later; orphaned
  page-scoped sheets are skipped).
- `WebPageProxy::webPageIDInProcess` returns the ID of a remote page in that
  process if there is one, otherwise `m_webPageID`, the main-frame process's
  page ID (`WebPageProxy.cpp`, near the end of the file).
- `m_webPageID` changes on a cross-site process swap: `ProvisionalPageProxy`
  takes a suspended page's ID or `PageIdentifier::generate()`, and
  `swapToProvisionalPage` copies it into `m_webPageID`.
  `creationParameters` for the new process includes
  `m_userContentController->parametersForProcess(process)`.

**Inferred:** each process gets the page ID that was current when the sheet
was sent there. A page-scoped sheet sent to a new process during provisional
page creation carries the old ID, so it does not attach to the new page. For
`insertCSS`-style sheets that does not matter, because they never follow a
navigation anyway (`persistsAcrossDocuments` is false).

Removal paths in the web process
([`WebUserContentController.cpp`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebKit/WebProcess/UserContent/WebUserContentController.cpp)),
read:

- `_removeUserStyleSheet:` → `removeUserStyleSheetInternal` (~L619-648),
  which calls `page->removeInjectedUserStyleSheet` for a page-scoped sheet.
- `_removeAllUserStyleSheetsAssociatedWithContentWorld:` sends
  `RemoveAllUserStyleSheets` for that world. Its handler,
  `removeAllUserStyleSheets` (~L283-299), drops the stored copies but does
  **not** call `removeInjectedUserStyleSheet`. **Inferred:** a page-scoped
  sheet removed that way stays in the documents it was injected into. I did
  not trace which message `_removeAllUserStyleSheets` sends.

### h. URL matching

Read,
[`UserContentURLPattern.cpp`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/page/UserContentURLPattern.cpp#L121)
and
[`UserContentURLPattern.h` ~L59-79](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/page/UserContentURLPattern.h#L59):

- Empty allowlist means every URL; a blocklist hit always excludes.
- An invalid pattern never matches (`matches` returns false when
  `!isValid()`).
- `<all_urls>` has no special case here; `parse` needs `://`, so it is
  invalid at this layer. WebKit's extension layer expands it first (f).
- A port in the host is rejected (`Error::InvalidHost`). Ports are never
  compared.
- Scheme `*` means the HTTP family only.
- `matchesPath(url.path())`: **path only, no query, no fragment.**
- The URL is each document's own URL, with the parent substitution in f.
  `initWithSource:forWKWebView:...` always passes `Never`, so with include
  patterns about:blank and srcdoc frames do not match; with no patterns,
  everything matches.

### i. Which documents restyle

Read:

- Page-scoped add: `Page::injectUserStyleSheet`
  ([`Page.cpp`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/page/Page.cpp)).
  If the main frame shows the initial empty document, the sheet waits in
  `m_userStyleSheetsPendingInjection` until
  `mainFrameDidChangeToNonInitialEmptyDocument`. Otherwise top-frame-only
  goes to the main document, all-frames to `forEachDocument`. Patterns are
  checked later, when each document rebuilds its injected-sheet cache.
- Non-scoped add or remove:
  `invalidateInjectedStyleSheetCacheInAllFramesInAllPages` → each page in
  `UserContentProvider::m_pages` → `Page::invalidateInjectedStyleSheetCacheInAllFrames`
  → `forEachDocument`.
- `forEachDocument` walks the main frame's tree with `traverseNext()` and
  skips remote frames. No user-style-sheet code walks the back-forward cache.
- Restore: `CachedPage::restore` calls `setNeedsRecalcStyleInAllFrames`
  (`didChangeStyleSheetEnvironment`); `CachedFrameBase::restore` resumes the
  document. Neither calls `invalidateInjectedStyleSheetCache`
  ([`CachedPage.cpp`](https://github.com/WebKit/WebKit/blob/944f9ff6726d4f2cb71e39324837b48d5adc947c/Source/WebCore/history/CachedPage.cpp)).

**Inferred:** a cached document keeps the page-specific sheets it had. If the
set of non-scoped sheets changed while it was cached, the restored document
may keep a stale cache until something else invalidates it. I did not check
whether `Document::resume` invalidates it.

## Chrome (Chromium)

### a. Origin

Read: `ConvertStyleOriginToCSSOrigin` starts at `kAuthor`, and an unset
origin stays `kAuthor`
([`scripting_api.cc` ~L60-74](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/extensions/browser/api/scripting/scripting_api.cc#L60)).
The renderer maps `kUser`/`kAuthor` to `blink::WebCssOrigin`
([`script_injection.cc`, `InjectOrRemoveCss` ~L375-428](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/extensions/renderer/script_injection.cc#L375)),
and `StyleEngine::InjectSheet` stores the sheet in the user or author list.
For `tabs.insertCSS`, `cssOrigin` "Defaults to author"
([`extension_types.json`](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/extensions/common/api/extension_types.json)).

### b. Lifetime

Read: the renderer calls `WebDocument::InsertStyleSheet` on the frame's
current document, which stores the sheet in that document's `StyleEngine`
([`web_document.cc`](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/third_party/blink/renderer/core/exported/web_document.cc)).
It passes `BackForwardCacheAware::kPossiblyDisallow`, which registers the
sticky feature `kInjectedStyleSheet`. In
[`back_forward_cache_impl.cc` ~L224-260](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/content/browser/back_forward_cache/back_forward_cache_impl.cc#L224)
that feature is in `GetInjectionWebSchedulerTrackedFeatures`, which
`GetAllowedFeatures` adds, so it does not block the cache. The
`CSSAllowed` test in
[`back_forward_cache_browsertest.cc`](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/chrome/browser/extensions/back_forward_cache_browsertest.cc)
expects a page with content-script CSS to be cached.

**Inferred:** the CSS belongs to one document. A navigation makes a new
document without it; same-document navigations keep it. A back-forward
restore brings back the same document with its sheets. Chrome's
[instant navigation post](https://developer.chrome.com/blog/extension-instantnav)
says extensions get no events about cached frames and that frame 0 means the
active page's outermost frame, so a `removeCSS` cannot reach a cached
document.

### c. removeCSS matching

Read: the key is
`GenerateInjectionKey(host_id, script_url, code)` =
`'F'` or `'C'` + extension id + `FastHash(file URL spec or code text)`
([`script_executor.cc`](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/extensions/browser/script_executor.cc)).
`removeCSS` builds the same key without loading the file and sends
`Operation::kRemove`. The renderer calls `RemoveInsertedStyleSheet(key, origin)`,
and `StyleEngine::RemoveInjectedSheet` removes the **last** sheet with that
key in that origin's list
([`style_engine.cc` ~L339-356](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/third_party/blink/renderer/core/css/style_engine.cc#L339)).
So a match needs the same extension, the same code or file, the same origin,
and the same target frames. Two equal inserts need two removes.

### d. Frames

Read, `CanAccessTarget` in
[`scripting_utils.cc` ~L331-395](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/extensions/browser/scripting_utils.cc#L331):

- No `frameIds` and no `documentIds`: the top frame.
- `allFrames`: scope `INCLUDE_SUB_FRAMES` from the top frame.
- `frameIds`: each is resolved in the tab; a missing one fails with
  "No frame with id * in tab with id *". `documentIds` likewise.
- `allFrames` with either, or both lists together, are errors.
- Host permission is checked for every collected frame. With `allFrames`
  the call fails if the top frame is not accessible.

Read, `ScriptExecutor` (`MaybeAddSubFrame`, ~L185-235): subframes are
collected at call time; non-live frames, error documents, inner WebContents
and **subframes without permission are skipped silently**. `insertCSS` and
`removeCSS` pass `MatchOriginAsFallbackBehavior::kAlways` and
`kDocumentStart`. `OnCSSInserted` reports an error only when there is exactly
one frame result.

**Inferred:** `frameIds: [subframeId]` injects into exactly that frame; frames
added later get nothing.

### e. Manifest content script CSS

Read, `UserScriptSet::GetInjectionForScript`
([`user_script_set.cc`](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/extensions/renderer/user_script_set.cc)):
CSS is injected per frame at document start, also for CSS-only entries. The
URL is the effective document URL per `match_origin_as_fallback`.
`UserScript::MatchesDocument` rejects subframes unless `all_frames`;
`MatchesURL` applies `exclude_matches` and `exclude_globs` first, then needs
`matches` and `include_globs`
([`user_script.cc`](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/extensions/common/user_script.cc)).
Globs match the full spec, query included. Match patterns compare the path
plus query (`PathForRequest`), compare the port, and accept `<all_urls>`
([`url_pattern.cc`](https://github.com/chromium/chromium/blob/4ce56fc34f48049c580b99d74284c6793b1d292a/extensions/common/url_pattern.cc)).

## Firefox

Read,
[`ExtensionContent.sys.mjs`](https://github.com/mozilla-firefox/firefox/blob/b8cbe7118bdf7af47a632105e49472221b9efb32/toolkit/components/extensions/ExtensionContent.sys.mjs):
`cssOrigin` "user" → `USER_SHEET`, anything else → `AUTHOR_SHEET`; MDN
documents AUTHOR as the default. Sheets go in with `windowUtils.addSheet` on
the window and are removed when the content-script context closes on
`inner-window-destroyed`; the context is described as aware of bfcache
transitions. `removeCSS` removes a file by its URL and inline code by the
`data:` URI built from the same text (SHA-1 cache key), with the same sheet
type. **Inferred:** one document, kept across bfcache.

## What wBlock shows about Safari

Read,
[`extension-src/background.js`](https://github.com/0xCUB3/wBlock/blob/d9b88f09b73b6c2f9509b46dabcb0c8b6f5254c8/extension-src/background.js#L137)
(~L137-170): wBlock calls `browser.scripting.insertCSS` with
`{ tabId, frameIds: [frameId] }`, `origin: 'USER'` and its CSS in chunks, and
adds a last chunk `:root { --wblock-frame-styles: 1 !important; }`. The
comment says WebKit drops inserted sheets "when a page leaves through a
cross-site commit", so a bfcache restore comes back unstyled. It never calls
`removeCSS`.

Read,
[`extension-src/content.js`](https://github.com/0xCUB3/wBlock/blob/d9b88f09b73b6c2f9509b46dabcb0c8b6f5254c8/extension-src/content.js#L221)
(~L221-245): on `pageshow` with `event.persisted`, it reads the custom
property from `getComputedStyle(document.documentElement)`. If it is empty it
sends `wblock:restoreFrameStyles`, with retries at 250, 1000 and 3000 ms. The
background re-inserts into `sender.frameId` after checking the URL (top
frame only; a comment says subframes cannot be checked).

What it shows: in shipping Safari, `insertCSS` CSS does not reliably survive
a back-forward restore, so the author had to detect the loss and re-insert.
**Inferred**, from the WebKit source above:

- wBlock's `frameIds: [frameId]` for a subframe lands in the top frame (b).
- The restore commit removes the sheets inserted into the page being left,
  and that removal matches by URL (c, d). All of wBlock's chunks are `css`
  with an empty URL, so the restored page can lose its own chunks. If fewer
  sheets are removed than the page holds, the first chunks go and the marker
  (last) stays, and the check would not notice.

WebKit bugs found (Bugzilla REST over the WebKit Extensions component and
quicksearch for `insertCSS`, `removeCSS` and style sheet terms): none about
`insertCSS` surviving or not surviving a navigation, reload, process swap or
back-forward restore. Related ones:
[262491](https://bugs.webkit.org/show_bug.cgi?id=262491) (frame targeting,
NEW),
[296702](https://bugs.webkit.org/show_bug.cgi?id=296702) (about:blank and
srcdoc for `executeScript`, duplicate of 263817),
[292378](https://bugs.webkit.org/show_bug.cgi?id=292378) (content scripts stop
receiving messages after back/forward navigation, FIXED),
[270413](https://bugs.webkit.org/show_bug.cgi?id=270413) (close message ports
when a page enters the back-forward cache, NEW),
[331606](https://bugs.webkit.org/show_bug.cgi?id=331606) (insert CSS from a
content script, NEW, 2026-11-14).

## What this means for a WKWebView host

1. A page-scoped `_WKUserStyleSheet` (`forWKWebView:`) per `insertCSS` call
   gives Chrome's lifetime for free: it lands in the documents that exist now
   and never in a later document.
2. Give every sheet a unique `baseURL`, for example the extension's base URL
   plus a unique fragment. WebCore removes page-specific sheets by URL only,
   so two sheets with the same URL (every empty one) remove each other. The
   cost: the URL is also the CSS parser's base, so relative `url()` in inline
   CSS resolves against it, while Chrome resolves it against the page.
3. Keep the host's own registry keyed like Chrome: extension, tab, document,
   target frames, origin, and file URL or code hash. `removeCSS` removes the
   most recent matching entry, one per call. Do not copy WebKit's
   source-and-frames-only match.
4. Remove with `_removeUserStyleSheet:` one sheet at a time. The
   remove-all calls leave page-scoped copies in the documents.
5. On a main-frame commit, removing the old document's sheets frees the
   controller entry. With unique URLs it touches neither the new document nor
   a cached one, so a back-forward restore should come back styled, as in
   Chrome. The catch: once the sheet object is gone, a later `removeCSS` on
   the restored document has nothing to remove. Keeping the entries for
   documents that may sit in the cache avoids that, at the cost of controller
   entries the host must expire itself. The cross-site case (d.3) is not
   settled by source: test A → cross-site B → back, and re-insert on
   `pageshow` with `persisted` if A comes back bare.
6. `frameIds` naming one subframe cannot be expressed with
   `_WKUserStyleSheet`, which offers only main frame or all frames. Options:
   main frame only (WebKit's behaviour), all frames plus an include pattern
   for that frame's URL (path-only match, no port, so same-URL siblings match
   too), or the current constructed-sheet path for that one frame.
7. Check host permission per target frame, as Chrome does. An all-frames
   sheet cannot skip a frame by itself; include patterns can stand in, but
   they drop about:blank and srcdoc frames because this initializer always
   uses `matchParentFrame: Never`.
8. Default `origin` to AUTHOR (`_WKUserStyleAuthorLevel`); map USER to
   `_WKUserStyleUserLevel`. All three browsers agree on the default.
9. Do not insert while the main frame shows the initial empty document: the
   sheet waits and lands in the next real document.
10. On tab close or extension unload, remove the host's sheets itself.
    WebKit's own unload only clears its list.

## Measured afterwards

The same day, in the tvOS 27.2 simulator, with a probe app that loads
WebKit as the browser does
([`2026-11-21-extension-css-probe`](2026-11-21-extension-css-probe/),
`results.log` beside it). It settles some of the inferences above:

- A page-scoped sheet **ignores its match patterns**: an all-frames sheet
  with `*://127.0.0.1/*` also styled a frame on `localhost`. So patterns
  cannot stand in for per-frame permission checks (point 7), nor pick one
  subframe (point 6, second option).
- `_removeAllUserStyleSheets` left a page-scoped sheet in the documents and
  emptied the controller's list, so a later `_removeUserStyleSheet:` could
  not take it out (point 4, and g).
- Removing the old page's sheet when the next page commits, as Safari does:
  a page of the same site restored from the back-forward cache came back
  styled, one of another site came back bare (d.3, point 5). Without the
  removal both came back styled.
- A frame added after the call, a reload and the next document got nothing.
- WebKit's patterns: the path without the query (`/top` took
  `/top?skip=1`, and an exclusion `/top?skip=1*` excluded nothing),
  `<all_urls>` and a port make a pattern that matches nothing (h).
