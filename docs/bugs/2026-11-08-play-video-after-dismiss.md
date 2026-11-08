# Play Video did nothing after the phone closed the player

Status: fixed (262bf0b)

Found checking the film site on the TV with agent access: Play Video on
the "Close" source played, the player was closed with Menu over agent
access, and every Play Video after that logged `Play Video skipped: the
tab changed or something is on screen` until the app restarted. AVKit
calls `playerViewControllerDidEndDismissalTransition` only when the
remote's own Menu closes the player. The phone remote's Back, agent
access, and opening an address while the player was up all closed it with
`dismiss`, so the session never ended: the position was not saved, the
page's video did not resume, and the stale player blocked the next one.
Fixed: `BrowserViewController` overrides `dismiss` and ends the session
after any dismissal that takes the player off screen (not for Picture in
Picture), and Play Video ends a stale one before it checks.
