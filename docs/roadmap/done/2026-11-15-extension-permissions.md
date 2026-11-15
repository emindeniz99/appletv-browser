# Extensions reach only what their permissions give them

Fixes seven holes the publishing checks found in the extension host by
reading the code, on 2026-11-15, branch `fix/extension-permissions`.
Described in [`engine.md`](../../engine.md#extensions) (Extensions),
[`privacy.md`](../../privacy.md#userscripts-and-extensions) and
[`extension-compat.md`](../../extension-compat.md).

- **Optional permissions are off until turned on.** Every optional
  permission and host used to count as held, and the install sheet did not
  show them. Now the sheet lists them as off, Settings > General >
  Extensions > the extension has a switch for each (Optional Access), and
  `permissions.request` answers false with a toast saying where to turn one
  on. A dialog at the moment of the request, as Chrome and Safari show, is
  not built: it would have to be a question only the Siri Remote answers,
  and the compatibility round saw only Consent-O-Matic's options page ask
  ([bug](../../bugs/2026-11-15-extension-optional-permissions-granted.md)).
- **Registered scripts run only on the hosts held.** A script registered
  for `<all_urls>` by an extension allowed on one site ran on every site;
  its patterns are now narrowed to the hosts the extension holds.
- **Private tabs are out of reach of an extension off there.** Every tab
  lookup goes through `ExtensionTabs`, which leaves them out; before,
  `webNavigation.getFrame`, `tabs.sendMessage`, `tabs.connect` and the
  active-tab forms of `tabs.update`, `reload` and `remove` skipped the check
  ([bug](../../bugs/2026-11-15-extension-reaches-private-tab.md)).
- **A background `fetch` checks every redirect hop**
  ([bug](../../bugs/2026-11-15-extension-fetch-redirect.md)).
- **A tab's address and title need `tabs`, a host or `activeTab`**, and
  `webNavigation` events need that permission
  ([bug](../../bugs/2026-11-15-extension-tabs-without-permission.md)).
- **Answers count only from the extension that asked**
  ([bug](../../bugs/2026-11-15-extension-answers-another.md)); **`wbext:`
  gives one 404** for every file a tab may not have
  ([bug](../../bugs/2026-11-15-extension-wbext-fingerprint.md)); **the
  background page stays on its own pages**
  ([bug](../../bugs/2026-11-15-extension-background-navigation.md)).

Commits: `21ae5b01` (the test that reproduces them), `45877129` (the fixes).

Tests: `ExtensionPermissionsTests` (UI, the test server's WB Permissions
Extension) failed on main on every hole above and passes on the branch;
`ExtensionPagesTests` and `InstallSheetTests` pass. BrowserCore:
`ExtensionAccessTests` (six suites, new) and the rewritten
`ExtensionPermissionTests`; the extension suites run 74 tests, the full
package suite 2,158, all passing. Dark Reader 4.9.135 still turns pages dark
and opens its popup; the other 20 extensions of the compatibility table
were not rechecked, since the test server cannot serve them.
