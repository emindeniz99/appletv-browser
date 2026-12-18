# C39: desktop mouse mode

Area: Phone remote. Row C39 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 ([`2026-12-18-desktop-mouse-mode.md`](../done/2026-12-18-desktop-mouse-mode.md)).

## Approaches compared

The comparison of hover with mouse events, Pointer Lock only and Pointer
Events, and of three ways to keep under the TV's message limit, is in
[`2026-12-18-desktop-mouse-mode.md`](../../research/2026-12-18-desktop-mouse-mode.md).

Chosen: hover with mouse events, Capture Mouse with Pointer Lock on
request, and a budget of 100 moves and scrolls a second in the panel,
where what does not fit adds up for a later frame.

Not built: the row's phone gesture for the alternative click (a long or
three-finger press). It is a separate change to the finger's pad.
