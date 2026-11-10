# A UIKit alert's buttons do nothing from the phone

Status: open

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
