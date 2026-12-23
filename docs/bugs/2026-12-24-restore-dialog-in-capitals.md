# The dialog of a deleted profile has its buttons in capitals

Status: open

Found on 2026-12-23 in the [0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2 simulator. Settings > Profiles >
Recently Deleted, Select on a profile: RESTORE, DELETE NOW and CANCEL. No
other dialog has capitals.

**Cause.** The dialog hangs on a section of the form. tvOS writes a section's
header in capitals through the environment, and the dialog's buttons took it
from there.

