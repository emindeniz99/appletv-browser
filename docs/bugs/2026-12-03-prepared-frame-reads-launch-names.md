# A page reads the launch's secret names through a frame it prepared

Status: fixed (3497d676)

Found on 2026-12-03 by the security review of everything since `603f6ef`
([audit](../audits/2026-12-03-review-since-1116.md), M1), medium. Line
numbers are main `00282b28`.

## What happens

The video shim runs among the page's scripts in every frame
(`Browser/Engine/BrowserWebView.swift:179`). It tells the browser's worlds
with events whose type starts with a channel made at random once per launch
(`Browser/Browser/PageScripts.swift:49`). The shim keeps the channel out of
the page's reach by taking `Reflect.apply`, `dispatchEvent` and `Event`
"before the page can replace it" (`PageScripts.swift:59-68`).

A page can replace them first, in a frame:

1. The page adds an `iframe` whose `src` is a page of its own origin.
2. Until that address answers, the frame holds WebKit's first empty
   document. WebKit gives that document no user scripts, and the page
   reaches its window (`iframe.contentWindow`).
3. The page replaces `Event` in that window.
4. The answer commits. For a same-origin load WebKit keeps the window of
   the first empty document, with what the page put there. The shim runs
   in it at document start and takes the page's `Event`.
5. The page calls a shim function in the frame, such as the
   `webkitDisplayingFullscreen` getter, and reads the type of the event
   the shim makes: `<channel>native`.

Ten lines of script, with no click.

## What the page gets

- **A name that links visits.** The channel is the same in every tab,
  private tab and profile until the app restarts. Two sites that compare
  it know they saw the same Apple TV in the same launch. One site sees the
  same value in a private tab and in a normal one. Clear Cookies & Website
  Data does not change it. This is the class of
  [`userscript-hook-name-links-sites`](2026-11-16-userscript-hook-name-links-sites.md),
  without a userscript.
- **A Play/Pause press it can fake.** The media session chain tells
  `mediaState` with `<channel>session.play` on the window
  (`PageScripts.swift:545-553`). The page can now send that event itself.
  The app takes it for the page's own Play/Pause handler having run
  (`Browser/Browser/BrowserTab.swift:2256-2265`): it sets
  `lastMediaGesture`, so This Site > Autoplay > Block lets the page's next
  `play()` through for three seconds (`AutoplayGuard`), and two such tells
  within half a second raise the toolbar
  (`Browser/Browser/BrowserViewController.swift:5385-5395`).
- **A page-world userscript's handler**, when one that posts to the app is
  installed and runs in frames. Its binding looks the handler up at
  document start
  (`Packages/BrowserCore/Sources/BrowserCore/UserscriptRuntime.swift:252-256`),
  through a `messageHandlers` getter the page replaced in the prepared
  window. The page reads the name `__wbUS_<launch token>_<id>`
  (`Browser/Userscripts/UserscriptLibrary.swift:47`, `:64`), the same on
  every site in a launch, and takes the handler of a script that goes in
  at document start, which [`privacy.md`](../privacy.md) calls out of a
  page's reach. The page-value helper's event name (`:55`) can be read the
  same way. The `<id>` is the script's install id, a UUID kept in the
  profile's records, the same in every launch and on every Apple TV a
  backup or iCloud brings the script to (found by the fix, 2026-12-03), so
  that part of the name lasts longer than the launch.

## How it was checked

[`research/2026-12-03-prepared-window-probe`](../research/2026-12-03-prepared-window-probe/Probe.swift)
is a command-line program for the Mac. It builds the shim from the app's
own `PageFunctions.swift`, as `PageScripts.videoShim` does, and serves a
page that makes three frames. Its
[`results.log`](../research/2026-12-03-prepared-window-probe/results.log),
on the Mac's WebKit (macOS 27.2.1):

