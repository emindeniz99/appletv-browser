# Userscript compatibility

How 30 real scripts from Greasy Fork run in this browser: before and after
the second userscript round (`feat/userscripts-2`), again on 2026-11-15
after the world rule changed (`a3f7690d`), and on 2026-11-16 for the ten
scripts that changed world, after the three ways back
(`feat/userscript-worlds`). The list came from a comparison
with Violentmonkey, quoid/userscripts, ScriptCat, Greasemonkey 4 and
BrownBear: 16 general scripts and 14 for video and TV sites.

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
- **2026-11-15:** main at `a089176b`, a Debug build, in the pool's
  `WB-Pool-tv3` (tvOS 27.2, Apple TV 4K 2nd generation). Each script was
  installed from the same address through the install sheet (a deep link,
  then `mise run wb -- press installSheet.install`), in four batches of 6 to
  9 with the app reinstalled between them. Each page opened in a private
  tab (`-WBTestPrivate YES`), and `-WBPageProbe` read it 15 s after the
  load: DOM markers of each script, plus page-world values that only a
  script running in the page's world sets (below). Picviewer CE+ was hovered
  and clicked with `mise run wb -- move` and `click`. The YouTube rows used a
  watch page whose video has sponsor segments in SponsorBlock.
- **2026-11-16:** `feat/userscript-worlds` (based on `d47dbc05`), a Debug
  build, in the pool's `WB-Pool-tv1` (tvOS 27.2). The ten scripts that
  changed world, installed from the same addresses through the install
  sheet (a deep link, then Up and Select with `axe`: the sheet's buttons
  are `tvOnly.` and agent access cannot press them), in two profiles, since
  the add-ons' share held eight. Pages in private tabs, read by
  `-WBPageProbe` 15 s after the load (12 s in the second profile), with
  screenshots for Bing and YouTube. Then Run Among the Page's Scripts was
  turned on in Settings for RU AdList, AutoPager and AdsBypasser with the
  remote (`axe`) and the same pages loaded again.
- **The world check (2026-11-15):** ten scripts changed world with
  `a3f7690d`. They ran again on a second build of the same main with only
  `UserscriptRuntime.runsInPageWorld` put back to the rule before
  `a3f7690d` (a local build, never committed), on the same pages, so a
  difference between the two runs is the world rule's.

The app's YouTube is the mobile site (`m.youtube.com`, the iPhone agent;
`engine.md`, Video), so scripts written for the desktop site's DOM, or that
match only `www.youtube.com`, have nothing to act on.

