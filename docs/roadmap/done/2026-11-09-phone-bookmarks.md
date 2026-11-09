# Bookmarks and favourites on the phone

Comparison candidates C31 (bookmark import and export through the phone)
and C38 (manage favourites from the phone), chosen by the owner on
2026-11-09; branch `feat/phone-bookmarks`. Described in
[`remote.md`](../../remote.md#bookmarks-on-the-phone).

- Tabs > Favorites in the panel: Add the Page on the TV, and for each
  favourite Move Up, Move Down, Rename and Delete (after a question). Each
  edit names the favourite by its id; the TV's start page changes at once.
- Import: a bookmark file from Safari, Chrome, Firefox or Edge (Netscape
  format) or a `URL name` list, sent in parts over the paired session. The
  server puts the parts together (`BookmarkUploads`: 1 MB, in order, 30 s
  between parts, two sessions at a time); the TV reads it (`BookmarkFile`
  in BrowserCore), previews the counts, and merges only on Add
  (`BookmarkImport`): duplicates by address, the bar folder's links as
  favourites, the rest as bookmarks, within the bookmarks' share of the
  defaults budget, with "Skipped, storage full" for the rest.
- Export: the profile's bookmarks as a Netscape bookmark file, favourites
  in the bar's folder, saved or shared from the phone.
- Guest keeps no bookmarks (`guest-bookmarks`); a session locked to a
  profile's PIN, and any phone while the profile waits for its PIN on the
  TV, gets `locked`.

Checked: BrowserCore `BookmarkFilesTests`, `BookmarkImportTests`,
`FavoriteOrderTests` (hand-written fixtures in the shape of Safari's and
Chrome's exports, and a list); BrowserRemote `BookmarkCommandTests`,
`BookmarkUploadsTests`, `RemoteServerTests.bookmarkFile` and
`.bookmarksLocked`, `PanelStringsTests`; `e2e-secure.mts`'s
`checkBookmarks`, the Guest refusal and the locked session's export, in
the tvOS 27.2 simulator (full `e2e-secure` 69/69, `e2e` 93/93 and
`e2e:quick` 55/55 and 46/46 on 2026-11-09, after merging main). Not checked: an export saved on a real iPhone
(Safari's download sheet, and Share from a Home Screen copy), a real
browser's export file (the fixtures are written by hand), and the
Apple TV.

Commits: `1fb8123` (bookmark files, merge, favourite order), `c7d9484`
(the protocol, the TV side and the panel), `71c7b64` and `f781856`
(e2e-secure).
