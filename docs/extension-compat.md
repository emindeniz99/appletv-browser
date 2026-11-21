# Extension compatibility

How 22 popular extensions from the Chrome Web Store and addons.mozilla.org
run in this browser, before and after the extension compatibility round
(`feat/extension-compat`). The list covers what a TV browser would want:
YouTube tools, reading and dark modes, cookie-banner tools, a userstyles
manager, content blockers and userscript managers. It includes five that
were expected to fail, because they are built on `webRequest` or
`cookies`, so the table shows the limits as well.

## How it was measured

In the simulator (tvOS 27.2, Apple TV 4K 2nd generation, `WB-Pool-tv2`),
on 2026-11-10. Each extension was installed through the app's own install
sheet from its store address, opened with
`appletvbrowser://open?url=…`: the Web Store's download address
(`https://clients2.google.com/service/update2/crx?response=redirect&…&x=id%3D<id>%26uc`)
or AMO's (`https://addons.mozilla.org/firefox/downloads/latest/<slug>/latest.xpi`).
No extension code ran on the Mac; the API lists below come from reading
the installed archives as text.

The extensions ran in three profiles, one batch each, because the add-ons'
share (12 records, 5 KB) held only nine records with the Web Store's long
temporary addresses. Each launch had Block Ads & Trackers off
(`-settings.blockAds NO`) so an extension's own blocking showed, and
`-WBPageProbe` read DOM markers 15 s after each load (Dark Reader's style
elements, Video Speed Controller's overlay, SponsorBlock's bar, adopted
style sheets). Pages: the test server's `/trackers`, `/article`, `/video`,
`/readability`, `/cookie-banner`, `/tracking-links`, and
`m.youtube.com/watch?v=aqz-KE-bpKQ`; for consent banners also bbc.com and
theguardian.com, which showed none from this Mac's region. Every popup and
options page was opened from Settings > General > Extensions and screenshotted.

- **Before**, batches 1 and 2: main at `33c4ce2` plus one change that went
  into `dfbf352`: the shim reports the first call of each API the browser
  lacks or ignores, and the app logs it once per extension and launch
  (`Extension <name> called <api>, which this browser does not have`).
  Unlike the userscript round's, that change stays in the code.
- **Before**, batch 3 (uBlock Origin, Violentmonkey, Tampermonkey): plain
  `33c4ce2`, without the log; the first failing call there comes from the
  code.
- **After:** the branch at `41f2bf3`, and checked again after merging
  main (`a99a8eb`): uBlock Origin Lite, Dark Reader and WB Scripting's
  Extension Commands as before.

The simulator shut down once during the first batch, between 00:02:22 and
00:03:40 UTC on 2026-11-10 (the app's next launch logged that the previous
run ended while in front), about when unused iOS simulator runtimes were
deleted and `simctl runtime scan-and-mount` ran. It was booted again and
the batch's pages were measured after that.

## Results

Works: the extension's visible effect showed. Partial: it ran, but only
part of its effect showed, or the effect needs something the test pages
lack. Fails: an error, or nothing it does applies here.

