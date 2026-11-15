# Extensions held their optional permissions unasked, and registered scripts ran past their hosts

Status: fixed (45877129)

Found by the publishing checks before the repository goes public, by reading the code, and confirmed in the simulator by
`ExtensionPermissionsTests` before the fix.

Seen: the test server's WB Permissions Extension (`/extension/perms.crx`)
has a host permission for `127.0.0.1` and an optional one for
`localhost`, which nobody granted. It got
`permissions.contains({origins: ["http://localhost/*"]})` true and
`permissions.getAll()` listed `http://localhost/*`. A script it registered
for `<all_urls>` with `scripting.registerContentScripts` would have run on
every site: the registration was stored as given, and the page's scripts
took it whatever the host permissions said.

Cause: with no permission dialog on the TV, `ExtensionPermissions`
answered true for anything the manifest declared, required or optional,
and `ExtensionHost.mayReach` counted optional hosts as held. The install
sheet listed only the required hosts, so the optional ones were held and
never shown. `RegisteredContentScripts` checked a registration's ids and
files, never its patterns against the hosts.

Fix: an optional permission or host is held only once the person turns it
on in Settings > General > Extensions > the extension (Optional Access),
kept in the extension's record (`InstalledExtension.grantedPermissions`).
`permissions.request` for one not granted answers false and a toast says
where to allow it; `contains`, `getAll`, `executeScript`, the background's
`fetch` and the registered scripts all read the held set
(`ExtensionPermissions`). A registered script's patterns are narrowed to
the hosts held (`RegisteredContentScript.contentScript(within:)`), so a
script for every site runs only where the extension may reach. The
install sheet lists the optional permissions as off. A prompt at the
moment of the request, as Chrome and Safari show, is not built: see
[`engine.md`](../engine.md#extensions).
