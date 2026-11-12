# History in hot and cold blobs

Asked for by the owner on 2026-11-12, with the design (250 pages, 50
copies, cold read only when needed); branch `feat/history-hot-cold`. A
visit re-encoded all of history with LZMA two seconds later (192 ms at
5,000 pages in the simulator) and cfprefsd rewrote the whole churn suite,
and every launch decoded every page. Described in
[`storage.md`](../../storage.md#history-hot-and-cold).

- **Hot** is the pages visited since the last merge and copies of the 50
  newest, one LZFSE blob in a suite of its own (`<bundle id>.p.<id>.hot`,
  64 KB cap), written a second after a visit and at once when the app goes
  to the background. The suite also keeps `top`, Frequently Visited as of
  the last merge. **Cold** is every page, the LZMA blob in the churn suite
  as before.
- **Counts without cold.** A hot row stores the page's whole count as `c`,
  or the visits since the merge of a page cold may hold as `p`; a row with
  both does not read. Reading cold adds the `p` visits to cold's count; of
  two rows of a page the higher `lastVisitSequence` wins.
- **Merge** at 250 pages (or hot past half its share): cold is read if it
  was not, hot is written with whole counts, then cold (the writer holds it
  back until that hot write landed: `StoreWriter.Job.after`), then hot
  with the newest 50. A kill between the cold write and the last hot write
  reads the same afterwards; a test kills it there and compares with a
  merge that finished, read twice.
- **Launch** decodes hot and `top` only (12.8 ms to open the heavy profile
  in the simulator; reading every page later took 46.6 ms more, in the
  background). Data with no hot (older builds) has cold decoded at open,
  as before.
- **Cold is read** once per run, off the main actor, by a search (the
  address bar, the phone), the History panel scrolled to its 40th row, the
  phone's History page (answered once cold is in), a backup, a restore, a
  delete and a merge. Clear History removes both blobs without reading
  cold. Until then the History panel and the address bar show hot's pages,
  which are the newest of all, and fill in when cold arrives; Frequently
  Visited comes from `top` and hot.
- **Deletes** read cold and merge at once; hot needs no tombstones.
- **Damaged or newer.** A damaged or newer cold is never merged over; hot
  keeps the run's pages. A damaged or newer hot is kept and logged, cold
  is read at open, and the run writes history to cold alone, as before.
- **Trying it.** `-WBHistoryMergeAt <n>` merges at n pages for a launch.
- **Found on the way.** The launch's sweep of earlier layouts removed
  every profile suite whose name lacked a hard-coded ending, and so
  deleted the new hot suite at every launch (seen by hand in the
  simulator, not by a test). The endings now sit in `ProfilePaths` beside
  the suite names (`isCurrentSuite`), and a test checks every suite the
  layout names survives it.

Measured (2026-11-12, `StoreBenchmark`, simulator): hot at 250 pages takes
10.0 KB with LZFSE and 1.1 ms to encode with its JSON (LZ4 15.9 KB and
0.25 ms less, none 36 KB, LZMA 8.2 KB and 6.3 ms), and 1.9 ms to decode.
A merge of 200 new pages into 5,000 took 176 ms, off the main actor in the
app. The heavy profile's hot suite takes 4 KB after a merge. Not moved, for
the owner to decide: one encode of the tabs (60 with their Back and
Forward lists) takes 18.2 ms and of the 500 video positions 21.0 ms at the
heavy profile, 2.4 and 2.7 ms at the realistic one, each two seconds after
a change. More in [`storage.md`](../../storage.md#measured).

Commits: `ea35574` (the contract), `8e8c915` (the store), `50b169f` (the
sweep of earlier layouts), `3e05fc2` (the figures), and the docs commit
that adds this file.

Checked: `HistoryHotColdTests` (merge keeping 50, dedupe at load, a merge
killed after its cold write and one killed before it, trimming at a merge
with the clock set back, `c` and `p` counts across launches, a row with
both, Frequently Visited after and between merges, each use that reads
cold and a launch that reads none, damaged cold and hot, cancelling hot's
write), the golden hot and cold blobs (`hot-v1`, `churn-hot-v1`) with the
first plain build's `churn-v1` still read, the rest of `BrowserStoreTests`
and `ProfilesTests`, then `mise run test` in full (1,533 tests; the
benchmark and the golden writer skipped there, run on their own with
`STORE_BENCHMARK=1` and `WB_WRITE_GOLDEN=1`); `mise run lint`; a Debug
simulator build; in a pool simulator `e2e-secure` (186 of 186, the phone's
history search and deletes among them) and `e2e` (93 of 93). By hand in
the simulator with `-WBHistoryMergeAt 5`: four pages visited, the app
killed and relaunched, History listed all four from hot alone; a fifth
page merged (cold 5 pages LZMA, hot 1 copy, `top`); after a relaunch a
visit to a page only in cold was written as `p1`, opening History read
cold (`cold history read ... (History panel)` in the log), listed all
five in order, and hot was written again with that page at `c2`. Not seen
on the Apple TV (it was off): hot's encode and decode times there.
