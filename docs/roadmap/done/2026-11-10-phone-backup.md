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

Checked: RESULTS.

Not checked: OPEN.

Commits: COMMITS.
