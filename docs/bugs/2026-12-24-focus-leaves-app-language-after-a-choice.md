# A choice in App Language sends the focus to the top of General

Status: fixed (19c76b69)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), noted in
[the bug about lists of choices](2026-12-23-choice-lists-open-on-the-first-row.md).
Not an effect of `axe`: with the simulator's remote the focus was on Ad
Blocking, the first row, after two choices of three.

## Cause

The two were Deutsch, which adds Quit Now under App Language, and English,
which takes it away. Türkçe after Deutsch changes no row, and the focus came
back right. The choice changes the page's rows while the list still covers it.
tvOS gives the focus back about 20 ms after the list has gone, and the row that
had it does not get it then.

Left and Right on the row were never affected: the row has the focus then.

## Fix

The row asks for the focus as its list goes (`ChoiceRow`). Every list of
choices in Settings and Website Settings opens from this one view, so a choice
that adds a row on another page keeps its focus too.

Setting the choice only when the list had gone did not help: that is still
before the focus comes back. Setting it once the row had its focus again worked
as well, with more code, and the page would show the old value until then.

## Tests

`LanguageTests/testFocusComesBackToAppLanguageAfterAChoice`, which failed on
the old app.
