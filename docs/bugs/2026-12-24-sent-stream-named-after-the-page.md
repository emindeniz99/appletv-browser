# A stream sent from the phone plays under the page's title

Status: fixed (0742a49d)

Found on 2026-12-23 in the [0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2 simulator. An address sent with the
phone's Play Stream Address played under the title and host of the page that
happened to be on the TV: in the player's bar, in Now Playing and on the
phone's Media tab.

Continue Watching had the same fault, read in the code: it listed the film as
that page, with the page's address. Select there opened the page, which has
no such video.

**Cause.** The player plays the address as if the page had a `<video>` with
it, which is right for the Referer and the cookies. It took the title, the
site and the page to remember from there too.

**Fix.** A sent stream goes by its file's name with its own host under it
(`CapturedStream.names`), and by its host alone when the address names no
file. Its position is still kept, so the same address sent again goes on where
it stopped, but without a page, which keeps it out of Continue Watching.
Private tabs show "Private Tab" as before, and Hide What's Playing still hides
both.

`StreamCaptureTests` has the names;
`PlaybackHardening/testAStreamFromThePhoneGoesByItsOwnName` sends one and
reads the title the player has.
