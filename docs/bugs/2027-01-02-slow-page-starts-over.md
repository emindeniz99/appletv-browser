# The test server's slow page starts over when the Mac's network changes

Status: fixed (97308b61)

The fault was in the test server only, not in the app.
Found on 2027-01-02, when the full check for 0.10.0 failed one UI test,
`NextPageUITests/testAnAddressOnItsWayIsNotNamedByThePageBeforeIt`: "the page
got no name". The test types the address of `/hang?s=25`, which answers after
25 seconds, and gives the page 40 seconds to show its title.

## What happened

The server saw the address three times and lost the first two connections.
The app had asked once: WebKit's log has one load, with the same number from
start to end. Its network process dropped the waiting request and sent it
again when the system reported a path change:

```text
00:28:06.384 [C7 ...:8300 ready] event: path:satisfied_change @13.467s
00:28:06.388 [C7] better_path_available_handler(true)
00:28:06.396 [C7] Output protocol (http_client) sent error: Operation canceled
00:28:06.396 [C9 ...:8300 initial] event: path:start @0.000s
```

`configd` logs "network changed" at the same moments. In the failed run that
was at 00:04:51 and 00:05:01, inside the page's 25 seconds. Each time a tunnel
(`utun12`) to a real device had come or gone: `devicectl` opens one, and
another session was using a device at the time. A simulator shares the Mac's
network, so it gets the change too, even for an address on the Mac itself.

The page then counted its 25 seconds from the last request. With one change
the test passed late (65 seconds instead of about 45), with two it failed. On
2027-01-01 `configd` logged up to 172 changes an hour while devices were in
use.

## Fix

`hold` in `scripts/test-server.py`: a slow address answers when its first
request would have been answered, also to a request that replaces a dropped
one. `/hang`, `/advanced-css/hang` and `/picker-attack/hang` use it. Dropped
after 5 seconds and asked again, a page of 12 seconds came after 18 seconds
before the fix and after 12 with it.

## Not checked

Whether a real Apple TV also asks for a slow page twice when its own network
changes. The request is sent again below the app, which cannot see it.
