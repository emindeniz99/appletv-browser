# Block lists and userscript files followed a redirect to plain http

Status: fixed (1387d4ff)

Found by reading, in the tracked-sources check of 2026-12-17
([`research/2026-12-17-tracked-sources.md`](../research/2026-12-17-tracked-sources.md#1-the-https-rule-sees-only-the-first-address)),
after wBlock started checking the redirects of its include fetches.
Confirmed by `BlocklistRefreshFetchTests` and `CappedFetchTests` before the
fix: an https list that redirected to plain http came back as a good list,
and the http copy was read.

Cause: `BlocklistLibrary.fetch` checked `url.scheme == "https"` (or
`CustomBlocklists.isSecure` for a list added by address) on the address it
asked for, and handed the request to `CappedFetch` with no redirect rule.
The app's `Info.plist` sets `NSAllowsArbitraryLoads`, so URLSession followed
a redirect from https to plain http, and the body of the http hop passed.
Every list, catalog and `!#include` file goes through that function. A
list's trusted scriptlets run as page code, so nobody on the network path
may write one. `UserscriptInstaller.dependency` checked a `@require` or
`@resource` address the same way before the fetch, and the fetch then
followed any redirect; a `@require` with an integrity fragment was still
caught by its hash.

The risk was small: a network attacker cannot forge a redirect inside
HTTPS, so the list's own server or its CDN had to send the downgrade first.

The same class was fixed for extensions' and userscripts' own requests in
[`2026-11-15-extension-fetch-redirect.md`](2026-11-15-extension-fetch-redirect.md).

Fix: the rule holds for every redirect. `CappedFetch.data(onlyTo:)` checks
the first address and each hop against the caller's rule
(`FetchRedirectGuard`) and throws `CappedFetch.Failure.refused`. The block
list fetch moved to BrowserCore (`BlocklistRefresh.fetch`) with its rule
(`BlocklistRefresh.allows`); a refused hop fails the list with "it
redirected to an address that is not HTTPS", and the cached copy stays. A
userscript's files use `UserscriptDependency.allows`; the install sheet says
"<address> is not an https address" for the hop refused.

For the class: `CappedFetch.data` with no redirect rule of the caller's now
refuses a hop from https to plain http. A new fetch with an https rule is
covered without doing anything; one whose rule allows some http (a list on
the loopback, a script's own host) passes it as `onlyTo`. That also covers
the other requests that checked a scheme on the first address only: site
icons (never over http for an https page), the update check, and installs
from an https address. Searched with `scheme == "https"` and every
`CappedFetch.data` call; the native player's requests keep their own rule
(`MediaRedirects`), which treats a hop to plain http as another host and
drops the page's headers for it.
