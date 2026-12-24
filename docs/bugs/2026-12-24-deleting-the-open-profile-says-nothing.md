# Deleting the open profile opens another one without a word

Status: fixed (772d7847)

Found on 2026-12-23 in the [0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2 simulator. After Delete in
Settings > Profiles the screen went from the deleted profile's Settings to a
start page. Nothing said that it was the default profile's, with another
person's favourites and sign-ins.

**Cause.** `ProfileActions.delete` leaves the open profile for the default one
with the same switch the picker uses, where the viewer has just chosen the
card and needs no word.

**Fix.** The profile that opens shows a toast for 6 s: "Kids was deleted. Me
is open now." A phone's delete and one from another Apple TV over iCloud take
the same way and get it too. When the default profile has a PIN the locked
picker opens in place of its pages and names the profile itself, so there is
no toast.

`ProfileTests/testLinkBehindADeleteInSettingsOpensInTheNextProfile` reads it.
