# Five focus UI tests fail on main

Status: fixed (0eec3b0)

`BrowserUITests/FocusTransitions` failed 5 of 21 on unmodified main
(`332fe39`, simulator, agent V): `testNativePlayer` ("Focus is wrong on the
native player: browser.surface … holds it"), `testContextSlotPlaysVideo`,
`testContextSlotSendsEnter`, `testFitToWidthInThisSite` and
`testPageDialog`. They passed when they were written.

Neither the app nor the tests had regressed. No test server answered on
`127.0.0.1:8200` during that run, so every page loaded empty (the tree
dump shows a blank document). These five are the only tests that need a
page's content; the other sixteen need only a page to exist, so they passed
and hid the cause. Per test:

- `testNativePlayer`: no video, so a held Play/Pause found nothing to play
  (the code's "No video on this page" path) and focus stayed on the
  surface.
- `testContextSlotPlaysVideo` and `testContextSlotSendsEnter`: no video
  and no active field, so the menu's context slot stayed empty.
- `testFitToWidthInThisSite`: no 1000-pixel column, so the zoom stayed at
  100%.
- `testPageDialog`: no script, so no alert.

Checked in the simulator (agent W, `WebBrowser-Testbed-W`): with the server
up, all 21 pass on main `2eda268` and the five pass on `332fe39`. With
`TEST_RUNNER_WB_SERVER` pointed at a closed port, the same five fail with
V's five messages, word for word. No bisect was needed: no commit broke
them.

Fixed in the test (`0eec3b0`): a test that opens a page first asks the
server for `/` and stops with "No test server answers at …"
([`testing.md`](../testing.md#focus-tests-in-the-simulator)). With it, on
`fix/focus-tests` merged with main `b4f43a1`: the class passed 21 of 21
twice in a row, and against a closed port two tests stopped after 5 s with
that message.