| Frame | Shim there at once | Window kept through the load | Page read the channel | Page read the handler's name | Client world took the page's own tell |
| --- | --- | --- | --- | --- | --- |
| prepared (a `src` that answers after 300 ms) | no | yes | yes | yes | yes |
| control (the same, untouched) | no | no mark set | no | no | no |
| blank first (no `src`, prepared, then sent to the address) | yes | no | no | no | no |

The third row is the case the earlier fix measured
([`video-bridge-names-identify-browser`](2026-11-21-video-bridge-names-identify-browser.md):
"The browser's page-world script runs in a fresh `about:blank` frame
before the page can touch it"). It holds for a frame with no `src`. It does
not hold for a frame whose first load is still on its way.

**Not run in the tvOS simulator or in the app** by the review; both are
below. The autoplay and toolbar effects are read from the code; the probe
shows only that the client world takes the page's event. The probe
measures WebKit, not the app: it composes the shim and a listener as main
had them at `00282b28`, so run again with the fix in place (2026-12-03) it
reports the same rows.

What was ruled out: `window.open` gives a page no such window
(`createWebViewWith` returns nil, so the page gets `null`). No function the
page can reach holds the channel in its source, and `caller` leads nowhere
from the page's code.

## Reproduced in tvOS and in the app

[`research/2026-12-03-prepared-frame-fix`](../research/2026-12-03-prepared-frame-fix/TVProbe.swift)
is the same probe as a one-file tvOS app, run in the tvOS 27.2 simulator
([`results.log`](../research/2026-12-03-prepared-frame-fix/results.log)).
tvOS's WebKit behaves as the Mac's: the prepared frame had no shim at once,
kept the page's mark through the load, and the page read the channel and
the handler's name; the client world took the page's own tell. The control
frame and the blank-first frame gave the page nothing.

Three UI tests reproduce it in the app (commit `f9d2a56d`), and all three
failed on main in the tvOS 27.2 simulator on 2026-12-03:

- `PageIsolationTests.testAPreparedFrameLinksNothingAndFakesNoPress`
  opens `/browser-names?prepared=1` ([`test-pages.md`](../test-pages.md),
  row 12j). The page read the channel (`marked=1`, one channel, `forged=8`)
  and the two tells it sent 250 ms apart raised the toolbar on the first
  step.
- `PageIsolationTests.testAPreparedFrameGetsNoLaunchNameOfAUserscript`
  installs WB Frame Hook Sample, a page-world userscript that runs from
  document start in frames, and opens `/userscripts/frames` (row 20f). In
  the prepared frame the page read `__wbUS_<launch token>_<install id>`
  and, through `caller`, the script's secret and its hook's name
  (`hook=2`). The script still got its answer (`answered=1`).
- `PageIsolationTests.testTwoSitesFindNoNameOfAPageWorldScript`, with
  `/userscripts/hooks` now walking `caller`, failed in a window the page
  did not prepare: see
  [`userscript-wrapper-source-through-caller`](2026-12-03-userscript-wrapper-source-through-caller.md),
  which the sweep below found.

## The ways compared

What must keep working: a page's full-screen requests reach the native
player, from frames too; Play Video and the hand-back; the page believes
its video is full screen while the native player shows it; a Play/Pause
press over a page with its own media session handlers still runs them,
reaches the app, and two raise the toolbar; Autoplay > Block lets a pressed
page play; userscripts among the page's scripts keep their GM functions.

| Way | Closes | Leaves | Cost and risk | Checked |
| --- | --- | --- | --- | --- |
| (a) WebKit gives the first empty document the user scripts (`ShouldInjectUserScriptsInInitialEmptyDocument`), and the second run in the kept window skips | the prepared window, for every page-world script | nothing, if it could be had | Not reachable. It is a WebCore setting only (`Source/WebCore/page/Settings.yaml`, default off); `UnifiedWebPreferences.yaml` has no such key, so no `WKPreferences` key, public or private, sets it. tvOS 27.2's `_features`, `_experimentalFeatures` and `_internalDebugFeatures` (552, 203 and 136 keys) name nothing of the kind. Even so, every user script would run twice in every frame with a `src`, and the client world's scripts, whose guards are names on `window`, could skip their second run and keep their listeners on the empty document (not measured: the setting cannot be had) | WebKit's source on GitHub (2026-12-03); the probe's `features` lines |
| (b) A channel for each main-frame navigation; the userscript handlers' names and the page-value event too, the handler's name keyed so it holds no install id | linking: what a page reads names that one load | the page still reads that load's names, and with the channel could send the media session chain's tell | WebKit gets the base scripts again (about 200 KB, most of it the cookie banner script) at each navigation that leaves the document, where before it got them only when the page's add-on scripts changed; a page-world userscript gets a new handler at each navigation | UI tests |
| (c) A media session tell from the page's world does not count as the user's press | the forged press | the linking | The app cannot see the press itself: on the TV tvOS gives it to WebKit's player as a MediaRemote command ([`MediaDoublePress`](../../Packages/BrowserCore/Sources/BrowserCore/MediaDoublePress.swift)), so there is no record of the app's own to check the tell against. Dropping the tell from pages with their own handlers breaks the double press and Autoplay > Block there, which design C of [`held-play-pause-missed`](2026-11-08-held-play-pause-missed.md) fixed | reading |
| (d) The shim refuses to run, or runs without the channel, in a window that is not pristine | the prepared window for the shim | | Not possible. Everything the shim could test (a mark, `toString`, a built-in's identity, `performance`) is a property the page replaced first. The client world shares only the DOM, and sees nothing of the reuse that the page cannot also forge | reading |
| (e) **The browser's world keeps WebKit's own media session handlers; the shim only keeps the page's and runs them when that world asks (chosen, with (b))** | the forged press: a press reaches the app only through a function of the browser's world that WebKit called | (b)'s part | The page's handler runs a microtask later, still inside WebKit's call. Run at once from the shim's listener it read the channel from `window.event.type`; after a microtask `window.event` was gone (the probe's `event` line) | package tests, UI tests, probe |

(e) is (c) done another way: it keeps the press, and takes from the page's
world the one tell the app took for the user's act. The other tells (a
video's or element's full-screen request, the question whether a video
shows in the native player, a page setting or removing its own handler)
each stand for a call the page can make anyway, so a page that sends them
itself gains nothing. (b) and (e) together close the class for the shim.

**Choice:** (b) and (e). **Runner-up:** (b) with (c) as written, the tell
no longer counted. It is a smaller change, but the toolbar's double press
and Autoplay > Block's press stop working on every site that sets its own
media session handlers, YouTube among them.

What other engines do: WebKit's own web extensions inject their content
scripts as the same user scripts, so they miss the first empty document
too (`LocalFrame::injectUserScripts` returns before it unless the WebCore
setting is on); older copies of the legacy `WebView` turn the setting on
(`WebView.mm`). No other browser was measured. The way out here is to keep
secrets and acts out of the page's world, as the 2026-12-01 fix did for the
bridge.

## Fixed

- **Page-world names per navigation** (`PageWorldNames`): the web view
  makes new names whenever the main frame leaves the document
  (`BrowserWebView.willLoadPage`; a fragment step keeps them,
  `PageWorldNames.staysInDocument`) and gives WebKit its base scripts
  again with them (`applyPageScripts`). The channel of the shim, the
  bridge and `mediaState`, the userscript handlers' token and the
  page-value event come from there. A handler's name is the token and an
  HMAC of the token and the script's id under a key that never leaves the
  app (`UserscriptRuntime.handlerName`), so it holds no install id; the
  app finds the script by working the HMAC out again
  (`UserscriptRuntime.scriptID(ofHandler:)`). A WebKit that cannot replace
  user scripts keeps the names the web view was made with.
- **No press from the page's world** (`PageFunctions.mediaSessionChain`,
  `PageScripts.mediaState`): the browser's `play` and `pause` handlers stay
  in WebKit's slot. A page's own handler is kept in the page's world, which
  tells the browser's world that the page has one ('session.set.',
  'session.unset.'). On a press WebKit calls the browser's handler, which
  tells the app and either plays or pauses as before or asks the shim to
  run the page's handler ('session.run.'), after a microtask. The shim
  keeps the chain out where no client world runs the browser's handlers.
