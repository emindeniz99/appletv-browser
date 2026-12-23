# Four findings of the 2026-12-23 review: the player, DASH, Find and the full check

The review of what was merged since 2026-12-22 found one medium fault and
eight low ones. These are M1, L1, L5 and L8. All four were real. The bug files
have the detail.

| | Now | More of the same class, fixed with it |
| --- | --- | --- |
| M1 | [A film with only unplayable subtitles plays to its end](../../bugs/2026-12-23-film-stands-still-before-its-end.md) (`ab215352`) | One owner for each notice in the player; a held end plays on after 10 s at most |
| L1 | [A DASH initialization address is bounded before it is written](../../bugs/2026-12-23-dash-initialization-uses-up-memory.md) (`7d9a6d3f`) | Segment addresses go through the same count; a template cut into thousands of pieces is kept as a few |
| L5 | [A search that answers after Find on Page closed is dropped](../../bugs/2026-12-23-find-closed-during-a-search-dims-the-page.md) (`39f530a7`) | The phone's Back left the overlay too, without a race; a bar opened again does not take the old one's answer |
| L8 | [The full check fails on tests that did not run](../../bugs/2026-12-23-full-check-passes-with-skipped-tests.md) (`44573682`) | `ui:only`, the merge gate's UI smoke and the package tests go by the same rule; a source file an ignore rule hides stops the record |

## Ways compared

- **What tells that Undo Skip shows.** A second task beside the first would
  have been the smallest change, and a third line could have shared one of
  them again. A value with the two kinds by name can be tested without a
  player, bound included.
- **Reading what a test run left out.** `xcresulttool` gives JSON, but needs
  the result bundle of each run and changes with Xcode; the "Test Case" lines
  are in the log the check keeps, and the UI smoke step reads them already.
  Counting alone would pass a renamed test beside a new one, so the names are
  compared.
- **Which skips may pass.** A flag in the test (`XCTSkip` with a marker) would
  sit where the skip is written, and anybody adding one would allow it. A list
  in one file shows up in a review.
