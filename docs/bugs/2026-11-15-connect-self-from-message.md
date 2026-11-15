# `@connect self` took the page's address from the message

Status: fixed (b83acac6)

Found by the publishing checks before the repository goes public, by
reading the code, and confirmed in `UserscriptBridgeTests`.

Seen: `UserscriptRequest` read the page for `@connect self` from the
message body's `page` field, which the script's runtime filled with
`location.href`. A message `{op: "xhr", url: "https://bank.example/…",
page: "https://bank.example/"}` was let through to that host by a script
with `@connect self`. A page that held the script's handler (see
docs/bugs/2026-11-15-page-takes-userscript-bridge.md) could name any site
there.

Cause: the body is whatever posted it; only WebKit's record of the frame
(`WKFrameInfo`, given with the message) says where it came from.

Fix: `UserscriptMessage(body:page:)` takes the page from the caller, and
`UserscriptHost.handle` passes the frame's document address
(`WebKitFrameInfo.documentURL`: its request's address, else its security
origin). The runtime no longer sends `page`.
