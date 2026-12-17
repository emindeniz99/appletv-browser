# A form's POST in its own window

A form whose target is a new window (`target=_blank`, or the name of a
window that does not exist yet) opened as a tab that loaded the form's
address itself, so its POST arrived as a GET with no body. A payment
provider's legacy "Add to Cart" button, still on many small shops' pages,
posts into a named window this way, and its cart stayed empty. The
real-window change earlier the same day
([done](2026-12-17-real-popup-window.md)) left forms out; research and the
choice: [`2026-12-17-form-popup-windows.md`](../../research/2026-12-17-form-popup-windows.md).

- A form submitted after a click gets the web view WebKit asks for, as a
  `window.open` does (`PageWindow.Source`, from WebKit's navigation type).
  WebKit posts the form, body included, into it, and gives or withholds
  `window.opener` by the form's `rel`: `_blank` implies `noopener` unless
  `rel=opener`, a named target keeps the opener, `noreferrer` sends no
  `Referer`.
- The pop-up rules decide first, unchanged. A form submitted with no click
  opens nothing. `target=_blank` links keep opening as tabs of their own.
- Still a GET, as before: a form's window that This Site > Pop-ups > Allow
  lets through without a click, and any form's window with Open Pop-ups in
  New Tabs off.

## Checked

- `PageWindowTests` (12) in BrowserCore: a form's window is a real one, its
  fallbacks without a click and with new tabs off, and the source read from
  WebKit's navigation types.
- `PopupFormTests` (5) in the tvOS 27.2 simulator, on test page 10e
  (`/popup-form`). Four failed on the app code of `origin/main`: the window's
  request was `method=GET` with an empty body. The fifth, a form submitted
  at load with no click, passed there too: it guards the rule the change
  keeps.
- `PopupWindowTests` (3) and the `PageIsolationTests` cases
  `testThePageFindsNoNameOfTheBrowsersStartScript`,
  `testThePageFindsNoNameOfTheBrowsersStartScriptWithBlockingOn` and
  `testAPagesWindowsOpenTabsOnlyAfterAClick`.
- `mise run lint` and a Debug `build:sim`.

Not checked: a real shop's cart button on the TV (device checklist 93), a
form's window in a private tab, and a multipart form with a file.

Commits:

- `2b9bc5b2` docs(research): compare ways to post a form into a new window
- `7ce3d996` feat(engine): post a form into a real window with its body
