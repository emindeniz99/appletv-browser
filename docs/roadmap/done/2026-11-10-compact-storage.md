# Compact storage in UserDefaults

Asked for by the owner on 2026-11-10; branch `feat/compact-storage`. On
tvOS only UserDefaults and the Keychain persist, and the SwiftData store in
`Library/Caches` lost history, the tab session, video positions, subtitle
delays and files, and what add-ons store at every purge. The owner's
decisions: breaking changes are fine and no old data is read, the models
and queries stay (a custom SwiftData data store), and the data is squeezed
to the minimum. Described in [`storage.md`](../../storage.md#the-store).

- **Probes first** (`-WBStorageProbe`, `-WBStorageKillProbe YES|one|many`,
  on the TV install of 2026-11-10). In the tvOS 27.2 simulator the 512 KB
  warning and the 1 MB kill both count per suite: two suites of 600 KB
  lived, one of 1.2 MB was ended in CoreFoundation, ten of 448 KB (4.5 MB)
  lived. The Keychain took 4 MB of 64 KB, 256 KB and 1 MB items alike.
- **`CompactDataStore`**, a SwiftData `DataStore` that keeps every record in
  memory and filters, sorts, offsets and limits itself (`RowPredicate`,
  `Table`), because SwiftData's own in-memory fallback ignored `fetchLimit`
  and took 290 ms a query over 20,000 visits on the Mac. The store's code
  kept its `ModelContext`, `FetchDescriptor` and `#Predicate` queries; a
  visit's UUID became a page number (`VisitID`).
- **Blobs** (`CompactBlob`: a 16-byte header with magic, version, codec,
  length and CRC32, then Apple's LZMA, a standard .xz stream) of JSON
  columns (`ColumnPayload`: an address table, deltas, positions, binary
  attachments), one per model and history in sealed segments of 4,096
  pages, over four store suites per profile (`StoreShelf`), each held
  under 450 KB. History decodes in the background; a damaged blob is
  skipped and logged; writes wait 1.5 s of quiet and go at once when the
  app leaves the front, off the main actor.
- **Budget** (`StoreBudget`): per suite by default, 1.8 MB per profile;
  `-WBStoreBudgetAppWide YES` holds every suite of the app under 900 KB,
  shared between profiles in proportion. Past it the oldest history goes
  first, then video positions, then the tab session's Back and Forward
  lists. The session writes at most 192 KB, the subtitle files 192 KB.
- **Bookmarks** as compressed columns (`BookmarkColumns`), counted as
  stored: their 328 KB share went from 1,500 to 10,000 bookmarks. The
  per-site lists as compressed JSON (`CompactJSON`). Backups keep their
  JSON file and read and write both through the same codecs.
- **Add-on code** (asked for on 2026-11-10, after the rest): a copy in ten
  suites per profile (`FileVault`, LZMA, files cut into 400 KB chunks)
  with a 3 MB share of its own, put back at launch after a purge and
  following every change. Not the Keychain, whose items outlive the app.
  An add-on too large for the share stays in Caches only, logged and
  marked Only in Cache in Settings.
- **Everything else into SwiftData** (the owner, later on 2026-11-10): every
  setting, per-site list, the bookmarks, search engines, My Filters, the
  lists added by address, the block list choices and the add-on records
  are `PreferenceRecord`s in the profile's store, and the profiles list,
  the phone remote's switches and paired phones' details and the block
  lists' fetch state in a device store of the same kind. `StoreDefaults`,
  a UserDefaults subclass, keeps every feature's code. Only the install
  marker, launch arguments, the pool's port base and the probes' suites
  stay in plain UserDefaults; the Keychain keeps only secrets.
- The SQLite store in Caches and each profile's old suite are deleted at
  launch, not read.

Checked: BrowserStore's tests, all of them with the new store (the opening
tests became `damagedBlobIsSkipped`; the others changed only in how they
open a store and in making visits by number) and `StoreCodecTests`
(round trip per model, sealed segments, writes after quiet, the budget's
trim, the shelf's placement); BrowserCore's `CompactBlobTests`,
`BookmarkColumnsTests` and the bookmark share tests in
`DefaultsBudgetTests`, `BookmarkImportTests`, `WebAppManifestTests` and
`ProfileBackupTests`, filled with text that does not compress; and
`mise run test` in full. In the tvOS 27.2 simulator `StorageSurvivalTests`
opened a page, emptied Caches (`-WBTestPurgeCaches YES`) and found the tab
and the page in Frequently Visited after the relaunch, and installed a
userscript and an extension, emptied Caches and saw both run; the first
test also keeps a bookmark and a site's zoom through the purge.
`StoreDefaultsTests` covers every value type, launch order, KVO and the
change notification, and writing at once; `e2e-secure.mts` passed 186 of
186 in a pool simulator, Settings on the phone both ways, backup and
restore, profiles, the Library, add-ons and My Filters included
(`FileVaultTests` covers the copy's chunks, share and damage). Sizes and times are
in [`storage.md`](../../storage.md#measured). Not seen on the Apple TV: the
probes' answers, a purge, and the store's times there (device checklist
10b to 10e).
