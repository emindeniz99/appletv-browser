# How Dark Pages finds out that a page is dark, and what it costs

2026-12-23, for the bug
[Dark Pages adds a second to the heavy page's longest frame](../bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md).
Everything here ran in a tvOS 27.2 simulator, beside the release check on the
same Mac. None of it is a figure for the Apple TV.

## The question

Dark Pages darkens with a colour filter on the root, and has to leave a page
alone that is dark by itself. The filter is inherited, so WebKit styles
every element again each time it goes on or off. Which way of reading the
page's background needs the fewest changes, without showing the viewer the
wrong colours?

## The ways

| Way | Light page | Dark page | Verdict |
|---|---|---|---|
| Take the filter off, read, put it back, at `DOMContentLoaded` and after the load (before the fix) | 4 changes | 4 changes, but only one styling if nothing had styled the page yet | The bug |
| Read the body with the filter on; take it off only when the body paints nothing | 0 changes; 4 on a page that paints no body | 1 change | Runner-up. The simplest, but a page with no background on its body stays slow |
| Never take it off; know the browser's own white by its value | 0 changes | 1 change | **Chosen** |
| Decide after the first frame | 4 changes, a frame later | 4 changes | No: a dark page is drawn light in that first frame, and the work only moves |
| Ask the page: `color-scheme`, `theme-color`, the root's style | 0 changes | 1 change | Not as the answer: a page may say dark and be light. Many light sites have a dark `theme-color`. Used only to choose how to read first |
| Read the body as soon as the parser has made it | 0 changes | 1 change, while little is styled | No: it has the page styled before its first scripts run, so a page that sets its theme there with a CSS transition would fade between the two, and could be read halfway |

## Measured: the ways, in a bare web view

[`2026-12-23-dark-pages-restyle-probe`](2026-12-23-dark-pages-restyle-probe/Probe.swift),
30,000 rows, two runs, longest frame in ms (`results-30000.tsv`; with 5,000
rows, `results-5000.tsv`, all ways were within a few ms of each other):

| Page | Off | Before | Body first | Chosen | After a frame | Chosen, and ask the page | At the parser |
|---|---|---|---|---|---|---|---|
| light body | 153, 154 | 187, 271 | 151, 150 | 157, 153 | 149, 146 | 152, 162 | 155, 141 |
| nothing painted | 145, 147 | 194, 288 | 235, 300 | 165, 166 | 163, 155 | 150, 155 | 141, 153 |
| dark, says nothing | 151, 147 | 166, 163 | 179, 192 | 192, 178 | 217, 217 | 188, 178 | 146, 150 |
| dark, says so | 153, 158 | 145, 150 | 190, 180 | 184, 199 | 154, 162 | 153, 162 | 167, 142 |

"After a frame" looks cheap here because its second frame is not in the
column: all frames over 50 ms added up to 271 to 294 ms on the light pages.

## Measured: the app

`/heavy?rows=30000`, Release, three runs, the build before and after the fix
taking turns, longest frame in ms (`results-heavy.tsv`):

| Page | Off | On, before | On, after |
|---|---|---|---|
| light | 6268 to 6483 | 11913 to 12239 | 6248 to 6526 |
| dark, says nothing (`&own=1`) | 3419 to 6419 | 6206 to 6401 | 8945 to 9224 |
| dark, says so (`&own=said`) | 3444 to 6472 | 6268 to 9326 | 6257 to 6389 |

Where a figure is near 3,400 the same work was split over two frames.

## Not explained

The app takes about 40 times as long as the bare web view for 30,000 rows,
with Dark Pages off too: 6.3 s against 0.15 s. The two pages are alike but
not the same, and the app adds its block lists, style sheets and scripts to
every page. Which of them it is was not looked into. It would matter for
every large page, not only with Dark Pages.
