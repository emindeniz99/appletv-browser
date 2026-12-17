# Profile switch: bounded waits and observers that end with their owner

The two code leftovers of
[`bugs/2026-12-01-profile-switch-old-audio.md`](../../bugs/2026-12-01-profile-switch-old-audio.md)
("What is left"). The bug stays open for the Apple TV checks
([`device-checklist.md`](../../device-checklist.md) item 80) and the
shader cache's known limit. Described in the bug file ("The leave's waits",
"The interruption observer") and in
[`design/profiles.md`](../../design/profiles.md) (Switching, step 3).

- **A switch no longer waits forever.** The leave waited with no limit for
  each screen's dismissal, each tab's session storage and WebKit's cookies
  for the Keychain copy. One that never answered held the switch:
  `ProfileSwitch.isSwitching` stayed set, so no later switch could start,
  and a deletion of the open profile went on to delete it under its own
  browser. Each wait now has a limit (2, 3 and 3 s, `ProfileLeave.Step.limit`).
  Past it the switch goes on and the log names the wait. A tab that did not
  answer keeps the session storage read before; the Keychain keeps its last
  copy, and the cookie read still waiting never writes it
  (`CookieVault.abandonBackup`). The tabs' session storage is now read all
  at once, so one stuck page costs only its own tab. Cancelling the switch
  instead was weighed and rejected (the bug file says why).
- **The old browser stops listening at the leave.** A browser that a late
  answer still holds would have saved its emptied tab list over its
  profile's when the app went to the background. Its six notification
  observers are now held (`NotificationObservation`) and dropped as its
  tabs close.
- **Observers end with their owner.** Each `PageMediaCenter` added an
  audio interruption observer it never removed, so after N switches one
  interruption wrote N log lines. It now holds a `NotificationObservation`
  (BrowserCore), which removes the observer when released.
  `mise run lint:observer-tokens` fails on any dropped observer token
  outside the ones `scripts/lint/observer-tokens.allow` lists as made once
  per launch.

Checked on 2026-12-17: `ProfileLeaveTests` (9), `NotificationObservationTests`
(2) and `DeadlineTests` (2); the observer lint's own tests; the Debug
build for the tvOS 27.2 simulator; `ProfileTests/testPickerSwitchesProfiles`
and `ClosedPagesTests` `testPickerSwitchSilencesTheOldProfile` and
`testPhoneSwitchSilencesTheOldProfile` in the simulator; `e2e:quick` 85 of
85. A leave that times out was not seen on a device or in the simulator:
only the stand-ins reach it.

Commits: `64004827` (observers), `ca60646d` (the leave's limits).
