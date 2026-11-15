# Extensions saw every tab's address and title without the tabs permission

Status: fixed (45877129)

Found by the publishing checks before the repository goes public (an
extension item under LOW), and confirmed in the simulator by
`ExtensionPermissionsTests` before the fix: `tabs.query({})` gave the WB
Permissions Extension, which has no `tabs` permission, the address and
title of a tab on a host it may not reach.

Cause: `ExtensionHost.tabInfo` put `url` and `title` in every tab object,
for `tabs.query`, `get`, `create`, `update`, `sender.tab` and
`tabs.onUpdated`. `webNavigation` events went to an extension without the
`webNavigation` permission.

Fix: as in Chrome, a tab's `url`, `title` and `favIconUrl` go to an
extension with the `tabs` permission, a host permission or a content
script for the page, or `activeTab` there
(`ExtensionPermissions.seesTab`); otherwise they are left out, and a
`tabs.query` by `url` does not match the tab. `tabs.onUpdated`'s change
leaves out the address the same way, and `webNavigation` events go only
to extensions with that permission.
