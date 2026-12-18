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
  off and opening the list ask for the profile's PIN, or the owner
  profile's when the profile has none, on the profile PIN pad ("Change
  Allowed Websites"). With no PIN on either, nothing is asked.
- **The phone** has both on its Settings page, under Privacy. A change
  that needs the lock asks for the PIN on the phone through the profiles'
  round trip, then goes through and answers "Saved".
- Fifteen new strings on the TV and one on the phone, in all twelve
  languages.

Known gaps, written in the docs: Guest is outside the fence (it has its
own settings, no PIN, and the picker always offers it), and a child who
knows their own profile's PIN can change its list.

## Checked

- `AllowedSitesTests`, `NavigationRulesTests`, `AllowedSitesGateTests`
  and `SettingsCatalogTests` in BrowserCore (host, subdomain, look-alike
  hosts, scheme, port, `www.`, refused entries; which PIN locks it), in
  the run of 96 tests listed in
  [the C26 note](2026-12-18-third-party-requests.md#checked).
- UI tests in the tvOS 27.2 simulator (`SiteRulesTests`): with only
  127.0.0.1 listed, `/allowed-sites` opens and its link to the server's
  other name shows the blocked screen with Go Back and Edit Address,
  without Reload or Allow, and the server never gets the request; with
  the switch off the same link opens.
- `mise run e2e:quick`: the phone turns the switch on with a list, opens a
  listed page, and its Open of another site never reaches the server and
  is logged as refused; the phone turns it off again.
- `mise run lint` and a Debug `build:sim`.

Not checked: the PIN pad on the TV and the phone's PIN round trip by
hand, and anything on the Apple TV (device checklist 103).

Commits:

- `ccca9d7a` feat(profiles): open only a profile's listed websites, behind its PIN
