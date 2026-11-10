# A subtitle file from the phone

Asked for by the owner on 2026-11-10 (ROADMAP step 11, item 3: "the phone
does what the remote can't"); branch `feat/phone-subtitle-file`. VLC and
Infuse let another device send an `.srt` to the video on the TV; here the
owner picks one in the iPhone's Files. Described in
[`engine.md`](../../engine.md#video) ("A subtitle file from the phone"),
[`remote.md`](../../remote.md#subtitles-from-the-phone) and
[`storage.md`](../../storage.md#the-store-in-caches).

- The phone remote's Media mode has Add Subtitles… while a video plays.
  It sends the file's bytes (not its text) as base64 in parts, at most
  2 MB, and shows the result: the track added with its cue count, or why
  the TV refused it. Then the file's name, a switch, the player's Subtitle
  Delay with the TV menu's steps (minus, the delay with a tap to reset,
  plus) and Remove.
- The TV reads the encoding (`SubtitleText`: a byte order mark for UTF-8
  and UTF-16, valid UTF-8, else Windows-1254 or Windows-1252 by the six
  letters where they differ) and the format by the content
  (`SubtitleFile`: SubRip read loosely, WebVTT by the existing parser,
  and SubStation `.ass`/`.ssa`, which took about 60 lines). The cues
  become the native player's own track under the file's name, shown at
  once, and Subtitle Delay applies to it.
- The file is remembered for its video under `PlaybackResume.key`, in the
  profile's store (`SubtitleFileRecord`, the newest 20 and 8 MB in all)
  or, for private tabs and Guest, in memory. Played again, the video
  brings it back. Clear History, Clear History On Exit and the Library's
  history deletes take it with the positions. It is not in a backup: the
  Video section carries a few numbers per video, and a subtitle file is
  the content itself, up to 2 MB.
- The site's own player gets no file: a `<track>` shows only where the
  site's player draws the video's tracks, which many do not, so the TV
  shows a toast suggesting Play Video and the phone hears
  `subtitles-no-player`.
- A session locked to a PIN, and every phone while the profile waits for
  its PIN, get `locked`, as for the other commands.

Checked: BrowserCore `SubtitleTextTests`, `SubRipTests`,
`SubtitleFileFormatTests` and `SubtitleFileMemoryTests` (byte fixtures of
UTF-8 with and without a mark, UTF-16 both ways, Windows-1254 and
Windows-1252; CRLF, a mark, numbering, tags and `{\an8}`, overlapping
cues, hours past 99, loose blocks), BrowserStore `SubtitleFileStoreTests`
(per video, the newest 20, the 8 MB cap, Clear History, the Library's
three deletes, reopening the file), BrowserRemote `SubtitleCommandTests`
and `SubtitleStateTests` (the messages and their refusals, the locks, the
limit held to BrowserCore's, no file name over a private tab) and
`PanelStringsTests`, and `mise run test` in full. In the tvOS 27.2
simulator, `e2e-secure.mts` (127 of 127, with the new
`e2e-subtitles.mts`) sent a UTF-8 and a Windows-1254 SubRip file from the
panel to the player on the test server's `/subtitle-file` and read each
line back off the TV's screen at the second the player stopped on, with
the delay, the switch, the file coming back on a second play and Remove
([`engine.md`](../../engine.md#video) has the lines seen). Not seen on the
Apple TV or a real iPhone: picking from Files, the Home Screen copy and a
real film's file are device checklist 17d. The check found that the
phone's seek lands on the key frame before
([`2026-11-10-phone-seek-keyframe.md`](../../bugs/2026-11-10-phone-seek-keyframe.md),
open).

Commits: `017760c` (BrowserCore and the store), `a0e0887` (the remote, the panel and the player), `9f7683f` (the e2e check and the test page), and the docs commit after them.
