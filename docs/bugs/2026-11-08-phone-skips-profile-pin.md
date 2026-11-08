# A paired phone could open a locked profile without its PIN

Status: fixed (6c87bc5)

Found while building the phone's profiles (step 6): after Lock After, the
picker covers a profile's pages until its PIN, but a paired phone still
got that profile's tabs, page and favorites in its state, and its Back
(`PhoneScreen.back`, which closes the screen on top) or Home (which
dismisses what is presented first) closed the picker and left the pages
open without the PIN. Fixed on `feat/profiles-phone` (6c87bc5): while
`ProfileLockState.isLocked`, `RemoteState.make(locked:)` drops the pages,
tabs, favorites, prompt, Now Playing and This Site (tested in
`ProfilesRemoteStateTests`), and `PhoneRemote` answers `locked` to every
command but a switch, a PIN key, a listed control and Select. The e2e
locks a profile in the simulator and checks both.
