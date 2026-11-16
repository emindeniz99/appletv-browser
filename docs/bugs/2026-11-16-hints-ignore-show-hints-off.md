# Three one-time hints showed with the hints turned off

Status: fixed (69e12fa6)

Seen in the README screenshot runs (`mise run screenshots`, tvOS 27.2
simulator), which launch with `-settings.showHints NO`: the sidebar's first
opening showed "Hold Select to close a tab" anyway, and `ReadmeScreenshots`
waited 6 s for it to fade before the shot.

**Cause.** `settings.showHints` was read only by `FirstPageHint.mayShow`,
the first page's "Press Play/Pause for the toolbar". The other three hints
(`TeachingHint.holdToCloseInAllTabs`, `.holdToCloseInSidebar`,
`.holdForBookmarkOptions`) asked `SeenHints.takeFirstTime` directly through
`TeachingHintStore`, which never looked at the setting. Two UI tests of
those hints, `SidebarTests.testTeachesTheHold` and
`FocusTransitions.testAllTabsTeachesTheHold`, launched with the hints off
and passed only because of the bug.

**Fix.** `SeenHints.takeFirstTime(_:hintsOn:)` takes the setting, so no
hint can skip it; with it off, nothing is due and nothing is marked shown,
so turning the hints on later still teaches each one.

**Tests.** `TeachingHintsTests` checks every hint with the hints off.
`SidebarTests.testTeachesTheHoldOnlyWithHintsOn` opens the sidebar with the
hints off (no hint) and on (the hint); with the old store it failed ("the
sidebar taught the hold with the hints off"). `testAllTabsTeachesTheHold`
now turns the hints on. Both UI tests passed on the fix (Debug, tvOS 27.2
simulator).
