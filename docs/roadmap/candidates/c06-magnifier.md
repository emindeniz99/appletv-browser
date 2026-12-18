# C6: magnifier

Area: Input. Row C6 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as a page menu row with a snapshot lens beside the
pointer ([`2026-12-18-magnifier.md`](../done/2026-12-18-magnifier.md)).

**The problem.** Some targets are too small to hit from the sofa: a vote
arrow, a close button, a player's own controls. Page zoom makes them
bigger but moves the whole layout. tvOSofaBrowse holds Select for a lens
under the pointer that moves at half speed and turns itself off after
30 s.

## The way in

Every hold on a page with the pointer was already taken
([`remote-controls.md`](../../remote-controls.md#the-table)):

| Input on a page, Pointer or Click Only | Taken by |
| --- | --- |
| Select hold | the link menu over a link, a grab over something draggable, else the switch back to smart focus |
| Play/Pause hold | the video under the pointer in the native player; the toolbar while page media plays |
| Back hold | tvOS: the Home Screen |
| Arrow hold | Pointer: a jump; Click Only: the pointer's glide |
| Play/Pause double | the toolbar, then the sidebar |
| Select double | the page's double click |
| Touch tap | Tap to Click |
| Siri, TV, volume | tvOS |

Options:

1. **A held gesture**, as tvOSofaBrowse has. None is free: taking held
   Select away from "elsewhere" breaks the way back to smart focus, and a
   held Play/Pause over no video would open the lens on one spot and play
   a video a few points away.
2. **A page menu row, Magnifier.** Taken. It sits under Pointer Mode, both
   about the pointer; it is checked while the lens shows, closes the menu
   and puts focus on the page. Turning it on is three presses
   (Play/Pause, the page menu, the row) where a hold would be one, but the
   row says what it does and needs no new gesture to learn.
3. **A setting** (Settings > Siri Remote > Magnifier, always on with the
   pointer). A lens over a quarter of the screen and half speed on every
   page is wrong for most of the web; it is wanted for one target at a
   time.
4. **tvOS's own Zoom** (Settings > Accessibility > Zoom, a triple press of
   the TV button with the Accessibility Shortcut). It already works in
   every app and needs no code, but it enlarges the whole screen, pans
   with the clickpad, and does not slow our pointer or know where it is.
   It stays there for anyone who wants the whole screen larger.

Two smaller choices: the lens has no 30 s timeout (an aim at a small
target can take longer, and the lens costs about nothing while the
pointer rests), and Back closes it before Back does anything else, so it
never takes the viewer to the page before.

## Drawing it

| | A snapshot view of the region (`resizableSnapshotView`) | WebKit's snapshot (`takeSnapshot` with a rect and width) | A portal or replicator layer | A second web view |
| --- | --- | --- | --- | --- |
| How | The render server copies the region from what is already on screen; the lens scales the copy 2× | WebKit draws the region again at 2× in the web content process and sends a bitmap back | `_UIPortalView` or `CAPortalLayer` mirrors a layer tree live; `CAReplicatorLayer` repeats only its own sublayers | Load the page twice and zoom one |
| Sharpness at 2× | The page's own pixels on a 4K TV (two pixels a point); blurrier on a 1080p TV | Sharp text at any zoom: WebKit draws it again | As the snapshot view | Sharp |
| Time per copy, tvOS 27.2 simulator on a Mac | 0.7 to 1.8 ms, 60 in a row; 4 to 10 ms on average during a UI test, at most 190 ms | 590 ms and 315 ms for the first two, then 11 to 38 ms | not measured | not measured |
| Follows the pointer | Every move, at once; a still pointer is taken again 10 times a second | Asynchronous: one in flight at a time, so the lens trails the pointer | Live | Live |
| Needs | public UIKit | WebKit's public API, through the bridge | private API that can go in any tvOS release | twice the memory and a page whose state (scroll, forms, video) drifts from the one on screen |

Taken: the snapshot view. It is public, costs about a millisecond per
copy on the Mac (the slow ones came while the UI test read the screen),
and follows the pointer with no delay; on an Apple TV 4K the lens then
shows the page's own pixels. WebKit's snapshot is the runner-up: sharper on
a 1080p TV, but every frame waits on the web content process, which is
what tvOSofaBrowse does (a 0.12 s minimum between captures, one in
flight). If the TV shows the lens blurred, the next step is WebKit's
snapshot once the pointer rests, over the live copy. A replicator cannot
clip one copy of the page to the lens, and a portal is private API.

The numbers are from the simulator on a Mac, which is faster than an
Apple TV; the TV's come from the diagnostics log, where each "Magnifier
off" line gives the copies' count, average and slowest time (device
checklist item 114). The lens copies 240 by 150 points of the page,
again when the pointer moves and at least ten times a second, so a video
under it moves.

## Where it sits

The lens never covers the area it shows. It goes above that area, below
it near the screen's top, then beside it, centred on the pointer along
the other axis and kept inside the safe area (`Magnifier.lens`, tested at
every edge and corner). tvOSofaBrowse centres its round lens on the
pointer, over the target; here the target stays in view next to its
enlargement, with a ring in the lens's middle where Select clicks.

## The modes

- **Pointer and Click Only:** as above; the pointer moves at half speed
  (a swipe, the arrows' step and glide, the phone's touchpad).
- **Smart focus:** the row switches the page to the pointer for this page,
  as a held Select does, and shows the lens. A held Select back to smart
  focus ends it, and so does a new page that forgets the switch.
- **Keyboard:** the same switch to the pointer: the arrows move the
  pointer while the lens shows, and a new page is in Keyboard again.
- **VoiceOver:** the row is dimmed. The page is in smart focus and nobody
  aims the pointer.
