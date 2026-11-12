# A UIKit alert's buttons do nothing from the phone

Status: fixed (ef8a0d6, fd5c29a)

Found by the add-ons work (`feat/phone-addons`, 2026-11-10, tvOS 27.2
simulator). On screens without the pointer, the phone lists the TV's
controls and a tap presses one (`remote.md`, The screen list). For a UIKit
alert ("Hide This Element?", "Delete Profile") the list shows the
buttons, but a tap on one does nothing: the press goes through
`accessibilityActivate`, which does not run a `UIAlertAction`'s handler.
SwiftUI dialogs and sheets are not affected; the new install sheet is
SwiftUI, and its buttons work from the phone. The add-ons e2e presses the
element picker's alert with `axe` instead of the phone for this reason.

What the owner sees: on the phone, a list of buttons that seem to work but
leave the alert on the TV until the Siri Remote answers it.

Possible fixes: replace each UIKit alert the phone can reach with a
SwiftUI `confirmationDialog` or `alert`, or have the screen list press an
alert's action by calling its handler (UIKit gives no public way to do
that). List the app's `UIAlertController` uses first.

**Cause.** Wider than above: SwiftUI's `.alert` and `.confirmationDialog`
present the same `UIAlertController` on tvOS (agent access names it
`PlatformAlertController`), so "Delete Profile", a SwiftUI alert, and
every confirmation in Settings and the panels failed the same way. What
works is a SwiftUI view of the app's own, like the install sheet. The
alert's buttons are private views (`_UIInterfaceActionCustomViewRepresentationView`)
holding private actions; `accessibilityActivate` returns false on them,
and `PhoneScreen.press` answered `not-pressed` (simulator, tvOS 27.2,
2026-11-12).

**Fix.** Every alert and list to choose from is `TVDialog`, drawn in
SwiftUI (`ef8a0d6`; Remove from iCloud?, which came from main later,
`fd5c29a`). Its buttons are SwiftUI buttons, which the phone presses like
any other control. `DialogLayout` in BrowserCore keeps tvOS's layout,
starting focus and Menu. `mise run lint:alerts` (`b55fb54`) fails on a new
system alert in the app; on the code before the fix it reported every
one. The e2e checks press Delete Profile and Hide This Element? from the
phone's list (`8eea286`) instead of through `axe`.
