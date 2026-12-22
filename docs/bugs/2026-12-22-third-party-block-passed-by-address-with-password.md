# A page gets past Third-Party Requests with an allowed host's name before an @

Status: open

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

## Suggested fix (small)

Accept only a port after the colon: one pattern that ends in `/` and one
in `:[0-9]+/`. A user name of digits still has an `@` before the slash, so
neither matches it. For the video patterns, keep `[^?#]*` before the
ending and allow only `?` or the end after it. A player that names its
stream inside a query then needs its host allowed, so check the preset on
the video test pages.
