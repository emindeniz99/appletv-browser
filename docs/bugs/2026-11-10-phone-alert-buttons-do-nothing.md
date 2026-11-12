# A UIKit alert's buttons do nothing from the phone

Status: fixed (ef8a0d6, fd5c29a, 43e6865)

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

**History.** The fix above replaced tvOS's own alerts, and they no longer
looked like Safari's. The owner chose system alerts again (option C,
2026-11-12, `43e6865`), with the phone pressing their buttons through a private UIKit
method checked at run time:
`-[UIAlertController _dismissAnimated:triggeringAction:]`, which closes the
alert and then runs the action's handler, as a press on the TV does. It
worked in the tvOS 27.2 simulator for UIKit alerts (a page's `confirm`,
`alert`, `prompt` with typed text, a `<select>`) and SwiftUI ones (a
confirmation dialog's action ran and its binding turned false; Clear
Cache). Every dialog is a system alert again, `TVDialog` stays unused as
the fallback design, and the phone shows "Answer on the TV" on a tvOS
without the method. `lint:alerts` now checks what the screen list needs
from a system alert instead of forbidding one
([done](../roadmap/done/2026-11-12-system-alerts-phone.md)).
