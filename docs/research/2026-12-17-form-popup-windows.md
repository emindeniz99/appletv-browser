# A form's POST in its own window

Date: 2026-12-17. Follows
[`2026-12-17-popup-windows.md`](2026-12-17-popup-windows.md), which gave a
page's `window.open` a real WebKit window and left links and forms as they
were. Sources read: WebKit `main`'s `HTMLFormElement.cpp` (`submit()` and
`parseFormRelAttributes`), a large payment provider's developer
documentation for its legacy HTML buttons, and the earlier note's reading of
Firefox for iOS, DuckDuckGo and Chromium iOS. Ideas only; no code taken.

## Question

A form with `target=_blank`, or with the name of a window that does not
exist yet, makes WebKit ask the UI delegate for a web view, as
`window.open` does. The browser returned nil for every request that was not
a `window.open` and opened the form's address in a tab of its own. That tab
loaded the address with a GET and no body, so a POST form's fields never
reached the server. Does a real flow depend on this, and if so, which
windows should get WebKit's view?

## The need is real, though not common

- **A payment provider's legacy cart button.** One of the largest payment
  providers still documents its HTML "Add to Cart" button as a form with
  `method="post"`, its checkout address as `action`, and a `target` that
  is a window name (the provider's own), which its table describes as a
  separate window or tab.
  The product is marked deprecated for new integrations, but the code is
  pasted into many small shops' pages and keeps working there. In this
  browser such a button opened the provider's address with a GET: the cart
  never got the item.
- **A window a script opened first already works.** Some sign-in and
  payment libraries open a blank named window with `window.open('', name)`
  and then submit a form into it. Since the real-window change the window
  exists, so WebKit loads the POST into it without asking the delegate.
  Only a form whose window does not exist yet went wrong.
- No sign-in flow found needs it: a provider's pop-up sign-in uses
  `window.open`, and a sign-in that posts back (`response_mode=form_post`,
  SAML's POST binding) posts inside the window it is already in.

So the need is one real, old payment pattern on small shops. The change is
small, so it is built.

## What WebKit does with a form's window

`HTMLFormElement::submit()` reads the form's `rel`:

- `noopener` or `noreferrer` suppresses the opener; `noreferrer` also sends
  no `Referer`.
- `target=_blank` without `rel=opener` suppresses the opener too, as the
  HTML standard now says for links and forms alike.
- A named target keeps the opener unless `rel` says otherwise.

WebKit applies all of this itself once the delegate returns a view made
from the configuration it passed: the configuration has no related view when
the opener is suppressed. It then loads the form's request, body included,
into that view. The browser has nothing to read or copy.

## Designs compared

| | A. Forms only | B. Every `target=_blank` navigation | C. Keep the tab, send the POST ourselves |
| --- | --- | --- | --- |
| Which windows get WebKit's view | `window.open` (as today) and form submissions | `window.open`, forms and links | `window.open` only |
| POST body | WebKit sends it | WebKit sends it | Copied from the navigation action's request; whether WebKit fills `httpBody` for every encoding (a multipart form with a file) is not checked |
| `rel`, `noopener`, referrer policy | WebKit's | WebKit's | Ours to reimplement |
| Per-site Pop-ups, the click check | Decide first, unchanged | Same | Same |
| Private tabs | The window stays in the opener's store (WebKit requires it) | Same | Same |
| TV memory | Same as today: a shown tab makes its view at once anyway | The opener of every link tab keeps its web view while that tab is open (`TabOpeners.hasOpenWindow`), unless links get a kind of their own | Same as today |
| What else changes | Nothing for links | Link tabs send a `Referer` they do not send today, and a page in one may close it | Nothing |
| Size | A navigation type in `PageWindow.opening` | That, plus the link path's tracking-parameter and history behaviour to re-check | A request copy, and the rules WebKit already has |

Firefox for iOS, DuckDuckGo and Chromium iOS do B: every window is WebKit's
view. B is where this browser may end up, but it changes how every link tab
opens for no gain a user would see: a link's address carries all it needs.
C reimplements WebKit and still has no opener for a named window.

**Chosen: A.** A form's window is a real window, as a `window.open` is.
Runner-up: B, if a site turns up that needs a link tab's opener
(`rel=opener`).

## Details of A

- The source of a window request is WebKit's navigation type: other is
  `window.open`, form submitted or resubmitted is a form, anything else a
  link (`PageWindow.Source`). A GET form gets the window too: one rule, and
  WebKit's `rel` handling applies to it as well.
- The pop-up rules decide first, unchanged: one window per click, This
  Site > Pop-ups > Block refuses it, and a form submitted with no click is
  refused.
- What still loses the body, as before: a form that Pop-ups > Allow lets
  through without a click (it stays an address that loads when its tab is
  shown, so a page cannot fill the TV's memory), Open Pop-ups in New Tabs
  off (the tab loads the address itself), and the rare case where no view
  could be made.
- The window's tab counts as its opener's window (`TabOpeners.Kind.window`)
  whether or not WebKit gave it an opener: the browser cannot see which, and
  a named target or `rel=opener` needs the opener's page kept.

## Checked

`PopupFormTests` in the tvOS 27.2 simulator, on test page `/popup-form`:
the window's request is a POST with the form's body for `_blank`,
`rel=opener`, a named target and `rel=noreferrer`; `window.opener` is there
for `rel=opener` and the named target only; `rel=noreferrer` sends no
`Referer`. WebKit on tvOS 27.2 follows the `rel` rules read in `main`.

Not checked: a real shop's cart button on the TV (device checklist 93).
