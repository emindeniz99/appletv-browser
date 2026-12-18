# Play Video found no source on the film site's source B

Status: fixed (2b4cbfc6)

On 2026-12-17 an agent opened the film site's film page in a pool
simulator (tvOS 27.2, Debug build of `main`), chose source B, clicked the
picture over the player and pressed Play Video. The log said
`No source the player can open (empty)` and nothing opened. On the Apple
TV on 2026-12-05 the same source had opened in the native player
([`2026-12-05-film-source-stalls-after-seek.md`](2026-12-05-film-source-stalls-after-seek.md)).

## What was found (2026-12-18)

Reproduced in a pool simulator on `main` at `7701849c`, with the frame
probe (`-WBFrameProbe YES`) and Web Inspector:

1. The picture over the player is the site's own cover. A click on it
   shows the player frame, a same-origin frame running JW Player 8.41.0.
   The player sits idle with an empty `<video>`: JW gives the video its
   address only when its play button is pressed.
2. Play Video then helps the video to a source (`VideoActivation`): it
   clicks the play control nearest the video's middle. It picked JW's
   `div.jw-display-icon-container` (its class has `display-icon`, which
   `looksLikePlayControl` reads as `play-icon`). JW listens on the
   `div.jw-icon` inside it, and a click sent to the container never
   reaches a listener on an element inside it. The probe logged the
   click on the container and no media event after it, so after 1.5 s
   Play Video gave up with no source.
3. In Web Inspector, the same untrusted click events sent to the inner
   `div.jw-icon` started the player (`idle`, then `buffering`, then
   `playing`). Sent to the container, nothing happened.
4. A click with the pointer on the player started the film in the page,
   since a person's click lands on the inner icon. Play Video after that
   opened the native player, and it played: `first picture after 2856 ms,
   loaded through the browser`.

So this is our bug, and not a regression: the control-picking code has
not changed since `dc7aa22d` (2026-11-07). On the TV on 2026-12-05 the
film had most likely been started in the page first, which gives the
video its address, and then Play Video has nothing to help.

The site has changed source B since 2026-12-05, which matters for device
checklist 95. Its player frame is now at another path of the film site, and
the master playlist is a `.txt` file on one of the same numbered media
hosts as source A's, with `.jpg`-named segments spread over five hosts.
One video playlist still comes from source B's old host. Test page 1i
(`/iframe-seek`) copies the shape source B had before.

## Cause

`playControl` in the video script (`PageScripts`) kept the control
nearest the video's middle, the first one on a tie. A container and the
icon inside it share a middle, so the container won, being first in the
document.

## Fix

Of two controls one inside the other, the inner one is now picked. A
click there bubbles out to the container, so a player that listens on
the container still hears it; one that listens on the icon now does too.

Test: test page 2c gained `/lazy-video?kind=nested`, a play icon inside
an icon container where only the icon listens, and
`PlaybackHardening.testPlayVideoClicksThePlayIconInsideItsContainer`
opens the native player there. Before the fix the same page logged the
click on the container and `No source the player can open (empty)`.
With the fix, in the same simulator, Play Video right after the click on
the cover opened the native player on the film: `Clicked the video's
play control for a source`, then `first picture after 3597 ms, loaded
through the browser`.

Not checked: the film site on the TV (device checklist 97).
