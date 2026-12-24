# Does Answer Cookie Banners make a page appear later?

2026-12-24. The [note of the day before](2026-12-23-large-page-cost.md) timed
how long the setting keeps a new page busy, and its clock could not say when
the page is seen. This one asks that first, then what the rest of the work is.
tvOS 27.2 simulator, Release, blocking off. Nothing here was measured on the
Apple TV.

## In short

- A page is seen as early with the setting on as with it off, or one display
  frame later: 0 to 12 ms at the median.
- One exception: a large page (5,000 elements) as the first one after the app
  starts. In 1 of 11 of those loads on main the search for banners ran before
  the page was drawn, and it was seen 130 ms later.
- What the setting does cost is a busy page right after it is seen. More than
  a third of that at 5,000 elements was our own doing, one `:is()` rule with
  1,042 selectors. It is one rule for each selector now
  ([bug](../bugs/2026-12-24-cookie-prehide-rule-keeps-the-page-busy.md)).
- Starting the search after a drawn frame stays out: it did not reliably end
  the slow loads.

## Method

[`server.py`](2026-12-24-when-a-page-is-seen/server.py) serves the pages of the
day before. Two clocks say when a page is seen:

- **In the app:** the wall time when WebKit's commit with the page's content
  arrives in the app
  ([`clock.patch`](2026-12-24-when-a-page-is-seen/clock.patch), a throwaway
  build). Every load has a height of its own, so its commit is known by it.
- **In the page:** WebKit's own first-contentful-paint time.

They agree: the app's is 9 to 13 ms later within a session and about 23 ms
later on the first load after a start, with the setting on or off. So no
screen recording was made.

The final run was on a quiet Mac (load about 2): 11 rounds, the variants in
random order, each started afresh and then sent to two other host names. That
gives 11 first loads and 22 loads "on the next site" a variant and size.
Whether WebKit used a new process for the next site was not checked.
[`variants.py`](2026-12-24-when-a-page-is-seen/variants.py) makes the variants
of autoconsent, [`seen.py`](2026-12-24-when-a-page-is-seen/seen.py) the
medians.

## When the page is seen

In the app, median ms from the page's elements being there. "Main" has the
text scan off already.

| | 1,000: first load | 1,000: next site | 5,000: first load | 5,000: next site |
|---|---|---|---|---|
| setting off | 34 | 19 | 62 | 51 |
| main | 33 | 22 | 74 | 63 |
| **one rule for each selector** | 45 | 21 | 74 | 63 |
| search after a drawn frame | 33 | 21 | 76 | 63 |
| both | 33 | 21 | 72 | 63 |

The steps of 11 to 14 ms are single display frames, met or missed.

Seen more than 100 ms after its elements were there, at 5,000 elements: with
the setting off 0 of 11 first loads, main 1 (192 ms), one rule for each
selector 2 (141 and 142), search after a drawn frame 3 (115 to 116), both 0.
On the next site none of 22, in any variant. At 1,000 elements none at all.
The counts are too small to rank the variants.

### A page as a server sends one

The pages above put all their elements in with a script at the very end, the
worst case. A second kind has them in the markup, sent in two halves 80 ms
apart. First-contentful-paint, median ms from the navigation:

| | 1,000: first load | 1,000: next site | 5,000: first load | 5,000: next site |
|---|---|---|---|---|
| setting off | 17 | 20 | 31 | 36 |
| main | 33 | 36 | 48 | 81 |
| **one rule for each selector** | 33 | 39 | 48 | 56 |

So its top is seen 15 to 45 ms later with the setting on; one rule for each
selector takes 25 ms of that back on a large page. Here the later start was
not measured.

The second half waits for the search, which runs before the next frame. When
it reached the app, median ms from the navigation
([`last_part.py`](2026-12-24-when-a-page-is-seen/last_part.py)):

| | 1,000: first load | 1,000: next site | 5,000: first load | 5,000: next site |
|---|---|---|---|---|
| setting off | 105 | 113 | 125 | 132 |
| main | 134 | 142 | 224 | 230 |
| **one rule for each selector** | 129 | 138 | 196 | 209 |

