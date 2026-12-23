# A page gets past Third-Party Requests with an allowed host's name before an @

Status: fixed (1e3a5bc9)

Found on 2026-12-22 by the review of everything since `00282b28`
([audit](../audits/2026-12-22-review-since-1203.md), L3), low. Line
numbers are main `70ccaf23`.

## What happens

This Site > Third-Party Requests is on Block for a site, with one host
allowed, say `allowed.example`. The page asks for
`http://allowed.example:x@tracker.example/p.gif`. That address goes to
`tracker.example`, with `allowed.example` as a user name, and the list lets
it through. The page can reach any host this way.

It needs at least one allowed host, and the page must know one. That is
usually easy: it is the host of the page's own player.

In Block, Allow Video there is a second way with no allowed host:
`https://tracker.example/p?q=.mp4` passes, since the stream file patterns
match anywhere in the address.

## Cause

`ThirdPartyRules.hostPattern`
(`Packages/BrowserCore/Sources/BrowserCore/SiteRules.swift:94`) ends in
`[:/]`, and WebKit matches the address with its user name and password. So
`allowed.example:` before the `@` looks like a host with a port. The same
pattern is used in `if-frame-url` (`:75`), which was not tried.
`videoFilePatterns` have no anchor at the end of the path.

## Measured

[`page.swift`](../research/2026-12-22-security-review-checks/page.swift)
compiles the app's own list in the Mac's WebKit and asks for four pictures
from another site. The plain address and the one with only a user name
were stopped. The one with a password arrived, and in the video mode the
one with `?q=.mp4` too
([`results.log`](../research/2026-12-22-security-review-checks/results.log)).

## Fix

A host pattern ends in `(:[0-9]+)?/` (`ThirdPartyRules.hostEnd`), for the
request and for `if-frame-url`. An extension's network rules used the same
`[/:]` for `requestDomains`, `excludedRequestDomains` and `||site^`, so an
allow rule there had the same hole; they use `hostEnd` too.

The stream file patterns count in the address's path only, never in the
host or the query. The ending may still stand inside the path
(`/film.mp4/init-1`), as packagers write it, so this is looser than the
review suggested. A player whose stream is named only in a query needs its
host allowed. A page that works with a tracker can still name the
tracker's path `x.mp4`: the preset lets every host send streams, by design.

Run again in the Mac's WebKit with
[`page.swift`](../research/2026-12-22-security-review-checks/page.swift):
none of the four addresses arrived. With `localhost` allowed, the plain
address with its port arrived, and in the video mode `film.mp4`,
`film.mp4/init`, `a.ts` and `a.ts?x=1` did while `q?u=film.mp4` did not.
Tests: `ThirdPartyRulesTests`, `DeclarativeNetRequest`'s in
`ExtensionExtrasTests`, `SiteRulesTests`.

The block lists' own exceptions (`@@||site^`) come from the vendored
converter, which also ends a site in `[/:]`. It is kept byte for byte, so
that is not changed here: a page could pass a request to an exempted site's
name as a user name there too.
