# Explicit App ID and Top Shelf

Asked for by the owner on 2026-11-12; branch `feat/explicit-app-id`. The
app had signed with a wildcard profile, which allows no App Group, so the
Top Shelf never showed on the TV. The owner registered an explicit App ID
of their own. It lives only in the gitignored `Config/Local.xcconfig`
(`APP_BUNDLE_ID`); the repository's default, `local.appletvbrowser`, stays
for the simulator ([README](../../../README.md#names)).

- **Everything follows `APP_BUNDLE_ID`.** The Top Shelf extension is
  `<id>.topshelf` (as before) and the App Group `group.<id>`, in both
  targets' entitlements and in a `WBAppGroup` Info.plist key both targets
  read. The app had no entitlements at all, so its shelf writes had no
  group to land in. UserDefaults suites, Keychain services and the log
  subsystem take the running bundle's id; queue labels name their module.
  Scripts read the id from `scripts/bundle-id.sh` (the two xcconfig
  files), `scripts/device/install.sh` from the built app's Info.plist, the
  UI tests from their own bundle id. A future iCloud container is
  `iCloud.<id>`; not added.
- **The class can't come back.** `mise run lint:bundle-id` fails on the
  default id in any file but `Config/Signing.xcconfig` and the docs that
  explain it, and on an App Group not written as `group.$(APP_BUNDLE_ID)`.
  `scripts/xcodebuild.sh` refuses `-allowProvisioningUpdates` with the
  default id, so a device build (the merge gate's, `install.sh`'s) never
  registers it with a team.
- **The shelf model moved into BrowserCore** (`ShelfFavorites`,
  `ShelfStore`, `AppGroup`), so it is tested; the `Shared/` folder is gone.
- **PIN and Guest profiles stay off the shelf** (owner's rule). The shelf
  shows the active profile's first 12 favourites only when it is not Guest
  and has no PIN (`ShelfFavorites.mayShow`). Switching to Guest or a PIN
  profile, or setting a PIN on the open profile, removes the list and every
  tile from the group, so the shelf shows tvOS's empty state; before, the
  last other profile's favourites stayed. The active profile was chosen
  over "the default profile only" because publishing already followed it.
- **The app embeds the extension again.** The move to the wildcard profile
  (7df2dc0) had stopped embedding `TopShelf.appex`, so no build had a
  Top Shelf at all. The extension also dropped
  `com.apple.developer.user-management`, which the app had dropped then,
  so both run in the same data context. `lint:bundle-id` checks the embed.

Commits: `d840838` (bundle-id names and App Group), `2e95ee5` (PIN and
Guest off the shelf), `74bce3c` (the storage probe's last literal),
`ea1f59f` (the embed).

Left: registering the owner's App ID. The first Release build for the
device with `-allowProvisioningUpdates` stopped with "No Accounts: Add a new
account in Accounts settings" and fell back to the wildcard profile, which
"doesn't include the App Groups capability". Once Xcode has the owner's
account, the same build registers the App ID, its `.topshelf` child and
the group. Until then no device build signs, since the app now carries the
App Group entitlement. Not seen on the TV: the shelf itself (device
checklist 63).

Checked: `mise run lint`; the lint's own tests; `ShelfFavoritesTests`,
`ShelfLinkTests`, `CookieBackupTests`, then `mise run test` in full; a
Debug simulator build with the default id, whose app and extension carry
`group.$(APP_BUNDLE_ID)` expanded, with the extension in `PlugIns`. In
that simulator: the app wrote the shelf list and ten tiles into the group
container; a Guest launch and a launch that set a PIN on the open profile
removed both; removing the PIN brought them back. The plist on disk lags
cfprefsd by up to about 14 s.
