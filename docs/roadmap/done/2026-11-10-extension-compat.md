# Extension compatibility round

Extension compatibility round (2026-11-10, branch `feat/extension-compat`;
`154d58f`, `dfbf352`, `84e2037`, `2b72ad7`, `41f2bf3`). 22 popular
extensions from the Chrome Web Store and AMO, installed through the
install sheet in the simulator and measured before and after
([`extension-compat.md`](../../extension-compat.md)): 2 worked before, 5
after; 11 failed before, 9 after, most of those built on `webRequest` or
written for desktop YouTube.

- `chrome.scripting` (`executeScript` with files or `func`, `insertCSS`,
  `removeCSS`, registered content scripts kept with the extension) and
  MV2's `tabs.executeScript`, `insertCSS` and `removeCSS`, which also reach
  tabs open before the install (Dark Reader's gap).
- `contextMenus` and the toolbar button of an extension without a popup,
  under Extension Commands in This Site; `notifications` as a toast;
  `permissions` within the manifest; `tabs.create`, `update`, `remove`,
  `reload`; `windows`; `webNavigation` and `tabs` events for the main frame;
  `idle`.
- The background starts after an install and at launch when nothing else
  would start it; MV3 workers get `importScripts`; `getManifest` is
  localized; installing again fires `onInstalled` with `update`.
- `webRequest` listeners are accepted and never called, so a background
  no longer ends at the first one; the install sheet still marks it.
- Network rules keep their exceptions past WebKit's limit, now 150,000,
  and no rule takes a list past it: uBlock Origin Lite's 18,450 rules
  compile and block `/trackers`.
- The Web Store's download address opens the install sheet and stays the
  extension's address.
- The first call of each missing or ignored API goes to the diagnostics log.
- Test extensions WB Scripting and WB Tabs on `/ext-scripting`.

Simulator only (tvOS 27.2); the TV run is
[`device-checklist.md`](../../device-checklist.md) item 43.
