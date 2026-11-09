# The native player sent the page's address to another host after a redirect

Status: fixed (fdf8c97)

Found while checking C17 of the comparison with other TV browsers
([`research/2026-11-08-comparison.md`](../research/2026-11-08-comparison.md)):
hosts that hand out signed media addresses behind a redirector refuse a
request that carries a Referer or an `Origin`.

Cause: the native player gives AVPlayer its headers through
`AVURLAssetHTTPHeaderFieldsKey`, and AVFoundation sends them with every
request of the asset, redirects included. Reproduced by
`PlaybackHardening.testRedirectToAnotherHostDropsTheReferer` on
`/redirect-video?to=other`, whose address answers 302 to the server's
other host: before the fix the MP4 there was requested with the page's full
address as Referer. No `Origin` was seen.

Fixed in the commit that adds `MediaRedirects`: before playing, the browser
asks for the video's first byte itself, follows hops within the host, and
at the first hop to another host gives AVPlayer that address, without the
Referer or the first host's cookies (`MediaRequest.redirectHeaders`). The
subtitle and playlist-sniff requests apply the rule on every hop. A
redirect within the host keeps the Referer
(`testRedirectWithinTheHostKeepsTheReferer`). Left as it is: a playlist on
the first host whose segments redirect to another host one by one
([`engine.md`](../engine.md#video)).
