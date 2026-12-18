# The phone's bookmark Edit, opened again right after a save, writes the old bookmark back

Status: open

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
