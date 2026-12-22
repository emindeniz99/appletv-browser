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
reader sees the page a second later, and scrolling is as before. Next: log
the time of the longest frame on the page, and run a long Wikipedia article
both ways.
