# Address completion and Edit Address on the search screen

Candidate C35
([`c35-inline-address-completion.md`](../candidates/c35-inline-address-completion.md)),
with finding 15 of the first walkthrough
([`2026-12-16-first-time-walkthrough.md`](../../research/2026-12-16-first-time-walkthrough.md)).
The candidate file compares the ranking rules and says why frecency won.

- **Completion.** Typing the start of a host you visited or saved puts
  that site first on the search screen, above the row that searches for
  or opens the typed text. The row opens the host's front page; with a
  "/" in the text it opens the page whose address starts with it. The
  field is tvOS's own and is never written while it is edited, so the
  completion is a row and Return still acts on the text the field shows.
  When something completes, it is the top hit; the title-prefix top hit
  shows only when nothing completes.
- **Ranking.** Frecency: a page's visits halve in weight for every 30
  days since its last visit, a host adds up its pages, a bookmark counts
  as one visit today, and the shorter host wins a tie
  (`AddressCompletion` in BrowserCore). The store hands every matching
  page, not the newest eight the Bookmarks and History list keeps
  (`BrowserStore.historyCompletions`).
- **Edit Address.** Over a web page, the first row before anything is
  typed is Edit Address, with the page's host. It puts the page's
  address in the field, written once when the row is chosen. Focus then
  lands on the Go to row for that address, and one Up reaches the
  keyboard. A focus update asking for the keyboard, right after the
  write and again once the rows had changed, still left focus on Go to in
  the tvOS 27.2 simulator, so the row does not try. None on the start
  page; the error screen already opens the search screen with its
  address filled.
- **Private tabs and profiles.** The completion reads the profile's own
  bookmarks and history and writes nothing. A private tab gets it as it
  gets Bookmarks and History while typing.
- **The phone.** The rows follow the field's text, however it got there.
  The phone remote's Fill (C61) and Edit Address write the field through
  the same `fillField`, so part of an address filled from the phone shows
  its completion, and the phone's Fill and Go acts as Return does, on the
  text.

## Checked

- `AddressCompletionTests` (14), `SearchRowsTests` (3 new) and
  `HistoryCompletionTests` (3) in BrowserCore.
- `SearchScreenTests/testTheStartOfAVisitedHostCompletesItFirst` and
  `testEditAddressPutsThePagesAddressInTheField` in the tvOS 27.2
  simulator, on the test server's `/find` page, with the rest of
  `SearchScreenTests` (5 of 5).
- `mise run e2e:quick` with two new checks in e2e.mts's "search
  screen" section: part of a visited page's address filled from the
  phone shows the completion row, and Fill and Go opens the phone's text
  (`/te`), not the completed page (`/test`). 80 of 80 and 87 of 87 on main at 40d4f5ba.
- `mise run lint` and a Debug `build:sim`.

Not checked: the TV itself.

Commits:

- `dc8baa39` feat(search): complete addresses from history and offer edit address
- `c5b8bd5c` refactor(search): write the field through one path for the phone and edit address
- `3bda2fe1` test(search): check completion with text the phone fills into the field
