# A film site's framed player failed in the native player with a 404

Status: fixed (8de8986, 055051c)

On a film site the video player is a frame from source B, whose file
sits on `s230.media-b.example`. The page showed the player (1:33:49), but
Play Video failed: the diagnostics log said `Native player failed:
NSURLErrorDomain -1100 The requested URL was not found on this server.`
The same site plays inline on an iPad (its WebKit has Media Source; tvOS
WebKit has none, so the native player is the only way here).

Cause: the native player took the Referer from the top page and sent it
only to the page's own site, so a video on another site went with no
Referer at all. A browser sends the requesting document's origin
cross-site (strict-origin-when-cross-origin), and the requesting document
of a frame's video is the frame, not the top page. Hosts with hotlink
protection answer 404 to anything else.

Evidence: `/hotlink` on the test server reproduces it in the simulator
(the page on 127.0.0.1 frames a player on localhost whose files answer 404
unless the Referer has the frame's origin). WebKit's own requests from the
frame carried `Referer: http://localhost:8270/` and got 200; Play Video
before the fix sent none, got 404 and logged the same `-1100`.

Fix (branch `fix/media-referer`): `MediaRequest` follows
strict-origin-when-cross-origin exactly, from the frame's address as
WebKit reports it (`WKFrameInfo`) for a video or captured stream in a
subframe; cookies still go only when the video, its frame and the page
are one site; the player sends the page's user agent. After it, `/hotlink`
(HLS and `?kind=mp4`) played with the frame's address as Referer and no
cookie, in the simulator and on the TV (private tab, build `727d74948ba1`).

The site's other source (source A, JW Player in a frame on
`embed.example`, found by agent AB with Web Inspector) serves its HLS
master as `master.txt` in text/plain and its segments as `.jpg`. AVPlayer
refused that even with the right Referer (`AVFoundationErrorDomain
-11850` on `/hotlink?kind=txt`); the player now reads the first bytes of
such an address and plays a playlist as HLS (`PlaylistSniff`), which
played. Whether that is all that site needs is for the owner's
retest on the TV.
