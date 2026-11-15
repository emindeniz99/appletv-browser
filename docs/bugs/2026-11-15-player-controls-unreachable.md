# Select on a player only shows its controls, which the ring cannot reach

Status: open

Found in the second round of the owner's site trial (2026-11-15, tvOS 27.2
simulator, main `0187620`). An episode page has a portrait video player of
about 1155 × 655 points with its own play button in the middle. Smart focus
puts the ring round the whole player. Select there shows the player's own
control bar (episode list, next episode, autoplay, skip intro, subtitles)
but the video does not start, and a second Select does the same. The ring
stays on the whole player, so its controls, the play button among them,
are never targets.

What we know: the click lands on the play button (the player's middle). The
controls appear after the click, so the player then holds targets and by
the scanner's rule should become a wrapper, not a target. Whether the
player refuses the click because it is synthetic (`isTrusted` false,
Known limits) is not known.

Next: check whether the pointer's click starts it; if it does, the ring
should move into the controls once they appear; if it does not, record the
site's player as needing a trusted click.
