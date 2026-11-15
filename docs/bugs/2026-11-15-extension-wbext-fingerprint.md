# Pages could tell which extensions were installed from wbext: answers

Status: fixed (45877129)

Found by the publishing checks before the repository goes public (an
extension item under LOW), by reading the code. It was not reproduced in the app;
`ExtensionResourceAccessTests` (BrowserCore) now tests the rule.

Seen: in a tab, `wbext://<id>/<file>` answered 404 for an extension that
is not installed and 403 for a file an installed one does not offer. An
extension's id comes from its address, so a page could try the ids of
known extensions and list the ones installed.

Fix: a tab gets the same 404 for both (`ExtensionResourceAccess.status`);
only a web-accessible file answers.
