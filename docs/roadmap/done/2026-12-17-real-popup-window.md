# A page's window with `window.opener`

"Sign in with Google" or Apple, and payment pages, open a window with
`window.open`; the page in it hands the result back with
`window.opener.postMessage` and closes itself. The browser opened every
window as a tab that loaded the address itself, so `window.open` returned
null, the window had no `window.opener`, and such a sign-in stalled or
reported a blocked pop-up. The same day's first half kept the opener's web
view while its window is open (`3ea11a8a`); the owner chose to build the
real window next (2026-12-17). Research and the choice:
[`2026-12-17-popup-windows.md`](../../research/2026-12-17-popup-windows.md).

- A `window.open` the pop-up rules let through after a click gets the web
  view WebKit asks for: made from the configuration WebKit passes, with a
  user content controller of its own, returned before it loads anything
  (`PageWindow`, `BrowserWebView.init(window:…)`, `TabManager.newWindow`).
  Its tab opens after its opener and shows at once. A blank window
  (`window.open('')`) works too.
- `window.close()` in the window closes its tab: on screen, the opener
  shows again; behind another tab, it just closes. Only a tab whose web
  view WebKit asked for closes; a page in a tab the user opened cannot
  close it.
- The pop-up rules are unchanged: one window per click, the link rule, the
  tab-under guard, This Site > Pop-ups. A `target=_blank` link or form, a
  window Allow lets through without a click, and Open Pop-ups in New Tabs
  off keep opening as before.

## Checked

- `PageWindowTests` (9) in BrowserCore: which window becomes a real one,
  the blank window under the link rule, and which `window.close()` closes
  what.
- `PopupWindowTests` (3) in the tvOS 27.2 simulator, on test page 10d: a
  window on another origin answers its opener and closes, and the opener
  shows again; the same for a blank window sent on; a window without a
  click, and one under Block, still open nothing. The first two failed on
  the app code of `origin/main` (`window.open returned null`); the third
  passed there too, as it guards rules the change keeps.
- `PopupGuardTests` (8) and `IdleTabsTests/testTheOpenerOfAnOpenWindowKeepsItsWebView`, all passing on the branch.
- `mise run lint` and a Debug `build:sim`.

Not checked: a real sign-in on the TV (device checklist 90; agents enter
no credentials), a private tab's window, the phone remote's tab list with a
window open, and COOP on a real provider.

Commits:

- `0b7862b5` feat(engine): give a page's window.open a real window with an opener
