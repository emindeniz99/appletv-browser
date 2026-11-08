# The app quit when a page's video went full screen

Status: fixed (f4af279)

The TV's crash report at 06:34:45 (build `7e2ff19`): an Objective-C
exception from UIKit's `_screenBasedFocusUnsupported`, raised by
`requestFocusUpdate(to:)` in `BrowserViewController.followPageFullscreen()`
as WebKit reported the page entering or leaving full screen. The request
asked to move focus into the screen on top, whose view was in no window at
that moment (a screen mid-presentation), and UIKit aborts for that.
Fixed: every focus request in the app goes through
`BrowserViewController.requestFocus(into:)`, which does nothing while the
view is outside a window, and `scripts/lint/concurrency-callbacks.py`
flags any other `requestFocusUpdate(to:)`.
