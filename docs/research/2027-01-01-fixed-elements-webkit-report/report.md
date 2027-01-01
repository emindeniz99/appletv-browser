# Draft: fixed elements stay behind after a scroll when something is selected

**For the owner** (2027-01-01; nothing has been sent):

- **Where:** a new bug on [bugs.webkit.org](https://bugs.webkit.org/enter_bug.cgi?product=WebKit),
  product WebKit, component Scrolling. It needs a WebKit Bugzilla account.
- **What becomes public:** the report, the two attached files, your account's
  name and the part of its e-mail address before the @. Bugzilla normally shows
  the whole address to people who are logged in (not checked for WebKit's).
- **Recommendation: send it.** Public API alone shows it on iOS, in 10 of 10
  pages after a long press on a word. WebKit's source on 2027-01-01 still has
  the code, and we found no report of it.

Everything from here to "Not part of the report" is the text to post. Attach
[`Fixed.swift`](Fixed.swift) and [`build.sh`](build.sh).

---

## Title

REGRESSION (281074@main)?: [iOS] With a selection in the page,
setContentOffset without animation leaves the layout viewport behind, and
position: fixed elements are hit-tested at their old place

**Component:** Scrolling. **Hardware / OS:** iPhone / iOS 27.

## Steps to reproduce

1. Show a tall page with a `position: fixed` bar at the top in a `WKWebView`.
2. Long-press a word, so that it is selected. (A script's
   `getSelection().setBaseAndExtent()` does the same.)
3. In the app, call
   `webView.scrollView.setContentOffset(CGPoint(x: 0, y: 600), animated: false)`.
4. In the page, read `visualViewport.offsetTop`,
   `bar.getBoundingClientRect().top` and `document.elementFromPoint(60, 60)`.

The attached one-file app does this. Build it with
`build.sh ios <simulator-udid> <out-dir>`, then:

```
xcrun simctl launch --console-pty <simulator-udid> dev.example.fixedelements -start range
```

`-start touch` waits for a real long press, `-start none` is the control.

## Expected

`0`, `0` and the bar, as without a selection.

## Actual

`600`, `-600` and the text behind the bar. The bar is drawn in the right place,
but the page finds it 600 pixels higher, so hit testing at the bar finds what
lies behind it. It stays so until something corrects the layout viewport, such
as `scrollTo(scrollX, scrollY)` in the page.

## How often

Each page is scrolled to 600, 1200 and 600. Wrong scrolls out of 30 (10 pages):

| Before the scrolls | iOS 27.2 | tvOS 27.2 |
|---|---|---|
| nothing | 0 | 0 |
| a tap on text, which selects nothing | 0 | – |
| a long press on a word | 20 | – |
| a script selects a word | 20 | 20 |
| a script puts a caret in the text | 12 | 18 |
| a script puts a caret, then `animated: true` | 0 | 0 |

After the long press it was the same in each page: the first two scrolls wrong,
the third right.

## Versions

iOS 27.2 (24B8117) and tvOS 27.2 (24K150) simulators, WebKit 8625.2.8.13.1,
Xcode 27.2. Not tried on a device, on an older iOS or with a build of main.

## What we think happens

From reading the source, not from a trace. `WebPage::updateVisibleContentRects()`,
for a stable update:

1. It sets the new layout viewport override rect.
2. It calls `selectionIsInsideFixedPositionContainer()`. With a selection, that
   can run a layout (`VisiblePosition::canonicalPosition()`).
3. That layout ends in `LocalFrameView::updateLayoutViewport()`. The scroll type
   is Programmatic during a layout, so it computes the override rect again, from
   `visualViewportRect()`. The new scroll position has not been applied yet, so
   the result is the old layout viewport.
4. `applyScrollUpdate()` then applies the scroll position as a User scroll, which
   leaves the override rect alone.

Until 281074@main (bug 276529), `reconcileScrollingState()` set the override rect
a second time in step 4, which would have hidden this.

This predicts the size of each error: after every scroll the layout viewport is
where the page was before it, unless the new place is where the layout viewport
already stands. With a range and scrolls to 300, 1000, 1700, 200, 900 and 200 it
predicts `offsetTop` 300, 700, 700, -1500, 700 and 0. We saw exactly that, in 3
of 3 pages.

Doing the selection check after `applyScrollUpdate()` may be enough. We have not
built WebKit to try it.

Related: bug 176896 (fixed in 2017) had another cause in the same recomputation
at the end of a layout.

## Our workaround

When the scroll has rested and `visualViewport.offsetTop` or `offsetLeft` is not
0, the page is told to `scrollTo()` where it already is. At 0, 0 that does
nothing, so there it goes one pixel down and back.

---

## Not part of the report

How we met it: [the bug](../../bugs/2027-01-01-fixed-elements-missed-after-a-click.md).

**Our click is not the cause.** WebKit's own click (`_performInteraction:`,
private) puts a caret in the text, as a mouse would, and the caret is what
matters. In the example on tvOS, 19 of 30 scrolls were wrong after that click,
18 of 30 after a script's caret, and none when the scroll was animated. So a
page that selects something itself can show it in the browser without a click.
`settleFixed` covers that too: it looks at the viewports, not at clicks.

On tvOS the example reaches `WKWebView` by name, because the tvOS SDK has no
WebKit header. That is why the report is about iOS. The tvOS runs came before
the example's `-steps` option, which changes nothing unless it is given.

**Proven, by running it:** the two tables' numbers and the six predicted
offsets; that a selection is needed and an animation avoids it; that the bar is
drawn in the right place (a screenshot on iOS after a scripted range); that
`scrollTo()` in the page repairs it, and setting the same offset again does not.

**Read in the source, not run:** the four steps above, in the shipped tag
(`WebKit-7625.2.8.13.1`) and in main at `b9a5a0a81dcf`; that 281074@main
(`3eace12cf58f`, July 2024) took the second update away. The question mark in
the title stands for that: no older iOS was at hand. lldb may not attach to the
simulator's web process, so there is no stack trace.

**Open:**

- A caret fails less often than a range. WebKit looks at a caret only when its
  rect is marked as out of date, which would explain it. Not checked.
- `_scheduleForcedVisibleContentRectUpdate` should repair the page if the four
  steps are right, and it did not (4 of 4 tries). It waits for the next Core
  Animation commit, and the example may make none. A try with a forced commit
  was not run: the Mac was taken by a release check.

**Is it known?** Searched on 2027-01-01: bug titles with "layout viewport",
"fixed position", "position: fixed", "setContentOffset", "getBoundingClientRect" and
"updateVisibleContentRects", four wider searches, and WebKit's commits. Nothing
describes it. The tracker limits how many searches it answers and refused the
one for "offsetTop", so a report under other words is possible. Near, but
different:

- [176896](https://bugs.webkit.org/show_bug.cgi?id=176896): the keyboard, fixed.
- [158325](https://bugs.webkit.org/show_bug.cgi?id=158325): bouncing turned off,
  from 2016, open.
- [257119](https://bugs.webkit.org/show_bug.cgi?id=257119): a fixed button gets no
  `pointerdown` at some scroll positions. From 2023, before 281074@main, and
  without a selection.
- [300690](https://bugs.webkit.org/show_bug.cgi?id=300690): a caret in a fixed
  field on iOS 26. WebKit's answer there was that nothing can be done without a
  test case, which is why ours is attached.
