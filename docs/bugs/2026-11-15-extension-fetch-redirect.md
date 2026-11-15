# An extension's background fetch followed redirects past its host permissions

Status: fixed (45877129)

Found by the publishing checks before the repository goes public, by reading the code, and confirmed in the simulator by
`ExtensionPermissionsTests` before the fix.

Seen: the WB Permissions Extension, allowed on `127.0.0.1`, fetched
`/ext-perms/redirect` there, which redirects to `localhost`. The app
followed the redirect, `localhost` served the request and the extension
read its answer.

Cause: `ExtensionHost` checked the first address against the host
permissions and handed the request to `CappedFetch` with no redirect
check, so the session followed every hop.

Fix: every hop is checked against the hosts the extension holds, and a hop
from https to plain http is refused as for userscripts (`RedirectRule`)
(`FetchRedirectGuard`, now in BrowserCore and shared with `GM_xmlhttpRequest`,
which had its own copy). A refused hop ends the request, and the
extension's `fetch` rejects with "<host> is not in the extension's host
permissions".
