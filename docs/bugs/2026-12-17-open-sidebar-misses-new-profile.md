# The sidebar left open behind Settings lacks the profile row after a second profile is added

Status: fixed (a0c7ad20)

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
not redraw when the profile count changes while it stays open.

## Cause

`BrowserViewController.makeSidebar` read `Profiles.shared` once, when the
sidebar opened, and handed `SidebarView` two values: the active profile
and whether the row shows. `Profiles` is observable, but the view never
read it, so SwiftUI had nothing to redraw it for. The sidebar stays in its
hosting controller while Settings covers it, and Settings closes back to
it. Every change made in Settings meanwhile stayed out of the row: a
second profile added, the last other one deleted, and the open profile's
new name or picture.

## Fix

`SidebarView` takes `Profiles` and reads the active profile and the
profile count while it draws, so a change redraws the row. The other
screens that show profiles (Settings > Profiles, Edit Profile, the picker,
the iCloud page, the value on Settings' Profiles row) already read
`Profiles` while they draw, and the phone's state is built again at each
send. The sidebar was the only one with a copy.

## What would have caught it

`ProfileTests.testOpenSidebarFollowsProfileChanges` opens Settings from
the sidebar, adds a profile, closes Settings back to the sidebar and wants
the profile row; then it deletes that profile the same way and, from one
profile, wants the row gone. On the build before the fix it failed at the
first check. It shows the bug only from one profile, which a pool
simulator's fresh install has; with a second profile the row is there
from the start.
