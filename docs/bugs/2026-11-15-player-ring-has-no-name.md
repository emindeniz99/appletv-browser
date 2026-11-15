# The ring on a player has no name, and is lost when the player loads

Status: open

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
