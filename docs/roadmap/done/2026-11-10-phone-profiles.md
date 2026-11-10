# Profiles on the phone

Asked for by the owner on 2026-11-10 (ROADMAP step 11, item 8); branch
`feat/phone-profiles`. Described in
[`remote.md`](../../remote.md#profiles-on-the-phone), with what a copy
takes in [`storage.md`](../../storage.md#copying-a-profile) and the PIN
rules in [`privacy.md`](../../privacy.md#profile-pins).

- Profiles on the phone adds a profile (a name and one of the TV editor's
  twelve symbols and eight colours, within the TV's five), edits one
  (name and picture, the default profile's too) and deletes one after a
  question; deleting the open profile opens the default one first, as on
  the TV.
- Copy Into Another… writes chosen sections of one profile into another,
  in Merge or Replace, after a preview of what each would do: the backup's
  allowlist and the restore's plan, run on the TV with no file
  (`ProfileCopy`). Copying into the open profile reopens it, as a restore
  does; another profile is written while it stays closed. The sheet says
  what a copy leaves out.
- Every action on a profile with a PIN asks for that profile's PIN on the
  phone's own pad first, checked on the TV with the same attempt count and
  waits, even for the open profile; the right PIN lets that phone session
  act on that profile for five minutes (`ProfileManagement`,
  `ProfileGrants`). PINs, Ask at Launch and Lock After stay on the TV;
  Guest manages nothing.
- Also on the branch: the first secure-transport press in `e2e-secure.mts`
  failed on every freshly installed app because the Remote Controls Guide
  was over the browser
  ([`2026-11-10-first-secure-press-guide.md`](../../bugs/2026-11-10-first-secure-press-guide.md)),
  and the phone's seek landed on the key frame before
  ([`2026-11-10-phone-seek-keyframe.md`](../../bugs/2026-11-10-phone-seek-keyframe.md)).
  Found from the code and left open: deleting the open profile opens the
  default profile without its PIN
  ([`2026-11-10-delete-active-opens-default-without-pin.md`](../../bugs/2026-11-10-delete-active-opens-default-without-pin.md)).

Tests: `ProfileCopyTests` (no secrets move, Merge against Replace, the
preview writes nothing, the route into the open profile),
`ProfileManagementTests` (the PIN gate, grants, Guest, the default
profile, the limit), `ProfileCommandTests`, `PanelStringsTests` (strings,
and the panel's symbols, colours and limit held to the TV's), and in
`e2e-secure.mts` (`e2e-profiles.mts`) create, rename, copy with Merge and
delete, and a PIN profile refusing an edit until its PIN is typed. Device
checklist 60 to 62.

Commits: `0df9fe4`, `8020a87`, `2f086a5`, `36ff26a`, and the docs commit after them.
