# A short guide to the remote on the first launch

Candidate C58
([`c58-remote-guide-on-first-launch.md`](../candidates/c58-remote-guide-on-first-launch.md)),
from finding 1 of the second new-user walkthrough
([`2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md)).
The candidate file compares five forms and says why this one won.

- **What you see.** On the install's first launch, a screen titled Siri
  Remote opens over the start page, with the remote's SF Symbol on the
  leading half, as on Settings > Siri Remote. It has four rows:
  Play/Pause, Hold Select, Hold Play/Pause and Back. A last line says the
  full guide is in Settings > Siri Remote > Remote Controls Guide. OK has
  focus, so one Select closes it. Back closes it and stays in the app.
  Play/Pause closes it and takes the cycle's next step.
- **Once per install.** The device's suite keeps `remoteGuide.shown`, set
  when the guide shows. A second profile does not show it again. A launch
  under the profile lock or a question from the TV leaves it for the next
  launch (`FirstLaunchGuide` in BrowserCore).
- **The Remote Controls Guide is the first row of Settings > Siri
  Remote**, where it was the last, below ten switches.
- **True to the code.** The rows are `ControlsGuide.Row` cases, drawn by
  the full guide's own code (`ControlsGuideView.entry`) in shorter words.
  `FirstLaunchGuideTests` holds each line to the code that handles the
  press: `ToolbarMachine`, `PlayPauseHold`, `LinkActions` and `BackPress`.
- **Out of the tests' way.** `-WBTestNoRemoteGuide YES` joins
  `TestLaunch.arguments` and `testLaunchArgs`, and the three scripts that
  spell the arguments out. `lint:test-launches` fails a launch that
  spells out the suggestions flag without it, and either list that lacks
  it. e2e-secure's opening check now looks for both guides.
- **DESIGN.md, Teaching** records the change from "no tutorial screen"
  (owner, 2026-11-14). The owner has not yet seen it.

## Checked

- `mise run test:only -- 'ControlsGuideTests|FirstLaunchGuideTests'`:
  9 tests in 2 suites.
- `mise run test:only -- SettingsCatalog`, for the moved Settings row.
- `mise run ui:only -- --sim <udid> --build FirstLaunchGuideUITests`: a
  fresh install shows it with OK focused, OK closes it onto the start
  page, the next launch does not show it, and Settings > Siri Remote opens
  on the full guide's row; Back closes it and the app stays in front;
  Play/Pause closes it and takes the cycle's next step.
- The merge gate's UI smoke cases (`scripts/gate/ui-smoke.txt`) on the
  same build, to show the test launches skip it.
- `python -I scripts/lint/test_test_launches.py` (7) and `mise run lint`.
- A Debug simulator build (`mise run build:sim`).

- Screenshots on the simulator in English, German, French, Russian and
  Turkish. Russian, the longest, first pushed OK below the screen; the
  guide now drops a Form's top inset and narrows its symbol column, and
  Russian ends about 80 pt above the bottom edge.

Not checked: the Apple TV (device checklist row 65), and the other six
languages on screen.

Commits: 15ab3bf0 and the commit that records it.
