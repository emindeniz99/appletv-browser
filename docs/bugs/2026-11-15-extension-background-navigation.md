# An extension's background page could load a website in its main frame

Status: fixed (45877129)

Found by the publishing checks before the repository goes public (an
extension item under LOW), by reading the code. It was not reproduced in the app;
`ExtensionBackgroundNavigationTests` (BrowserCore) now tests the rule.

Seen: `ExtensionBackground` set a navigation delegate but no policy, and
took any main-frame post to `__wbExtBg`. The background page could move
its main frame to a website (`location = …`), whose page then got the
shim at document start and could post to the handler with the
extension's API.

Fix: the background's main frame stays on its own extension's
`wbext://` pages; frames may load websites, as before
(`ExtensionBackgroundPolicy.allows`). The handler takes posts only from a
main frame on the extension's own origin, as the popup and options pages
already did.
