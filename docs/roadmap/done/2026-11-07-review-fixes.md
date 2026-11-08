# Review fixes

Review fixes (2026-11-07), after a code review of the finished app:
- Sign-in and text prompts name their site from the page's own
  `location.origin`, not from a pending load's URL, and the fill writes
  nothing once the page has left that origin; the click and fill scripts
  run in WebKit's client world (`5dc62a3`).
- Pop-ups need a click the browser sent within 2 s, one per click, and
  a page or an outside link never closes a tab to make room (`d87fd5a`).
- A navigation with no target frame is a new window, not the tab's main
  frame (`142e515`).
- `alert`, `confirm` and `prompt` show as native alerts titled with the
  calling frame's host, never from a background tab (`6e912ad`).
- A crashing page reloads once, then stops until the user reloads it;
  background tabs are suspended instead (`1092337`).
- The four-engine limit no longer leaks a tab that was loading
  (`5fe65b7`); the session saves at least every 10 s (`974ba34`).
- The launch cookie restore waits 3 s at most for real (`e4b6d3c`), no
  backup runs before it finishes (`1b767eb`), it runs only when WebKit's
  store looks purged (`a0b92d4`), and a failed Keychain delete is noticed
  (`7303e33`).
- Bookmarks are never trimmed (`4c7e1cc`); Clear History also clears
  per-site zoom and Recently Closed (`add09d5`); a private page is
  covered before the app-switcher snapshot (`558ac99`); the native
  player's Referer is the origin alone for another origin (`610147e`);
  a field id with a quote no longer breaks its label lookup (`a17c94c`).
