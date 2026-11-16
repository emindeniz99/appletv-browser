# Favourites added just before a kill were lost

Status: fixed (545500bc)

Seen by the agent making the README screenshots, tvOS 27.2 simulator, a
fresh install: in the first minute after launch, while the block lists
converted, it added six favourites from Share, relaunching the app for
each page as a UI test does. After the last relaunch four of the six were
gone. Its test now checks each add again and repeats it, which hid the
bug.

**Reproduced** with `LostFavouritesTests` (tvOS 27.2 simulator,
`WB-Pool-tv2`, Debug, a fresh install): each test opens a page, adds it
from Share, kills the app as soon as the toast says "Added to Favorites",
and after three pages reads Bookmarks. Under load (the first launches after
the install) and quiet (after a minute on the start page) alike, no
favourite was left: the profile's keep suite held no `library.bookmarks`
at all. So the kill alone loses them; the load only makes the window
longer.

**Cause.** `LibraryStore` wrote the bookmarks a second after the last
change (`scheduleSave`, a `DispatchWorkItem` on `DispatchQueue.main`), and
at once only when the scene went to the background. A UI test's relaunch,
a crash, and tvOS ending a suspended app all end the process without
`sceneDidEnterBackground`, so a kill within that second took every change
since the last write: a new favourite, a removed one, a rename, an edit,
Move's new order. The timer runs on the main queue, so whatever holds the
main thread holds the write too. On the first launch after an install that
is the block-list scan (`BlocklistRefresh.apply`, 723 ms of the main thread
in the first seconds), which `fix/focus-audit` (8936a299) moves off the
main actor; that shortens the window but does not close it. The add itself
also compresses the whole list on the main thread (`DefaultsBudget.canAdd`).

`docs/storage.md` said both things: "Keep writes are synchronous" for the
keep suite, and "the save follows a second after the last change, as for
every bookmark edit" for the bookmarks, which `LibraryStore` delayed above
the suite.

**The other stores**, read for the same pattern:

- Save for Later, the settings, the per-site lists, the search engines, the
  block list choices, the add-on records, the profiles list and paired
  phones: written at once through the keep suites. Not exposed.
- PINs and patterns: `SecItemUpdate` at once. Not exposed.
- Deleting history (entries, a site, a time range, Clear History) was
  written on the next turn of the main queue, off the main actor; a kill
  in that moment brought the pages back. Exposed, by a few milliseconds
  to the time it takes to encode history (192 ms at 5,000 pages).
- History visits, the tab session, video positions and subtitle delays wait
  one or two seconds by design and are written when the app goes to the
  background. Not the user's own changes; a kill loses the last second or
  two, as it would for Safari's history.
- The keep suite's last good copy in Caches follows two seconds after a
  write. A kill leaves it a write behind; it is only read when the suite
  itself is damaged.

**Fix.** Every change to the bookmarks is written before the call that
makes it returns (`LibraryStore.commit`); a refused write returns
`notSaved`, so Share does not say "Added" over the TV's "Couldn't save the
bookmarks". The icon clean-up and Siri's favourites' names still wait a
quiet second. The TV's Move writes when its tile is dropped rather than at
each step: each write compresses the whole list again, 50 ms for 1,500
bookmarks and 480 ms for 10,000 on a Mac. Deleting history now writes
before it returns (`BrowserStore.flush`). `docs/storage.md`, Writing, lists
when each store writes.

**Tests.** `LostFavouritesTests` (two tests, three favourites each)
failed before the fix, all six lost, and both passed in each of three runs
after it (tvOS 27.2 simulator, Debug). `RearrangeTests` (Move, 3 tests) passed
with the drop-time write. `DurableChangesTests` in BrowserStore checks the
rule at the store: a keep write is readable by another process (`defaults
read`) when `save` returns, and each history deletion is in the suites when
it returns; its three deletion tests failed before the fix.

**Not checked on the Apple TV:** how long a write takes there with the
owner's bookmarks (the add already compressed the whole list once before
this fix; it now does it twice), and a kill of the real app by tvOS.
