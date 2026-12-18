# A game controller drives the page (C2)

A paired Xbox, DualSense or MFi controller did only what tvOS makes of
it: Select, Back and arrows. The options are in
[`c02-game-controllers.md`](../candidates/c02-game-controllers.md); the
mapping is in [`remote-controls.md`](../../remote-controls.md#game-controllers).

- On a page, the left stick moves the pointer (round dead zone 0.2, then
  squared), the right stick scrolls under it, X opens a new tab, Y Tab
  History, the bumpers step through the tabs of the same side, the
  triggers zoom. A, B and the d-pad stay tvOS's Select, Back and arrows,
  so a held A opens the link menu as a held Select does.
- tvOS's arrow copies of a leaning stick, and its Play/Pause copy of X or
  Y, are dropped (`GamepadPresses`).
- Focus screens (menus, Settings, the start page, the sidebar, the raised
  toolbar) keep tvOS's own handling.
- Keyboard mode: the left stick sends arrow keys. Smart focus: the stick
  switches the page to the pointer. Hide Pointer When Idle: the left stick
  shows a faded pointer, the right stick scrolls without showing it.
- A page game polling `getGamepads()` owns the pad (`GamepadOwner`, C46):
  the pointer stays, and the pad's presses stay out of the browser.
- The browser reads the controller each frame and sets no handlers on it,
  since WebKit sets and clears its own on the same buttons.

## Checked

- `GamepadTests` (17) in BrowserCore, with made-up input: the dead zone
  and squared response, pointer and scroll speeds, Keyboard mode's steps
  and repeat, each button acting once on press, the trigger threshold, the
  drop rules, page ownership, the test script, the tab neighbours.
- `GameControllerTests` in the tvOS 27.2 simulator on test page 54
  (`/gamepad`) with a made-up controller (`-WBTestGamepad`): the stick
  moves the pointer onto a button away from the middle and Select clicks
  it; on `?poll=1` the stick leaves the pointer still.
- `mise run test`, `mise run test:scripts`, `mise run lint`, a Debug
  `build:sim`.

Not checked: the TV with a real controller (device checklist 115): how the
speeds feel, drift, whether tvOS's copies arrive as `GamepadPresses`
expects (an arrow press after the stick's state is read, a Play/Pause from
X or Y), and the presses of a DualSense. The simulator passes no
controller on, so its buttons made no remote presses there.

Commits:

- `2317fa82` feat(input): drive pages with a game controller, and give its games one
- `eaa26004` docs(testing): make the game controller page test page 54
- `74eaa2df` fix(input): ready the gamepad bridge only once a controller is used
