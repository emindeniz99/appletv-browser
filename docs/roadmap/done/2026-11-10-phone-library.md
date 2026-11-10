# The Library on the phone

Asked for by the owner on 2026-11-10; branch `feat/phone-library`.
Described in [`remote.md`](../../remote.md#the-library-on-the-phone).

- Tabs > Favorites became Library: a sheet on a root list (Favorites,
  Bookmarks, History, Websites), each row pushing its page, with Back. The
  rows are one list in the panel's `Library.tsx`, so a later row (Add-ons)
  is one entry.
- Favorites and Bookmarks: search, Add… by typed address, Edit… of name
  and address, Select mode (Delete with one question and the count, Make
  Favorite, Remove from Favorites), and on Favorites drag to reorder, Move
  to Top, Up and Down, Sort A–Z and Delete All; the old sheet's Add the
  Page on the TV and the bookmark files moved in. A many-item edit is one
  command with up to 300 ids, applied as one change on the TV
  (`BookmarkBatch` in BrowserCore, `LibraryStore.apply`), within the
  bookmarks' share of the defaults budget.
- History: searched and paged on the TV (`BrowserStore.historyPage`, 50 a
  page), grouped by day on the phone; open in the tab on screen or a new
  one, delete chosen entries, Delete All from a site, and Clear (last
  hour, today, today and yesterday, all; `HistoryClearRange`), each after
  a question. All is the TV's own Clear History.
- Websites: every site of Settings > Website Settings with what it set,
  Reset per setting (`WebsiteSettings.reset(site:kind:)`) or per site,
  and Select mode for many sites.
- The state carries `library`, a number per list that changes with it,
  so an open page asks again; Guest gets `guest-bookmarks` and
  `guest-library`, a locked session `locked`.

Checked: BrowserCore `BookmarkBatchTests`, `HistoryClearRangeTests`
(an injected clock and calendar, a 25-hour day), `HistorySiteTests`,
`WebsiteKindTests`; BrowserStore `HistoryLibraryTests` (paging, search,
the three deletes; with 5,000 visits the store answered a page in 1.2 ms,
the page at entry 4,900 in 1.1 ms, a search's second page in 4.4 ms on
the Mac); BrowserRemote `LibraryCommandTests`, `PanelStringsTests`
(92 tests with their neighbouring suites). In the tvOS 27.2 simulator:
`e2e` 93/93, `e2e-secure` 89/89 with `checkLibrary`'s 20 checks (`e2e-library.mts`),
each edit read back from the TV; with 3,003 visits a page of 50 came back
to a phone's WebSocket in 31 to 45 ms. In the iPhone 17 Pro simulator's
Safari (iOS 27.2): the root, Favorites, a long-press drag that reordered
the TV's favourites, a row's menu and Edit, History's TV-side search with
Today and Yesterday, Select and Delete, and Websites with a site's page
and Reset Site. Not checked: drag by touch and the sheet on a real iPhone
([device checklist](../../device-checklist.md) 43 and 44), and history on
the Apple TV (45).

Questions for the owner: Clear > All History is the TV's own Clear
History, which also forgets every website's settings (as the History
panel's does); the panel's bundle grew from 510 to 722 KB, 131 KB of it
drag and drop; `fav rename` and `fav delete` are no longer sent by the
panel and could go.

Commits: `ae9d611` (BrowserCore and BrowserStore), `5064c6c` (protocol
and TV side), `f5224f0` (the panel), `7ddab3f` and `7e6ad5f`
(e2e-secure).
