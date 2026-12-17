# Pop-up windows with `window.opener`

Date: 2026-12-17. Sources read: WebKit `main` at `6e96488de574`, Firefox for
iOS `main` at `7c959d7d43da` (MPL-2.0), DuckDuckGo's `apple-browsers` `main`
at `5e49e9568d3f` (Apache-2.0), Chromium's
`ios/web/web_state/ui/crw_wk_ui_handler.mm` (BSD) and Brave's override of it
(MPL-2.0). Ideas only; no code taken. The WebKit on tvOS 27.2 is older than
`main`, so the line numbers below are `main`'s.

## Question

"Sign in with …" buttons and payment pages open a window with `window.open`.
The page in the window hands the result back with
`window.opener.postMessage` and then calls `window.close()`; the opener
watches `window.closed`. Until this change the UI delegate's
`webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:`
returned nil and opened the address as a tab of its own, so `window.open`
returned null, the window had no `window.opener`, and such a sign-in stalled
or reported a blocked pop-up. What must the browser return, and how do other
WebKit browsers do it?

## What WebKit requires

- **The configuration.** `WebPageProxy::createNewPage` copies the opener's
  configuration and, unless the window is `noopener`, sets the opener as its
  related page (`_relatedWebView`). `UIDelegate.mm`'s `createNewPage` raises
  `NSInternalInconsistencyException` ("Returned WKWebView was not created with
  the given configuration") when the returned view's related view (or, with
  site isolation, its opener frame) is not that opener.
- **Same process pool and data store.** `WKWebView`'s
  `_initializeWithConfiguration` raises `NSInvalidArgumentException` when a
  related view's configuration names another process pool or another
  website data store. A private tab's window therefore stays in the private
  store, and a profile's in that profile's.
- **What the copy shares.** `copyWithZone:` is a shallow copy: the process
  pool, the user content controller, the preferences, the data store and the
  URL scheme handlers are the opener's own objects. Changing the preferences
  changes the opener's; the user content controller carries the opener's
  scripts and message handlers, so the window's messages would reach the
  opener's handlers. `setURLSchemeHandler:forURLScheme:` raises when the
  scheme already has a handler, which the copy always has.
- **Replacing the user content controller is allowed.** It is a plain
  setter, and none of the checks above read it.
- **Synchronous.** The public method returns the view; an asynchronous form
  exists only as private API. The delegate must not load anything into the
  view: WebKit runs the window's navigation itself.
- **`webViewDidClose:`.** `window.close()` reaches it only when the page may
  close: a window a page opened, or a page whose history has one entry
  (`DOMWindow::close`). So a tab the user opened, still on its first page,
  can close itself too unless the browser checks.
- **`noopener`.** WebKit still asks for a view; the configuration then has no
  related view and the page gets no opener.

## How others do it

| Browser | View for a window | User content controller | `window.close()` | Pop-up rules |
| --- | --- | --- | --- | --- |
| Firefox for iOS | A tab made from the passed configuration (`addPopupForParentTab`), inserted after its parent and selected; tab address `about:blank` until it loads | A new one (`Tab.createWebview`: "inject scripts into a new content controller") | Closes the tab after 100 ms, any tab; prefers the parent when it was used last | `javaScriptCanOpenWindowsAutomatically` and a throttle |
| DuckDuckGo | A tab made at once from the passed configuration (`addURLRequest(nil, with:)`, no request: "the page gets stuck on about:blank" otherwise), marked `openedByPage` | A new one (`attachWebView`) | Closes the tab only when `openedByPage`; Back on its first page returns to the opener | Its own |
| Chromium iOS, Brave | A new web state from "exactly the same configuration" | Its own | Closes from a posted task, to avoid re-entering WebKit | Recent taps decide |
| tvOS browsers | None found that returns a view | | | |

## What we chose

Return a real view for a `window.open` that the pop-up rules let through
after a click (`PageWindow` in BrowserCore, `BrowserWebView.init(window:…)`):

1. The view is made from the passed configuration with a new
   `WKUserContentController`, as Firefox and DuckDuckGo do; the base scripts,
   handlers, block lists and add-ons go onto it as on any tab. The data store
   and scheme handlers stay as WebKit passed them. The shared preferences
   stay shared: everything the browser sets on them is app-wide.
2. It becomes a tab after its opener, shown at once, with opener kind
   `window` (`TabManager.newWindow`), and is returned before the tab loads
   anything.
3. `webViewDidClose:` closes only a tab whose web view WebKit asked for
   (DuckDuckGo's rule), on the next turn (Chromium's): on screen, its opener
   shows; behind another tab, it just closes.
4. The pop-up rules decide first and are unchanged. A `target=_blank` link
   or form keeps opening as a tab of its own, without an opener, as other
   browsers open those (`noopener`). A window This Site > Pop-ups > Allow lets
   through without a click stays an address that loads when its tab is shown.

Runner-up: return a view for every window, links and forms too (Firefox).
It would also carry a form's POST body into the window, which today becomes
a GET, but it gives every link tab a live web view at once and changes how
link tabs are opened. Not needed for sign-ins; left as a follow-up.

Rejected: an off-screen view that hands its page to a tab later. WebKit
returns the view once, and the opener link lives in the page, not the tab.

## Limits

- A sign-in that sets `Cross-Origin-Opener-Policy: same-origin` on its
  window, or whose opener sets it, still loses the opener: WebKit applies
  COOP inside one view as browsers do. Google's documentation asks sites to
  use `same-origin-allow-popups` for its pop-up sign-in.
- A window's tab whose web view an idle-tab rule or a memory warning frees
  loads its page again in a view of its own, without the opener. The opener
  keeps its view while the window is open (`TabOpeners.hasOpenWindow`).
- Not checked on a real sign-in: agents enter no credentials. Device
  checklist item 90 asks a person to try one on the TV.
