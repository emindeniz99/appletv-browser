# Audit: AdGuard Extra 1.1.41 to 1.1.44, 2027-01-01

AdGuard Extra is not in the app: Settings lists it and installs it from
AdGuard's server, and the install sheet says whether the file is the one
we reviewed ([`SOURCES.md`](../SOURCES.md)). The server has served 1.1.44
since 2026-12-22, so the sheet has said "Not the file we reviewed". This
audit asks the questions of the
[1.1.41 audit](2026-12-04-adguard-extra-1.1.41.md) again, with its scripts.

| What | Result |
| --- | --- |
| Metadata block, grants, `@connect` | The same but for `@version` |
| Hosts it asks | **New: Twitch's video hosts**, by the Twitch module, during an ad break |
| `eval`, `new Function`, string timers, `import()` | None of its own |
| Storage, cookies, messages to the app | The same |
| The 177,105 new bytes | The Twitch module; the bundled host list got smaller |

Verdict: **nothing hostile found, and not moved.** The reviewed file stays
1.1.41, so the install sheet goes on saying "Not the file we reviewed".
Two reasons: the new Twitch code can play a recording that a channel kept
back (below), which is the owner's choice to vouch for, and that code was
searched, not read line by line. To take it: put the hash and version below
in `CuratedUserscript` (`Browser/UI/UserscriptInstallView.swift`) and
`SOURCES.md`.

## The file

| Version | Last-Modified | Bytes | SHA-256 |
| --- | --- | --- | --- |
| 1.1.41 | 2026-11-19 | 923,929 | `28ed470a8031b04dc058092f05b5c0dd038b23e2240ac17214c1b00dfd9b69e7` |
| 1.1.44 | 2026-12-22 | 1,101,034 | `888704d460c6f2c5f806c269192bf86dfc01a6280a1994802ae733f472760a9e` |

Nothing in it ran. All 79 string arrays decoded and no call was left over.
231 top-level statements equal those of 1.1.41. What differs is the Twitch
module and tinyShield.

## Twitch: plays the recording during ads

1.1.41 blocked Twitch's ads by asking for the stream again as another
player. 1.1.44 can also fill an ad break with the same moment of the
stream's recording.

- It asks `gql.twitch.tv` for the channel's current recording and a token
  for it, then reads the playlist from `usher.ttvnw.net` and the video from
  the address in it. These requests carry no cookies
  (`credentials: "omit"`) and no sign-in. The viewer's own Twitch token
  goes only to `gql.twitch.tv`, as in 1.1.41.
- **When the channel has published no recording** it works out where
  Twitch keeps it: a folder name made from the channel, the broadcast's
  number and its start time, tried on a fixed list of Twitch's
  `*.cloudfront.net` hosts, at most 48 tries a broadcast
  (`LiveRecordingFallback`, on). So during an ad break it can play a
  recording the channel chose not to offer.
- **The same happens when the recording is restricted.** When Twitch's
  token says so (`forbidden`, or limited qualities, which is how a
  subscribers-only recording looks), the code gives up on the official
  address and then tries the worked-out one. Found by reading
  `resolveArchive`; not run.
- On a recording's own page (`/videos/<number>`) it asks for the playlist
  as another player type to get one without ads. There a check for
  "subscribers only" does stop it.
- The module, its worker and the page have 14 more `postMessage` calls
  between them.

For a viewer this means a few dozen more requests to Twitch's own hosts.
No other company's host is asked.

## tinyShield

5.1.4 replaces 4.0.4: one regular expression fixed, and the host list went
from 15,581 names to 10,035, now with wildcards for the last part of a
name, and the code that matches them.

## What could not be read

- About 5,000 lines of the Twitch module (printed) are new. They were
  searched for requests, storage, messages, workers and code from strings,
  and each hit was read with the code around it.
- The decoding is static, as last time, and nothing ran in a browser, the
  simulator or the TV. Twitch was not opened, so that the ads go away is
  AdGuard's claim.
- AdGuard's own code still has no licence, so the app still does not ship
  the file.
