# e2e-secure's subtitle Remove check times out when the video plays again

Status: open

Found on 2026-11-15 on `fix/hide-element-toolbar` (from main `910d9b7`, tvOS
27.2 simulator, Debug). Two full `e2e-secure` runs in a row failed the same
check, and only it: "Remove takes the file out of the player and the store:
played again, the video has none", after 25.8 s both times. The check before
it, "closed and played again, the video brings the phone's file back,
shown", passed.

The check (`checkSubtitles` in `scripts/remote/e2e-subtitles.mts`) presses
Remove on the phone and waits up to 5 s for the player to show no subtitle,
leaves the player with Back, then plays the video again through the
toolbar's `toolbar.pageOffer` (up to 15 s) and checks that no subtitle comes
back. The detail is empty, so the player had no subtitle when it ended. The
26 s fit both waits running out: Remove not seen in the state, or the third
Play Video not reaching the native player. Not narrowed down further. The
change on the branch (the element picker lowers the toolbar) does not touch
the player or subtitles.

Next: run the subtitles part alone with the state printed after each step,
and check against the native player changes that merged before `910d9b7`.
