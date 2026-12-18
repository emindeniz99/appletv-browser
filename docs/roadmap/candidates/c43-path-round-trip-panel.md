# C43: path and round trip in the panel

Area: Phone remote. Row C43 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 ([`2026-12-18-round-trip.md`](../done/2026-12-18-round-trip.md)).

## Approaches compared

| | A: a probe on the keepalive | B: a new `ping` message | C: the WebSocket's own ping |
| --- | --- | --- | --- |
| New endpoint or message type | no: `k` takes an optional `p` | yes | no |
| Works over both transports | yes | yes | no: a page's script cannot send or time protocol pings, and WebTransport has none |
| What it measures | the network and the TV's network stack: the answer leaves from the server's queue | same | |
| An old TV | ignores `p`; the line shows the path alone | refuses the message | |

Chosen: **A**. The panel sends `{t:"k",p:n}` when the socket opens, when
This phone opens and every 15 s; the TV sends the same `p` back to that
phone at once, from the server's queue, before the command reaches the
main thread. This phone shows "Home network · 7 ms" or "Protected
connection · 7 ms" in its Connection row. The row names no address or
host. `p` is a whole number up to 2³⁰; anything else is a plain keepalive
and gets no answer. The answer counts against nothing: the phone's
message rate limit already counts the keepalive.
