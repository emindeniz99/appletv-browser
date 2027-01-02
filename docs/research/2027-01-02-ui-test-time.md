# Where the UI tests' time goes

2027-01-02. `mise run full-check` took about 2 h 20 min, 2 h 6 min of it the
527 UI tests in two simulators. What are they waiting for, and what can go
without checking less?

[`measure.py`](2027-01-02-ui-test-time/measure.py) reads it from the log of a
run, where XCTest prints a line with its time for each thing it does.

## Before

The full check of 2027-01-02, two simulators, nothing else running on the Mac.
Minutes of test time:

| | Tests | Total | Launch | To the first look | XCTest's waits | Presses | Looks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| All | 527 | 233.8 | 25.8 | 36.4 | 24.6 | 58.4 | 82.1 |
| `PlaybackHardening` | 132 | 62.1 | 6.0 | 5.4 | 4.1 | 6.6 | 38.1 |
| `FocusTransitions` | 74 | 38.9 | 3.0 | 3.0 | 5.3 | 14.8 | 11.9 |
| `ProfileTests` | 23 | 19.3 | 2.4 | 2.4 | 2.4 | 7.5 | 4.3 |
| `SmartFocusTests` | 25 | 9.1 | 1.0 | 0.9 | 1.0 | 3.7 | 2.5 |
| `ReaderTests` | 11 | 7.2 | 0.4 | 0.6 | 1.5 | 2.6 | 2.0 |
| `PageIsolationTests` | 25 | 7.0 | 1.1 | 4.0 | 0.3 | 0.5 | 0.9 |
| `SidebarTests` | 24 | 6.3 | 0.9 | 0.8 | 0.6 | 1.2 | 2.5 |
| `SwitchCommandTests` | 9 | 5.5 | 0.8 | 2.7 | 0.1 | 0.9 | 0.9 |
| `FocusAuditTests` | 12 | 5.1 | 0.6 | 0.5 | 0.6 | 1.8 | 1.4 |

A press or a look counts with the pause after it, so 38 minutes of looks in
`PlaybackHardening` are films that play on while the test waits.

- **Launches: about 50 minutes.** 724 of them, 4 to 5 s each: 0.9 s to end the
  app before, 0.8 s for XCTest's session, about 1.9 s until the app is idle.
- **A second too late: 19 minutes.** `waitForExistence`,
  `waitForNonExistence` and `XCTNSPredicateExpectation` look for the first
  time after a second, also when the answer is there. Counted from the log:
  how much sooner each could have ended, and still a second after the last
  press.
- **Menu over the native player: 5 minutes.** It takes three presses: the first
  hides the controls, the second closes the player onto the toolbar, the third
  leaves the toolbar. The helper knew only the page's own focus and waited 3 s
  after each.
- **Up against the top of a list: at most 7 minutes.** To find a row, the tests
  press Up 12 times and then Down. `testSettingsBackGoesBackOnePage` does that
  for 19 rows, and that was most of its 301 s.
- **The two halves:** 125 and 116 minutes, because they had as many tests each
  and not as many minutes.

## What changed

- `Waits.swift` looks at once and then every 0.1 s, but never sooner than a
  second after a press. The first version had no such limit, and
  `testControlsGuideBackReturnsToSiriRemote` failed: the guide was there for
  XCUITest 0.2 s after Select, and the Menu pressed then was lost.
- `FocusLook.pressMenu` presses again after 3 s as before, or once one of the
  browser's own buttons has had focus for a second. The first version went by
  any change of focus. Its extra presses reached the page as Back
  (`testStartedVideoOpensTheNativePlayerOnItsSite` failed), most likely as the
  controls also hide by themselves: a press then closes the player, and the
  helper took it for the one that hides them.
- `FocusLook.walk` ends at the list's end, and `FocusLook.find` goes Down
  before Up: Settings opens on its first row.
- The classes are jobs that the simulators take one after another, long
  classes in several, and `e2e` and `e2e-secure` are one more job.

From the log, the first three would bring 234 minutes to about 203.

## What stays

- **The long pauses.** Nearly all of them are for what must not happen (no
  request, no second tab, no reload) or for a film that must play past a
  point. Shorter ones would check less.
- **The cases about the loader's answers** (`testOneHostThatSaysLater…`,
  `testLengthAndRanges…`, `testRangeAnsweredShort…`). A package test cannot
  take their place today: `PlaybackLoader` is in the app's target, and what
  they ask is whether AVFoundation plays on with what it answered.
- **A launch for each test.** A test that went on in the app of the one before
  would also fail with it.
- **XCTest's wait for an idle app after a launch.** Only private API skips it.

## Do they still fail?

Five tests ran on an app broken on purpose
([`broken.diff`](2027-01-02-ui-test-time/broken.diff)), one for each thing that
changed, and all five failed with their own message:

| Broken | Changed | Test that failed |
| --- | --- | --- |
| The toolbar offers no Send Enter | `waitForExistence` | `testPageOfferSendsEnter` |
| The Remote Controls Guide never closes | `waitForNonExistence` | `testPlayPauseOnTheControlsGuideClosesIt` |
| Back leaves the sidebar open | `PredicateExpectation` | `testRightReturnsToTheTileThatOpenedTheSidebar` |
| Settings has no Tap to Click | `walk`, `find` | `testTapToClickIsOffByDefault` |
| The native player never closes | `pressMenu` | `testPlaylistNamedAsATextFilePlays` |

## After

Every class once, in one simulator, with other agents at work on the Mac (load
mostly 5 to 30), against the run of the night before, which had the Mac to
itself. Minutes of test time for the 527 tests both runs have:

| | Before | After |
| --- | ---: | ---: |
| All | 233.8 | 212.8 |
| `PlaybackHardening` | 62.1 | 57.3 |
| `FocusTransitions` | 38.9 | 31.0 |
| `ProfileTests` | 19.3 | 18.2 |
| `SmartFocusTests` | 9.1 | 7.8 |
| `ReaderTests` | 7.2 | 5.9 |
| `PageIsolationTests` | 7.0 | 7.1 |
| `SidebarTests` | 6.3 | 6.1 |
| `SwitchCommandTests` | 5.5 | 5.1 |
| `FocusAuditTests` | 5.1 | 4.1 |
| `TabHistoryTests` | 4.7 | 5.1 |

`testSettingsBackGoesBackOnePage` fell from 301 s to 91 s.

That is 9% and not the 13% the log promised. What is left is launches, films
that play on and the steps of the tests themselves, so the rest has to come
from simulators side by side. With 8 s for each job's install and start and 8
minutes for the remote's suites, the queue works out to 118 minutes in two
simulators, 79 in three and 59 in four, before the 5 minutes of lint, package
tests and builds.

## Three simulators

The full check of the same evening, on `56082499`, ran its jobs in three
simulators (slim, as the pool makes them) on the Mac with 16 GB, with the
remote's suites as one of the jobs. Load, memory and swap were read once a
minute.

| | |
| --- | --- |
| The whole check | 90 min |
| Build, UI tests and the remote's suites | 84 min |
| Free memory, lowest | 24% |
| Swap | 5.5 to 8.4 GB |
| Load over one minute | mostly 6 to 15; up to 91 in the last 5 minutes |
| UI tests | 538 passed, 1 failed |

The load rises at the end, where the jobs are classes of a few seconds and
each starts an xcodebuild and an install. Nothing failed there. The one
failure came 20 minutes in and was the test's own: it read the app's log once,
straight after a wait that used to take a second
(`testOwnTrackAfterTheFetchedFileTakesItsPlace`). So three simulators are the
default. Four are not measured.
