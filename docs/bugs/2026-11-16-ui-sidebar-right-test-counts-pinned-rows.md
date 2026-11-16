# The sidebar's Right test counts the pinned rows

Status: fixed (178c9bcc)

`SidebarTests.testRightFromALowerRowClosesIt` failed in the milestone check
on main `d7da213f` (Release, tvOS 27.2 simulator) with "Focus is wrong on
the tab row again: sidebar.bookmarks|Bookmarks holds it".

The cause is in the test. To check that arrows pressed in the sidebar leave
the page's highlight alone, it pressed Down four times from the tab row and
Up three times, and expected the tab row again. It was written on
2026-11-15 (`ddd8f782`), when three rows were pinned at the bottom:
Bookmarks, History and Settings. The fourth Down then pressed past the last
row and moved nothing, and three Ups came back to the tab row. Save for
Later joined the pinned rows the next day (`2779ba6b`). Four Downs now end
on Settings exactly, and three Ups end on Bookmarks. That is the failing
run's focus. The old test failed the same way in Debug on the same day:
it failed on every run, not now and then.

The app does what DESIGN.md says. The fix is in the test: it presses Down
until Settings has focus, once more past it, checks that focus stayed on
Settings, and presses Up until the tab row has focus. It no longer counts
rows, so another pinned row cannot break it again.

Checked on 2026-11-16: three Release runs of the test alone passed, and
the whole class in Debug on this branch.
