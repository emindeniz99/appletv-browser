# Choices of a load the page started still reach the page on screen

Status: open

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

`scripts/lint/pending-page.allow` lists the zoom, Dark Pages and Reader
lines under this bug. The engine's and the extensions' reads are not of
the shape that lint looks for.

## Suggested fix

The engine keeps both pages until the commit and takes the stricter choice
(blocking on, JavaScript off) for the old page's requests. Extensions get
the committed address and title. The load end takes the page on screen.
Each with a test page that starts a slow load first, as `/rule-guard`'s
`leave=1` does.
