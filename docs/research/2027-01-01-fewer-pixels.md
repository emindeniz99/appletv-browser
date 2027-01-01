# Drawing pages with fewer pixels to save memory

2027-01-01. Question: on a 4K Apple TV a page is drawn with two pixels for each
point. Does drawing it with fewer save enough memory to be worth building
([the idea](2027-01-01-news-from-other-browsers.md#draw-pages-with-fewer-pixels))?

## The plan, written before the first number from the TV

- **The switch:** WebKit's private `_setOverrideDeviceScaleFactor:`, set on
  the web view before its first load, at 2, 1.5 and 1.
- **The pages that decide:** our own `/article` (60 large pictures, one file
  each) and `/grid` (300 cards, each picture from a `srcset`), and Wikipedia's
  list of the national parks of the United States. Beside them, without a
  vote: our `/feed` (150 moving cards, each a layer) and the BBC News front
  page.
- **The path:** 8 s still, down at 1,500 points a second for 30,000 points or
  to the page's end, 3 s still, up at 3,000 points a second, 15 s still.
- **Runs:** three of each page at each scale, in an order that mixes them, in
  a private tab (nothing cached from the run before), blocking on.
- **The rule:** worth building only if at 1 the page process's peak falls by
  at least 20% on two of the three pages that decide.
