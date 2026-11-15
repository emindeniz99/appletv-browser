# e2e-secure's subtitle Remove check times out when the video plays again

Status: closed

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

Cause (2026-11-15): the check's helper, not the app. Run alone with the
state printed after each step (main `910d9b7`), Remove worked: the player
showed no subtitle at once. The third Play Video never ran. The helper
pressed Play/Pause once and then pressed `toolbar.pageOffer`, assuming
Play/Pause always raises the toolbar from the page. But a screen opened from
the toolbar closes back onto it: after the first native player closed, the
toolbar was up (focus on the address), so the second Play/Pause opened the
sidebar beside it, where Play Video is still listed and the press worked;
after the second player closed, the sidebar was still there, and the third
Play/Pause took the cycle's last step back to the page, with no Play Video
to press. The state printed after each close showed exactly that. The same
check fails the same way on `287b7be` (before the native player on play
merged) and on `5a85aec`, so it is older than those changes.

The app does what DESIGN.md asks (the Play/Pause cycle, and a screen opened
from the toolbar closes back onto it), so the check was changed: it presses
Play/Pause only while Play Video is not on screen, at most twice (`896d25d`).
With that, one run then stopped at Remove itself: the phone's panel draws
the subtitle card's buttons a moment after the state that brings them, and
the click on `subRemove` came first and threw, ending the run. The check's
clicks now wait up to 5 s for their control (the commit after `896d25d`).
Two full `e2e-secure` runs in a row then passed, 188/188 each, on a fresh
install of `fix/subtitles-remove-replay` (from main `8dc1eb3`).
