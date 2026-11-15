# Remote input, round 2: taps everywhere, none over a film, Play/Pause twice

Three Siri Remote changes the owner asked for on 2026-11-15, done on
`feat/remote-input-round2`. The inputs are in
[`remote-controls.md`](../../remote-controls.md) (Tap to Click, Play/Pause
twice over page media), the wiring in [`engine.md`](../../engine.md) (Tap
to Click, Play/Pause twice over page media).

- **No tap clicks a playing page video.** With Tap to Click on, while the
  page's own video or audio plays (its media reports), a tap on the
  clickpad does nothing, in Pointer mode and in smart focus, so a resting
  thumb cannot pause the film. A press still clicks. Paused media takes
  taps again at once.
- **Tap to Click beyond the page.** Under the same setting a tap activates
  the focused control on every focus-engine screen: the toolbar, the
  sidebar, the page menu, Share, a held Select's menu and other alerts,
  Settings, the other panels, All Tabs, the start page, the error screen,
  the profile picker and the PIN pad's keys. The pattern pad takes no tap
  (a step is a direction, and a tap has none), nor do AVKit's player and
  the keyboard. Two recognizers on the window feed one `TapToClick`, so
  the timing rule is the same everywhere; the focused control is activated
  as the phone remote's Select activates it (`accessibilityActivate`, a
  `UIControl`'s primary action, an alert's action). Owner's decision on
  the pads (2026-11-15): the PIN pad takes taps like every other screen.
- **Play/Pause twice over page media.** Design C of
  [the held Play/Pause bug](../../bugs/2026-11-08-held-play-pause-missed.md).
  The browser sets the page's `navigator.mediaSession` play and pause
  handlers in its client world and wraps any the page sets in the page's
  world, so tvOS's command for each press reaches the app after it has
  played or paused the media as before. Two within 0.5 s raise the
  toolbar, the media as it was. A second press that reaches the app as a
  press does the same. Pages that set their own handlers broke this until
  the wrap: theirs replaced the browser's. Not with Hide What's Playing,
  which turns the Media Session API off.
- **A test path for taps.** Agent access's `key tap` runs one tap through
  the same rule and dispatch (`mise run wb -- key tap`), since the
  simulator sends no clickpad touches.

Tests:

- BrowserCore: `TapToClickTests` (18; the page over playing and paused
  media, every screen kind), `MediaDoublePressTests` (7: one press, two
  within and past 0.5 s, a third press, a press that reaches the app
  after a command), `AgentSnapshotTests.buttonInsideCell` and the `key
  tap` request in `AgentRequestTests`.
- UI, all through agent access's `key tap`: `TapToClickUITests` (6: the
  toolbar's address, the sidebar's Settings row, a Settings page row and
  a switch, the page menu and Find on Page, a page over playing then
  paused audio, the setting off, a tap right after a press),
  `ProfileTests.testTapTypesAPINDigitOnlyWithTapToClickOn` and
  `testTapEntersNoPatternStep`, and
  `FocusTransitions.testDoublePlayPauseRaisesTheToolbarWhileMediaPlays`
  and `testDoublePlayPauseKeepsThePagesOwnMediaHandlers`. In the
  simulator the double press tests passed through the mixed path (the
  first press to the page's media session, the second to the app); two
  commands in a row were not seen there.
- Found on the way: under XCUITest a focused sidebar cell is far larger
  than the button inside it, so the screen capture matched no element and
  a tap there, like the phone's Select, did nothing. The capture now takes
  the one button wholly inside the focused cell
  ([bug](../../bugs/2026-11-15-focused-cell-matched-no-element.md)).

What only the TV can tell: [`device-checklist.md`](../../device-checklist.md)
items 22c (whether the clickpad's touches reach the window's recognizer on
each screen, and whether a screen made before the setting was turned on
takes taps), 22d (no tap pauses a playing film) and 22e (the double press
on a real video site, and the gap a person's double press needs).

Commits: `1aa4a3a4` (no tap over playing media), `efa3cce0` and
`db7d6fb1` (the double press rule, then the page scripts and wiring),
`abbe7589` (the focused cell), `51a4800f` (taps on every screen),
`d65997bb` (`key tap`), `33cec502` (the test page's options), `3f33f345`
and `03d01427` (UI tests), and the docs commit after them.
