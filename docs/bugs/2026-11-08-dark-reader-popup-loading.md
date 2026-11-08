# Dark Reader's popup stayed on "Loading, please wait"

Status: fixed (be0d6de)

Found when extensions' popups became reachable (Settings > Extensions >
Popup): Dark Reader 4.9.135's popup never drew its panel in the
simulator, though `runtime.sendMessage` to its background answered.

Cause: `fontSettings` is one of the namespaces whose calls do nothing,
and the shim answered every call but `getAll` with `undefined`. The popup
calls `chrome.fontSettings.getFontList(list => list.map(…))`, so the
callback threw and the promise its start waits for never settled.

Fix: a list getter (a name ending in `getAll` or `List`) of such a
namespace answers an empty list (`be0d6de`). Test:
`ExtensionPortShimTests.emptyLists`.
Checked in the simulator: the popup shows Dark Reader's panel with the
page's host.
