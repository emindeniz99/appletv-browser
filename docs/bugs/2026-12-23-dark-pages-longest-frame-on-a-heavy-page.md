# Dark Pages adds a second to the heavy page's longest frame on the TV

Status: open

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
