# Userscript compatibility

How 30 real scripts from Greasy Fork run in this browser, before and after
the second userscript round (`feat/userscripts-2`). The list came from a
comparison with Violentmonkey, quoid/userscripts, ScriptCat, Greasemonkey 4
and BrownBear: 16 general scripts and 14 for video and TV sites.

## How it was measured

In the simulator (tvOS 27.2, Apple TV 4K 2nd generation, `WebBrowser-Testbed-L`),
on 2026-11-07, with the harness in `testing.md`: each script was installed
from `https://update.greasyfork.org/scripts/<id>/script.user.js` through the
install sheet, then every test page was opened with `-WBTestPrivate YES` and
read by `-WBPageProbe` 15 to 20 s after it loaded (a few DOM markers each
script adds), with a screenshot and the diagnostics log. Scripts ran in
batches of 8 to 10, the most the add-ons' share holds.

- **Before:** main at `be16992` plus the test arguments (`35fc322`), built
  with one extra local change that is not in any commit: a call to a GM
  function the browser lacked posted its name to the log before throwing,
  so the table can say which call stopped a script.
- **After:** `27da449` for most rows; `776831d` for AC-baidu, YouTube
  Center, AdsBypasser, Picviewer CE+, the timer, GitHub and Pagetual rows
  (the first run could not install the first four, and AutoPager's
  first-run `alert` held the GitHub page, so those pages were run again
  without it).

The app's YouTube is the mobile site (`m.youtube.com`, the iPhone agent;
`engine.md`, Video), so scripts written for the desktop site's DOM, or that
match only `www.youtube.com`, have nothing to act on.

Not measured on the Apple TV. The run there stopped after the first two
installs: the harness took the TV while the owner held it for testing
(`devlock acquire` without checking its result), and the coordinator
stopped TV work. The simulator runs the same WebKit; what only the TV can
change (Caches being emptied, memory) does not bear on these scripts.

## Results

Works: the script's visible effect showed. Partial: it ran without errors
but only part of its effect showed, or the effect needs something the test
page lacks. Fails: an error, or nothing to act on.