| Extension | Store | Test page | Before | After |
| --- | --- | --- | --- | --- |
| uBlock Origin Lite 2026.1103.1743 | Web Store, MV3 | `/trackers` | partial: of 18,845 network rules 13,726 were skipped, 12,794 of them past the rule limit, and both trackers loaded; with no content scripts its background never started until its popup opened, then stopped at `userScripts.getScripts` and `scripting.registerContentScripts` | works: 18,450 rules compiled, both trackers blocked; the background starts at launch; `userScripts` (its custom filters) is still missing |
| SponsorBlock 6.1.6 | Web Store | YouTube watch | partial: its bar elements on the page, popup and options draw; the test video has no segments | same |
| DeArrow 2.3.10 | Web Store | YouTube watch | works: the popup counts 6 titles and 6 thumbnails replaced; `tabs.create` failed | works; `tabs.create` opens its pages |
| Return YouTube Dislike 4.1.7 | Web Store | YouTube watch | fails: no count on the mobile site's dislike button | same; its selectors are the desktop site's |
| Video Speed Controller 0.11.1 | Web Store | `/video`, YouTube | works: its speed overlay on each video; popup and options draw | same |
| Unhook 1.6.9 | Web Store | YouTube watch | partial: turned on in its popup, Hide Shorts removed the Shorts shelf; the recommendations beside the video stayed | same |
| Enhancer for YouTube 3.0.19 | Web Store | YouTube watch | fails: nothing on the mobile site; options page draws | same on the page; its toolbar button now shows in This Site |
| enhanced-h264ify 2.2.1 | Web Store | YouTube watch | partial: runs, popup and options draw; nothing to observe in the simulator | same |
| Dark Reader 4.9.135 | AMO | `/article`, `/video`, `/trackers` | partial: dark from the next load; tabs open before the install stayed light (`tabs.executeScript`) | works: the two tabs open before the install turned dark within a second; it opens its help page in a tab, as in Chrome |
| AdGuard AdBlocker | Web Store, MV3 | | not installed: "It is too large to unpack" (over 64 MB or 4,000 files) | same |
| uBlock Origin 1.76.0 | AMO, MV2 | `/trackers` | fails: both trackers loaded, popup blank; built on blocking `webRequest` | fails: background stops at `privacy.websites…set`; `webRequest` listeners never fire, so it blocks nothing |
| Privacy Badger 2026.9.15 | AMO, MV2 | `/trackers` | fails: background stopped at `webNavigation.onCommitted`, popup blank | fails: blocks nothing (`webRequest`); its popup draws; background stops at `privacy.network…get` |
| ClearURLs 1.27.3 | AMO, MV2 | `/tracking-links` | fails: built on blocking `webRequest`; popup draws | same; the browser's own tracking-parameter removal does this job |
| Cookie AutoDelete 3.8.2 | AMO, MV2 | its background | fails: no content scripts, so its background never started | fails: the background starts at launch and stops at `cookies.onChanged` and `cookies.getAll` |
| I don't care about cookies 3.6.5 | Web Store, MV3 | `/cookie-banner`, bbc.com | fails: no content scripts, so its background never started; popup draws | partial: the background starts at launch, loads its rules with `importScripts` and adds its style sheet to each page; the test banner is not one it knows, and no site showed a banner from here |
| Consent-O-Matic 1.1.3 | Web Store | `/cookie-banner` | partial: runs, `tabs.create` failed; its options page asked for permissions it had | partial: the options page no longer asks; the test banner is not a consent platform it knows |
| Stylus 2.4.17 | Web Store, MV3 | its popup | fails: background stopped at `webNavigation.onCommitted`, popup blank | fails: the background runs on, but its pages talk to the worker through `navigator.serviceWorker`, which a worker run as a page does not have; popup blank |
| Just Read 7.1.5 | Web Store | `/article` | fails: it starts from its toolbar button, which had nothing | works: This Site > Toolbar Button shows the article in its reader view |
| Picture-in-Picture (by Google) 1.14 | Web Store | `/video` | fails: no content scripts, no toolbar button | fails: Toolbar Button and its menu item reach it and its script runs, but tvOS WebKit has no picture in picture (`document.pictureInPictureEnabled` is undefined) |
| Google Translate 2.0.18 | Web Store | `/article` | partial: popup draws ("Page translation is built into Chrome"); its menu calls did nothing | partial: its menu items are for a selection or an image, which This Site does not show |
| Violentmonkey 2.50.0 | AMO, MV2 | its pages | partial: options page draws; popup titled `__MSG_extName__` | partial: runs without a failing call, its name shows; a `.user.js` address opens the browser's own userscript sheet, so it has no script to run |
| Tampermonkey 5.5.1 | Web Store, MV3 | its pages | fails: no content scripts, so its background never started; popup and options blank | fails: background runs to `userScripts.configureWorld`, which is not provided; the options page draws only its header |

