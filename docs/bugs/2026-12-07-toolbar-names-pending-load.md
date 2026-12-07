# The toolbar names a site whose page is not on screen yet

Status: open

Found in the Webby audit
([`research/2026-12-07-webby-audit-core.md`](../research/2026-12-07-webby-audit-core.md),
finding 1). Seen in a tvOS 27.2 simulator.

## What happens

A page starts a load of another site. Until that site answers, the old page
stays on screen and keeps running, but the reading pill and the toolbar
already show the other site's name, with its lock when the address is
`https`. A load that hangs keeps the wrong name up until WebKit gives up.

In the simulator, `/race` from
[`core_probe_pages.py`](../research/2026-12-07-webby-audit/core_probe_pages.py)
on `127.0.0.1` sends itself to `localhost/hang`, which answers after 40 s.
Two seconds in, the page still reads "Waiting for localhost" and its title is
"Race", while the pill says "localhost, Not secure, Loading".

## Cause

`BrowserTab.webView(_:shouldStartLoad:kind:destination:)` sets `url` to the
target of every main-frame http(s) navigation as it starts
(`BrowserTab.swift:1875-1879`, from Webby), and `syncFromEngine` copies
`webView.url`, which names the load in progress (lines 1752-1756). The
toolbar and the pill show `tab.shownAddress`, which is that `url`
(`BrowserViewController.swift:3447-3465`).

The sign-in prompt is not affected: it names the origin the page's own
script reports (test page 8a, `/signin-race`).

## Fix

Show `committedPage` while a load the page started is pending, and the
target only for a load the browser started (`load(_:)`, a typed address, a
link the user clicked). A test should load a page that navigates itself to a
host that never answers and check the toolbar's host.
