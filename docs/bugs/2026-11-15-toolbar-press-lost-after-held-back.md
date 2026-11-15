# The toolbar's Back or Forward did nothing after Tab History

Status: fixed (48903eb)

Found on 2026-11-15 by `TabHistoryTests.testBackAfterBranchGoesToTreeParent`,
once design stage 6d moved it from the old Play/Pause menu to the toolbar:
after Tab History opened from Select held on the toolbar's Back and closed,
the next press of the toolbar's Back or Forward did nothing (the tab stayed
on "Hop a"; the diagnostics log had no `Toolbar: forward`).

Cause: a held Select on Back or Forward sets `heldForHistory` in
`ToolbarView`, so the press's own end, which SwiftUI delivers as the
button's action, does not also go back. Tab History takes focus before the
press ends, so the end never reaches the button and the flag stayed set:
the next activation of Back or Forward was the one ignored. The old menu
had the same flag, but Tab History opened from it closed the menu, whose
state went with it.

Fix: the flag is cleared when focus comes back into the toolbar, which is
always after the held press has ended.
