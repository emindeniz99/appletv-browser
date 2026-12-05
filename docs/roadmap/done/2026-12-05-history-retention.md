# History goes after an age you choose

The owner asked on 2026-12-05 for Safari's Remove History Items on the
Mac: history should not grow old on the TV unless someone wants it to.

- **Settings > Privacy > Remove History Items**: After One Day, One Week,
  Two Weeks, One Month, One Year, Manually (`HistoryLimit`, Safari's day
  counts 1, 7, 14, 31 and 365). One Year for every profile that has not
  chosen, new or existing. Manually removes nothing by age; the 5,000-page
  cap holds under every choice.
- **What goes**: history rows, hot and cold, whose last visit is older
  than the limit; Frequently Visited counted again from what is left; video
  positions, subtitle delays and subtitle files from the phone last saved
  before it (each row's `u`; the owner added the delays and files on
  2026-12-05), so Continue Watching and the Top Shelf follow. Bookmarks,
  favourites and Save for Later stay, and so do the tab session and Tab
  History.
- **When**: as the profile opens, at once when the choice changes, and
  before every write of history or of the video lists, which covers a
  visit's save, a merge and a restored backup. The cutoff counts from the
  start of the hour, so a page goes within the hour after it passes the
  limit and cold is rewritten for aging pages at most once an hour.
- **Launch cost**: hot now carries `o`, cold's oldest last visit, so a
  launch reads cold only when cold holds a page past the limit. A hot
  written before this build has none; that costs one cold read, after
  which `o` is written. Every history row already had its last visit, so
  no stored data changes shape and nothing is migrated.
- **Stored** as `settings.historyLimit` in the profile's keep suite, like
  Clear History On Exit: per profile, in backups and in the profile's
  iCloud copy. The phone's Settings page lists it from the catalog.

The alternatives compared (where the prune runs, how dates are compared,
what Safari, Chrome and Firefox do) are in
[`storage.md`](../../storage.md#remove-history-items).

Tests: `HistoryLimitTests` (14 tests, a fixed clock): each limit's
boundary and the hour rule, Safari's day counts, the default, Manually
with the cap, the cap under a limit, Frequently Visited after a prune and
after a relaunch, video positions and the Top Shelf callback, subtitle
delays, subtitle files (and Manually keeping one), cold pages,
a launch that reads no cold, a hot without `o`, every save, and a restored
backup. A mutation pass (no save hook, no hour floor, no `o` rewrite)
failed the tests meant to catch each. `HistoryHotColdTests`,
`HistoryLibraryTests`, `BackupStoreTests`, `StoreTests`,
`StoreIntegrityTests`, `SettingsCatalogTests`, `ProfileBackupTests` and the
iCloud suites pass. In the simulator (agent access): the row shows After
One Year on a profile that never chose, lists the six choices, and a
choice is stored in the keep suite. The full `e2e-secure` passed 219 of
219 checks; its Settings check found every one of the 196 items of the
TV's description drawn on the phone, this one with them. The panel did
not change, so `e2e` was not run. Translations are the agent's, from
Safari's strings where Safari has them; not checked by native speakers.
Not on the Apple TV.

Commits:

- `a7604db5` feat(history): remove history items after a chosen age
- `0d2305cc` feat(history): remove old subtitle delays and files with the limit