Before: 2 work, 8 partial, 11 fail, 1 did not install. After: 5 work, 7
partial, 9 fail, 1 did not install. Of the nine failures left, three are
blockers built on `webRequest` (uBlock Origin, Privacy Badger,
ClearURLs), two are written for desktop YouTube's DOM (Return YouTube
Dislike, Enhancer), and one needs each of `cookies` (Cookie AutoDelete),
`userScripts` (Tampermonkey), a real service worker (Stylus) and picture
in picture (the Google extension). The test pages cannot show what most
partial rows do: a sponsor segment, a known consent platform, a
selection to translate.

## What the round added

From the first measurement, in `154d58f` and `dfbf352`:

- `chrome.scripting`: `executeScript` (files, `func` with `args`, a
  returned promise, `allFrames`, `frameIds`, `documentIds`, `world:
  "MAIN"`), `insertCSS` and `removeCSS`, `registerContentScripts`,
  `getRegisteredContentScripts`, `updateContentScripts` and
  `unregisterContentScripts`.
- MV2 `tabs.executeScript`, `insertCSS` and `removeCSS`, also into tabs
  open before the install; `tabs.create`, `update`, `remove`, `reload`;
  `windows` as one full-screen window.
- `contextMenus` (and `menus` for Firefox builds) in This Site, and the
  toolbar button of an extension without a popup.
- `notifications` as a toast; `permissions` granted within what the
  manifest declares.
- `webNavigation.onCommitted`, `onDOMContentLoaded`, `onCompleted`,
  `getFrame`, `getAllFrames`; `tabs.onUpdated` and `onRemoved`.
- The background starts after an install and at launch for extensions
  without content scripts; the Web Store's download address opens the
  install sheet and stays the extension's address.
- Network rules: exceptions stay when the rules pass WebKit's limit, which
  is now 150,000.

## Found by the second measurement and fixed

- Raising the limit, a rule with 3,471 request domains carried uBlock
  Origin Lite's list past 150,000, and WebKit refused the whole list
  (`WKErrorDomain 6`); a rule that would pass the limit is now skipped
  (`84e2037`).
