# The ring's name for a `<select>` reads every option

Status: fixed (7fa95f0)

Reported in the owner's site trial (2026-11-14), and confirmed in the code:
the ring's accessibility label, which VoiceOver also announces on each
move, is the element's text for a `<select>` too, and a select's text is
the text of all its options: a select of Newest, Oldest and Popular was
named "Newest Oldest Popular" (the unit test's case). `LinkModeTests` had
taken this as the expected name ("One Two") for its form page.

Cause: `PageFunctions.linkName` reads `innerText` for every element.

Fix: a `<select>` is named by its `aria-label`, else its chosen option's
text. Test: `LinkRevealScriptTests.names` (failed before), and
`LinkModeTests.testFieldOpensThePromptAndCoveredLinkIsSkipped` now
expects "One".
