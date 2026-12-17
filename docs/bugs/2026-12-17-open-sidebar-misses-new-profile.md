# The sidebar left open behind Settings lacks the profile row after a second profile is added

Status: open

Found in the new-user walkthrough
([`2026-12-17-new-user-walkthrough.md`](../research/2026-12-17-new-user-walkthrough.md)),
tvOS 27.2 simulator, Debug build of `037feb4a`. Seen once.

## What happened

1. With one profile, open the sidebar (Play/Pause twice) and choose
   Settings.
2. Profiles > Add Profile, name it, Add Profile. Set a PIN on it.
3. Back out of Settings. The sidebar it was opened from is still there,
   and its top row is still the tabs switch: no profile row, so no way to
   reach the new profile from here.
4. Close the sidebar and open it again: the profile row ("Me") is now on
   top.

![The sidebar after closing Settings](../research/2026-12-17-new-user-walkthrough/25-sidebar-without-profile-row.jpg)
![The same sidebar opened again](../research/2026-12-17-new-user-walkthrough/26-sidebar-with-profile-row.jpg)

## What we know

The sidebar shows the profile row only with two or more profiles
(README, Profiles and the PIN). It decides that when it opens and does
not redraw when the profile count changes while it stays open. Cause in
the code not checked.
