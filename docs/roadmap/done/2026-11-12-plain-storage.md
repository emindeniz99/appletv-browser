# Plain storage: structs in suites split by role

Asked for by the owner on 2026-11-12, after two independent reviews of the
design; branch `feat/plain-storage`. The SwiftData store of 2026-11-10 (a
custom data store over UserDefaults, a predicate evaluator, JSON columns,
history in segments) was sized for histories a TV browser never reaches,
and the review found that an older build meeting a newer history blob
skipped it and then rewrote the segment from what it had. The owner chose
plain Swift structs in arrays, no migration. Described in
[`storage.md`](../../storage.md#files).

- **Suites by role.** Each profile has a keep suite (settings, bookmarks,
  per-site lists, search engines, My Filters, add-on records; 450 KB,
  never trimmed), a churn suite (history, tabs, video positions, subtitle
  delays and files; 450 KB, a fixed share per list) and an add-on data
  suite (what add-ons store; 400 KB). The device has its own suite. The
  add-on code copy keeps its ten suites. Guest stays in memory.
- **Format.** Each list is rows of JSON (`StoredList`, `{"v":1,"r":[…]}`)
  with short keys, in a `CompactBlob` whose CRC32 covers the key, so a blob
  under the wrong key fails. Lengths are checked before a buffer is made,
  rows are read one by one, duplicates merged. Bookmarks became rows
  (`BookmarkRows`); 10,000 typical ones take 227 KB of their 328 KB share.
- **Missing, damaged, newer.** A damaged or newer blob is kept byte for
  byte and its list is read-only for the run; a damaged keep list comes
  back from its last good copy in Caches, a newer one reads from the copy
  and is never replaced. Clear History, asked for by the user, removes a
  damaged history blob.
- **Writes.** `KeepDefaults`, a `UserDefaults(suiteName:)` subclass, seals
  lists and refuses a write past the cap; bookmarks and settings undo the
  change and the TV says "Couldn't save". Churn and add-on data go through
  one serial writer per store with a generation per list; deleting a
  profile cancels its writes. One size guard (`SuiteSize`) counts every
  suite as its plist would.
- **History.** One row per page with a profile-wide `lastVisitSequence`;
  at most 5,000 pages, trimmed from the lowest sequence, so a clock set
  back never trims new pages. Ids come from the page's key.
- **Add-on data.** A write past the add-on's own budget or the suite's
  400 KB is refused to the add-on (extensions get Chrome's quota error) and
  logged with its name; nothing is trimmed for it.
- **Add-on code.** Add-ons with no address go into the copy first and are
  refused when they would not fit; one from an address may stay in Caches
  only and is fetched again after a purge, installed silently only when
  its digests match (`AddOnRefetch`).
- **Format change.** `storage.format` 2 in the standard suite; the first
  launch deletes the SwiftData suites once and logs `Storage format
  changed, starting empty`.

Measured (2026-11-12, `StoreBenchmark`): history at 5,000 pages takes
130 KB stored; it encodes in 192 ms in the tvOS 27.2 simulator (163 ms on
the Mac), nearly all of it LZMA, and decodes in 43 ms. That is past the
100 ms the owner set to report: on the TV, perhaps three times slower, it
would pass the 300 ms at which history would be cut into chunks. It ships
as one blob; the owner decides once the TV is measured (device checklist
10e). A heavy profile (5,000 pages, 60 tabs, 500 videos, 20 subtitle files,
3,000 bookmarks) takes 225 KB of churn, 54 KB of add-on data and 74 KB of
keep for its bookmarks; a realistic one 93, 5 and 9 KB. More in
[`storage.md`](../../storage.md#measured).

Commits: `f389241` (the contract), `72c4587` (the store), `a6af458` (the
add-on copy rule), and the docs commit that adds this file.

Checked: the BrowserStore and BrowserCore suites the change touches
(`StoreIntegrityTests` with golden blobs of this first format,
`AddOnDataTests`, `KeepDefaultsTests`, `SuiteSizeTests`, `FileVaultTests`,
the history, session, video, subtitle and backup store tests,
`CompactBlobTests`, `BookmarkRowsTests`, `DefaultsBudgetTests`,
`ProfilesTests`, `ProfileBackupTests`, `ProfileCopyTests`), then
`mise run test` in full (1,514 tests); `mise run lint`; a Debug simulator
build; in a pool simulator `StorageSurvivalTests` (2 of 2), `e2e-secure`
(187 of 187: backup and restore, profiles, the Library, add-ons) and `e2e`
(93 of 93). By
hand in the simulator: two pages visited and a favourite added, the app
killed and relaunched, the History panel and the favourite were there and
the suites held them; planted SwiftData suites went once at the format
change. Not seen on the Apple TV (it was off): the times there, and whether
it counts the 1 MB kill per suite, which the caps rely on.
