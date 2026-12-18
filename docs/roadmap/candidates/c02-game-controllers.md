# C2: game controllers

Area: Input. Row C2 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as options 1 and 4 below
([`2026-12-18-game-controllers.md`](../done/2026-12-18-game-controllers.md)).

**The problem.** A paired Xbox, DualSense or MFi controller did what tvOS
makes of it: A as Select, B as Back, the d-pad and the left stick as
arrows, X as Play/Pause. On a page that is a slow pointer, no scrolling,
and X raising the toolbar.

**What tvOS already gives a controller.** It turns the pad's input into
events sent through the responder chain unless the app opts out
([Apple's Game Controller programming guide](https://developer.apple.com/library/archive/documentation/ServicesDiscovery/Conceptual/GameControllerPG/ControllingInputontvOS/ControllingInputontvOS.html)).
An open-source tvOS browser logged which
([shishiv30/tvOSBrowser](https://github.com/shishiv30/tvOSBrowser),
`docs/input-signals.md`, read for ideas only: it has no licence): A as
Select, B as Menu, the d-pad and the left stick as arrows (a drifting
stick as a stuck arrow), X and perhaps Y as Play/Pause; Options as
nothing. Opting
out (`GCEventViewController` with `controllerUserInteractionEnabled` off)
takes the Siri Remote's presses from UIKit too, and `GCEventInteraction`
is not on tvOS.

**What other browsers map.** The row's mapping is Microsoft Edge on
Xbox's: left stick cursor, right stick scroll, B back, X new tab, Y
history, bumpers for tabs; TV Bro gives a held B its own action. Details
in [`remote-controls.md`](../../remote-controls.md#what-other-tv-browsers-map).

**Options.**

1. The row's mapping, with tvOS keeping what it already does: A stays
   tvOS's Select press (so its hold, the link menu, Keyboard mode's Enter
   and a faded pointer's reveal all work as on the remote), B its Back,
   the d-pad its arrows. The browser adds the sticks, X, Y, the bumpers
   and the triggers, and drops tvOS's arrow copies of a leaning stick and
   its Play/Pause copy of X or Y. Only on a page; focus screens keep
   tvOS's handling. Taken: nothing the remote's buttons do is built twice.
2. Read every button from `GCController` and drop all of tvOS's copies.
   A second Select path beside the remote's, and the drop has to be right
   for every press, or each click doubles.
3. Opt out of tvOS's handling. Ruled out: the Siri Remote goes with it.

**How a page game and the pointer share the pad (C46).**

4. A page owns the pad while it polls `getGamepads()`: two reads within a
   second, the last under a second ago. Then the sticks leave the pointer
   still, the browser's buttons do nothing, and tvOS's copies of A, B and
   the d-pad are dropped, so B does not leave the game. Taken: a game
   reads the pad every frame, so the reads say which page wants it, with
   nothing for the viewer to set.
5. A toggle (a game mode). The viewer has to know which pages read the
   pad and to turn it off again; shishiv30/tvOSBrowser's drops the
   remote's presses too.

**Keyboard mode and Hide Pointer When Idle.** In Keyboard mode the left
stick sends arrow keys with the remote's repeat. The stick shows a faded
pointer as any move does; the right stick scrolls without showing it.

