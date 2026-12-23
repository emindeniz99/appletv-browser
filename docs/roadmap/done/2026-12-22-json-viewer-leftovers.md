# The JSON viewer's leftovers

Built on 2026-12-22, branch `feat/viewer-reader-leftovers`, from the "Left"
list of [the JSON and text viewer](2026-12-18-json-text-viewer.md). The
rules are in [`engine.md`](../../engine.md#json-and-text).

## What a person sees

- **A small answer opens fully.** An answer of at most 100 rows opens with
  its rows showing, seven levels deep. A larger one opens folded, as before.
- **Collapse All**, after Raw, folds every open row. It shows only in Tree,
  and only when there is something to fold.
- **Find on Page in Tree finds folded rows too.** Each step opens the rows
  on the way to the match and puts the ring on it.
- **Settings > Reading > Format JSON and Text** (on) turns the viewer off
  for JSON and for plain text. The phone's Settings page has it under
  Reading. It counts from the next load of a page.

## Choices

**The limit for a small answer: 100 rows.** Firefox opens an answer whose
text is at most 100 KB, seven levels deep
(`AUTO_EXPAND_MAX_SIZE` and `AUTO_EXPAND_MAX_LEVEL` in its
`devtools/client/jsonview/json-viewer.mjs`, read on 2026-12-22). 100 KB can
be thousands of rows: easy with a wheel, a long walk with a remote. At the
default zoom a TV screen shows about 24 rows, so 100 rows are about four
screens. It is also the number of rows the viewer draws at a time, so an
answer that opens fully never holds a Show More button. The seven levels
are Firefox's: each level is indented, and the rows need the width.

**Find searches the answer, not the page.** The alternatives:

| | What it costs |
| --- | --- |
| Draw every row, then search the page | the thing the folding avoids: a 10 MB answer is hundreds of thousands of elements |
| Search Raw, and switch to it | the match is found but the tree, where the person was, is gone |
| Firefox's Filter: hide the rows that do not match | a second way to search beside Find on Page |
| **Search the parsed value, then draw the way to one match (chosen)** | the viewer and Find share one function in WebKit's client world |

A match far down a list draws the 100 rows around it. The rows above stay
one Show More button that names the missing places, so a match at row
90,000 does not draw 90,000 rows.

**Speed.** The TV's web content has no JIT, so the search was timed in
JavaScriptCore with the JIT off, on a Mac that other work kept busy
([`measure.mjs`](../../research/2026-12-22-json-find-speed/measure.mjs)).
The figures rank the cases; the TV's own are for the device checklist.

| Answer, just under the 10-million-character cap | Search for | Time |
| --- | --- | ---: |
| 91,873 objects of six keys | a word that is not there | 0.2 s |
| the same | the last object's name | 0.3 s |
| the same | text with a quotation mark, not there | 0.3 s |
| the same | a count, `{77}`, not there | 1.1 s |
| five million one-digit numbers | a word that is not there | 0.04 s |
| the same | a number only at the end | 0.03 s |
| one object of 700,000 keys | the last key | 0.05 s |

The first search on an answer also checks how deep it nests, once: about
half a second on the first two answers.

The first version looked at every row and took up to 22 s for the numbers;
a second one still took 9 s for a quotation mark and 15.5 s for the number
at the end. Now Find asks the JSON text of each run of 1,000 siblings,
with `JSON.stringify` and `indexOf`, which are native, and looks at the
rows of a run only when that text can hold the words. A time budget that
says "searching stopped" was the alternative. It needs a new state in the
find bar, and it gives a wrong count where this gives the right one.

Two limits are left. A count in brackets that no row has walks every row
that could have it, the 1.1 s above. And `JSON.stringify` took 67 s over
brackets nested 100,000 deep, so an answer deeper than 200 levels is
looked at row by row, in its first 200 levels only: such an answer near
the cap can take as long as the first version did. The search runs in the
page's process, so the app answers meanwhile.

**One switch, not one per site.** Raw is one press away on any page, so a
choice per site would add a row to This Site for little.

## Tests

- **Script tests** (`scripts/text-viewer`, Bun): what opens at 100 rows and
  at 101, the seven levels, Collapse All, and the search. The viewer runs
  whole on a stand-in document. One test compares the fast search with a
  walk of every row for 13 kinds of words. Fourteen deliberate faults in
  the script (the limit off, the way not opened, all rows above drawn,
  the search on in Raw, …) each failed at least one test.
- **Unit tests** (BrowserCore): `TextViewerTests` (the switch off gives no
  answer the viewer), `PageFindTests` (a step that opened rows says so),
  `SettingsCatalogTests` (the phone lists it, in the TV's order).
- **UI tests** (`TextViewerTests`, test page 56): three new ones, for the small
  answer and Collapse All, for Find on a folded row, and for the switch.
  Written and compiled, **not run yet**: the Mac's disk was full on the day.

## Left

- Running `TextViewerTests` in the simulator. Until then, Find's scroll, ring
  and overlay in the tree are unseen: the script tests have no WebKit.
- The Apple TV (device checklist 123), above all how long Find takes on a
  large answer.

## Commits

- `04d4cdcd` feat(engine): find, fold and switch off the JSON viewer's tree