- With the fix, merged with main at `8390168d`, in the tvOS 27.2
  simulator on 2026-12-04: the 130 package tests of the changed suites
  passed, among them `MediaSessionChainScriptTests` (nothing the page's
  world sends is a press) and `PageWorldNamesTests`. `PageIsolationTests`
  passed 17 of 18 in the whole class: `testAPreparedFrameLinksNothingAndFakesNoPress` (three
  loads, three channels, no toolbar), `testAPreparedFrameGetsNoLaunchNameOfAUserscript`
  (no part shared between two sites, `hook=0`, the script answered in the
  prepared frame), `testTwoSitesFindNoNameOfAPageWorldScript` and
  `testTheNativePlayerLeavesNoTraceOnThePagesVideo` among them.
  `testThePageFindsNoNameOfTheBrowsersStartScript` found, besides the
  shim's eight functions, `navigator.getBattery` and
  `navigator.privateAttribution`, which the privacy list's generic
  `set-constant` scriptlets replace; `webkit` was `undefined` and no name
  was found. The scriptlets reach a page when the lists' advanced rules
  engine is ready as the page starts (`AdvancedBlocker.scripts`, read at
  the main frame's navigation, the same code on main and here). After an
  install that takes the first launches: the lists are read and compiled
  group by group. On 2026-12-01 the case ran with one other case right
  after an install; in the whole class it ran after twelve, with the lists
  compiled. Run again on 2026-12-04 with one other case after an install,
  the app's log shows the groups still compiling and no advanced rules
  looked up for the page, so no scriptlet went into it. So neither the names per navigation nor the chain changed where or
  when scriptlets run; the case had a gap. It now runs with blocking off
  and must find exactly the shim's eight, and
  `testThePageFindsNoNameOfTheBrowsersStartScriptWithBlockingOn` keeps
  blocking on, finds no name of the browser's, and allows the lists'
  scriptlets' functions as listed. Both passed on 2026-12-04. `FocusTransitions`
  `testDoublePlayPauseKeepsThePagesOwnMediaHandlers` (the page's own
  handler ran, two presses raised the toolbar),
  `testDoublePlayPauseRaisesTheToolbarWhileMediaPlays`,
  `testPageFullScreenOpensTheNativePlayer`,
  `testSitesPlayerKeepsThePageFullScreen` and `testNativePlayer`;
  `PlaybackHardening` `testPlayVideoReachesAVideoInASameOriginFrame` and
  `testStartedVideoOpensTheNativePlayerOnItsSite`; and `InstallSheetTests`
  `testUnsafeWindowWithRequestsRunsInItsOwnWorld` (a userscript in its own
  world, with its request and the page-value helper) all passed.
- No round trip is added on the way to full screen: the shim's
  full-screen tells are the same one synchronous event as before.

### What a site with its own media session handlers sees

Measured in the Mac's WebKit with the chain as the app runs it
([`ChainProbe.swift`](../research/2026-12-03-prepared-frame-fix/ChainProbe.swift),
[`chain-results.log`](../research/2026-12-03-prepared-frame-fix/chain-results.log);
the Mac has no Play/Pause press to send, so the probe calls the browser's
handler as WebKit would):

- **When its handler runs.** A microtask after the browser's handler, in
  the same task as WebKit's call: 301 presses, each its own task, all ran
  the page's handler within the clock's 1 ms step, and 20 000 presses in one
  task cost 0.6 to 0.85 µs each with the page's handler and 0.05 to 0.1 µs
  without one, on a Mac at load average 170 to 190. Before, it ran inside
  WebKit's call, right after the wrapper told the browser. Nothing a person
  could see; not timed on the Apple TV, whose slower CPU may make it a few
  microseconds.
- **What it gets.** The same as from WebKit: `{action: "play"}` (or
  `"pause"`), `this` as WebKit gives a callback (the window for a sloppy
  function), no `window.event`, and an exception it throws reaches the
  page's `error` event. `setActionHandler` returns nothing and throws the
  same `TypeError` for a missing or wrong handler.
- **What changed for it.** Its handler is no longer the one in WebKit's
  slot; the browser's is, which no page can read. A page that removes its
  handler gets the browser's play and pause back, as before. A handler set
  through another frame's `setActionHandler` on this frame's session goes
  into WebKit's slot as it is, so a press there runs only the page's handler
  and the app hears nothing; before, that frame's wrapper told its own
  frame. Its `seekforward`, `seekbackward` and `seekto` handlers are as
  before.
- **What it can do with the channel** it read in a frame it prepared:
  run its own handler, or tell the browser it has one or not. Not press
  Play/Pause: the app hears a press only from the browser's handler.

## The class swept

Every script the app puts into a page's own world, and what it takes at
document start or keeps longer than one document:

| Script | Built-ins taken at document start | Kept beyond one document | Now |
| --- | --- | --- | --- |
| Video shim, every frame | `Reflect.apply`, `dispatchEvent`, `addEventListener`, `Event` and its `stopImmediatePropagation`, `queueMicrotask` | the channel (per launch) | per navigation; no tell is a press |
| Userscript binding (page world, document start) | the `messageHandlers` getter, through `window.webkit` | handler name: launch token and install id | per navigation, keyed HMAC |
| Userscript wrapper and runtime (page world) | many, in its strict core | the secret and the hook's name, per launch, in the wrapper's source | still per launch, but no page function is called from sloppy code that holds them: the address check is strict ([bug](2026-12-03-userscript-wrapper-source-through-caller.md)) |
| Page-value helper (page world, document start, strict) | `addEventListener`, `dispatchEvent`, `CustomEvent`, `JSON` and more | its event (per launch) | per navigation |
| Block lists' scriptlets | the scriptlets' own | nothing of the browser's | main frame only, which no page prepares; listed |
| An extension's `world: "MAIN"` script | the extension's own | nothing of the browser's | listed |
| Evaluations in the page's world (icons, manifest, share picture, user agent, cookie banner snippets, `GM_addElement`, userscript answers) | none: they run after the page's scripts | a userscript answer names the hook and the secret | the answer calls the hook directly and hands the secret to no function of the page's; listed |
| The extensions' handler names (`ExtensionLibrary.launchToken`) | | per launch | in each extension's own world only, never the page's; listed |

`scripts/lint/page-world.py` (`mise run lint`, `lint:page-world`) keeps
it so: every place that puts a script into the page's world must be in
`scripts/lint/page-world.allow` with the test that tries it in a prepared
frame (which must exist) or the reason no page can prepare its window, and
a random value kept in a property or a `static` fails unless it is listed
with the reason it never reaches a page's world.

## What is left

- **A page-world userscript's handler**, in a frame the page prepared: the
  page reads that load's handler name and can take the handler, as it
  already could from a script that goes in at document end. It can then use
  the script's page-safe grants (its values, menu commands and notices, tab
  objects, a tab after a click); with Run Among the Page's Scripts on,
  every grant, as the switch's warning says. [`privacy.md`](../privacy.md)
  no longer says a script that goes in at document start is out of reach.
- **The shim's channel**, in a frame the page prepared: the page reads it
  for that load and can send the shim's other tells, each no more than a
  call it can make anyway.
- **On a WebKit without content worlds** the bridge runs in the page's
  world with its handler there, as before 2026-12-01, and no client world
  runs the browser's media session handlers, so the shim leaves the page's
  own as they are.
- What
  [`video-bridge-names-identify-browser`](2026-11-21-video-bridge-names-identify-browser.md)
  leaves is unchanged: the shim's functions show their source.
- The TV: [`device-checklist.md`](../device-checklist.md), item 26.
