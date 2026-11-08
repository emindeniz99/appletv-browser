# Agent access read "no window" under the native player

Status: fixed (3e2012b)

Found while fixing the privacy cover: `AgentInspector.capture` started
from `browser.view.window`, which is nil while the native player is full
screen (UIKit takes the presenting view out of its window). So `wb -- ui`
and the phone remote's screen list read nothing exactly while a video
played. Reproduced by
`PlayerAndSignIn.testAgentReadsTheScreenUnderTheNativePlayer`: the test
phone's `ui` answered `screen: no window`.

Fixed in the commit that makes `capture` start from the scene's window
(`SceneDelegate.window`, as the phone's press watcher does since the
profiles branch). The test now reads
`BrowserViewController > AVPlayerViewController`. The concurrency lint's
`view-window` rule, which refused attaching views and gesture recognizers
to `.view.window?`, now also refuses reading `browser.view.window`; it
flagged the old line, and `PhoneScreen.start()`'s fallback is in its
allowlist.
