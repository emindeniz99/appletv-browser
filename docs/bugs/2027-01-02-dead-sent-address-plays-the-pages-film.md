# A dead stream address from the phone plays the film of the page on the TV

Status: fixed (d95da6f6)

Found on 2027-01-02 in the [review of what was merged](../audits/2027-01-02-review-since-1223.md)
(M2), and seen in the simulator. With a page with a video on the TV, Play Stream
Address sent an address that answers 404. The page loaded again, losing what was
typed in it, and its own film played under the name of the sent file.

**Cause.** When a video's address is refused (401, 403, 404 or 410), the player
asks the page for a fresh one: it loads the page again and plays what that loads.
That is right for the page's own video. The player took a sent address for one,
as it had for
[its name](2026-12-24-sent-stream-named-after-the-page.md).

Two more things were the page's by the same mistake: the speed chosen for the
stream was remembered for the page's site, and its position and subtitle delay
were kept under the page's address, so the same stream sent over another page
started at the beginning.

**Fix.** `PlaybackOrigin` in BrowserCore says whose the video is, and what
belongs to the page or to the address is asked for there: the list it stands in,
the site its choices go with, the key its position is kept under, and whether the
page may be asked for a fresh address. A sent address that fails ends in Can't
Play This Video. A position kept before this fix for a sent address is not found
again.

`PlaybackOriginTests` has the rules;
`PlaybackHardening/testADeadAddressFromThePhoneDoesNotPlayThePagesFilm` sends one.