The runs of 2026 did not use an Apple TV. The one of 2027-01-02 did
([below](#2027-01-02-on-the-apple-tv)).

## Results

Works: the script's visible effect showed. Partial: it ran without errors
but only part of its effect showed, or the effect needs something the test
page lacks. Fails: an error, or nothing to act on. "Own world" marks the
ten scripts that `a3f7690d` moved out of the page's world.

| Id | Script | Test page | Before | After | 2026-11-15 | Apple TV, 2027-01-02 |
| --- | --- | --- | --- | --- | --- | --- |
| 14178 | AC-baidu (search result layout) | bing.com search | partial: its button showed, but `GM_getResourceText` gave empty styles, so one column | works: two columns, counters, its menu button; 22 `@resource` files pinned | works (own world): two columns and its button, as before | works, 27.28: two columns; its counters are off by default now |
| 28497 | 网页限制解除 (unblock copy and select) | every page | works (its markers on every page); its menu did nothing | works; its settings under Script Commands | works | works, 4.4.8 |
| 381682 | 音视频增强 (h5player) | w3schools video | partial: ran, but `GM_getTab`, `GM_openInTab` would throw when used | partial: runs without errors; its keyboard shortcuts need a keyboard | partial (own world): its interface is on the page, but its patches to the page's prototypes no longer reach the page (below) | partly, 4.3.5: its hooks are in the page; its shortcuts need a keyboard |
| 30545 | HTML5视频播放工具 | v.qq.com | partial: throws "Process the main page only" in frames (by design); no player on the front page | same | same | partly, 2.0.2: throws "Process the main page only" in frames, as before |
| 372673 | 计时器掌控者 (timer speed-up) | every page | works (its control on every page) | works (same) | works | works, 1.0.62 |
| 412245 | Github Enhancement | github.com repository | partial: style added; menu did nothing, `GM_openInTab`/`GM_notification` threw when used | works: its style sheet on the repository page; its menu under Script Commands | works | works, 2.6.41 |
| 419215 | AutoPager | github.com | not installed: no room in the add-ons' share | works: asks with `alert` on first run, then fetches its rules | partial (own world): the `alert`, then its rules; but on gitea.com it no longer finds the site (below) | works, 6.6.75: its button on gitea.com, after its `alert`; its rule server answered 403 |
| 438684 | Pagetual | Hacker News | fails: stopped at `GM_openInTab` | works: fetches its rules, its paging markers on Hacker News | works | works, 1.9.37.134 |
| 431691 | Bypass All Shortlinks | every page | partial: runs; acts only on shortlink sites | same | same | partly, 96.8: no error; no shortlink site tried |
| 4881 | AdsBypasser | every page | fails: `context.unsafeWindow.Future` (Tampermonkey's `this.unsafeWindow`) | partial: runs without errors; acts only on shortlink sites | partial (own world): runs without errors; its settings page now says it is not installed (below) | works, 5.73.0, with Run Among the Page's Scripts on: its settings form |
| 24204 | Picviewer CE+ | wikipedia.org | fails: stopped at `GM_openInTab` | partial: runs without errors; nothing of it shows until an image is hovered, which the probe does not do | works (own world): hovering an image shows its button bar, and its first button opens the full-size image | works, 2026.9.29.1: its bar on a hovered image |
| 445274 | SearchJumper | bing.com search | fails: stopped at `GM_openInTab` | works: its engine bar at the left | works (own world): its engine bar | works, 1.9.33 |
| 406540 | Undiscord | discord.com/login | partial: needs a signed-in Discord | same | same: its button shows; not signed in | partly, 5.2.6: its panel is in the page; its button needs a login |
| 4870 | Maximize Video | w3schools video | partial: its button shows on hover only | same | same (not hovered) | works, 12.0: its button on a hovered video |
| 426377 | Dark Mode | every page | partial: dark, but its menu (the only way to turn it off) did nothing | works: dark; on/off under Script Commands | works: its style on every page | works, 1.5.8 |
| 19993 | RU AdList JS Fixes | every page | fails: `cloneInto` is not defined | works: runs everywhere without errors (`cloneInto` provided) | partial (own world): runs without errors, but its fixes to the page's JavaScript no longer reach the page (below) | works, 20240625.1, with Run Among the Page's Scripts on: the `videojs` accessor |
| 436115 | Return YouTube Dislike | m.youtube.com watch | fails: no count on the mobile dislike button | fails: same; its selectors are the desktop site's | same | no, 3.2.2: the same |
| 459541 | youtube-adb | m.youtube.com watch | partial: runs; no ad on the test video | same | same | partly, 6.21: its style; no ad looked for |
| 519077 | Simple YouTube Age Restriction Bypass | m.youtube.com watch | partial: runs; needs an age-restricted video | same | same | no, 2.5.9: stops before it hooks anything (below) |
| 560869 | SponsorBlock Lite | m.youtube.com watch (has sponsor segments) | partial: fetches segments; the bar shows only while the mobile player's controls do | same | same: fetches segments | partly, 1.2.1: fetches segments, no bar |
| 453320 | Simple Sponsor Skipper | m.youtube.com watch | fails: never asked for segments | works: fetches segments from `sponsor.ajay.app` | works: fetches segments | works, 2026.03: fetches segments |
| 431573 | YouTube CPU Tamer | m.youtube.com watch | fails: matches `www.youtube.com` only | same (`@unwrap` and `@inject-into page` now read) | same | no, 2026.10.05.0: the same |
| 9165 | Auto Close YouTube Ads | m.youtube.com watch | partial: runs (`document-body`); no ad shown | same | same | partly, 1.4.8: no error; no ad looked for |
| 38182 | Hide youtube google ad | m.youtube.com watch | fails: `document.head` is null at `document-start` in its own code | same | same error (own world; it fails the same way in the page's world) | no, 2.6.0: the same error |
| 439993 | Youtube shorts redirect | youtube.com/shorts/… | works: ends on `/watch?v=` | same | same | works, 0.3 |
| 537017 | YouTube + | m.youtube.com watch | partial: loads its tools and calls its APIs; most of its UI is for the desktop site | same | same (own world): the dislike count and its settings button, as with the old rule | partly, 3.1.2: its settings button and the dislike request |
| 943 | YouTube Center | m.youtube.com watch | fails: desktop-only (2016) | fails: same; a dead `@resource` no longer blocks the install | same (own world) | not testable: Greasy Fork answers 404 |
| 23329 | Disable YouTube 60 FPS | m.youtube.com watch | fails: matches `www.youtube.com` only | same | same | no, 1.9.1: the same |
| 397070 | Anti-AdBlocker Fuckoff | every page | partial: runs; no anti-adblock wall on the test pages | same | same | works, 1.68: removes a made-up "disable your AdBlock" wall on the test server's page |
| 34613 | YouTube Ultimate Downloader | m.youtube.com watch | works: its menu shows | same | same: its download button | works, 13.4 GA |

Before: 4 work, 14 partial, 11 fail, 1 did not install. After: 12 work, 13
partial, 5 fail; every failure left is the script's own (desktop YouTube's
DOM, a `www`-only match, a bug at `document-start`), none the browser's.
Most partial rows need something the test pages lack (an ad, a shortlink,
a hover, a signed-in account), not something the browser lacks.

2026-11-15: 11 work, 14 partial, 5 fail. AutoPager and RU AdList went from
works to partial because of the world change; Picviewer CE+ went from
partial to works because this run hovered an image, not because anything
changed. The five failures are the same five.

2026-11-16, the ten scripts that changed world only: with the new defaults
h5player is back in the page's world with its hooks, and AutoPager finds
Gitea again; with Run Among the Page's Scripts on, RU AdList's wrappers and
AdsBypasser's settings page work again
([2026-11-16: three ways back](#2026-11-16-three-ways-back)).

## 2027-01-02: on the Apple TV

An Apple TV 4K (2nd generation) with tvOS 27.3.1, main at `0f3d9c97`
(Release), by `mise run tv-check -- --userscripts`
([`testing.md`](testing.md#the-apple-tv-check)): each script alone in a test
profile, its page loaded once in a normal tab and read 15 seconds later, every
launch silent. The same script ran in the simulator (tvOS 27.2, main at
`0f24d195`, a Debug build) the same day. The versions are the newest Greasy
Fork serves, not those of 2026. The output is in
[`research/2027-01-02-userscripts-on-the-tv/results.txt`](research/2027-01-02-userscripts-on-the-tv/results.txt).

16 work, 8 partly, 5 do nothing, and YouTube Center is gone from Greasy Fork.
**No script did less on the TV than in the simulator.** In `results.txt`
HTML5视频播放工具 is a FAIL: the check took the error that it throws on purpose
in frames for a fault. The check is corrected; the simulator logs the same
error.

What differs from the older columns is how it was looked at, and two scripts:

- **Simple YouTube Age Restriction Bypass** was called partial because no
  error was logged. It does nothing on YouTube, in the simulator too: it writes
  HTML as a string before it hooks anything, and Trusted Types refuse that in
  the page's world (next section). Its `@grant none` gives it no way to the
  app, so its error is never in the log. Whether the 2026 versions failed the
  same way is not known.
- **Anti-AdBlocker Fuckoff** and **Maximize Video** were partial for want of a
  wall and a hover. The check makes both. Without the script the wall stays
  (simulator).
- **AdsBypasser** and **RU AdList JS Fixes** ran with Run Among the Page's
  Scripts on, as in the last column of
  [three ways back](#the-four-scripts-that-lost-part-of-what-they-do).

Not checked: shortlink sites, an age-restricted video, a page with an ad, a
signed-in Discord, and how any of it looks; a mark in the page or a request in
the log stands for the effect.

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
the page's own scripts set. The install sheet says so for each of them
("It asks to run among the page's scripts, but…"; seen on AdsBypasser's
sheet).

Ten of the 30 changed world: AC-baidu, h5player, AutoPager, AdsBypasser,
Picviewer CE+, SearchJumper, RU AdList, Hide youtube google ad, YouTube +
and YouTube Center. Each grants `unsafeWindow` with one of the three
functions; none says `@inject-into page`. The other twenty run where they
ran before.

### What broke

Four lost part of what they do. In each case the world check gave the old
result with the old rule and the new result with the new one, on the same
build and page.

| Script | What it does through the page's world | Old rule | New rule |
| --- | --- | --- | --- |
| RU AdList JS Fixes (grants `GM.cookie`) | Takes `win = unsafeWindow` and wraps the page's own objects with it: on every page an accessor for `videojs` that strips ad options from players; per site, popup blockers and property traps | the page's `window` has the `videojs` accessor | none: the wrappers land on its own world's `window` |
| AutoPager (grants `GM_xmlhttpRequest`, `GM_openInTab`) | Finds Gitea and Forgejo sites by the page's `config` object, and two comic sites by page variables | gitea.com: its page-number button (`#Autopage_number…`) | gitea.com: no button; it does not know the site |
| AdsBypasser (grants `GM_xmlhttpRequest`, `GM_openInTab`) | Its settings page (`adsbypasser.github.io/configure.html`, which its Configure command opens) calls the page's `render` and gives the page a `commit` function; 25 of its 369 site handlers read or patch the page's `window` | the settings form | "It seems that AdsBypasser is not installed or active" |
| h5player (grants `GM_openInTab`) | At `document-start` it replaces `Element.prototype.attachShadow` (to open closed shadow roots that hide a video), `Object.defineProperty` (so a site cannot lock `playbackRate`) and `HTMLMediaElement.prototype.addEventListener`, through `window`, not `unsafeWindow` | the page's `Element.prototype._attachShadow` and `HTMLMediaElement.prototype._rawAddEventListener_` exist | neither exists; on a page that hides its video in a closed shadow root or locks the speed, h5player can no longer reach it |

h5player shows the cause is not only `unsafeWindow`: in the page's world a
script's plain `window` was the page's too.

The other six kept their visible effect. AC-baidu, SearchJumper and
Picviewer CE+ set flags on `unsafeWindow` (`isACBaiduInit`,
`searchJumperInited`) that the page no longer sees, which only matters to a
second copy of the script; Picviewer's canvas and `URL.createObjectURL`
wrappers now catch its own world's calls, not the page's (not checked on a
canvas page). YouTube + showed the same dislike count and settings button
with both rules. YouTube Center and Hide youtube google ad fail with either
rule, for their own reasons.

### What the app could do (built 2026-11-16)

Each of these keeps the rule that a page never holds a handler that can send
requests with the user's cookies or read cookies, unless the user turns on
the third for one script. The owner chose all three; what was built and
measured is in [2026-11-16: three ways back](#2026-11-16-three-ways-back).

1. **Count `GM_openInTab` as page-safe.** It already follows the rule for a
   page's windows (a tab only after a click into the page or a script
   command), so a page that took it could do no more than `window.open`
   after a click, apart from `active: false`. h5player grants nothing
   else beyond the page-safe set and would return to the page's world.
   It fixes no other row here: the rest also grant `GM_xmlhttpRequest` or
   `GM_cookie`.
2. **A read-only view of page values for a script in its own world.** A
   helper put into the page's world at `document-start`, holding no handler,
   answers a synchronous lookup (a DOM event the script's world dispatches,
   the answer written back as JSON) with a copy of a page value. The
   script's `unsafeWindow` would read through it for names its own world
   lacks. A page that takes the helper gains nothing; it can only lie about
   its own variables, which it can do anyway. That gives AutoPager its
   `config` check and AdsBypasser its page-variable handlers. It cannot
   call page functions or patch the page's prototypes, so it leaves RU
   AdList, h5player's hooks and AdsBypasser's settings page as they are.
3. **Let the user put one script in the page's world.** A switch on the
   install sheet and in the script's settings, off by default, for a script
   that grants `unsafeWindow` or says `@inject-into page`. Its warning names
   what the page could then do with the script's grants: send requests with
   the user's cookies to the hosts the script may reach (listed), read this
   site's `HttpOnly` cookies, open tabs. This is the only option that brings
   back RU AdList's fixes, h5player's hooks and AdsBypasser's settings page.
   The choice belongs to the user, as in Tampermonkey's and Violentmonkey's
   injection modes. Keep the switch apart from the script's code, so an
   update cannot turn it on.

Option 1 is the smallest change and fixes h5player. Option 3 covers every
row here; option 2 adds safety for scripts that only read values, but is
the largest to build. Rejected: injecting the runtime into the page's world
at `document-start`, before the page's scripts. The runtime would keep clean
built-ins, but the script's own code still calls page-replaceable functions
such as `Function.prototype.call` on its GM functions, which hands them to
the page.

### Not tested

- Shortlink sites, so the 25 AdsBypasser handlers that use the page's
  `window` were judged from their code, not run, and Bypass All Shortlinks
  was not exercised.
- The per-site fixes of RU AdList (Russian sites) and AutoPager's comic
  sites: the probe read RU AdList's every-page wrapper, and AutoPager was
  tried on gitea.com only.
- A video in a closed shadow root or with a locked speed, for h5player.
- A signed-in Discord for Undiscord; Maximize Video was not hovered.
- The Apple TV.

## 2026-11-16: three ways back

Built on `feat/userscript-worlds`
([done entry](roadmap/done/2026-11-16-userscript-worlds.md)):
`GM_openInTab` counts as page-safe, the switch Run Among the Page's
Scripts, and a read-only view of the page's values for a script in its own
world (`engine.md`, Userscripts, World). Measured as described under
[How it was measured](#how-it-was-measured).

### The four scripts that lost part of what they do

| Script | Probe | 2026-11-15 | 2026-11-16, defaults | 2026-11-16, switch on |
| --- | --- | --- | --- | --- |
| h5player | `Element.prototype._attachShadow`, `HTMLMediaElement.prototype._rawAddEventListener_` in the page | neither | both, on every page it runs on: it is in the page's world again (`GM_openInTab` is page-safe) | not offered: it is in the page's world already |
| AutoPager | gitea.com/explore/repos: `#Autopage_number…` | missing | present: its Gitea check reads the page's `config` through the view | present |
| AdsBypasser | adsbypasser.github.io/configure.html | "It seems that AdsBypasser is not installed or active" | the same: the settings page calls page functions, which the view does not give | its settings form (the page's `render` ran with the script's `commit`) |
| RU AdList JS Fixes | `Object.getOwnPropertyDescriptor(window, 'videojs')` in the page | none | none: its wrappers patch the page's objects, which the view does not give | an accessor, on every page loaded (w3schools, gitea.com, Wikipedia, the AdsBypasser page) |

No script logged an error in either run. AdsBypasser's 25 handlers that
read page variables (a link's address, a token) get them through the view
now; the two-world test `viewReadsCopies` reads `linkDestUrl` the way they
do. Its handlers that call page functions (`confirmAge`, `jQuery`) still
need the switch. Shortlink sites were not tested, as before.

### The six others that changed world, with the new defaults

| Script | Page | 2026-11-16 |
| --- | --- | --- |
| AC-baidu | bing.com search | works (own world): two columns and its button, as before |
| SearchJumper | bing.com search | works (own world): its engine bar at the left |
| Picviewer CE+ | Wikipedia | not checked: the hover landed on the logo, which it ignores; no error |
| YouTube + | m.youtube.com watch | same: the dislike count (522K) and its settings button; its request to the dislike API answered 200 |
| YouTube Center | m.youtube.com watch | same: nothing to act on (desktop only), no error |
| Hide youtube google ad | installed, not loaded on YouTube this run | not checked; it failed at `document-start` with either rule |

All six grant `GM_xmlhttpRequest` with `unsafeWindow`, so they stay in
their own world, and their `unsafeWindow` is now the view. None of the
visible effects checked changed.

### In WebKit, a hostile page

The test server's `/userscripts/unsafe` replaces `Reflect.apply`,
`Function.prototype.call` and `apply`, `JSON`, `CustomEvent`,
`dispatchEvent` and `addEventListener` before anything else, keeps every
string they are handed, and holds a value, a config object and a function.
With WB unsafeWindow Sample (`unsafeWindow`, `GM_xmlhttpRequest`) the page
showed: "own-world, reads page values, document shared, xhr 200", "Reply
hooks the page sees: 0", "The page sees the script write: no", "Bridge
names the page caught: 0".

### Not checked on 2026-11-16

- The Apple TV.
- Picviewer CE+'s button bar on a hovered image, and Hide youtube google ad
  on YouTube.
- Shortlink sites for AdsBypasser and Bypass All Shortlinks; RU AdList's
  per-site fixes; AutoPager's comic sites; a video in a closed shadow root
  or with a locked speed for h5player.
- The twenty scripts that did not change world: none of the three changes
  touches a script whose grants were page-safe already, except that a
  script's tab now respects Pop-ups Block.

