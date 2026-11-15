# No page loaded with Request Websites As set to Apple TV

Status: fixed (af26a70, 316a20e)

Found while measuring every user agent the app sends, on 2026-11-15, in
the tvOS 27.2 simulator. With Settings > General > Request Websites As (or
This Site's Request As) on Apple TV, a page never loaded: the screen
stayed blank, and the diagnostics log filled with "Redirect check: other
to another site, allowed", about 1,300 lines in a few seconds.

**Cause.** Apple TV mode sends WebKit's own agent, so the tab asks for
`customUserAgent = nil`. `-[WKWebView customUserAgent]` answers an empty
string, not nil, once nothing is set (read with lldb in the running app).
`SiteUserAgent.decide` compared `""` with `nil`, found them different, and
answered "change the agent and send the request again" for every
main-frame load: the request was cancelled, sent again, and cancelled
again, forever. The same empty string reached the native player and
subtitle requests through `userAgentInUse` as an empty `User-Agent`.

**Reproduced** by `UserAgentSwitchTests.emptyIsWebKitsOwn` (BrowserCore),
which fails on the old comparison, and by the UI test
`UserAgentTests/testAppleTVIsWebKitsOwn`, whose page never reported.

**Fix.** `SiteUserAgent.decide` treats an empty agent as WebKit's own,
the same as nil, and `BrowserWebView.customUserAgent` and
`userAgentInUse` turn WebKit's empty answer into nil, so no caller sees
it.
