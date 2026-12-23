# Dark Pages adds a second to the heavy page's longest frame on the TV

Status: fixed (62295bda)

Measured on the Apple TV (4K 2nd generation, tvOS 27.2.1, main `70ccaf23`
plus the mute flag) with device checklist item 24b: test page 11 (`/heavy`)
in a private tab in Guest, a fresh launch each time, three jumps down and
three up with the arrows, then the page's own line.

| Dark Pages | Built in | Longest frame since |
|---|---|---|
| Off | 2111, 2098, 2109 ms | 660, 663, 664 ms |
| On | 2107, 2108 ms | 1646, 1648 ms |

The runs of one kind agree within 4 ms, so it is one piece of work, not
noise. Building the page costs the same both ways.

Not known: when the long frame falls. The page counts from the end of its
build, so it may be the first draw of the page, before any scrolling; then a
reader sees the page a second later, and scrolling is as before.

## Most likely cause (read, not measured)

Read on 2026-12-23 in our code and in WebKit's source at the tag of tvOS
27.2's WebKit (`WebKit-7625.2.8.13.1`). Nothing here was run.

The browser's test of whether a page is dark by itself (`decide()` in
`DarkPagesStyle.script`) runs at `DOMContentLoaded`. It takes the root's
attribute off, reads the body's background, and puts the attribute back:

1. The read needs computed style, so WebKit resolves the style of the whole
   page at once, without the filter. On `/heavy` that is 5000 rows whose
   style nothing had asked for yet.
2. Putting the attribute back changes `-apple-color-filter` on the root. It
   is inherited, so the next frame resolves every element a second time.
3. Each row now has a renderer with an old style, and a different filter
   counts as a repaint (`StyleDifference.cpp`, line 795), so WebKit also
   works out and invalidates each row's old area, one by one
   (`RenderElement::setStyle`, `repaintBeforeStyleChange`, line 612).

With Dark Pages off there is one style pass and none of step 3. The cost
grows with the number of elements, which fits a fixed second on this page.
Mapping the colours as the page is painted is a less likely cause: WebKit
paints only the part near the screen, and the filter is a little arithmetic
for each colour.

## The one measurement that settles it

Let `/heavy` also show the time from the end of its script to its own
`DOMContentLoaded` listener, and the time and length of the longest frame.
The browser's listener was added at document start, so it runs before the
page's, and the first number holds all of `decide()`. Run it with Dark Pages
off and on:

- The extra second is in the first number, or in the frame right after it:
  it is the test above. The third number says how much is step 1 and how
  much is steps 2 and 3.
- The long frame comes later, during the scrolling: it is painting, and the
  test is not to blame.

If it is the test, the fix to try first: read the body's background with the
attribute still on, and take the attribute off only when the body is
transparent. The browser's default colours set the background of the root
alone, so they cannot be mistaken for the body's, and a page that paints its
body, as most do, is then resolved once.

## Measured in the simulator

2026-12-23, tvOS 27.2 simulator, Release, on a Mac that ran the release
check at the same time, so off and on, and the build before and after the
fix, took turns in one run. `/heavy` now shows the numbers asked for above.
Three runs of each; milliseconds from the end of the page's script. The
full table and the comparison of the other ways are in
[the research note](../research/2026-12-23-dark-pages-restyle.md).

With the page's 5,000 rows the simulator does not show the second: the
longest frame was 202 to 240 ms off, 266 to 305 ms on before the fix and
284 to 303 ms on after it. So the page was made bigger, 30,000 rows:

| Page | Dark Pages | `DOMContentLoaded` | Longest frame |
|---|---|---|---|
| light | off | 13 to 26 | 6268 to 6483 |
| light | on, before | 2894 to 3134 | 11913 to 12239 |
| light | on, after | 2893 to 3041 | 6248 to 6526 |

- The extra time is in the load, in the first frame, not in scrolling:
  the longest frame ended as long after the script as it lasted.
- The first figure, about 3 s, is the read of the background, which has the
  whole page styled. It is not extra: the page has to be styled once, and
  the frame is as long as with Dark Pages off.
- The extra 6 s come after it, from putting the attribute back. The root's
  `data-wb-dark` was written four times: the test ran at
  `DOMContentLoaded` and again when the load finished
  (`BrowserTab.applyDarkPages`), which the reading above had missed.

So the cause is measured for the simulator, and still only likely for the
TV, whose second was not measured again.

## The fix

The test no longer takes the attribute off. It could not read the root with
it on, because the browser's own white for a page with no background looked
like the page's. That white is now `#fffffe`, which the test knows, and it
sits in the first cascade layer, so a page's own colours win over it also
when they are in a layer. The attribute is written only when the answer
changes: never on a light page after document start.

A page dark by itself has the filter taken off once. When nothing had styled
it before it was parsed, that is one styling more than the old test needed,
which read it without the filter: 30,000 dark rows took 8945 to 9224 ms
instead of 6206 to 6401. So a page that says it is dark (`color-scheme`, or
the word `dark` in an attribute of the root or the body) is read without
the filter first, and is as fast as before (6257 to 6389 ms). A dark page
that says nothing keeps the extra styling, if it is parsed before its
first frame.

Without the colour filter (the inversion) a page with no background on its
body still has the attribute taken off for the read. The inversion is not
inherited, so that does not style the whole page.

## Tests

- `DarkPagesStyleTests` run the script through a whole load against a
  stand-in page that counts the attribute's writes and how often the page
  is styled: a light page 0 and 1, a dark one 1 write. They use no clock,
  and they fail with the old test put back.
- `DarkPagesTests.testEveryColourSyntaxIsJudgedByItsColour` reads the same
  count from WebKit: `/dark-syntax` puts it in its title, 3 s after the
  load. It also gained pages with no background, with a dark root, a dark
  root in a cascade layer, and a dark wrapper under a body that inherits.
- `testAPagesOwnDarkThemeIsLeftAlone` and
  `testTheColourFilterDarkensThePageAndKeepsItsPictures` sample the screen
  and hold what the viewer sees.

## Only the TV can say

Whether its second is gone: device checklist 24b, `/heavy` with Dark Pages
off and on.
