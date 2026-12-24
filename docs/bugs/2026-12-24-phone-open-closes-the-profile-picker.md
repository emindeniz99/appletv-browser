# A phone or a link closes "Who's browsing?" and opens a page in the profile being left

Status: fixed (fdcf00dd)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), two tries of
two: Open on the phone while the TV showed the profile picker over a page
closed the picker, and the page opened in the profile about to be left. The
Select meant for another person's card then followed a link on that page.

## Cause

A command from the phone first closes the screen that is open on the TV
(`PhoneRemote.whenFree`), and only the native player was kept. Links from
outside close whatever is in front too (`BrowserViewController.open`). Both
already waited behind the picker at launch and the locked one, and during the
switch itself
([bug](2026-12-23-command-during-a-switch-opens-in-the-old-profile.md)). The
picker over an unlocked page came before all of that. A PIN pad that a phone's
switch had put up closed the same way.

## Fix

`BrowserViewController.isChoosingProfile` is true while the picker or a
profile's PIN pad is up. What would close it asks that first:

| Way in | Now |
| --- | --- |
| Phone: Open, New Tab, a favorite, Home, Tab History | the notice "The TV is busy, try again" |
| Phone: a shared link | the same notice, without asking on the TV |
| Phone: install or update an add-on, an extension's page | the same notice |
| Phone: restore a backup, copy a profile into the open one | refused as busy; both open the profile again, which closed the picker |
| Phone: Back | closes the picker, as Menu does on the TV |
| Phone: choose a profile, press a card, Select | as before: that is what the picker is for |
| Phone: delete the open profile | as before: the default profile opens |
| Phone: select or close a tab, zoom, This Site, play a stream | as before: none of them closes the picker, and a stream was refused already |
| `appletvbrowser://` links, Top Shelf | wait, and open in the profile chosen |
| Siri | waits, and runs in the profile chosen |

When the picker closes without another card, what waited opens in the profile
that stays (`ProfileSwitch.openWaiting`, asked on every frame, so no way of
closing it is missed).

## Tests

- `SwitchCommandTests/testAPhoneDoesNotCloseThePicker` and
  `testALinkWaitsForThePicker`; both failed on the old app.
- `SiriAccessTests` (BrowserCore).

The restore, the copy and the extension's page are from reading the code; no
test sends them with the picker up.
