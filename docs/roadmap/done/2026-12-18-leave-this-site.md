# Leave This Site in Tab History (C9)

The rest of C9: a single-page site pushes a history entry for every view,
so Back walks its views one by one before it leaves the site.

- Tab History shows Leave This Site beside its search field when leaving
  takes two Backs or more and the tab had a page before the site. It goes
  to the first page of another site up the current page's line of
  parents (`NavigationTree.siteExit`); a site is a registrable domain.
- Back is unchanged.
- A one-time hint, on the first Back in a profile with three or more
  still to go, says where the step is (`LeaveSiteHint`); not in Guest or
  a locked profile.

The approaches compared are in
[`c09-hints-remote-gestures.md`](../candidates/c09-hints-remote-gestures.md).

Checks: `NavigationTreeTests` (`siteExitSkipsPushedViews`, `noSiteExit`,
`siteExitFollowsTree`), `TeachingHintsTests.leaveSiteHint`,
`TabHistoryTests.testLeaveThisSite` (the test server's `/spa`), and
device checklist item 107.

Commits: `1d070703`, `df3aa940` (swift-format) and the UI test
`c8feafdc`.
