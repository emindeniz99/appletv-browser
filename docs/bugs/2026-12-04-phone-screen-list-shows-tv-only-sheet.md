# The phone's screen list showed a TV-only sheet's buttons for a moment

Status: open

`phoneCannotAnswer` in `scripts/remote/e2e-addons.mts` ("a paired phone
neither lists the sheet's buttons nor presses them", in `e2e-secure`)
failed once on 2026-12-04, on the phone panel's dependency update, and
passed on a rerun of the same build (219 of 219). The phone's Select and
the agent's press were both refused, as they must be; what failed was the
first part: the phone's screen list (`state.screen.sections`, which the
TV builds from its own accessibility tree) named one of the install
sheet's buttons, Install, Save Changes or Cancel. The load was rising at
the time.

Those buttons carry the `tvOnly.` prefix, and the TV leaves such controls
out of the list it sends. So for a moment the list was built while the
sheet was up but before its controls were recognised as the sheet's, or a
list built just before the sheet appeared was sent after it. Read from the
check and the report only; the TV's code path has not been traced.

Impact: low. A paired phone could see, for a moment, the labels of a
question only the Siri Remote may answer. It cannot press them.

To do: trace where the TV builds the screen list (`RemoteScreen` in
BrowserRemote) and when it sends it against the sheet's appearance;
reproduce it with a test that opens the sheet while the phone watches the
list; then filter by the sheet being up, not only by each control's
prefix.
