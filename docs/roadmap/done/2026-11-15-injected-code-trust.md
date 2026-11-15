# Trust for code the browser injects: scriptlets, userscript worlds, the install sheet

Four findings of the publishing checks before the repository goes public,
fixed on 2026-11-15, branch `fix/injected-code-trust`. Each was found by
reading the code and confirmed with a failing test before its fix. The
rules are in [`engine.md`](../../engine.md) (Trusted rules from a list
added by address; Userscripts) and [`privacy.md`](../../privacy.md)
(Userscripts and extensions).

- **Trusted scriptlets behind a comma.** A block list nobody vouched for
  could run `trusted-create-element` (any JavaScript) by writing
  `#%#//scriptlet(,'trusted-…')`: the gate tested the text, the parser
  skips the comma. `ScriptletTrust` (now in BrowserBlocking, with
  `GroupConversion.prepare`) reads each line with the converter's own code
  and judges the name the parser produces, in any case and in uBO's and
  Adblock Plus's converted forms
  ([bug](../../bugs/2026-11-15-trusted-scriptlet-comma.md)).
- **The page and the GM bridge.** A userscript granting `unsafeWindow`
  with `GM_xmlhttpRequest`, `GM_cookie` or `GM_openInTab` (or any script
  with `@inject-into page`) ran in the page's world after the page's own
  scripts, so the page could take its handler. Only scripts whose every
  grant is page-safe run there now; the others get their own world, where
  `unsafeWindow` is the page's document without its variables
  ([bug](../../bugs/2026-11-15-page-takes-userscript-bridge.md)).
- **`@connect self`** is the frame's host from WebKit's frame info, not
  from the message ([bug](../../bugs/2026-11-15-connect-self-from-message.md)).
- **The install sheet** opens with Cancel in focus (the extension sheet
  too). A script that replaces an installed one by name alone from another
  source is flagged, and starts without the old one's allowed hosts and
  private-tab switch ([bug](../../bugs/2026-11-15-install-sheet-focus.md)).

Tests: `ScriptletTrustTests` (BrowserBlocking: the bypass shapes, other
newlines, uBO and Adblock Plus forms, case, the library's aliases);
`UserscriptMetadataTests`, `UserscriptRuntimeTests` and
`UserscriptBridgeTests` (the world rule, the page taking a document-end
script's handler, no `page` in a request, `@connect self` from the frame);
`AddOnEditingTests.anotherSource`; the UI tests
`InstallSheetTests.testSelectOnANewSheetInstallsNothing` and
`testUnsafeWindowWithRequestsRunsInItsOwnWorld` on the test server's
`/userscripts/unsafe` page ([`test-pages.md`](../../test-pages.md), 20c),
and `StorageSurvivalTests.testAddOnsSurviveEmptiedCaches`, which now moves
up to Install.

On the group texts of 2026-11-09 (ads, annoyances, privacy, and uBlock
filters alone) the new gate drops what the old one dropped, except lines
that are comments (`!`), which never run: 721 of the ads group's 776 lines
with the word "trusted", where the old gate dropped 736.

Not done here: the 30 Greasy Fork scripts of
[`userscript-compat.md`](../../userscript-compat.md) were not measured
again, since that corpus is fetched from Greasy Fork; the local sample
stands in for the `unsafeWindow` plus requests shape. They were measured
again later the same day: four lost part of what they do
([`userscript-compat.md`](../../userscript-compat.md#since-the-world-rule-changed-2026-11-15)).
Not checked on the Apple TV.

Commits:

- `a7bcd144` fix(blocking): judge trusted scriptlets by the name the parser reads
- `56c2a93e` fix(addons): focus Cancel on install sheets, flag a script from elsewhere
- `a3f7690d` fix(userscripts): keep scripts that reach past the page out of its world
- `b83acac6` fix(userscripts): take the page for @connect self from the frame
- `a855235e` docs(engine): describe how injected code is trusted and where it runs
