# Deleting the open profile opens the default profile without its PIN

Status: open

Found while building Profiles on the phone (2026-11-10), from the code; not
yet seen on the TV. `ProfileActions.delete` leaves the profile being
deleted for the default one first, with `ProfileSwitch.open(default)`,
which shows the default profile's pages at once: it asks for no PIN, where
the picker asks for one. So a person in a profile without a PIN, or one who
knows its PIN, who deletes that profile from Settings > Profiles lands in
the default profile even when the default profile has a PIN. The phone's
Delete goes the same way ("as on the TV"); it asks for the deleted
profile's PIN first, not the default profile's. The phone's own sessions
lock again after the switch, so the phone does not see the default
profile's pages; the TV does.

The fix is probably to open the picker over the default profile (locked,
as after Lock After) when it has a PIN, with a UI test in
`ProfileTests` that deletes the open profile and finds the picker.
