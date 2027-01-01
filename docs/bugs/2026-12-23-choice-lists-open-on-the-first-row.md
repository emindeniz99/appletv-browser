# A list of choices opens on its first row, not on the current choice

Status: fixed (510ff28c)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2
simulator, Debug build of main `3bf48350`. Three of three lists whose
current choice is not the first.

## What happened

- **Settings > General > Default Page Zoom:** the list opens with focus on
  25%. The current 175% is below the edge of the screen, so no check mark
  shows. To go one step from 175% to 200% you first walk down the list.
- **Answer Cookie Banners:** focus on Off, the check mark on Reject. A
  second Select there would turn the feature off (not pressed).
- **App Language**, in Turkish: focus on Automatic, the check mark on
  Türkçe.

![Default Page Zoom as it opens, in Turkish](../research/2026-12-23-walkthrough-0.9.0/zoom-list-first-row.jpg)

After a choice in App Language the focus also comes back on another row:
once on Ad Blocking at the top of General, once on Website Language, the
row above. The row "Quit Web Browser Now", which the choice adds, is the
next thing to press. Back without a choice returns to the row that opened
the list (Answer Cookie Banners, one of one).

## Cause (read in the code)

`ChoiceList` in `Browser/UI/SettingsView.swift` marks the selected row and
names no default focus, so the focus engine takes the first. The same list
serves This Site's rows; those were not opened.

**Fix.** The list scrolls to the current choice and puts the focus on it, as
DESIGN.md's table says it should. Scrolled first, since a row below the
screen's edge is not made yet and focus skips it. One view serves every list,
Website Settings' too.

`FocusTransitions/testAListOfChoicesOpensOnTheCurrentOne` opens a short list
and one whose current choice starts below the screen. Where the focus comes
back after a choice in App Language has
[its own bug](2026-12-24-focus-leaves-app-language-after-a-choice.md).
