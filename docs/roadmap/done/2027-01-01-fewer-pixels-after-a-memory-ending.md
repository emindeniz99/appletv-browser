# A page that ran out of memory comes back lighter

From [the news of other browsers](../../research/2027-01-01-news-from-other-browsers.md#draw-pages-with-fewer-pixels):
another browser draws a page that ran out of memory with one pixel a point
instead of a 4K TV's two. The idea and WebKit's name for the switch are all
that came from it; it has no licence.

[Measured on the Apple TV](../../research/2027-01-01-fewer-pixels.md) first,
with the rule fixed before: 32%, 60% and 49% off the page's peak on the three
pages that decided, where 20% on two of them was asked for. So now the reload
after a page's process ended draws that site with one pixel a point, until the
tab opens another site or the app starts again. Everything else stays sharp.
What it does is in [`engine.md`](../../engine.md#browserwebview). Seen on the
Apple TV with a page that tvOS ended for memory.

Tests: `PagePixelsTests` and `PagePixelsUITests`.