| Id | Script | Test page | Before | After |
| --- | --- | --- | --- | --- |
| 14178 | AC-baidu (search result layout) | bing.com search | partial: its button showed, but `GM_getResourceText` gave empty styles, so one column | works: two columns, counters, its menu button; 22 `@resource` files pinned |
| 28497 | 网页限制解除 (unblock copy and select) | every page | works (its markers on every page); its menu did nothing | works; its settings under Script Commands |
| 381682 | 音视频增强 (h5player) | w3schools video | partial: ran, but `GM_getTab`, `GM_openInTab` would throw when used | partial: runs without errors; its keyboard shortcuts need a keyboard |
| 30545 | HTML5视频播放工具 | v.qq.com | partial: throws "Process the main page only" in frames (by design); no player on the front page | same |
| 372673 | 计时器掌控者 (timer speed-up) | every page | works (its control on every page) | works (same) |
| 412245 | Github Enhancement | github.com repository | partial: style added; menu did nothing, `GM_openInTab`/`GM_notification` threw when used | works: its style sheet on the repository page; its menu under Script Commands |
| 419215 | AutoPager | github.com | not installed: no room in the add-ons' share | works: asks with `alert` on first run, then fetches its rules |
| 438684 | Pagetual | Hacker News | fails: stopped at `GM_openInTab` | works: fetches its rules, its paging markers on Hacker News |
| 431691 | Bypass All Shortlinks | every page | partial: runs; acts only on shortlink sites | same |
| 4881 | AdsBypasser | every page | fails: `context.unsafeWindow.Future` (Tampermonkey's `this.unsafeWindow`) | partial: runs without errors; acts only on shortlink sites |
| 24204 | Picviewer CE+ | wikipedia.org | fails: stopped at `GM_openInTab` | partial: runs without errors; nothing of it shows until an image is hovered, which the probe does not do |
| 445274 | SearchJumper | bing.com search | fails: stopped at `GM_openInTab` | works: its engine bar at the left |
| 406540 | Undiscord | discord.com/login | partial: needs a signed-in Discord | same |
| 4870 | Maximize Video | w3schools video | partial: its button shows on hover only | same |
| 426377 | Dark Mode | every page | partial: dark, but its menu (the only way to turn it off) did nothing | works: dark; on/off under Script Commands |
| 19993 | RU AdList JS Fixes | every page | fails: `cloneInto` is not defined | works: runs everywhere without errors (`cloneInto` provided) |
| 436115 | Return YouTube Dislike | m.youtube.com watch | fails: no count on the mobile dislike button | fails: same; its selectors are the desktop site's |
| 459541 | youtube-adb | m.youtube.com watch | partial: runs; no ad on the test video | same |
| 519077 | Simple YouTube Age Restriction Bypass | m.youtube.com watch | partial: runs; needs an age-restricted video | same |
| 560869 | SponsorBlock Lite | m.youtube.com watch (has sponsor segments) | partial: fetches segments; the bar shows only while the mobile player's controls do | same |
| 453320 | Simple Sponsor Skipper | m.youtube.com watch | fails: never asked for segments | works: fetches segments from `sponsor.ajay.app` |
| 431573 | YouTube CPU Tamer | m.youtube.com watch | fails: matches `www.youtube.com` only | same (`@unwrap` and `@inject-into page` now read) |
| 9165 | Auto Close YouTube Ads | m.youtube.com watch | partial: runs (`document-body`); no ad shown | same |
| 38182 | Hide youtube google ad | m.youtube.com watch | fails: `document.head` is null at `document-start` in its own code | same |
| 439993 | Youtube shorts redirect | youtube.com/shorts/… | works: ends on `/watch?v=` | same |
| 537017 | YouTube + | m.youtube.com watch | partial: loads its tools and calls its APIs; most of its UI is for the desktop site | same |
| 943 | YouTube Center | m.youtube.com watch | fails: desktop-only (2016) | fails: same; a dead `@resource` no longer blocks the install |
| 23329 | Disable YouTube 60 FPS | m.youtube.com watch | fails: matches `www.youtube.com` only | same |
| 397070 | Anti-AdBlocker Fuckoff | every page | partial: runs; no anti-adblock wall on the test pages | same |
| 34613 | YouTube Ultimate Downloader | m.youtube.com watch | works: its menu shows | same |

Before: 4 work, 14 partial, 11 fail, 1 did not install. After: 12 work, 13
partial, 5 fail; every failure left is the script's own (desktop YouTube's
DOM, a `www`-only match, a bug at `document-start`), none the browser's.
Most partial rows need something the test pages lack (an ad, a shortlink,
a hover, a signed-in account), not something the browser lacks.

## Trusted Types on YouTube

`m.youtube.com` sends `require-trusted-types-for 'script'`. In the
simulator a page-world probe assigning `innerHTML` a string threw
`TypeError` there and not on wikipedia.org, and the same assignment from a
`@grant none` script with `@inject-into content` worked: Safari applies
Trusted Types in the page's world only. A `@grant none` script that writes
HTML strings on YouTube therefore needs `@inject-into content`; the YouTube
scripts in the table that do so (YouTube +, h5player) create their own
policy.

## Found by the corpus and fixed

- AC-baidu's 22 `@resource` pins pushed its record past the add-ons' 1 KB
  item; the pins now live in a manifest beside the files (`776831d`).
- YouTube Center's one `@resource` answers 404; it used to stop the install.
- AdsBypasser reads `this.unsafeWindow`; RU AdList calls Firefox's
  `cloneInto`. Both are provided now (`c67cfd6`).

## Since the world rule changed (2026-11-15)

A script that grants `GM_xmlhttpRequest`, `GM_cookie` or `GM_openInTab`
now runs in its own world even when it grants `unsafeWindow` or says
`@inject-into page`
([`docs/bugs/2026-11-15-page-takes-userscript-bridge.md`](bugs/2026-11-15-page-takes-userscript-bridge.md)).
There `unsafeWindow` reaches the page's document but not the variables
the page's own scripts set. The table above was measured before that
change and has not been measured again: the corpus is fetched from Greasy
Fork, and that check ran with local pages only. A row whose script
grants `unsafeWindow` with one of those functions and reads the page's
variables through it may now do less. The local checks that did run are in
[`roadmap/done/2026-11-15-injected-code-trust.md`](roadmap/done/2026-11-15-injected-code-trust.md).
