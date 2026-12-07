# Dark Pages leaves a light page white when its colour is oklch, lab or color()

Status: open

Found in the audit of what came from Webby
([`2026-12-07-webby-audit-ui.md`](../research/2026-12-07-webby-audit-ui.md), M2).

## What happens

Dark Pages leaves a page alone when it decides the page is dark already
(`own`). A light page whose body background is written as `oklch()`,
`lab()` or `color(display-p3 …)` reads as dark, so it stays white with Dark
Pages on. Tailwind 4's default palette is `oklch()`. In the other
direction, a dark site that paints its background on a full-page wrapper,
with a transparent body and root, reads as light and gets inverted into a
light page.

## The cause

`lum()` in `DarkPagesStyle.script`, Webby's test, takes the first three
numbers of the computed `background-color` as 0 to 255 sRGB channels.
WebKit returns these colour functions in their own syntax, so
`oklch(0.985 0.002 247.8)` gives a luminance of 0.11, under the 0.4 limit.
`ownDark()` looks only at `body` and the root.

## Evidence

[`dark-pages-probe.swift`](../research/2026-12-07-webby-audit-ui/dark-pages-probe.swift)
runs the same `lum()` in a WKWebView on macOS 27.2: `#fff` and `#111`
decide right; light `oklch()`, `lab()` and `color(display-p3 1 1 1)`
decide "own"; a transparent body over a dark wrapper decides "on". Not
run in the tvOS simulator.

## Fix

Let WebKit convert the colour: fill a 1×1 canvas with the computed value
and read the pixel back as sRGB. When `body` and the root are transparent,
test the element at the screen's centre too. Add test pages for each case.
