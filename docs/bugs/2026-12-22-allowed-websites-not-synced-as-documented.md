# Allowed Websites Only does not follow the profile to another Apple TV

Status: fixed (9aa99945)

Found on 2026-12-22 by the review of everything since `00282b28`
([audit](../audits/2026-12-22-review-since-1203.md), L6), low. Line
numbers are main `70ccaf23`.

## What happens

[`privacy.md`](../privacy.md#allowed-websites) says the list is "stored and
synced with its other settings". It is not. A parent turns Allowed
Websites Only on for a child's profile. The profile arrives on the other
Apple TV through iCloud with its settings and bookmarks, and there the
fence is off. No message says so. A backup and a copy between profiles
leave it out as well.

The good half: a backup or a copy cannot turn the fence off either.

## Cause

`settings.allowedSitesOnly` and `settings.allowedSites` are not in
`BackupSettings.rules`, the list of what a backup, a copy and iCloud sync
carry.

## Ways round the fence that the documents do not list

[`engine.md`](../engine.md#allowed-websites) names Guest. These work too:

- Add Profile, from the picker, from Settings and from a paired phone,
  makes a profile without the fence and asks for no PIN.
- Any other profile without a PIN.
- Play Stream Address from a paired phone plays any address in the native
  player: `playStreamAddress` does not ask `navigationRules`
  (`Browser/Browser/BrowserViewController.swift:5370`).
- A userscript's or an extension's own requests.

The check itself held up: every main-frame navigation passes it first,
redirects, Back and Forward and new windows included.

## Fix

The documents, not the app: [`privacy.md`](../privacy.md#allowed-websites),
[`engine.md`](../engine.md#allowed-websites) and
[`profiles.md`](../design/profiles.md) say that the setting stays on one
Apple TV and list the ways round. `ProfileBackupTests` holds the documented
behaviour, so a change to it changes the page too.

Left for the owner to decide:

- Whether iCloud should carry the setting. Then a restore or an incoming
  copy may turn it on, and may turn it off or widen the list only with the
  PIN the TV asks for.
- Whether Play Stream Address asks `navigationRules` and answers the phone
  that the profile does not allow it.
- Whether Add Profile asks for the owner's PIN while any profile has the
  fence on.
