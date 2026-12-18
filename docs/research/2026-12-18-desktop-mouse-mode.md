# Desktop mouse mode in the phone panel (C39)

The phone panel also opens on a computer: the TV's address in a desktop
browser, or the Home Screen copy on a Mac. Its trackpad was built for a
finger. With a mouse, a drag moved the TV's pointer and a hover did
nothing, so moving the pointer took a press, a drag and a release each
time, and the wheel did nothing. Row C39 of the comparison asks for what
Nebula Remote and Tanghulu Remote offer: hover moves the pointer, the
wheel scrolls, and "Capture mouse" takes the mouse with Pointer Lock.

## What decides "a computer"

`matchMedia('(hover: hover) and (pointer: fine)')`: the page's main
pointer hovers and is precise. A phone answers no; a Mac's browser yes.
An iPad with a trackpad answers for its main pointer, the finger, so it
keeps the finger's pad. The query is watched, so a change (a mouse
plugged into a tablet that reports one) switches the pad without a
reload. The WKWebView the e2e harness drives on the Mac answers yes, so
the harness sees the computer's pad.

## Approaches compared

| | A: hover with mouse events, Pointer Lock on request | B: Pointer Lock only | C: Pointer Events for both finger and mouse |
| --- | --- | --- | --- |
| Hover moves the pointer | yes, from `clientX`/`clientY` deltas over the pad | only after a capture | yes |
| The mouse can leave the pad | yes: moves past the pad's edge stop | no, until Esc | yes |
| Moves past the window's edge | stop at the edge; Capture Mouse lifts that | none: `movementX`/`movementY` have no edge | stop at the edge |
| Needs a press first | no | yes: the browser grants a lock only after a user gesture | no |
| Change to the finger's pad | none: touch events stay as they were | none | the pad's finger counting moves from `targetTouches` to pointer ids |
| Browsers | every desktop browser | where Pointer Lock exists; refused elsewhere, with a toast | every desktop browser |

Chosen: **A**. Hover works at once and the mouse stays free to reach the
Back, Menu, Home and Select keys under the pad; Capture Mouse is there
for long moves and games, where a free pointer would hit the window's
edge. C would merge two input paths that work today, and its only gain,
one handler, is not worth touching the finger's tested gestures. When a
browser refuses the lock, the panel says "This browser can't capture the
mouse" and the pad keeps hovering.

Inside A:

- A press clicks however long it is held, since a mouse press is a
  click; a finger's press must be under 200 ms to be a tap, as before.
- The wheel scrolls in points. A wheel that counts lines (Firefox's
  `deltaMode` 1) counts 16 points a line, and one that counts pages
  counts the pad's height, so each moves the page as far.
- Hover over the scroll strip and over Capture Mouse moves nothing, as a
  drag that starts there moves nothing.
- While captured, the hint says the mouse moves only the TV's pointer
  and how to let go (Esc, which the browser itself keeps), and Capture
  Mouse hides.

## Rate limiting

The TV takes 240 messages from a phone at once and 120 a second after
that, and drops the rest (`RemoteServer`, "message rate"). The panel
sent at most one move and one scroll per animation frame. A phone draws
60 frames a second, under the limit; a computer with a 120 Hz display,
moving the mouse and turning the wheel together, sends up to 240.

| | A: a budget in the panel | B: raise the TV's limit | C: throttle hover to a fixed interval |
| --- | --- | --- | --- |
| Moves lost | none: they add up and go in a later frame | none until the new limit | none, but every move waits for the next tick |
| A phone at 60 Hz | unchanged | unchanged | slower than its frames |
| The TV's flood guard | unchanged | weaker for every phone | unchanged |

Chosen: **A**. Moves and scrolls share a budget of 100 a second
(`RATE` in `motion.ts`), refilled continuously; a frame that finds it
spent keeps adding up and tries again on the next frame. The 20 left of
the TV's 120 are for clicks, buttons and the keepalive. A click or a
button sends what waits first, whatever the budget, so it lands where
the pointer is. `scripts/remote/motion.test.mts` drives the queue with a
stepped clock and frames and replays what it sends against the TV's
limit: a 120 Hz mouse for ten seconds, and a mouse and wheel together,
lose nothing and get nothing dropped; the same messages without the
budget would.

## What the tests can and cannot see

`e2e-mouse.mts`, in the quick tier of `e2e-secure.mts`, checks on the
Mac's WKWebView: Capture Mouse is offered; a hover moves the TV's pointer
by the mouse's travel times the pointer speed, before the click that
follows; a press held 400 ms clicks once; hover over the strip moves
nothing; the wheel scrolls in points and in lines; and the captured
state. The checks do not depend on animation frames, which a hidden
window may not run: a click sends what waits first.
Pointer Lock needs a person's press, so the captured state is played by
answering `document.pointerLockElement` with the pad and firing
`pointerlockchange`, all the panel reads. A real capture in Safari,
Chrome and Firefox is a device check.
