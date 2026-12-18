# The idle pointer fades (C3)

A still pointer sat over an in-page video or the text being read. TV Bro
and tvOSofaBrowse hide it after 5 s and take the next press to show it
again. The options are in
[`c03-pointer-auto-hide.md`](../candidates/c03-pointer-auto-hide.md).

- Settings > Siri Remote > Hide Pointer When Idle, on by default and on
  the phone's settings page. With the pointer (Pointer or Click Only),
  5 s without a move fades it out over 0.6 s (`PointerIdle`,
  `CursorView.isResting`).
- The first Select after the fade, a tap or a hold, only brings the
  pointer back and clicks nothing. The log says `Select brought the faded
  pointer back, no click`. A move, a click or edge scrolling also shows it.
- It never fades in smart focus, Keyboard, Drag mode, while Select or an
  arrow is held, with the toolbar raised over the page, or under a panel
  or menu; closing one starts the 5 s again.
- Test launches turn it off (`TestLaunch.arguments`, `testLaunchArgs`),
  so a test that waits and then presses Select keeps its click.

## Checked

- `PointerIdleTests` (5) in BrowserCore, with the times fed in: the fade
  after the wait and not before, a move restarting it, the first Select
  only revealing, no fade where the pointer must stay, the test's wait.
- `PointerFadeTests` in the tvOS 27.2 simulator on test page 52 (`/keys`),
  with a 3 s wait (`-WBPointerIdleSeconds`): after the fade the first
  Select leaves the button's count at 0 and the second makes it 1; with
  the setting off the first Select clicks.
- `SettingsCatalog` tests, `mise run lint`, a Debug `build:sim`.

Not checked: the TV itself (device checklist 103): how the fade looks and
whether 5 s is long enough while reading.

Commits:

- `63359df5` feat(input): fade the idle pointer; the next Select only shows it
