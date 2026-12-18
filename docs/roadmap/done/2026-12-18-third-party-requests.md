# Third-party requests per site, with a video preset

Candidate C26
([`c26-block-third-party-requests.md`](../candidates/c26-block-third-party-requests.md)),
rank 9 of the
[2026-12-17 ranking](../../research/2026-12-17-candidate-ranking.md). The
candidate file compares three ways, gives the compile times and says what
a fourth list costs.

- **This Site > Third-Party Requests**: Default, Block, or Block, Allow
  Video. Off by default and per site, like every This Site choice; a
  subdomain's own choice wins. Block stops every load of another
  registrable domain: pictures, style sheets, scripts, fonts, fetch, media,
  frames, pings and web sockets. New windows are judged by their own site.
- **The way back.** Hosts, under the row, lists the hosts the page's list
  blocked on this page and the hosts the site allows, each with a switch:
  one press allows a host for the site. Allow a Host adds one by name. An
  allowed host passes with its subdomains and everything its frames load.
- **Block, Allow Video** lets media requests and stream files (`.m3u8`,
  `.mpd`, `.m4s`, `.ts`, `.mp4`, `.webm`, `.vtt` and the like) through
  from any host. Choosing it over a page also allows, by registrable
  domain, the hosts of the streams the page played and their frames, the
  page's large frames, and the stream files its list already blocked.
- **The phone**: the Page tab has the row (Block, Block, Allow Video), and
  the Websites page names the choice. The hosts stay on the TV.
- **How.** One small WebKit content rule list per choice, named after a
  digest of its JSON, in a store of its own that is emptied at launch.
  Each main-frame navigation turns on only its page's list, with the same
  private WebKit call Block Ads on This Site uses. A navigation waits up
  to 2 s for a list that is still compiling. Independent of Block Ads &
  Trackers. A private tab's list goes with the last private tab.
- Eight new strings on the TV and three on the phone, in all twelve
  languages.

## Checked

- `ThirdPartyRulesTests`, `VideoHostInferenceTests`,
  `SitePreferencesThirdPartyTests`, `ThirdPartyBlockedLoadsTests` and the
  updated `WebsiteKindTests` in BrowserCore, with the rest of the filter
  below: 97 tests passed.
  `mise run test:only -- 'SiteRules|AllowedSites|NavigationRules|ThirdParty|VideoHost|SitePreferences|WebsiteSettings|WebsiteKind|LibraryEdits|SettingsCatalog|SiteSetting|RemoteCommand|SettingsCommand|PanelStrings|SettingsNotice'`.
- UI tests in the tvOS 27.2 simulator (`SiteRulesTests`): Block stops the
  picture, script, fetch and playlist that `/third-party` loads from the
  server's other name; Block, Allow Video lets the playlist through and
  keeps the rest blocked; an allowed host lets all four through; with no
  choice nothing is blocked.
- `mise run e2e:quick`: the Page tab has 14 rows.
- Compile times with `-WBThirdPartyProbe YES` in the simulator, in the
  candidate file.
- `mise run lint` and a Debug `build:sim`.

Not checked: the Hosts row and the preset's inferred hosts by hand on a
real video site, and anything on the Apple TV (device checklist 104).

Commits:

- `8056301e` feat(blocking): block third-party requests per site, with a video preset
- `4d4eaa51` docs(roadmap): record C26 and C36 as done, with the ways compared
