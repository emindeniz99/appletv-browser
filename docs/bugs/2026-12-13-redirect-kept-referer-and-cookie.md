# A redirect to another host kept the page's Referer and cookie

Status: fixed (a79d6164)

Found on 2026-12-13 while making the native player's loader follow the
video's first hop itself (`fix(video): stop spending the video's address
before playback`). `PlaybackHardening.testRedirectToAnotherHostDropsTheReferer`
then saw the page's Referer arrive at the other host.

## Cause

The native player follows some redirects itself: the loader's ranges and
playlists, the subtitles and the playlist sniff. Their requests carry
headers set by hand (Referer, cookie), and URLSession copies those onto
every hop. `MediaRedirects.applying` meant to keep only what
`MediaRequest.redirectHeaders` allows on the next hop, and did it by
setting `allHTTPHeaderFields` to that set. Setting `allHTTPHeaderFields`
adds and replaces fields but removes none, so the Referer, the cookie
and the Origin all went on to the other host. A unit test against the
old code showed all three kept.

Before the loader followed the first hop, the browser's own first-hop
check stopped at a hop to another host, so the leak was limited to the
subtitles, the sniff and redirects later in a stream.

## Fix

`MediaRequest.redirected` removes each field the rule drops by name.
`RedirectRequestTests` (BrowserCore) checks a hop to another host and one
within the host; the UI test above checks the loader's hop end to end.

## What would have caught it

A test of what arrives at the other host, not of the header set the rule
returns. `redirectHeaders` had unit tests and was right; the line that
applied it was never checked.
