# Text in Pictures: Vision for smart focus

Item 3 of the tvOS API research
([`2026-11-14-tvos-26-27-apis.md`](../../research/2026-11-14-tvos-26-27-apis.md))
and DESIGN.md's research item "Vision fallback", on
`feat/vision-smart-focus`. Measured first, then built behind a switch. The
numbers and the decision are in
[`2026-11-16-vision-smart-focus.md`](../../research/2026-11-16-vision-smart-focus.md);
the rules in [`engine.md`](../../engine.md#smart-focus) and DESIGN.md
(Smart focus and the pointer).

- **The measurement.** Agent access has a `vision` request
  (`mise run wb -- vision [--fast] [--width N]`): it reads the page's text
  off a `WKWebView.takeSnapshot` image with `RecognizeTextRequest` and
  answers the time, the footprint and each line with its box. It refuses a
  private tab. Test page 13i (`/vision`) has a canvas game menu, buttons
  that are pictures of text, a WebGL player's control bar and a small
  canvas menu, none of which smart focus could reach. In the simulator,
  accurate recognition found every label and its boxes clicked true; it
  took 0.7 to 1.2 s (1.2 to 1.7 s the first time) and 65 to 130 MB while it
  ran. Fast recognition missed most small labels.
- **Settings > Siri Remote > Text in Pictures**, off by default, in English
  and Turkish; the phone's Settings shows it and a profile backup carries
  it. With it on, smart focus reads the drawn text when nothing it lists
  lies that way, or a drawn surface comes first, and a surface of the
  page's own lies that way; the labels become stops among the links, and
  Select clicks their middle. One reading per screen, in memory only.
- **Drawn surfaces** (`pics`) are now part of `PageFunctions.linkTargets`'
  answer, from the main frame and the frames that answer for themselves.

Code: `VisionText` (BrowserCore: box mapping, which lines become targets,
when a reading is worth it, the reading's lifetime, the agent report),
`PageTextRecognizer` (app), `BrowserViewController`'s Text in Pictures
section, `AgentRequest.vision`.

Tests: `VisionTextTests` (6), a new case in `LinkTargetsScriptTests` and
in `LinkTargetsTests` for the drawn surfaces, and `AgentRequestTests` for
the `vision` request. Seen in the simulator: the canvas, image and WebGL
pages walked and clicked with the switch on, unchanged with it off, and a
page of plain text still scrolling at once with it on.

Commits: `f8481075` (the test pages), `49c9c896` (the measurement and the
feature), and the docs commit after them.

Not done: the TV's numbers (device checklist item 72); real sites with
drawn controls.
