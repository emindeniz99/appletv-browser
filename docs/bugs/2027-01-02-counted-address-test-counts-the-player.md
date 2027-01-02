# The counted address test also counts the player's requests

Status: fixed (a04eb8e0)

The fault was in the test only, not in the app.
Found on 2027-01-02, when the full check for 0.10.0 failed one UI test,
`PlaybackHardening/testCountedAddressIsNotSpentBeforePlayback`: "Can't Play
This Video for a counted address". The film's address worked three times and
then answered 404.

## What happened

The browser asks for the first 1024 bytes once, to tell a playlist from a
film. AVFoundation then opens the film, and the number of its requests is its
own choice:

| Requests after the browser's `0-1023` | When |
|---|---|
| whole file, `653956-` | 14 of 15 runs |
| whole file, `81920-`, `16218-81919` | 1 of 15 runs, as in the full check |

AVFoundation leaves its request for the whole file and asks for a later part.
When little of the file has arrived it needs the gap too. 16218 bytes is one
16 KB packet on the Mac's own network, less the 166 bytes of headers.

With a server that sends 16 KB and waits 0.3 seconds, 3 of 3 runs failed the
same way. An address that worked four times failed there as well, in 9 of 9
runs: AVFoundation went on to a fifth request and more.

So the limit tested AVFoundation's timing. It did not say who had asked.

## Fix

The address keeps working in the test, which now reads the server's list and
fails when the browser asks for anything but its one check. With Check Video
Streams off, where the browser makes the first-hop check, the new test fails
as it should (`0-0` and more in the list).

## What stays true for a viewer

A film whose address works only a few times can fail in the native player when
its first bytes come slowly. We know of no site that counts this tightly. The
loader could save requests by serving the gap from the request AVFoundation
just left; that is not built.
