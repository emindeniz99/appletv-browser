# The ring on a player has no name, and is lost when the player loads

Status: fixed (cc3e48b)

Found in the second round of the owner's site trial (2026-11-15, tvOS 27.2
simulator, main `0187620`), on three video pages:

- The ring round a player (a poster overlay or a player frame from another
  origin) carries no name, so VoiceOver and the phone's screen list say
  nothing for it. It should read as the player: the frame's title, else
  the video's, else "Video".
- When Select replaces a poster with the player frame, the ring's element
  goes away and the ring hides. The next Select only shows the ring again
  (the rule of `docs/bugs/2026-11-14-select-clicks-hidden-ring.md`), so a
  film takes three Selects to start instead of two. The ring should move to
  what replaced its element when that takes the same place.

Next: tests for both with the `/links?kind=player` fixtures.

## Fix

- **Name.** A player with no name of its own (`PageFunctions.linkName`)
  gets its frame's title, else its video's `aria-label` or `title`
  (`PageFunctions.playerName`), else "Video" (localized, in `BrowserTab`).
  The page keeps each target's kind, so the reveal knows the ring is on a
  player (`m` in `LinkReveal`).
- **Replaced.** After Select the browser looks again for about two seconds
  (`followSelect`): when the ring's element went away and a target shares
  at least half of their joint area with where it was
  (`LinkNavigation.replacement`), the ring moves onto it. A link that
  happens to lie where the poster was does not count.

Tests: `LinkModeTests.testPosterReplacedByItsPlayerKeepsTheRing` on
`/links?kind=player-swap` (an unnamed poster reads "Video"; Select puts
the ring on the player frame, which reads "Film frame", its title; the
second Select starts it), failed before (the ring on the poster had no name).
`LinkTargetsSecondTrialTests.playerNames`, `LinkNavigationTests.replacement`.
Not checked on the trial's three sites.
