# Pages whose addresses differ only in case count as one page

Status: fixed (63529c9a)

Found in the audit of what came from Webby
([`2026-12-07-webby-audit-ui.md`](../research/2026-12-07-webby-audit-ui.md), M3).

## What happens

Wikipedia's `/wiki/Red_Dwarf` (the TV series) and `/wiki/Red_dwarf` (the
star) are two articles. Bookmark the star and the series page shows as
bookmarked; visit both and History keeps one row, with whichever address
came last. Save for Later and video positions match the same way.

## The cause

`URL.normalizedForComparison` (`URLResolver.swift`, Webby's) lowercases
the whole address, path and query included, before it drops the scheme,
`www.` and trailing slashes. Bookmarks, `BrowserStore.recordVisit`,
`SavedPages` and `PlaybackResume` key on it.

## Evidence

A package test printed `true` for both Wikipedia addresses, for
`?v=AbCdEf` against `?v=abcdef`, and for `example.com/Docs/` against
`example.com/docs`.

## Fix

Lowercase only the scheme and the host. History rows and video positions
already stored under the old key need a migration step or a decision to
leave them (AGENTS.md, stored formats). A test with the two Wikipedia
pages keeps it.

## Fixed

`URL.normalizedForComparison` lowers the scheme and the host and keeps the
case of everything after them: the user name, path, query and fragment.
Tests: `URLResolverTests` pins the key byte for byte and keeps the
Wikipedia pair, `?v=AbCdEf` and `/Docs/` apart; `HistoryLibraryTests`,
`SavedPagesTests` and `PlaybackResumeTests` check the pair in each store.
Each failed before the change and passes after it (package tests on the
Mac). Not checked on the TV or in the simulator.

Stored data: no migration (docs/storage.md, Migrations). History,
bookmarks, Save for Later and the Top Shelf make the key from the stored
address when they read it, so they follow at once. A History row that had
already merged two such pages stays one row. Video positions, subtitle
delays and subtitle files keep the old, lowered key: for a page with
capitals after its host they no longer match, and they go with the
500-row cap, the History limit or Clear History.
