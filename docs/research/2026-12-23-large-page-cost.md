# What the browser adds to a new page's work

2026-12-23. The question came from the Dark Pages work: a page of 30,000
rows took 6.3 s by its own clock in the app and 0.15 s in a bare web view.
Everything here ran in a tvOS 27.2 simulator, Release. None of it is a figure
for the Apple TV.

## In short

- The 40 times holds for one odd page, thousands of identical siblings, and
  comes from the block lists. On a page built like a site's it is not there.
- What such a page does pay for is Answer Cookie Banners: it keeps the page's
  main thread busy right after the load. A scan of the page's whole text,
  whose result nothing read, was a quarter of that at 1,000 elements and 40%
  at 5,000. Without it the main thread is free 18 ms sooner at 1,000 elements
  and 109 ms sooner at 5,000
  ([bug](../bugs/2026-12-23-cookie-text-scan-keeps-the-page-busy.md)).
- **No table here says when a viewer sees the page.** The clock was meant to,
  and does not ([below](#what-the-clock-really-measures)). The
  [note of the next day](2026-12-24-when-a-page-is-seen.md) does.
- Starting the search for banners after a drawn frame was tried and dropped:
  on top of the fix it brought 3 ms.
- About 58 ms at 1,000 elements and 163 at 5,000 remain between the app with
  the setting on and off. The next note says what they are.

## Method

- **One page, two apps.** [`server.py`](2026-12-23-large-page-cost/server.py)
  serves both the app and a bare web view
  ([`Bare.swift`](2026-12-23-large-page-cost/Bare.swift)) the same page, at the
  same viewport and scale (1097 by 617 at 2x, the browser's 175% zoom).
  `mixed` is built like a site: cards of 12 elements with ids, links and many
  classes under a style sheet of 300 rules. `rows` is N identical siblings.
- **What is timed.** The elements enter the page in one step in its last
  script, and the clock starts there. It stops when a message the page posts
  to itself from its first frame callback arrives: the tables call this
  "free".
- **Taking turns.** The variants alternate in every round. The final run
  starts a page only while the Mac's one-minute load average is under 12.
- **Leaving parts out.** A throwaway build with a launch argument left out one
  part of the app at a time:
  [`switches.patch`](2026-12-23-large-page-cost/switches.patch), not for
  merging. With it, `-WBCostSkip early` starts the search after the first
  frame and `scan` puts the text scan back. The final run used an older form
  of the patch with the same four variants.

### What the clock really measures

The message was thought to arrive when the first frame is drawn. It arrives
when the main thread gets to it, after anything queued before it. Time marks
put into autoconsent on 2026-12-24, on a busy Mac, show what that was. One
load of 1,000 elements: the frame callback ran at 6 ms, autoconsent's rules
arrived at 14, its search ran from 28 to 68, and the message arrived at 68. In
most loads the frame callback came before the search, and drawing follows the
callback in the same step.

So the old figures are the time until the page's main thread is free again
after its first frame callback. Two rounds of measurements, and the first
version of the bug file, read them as the time until the page is seen. They
do not show that. It is not shown either that the search never delays the
drawing: in one first load of 5,000 elements it ran before the callback. That
needs a clock outside the page's main thread.

Three other mistakes on the way, so nobody repeats them:

- The ads lists take `127.0.0.1` and `localhost` out of the rules that hide
  elements on every site. A test of that hiding, or of its cost, needs another
  name for the Mac. The first figures were taken on `127.0.0.1` and showed
  blocking cheaper than it is.
- Timed to the start of the second frame callback, the clock also counted
  whatever ran between the two.
- A busy Mac doubled some figures: the first "120 ms" for the app without
  blocking was 50 ms on a quiet one.

## Which part of the app

Page of 1,000 mixed elements, blocking off, one launch of five loads, median
of loads 2 to 5, ms to the start of the second frame callback:

| Left out | Second callback |
|---|---|
| nothing | 70 |
| the per-page scripts | 18 |
| every script the app runs in the page | 18 |
| the base scripts (video shim, bridges) | 70 |
| the colour filter | 72 |
| the user style sheets | 70 |
| the work after the load (zoom, Reader's check) | 64 |
| the tab's snapshot | 68 |

Turning off only Answer Cookie Banners gave 18 ms too.

## Answer Cookie Banners

The final run, at night on a quiet Mac (load 2 to 5), Release: three rounds
of four loads a variant and size, the variants taking turns. Median of the
nine loads that were not the first after a start, with the lowest and the
highest, in ms:

| Free after | 1,000 | 5,000 |
|---|---|---|
| bare web view | 9 (7-11) | 34 (30-35) |
| app, setting off | 14 (14-16) | 76 (54-80) |
| app, before | 90 (88-91) | 348 (344-352) |
| search after a drawn frame | 70 (67-74) | 246 (243-249) |
| **without the text scan** | 72 (69-74) | 239 (233-246) |
| both | 69 (67-69) | 236 (233-249) |

| Longest gap between frame callbacks | 1,000 | 5,000 |
|---|---|---|
| app, setting off | 19 | 54 |
| app, before | 67 | 240 |
| search after a drawn frame | 51 | 167 |
| **without the text scan** | 71 | 236 |
| both | 49 | 161 |

The first load after a start tells the same story, 3 to 18 ms higher.

**Kept: no text scan.** It costs a viewer nothing, as its result was never
read.

**Dropped: starting the search after a drawn frame.** The idea was that
autoconsent asks for an idle callback, which WebKit has switched off, and so
searches in a zero timer, before the page is drawn. The browser gave it a
callback of its own that waited for a drawn frame. Without the scan that frees
the main thread 3 ms sooner at either size. It shortens the longest gap by 22
and 75 ms, because the same work falls into two frames; it is not done sooner.
That was not worth a second start time for the search and a stand-in for a
WebKit function.

### What the viewer sees of a banner

Measured for the later start, the change that could have moved it, with
blocking off, six loads each. Median ms from the load to the answer, and the
frames drawn with the banner showing until then:

| Banner | 1,000: before | 1,000: later start | 5,000: before | 5,000: later start |
|---|---|---|---|---|
| hidden in advance, then answered (OneTrust) | 612, 1 frame | 612, 1 frame | 901, 1 frame | 900, 1 frame |
| answered by a rule, not hidden in advance | 112, 2 frames | 112, 3 frames | 402, 3 frames | 400, 2 to 3 frames |
| can only be hidden | 64, 1 frame | 44, 1 frame | 130, 1 frame | 130, 1 frame |

All 72 were answered or hidden. These loads were not repeated for the text
scan alone, which touches no banner; the tests named in the bug file cover
that it still answers them.

## The block lists' hiding rules

With Answer Cookie Banners off, the app is 5 ms behind the bare view at 1,000
mixed elements and 42 ms at 5,000, block lists included.

Six lists hold 296 selectors with `~`; 47 apply on every site, and 27 of those
end in a tag or `*`, so WebKit tries them on many elements and walks each
one's earlier siblings. `#cmdTextDisplay ~ *`, in the badware list, has nothing
else to narrow it.

The lists alone in the bare web view, "without" meaning without the selectors
that walk siblings. Median ms until free of four loads, two rounds. Here the
work is WebKit's own style and layout, which come before anything is drawn:

| | 5,000 mixed | 5,000 rows | 30,000 rows |
|---|---|---|---|
| no list | 33 | 26 | 113 |
| badware | 36 | 144 | 4,156 |
| badware, without | 34 | 26 | 115 |
| ads | 56 | 42 | 208 |
| ads, without | 54 | 42 | 202 |
| annoyances | 38 | 24 | 114 |

So the sibling selectors cost something only in the badware list, and only on
a page with very many children in one parent.

## What came of it

- Whether a page is seen later because of Answer Cookie Banners, and what the
  58 and 163 ms are: [the next note](2026-12-24-when-a-page-is-seen.md).
- Whether the badware list's sibling selectors can go or be rewritten: open.
