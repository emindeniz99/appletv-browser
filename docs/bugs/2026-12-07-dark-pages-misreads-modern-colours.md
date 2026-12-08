# Dark Pages leaves a light page white when its colour is oklch, lab or color()

Status: fixed (df70db7c)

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

## Fixed

`lum()` fills a 1×1 canvas, which the page never sees, with the computed
colour and reads the pixel back, so WebKit converts every colour syntax to
sRGB. When the body and the root are transparent, `ownDark()` also tests
the lowest painted element under the screen's centre that covers three
quarters of the screen. A dark wrapper that a script adds after
`DOMContentLoaded` is still missed, and such a page is darkened as before.

- `DarkPagesStyleTests` run the script in JavaScriptCore against a
  stand-in page: each colour syntax, the wrapper, a small dark card that
  must not decide, and transparency. They failed on the old script.
- The test server's `/dark-syntax?case=` (test page 13o) holds the probe's
  cases. `DarkPagesTests.testEveryColourSyntaxIsJudgedByItsColour` reads
  the decision from the title in a tvOS 27.2 simulator: with the old
  script `oklch-light`, `lab-light` and `p3-white` read `own` and
  `wrapper-dark` read `on`, which confirms the audit's Mac result on tvOS;
  with the fix all seven cases pass.

Not checked on the Apple TV.
