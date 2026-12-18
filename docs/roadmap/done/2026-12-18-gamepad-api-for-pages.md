# Page games get the controller (C46)

WebKit on tvOS has the Gamepad API built and on, but passes a controller
only to a web view whose content view is first responder, which this
app's never is: pages saw an empty `getGamepads()`. The finding, with
WebKit's source, is in
[`c46-gamepad-api-pages.md`](../candidates/c46-gamepad-api-pages.md) and
[`engine.md`](../../engine.md#gamepad-api).

- Once a controller has been used (a button down or a stick pushed),
  `navigator.getGamepads()` lists it in the W3C standard mapping, named
  `<vendor> Extended Gamepad` as WebKit names one, after its first button
  press, with `gamepadconnected` and `gamepaddisconnected`
  (`PageFunctions.gamepadBridge`). Before that, and on every page while no
  one holds a pad, `getGamepads` is WebKit's own. A page that started
  earlier gets the bridge in its main frame when it is on screen, its
  other frames at their next load.
- A page that polls the pad owns it: the browser sends the state only
  then, to the frames that read, and leaves the pointer and its buttons
  alone (C2).
- The log says on each connection whether WebKit's own path is open.

## Checked

- `PageWorldScriptsTests` in BrowserCore: with a controller the shim
  replaces exactly `getGamepads` beyond the usual built-ins, and only
  after the hook without one; no source shows. The bridge's pad: hidden
  until a press, then standard mapping, flipped y axes, real `Gamepad`
  and `GamepadButton` objects, the connected event; a quick tap latched
  for one read; reads told at most every 0.2 s; WebKit's own standard pad
  winning; disconnection; a wrong receiver throwing a `TypeError`.
- `GameControllerTests` in the tvOS 27.2 simulator: on `/gamepad?poll=1`
  the page lists one standard pad named `Test Extended Gamepad` whose axes
  follow the stick, after one `gamepadconnected`.
- `PageIsolationTests` in the same simulator, all 25: with no controller
  in use every page finds `getGamepads` WebKit's own, and with the
  made-up one (`testAControllerInUseAddsOnlyTheGamepadBridge`) the page
  finds exactly the shim's functions and `getGamepads`. The first version
  tied the bridge to the connection; the tvOS simulator reports an MFi
  controller with none attached, so every page there found `getGamepads`
  replaced, and the merge gate's run of this class failed.
- `mise run test`, `mise run lint`, a Debug `build:sim`.

Not checked: a real controller and a real browser game on the TV (device
checklist 116), and whether WebKit's own path is ever open there.

Commits:

- `2317fa82` feat(input): drive pages with a game controller, and give its games one
- `74eaa2df` fix(input): ready the gamepad bridge only once a controller is used
