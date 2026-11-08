# "Not protected" banner sat under the status bar

Status: fixed (abf8991)

On the owner's iPhone (Safari, iOS 27.2), the yellow "Not protected"
banner at the top of the phone remote's page ran under the status bar;
the iOS simulator did not show it. The loader put it as a bare `div` at
the top of the body, and nothing in the page used the safe areas, though
the viewport asked for `viewport-fit=cover`. The owner chose to leave it
for the React rewrite of the page.

Fixed by the React panel (`abf8991`): the banner is part of the panel's
column, which pads itself with `env(safe-area-inset-*)`, and the
loader's own screens do the same. In Safari on the iOS 27.2 simulator
(iPhone 17) the banner sits below the status bar in light and dark. Not
checked on the owner's iPhone yet, which is where the bug showed; it
stays to be confirmed there.
