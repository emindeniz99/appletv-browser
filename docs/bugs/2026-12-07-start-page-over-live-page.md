# The start page from Home leaves the page playing and navigating under it

Status: open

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
