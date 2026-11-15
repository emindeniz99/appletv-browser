# An extension off in private tabs could read, reload and navigate one

Status: fixed (45877129)

Found by the publishing checks before the repository goes public, by reading the code, and confirmed in the simulator by
`ExtensionPermissionsTests` before the fix.

Seen: with only a private tab open, the WB Permissions Extension (off in
private tabs) read its address with `webNavigation.getFrame`, reloaded it
with `tabs.reload` and moved it to another page with `tabs.update` and no
tab id (the active tab).

Cause: each API looked a tab up in `ExtensionHost.tabs` itself, and only
some of them checked the extension's In Private Tabs switch
(`tabs.query`, `tabs.get`, `executeScript`). `webNavigation.getFrame` and
`getAllFrames`, `tabs.sendMessage`, `tabs.connect` with a tab id, and the
active tab `tabs.update`, `reload` and `remove` use when no id is given
skipped it.

A second way in: the record an extension's calls read its switches from
was the one cached when its files were first read in the launch
(`ExtensionLibrary.Loaded`), so turning In Private Tabs off counted only
from the next launch.

Fix: the tab list is private to `ExtensionTabs`, whose only lookups for an
extension (`view(_:for:)`, `active(for:)`, `all(for:)`) leave out a
private tab unless the extension runs there, so a new call cannot forget
the check. Delivering to frames (ports, storage changes) goes through the
same lookup. `ExtensionLibrary.load` hands out the current record with the
cached files, so a switch, or an optional permission turned on or off,
counts from the next call.
