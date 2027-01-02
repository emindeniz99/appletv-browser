//
//  TestLaunch.swift
//  BrowserUITests
//
//  The launch arguments every UI test launch starts with: `app.launchArguments =
//  TestLaunch.arguments + …`. scripts/lint/test-launches.py fails on a launch that leaves them
//  out. The scripts' own launches (e2e, wb, the monkey, the smoke run) take the same arguments
//  from scripts/test-launch.mts.
//
//  Search suggestions are on by default since 2026-12-05, and they send what is typed to the
//  chosen engine, Google unless a test changes it. A test that types words would then depend on
//  the network and on Google's rate limits, and the app's back-off (`SuggestionThrottle`) would
//  start partway through a run. No UI test is about suggestions. One that is turns them on after
//  these arguments and says that it reaches the engine: only the built-in engines have a
//  suggestion endpoint, so there is no test-server engine to point it at.
//
//  A fresh install opens on a short guide to the remote (`FirstLaunchGuide`), which would take a
//  test's first press. `-WBTestNoRemoteGuide YES` keeps it away; the guide's own test passes `NO`
//  after these, and the last value wins.
//
//  Sync with iCloud is off for the launch: a test's settings and profiles are no one's to copy
//  (docs/bugs/2027-01-02-tv-check-syncs-its-profile.md).
//
//  Hide Pointer When Idle is on by default since 2026-12-18: the pointer fades after 5 still
//  seconds and the next Select only brings it back, so a test that waits on a loaded Mac and then
//  presses Select would lose that click. `PointerFadeTests` turns it on after these arguments.
//

nonisolated enum TestLaunch {
    static let arguments = [
        "-settings.searchSuggestions", "NO", "-WBTestNoRemoteGuide", "YES", "-settings.hideIdlePointer", "NO",
        "-icloud.sync", "NO",
    ]
}
