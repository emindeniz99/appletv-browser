# Choices of a load the page started still reach the page on screen

Status: fixed (3181e0d9)

Found on 2026-12-04 by the sweep that came with the fix of
[`rule-guard-names-pending-site`](2026-12-03-rule-guard-names-pending-site.md),
low. Read from the code; not run.

## What happens

As soon as a main-frame load is decided, the engine and the tab take the
address being loaded as "the page", while the old page stays on screen
until the new one commits. A page can start a load that never answers.
The fix of 2026-12-04 moved the page's own requests to the page on screen
(`ShownPage`). These places still read the address being loaded:

- **The engine's page** (`BrowserWebView.blockingPage`, set in
  `willLoadPage`). Until the new page commits it decides for the old
  page:
  - the block lists (`attachRuleLists`): a page that starts a load of a
    site where the user turned blocking off loads its own later requests
    unblocked until that load commits;
  - JavaScript and This Site's per-load choices (Strict Security,
    Referrer) for the frames the old page makes meanwhile
    (`allowsJavaScriptOn:` and `sitePreferencesFor:` with `blockingPage`
    for a subframe);
  - the page scripts set for the next page, which frames the old page
    makes meanwhile get too (`applyPageScripts`). Whether any of them acts
    in a frame of another site was not checked;
  - the HTTP sign-in rule's page host (`HTTPSignIn.decision`). The prompt
    names the host that asks and its answer goes only there, so this one
    gives a page nothing it could not get by loading that host.
- **Extensions' view of a tab** (`ExtensionHost.tabInfo`, `tabs.query`):
  the address is `WKWebView.url` and the title the old page's. An
  extension that may see the address being loaded gets the title of the
  page still on screen, which it may not see. Chrome keeps the committed
  address in `tab.url` and the other in `pendingUrl`.
- **The end of the old page's load** (`webViewDidFinishLoad`). If the next
  load was decided before this callback, the tab's address is already the
  next page's: the history gets the old page's title for the next page's
  address, the site icon of the next page is fetched, and the next site's
  zoom, Dark Pages and Use Reader Automatically reach the old page. Whether
  WebKit decides a load before the finish callback of the page that
  started it was not measured.

When this was filed, `scripts/lint/pending-page.allow` listed the zoom,
Dark Pages and Reader lines under this bug, and the engine's and the
extensions' reads were not of the shape that lint looked for.

## Suggested fix

The engine keeps both pages until the commit and takes the stricter choice
(blocking on, JavaScript off) for the old page's requests. Extensions get
the committed address and title. The load end takes the page on screen.
Each with a test page that starts a slow load first, as `/rule-guard`'s
`leave=1` does.

## Reproduced

Run on 2026-12-04 in the tvOS 27.2 simulator, with test page 12l
(`/pending-blocking`; docs/test-pages.md) and My Filters blocking its
target, blocking off for localhost:

- `PageIsolationTests/testAPageLeavingForASiteWithBlockingOffKeepsItsBlocking`
  failed on main: the page of 127.0.0.1, waiting for a load of localhost,
  got `a`, `a-fetch` and `a-frame` through, an image, a fetch and a new
  frame's fetch.
- `testAPageLeavingForASiteWithBlockingOnIsBlockedFromItsFirstRequest`
  failed on main the other way: a page of localhost, with blocking off,
  was blocked while it waited for a load of 127.0.0.1.

A probe app that drives a `WKWebView` the same two ways
([`research/2026-12-04-pending-load-blocking-probe`](../research/2026-12-04-pending-load-blocking-probe/results.log))
showed the same, and that the old page's new frame took the next page's
JavaScript (`js`).

## Fix

### 1. The block lists, JavaScript and per-load choices

Compared:

- **Before:** the lists came off or on as each main-frame navigation was
  decided. The page on screen then made its own requests under the next
  site's choice.
- **Both pages' lists until the commit (the suggestion above):** the
  stricter choice for the old page. But WebKit has one set of lists per
  web view, so the next page's own document request would be judged with
  the old page's lists. A site whose document a list blocks would not open
  from a page with blocking on, even after Allow This Website. Between
  WebKit's commit and the app's, the new page's first requests would also
  take the old choice.
