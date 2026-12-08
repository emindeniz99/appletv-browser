# The toolbar names a site whose page is not on screen yet

Status: fixed (3dc0765d)

Found in the Webby audit
([`research/2026-12-07-webby-audit-core.md`](../research/2026-12-07-webby-audit-core.md),
finding 1). Seen in a tvOS 27.2 simulator.

## What happens

A page starts a load of another site. Until that site answers, the old page
stays on screen and keeps running, but the reading pill and the toolbar
already show the other site's name, with its lock when the address is
`https`. A load that hangs keeps the wrong name up until WebKit gives up.

In the simulator, `/race` from
[`core_probe_pages.py`](../research/2026-12-07-webby-audit/core_probe_pages.py)
on `127.0.0.1` sends itself to `localhost/hang`, which answers after 40 s.
Two seconds in, the page still reads "Waiting for localhost" and its title is
"Race", while the pill says "localhost, Not secure, Loading".

## Cause

`BrowserTab.webView(_:shouldStartLoad:kind:destination:)` sets `url` to the
target of every main-frame http(s) navigation as it starts
(`BrowserTab.swift:1875-1879`, from Webby), and `syncFromEngine` copies
`webView.url`, which names the load in progress (lines 1752-1756). The
toolbar and the pill show `tab.shownAddress`, which is that `url`
(`BrowserViewController.swift:3447-3465`).

The sign-in prompt is not affected: it names the origin the page's own
script reports (test page 8a, `/signin-race`).

## Fix

Show `committedPage` while a load the page started is pending, and the
target only for a load the browser started (`load(_:)`, a typed address, a
link the user clicked). A test should load a page that navigates itself to a
host that never answers and check the toolbar's host.

## Reproduced

On 2026-12-08 in the tvOS 27.2 simulator, with the app built from main
(`c804d1a7`): `PageIsolationTests/testThePageOnScreenKeepsItsNameWhileItsOwnLoadWaits`
opens `/pending-blocking?s=12` on `127.0.0.1`, which sends itself to
`localhost` 0.3 s after its load, and reads the toolbar once the page has
reported 2.7 s later. It failed: "the toolbar does not name the page on
screen: localhost, Not Secure".

## Fix

Compared:

- **Chromium** (`NavigationControllerImpl::GetVisibleEntry`) shows the
  address being loaded only for a load the browser started, and for one the
  page started only in a new tab nothing has touched; otherwise the last
  committed page. A link click is the page's (renderer-initiated) there.
- **This bug's suggestion** also named a link the user clicked at once. Here
  the browser's click is a script's `click()`, so WebKit reports the user's
  click and a page timer's `click()` alike (`RedirectGuard`'s note). The
  click script does read the link before the page's handlers run, but the
  page chooses where that link points, so naming it before it commits is
  the spoof again with one press of the user. Not taken: the pill shows the
  load's progress meanwhile.

Chosen, Chromium's rule (`ShownAddress` in BrowserCore, tested in
`ShownAddressTests`). The tab records what the browser asked WebKit for
(`load(_:)`, a new tab's page, a restored list, Back, Forward, Reload, a
step in Tab History) and judges each main-frame navigation in
`shouldStartLoad`: the browser's own load, or a server redirect of it
(`-[WKNavigationAction _isRedirect]`, private, checked by the bridge), sets
the tab's address at once; anything else leaves it on the page on screen
(`-[WKWebView _committedURL]`) until the commit. A page's load that replaces
the browser's takes the name away again. A clicked link reloaded without its
tracking parameters keeps the click's side: it is not the browser's.

Afterwards the same test passes, and after localhost's page commits the
toolbar names it.

### The class

The tab's `url` now names only what the toolbar may show, so every reader of
it (the toolbar, the pill, `hasSite`, Share, the history's title update)
follows the rule without a change of its own. `lint:pending-page` already
fails on a site's choice read for WebKit's address; it passes.
