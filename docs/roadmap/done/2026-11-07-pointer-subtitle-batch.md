# Pointer and subtitle batch

Pointer and subtitle batch (2026-11-07), after the owner found the
touch surface overshoots and that TV Bro's D-pad mouse on Android TV is
easier. Details in [`engine.md`](../../engine.md#remote-input). Checked on the
Apple TV (tvOS 27.2, 1080p output) with pyatv, screenshots and the test
server's log:
- The arrow buttons move the pointer: 18 points per tap, a glide held
  past 0.25 s, up to 1,500 points per second; Arrow Buttons > Scroll Page
  keeps the old jumps, which Scroll mode and Page Up / Page Down still do
  (`8c7b064`, `42bb24d`). TV: 5 taps moved 90 points, 10 taps 180; a
  1 s hold moved 640 to 780 points (the curve gives 680), so a 1920-point
  screen takes about 1.9 s held, or about 107 taps. A held arrow at the
  bottom edge scrolled the page.
- The touch surface has a precision zone, a softer boost and a dead zone
  at touch-down (`bbf0543`). TV: a pyatv swipe of 100 units in 1 s moved
  118 points (the old curve gives about 360); 250 units in 0.3 s about
  1,000.
- Hover, clicks, Snap to Links and drags reach open shadow roots and
  same-origin frames, through the page zoom (`f9c58ac`, `051160f`). TV:
  `/frames` at the owner's 200% zoom logged `frame=click`,
  `shadow=click` and `frame=input&v=framed` from the browser's prompt.
- Snap to Links (`c689e6f`, `b2d7251`). TV: a pointer resting 20 points
  from a link or the frame's button eased onto it and showed the hover
  ring; a row of taps is no longer pulled back onto the field it leaves.
- Hover refresh (`e249ba4`). TV: on `/late-button` the resting pointer
  showed the hover ring once the button appeared under it.
- The full mouse click sequence and double clicks (`96b7ccd`). TV:
  `/dblclick` logged `click=1`, then for two pyatv clicks `click=1`,
  `click=2`, `dblclick=2`; two Selects 0.6 s apart logged two single
  clicks; the link set on mousemove logged `href=set-on-mousemove`.
  `/forms` A filled through the prompt submitted `form=A&q=abc`;
  `/popups` opened one tab for a click on the 40-window button; the
  `/dialogs?kind=confirm` alert came up and returned `true`.
- The pointer holds still from Select's press until the click is sent
  (`5a5ae61`). Not checked on the TV: pyatv cannot slide a thumb while it
  presses. Clicks after it still landed and the pointer moved freely.
- Drag mode (`6d455c2`, `2b3b4d8`). TV: `/drag` logged `box-down`, 22
  moves and `box-up&dx=180&dy=90` for 10 right and 5 down taps; the
  slider went 0 to 17 in `range-input` steps with `range-change` on the
  drop; the canvas drew a red stroke (`canvas&points=14`). With Switch
  Modes With > Double Click, two quick clicks went to Scroll, two more
  to Drag with the toast, one click back to Cursor, and the page logged
  no click or dblclick for them; the setting was put back to Click &
  Hold.
- Subtitles lift after a jump in time (`6201725`). TV and simulator:
  playing the finished `/video` again (Play/Pause and Select) showed the
  full transport bar, and the line was above it; the short bar seen
  earlier in the simulator did not come back, so the jump's own lift was
  not seen on screen.
- Closed Captions and SDH starts page subtitles (`8fe5e1c`). Not checked
  on the TV: the system setting was left as the owner has it. `/video`,
  whose track is `default`, still started with it on.
- The pyatv helper types into the TV's text field (`8db5e82`).
- Not found: twice early in the session the pointer travelled further
  than the taps sent (once to the top edge). A later run that logged
  every arrow press's begin and end showed normal pairs, and it did not
  happen again. The note in `6d455c2` that a held arrow's late release
  caused it was not confirmed by that log.
