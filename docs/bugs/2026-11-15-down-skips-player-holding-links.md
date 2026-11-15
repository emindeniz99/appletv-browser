# Down skips a player whose box holds the links above its picture

Status: open

Found in the second round of the owner's site trial (2026-11-15, tvOS 27.2
simulator, main `0187620`). On a video page, small links sit at the top
left inside the player's box (about 1351 × 915 points). Down from those
links goes straight to the player's progress bar under the picture: the
player is never "below" them, because its box starts above them. Up from
the control row does reach the player, so it is a target.

Next: when the ring's element lies inside a larger target, Down (and the
other arrows) should consider that target before what lies past it, at
least when nothing else lies between. A fixture with links inside the top
of a player and a test that Down from them reaches the player.
