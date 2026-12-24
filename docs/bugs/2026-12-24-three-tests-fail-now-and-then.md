# Three tests fail now and then

Status: fixed (a7d4be8e, a8ae0fae)

Found on 2026-12-24 by the second full check before 0.9.1. Both had passed in
the check a few hours before. The merge gate of their fixes then failed on a
third. None shows a fault in the app.

## The phone check "the code is one-time"

`scripts/remote/e2e.mts` opens a socket with a pairing code that was used
already and expects the TV to close it with 4410. It gave up after 3 s without
an answer. Of 57 earlier results on disk 54 took 0.0 s, two 0.1 s and one
1.0 s.

The simulator's log shows why. From 11:09:10.84 to 11:09:14.04 the app took no
connection at all, then answered this one within 2 ms. In between, Apple's
network code logged `nw_proxy_resolver_create_parsed_array ... Evaluation
error: NSURLErrorDomain: -1003` about every 0.22 s, once for each of the
connections the app opens at launch. The Mac had Auto Proxy Discovery on, and
the network has no proxy script to discover. The failed lookups are handled one
after the other on the queue that also hands new phones to the app's server, so
13 of them held it for 3.2 s.

The connection code was not at fault: a copy of the server's answer (handshake,
close frame, cancel) gave 4410 in 65,000 of 65,000 tries.

A phone would wait those seconds too, once, right after the app starts, on a
network set up like this. The app cannot take Apple's lookup off that queue.
Whether an Apple TV does the same was not tried.

The check waits up to 15 s now. An accepted code still ends it at once, with
the hello.

## `ProfileTests/testAnExtensionsSessionValuesStayInTheirProfile`

The test's extension reports what `storage.session` held when it started, then
that it has filled it. These are two requests, and nothing makes the second
wait for the first. The server got "set" before "empty", and the test compared
only the first. The list it printed had "empty" in it, so no value had come
along from the other profile.

The test waits for both and compares every report but "set": exactly one, and
it says "empty".

## The phone check "hover over the pad moves the TV's pointer"

`scripts/remote/e2e-mouse.mts` records what the panel sends while the mouse
moves, and wants nothing but moves before the click. The panel's keep-alive,
sent every 15 s, fell into that half second. The move itself was right, 250 of
250 points. The recorder leaves the keep-alive out now. So does the one of the
PIN pad check in `e2e-secure.mts`, which wants exactly one message and had not
failed yet. The other recorders ask for certain messages only.

## Tests

These are the tests. The next full check runs all three.
