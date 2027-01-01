# Links from X stop at t.co while automatic redirects are blocked

Status: fixed (6a0ad838)

Found on 2027-01-01 by reading the code, after the
[news round](../research/2027-01-01-news-from-other-browsers.md#1-links-from-x-stop-at-tco)
came across the same report for wBlock
([issue 1297](https://github.com/0xCUB3/wBlock/issues/1297)). With Block
Automatic Redirects on (it is off by default), a link chosen on X would stop
at its `t.co` page, its next step blocked as an automatic redirect.

**Cause.** X sends every outside link through `t.co`. To a browser, `t.co`
answers with a page whose script goes on to the site. The click was used up
by then, so the step to a third site looked like one nobody had asked for.
Bing, Brave Search and DuckDuckGo work the same way and were known.

**Fix.** `t.co` is one of the forwarding pages
(`RedirectGuard.isSearchBounce`). It may send the tab on only when a load the
user started brought it there, as for the others.

Tests: `AutomaticRedirectsTests` (the clicked `t.co` link goes on; `t.co`'s
front page and a look-alike host do not). Not tried on X itself.