In this page that half is below the screen. Where the part sent last is on
screen, a viewer sees it 24 or 25 ms later with the setting on at 1,000
elements and 71 to 77 at 5,000, the new rules included. A later start of the
search could take most of that away. It stays out: under 100 ms, and only for
what comes last. 2,000 elements were not measured; they should lie between
the two.

## How long the page is busy

Median ms until the main thread is free after the first frame callback, the
clock of the day before:

| | 1,000: first load | 1,000: next site | 5,000: first load | 5,000: next site |
|---|---|---|---|---|
| setting off | 22 | 20 | 72 | 65 |
| main | 71 | 68 | 204 | 204 |
| **one rule for each selector** | 58 | 59 | 158 | 151 |
| search after a drawn frame | 52 | 68 | 201 | 203 |
| both | 41 | 58 | 150 | 151 |

The longest gap between two frames at 5,000 elements, on the next site: 38 with
the setting off, 153 on main, 100 with one rule for each selector.

Time marks inside autoconsent say what the time goes to, at 5,000 elements on
the next site:

| | main | one rule for each selector |
|---|---|---|
| its start and reading the rules | 9 | 9 |
| trying the rules on the page | 54 | 54 |
| styling the page again with the prehide in it | 93 | 41 |

The last row is the time in which autoconsent waits and WebKit styles the
page. With the later start the same time falls before the search.

### With a remote in the hand

Scrolling moves the app's own scroll view and starts at once; parts of the
page not drawn yet wait for the page. A press waits for the page. In the
simulator that is over 0.2 s after the load, sooner than anybody finds
something to press.

On the Apple TV it is longer. An estimate, not a measurement: if it needs
three times as long, a page of 1,000 elements is busy for 0.2 s and one of
5,000 for 0.6 s, 0.45 with the new rules.

Most pages are small. The Web Almanac's 2021 figures
([Markup](https://almanac.httparchive.org/en/2021/markup)) give the median
desktop page 666 elements and the largest tenth 1,902 or more, so 5,000 is
rarer than one page in ten. The slow first loads need such a page and a fresh
start of the app.

## The one rule with 1,042 selectors

autoconsent hides the banners it knows until they are answered. Our change to
it sends that as `:is(<all selectors>) { … }`, so that one WebKit cannot parse
does not take the rest with it. WebKit files a rule under the id, class or tag
its selector ends in. This one ends in none, so all 1,042 were tried on every
element. Style and layout with the rule put in, in the Mac's own WebKit
([`selector_cost.py`](2026-12-24-when-a-page-is-seen/selector_cost.py)), median
ms:

| | 1,000 elements | 5,000 elements |
|---|---|---|
| one `:is()` list | 9 | 44 |
| the same without its 178 selectors with `:has()` | 2 | 4 |
| one rule for each selector | 2 | 4 |
| one plain list, no `:is()` | 2 | 4 |

The plain list is as fast but goes whole when WebKit cannot parse one
selector. One rule for each keeps the reason for the `:is()`.

## Does a banner show for longer?

The split rule must not let a banner be seen that the list hid. The last build
loaded pages with three kinds of banner, 6 times each with both forms, the
order drawn afresh each time. Every frame callback in which the page's own
script found the banner visible counts, and so does the time from the load until
it was answered or hidden:

| Banner, elements | Frames, list | Frames, split | Answered after, list | Answered after, split |
|---|---|---|---|---|
| OneTrust, 1,000 | 6 | 5 | 571 ms | 564 ms |
| OneTrust, 5,000 | 4 | 6 | 692 | 653 |
| a rule's banner, 1,000 | 11 | 9 | 67 | 58 |
| a rule's banner, 5,000 | 18 | 16 | 204 | 148 |
| hidden, not answered, 1,000 | 6 | 6 | 64 | 56 |
| hidden, not answered, 5,000 | 4 | 4 | 141 | 110 |
| all 36 loads | 49 | 46 | | |

The times are medians. Two of the 36 loads with the split rule took much
longer, 646 and 246 ms, with one frame each; none with the list did. Another
program's tests started on the Mac near the end of the run, and the cause of
the two was not looked for.

## Not known

- The Apple TV: none of this ran on it.
- What the search costs when it repeats, every half second for up to 10 s on a
  page without a banner.
- How real pages from the network behave: these come from the same Mac.
