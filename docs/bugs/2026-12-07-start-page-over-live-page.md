# The start page from Home leaves the page playing and navigating under it

Status: fixed (3dc0765d, 21ced81a)

Found in the Webby audit
([`research/2026-12-07-webby-audit-core.md`](../research/2026-12-07-webby-audit-core.md),
finding 2). Read from the code; not run.

## What happens

With no home page set, Home shows the start page over the tab, and the page
the tab had keeps running underneath. Its sound and video play on behind the
start page. If the page navigates by itself (a meta refresh, a script
redirect, a player that moves to the next item), the tab leaves the start page
and shows the page again without anyone pressing anything.

Home runs from Siri's "Start Page" (`BrowserViewController.swift:4090`) and
the phone remote's Home (`PhoneRemote.swift:1143-1144`).

## Cause

`BrowserTab.showStartPage()` (`BrowserTab.swift:887-900`, from Webby) stops
the load in progress and sets `url` to nil, but keeps the engine's page so
Back can return to it (`resumeFromStartPage`). Nothing suspends that page's
media: `followCoveringScreen` suspends media only for a presented screen over
a page, not for the start page (`BrowserViewController.swift:3997`). And
`shouldStartLoad` sets `url` for any main-frame navigation
(`BrowserTab.swift:1875-1879`), so `isStartPage` turns false and
`syncContent` takes the start page away.

## Fix

Suspend the page's media while the start page covers it (a new
`MediaSuspension` reason, lifted in `resumeFromStartPage` and on a load), and
refuse or hold main-frame loads the page starts while `url` is nil.

## Reproduced

On 2026-12-08 in the tvOS 27.2 simulator, with the app built from main
(`c804d1a7`): `ClosedPagesTests/testStartPageFromHomeHoldsThePageUnderIt`
opens `/audio?autoplay=1&report=<id>&go=20`, which plays the test tone and
sends itself to `/audio` again 20 s after its load, and presses Home from a
paired phone. It failed three ways: the page reported `playing` 3.8 s after
Home; its own load went ahead under the start page (the new page reported
`ready`); and focus was back on the page, so the start page had gone.

## Fix

- **The sound.** `showStartPage` suspends the page's media for a new reason,
  `MediaSuspension.startPage` (paused on a WebKit that cannot suspend), and
  Back from the start page (`resumeFromStartPage`), the next document's
  commit, or the page coming back after a load that did not happen lift it.
  A load from the start page does not lift it: the old page shows until the
  new one commits, quiet.
- **The page's own loads.** While the start page covers a page
  (`url == nil` with a page in the engine), `shouldStartLoad` refuses a
  main-frame navigation that is not the browser's own (`ShownAddress`, the
  rule bug
  [`toolbar-names-pending-load`](2026-12-07-toolbar-names-pending-load.md)
  added). Refused rather than held: the user comes back to the page as it
  was, and a meta refresh or a player's next item that had to wait for them
  would run at a moment they did not choose. The diagnostics log says
  "Start page: refused a load the page under it started".

Afterwards the same test passes: the page is quiet from Home, its `go`
report comes and no `ready` follows, the start page stays, and Back brings
the page back playing.

### The class

Each covering screen keeps its own suspension reason, listed in
`MediaSuspension`; the start page was the one cover without one. The test
covers what a page can do under a cover: sound, and its own navigation.
