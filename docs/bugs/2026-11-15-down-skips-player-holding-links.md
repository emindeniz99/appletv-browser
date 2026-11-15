# Down skips a player whose box holds the links above its picture

Status: fixed (cc3e48b)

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

## Fix

The scanner marks players (kind `m`: a `<video>`, a box that clicks and
holds a `<video>`, a play surface), and `LinkNavigation.step` takes them
(`players`). Up or Down from an element inside a player's box goes to the
player before anything that begins past the player's middle
(`playerStep`). Only Up and Down: Right along links over a picture still
goes to the next link. Cards are not players, so Down from a link in a
card still goes to the card's next link or the next card; from a player
inside a player (a video in its box) the arrows go on, not out to the box.

Tests: `LinkNavigationTests` `playerHoldingLinks` and `cardIsNoPlayer`;
`LinkModeTests.testDownFromLinksOverAPlayerReachesIt` on
`/links?kind=player-links` (Down from Channel reaches the video, then the
progress bar), failed before (Down went to Progress on 2cb3785). Not checked on the
trial's site.
