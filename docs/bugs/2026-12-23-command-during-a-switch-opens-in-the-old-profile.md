# A command or link during a profile switch opens in the old profile

Status: fixed (ac1afd9e, 8ee1d37b, 3367cd79)

Found on 2026-12-23 while reading why a UI test lost its page: a phone's
`open` that reached the TV while one profile was being left for another went
to the browser on its way out. In every release so far: the phone's profile
switch (`6c87bc5a`, 2026-11-08) is in the first, v0.1.0.

## What went wrong

A leave runs in steps (`ProfileLeave`): silence, close the screens, read the
session storage, save, copy the cookies, close the tabs, end WebKit's
processes. Three of them wait for an answer. Meanwhile the old browser is
still the window's, and it took what came from outside:

- Before the save, the tab takes the new address at once, and the save writes
  it into the old profile's tabs, over the page the tab showed.
- When the page finishes before the tabs close, the old profile's history gets
  it, and its site data may too.
- Later, the page is only lost.

So an address meant for the next person's profile could stay in the last
one's. Leaving Guest or a private tab saved neither.

## Reach

Rare. The leave takes milliseconds, and its limits allow 8 s when a screen or
WebKit does not answer. Nobody taps twice that fast, but a phone on a slow
network can deliver "switch" and "open" together, and another phone can send
at any time. No report of it is known.

The ways in, read on main `ff135043`:

| Way in | Had the gap | Now |
| --- | --- | --- |
| Phone: open, new tab, favourites, tabs, This Site, settings, files | yes | the notice "The TV is busy, try again" |
| Phone: a shared link, also one the TV asks about first | yes | the same notice |
| Phone: Profiles | no, they checked already | the same |
| `appletvbrowser://` links, so Top Shelf and other apps | yes | waits, opens in the next profile |
| Siri: Open Favorite, Open Website, Search | yes | waits, opens in the next profile |
| Siri: New Private Tab, Go to Start Page | yes, with no address to leave | waits, runs in the next profile |
| Agent access (test builds) | yes | "the TV is changing profiles, try again"; reading the screen still works |
| Dropped files | none: tvOS has no drop, and the app takes files from the phone only | |

## Fix

- `ProfileSwitch.isSwitching` is true from the moment the switch is asked
  for. It was set when the switch's task first ran, one turn of the main
  queue later, and a command right behind the switch slipped in between.
- `PhoneRemote.perform` answers `busy` while a profile is left, and also while
  the PIN pad that starts the switch closes. The connection, reading the
  add-ons and filters, a session's own PIN pad and profile state go on.
  Pointer moves and clicks are dropped without a notice, as behind a locked
  profile. An open that waited for a screen to close, or a shared link the TV
  has just allowed, checks again before it opens.
- A link asks `ProfileSwitch.keepsForNext`: from the browser being left it goes
  to `pendingTarget`, where a link that comes with the launch waits too. The
  next profile takes it once, after its PIN when it has one. A restore from
  the phone opens the same profile again, which then takes it.
- Siri's commands wait in `SiriRouter` as they do behind the PIN
  (`SiriAccess.decide`).

A phone's page is refused, not kept for the next profile: the phone is in
someone's hand and hears it at once, and with two phones it may not be meant
for that profile. A link has nobody to tell.

## Deleting the open profile

Deleting it leaves it too, and kept the one-turn gap: `ProfileActions.delete`
was `async`, so the switch began only when the caller's task first ran. What
came in between opened in the profile being deleted, and Recently Deleted
keeps its tabs and history for 30 days. Now `delete` and `deleteForGood` start
the switch before they return, and hand back a task for the rest.

The other ways a profile stops being the open one, read on main `0021775d`:

| Way | Had the gap | Why |
| --- | --- | --- |
| A phone deletes the open profile | yes | closed |
| Delete in Settings > Profiles, or in the picker's Edit | yes | closed |
| iCloud: another Apple TV deleted it | yes, though it keeps nothing, so the page was only lost | closed |
| Delete Now in Recently Deleted | no | that profile is not open |
| A restore or a copy from the phone, iCloud's Apply Now (`ProfileSwitch.reopen`) | no | the same profile opens again, so an address stays with the profile it was meant for |
| The lock after Lock After | no | the lock is set in the call that brings the app back, the phone server was stopped until then, and the locked profile stays the open one |
| Another card on the locked picker, a phone's switch | no | closed with the switch above |

A deletion also waits for a switch that already runs. Before, it was refused
while that switch was leaving the profile, and one from iCloud could delete the
profile the switch was about to open. It then looks again
(`ProfileDeletion` in BrowserCore): open, since iCloud's pass can ask while a
launch or a switch is still opening the profile, it is left first; deleted
another way or restored meanwhile, the deletion is dropped, so iCloud's does
not take what Recently Deleted keeps.

Tests: `SwitchCommandTests` holds the leave open (`-WBTestSlowSwitch`), sends a
page from the phone and a link, and reads the old profile's saved tabs and
history afterwards. For a deletion it opens the link one turn of the main queue
after the request (`-WBTestDeleteLink`), from a phone and from iCloud
(`-WBTestICloudDelete`); `ProfileTests` does it from Settings.
`ProfileDeletionTests` covers what a deletion does during and after a switch;
no UI test lets the two meet. `SiriAccessTests` covers Siri's rule.
