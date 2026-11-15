# The sidebar opens on its switch when the current tab is far down the list

Status: open

DESIGN.md says focus lands on the current tab's row when the sidebar opens.
With two tabs it does (tvOS 27.2 simulator, 2026-11-15, design stage 7
part B). With one or two hundred tabs, the current one the last of them,
focus lands on the "N Tabs | Private" switch instead: seen in every
screenshot run of stage 7 part B, before and after its changes, in both
appearances and at both text sizes.

What we know: the tab rows are a `List`, which builds only the rows near
the screen, and the sidebar asks for the current row with `defaultFocus`
and `focus = openingFocus` in `onAppear`. A row that is not built yet
cannot take focus, so tvOS falls back to the first focusable control, the
switch. VoiceOver's `accessibilityDefaultFocus` likely misses the same way.

Not yet done: a UI test with many tabs that expects focus on the current
row, then scrolling the list to that row (`ScrollViewReader`) before focus
is asked for.
