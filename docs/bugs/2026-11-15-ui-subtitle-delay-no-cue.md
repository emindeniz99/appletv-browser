# The subtitle delay UI test finds no subtitle line

Status: open

`PlaybackHardening.testSubtitleDelayMovesTheShownCue` fails with "no
subtitle line in the native player". The seeking branch's agent saw it on
2026-11-15 in the tvOS 27.2 simulator, and it failed the same way on
unchanged main `5f684c17` (the agent's work stashed), so it was broken
before that branch. The test came with the subtitle delay in `45c3a73`
(2026-11-10). The milestone check of 2026-11-15 runs it with every other
`PlaybackHardening` test.

Not known yet: when it started failing, and whether the player shows no
cue or the test reads the screen in the wrong place. Next: run the test
alone at a quiet moment and save its screenshot at the failing check,
then bisect from `45c3a73` if the cue is really missing.
