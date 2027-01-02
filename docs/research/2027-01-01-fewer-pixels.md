# Drawing pages with fewer pixels to save memory

2027-01-01. On a 4K Apple TV a page is drawn with two pixels for each point.
Does drawing it with fewer save enough memory to be worth building
([the idea](2027-01-01-news-from-other-browsers.md#draw-pages-with-fewer-pixels))?

**Yes.** At one pixel a point the page process's peak fell by 32%, 60% and 49%
on the three pages chosen to decide, where the rule asked for 20% on two.

So the reload after a page's process ended draws that page with one pixel a
point, and nothing else changes
([`engine.md`](../engine.md#browserwebview)).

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

## On the TV

Apple TV 4K (2nd generation), tvOS 27.3.1, Release build. Physical footprint
in MB, the number the memory limit counts: the median of the runs, lowest to
highest in brackets.

| Page | Pixels a point | Runs | Peak | Against 2 | Settled |
| --- | ---: | ---: | ---: | ---: | ---: |
| `/article` | 2 | 3 | 165 (165–165) | | 135 (68–135) |
| | 1.5 | 3 | 134 (133–142) | −19% | 116 (116–116) |
| | 1 | 3 | 112 (111–124) | **−32%** | 105 (104–105) |
| `/grid` | 2 | 3 | 236 (222–246) | | 162 (162–163) |
| | 1.5 | 3 | 173 (164–182) | −27% | 122 (122–122) |
| | 1 | 3 | 94 (91–95) | **−60%** | 78 (77–79) |
| Wikipedia's list | 2 | 3 | 287 (274–289) | | 155 (154–155) |
| | 1.5 | 3 | 210 (195–210) | −27% | 133 (131–133) |
| | 1 | 3 | 145 (135–145) | **−49%** | 120 (120–122) |
| `/feed`, no vote | 2 | 3 | 227 (225–228) | | 164 (164–164) |
| | 1 | 3 | 124 (107–125) | −45% | 83 (82–84) |
| BBC News, no vote | 2 | 2 | 288 (249–326) | | 180 (179–181) |
| | 1 | 3 | 173 (173–192) | −40% | 143 (142–143) |

- **Looks:** how many times in a run the memory was read, about once in six
  seconds, 6 to 13 times. Peak is the highest of them, so a short spike between two looks is
  missed. Settled is after 7 s back at the top.
- **The kernel's own peak,** which misses nothing, exists for three runs, from
  tvOS's reports: `/grid` 298 MB at 2 and 101 MB at 1, `/article` 132 MB at 1.
- The app itself (about 50 MB) and WebKit's GPU process (about 20 MB) hardly
  change.
- **Wikipedia at 1.5 is not quite the same page:** it was laid out 933 points
  wide and 60,303 high, against 974 and 46,238 at 2 and 1. All other pages had
  one layout at every scale.
- **Where a page ends:** 1,041 to 1,290 MB, on a page that took memory until
  tvOS ended it. Our pages are far below it. What counts for a page near it is
  the difference in MB: 53 to 142 on these five pages.
  Corrected on 2027-01-02: that page came over `http`, and tvOS's reports name
  its process `com.apple.WebKit.WebContent.Enhanced…`. A real `https` page, in the
  ordinary `com.apple.WebKit.WebContent`, ended at 844 and 850 MB, both for
  `highwater` ([the bug](../bugs/2026-11-07-page-process-keeps-ending.md)). So
  the room for an ordinary page is smaller than this said.

### How the memory was read

WebKit's own account (`+[WKProcessPool _webContentProcessInfo]`) is empty on
the TV. Instruments' Activity Monitor reads the kernel's figure for every
process, but lost the TV after a second in nearly every recording, so
`measure.mts` starts one recording after another along the path and refuses a
run with fewer than six looks or a hole of 15 s. The runs it refused were
done again. The Mac was busy with other work the whole time, which slows the
pages' loading, not what they hold.

**The TV was short of memory during these runs** (found on 2027-01-02).
Instruments' service on the TV, `DTServiceHub`, kept what it recorded. tvOS's
reports have it at 125 MB at 18:13 and 18:31, at its limit of 2,098 MB five times
between 19:25 and 20:57, where tvOS ended it, and at 1,897 MB from 21:36 on.
The TV has 3 GB. The runs in the table were taken from 19:05 to 21:27, while
it filled up again and again, and WebKit gives memory back when the system is short of it, so
the numbers in the table may be too low, by how much is not known. Which scale a run had was
mixed, so no scale was favoured on purpose, but the service's size was not
written down run by run. What does not depend on it: the kernel's own peaks of
`/grid`, 298 MB at 2 and 101 MB at 1, taken while the service held 125 MB. They
say the same as the table. The endings on `/grow` do not differ either: 1,041 to
1,290 MB with 125 MB in the service, 1,163 to 1,441 MB with 1,897 MB.
How to see and end the service:
[`testing.md`](../testing.md#the-memory-of-a-page-on-the-tv).

### Whether the switch took

Each run read `devicePixelRatio` in the page (2, 1.5 and 1) and the scale of
the layers that hold its pictures (the same): on `/grid` 45 MB of layers at 2,
25 to 33 MB at 1.5 and 15 MB at 1. The peak falls by more
than the layers do. With one pixel a point WebKit should also choose the
smaller file of a `srcset` and decode a large picture to a smaller size; that
is an explanation, not something measured here.

## In the simulator

One run each, for the method only. WebKit's account works there and agreed
with macOS's `footprint` (68 MB both). The simulator is no guide to the TV:
`/article` did not change there at all.

| Page | Peak at 2 | at 1.5 | at 1 |
| --- | ---: | ---: | ---: |
| `/article` | 116 | 117 | 127 |
| `/grid` | 153 | 130 | 83 |
| `/feed` | 81 | 69 | 78 |

## What else changes at one pixel a point

| Question | Answer | Seen on |
| --- | --- | --- |
| Does the page load again or lay out anew when the scale changes? | No. Changed while the page was open, `devicePixelRatio` went from 2 to 1 with the same document, width and height | TV |
| Does it choose smaller pictures? | It should, from a `srcset`; which file it took was not read | – |
| Is text worse? | Softer, and readable. Lines one pixel of the TV wide turn grey | TV, `/sharp` and `/article` |
| Is a video worse? | No. The same lines as a video stay black and white to the pixel | TV, `/sharp` |
| Does a click land where the pointer is? | Yes: three buttons 14 points wide, as at 2 | TV, `/small-targets` |
| Zoom, Reader, PDF, the Magnifier, Smart Focus | Their UI tests pass with every page at 1: `FirstPageZoomTests`, `CrossSiteZoomTests`, `ReaderTests`, `PDFReaderTests`, `MagnifierUITests`, and 13 tests of `SmartFocusTests`, which was stopped before its end | Simulator |
| A tab's picture in All Tabs | Not checked; it is a picture of the page, so it should be softer too | – |

## What was built

`PagePixels` (BrowserCore): after a page's process ended, its site is drawn
with one pixel a point in that tab, until the tab opens another site or the
app starts again. Two things the trial showed shaped it:

- **The reason does not say memory.** Every ending at tvOS's limit reached
  the app as WebKit's reason 3, a crash, never as its memory limit. So a
  crash counts too; only the CPU limit and an ending by the app do not.
  Since 2027-01-02 an ending out of sight does not either
  ([bug](../bugs/2027-01-02-page-comes-back-softer-from-the-background.md)).
- **The next site must be made sharp early.** Set with the page's answer, as
  the page zoom is, it came too late: WebKit had started the new site's
  process with the old site's scale (`PagePixelsUITests` failed on it). It is
  set when the navigation is allowed.

1.5 for every page, the runner-up, is not built: it makes every page a little
softer to help the few that run out.

**Seen on the TV with the built feature:** a page was sharp at first (2), took
memory until tvOS ended it, came back at 1, the site's next page was at 1,
another site at 2, and the first site after that at 2 again. The log says
`Web content process ended on … (crash); reloading, drawn with fewer pixels`.

## Not known

- Whether a real page that ends for memory lives longer with it. No page was seen to
  end by itself; the one of
  [the open bug](../bugs/2026-11-07-page-process-keeps-ending.md) goes on
  growing, and fewer pixels do not stop that.
- How it looks from the sofa: nobody has sat in front of it.
- Another Apple TV model, whose limit may differ.

## The scripts

In [`2027-01-01-fewer-pixels/`](2027-01-01-fewer-pixels/): `trial.diff` (the
launch flags and the probe that scrolls, on top of the built feature),
`pictures.swift` and `server.py` (the pages), `measure.mts` (the runs),
`footprints.py` and `ending.py` (Instruments' recordings and tvOS's reports as
text), `summary.py` (the tables).
