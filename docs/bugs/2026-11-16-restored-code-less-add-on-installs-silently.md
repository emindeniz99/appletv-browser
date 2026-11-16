# A restored add-on without its code installs at the next launch with no TV question

Status: fixed (5803dd86)

Found by the second security review before the repository went public
(sast-skills, finding 1, High), on main `d7da213f`. Not seen in use.

A paired phone could restore a backup whose add-on section held a
userscript or extension record with no code, a `sourceURL` of its choice
and a digest matching the code at that address. The restore wrote the
record switched on and not held. At the profile's next opening in a new
launch, `AddOnRefetch` fetched the code from that address, the digest
matched, the files were written, and the script ran on the pages its own
`@match` names with its own grants. The TV showed only "Restored from a
backup". That crossed the rule from `fix/phone-and-siri-trust`: only the
TV approves add-ons.

Cause: `ProfileBackup.planAddOns` held only records that arrived with
their code. Its comment said a record without code "cannot run anyway, and
only the install sheet brings the code back". `AddOnRefetch` brings it back
too, silently when the digests match, and in a restore the address and the
digests both come from the file, so the match proves nothing. The iCloud
path already held such records (`ICloudSync.arriving`).

Fix: `planAddOns` holds every record that is not built in, with or without
its code. One plan serves both restores the app has, a backup from the
phone and a copy between profiles; iCloud holds through its own path.
Once the refetch writes the code, the Restored Add-ons question lists it,
as for iCloud.
`ExtensionInstaller.prepare` was read as part of the fix: it fetches and
reads an archive and writes nothing, so the refetch's digest check and the
hold are the gates.

Tests: `ProfileBackupTests.noCodeIsHeld` (Merge and Replace, a userscript
and an extension) and `copyHoldsCodeLessRecords`, both failing before the
fix; `ICloudSyncTests` already covered iCloud. `mise run e2e-secure`
restores a code-less, switched-on userscript record from the phone and
checks that it is there switched off.
