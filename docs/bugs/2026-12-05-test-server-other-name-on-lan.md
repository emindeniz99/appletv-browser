# The test server's other name did not work for the Apple TV

Status: fixed (c098eb16)

Found on 2026-12-05 while running device checklist items 81 and 82 on the
Apple TV. A bug in the test server, not in the app.

## What happened

Many test pages load "the server's other name" to reach another site from
the same server (`other_host` in `scripts/test-server.py`). In the
simulator that is 127.0.0.1 and localhost. For a page opened by the Mac's
LAN address it was `socket.gethostname()` with `.local` added.

- **The name resolved nowhere.** Where the router's DHCP names the Mac,
  `gethostname()` is `<name>.lan`, so the page loaded `<name>.lan.local`.
  Test page 36 with `&leave=1` then showed that name loading for 30 s; the
  request never reached the server and `slow-arrived` never came.
- **It did not lead back.** A page on the `.local` name got the same
  `.local` name as its other name. Test page 12l with `&start=other` then
  left for its own site: `a-frame`, `b-first` and `b-late` got through,
  and `a` and `a-fetch` were never asked (WebKit dropped them for the
  same-site load). The check compared nothing.

So every TV check that needs a second site from the test server was
either stuck or meaningless. The simulator was not affected.

## Fix

`other_host` takes macOS's `LocalHostName` (`scutil --get LocalHostName`),
the Bonjour name the Mac answers to, and falls back to `gethostname()`
where that fails. A page on that name, in any case, gets back the local
address its request came in on (the socket's own address), the LAN
address the TV used.

Run on the TV the same day: page 36's `&leave=1` load reached the `.local`
name and reported `slow-arrived` 8 s later, and 12l's `&start=other` went
from the `.local` name to the LAN address
([`device-checklist.md`](../device-checklist.md#results), items 81 and 82).

### The class

`scripts/device/test_other_host.py` (in `mise run test:scripts`): a LAN
address gets the Bonjour name, not the DHCP one; the Bonjour name, in any
case, leads back to the address the request came in on; the simulator's
pair still swaps. On main the two LAN tests fail.
