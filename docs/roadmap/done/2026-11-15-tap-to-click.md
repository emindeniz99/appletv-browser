# Tap to Click

The owner asked on 2026-11-15 for a light tap on the Siri Remote's clickpad
to click, as the phone remote's touchpad already does. Apple's guidelines
keep the press for Select, because a thumb resting on the remote taps by
accident, so it is a setting and off by default
([research](../../research/2026-11-15-pin-entry-and-clickpad-touch.md),
part B). The owner first asked for it with the pointer only, then for smart
focus too, under the same setting. Done on `feat/tap-to-click`. The inputs
are in [`remote-controls.md`](../../remote-controls.md#tap-to-click).

- **Settings > Siri Remote > Tap to Click**, off by default, in English and
  Turkish. The phone's Settings shows it too, and a profile backup carries
  it.
- **What a tap does:** what Select does on a page. With the pointer it
  clicks at the pointer. In smart focus it clicks the highlighted element,
  or shows the highlight when none is on screen. Held Select stays a press.
  Click Only and Drag mode ignore taps. The toolbar, the sidebar, menus,
  panels, the start page and the PIN pad never get the touch, so only a
  press selects there.
- **The rule** (`TapToClick` in BrowserCore): a touch is a tap when it lifts
  within 0.18 s, travels at most 8 touch points, sees no press, and lands
  0.3 s after the last touch and 0.5 s after the last press. 0.18 s is
  libinput's tap timeout (libinput 1.31, `evdev-mt-touchpad-tap.c`), whose
  measurement of 6,800 taps put 95% under 0.12 s. 8 points is the pointer's
  dead zone, so a touch that moved the pointer never clicks. 0.3 s matches
  libinput ignoring the touchpad for 300 ms after the TrackPoint; 0.5 s is
  the settling time `ArrowTouchGuard` already uses for a thumb after an
  arrow, and libinput's quiet time after typing. A press that sends
  nothing for 2 s counts as released, so a lost release cannot end taps.
- **A quick double tap clicks once.** The second tap lands inside the
  0.3 s after the first. A double click still takes two presses.
- **`atv.py` has a `tap` step** that touches the TV's surface without a
  click ([`testing.md`](../../testing.md#touch-surface-swipes-and-clicks-pyatv)),
  and the TV check is item 22b of
  [`device-checklist.md`](../../device-checklist.md).

Tests: `TapToClickTests`, 15 cases, each for one way a touch can look like
a tap without being one, and two that hold the rule to the pointer's dead
zone and to smart focus's swipe step (`TouchPointer`, `LinkSwipe`); UI test
`FocusTransitions.testTapToClickIsOffByDefault` for the row. Not checked:
any tap itself. The simulator sends no clickpad touches (XCUIRemote and axe
cannot), so the wiring in `BrowserViewController` has only been built, and
whether a resting thumb or a handed-over remote passes the rule needs the
TV and a person.

Open for the owner: Apple's guidelines also say to avoid taps during live
video. A tap on a playing page video clicks it like a press (often a
pause); nothing holds taps back while media plays. Answered the same
day: taps leave playing page media alone, and reach the other screens too
([round 2](2026-11-15-remote-input-round-2.md)).

Commits: `99fed7c` (the rule and its tests), `a89bde9` (the setting and
the wiring), `e1ad6de` (`atv.py`'s `tap` step), and the docs commit after
them.
