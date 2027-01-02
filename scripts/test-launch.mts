// The launch arguments every scripted test launch of the app starts with: e2e, e2e-secure and wb
// (through scripts/sim/relaunch.mts in a simulator, and their devicectl launches on a TV), the
// monkey and the smoke run. The UI tests take the same from BrowserUITests/TestLaunch.swift, and
// scripts/lint/test-launches.py fails on a launch that leaves them out.
//
// Search suggestions are on by default since 2026-12-05 and send what is typed to the chosen
// engine, Google unless a test changes it. A run that types words would then depend on the
// network and on Google's rate limits, and the app's back-off (`SuggestionThrottle`) would start
// partway through it. A fresh install also opens on a short guide to the remote, which would take
// the run's first press: `-WBTestNoRemoteGuide YES` keeps it away. These are launch arguments: they
// hold for that launch only, and nothing is written to the profile or the device.
//
// Hide Pointer When Idle is on by default since 2026-12-18: the pointer fades after 5 still
// seconds and the next Select only brings it back. A run that waits on a loaded Mac and then
// presses Select would lose that click. The UI tests of the fade turn it on themselves.
//
// Sync with iCloud is off for the launch (`-icloud.sync NO`, which the app reads and never writes):
// what these arguments say about a profile's settings would be copied to iCloud as its own, and a test
// profile would appear on every other Apple TV and leave a deletion marker that deletes it again in the
// next run, under the test (docs/bugs/2027-01-02-tv-check-syncs-its-profile.md).
export const testLaunchArgs = [
  '-settings.searchSuggestions', 'NO', '-WBTestNoRemoteGuide', 'YES', '-settings.hideIdlePointer', 'NO',
  '-icloud.sync', 'NO',
];
