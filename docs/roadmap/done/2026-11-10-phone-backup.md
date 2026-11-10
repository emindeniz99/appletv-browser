# Backup and Restore from the phone

The owner's request of 2026-11-10; branch `feat/phone-backup`. Covers the
history backup half of comparison candidate
[C30](../candidates/c30-history-retention-history-backup.md). Described
in [`storage.md`](../../storage.md#backup) (what a file holds, how a
restore applies it), [`remote.md`](../../remote.md#backup-and-restore)
(the panel and the protocol) and [`privacy.md`](../../privacy.md#backups)
(the file is not encrypted: a known limit).

- Profiles in the panel: Back Up This Profile… and Restore… under the
  active profile; Guest has neither. A locked session, and any phone
  while the profile waits for its PIN, gets `locked`.
- Back Up: eight sections with what the TV counts in each and their size;
  Settings, Bookmarks & Favorites, Website Settings, Block Lists and
  Add-ons on, Open Tabs, History and Video Positions & Subtitle Delays
  off. One JSON file, sent to that phone in parts and saved or shared
  there as `WebBrowser-<profile>-<date>.json`, at most 24 MB (the largest
  add-ons, then the oldest history, are left out past it, and the phone
  is told).
- What goes in is an allowlist (`ProfileBackup`, `BackupKeys`,
  `BackupSettings.rules`); cookies, site data, PINs, paired phones, the
  TV's certificate, agent access, the device's block-list state, private
  tabs and Recently Closed have no way in.
- Restore: the file in parts (`BookmarkUploads`, generalised with a limit
  per kind), read and checked on the TV (a newer version, a foreign or a
  broken file each refused with its own sentence; unknown keys ignored,
  one unreadable item skipped), a preview of what Merge and Replace would
  do per section, one confirmation, then the profile is left, written and
  opened again (`ProfileSwitch.reopen`), and the TV says "Restored from a
  backup". Every value passes a normal load's checks, every store keeps
  its budget, and add-on code must match its record's SHA-256; the report
  says what was skipped and why.

Checked: BrowserCore `ProfileBackupTests` (16: the round trip into an
empty profile, Merge against Replace, bookmarks and add-ons past their
shares, a newer version, a foreign and a broken file, unknown keys and an
unreadable item, a normal load's checks, a tampered add-on digest, a
missing add-on's code and paths out of its folder, the secrets test, the
size cap, the preview, the file name, and a 24.5 MB file made, read and
planned in about 0.1 s each); BrowserStore `BackupStoreTests` (3);
BrowserRemote `BackupCommandTests` (5), `RemoteServerTests.restoreFile`,
`PanelStringsTests`, and the whole BrowserRemote suite (216/216) after
merging main (`20c194d`); `e2e-secure.mts`'s `checkBackupRestore` in the
tvOS 27.2 simulator: backed up from the default profile, restored with
Replace into a test profile, a foreign file refused, 8 MB uploaded in
12.8 s (0.63 MB/s), and the restoring phone still unlocked (full
`e2e-secure` 100/100 and `e2e` 93/93 on 2026-11-10, after merging main).

Not checked: anything on a real iPhone or the Apple TV
([`device-checklist.md`](../../device-checklist.md) item 46: saving the
file from Safari and from a Home Screen copy, choosing it in Files, and a
restore after a Caches purge); Back Up and Restore over the TV's own page
(the Home network's WebSocket; `e2e-secure` drives the secure transport);
Merge and the add-on sections end to end (both only in the package
tests, the simulator's profiles have no add-ons); the TV's notice after a
restore was not looked at.

Commits: `703d662` (BrowserCore), `a6c592c` (the protocol and the
uploads), `f26160e` (the TV side and the panel), `cccdc54` and the
cleanup fix after it (e2e-secure), `ca92742` (the size test), `d86e0e0`
(docs), `35b97be` (main merged).
