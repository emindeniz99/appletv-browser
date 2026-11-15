# RemoteServerTests fail with an empty reply when the Mac reuses a port

Status: fixed (12a975b)

Seen on 2026-11-15 by the coordinator in three runs at main `30bba45`, then
in all 13 runs of `mise run test:only -- RemoteServerTests` between 09:05
and 09:13, at `30bba45`, `8041577`, `8dc1eb3` and `ffcf35f` alike, and with
load averages from 5 to 36. Two tests failed per run, usually "A message
recorded on one connection is refused on the next" and "The code is
one-time…", sometimes "State reaches a phone sealed…", "A message under the
wrong key…" or "A paired phone gets a one-time transfer secret…". Each
failed at `RemoteServerTests.swift:152` (`connect`) after about 7 s: the
WebSocket upgrade got an empty reply instead of `HTTP/1.1 101`. Run on
their own, the two usual ones passed. From 09:19 the whole suite passed
again, unchanged.

Not shared state between tests: the suite is already `.serialized`, and each
test starts its own server on its own port with its own limits (failed
pairings, the TV-wide budget, the four places). Not the server going silent
either: a trace of the server showed it never saw the failing connection.

Cause: the test's client. `RawClient` was an `NWConnection`, and
Network.framework chooses the local port itself. The failing connection was
given a port the kernel still held: the port of the socket the same test had
closed a moment before (127.0.0.1:56849, twice in a row), or the listening
port of the previous test's server, just stopped (56856). The connection went
to `.waiting(EADDRINUSE: Address already in use)` within 3 ms and stayed
there, since a connection waits for the network to change before it tries
again. `RawClient` never checked: it waited out its 2 s for `.ready`, sent
the request into the waiting connection, and read nothing for 3 s more;
those 500 polls of 10 ms took about 7 s. Making a new `NWConnection` at once did not
help: five in 80 ms were all given the same port and the same error.

Why the Mac handed out such ports only in that window is not known. In the
failing runs the clients' ports went up two at a time and gaps were filled
later (56848, 56850, then 56849); in the passing runs from 09:19 they went
up one at a time, in a range apart from the servers' ports. Other agents' builds and tests were running; a churn of loopback
connections from a Python and a Network.framework process did not bring the
failures back.

This is not a fault the phone can meet: a phone connects from its own
system, and the server answered every connection that reached it.

Fixed: `RawClient` is a BSD socket. `connect` lets the kernel choose the
local port, and the kernel skips every port that a socket still holds, so it
cannot hand out the port that failed here. When a connect fails anyway, the
client throws with the error at once, instead of an empty reply 7 s later.
After the change the suite passed 10 runs in a row (load averages 14 to
70) and all 264 BrowserRemote tests passed once. It could not be checked
against the fault itself, which had gone before the fix was ready; that the
kernel's own choice avoids it rests on how `connect` chooses a port.
