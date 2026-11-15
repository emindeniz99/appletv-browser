# Select on a player only shows its controls, which the ring cannot reach

Status: fixed (cc3e48b)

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

## What the fixture shows, and the fix

`/links?kind=player-controls` has that shape: a player box (pointer
cursor, a `<video>` inside) whose click shows its controls, Play in the
middle and a row of Episodes, Next episode and Subtitles. Before the fix,
Select there showed the controls and the ring stayed on the whole player,
so the second Select clicked its middle again.

The controls are targets once shown. So after Select the browser looks
again for about two seconds (`followSelect`): when the ring's element now
holds targets it did not when the ring came onto it
(`LinkNavigation.added`; the player's own `<video>` was there before and
does not count), the ring moves onto the new one nearest the hidden
pointer, which sat on the element's middle: Play. The next Select clicks Play, and the arrows reach the rest.

Whether the trial site's player starts on the browser's click is still
not known: the click is synthetic (`isTrusted` false) unless Settings >
Siri Remote > Trusted Clicks is on, and a player that checks it ignores
the click. The fixture's player does not check it. If the site's Play
still does nothing with the ring on it, try Trusted Clicks (WebKit's click,
for a button) before anything else.

Tests: `LinkModeTests.testPlayerControlsTakeTheRingAfterSelect`, failed
before (the ring stayed on Episode player); `LinkNavigationTests.containedAndModalStart`.
Not checked on the trial's site.
