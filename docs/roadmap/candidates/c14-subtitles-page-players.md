# C14: subtitles from page players

Area: Video. Row C14 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 (`78b184b2`)
([`2026-12-18-frame-player-captions-and-skip.md`](../done/2026-12-18-frame-player-captions-and-skip.md)).
It came in four steps:

1. 2026-11-09: cues WebKit has loaded for a video's text tracks (a
   `blob:` track file included) are shown in the native player
   ([`2026-11-09-playback-hardening.md`](../done/2026-11-09-playback-hardening.md)).
2. 2026-12-13: Full Screen Like an iPhone. A player that adds a `<track>`
   only on an iPhone adds it here, and the native player lists it
   ([engine.md](../../engine.md#video)).
3. 2026-12-16: subtitle files the page fetched. A file a player fetched
   and drew itself is offered, with no name of its own.
4. 2026-12-18: the players' own lists. JW Player, video.js and PlayerJS
   give every language in their list, with their names, also from a frame
   of another site.

## What the iPhone choice already covered

The ranking said to land Full Screen Like an iPhone first and build only
for the players it leaves out
([`2026-12-17-candidate-ranking.md`](../../research/2026-12-17-candidate-ranking.md)).
It covers a player that adds its `<track>` when the device looks like an
iPhone: the film site's embedded player adds one for the language it
shows, and its Turkish subtitles showed on the Apple TV on 2026-12-17.
Plyr gives the video a `<track>` per language on every device, so it
needed nothing.

What it left out: the languages a player does not show. JW Player,
video.js with its own text tracks, and PlayerJS fetch the file of the
language picked in the page and keep the rest of their list to themselves.
The fetched-file hook then gives that one file, unnamed. On the film site
the native player's Subtitles menu had Turkish only, though the film also
has English.

## Ways compared

| Way | Gives | Costs | Taken |
| --- | --- | --- | --- |
| Ask the player's API in the page's world (JW Player `getPlaylistItem().tracks`, `getCaptionsList()`, `getCurrentCaptions()`; video.js `textTracks()`), each call from a promise job | Every language, its name, which one shows; any frame, the player's own frame from another site included | A page can see its player's methods called; the API can change between versions | Yes, for JW Player and video.js |
| Read the setup object's text from the frame's inline scripts, in the bridge's world | Nothing runs in the page's world | Only a setup written inline; the object's syntax varies | Yes, for PlayerJS, whose player sits in a variable of the page's choosing and whose code is closed |
| PlayerJS's own `api("subtitles")`, or `{"api": "subtitles"}` by `postMessage` | The player's answer | Needs the page's variable name, or a message the page sees; the answer's form is not documented | No |
| Read the names in the player's caption menu (`.jw-settings-captions`) | Nothing in the page's world | Names without files | No |
| The fetched files alone (2026-12-16) | Any player that fetches | One language, no name | Kept as the fallback when no list is found |

Runner-up: reading JW Player's setup text the way PlayerJS's is read. It
keeps the page's world untouched, but JW setups often come from a JSON
file or a variable built in script, which the text does not hold.

Sources, read only, no code copied: JW Player's public API and setup
documentation (docs.jwplayer.com; the open web player source is CC
BY-NC-SA 3.0 and was not read for code); video.js's text track guide and
API reference (Apache 2.0); PlayerJS's API and subtitle documentation
(playerjs.com; closed source). The local test page carries small
stand-ins of each API shape, not the players.

## Left out

- A player whose list is in a file its script loads (PlayerJS), or in the
  video's own address (PlayerJS 22's `file:"…m3u8(subtitle:[…]…)"`).
- Players with other APIs (Clappr, Shaka's UI, a site's own player); the
  fetched-file hook still gives their shown file.
- The film site's own list was not read on the Apple TV (device
  checklist item 101).
