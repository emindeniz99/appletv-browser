# The phone's bookmark Edit, opened again right after a save, writes the old bookmark back

Status: fixed (870b2edf)

Found while testing Open as App (C32) on the phone's Library, tvOS 27.2
simulator. The Library check in `scripts/remote/e2e-library.mts` worked
around it by opening Edit again and again "until it is current".

## What happened

1. Tabs > Library > Favorites, a favourite's Edit…: change the name and
   the address, Save.
2. Open Edit… on it again at once. The dialog shows the old name, the old
   address and the old Open as App switch.
3. Turn Open as App on and Save. The TV now has the switch on, and the old
   name and address again: the first edit is lost.

The same happens with no hurry when another phone, or the TV, changes the
bookmark while this phone's Edit is open: Save writes back what the dialog
showed when it opened.

## What we know

`e2e-library.mts` now opens Edit right after each save and wants the
values just saved, and has a second phone change the address while Edit is
open. On `origin/main` (`88d2b451`, Debug build, pool simulator,
`mise run e2e-secure -- --only "the library"`) four checks failed, 35 of
39 passed:

- the Edit opened right after the save showed `Lib A` and the old address;
- the one opened right after Open as App went on showed it off;
- the TV then held `Lib A` and the old address with the switch on;
- the address the other phone set was replaced by the old one.

## Cause

The dialog starts from the phone's copy of the bookmarks. That copy is
read again only when the state's `library.bookmarks` number changes, a
moment after the TV applied a change, so an Edit opened in between starts
from the old record. Save then sent the whole record, `title`, `url` and
`app`, and the TV wrote every field.

Every phone editor that starts from the phone's copy had the same shape:

| Editor | Sent on Save | Started from |
| --- | --- | --- |
| Bookmark Edit… | name, address, Open as App | the Library's list |
| Search engine Edit | name, address, keyword | the Settings description |
| Profile Edit | name, symbol, colour | the last state |
| A site's CSS | the whole text | the add-ons list |

The other editors send one value or a list of ids (settings rows, My
Filters, Website Settings' resets, Select's many-item edits), or ask the
TV for the record when they open (a userscript's code).

## Fix

Three ways were compared:

- **(a) The phone applies its own edit to its copy at once.** It fixes the
  dialog opened again on this phone. Alone it does nothing for a second
  phone or the TV changing the record between the open and the save, and
  an answer the TV sent before it read the edit can still arrive after the
  edit and bring the old record back.
- **(b) An edit sends only the fields the user changed**; the TV keeps the
  others. An old copy then never reaches the TV for a field nobody
  touched, from this phone, a second one or an editor left open while the
  TV changed the record. Two people changing the same field: the later
  save wins, as two saves on the TV do.
- **(c) A revision per record that the TV checks**, refusing a stale write.
  It is the only one that also catches two changes of the same field, but
  it refuses the whole edit for a change to any field, so the user retypes
  what the refusal threw away. It needs a revision kept with every record
  (a stored-format change for bookmarks, engines and profiles) or a hash of
  the record sent both ways, and on its own the dialog opened again on
  this phone would still start old and be refused.

Chosen: (b), with (a) so the phone shows its own edit at once. (b) is the
fix for the data: no field the user did not change goes back to the TV.
(a) makes the dialog opened again start from what was just saved.
(c) was left out: on a TV shared by one household, two people editing the
same field of the same bookmark within a second is rare, and when it
happens the later save winning is what the TV's own editors do.

- `edits.ts` in the panel: `changed` gives the fields that differ from
  what the editor opened with; `OwnEdits` lays this phone's edits over the
  TV's copy until that copy shows them. A field is the TV's again once its
  value there is none of the values from before the edit (the TV applied
  it, perhaps tidied, or another edit came first), once the record is
  gone, after 5 s, or at once when the TV refuses something.
- Bookmark Edit… and search engine Edit send only what changed and show it
  at once; the TV takes `bm edit` and `engine edit` with any of their
  fields (`LibraryCommand`, `SettingsCommand`, `BookmarkBatch.editing`,
  `SearchEngines.edit`), keeping the ones left out.
- Profile Edit sends only what changed; `prof edit` took that already.
  The sheet still starts from the last state, which can come a moment
  after the TV's answer, but an untouched field is no longer sent.
- A site's CSS is one text: it shows at once in the phone's copy, also for
  a site the TV does not list yet, so the page opened again starts from
  it.

## What would have caught it

- `e2e-library.mts`: Edit opened right after a save wants the values just
  saved, with no reopening, and a second phone's change made while Edit is
  open must survive the save.
- `e2e-settings.mts`: an engine edited while a second phone renames it
  keeps that name, and Edit opened again shows the new keyword.
- `e2e-addons.mts`: the site's CSS page opened again right after Save
  shows the CSS just saved.
- `scripts/remote/edits.test.mts`, `BookmarkBatchTests`,
  `SearchEnginesTests`, `LibraryCommandTests` and `SettingsCommandTests`:
  an edit names and changes only the fields it carries.

With the fix, on the same pool simulator: the Library group 39 of 39,
Settings on the phone 31 of 31, Add-ons on the phone 30 of 30. The
Add-ons group failed three install-sheet checks once at a load average
near 95 and passed in full on the next run.
