# One extension could answer another's pending calls

Status: fixed (45877129)

Found by the publishing checks before the repository goes public (an
extension item under LOW), by reading the code. It was not reproduced in the app;
`ExtensionPendingCallTests` (BrowserCore) now tests the rule.

Seen: an answer to `tabs.sendMessage` (`respond`) and the settled value of
an injected function (`injected`) named only a call number, and the app
looked the number up in one list for every extension. A content script of
extension A that guessed the numbers (they count from 1) could answer B's
`tabs.sendMessage` or B's `executeScript` before B's own frame did.

Fix: each pending call keeps the extension that made it
(`ExtensionPendingCalls`), and an answer counts only from that
extension's own handler.
