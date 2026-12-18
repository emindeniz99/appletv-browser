# Skip Sponsored Segments (SponsorBlock)

A YouTube video in the native player skips the parts SponsorBlock's
community marked: a sponsor read, self-promotion, a "like and subscribe"
reminder. A notice names what was skipped, and choosing it plays the part.
The roadmap entry asked for the native player and a lookup by a hash
prefix of the video id.

- **The lookup.** When the native player opens a YouTube video page's
  video, the browser sends `GET https://sponsor.ajay.app/api/skipSegments/<prefix>`
  with the first 4 hex digits of the SHA-256 of the video id, every
  category the app knows and `actionTypes=["skip"]`
  ([API docs](https://wiki.sponsor.ajay.app/w/API_Docs)). The answer lists
  every video in that bucket; the app keeps this video's skip segments of
  known categories with a length. A 404 means none. One lookup per video
  per run (`SponsorSegmentCache`), 8 s and 1 MB at most, only to that
  host; a failure is not asked again for 5 minutes, so an unreachable
  server costs one request per video. Pages that are not YouTube video
  pages send nothing.
- **What is skipped** (`SponsorSkipper`). Playback that reaches a segment
  of a kind that is on jumps to its end, through any segment that starts
  where it ends. A seek into a segment is the viewer's choice: it plays,
  and stays watched for the session. Nothing is skipped in a segment's
  last second. A segment that arrives while it plays (a slow lookup) is
  still skipped, since the player feeds the skipper from its first sample.
- **The notice and Undo.** "Skipped Sponsor. Undo" is the player's
  contextual action, the control Apple's Skip Intro uses, for 8 s.
  Choosing it goes back to the segment's start and plays it; it is not
  skipped again.
- **Settings.** Settings > General > Skip Sponsored Segments, and under
  it, while on, a switch per kind: Sponsor, Unpaid or Self Promotion,
  Interaction Reminder (on), Intermission or Intro, End Cards or Credits,
  Preview or Recap, Hook or Greetings, Filler Tangent, Non-Music Section
  (off). The phone's Settings page shows the same ten switches (the
  catalog's `sponsorBlock…` items; the kinds are dimmed while the switch
  is off), and backups carry them.
- **Credit.** The line under the switch, on the TV and the phone, ends
  with "Uses SponsorBlock data from https://sponsor.ajay.app, CC BY-NC-SA
  4.0", the short form SponsorBlock's
  [attribution template](https://gist.github.com/ajayyy/4b27dfc66e33941a45aeaadccb51de71)
  offers for a feature's description. `THIRD_PARTY_NOTICES.md` has the
  full form. The app has no licence screen; the switch's line is where a
  viewer meets the data.

## The default: on, with three kinds

| Choice | For | Against |
| --- | --- | --- |
| On, sponsor, self-promotion and interaction (chosen) | Works without a trip to Settings; the owner prefers friendly defaults to strict privacy. The hash prefix keeps the video id from the server. These three kinds interrupt a video; the others are part of it for many viewers | SponsorBlock learns the TV's IP address, that a YouTube video opened in the native player, and a bucket of about one video in 65,536 |
| Off until turned on | Nothing goes to a third party unless asked for | Few viewers find the switch; the feature would mostly go unused |
| On, sponsor only | The smallest change to what a viewer sees | Leaves the "subscribe" reminders and merch reads the extension's users skip most |
| On, every kind | Skips the most | Filler is, in SponsorBlock's own docs, "very aggressive"; intros and recaps are often wanted |

The prefix length: the docs allow 4 to 32 digits and suggest 5; the
browser extension sends 4. Four makes the bucket 16 times larger, so the
server learns less, and the answer stays small: on 2026-12-18 the bucket
`5f6b` with every category came to 52 KB in 0.2 s from the Mac, well under
the 1 MB cap.

## The licence

The database and API are CC BY-NC-SA 4.0
([sponsor.ajay.app/database](https://sponsor.ajay.app/database)). This app
may use it because:

- **NonCommercial.** The app is free and open source, with no ads, no
  purchases and no paid tier, and the data is used only to skip segments
  for the viewer. If the app were ever sold or carried ads, that would
  need SponsorBlock's permission, which the licence page says can be asked
  for.
- **Attribution.** The credit above, in the template's words.
- **ShareAlike.** It applies to adaptations of the data. The app ships no
  copy of the data and redistributes none; it asks for one video's
  segments while it plays and keeps them in memory for the run.

No SponsorBlock code is in the app. The extension is GPL-3.0 and the
server AGPL-3.0; the lookup and the skipping rules are written from the API
docs and from how the extension behaves for a viewer (skip on reach, undo,
leave a sought segment), not from its source.

## Checked

- `SponsorBlockTests` (13) in BrowserCore: the hash prefix of
  `dQw4w9WgXcQ` is `5f6b` and the lookup holds no id; the bucket answer
  filtered to the video, to skip actions, known kinds and real lengths;
  only YouTube video pages, and the test server only on its own host and
  port; skip on playback, at a start at 0 s, and for segments that arrive
  while one plays; a seek into a segment, while playing or paused, plays
  it; Undo; the last second; back-to-back segments in one jump; the cache
  and its 5-minute wait after a failure; the default kinds.
  `SettingsCatalogTests` holds the ten new keys and rows.
- In the tvOS 27.2 simulator, test page 57 with the stub API
  (`-WBTestSponsorBlock`): `PlaybackHardening.testSponsorSegmentIsSkippedAndCanBeUndone`
  (one lookup, to `/api/skipSegments/5f6b`; the skip from 8 s to 16 s;
  Select on the notice goes back to 8 s and the read then plays) and
  `testSponsorSegmentsOffAsksNothing`. XCUI does not list AVKit's
  contextual actions, so a screenshot from the test showed the notice
  focused at the bottom right. The first run had the read at 3 s, while
  the transport bar the player opens with still held Select; the stub's
  read now starts at 8 s.
- `mise run test`, `mise run test:scripts`, `mise run lint` and a Debug
  `build:sim`.

## What is left

- **YouTube's own player in the page.** YouTube's mobile site plays
  inline (engine.md, Video), and nothing is skipped there yet. It needs the
  page video's time read from the page world, a skip by setting
  `currentTime`, and a notice with Undo over the page (a toast cannot take
  focus today). The rules in `SponsorSkipper` apply as they are.
- **YouTube embeds** on other sites (`/embed/` in a frame): the page's
  address is not YouTube's, so nothing is asked.
- **The notice's width.** In the 27.2 simulator AVKit drew the contextual
  action with room for about 13 characters: "Skipped Spons…". Whether the
  focused button scrolls its title on the TV is device checklist 120a; if
  it does not, the title needs to shrink to the kind's name and the icon.
- The Apple TV and real YouTube videos: device checklist item 120.

Commits:

- `bbf7066c` feat(video): skip SponsorBlock segments of YouTube videos in the player
- the docs commit after it: docs(video): document Skip Sponsored Segments and its licence
