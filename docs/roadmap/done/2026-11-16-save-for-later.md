# Save for Later

Safari's Reading List for the TV, under the owner's name for it: Save for
Later, not Watchlist (queued 2026-11-15). Branch `feat/save-for-later`.
The rules are in [`storage.md`](../../storage.md#save-for-later), the
screens in [`DESIGN.md`](../../../DESIGN.md) (The toolbar: Share; The
sidebar; The start page; Panels and Settings), the phone's page in
[`remote.md`](../../remote.md#the-library-on-the-phone).

- **Share** has Save for Later after Add Bookmark and Add to Favorites,
  and Remove from Save for Later on a saved page, as its bookmark rows
  do. It needs a web address, and Guest has it dimmed. All Tabs' and the
  sidebar's held menus offer it next to Add Bookmark, for a normal tab.
- **The start page** shows the unread pages, newest saved first, after
  Frequently Visited, where Safari puts its Reading List: text cells, two
  rows. Opening one marks it read, so it leaves the shelf. Hold Select for
  Mark as Read and Remove. Never in a private tab.
- **The list** opens from the sidebar, between Bookmarks and History, as
  in iPad Safari. Unread pages have the accent dot; Show Unread hides the
  read ones; hold Select for Mark as Read or Unread, and Delete.
- **Storage.** Each profile's keep suite, beside the bookmarks
  (`library.savedPages`, `SavedPages` and `SavedPageRows` in BrowserCore):
  500 pages and 24 KB as stored, taken from the bookmarks' share (328 to
  304 KB, which still holds 10,000 typical bookmarks). One row per
  address; saving a page again puts it first, unread. Past the share a
  page is refused, nothing dropped.
- **Backups and iCloud.** In a backup's Bookmarks & Favorites section, as
  Safari keeps its Reading List with its bookmarks; an older file leaves
  the pages alone. In iCloud a key of its own,
  `webbrowser.p.<id>.savedPages`, which a build from before it ignores.
  No migration step: no stored format changed (storage.md, Migrations).
- **Private tabs** save as they bookmark: from their own Share only, kept
  like any other page.
- **The phone's Library** lists the pages (the bookmarks are there too):
  a tap opens the page and marks it read; Mark as Read or Unread and
  Delete, one or a selection; Show Unread.

**Offline copies** are left out. WebKit can write a web archive or a PDF
of a page (research note of 2026-11-07, row 18), but tvOS has no place
for it that it keeps: it would live in Caches, which tvOS empties, or in
UserDefaults, whose suites hold under 450 KB each. A TV is online whenever
it is in use, and Reader view now reads a saved page when it opens. They
would be worth it only to read a page whose site has gone or changed.

Checked: package tests `SavedPagesTests` (13), `SavedPagesStoreTests` (2)
and the suites the change touches (Share, the shelves, the sidebar,
backups, iCloud, `LibraryCommand`, the panel's strings); the UI test
`SaveForLaterTests.testSaveFromShareShowsOnTheShelfAndOpens` in the tvOS
27.2 simulator (save from Share, find it on a new tab's shelf, open it,
then Share offers Remove, the shelf is gone and the list shows it read);
`e2e:quick`. Not checked: the TV, the phone's page in a phone's browser,
and a sync between two Apple TVs.

Commits: `002f8b30` (storage, backups, iCloud), `2779ba6b` (Share, the
shelf, the list, the held menus), `4776f35f` (the phone's Library), and
the docs commit after them.
