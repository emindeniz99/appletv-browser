# The dialog of a deleted profile has its buttons in capitals

Status: fixed (68d263ca)

Found on 2026-12-23 in the [0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2 simulator. Settings > Profiles >
Recently Deleted, Select on a profile: RESTORE, DELETE NOW and CANCEL. No
other dialog has capitals.

**Cause.** The dialog hangs on a section of the form. tvOS writes a section's
header in capitals through the environment, and the dialog's buttons took it
from there.
**Fix.** The page holds the dialog and the question after it
(`RecentlyDeletedDialogs`), and the section only says which profile was
chosen. Taking the text case off the buttons' labels changed nothing: UIKit
draws them, from the text SwiftUI had already changed.

Seen on screen in English, Turkish and German. No test catches the old fault:
`ProfileTests/testAddAndDeleteProfileInSettings` reads the button's label,
which said "Restore" while the screen showed RESTORE. It did catch the first
try, whose label had the capitals too.
