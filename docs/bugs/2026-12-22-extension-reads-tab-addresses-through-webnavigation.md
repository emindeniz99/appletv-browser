# An extension with no permission reads every tab's address through webNavigation

Status: fixed (5d3d73d7)

Found on 2026-12-22 by the review of everything since `00282b28`
([audit](../audits/2026-12-22-review-since-1203.md), L1), low. Line
numbers are main `70ccaf23`.

## What happens

An installed extension with a background page and no `tabs` permission, no
host permission and no `webNavigation` permission can call
`chrome.webNavigation.getFrame({tabId: n, frameId: 0})` or `getAllFrames`
for n = 1, 2, 3 and so on. It gets the full address of each tab, query
included. [`privacy.md`](../privacy.md) says a tab's address reaches an
extension only with the `tabs` permission, a host it holds, a content
script for that page, or after a press on its button there.

A private tab stays out of reach unless the extension is on in private
tabs: the lookup goes through `ExtensionTabs.view(_:for:)`.

## Cause

`ExtensionHost.handleAPI` answers both calls without asking for the
permission (`Browser/Extensions/ExtensionAPI.swift:141-167`). The events
of the same namespace do ask for it (`:532`), and the tab object is
scrubbed by `ExtensionPermissions.seesTab`. The fix of 2026-11-15
([`extension-tabs-without-permission`](2026-11-15-extension-tabs-without-permission.md))
covered those two and missed the two calls.

The address is `view.url`, which names a load that is still waiting, not
the page on screen (`:149`).

## Fix

`ExtensionHost.handleAPI` asks `ExtensionPermissions.refusal(ofCallTo:)`
first. It reads one table, namespace by namespace
(`ExtensionPermissions.namespaces`): `webNavigation` needs its permission,
the others check for themselves, and a namespace that is not in the table
is refused, so a new one cannot be forgotten. The top frame's address is
now the committed page's. The lint for addresses of a waiting load
(`pending-page.py`) finds `"url": view.url` too.

`contextMenus` and `notifications` still answer without the permission of
that name, which Chrome asks for: an extension gets nothing of a page or a
tab through them.

Tests: `ExtensionCallPermissionTests`, and
`ExtensionPermissionsTests/testAnExtensionWithoutWebNavigationReadsNoTabsAddress`
on test page 63. Without the fix the UI test reported the tab's whole address.
