# The app switcher showed a private tab's video

Status: fixed (17f03f4)

On the owner's TV (main at 178592f or later), a private tab's video
playing in the native player showed on the app's card in the app
switcher. Device checklist item 25 had passed for a private page, whose
card is black.

Cause: `coverIfPrivate()` added a black view to the browser's own
`view.window` and returned silently when that was nil. The native player
is presented full screen, and UIKit then takes the presenting view out of
the window, so under the player there was no window to cover. Measured in
the simulator (tvOS 27.2, Release) with a log line in the new cover: over
a private page "browser's view in a window: yes", over the player "no",
with one window in the scene both times (AVKit presents in the app's
window, not its own). Reproduced by
`FocusTransitions.testPrivacyCoverOverPrivatePageAndNativePlayer`: before
the fix it found the cover over the private page and failed with "no
cover over a private tab's native player".

The same check missed two more ways private content reaches the screen:
Picture in Picture keeps a private tab's player while a normal tab shows,
and the menu's tab thumbnails and All Tabs show private tabs' snapshots
and titles over a normal tab.

Fixed in the commit that adds `PrivacyCover`: on resigning active the app
shows a black window of its own, one level above the scene's highest
window, so it covers the browser's window, the native player and WebKit's
page full-screen window alike, and needs no `view.window`. It is shown
without being made key, so focus stays where it was, and hidden again on
becoming active. `PrivacyCover.isNeeded` (BrowserCore, tested) decides:
the shown tab is private, the native player's tab is private (kept apart
from the tab, which may close during Picture in Picture), or a screen
other than the player is over the page while any tab is private. The
same UI test now passes, and `testNoPrivacyCoverOverNormalTab` checks
that a normal tab's page and player are not covered. App switcher
screenshots in the simulator: black over the private tab's player, the
video over a normal tab's. Not yet checked on the TV; the menu and
Picture in Picture cases are checked by the unit test only.