- **`ignore-previous-rules` with `if-top-url` in every list:** WebKit
  matches by page, but every toggle recompiles every group, about 144,000
  rules and 12 s on the TV ([`engine.md`](../engine.md#blocking-on-this-site)).
- **A choice per navigation (chosen):** the lists stay on the web view, and
  each main-frame navigation's `WKWebpagePreferences` say whether they apply
  to its page (`_setContentRuleListsEnabled:exceptions:`, private, present
  in the tvOS 27.2 runtime), with the extensions' network rules as
  exceptions. The probe measured that WebKit judges every load by the
  document that makes it. The page on screen kept its own choice while
  the next one loaded (`policy-old`, `policy-reverse`). The next page had
  its own from its first subresource. Its own document request took its
  own choice too, so a blocked document of a site with blocking off opened
  (`policy-main`). Back from the back-forward cache, the page kept its
  choice (`policy-back`), and an exception list stayed on while the others
  were off (`policy-ext`). A WebKit without the method keeps the old way.

A frame's JavaScript and Referrer choice now come from the page on screen
(`BrowserWebView.committedURL`), not the page being loaded. The probe's
`js` shows a frame of the old page losing its JavaScript to the next
page's choice before, and keeping it after.

What it costs per request: nothing in the app, which decides once per
main-frame navigation. In WebKit, a page whose site has blocking off now
has the lists attached and switched off for it. A page of 500 images loaded
in a median 647 to 654 ms that way, 662 to 666 ms with no list and 648 to
667 ms with the list in use (30,000 rules, six loads each, in two rounds,
the local test server's own time dominating), so no difference beyond
noise. The second round is in the probe's `results.log`.

Left, each with its reason in `scripts/lint/pending-page.allow`: the next
document's add-on scripts (those that go into frames check the frame's own
address or are the same on every site; the rest are main frame only), the
HTTP sign-in rule (the loading page's own document must be able to ask;
the prompt names the host and the answer goes only there), and a WebKit
without the private method.

### 2. Extensions' view of a tab

- **Chrome** gives `url` as the last committed URL and `title` as that
  page's, both stripped unless the extension may see the committed
  address, and the address being loaded as `pendingUrl` (Chrome 79),
  stripped unless it may see that one
  ([tabs API](https://developer.chrome.com/docs/extensions/reference/api/tabs),
  `ExtensionTabUtil::ScrubTabForExtension` in Chromium).
- **WebKit's `WKWebExtensionTab`**, what Safari's extensions run on,
  defaults `url` to the web view's `URL` and `title` to its title, checks
  permission against that `url`, and has no pending URL unless the app
  gives one ([`url(for:)`](https://developer.apple.com/documentation/webkit/wkwebextensiontab/url(for:)),
  [`pendingURL(for:)`](https://developer.apple.com/documentation/webkit/wkwebextensiontab/pendingurl(for:)),
  `WebExtensionTab::parameters` in WebKit). While a load waits that is
  this bug's pair: the next address with the old page's title.

Chrome's is the right one and the app now gives it
(`ExtensionPermissions.tab`, tested in `ExtensionAccessTests`): the
committed address from `-[WKWebView _committedURL]`, which the probe saw
stay on the old page while the next loaded and follow `pushState`
(`policy-urls`). `tabs.query` by `url` matches the committed address too.

### 3. The end of the old page's load

Refuted for the history, the site icon, zoom and Dark Pages. With
`?early=1` the page starts the next load before its own load event: WebKit
then reports no finish for it at all (`policy-early`). When its load
finishes first, the finish comes before the next load is decided, and
`syncFromEngine` sets the tab's address from WebKit's, which stays the
page that finished until the next load starts. The delayed fit checks that
WebKit's address is still the one that finished.

Real for Use Reader Automatically: its second look, 1.5 s after the load,
read the tab's address, which by then may be a load the page started.
It reads the page on screen now (`committedPage`).

### The class

`lint:pending-page` now also fails on any read of the engine's
`blockingPage` and on an extension's tab view checked against the web
view's address. Run on main it finds every engine and extension line this
fix changed.
