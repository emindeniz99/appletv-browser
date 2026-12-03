# A page reads the launch's secret names through a frame it prepared

Status: open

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
  same way.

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

**Not run in the tvOS simulator or in the app.** The autoplay and toolbar
effects are read from the code; the probe shows only that the client world
takes the page's event.

What was ruled out: `window.open` gives a page no such window
(`createWebViewWith` returns nil, so the page gets `null`). No function the
page can reach holds the channel in its source, and `caller` leads nowhere
from the page's code.

## Suggested fix

Two parts.

1. Make the names worthless to compare (small to medium). A new channel
   for each main-frame navigation, in the shim, the bridge and
   `mediaState` together; the web view already replaces its page scripts
   at each navigation. The userscript token and the page-value event the
   same way, per web view at least.
2. Keep a prepared window from undermining the page-world scripts
   (medium). Measure whether the app can turn on WebKit's
   `ShouldInjectUserScriptsInInitialEmptyDocument`. With it the shim runs
   in the first empty document, before any page script reaches the window,
   and its second run in the kept window must skip. Without it, a session
   tell cannot count as the user's press for Autoplay.

With the fix: `/browser-names` gets a frame prepared before its first
load, and `PageIsolationTests` fails when the page reads an event type or a
handler name there.
