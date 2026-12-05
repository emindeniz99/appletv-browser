# A click on a link opens only that link's window

Ad sites rode on the one-window-per-click rule: a press on a video
thumbnail let the page's handler open an ad window (a pop-under), or open
the real page in a new tab and send the user's own tab to an ad (a
tab-under). Tracked-sources item 1
([research](../../research/2026-12-04-tracked-sources.md)); the rule is
the owner's of 2026-12-05. Details, the comparison with Safari, Chrome,
Firefox and the two TV browsers, the pick and the runner-up are in
[`engine.md`](../../engine.md#pop-ups-and-tab-unders).

- **A click on a link** lets the page open one window, only to that
  link's address. A window anywhere else is refused with "Blocked a
  pop-up" and the link opens as it would. `href="#"` and `javascript:`
  links count as buttons.
- **A cancelled link** (the handler called `preventDefault` and only
  tried the ad): the browser opens the link in the tab itself, once,
  unless the page already shows it.
- **A click on anything else** keeps one window within 2 s.
- **Tab-unders:** for 10 s after a window (or a refusal by the link
  rule), a navigation of the opener to another site is refused unless the
  user started it (the clicked link, the browser's own load, Back, Forward,
  Reload). Chrome's experiment had no timer and never shipped; 10 s
  catches a tab-under, which fires in the handler or just after, and lets
  through the opener's own move at the end of a sign-in or payment done in
  the new tab. The next click and a committed user load end it early.
- **This Site > Pop-ups:** Allow and Block unchanged; Allow also turns
  the tab-under guard off.
- **Unchanged:** `GM_openInTab`, extensions' tab APIs; private tabs follow
  the same rule, in memory.
- **How the click learns the link:** every click runs the click script
  once without dispatching, in the browser's own world, then clicks, so
  the link is known before the page can open anything. This costs one
  more script round trip per click. With Trusted Clicks the browser
  cannot read whether the page cancelled the click, so it does not open a
  cancelled link itself.

Tests: `PopupGuardTests` (BrowserCore, 25 tests: the decisions, the link
lookup in a JavaScriptCore fixture, the cancel report), run with
`PopupPolicyTests`, `MouseClickTests`, `FrameClickTests`,
`TrustedClickTests` and `AutomaticRedirectsTests` (56 passed). UI test
`PopupGuardTests`, 8 of 8 in the tvOS 27.2 simulator on the new
`/popup-guard` pages ([`test-pages.md`](../../test-pages.md), row 10c):
the ad window refused with the toast and the link opened; the cancelled
link opened by the browser; `target=_blank` and the handler's window to
the link opened; a button's window opened; the tab-under refused while the
link's tab opened; a same-site move of the opener allowed; Allow let the
ad and the tab-under through, Block opened only the plain link and
nothing for `target=_blank`; the phone remote's click refused the ad. The
first run failed one check only because the toast had gone before the test
looked; the helper was fixed and the class passed in full.

Not verified: the Apple TV, real ad sites, Trusted Clicks, Tap to Click
and smart focus by hand (they share the click path the tests drive), and a
link inside a frame from another origin.

Commits:

- `8cd8b2e6` feat(engine): let a link's click open only the link's window
- `fe24035c` test(engine): look for the pop-up toast while Select is pressed
- `73395e92` docs(engine): describe the pop-up guard and why it was chosen
