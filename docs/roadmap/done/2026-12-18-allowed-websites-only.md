# Allowed Websites Only for a profile

Candidate C36
([`c36-only-allowed-websites-profile.md`](../candidates/c36-only-allowed-websites-profile.md)),
rank 10 of the
[2026-12-17 ranking](../../research/2026-12-17-candidate-ranking.md). The
candidate file compares a rule list with a navigation check and says why
the check won.

- **Settings > Privacy > Allowed Websites Only**, off by default, and
  Allowed Websites, the list: Add a Website, and Select on a site to
  remove it. While the switch is on, the profile's tabs open only the
  listed sites and their subdomains, private tabs too. `https://` before a
  site allows only its secure pages; a port narrows it to that port.
- **Only top-level pages are judged**, before their first request: a
  typed address, a link, a redirect, a form, a bookmark, Back, a new
  window and the phone's Open. A listed site's frames, pictures and
  scripts from other hosts still load. A refused page shows "This Website
  Isn't Allowed" with Go Back and Edit Address, and no Allow button.
- **Search** opens only when its engine's host is on the list;
  suggestions are off while it is not.
- **The lock.** Turning it on asks nothing. While it is on, turning it
  off and opening the list ask for the owner profile's PIN whenever the
  owner has one, and for the profile's own only while the owner has none,
  on the profile PIN pad ("Change Allowed Websites"). The footer names
  whose PIN it asks for. With no PIN on either, nothing is asked.
- **The phone** has both on its Settings page, under Privacy. A change
  that needs the lock asks for the PIN on the phone through the profiles'
  round trip, then goes through and answers "Saved".
- Eighteen new strings on the TV and one on the phone, in all twelve
  languages.

Known gap, written in the docs: Guest is outside the fence (it has its
own settings, no PIN, and the picker always offers it). The first build
asked for the profile's own PIN before the owner's, so a child who knew
their own PIN could change the list; the owner's PIN now comes first.

## Checked

- `AllowedSitesTests`, `NavigationRulesTests`, `AllowedSitesGateTests`
  and `SettingsCatalogTests` in BrowserCore (host, subdomain, look-alike
  hosts, scheme, port, `www.`, refused entries; the owner's PIN before
  the profile's own), in the run of 97 tests listed in
  [the C26 note](2026-12-18-third-party-requests.md#checked).
- UI tests in the tvOS 27.2 simulator (`SiteRulesTests`): with only
  127.0.0.1 listed, `/allowed-sites` opens and its link to the server's
  other name shows the blocked screen with Go Back and Edit Address,
  without Reload or Allow, and the server never gets the request; with
  the switch off the same link opens. `ProfileTests`'
  `testAllowedWebsitesAsksForTheOwnersPINOverTheProfilesOwn`: with a PIN
  on the owner and on a test profile, the pad names the owner, the test
  profile's own PIN is refused, and the owner's turns the switch off.
  tvOS leaves the footer's text out of the accessibility tree, so the
  footer ("asks for the PIN of Me, the owner profile") was checked on the
  test's screen recording, not by the test.
- `mise run e2e:quick`: the phone turns the switch on with a list, opens a
  listed page, and its Open of another site never reaches the server and
  is logged as refused; the phone turns it off again.
- `mise run lint` and a Debug `build:sim`.

Not checked: the phone's PIN round trip asking for the owner's PIN (it
calls the same `AllowedSitesGate`, untested from the phone), and anything
on the Apple TV (device checklist 105).

Commits:

- `1115fdcd` feat(profiles): open only a profile's listed websites, behind its PIN
- `4d4eaa51` docs(roadmap): record C26 and C36 as done, with the ways compared
- `aa0d7093` fix(profiles): guard Allowed Websites Only with the owner's PIN first
