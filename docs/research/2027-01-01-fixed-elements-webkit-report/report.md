# Draft: fixed elements stay behind after a scroll when something is selected

**For the owner** (2027-01-01, checked again and shortened 2027-01-02;
nothing has been sent):

- **Where:** a new bug on [bugs.webkit.org](https://bugs.webkit.org/enter_bug.cgi?product=WebKit).
  It needs a WebKit Bugzilla account. Fields: Product WebKit, Component
  Scrolling, Version Safari 27, Hardware iPhone / iPad, OS iOS 27; leave
  Priority and Severity as they are.
- **What becomes public:** the report, the two attached files, your account's
  name and the part of its e-mail address before the @. Bugzilla normally shows
  the whole address to people who are logged in (not checked for WebKit's).
  The files hold no name, path, device or address; the app's id is
  `dev.example.fixedelements`.
- **Recommendation: send it, in this form.** Sure of the fault: it came out
  again on 2027-01-02, with public API only, in 10 of 10 pages. Fairly sure
  of the cause: every step is in the shipped source and in today's main, and
  it predicts each offset we measured, but no debugger has seen it. No
  report of it was found.
- **What the second check changed:**
  - The title no longer says REGRESSION. WebKit's guidelines keep that word
    for a regression that was tested, and no older iOS was at hand. The
    commit is named in the text as a guess.
  - It is about iOS only. WebKit is no public framework on tvOS, so a tvOS
    column invites "not supported" and the tvOS half of the example used
    private API. The files to attach are new and iOS only:
    [`attachment/FixedElements.swift`](attachment/FixedElements.swift) and
    [`attachment/build.sh`](attachment/build.sh). The old `build.sh` also
    needed `timeout`, which a Mac does not have.
  - The WebKit version was the tvOS simulator's. The iOS 27.2 simulator has
    8625.2.8.10.7.
- **Last line of the text:** the `Co-Authored-By` line is your rule for
  AI-drafted text on GitHub. Bugzilla has no such custom; drop it there if
  you like.

How it was checked, and what was not:
[`../2027-01-02-upstream-reports.md`](../2027-01-02-upstream-reports.md).

Everything from here to "Not part of the report" is the text to post.

The text is plain, with each paragraph on one line: a tracker keeps every line
break, so a wrapped paragraph would show cut sentences.

---

```text
Title: [iOS] position: fixed elements are hit-tested in the wrong place after a non-animated setContentOffset, when something is selected

When some text in the page is selected and the app scrolls the web view without an animation, a `position: fixed` bar is still drawn in the right place, but the page thinks it is somewhere else. document.elementFromPoint() at a point on the bar returns the text behind it.

STEPS TO REPRODUCE

1. Show a tall page with a `position: fixed` bar at the top in a WKWebView.
2. Long-press a word to select it.
3. In the app, call `webView.scrollView.setContentOffset(CGPoint(x: 0, y: 600), animated: false)`.
4. In the page, call `document.elementFromPoint(60, 60)`, a point on the bar.

The attached app does this with public API only:

    ./build.sh <simulator-udid>
    xcrun simctl launch --console-pty <simulator-udid> dev.example.fixedelements -start range

`-start range` selects a word by script, `-start touch` waits for your long press, and `-start none` shows it working without a selection.

EXPECTED

elementFromPoint returns the bar. visualViewport.offsetTop is 0.

ACTUAL

elementFromPoint returns the text behind the bar. visualViewport.offsetTop is 600, and the bar's getBoundingClientRect().top is -600. It stays wrong while the page rests there; scrollTo(scrollX, scrollY) in the page puts it right.

HOW OFTEN

10 pages, each scrolled to 600, 1200 and 600, so 30 scrolls:

- nothing selected: 0 wrong
- a word selected, by long press or by script: 20 wrong (the first two scrolls in every page)
- a caret placed by script: 12 wrong
- a word or a caret, with animated: true: 0 wrong

VERSIONS

iOS 27.2 (24B8117) simulator, WebKit 8625.2.8.10.7, Xcode 27.2. Not tried on a device, on an older iOS or with a build of main.

POSSIBLE CAUSE

This comes from reading the source, not from a debugger. In WebPage::updateVisibleContentRects():

1. The new layout viewport is set.
2. selectionIsInsideFixedPositionContainer() is called. With a selection, this can run a layout.
3. That layout computes the layout viewport again in LocalFrameView::updateLayoutViewport(), but from the old scroll position, because the new one has not been applied yet.
4. applyScrollUpdate() applies the new scroll position, and the old layout viewport stays.

Checking the selection after applyScrollUpdate() may be enough. We have not built WebKit to try it.

It may date from 281074@main (bug 276529), which removed a second update of the layout viewport that would have hidden this.

Possibly related: bug 257119 (the same symptom without a selection, from 2023).

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>
Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
```

---

## Not part of the report

How we met it: [the bug](../../bugs/2027-01-01-fixed-elements-missed-after-a-click.md).

**Our click is not the cause.** WebKit's own click (`_performInteraction:`,
private) puts a caret in the text, as a mouse would, and the caret is what
matters. In the example on tvOS, 19 of 30 scrolls were wrong after that click,
18 of 30 after a script's caret, 20 of 30 after a script's range, and none
when the scroll was animated. So a page that selects something itself can
show it in the browser without a click. `settleFixed` covers that too: it
looks at the viewports, not at clicks.

[`Fixed.swift`](Fixed.swift) and [`build.sh`](build.sh) are the example
those tvOS numbers came from. On tvOS it reaches `WKWebView` by name,
because the tvOS SDK has no WebKit header, and clicks through private API.
They are not for the report.

**Run again on 2027-01-02** (iOS 27.2 simulator, both examples): nothing 0
of 30, a script's range 20, a script's caret 12, caret or range with an
animation 0, and the six predicted offsets in 3 of 3 pages.

**Not run again:** the long press (20 of 30) and a tap that selects nothing
(0 of 30) are from 2027-01-01; they need a finger. The screenshot that shows
the bar drawn in the right place is from then too.

**Read in the source, not run:** the four steps, in the tag the iOS 27.2
simulator ships (`WebKit-7625.2.8.10.7`, where the function is in
`WebPageIOS.mm`) and in main at `f67cb01623f6` (331878@main, where it has
moved to `WebPageCocoa.mm`); that 281074@main (`3eace12cf58f`, July 2024)
took the second update out of `reconcileScrollingState()`. lldb may not
attach to the simulator's web process, so there is no stack trace.

**Open:**

- A caret fails less often than a range. WebKit looks at a caret only when
  its rect is marked as out of date (`FrameSelection::recomputeCaretRect()`),
  which would explain it. Not checked further.
- `_scheduleForcedVisibleContentRectUpdate` should repair the page if the
  four steps are right, and it did not (4 of 4 tries, 2027-01-01). It waits
  for the next Core Animation commit, and the example may make none. A try
  with a forced commit was not run.
- The example reads the page one second after it has the scroll. On a Mac
  under heavy load the first version, which waited one second and no more,
  once read a page that did not have the scroll yet (1 of 30 in a control
  run). The attached one waits for `scrollY` first.

**Is it known?** Searched on 2027-01-01 and again on 2027-01-02 through the
tracker's search API: bug titles with "layout viewport", "visualViewport",
"offsetTop", "elementFromPoint", "setContentOffset", "fixed" in Scrolling
and "fixed selection", all since July 2024, and comments that name
`selectionIsInsideFixedPositionContainer`, `setContentOffset` or
281074@main. Nothing describes it. A report under other words is possible.
Near, but different:

- [176896](https://bugs.webkit.org/show_bug.cgi?id=176896): the keyboard,
  fixed in 2017; another cause in the same recomputation after a layout.
- [158325](https://bugs.webkit.org/show_bug.cgi?id=158325): bouncing turned off,
  from 2016, open.
- [257119](https://bugs.webkit.org/show_bug.cgi?id=257119): a fixed button gets no
  `pointerdown` at some scroll positions. From 2023 (iPadOS 16), before
  281074@main, in Safari and without a selection; open. The nearest one: the
  same symptom from another start. The text names it.
- [300690](https://bugs.webkit.org/show_bug.cgi?id=300690): a caret in a fixed
  field on iOS 26. WebKit's first answer there was that nothing can be done
  without a test case, which is why ours is attached. It was then merged into
  [300952](https://bugs.webkit.org/show_bug.cgi?id=300952), a wrong caret rect
  at large scroll offsets, fixed in 301719@main.
- [310202](https://bugs.webkit.org/show_bug.cgi?id=310202): the scroll update
  now carries the layout viewport rect (309856@main, March 2026). It is not
  used to set the override rect again, so it does not repair this.
- [290794](https://bugs.webkit.org/show_bug.cgi?id=290794): the test that
  came with 281074@main fails on iOS; open.
