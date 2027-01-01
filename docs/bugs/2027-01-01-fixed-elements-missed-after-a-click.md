# After a click, a tap on a fixed header or field goes to what lies behind it

Status: fixed (b78f9039)

Found on 2027-01-01 by two checks of `mise run e2e:quick` that failed now
and then on main: "clicking a field announces a prompt, without a value" and
"text typed on the phone fills the field and submits it". The app was wrong,
not the test.

**What a viewer meets.** With a phone as the remote: tap something in a page,
scroll, then tap a search field or a link in a bar that stays on the screen.
No prompt opens, or the link does nothing, until the next scroll happens to
put the page right. The screen shows the bar where it belongs the whole time.
The same page is fine until the first click in it, and a new page starts fine.

**Cause.** Once WebKit has clicked in a page (Trusted Clicks, on by default
since 2026-12-17, `917cad05`), a scroll the browser makes in one step leaves
the page's layout viewport where it was. WebKit lays `position: fixed`
elements out against that viewport, so in the page they stay at the old
place while the screen shows them at the right one. The click script asks
`elementFromPoint`, gets the body, and WebKit's own click lands there too.
A scroll of many small steps ends with the viewport right or a few points off.

One failing run (Release, tvOS 27.2 simulator, load 8), logged at the click:

| | Failing | Passing |
|---|---|---|
| Pointer | 304, 754 | 304, 754 |
| Toolbar, screen over the page | hidden, none | hidden, none |
| Moves or clicks refused (`canTakePointer`) | none | none |
| Scroll offset, native / page (x 1.75) | 1120 / 640 | 448 / 256 |
| The click's answer | `click` on the body | `text`, the field |

A second build read the page at the click: with the same pointer, the field's
top was at 765 CSS pixels in a failing click and at 309 in a passing one, and
`visualViewport.offsetTop` was -457 and 0. 457 pixels is the scroll.

**Why only now and then.** The test moves the pointer to the top edge in four
moves and then scrolls up. Usually the last move pushes against the edge and
the page scrolls on for 0.3 s in small steps, which hides it. When the app's
main thread is busy for a moment, the phone's moves arrive as one, nothing is
pushed, and the scroll is a single step. The load does not decide it, the
moment does. A new simulator converts its block lists during these checks;
that this makes the busy moments more frequent is likely, not proven. Nothing
of the last ten days is part of it: no move or click was refused, and the
DASH wait and the profile picker's checks run after the click or change
nothing here.

**Reproduced** each time, without the other steps: click in a page with a
fixed field, then scroll it in steps of 457 CSS pixels from the phone. The
field was out of place after the second step at the latest. Before
the click the field stays right; the script's own click (a double tap's
second) does not start it, WebKit's does.

**Fix.** When the page has rested for 0.4 s after a scroll (`ScrollSettle`),
and before a click that comes sooner, `PageFunctions.settleFixed` scrolls the
page to where it already is if the two viewports disagree. WebKit then works
the layout viewport out again. WebKit returns early for a scroll to 0, 0 from
there, so at the top of the page it goes one pixel down and back. Other ways
tried in the simulator: asking WebKit to send the visible rect again
(`_scheduleForcedVisibleContentRectUpdate`, `_updateVisibleContentRects`) and
making the page lay out again changed nothing; `scrollTop =` works except on
a page with `scroll-behavior: smooth`.

**Checks.** `SettleFixedTests` and `ScrollSettleTests` hold the rules. The
phone's e2e test has a check of its own, "after a click, a bar fixed to the
screen stays where it shows when the page scrolls", which needs no luck.

Main (`e14e66f6`) against the fix, Release builds, tvOS 27.2 simulator:

| | Main | Fix |
|---|---|---|
| `e2e:quick`, a new simulator each run: the two checks failed | 2 of 12 | 0 of 12 |
| The same runs: the new check failed | 12 of 12 | 0 of 12 |
| The quick test's steps with the scroll forced into one step: no prompt | 12 of 12 | 0 of 12 |

The first row alone proves little, as the failure is rare; the third is the
same failure without the luck. One run of the fix failed another check, "the
credential connects as that phone", at a load of 104: its 5 s wait ran out
before any page was open.

**Not known.**

- It was seen in the simulator only; nobody tried it on an Apple TV.
- The Siri Remote's jump of a page (an arrow in Smart Focus and with the
  pointer) did not show it in two UI tests on the old code: the browser
  animates that scroll. A thumb at the screen's edge scrolls in small steps,
  as the phone's push does, and was not tried.
- Why WebKit stops following after its own click is read in its source, not
  traced: the click puts a caret in the text, and with any selection in the
  page WebKit works the layout viewport out too early. Public API shows it on
  iOS too. A [draft report](../research/2027-01-01-fixed-elements-webkit-report/report.md)
  is written and not sent.
- For the 0.4 s after a scroll the page's own scripts still read the old
  places.
- [The failure of 2026-11-07](2026-11-07-e2e-field-prompt-typing.md), one run
  in eight, was another one: Trusted Clicks did not exist yet.
