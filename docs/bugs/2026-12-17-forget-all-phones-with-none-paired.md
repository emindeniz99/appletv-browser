# Forget All Phones shows, red and pressable, when no phone is paired

Status: fixed (723590c6)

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

## Fix

Forget All Phones exists only while a phone is paired, in Settings and on
Pair a Phone. Both read `PhoneRemote.pairedPhones`, which is observed, so
the button appears as a phone pairs with the screen open and goes when the
last one is forgotten. With none paired, the Settings section says "No
phone is paired yet." in its footer.

`FocusTransitions.testForgetAllPhonesOnlyWhileAPhoneIsPaired` covers it:
no button on a fresh install, the button on Pair a Phone once a test
phone enrols, gone again after Forget, and the empty line back in
Settings. Before the fix it failed with "Settings offers Forget All with
no phone".

## The same shape elsewhere

Searched the Settings screens and the sheets they open for destructive
buttons (`role: .destructive`, `.destructive` identifiers) shown with
nothing to act on:

- Already hidden or disabled when empty: Clear History in the History
  panel, Clear Recent Searches on the search screen, Clear Site Data and
  Reset in a site's settings, and each row's Remove (a paired phone, a
  site's settings, a filter list, a profile), which exists only with its
  row.
- Left as they are: Settings > Privacy's Clear History, Clear History &
  Website Data and Clear Cookies & Website Data. They also clear zoom,
  Recently Closed and WebKit's website data, which the app cannot count
  without asking WebKit each time the screen opens, so "nothing to clear"
  cannot be known cheaply. iCloud's Remove from iCloud is disabled only
  while iCloud is unavailable; whether a copy exists needs the network.

