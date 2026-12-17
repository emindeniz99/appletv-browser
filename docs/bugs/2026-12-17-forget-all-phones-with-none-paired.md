# Forget All Phones shows, red and pressable, when no phone is paired

Status: open

Found in the new-user walkthrough
([`2026-12-17-new-user-walkthrough.md`](../research/2026-12-17-new-user-walkthrough.md)),
tvOS 27.2 simulator, Debug build of `037feb4a`, on a fresh install.

## What happened

1. Fresh install. Settings > Phone Remote.
2. Under "Paired Phones" the only row is the red Forget All Phones. No
   phone has ever paired.
3. Pair a Phone shows Forget All Phones again, beside Done and Turn Off.

A new user meets a red destructive button before anything exists to
destroy, and the empty list says nothing like "No phones yet".

![Settings > Phone Remote on a fresh install](../research/2026-12-17-new-user-walkthrough/14-forget-all-with-no-phones.jpg)

## Cause

`SettingsView` (the Paired Phones section) and `PhoneRemoteView` show
the button with no check on `PhoneRemote.shared.pairedPhones`. Hide it,
or show a "No phones paired" line in its place, while the list is empty.