- MV3 workers run as a page had no `importScripts`; I don't care about
  cookies and Enhancer for YouTube load their rules with it at the top of
  the worker. Feature detection on a missing namespace threw
  (Tampermonkey's `chrome.webRequest.OnBeforeSendHeadersOptions.hasOwnProperty`).
  `getManifest` gave `__MSG_` names. Installing again fired no
  `onInstalled` (`2b72ad7`).
- `webRequest` threw at the first `addListener`, which ended the
  background of extensions that only watch requests; its listeners are
  now accepted and never called. `idle.queryState` answers `active`
  (`41f2bf3`).

## Rechecked after the permission fixes (2026-11-15)

The permission fixes of 2026-11-15 hold an extension to what its manifest
requires, keep optional permissions off until they are turned on in
Settings, narrow registered scripts to the hosts held, keep extensions off
in private tabs out of them, check every redirect of a background `fetch`,
and leave a tab's address out without `tabs` or a host permission
([`engine.md`](engine.md#extensions)). Rechecked in the simulator
(`WB-Pool-tv4`, tvOS 27.2) on the branch `fix/extension-permissions`:

- **Dark Reader 4.9.135**, served by the test server from its release zip
  (`WB_DARKREADER_ZIP`): installs (the sheet lists its one optional
  permission, `contextMenus`, as off), turns `/article` dark after a
  relaunch, and its popup opens from Settings > General > Extensions with
  the page's host and On selected. As before.
- **WB Scripting Extension** (test server): its script registered for
  `http://*/ext-scripting*`, with a host permission for `http://*/*`, still
  runs (`scripting-registered-ran`). Its `permissions.request` for the
  optional `notifications` now answers false until it is turned on.
- **WB Permissions Extension** (test server, `ExtensionPermissionsTests`):
  every hole it reproduced before the fixes is closed.

Not rechecked: the other 20 extensions in the table. They come from the
Chrome Web Store and addons.mozilla.org, which the test server cannot
serve, and no copy of them is kept. The change matters only for one that
relies on an optional permission or registers scripts past its host
permissions; such an extension now needs the permission turned on in
Settings, as Chrome would ask for it. Consent-O-Matic, whose options page
asked for permissions before the compatibility round, may ask again until
they are turned on; this was not checked. The rest of WB Scripting's checks (row 23b of
[`test-pages.md`](test-pages.md)) were not rerun: they need the page
loaded again in the launch that installed it.

## Extensions' CSS out of the page's reach (2026-11-21)

`insertCSS` and content scripts' `css` are WebKit user style sheets since
docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md was fixed, so a
page can neither read an extension's rules nor drop them
([`engine.md`](engine.md#extensions-css)). What that changes for the
extensions in the table:

- An `insertCSS` for one subframe (`frameIds` naming a frame other than 0)
  now fails with "Cannot insert CSS into frame N: …" and inserts nothing.
  An extension that inserts for each frame that asks (wBlock's code does,
  with `frameIds: [frameId]`) keeps its CSS in the top frame and loses it
  inside frames. uBlock Origin Lite's and I don't care about cookies' calls
  were not read again, and neither was rechecked: their archives are not
  kept, and the test server cannot serve them.
- `origin: "USER"`, which uBlock Origin Lite passes, is now honoured: the
  page's own `!important` no longer shows what it hides.
- A content script's CSS whose patterns WebKit's user style sheets cannot
  hold (an exclusion with a query, globs, a port, a pattern without a
  closing `*`) now reaches the top frame only. None of the measured
  extensions was read for such an entry.
- Dark Reader styles pages with style elements its own scripts add, not
  with `insertCSS`; it is not affected.

Rechecked with the test server's extensions: WB Styles Extension
(`ExtensionStyleTests`, row 23d of [`test-pages.md`](test-pages.md)).
WB Tabs' and WB Scripting's CSS checks (row 23b) take the same path and
were not rerun.

## What stays impossible, and why

- **CSS for one subframe alone.** WebKit's user style sheets go into a
  tab's top frame or into all its frames; no other way keeps the CSS out of
  the page's reach. Safari has the same limit (WebKit bug 262491) and puts
  such CSS into the top frame.

- **Blocking or watching requests (`webRequest`).** WebKit gives an app
  no hook on a page's requests; content rule lists are the only way to
  block, and declarativeNetRequest already compiles to them. A blocker
  built on `webRequest` installs and runs here and blocks nothing; the
  install sheet marks the permission in orange.
- **declarativeNetRequest `redirect` and `modifyHeaders`.** A content rule
  list with WebKit's `redirect` and `modify-headers` actions compiles, but
  WebKit does not apply them outside its own extension host, which tvOS
  lacks (measured 2026-11-08, [`engine.md`](engine.md#extensions)). uBlock
  Origin Lite loses 899 to 1,760 such rules.
- **A real service worker.** The worker runs as a hidden page;
  `navigator.serviceWorker` and messages to a worker are not there.
- **Picture in picture, `tabCapture`, `desktopCapture`, `tts`.** tvOS
  WebKit has none of them.

Possible, and not built:

- **`cookies`.** WebKit's cookie store can list, set and delete cookies
  (`GM_cookie.list` uses it for the asking frame's own host). It stays out
  because the permission would hand any extension every site's session
  cookies, `HttpOnly` ones included, and the only extension measured that
  needs it, Cookie AutoDelete, does what the browser's own website data
  settings do.
- **`userScripts`.** It could reuse registered content scripts in a world
  of their own. The browser has its own userscript manager, so
  Tampermonkey and Violentmonkey add nothing on a TV.
- **`offscreen` and `privacy`.** An offscreen document could be another
  hidden page; `privacy` settings could answer as not controllable.
  uBlock Origin Lite, Tampermonkey, uBlock Origin and Privacy Badger call
  them, and only the first of those would work with them.

## Storage

What an extension stores (`storage.local` and `sync`, its dynamic rules,
its registered content scripts and menu items) lives in the profile's
store in UserDefaults; the downloaded file lives in Caches. A Caches purge
by tvOS takes the file: the extension then reads as Needs Reinstalling,
while its stored values stay in the store. A
backup from the phone (Backup and Restore, [`storage.md`](storage.md))
carries the file, `storage.local` and `sync`, the registered content
scripts and the menu items; dynamic network rules stay out.
