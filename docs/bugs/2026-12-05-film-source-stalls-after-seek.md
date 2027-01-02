# The film site's source B stops after a long seek in the native player

Status: closed

Closed on 2027-01-02 ([why](#closed-2027-01-02)): the stream that froze is
gone, its shape does not freeze from our own server, and a player that
freezes now opens again by itself. The cause was never found.

Found by device checklist 83d on the owner's Apple TV (tvOS 27.2.1, build
`6702a985`, v0.2.0, 2026-12-05), in a private tab in Guest. Seeks came from
the phone remote's media commands (`skip`, `seek`), which call the native
player's own skip and `AVPlayer.seek`; no Siri Remote press was made.

## What happened

The film site's source B opens in the native player and plays (first
picture after 1710 ms through the browser's loader, 1157 ms with Check
Video Streams off). Skips of 600 s forward and 300 s back work. Then a
seek far ahead, or sometimes the skip back itself, leaves the player
frozen: the picture stays on one frame, the position does not move,
play and pause change the rate but not the time, and later seeks do
nothing. Closing the player and opening it again resumes.

- Check Video Streams on: the seek to 3000 s froze at 336 s. After closing
  and opening the player again, the same seek froze at 348 s. On a third
  open the same seek worked (3000 s, then 3008 s 8 s later).
- Check Video Streams off (`-settings.checkVideoStreams NO`, log `loaded
  by AVFoundation`): after the skip back the player stayed at 627 s, the
  seek to 3000 s and a later one to 1000 s did nothing, and two
  screenshots 6 s apart were identical.

It happens with the setting off too, so this is not a loader bug in the
sense of checklist 83 ("plays only with it off"). Source A (a master named
`.txt`, no I-frame playlist seen) and YouTube did the same seeks without a
stall, both ways.

## The stream

An `.urlset` stream: a master `.m3u8` with one AUDIO playlist
(`index-f1-a1.m3u8`), two video renditions (`index-f1-v1-a2.m3u8`,
`index-f2-v1-a2.m3u8`, 10 s `.ts` segments) and an I-frame playlist
(`iframes-f1-v1-a2.m3u8`, `#EXT-X-I-FRAMES-ONLY`, 5 s entries, each a
`#EXT-X-BYTERANGE` inside one of the rendition's segments).

## What the loader's trace showed (setting on, `-WBMediaAddressLog YES`)

The loader hands every segment to AVFoundation as a redirect to its http
address (`PlaybackLoader.redirect`); AVFoundation fetches it itself. At
the first stall the trace has a segment of the I-frame rendition near the
target (`seg-456-f1-v1-a2.ts`), one more 9 s later, and then nothing: no
failure, no error log entry. After the player was opened again over the
stalled position, AVFoundation asked the loader for the same four I-frame
byte-range segments (`seg-1`, `seg-7`, `seg-33`, `seg-35` of
`f1-v1-a2`) about 55 times a second for 40 s, until the player was
closed. With the address log on, that loop filled both 128 KB diagnostics
files in about 20 s and pushed out every earlier line. With the setting
off the loader sees nothing, so whether AVFoundation loops the same way
there is not known.

## A stream of the same shape, in the simulator (2026-12-17)

Test page 1i (`/iframe-seek`) serves an hour of generated video in the
same layout: the same playlist and segment names, one AUDIO playlist,
two video renditions of 10 s `.ts` segments and an I-frame playlist of
720 `#EXT-X-BYTERANGE` entries, one every 5 s, each a range inside a
segment of the first rendition (for example `bytes=564-9775` of
`seg-33-f1-v1-a2.ts`). The test server counts every request by segment
and range.

Measured in a pool simulator (tvOS 27.2, Debug build, the local server
on the same Mac), each seek or skip sent from agent access as the TV's
were from the phone:

| Run | Seeks | Result |
|---|---|---|
| Check Video Streams on, address log on | 3 by hand, then 16 (+600, -300, to 3000, 1000, -600, 3300, 200, 2700, twice) | Every one played on from its target within 8 s. |
| Check Video Streams off | 8, the same | Every one played on. |
| On, segments answered 600 ms late (`?delay=600`) | 8 with an 8 s check, then 8 watched for a minute each, with the guard in | With the 8 s check, the first three had not moved yet. Watched for a minute, every one played on from its target within 12 s, and the guard logged nothing. |

With the check on, the loader answered the I-frame playlist and its
ranges with redirects, as for any segment, and AVFoundation fetched each
redirected range from the server itself, once. No segment and range was
asked for more than 12 times in a whole run of 19 seeks. Nothing looped, and the diagnostics log had no
failure or stall line.

So a redirected byte-range segment does not loop by itself. The device's
loop needs something this stream lacks: the site's server (its answers,
headers or timing), the network, or the TV's own AVFoundation. The film
site itself was opened in the simulator too: after a click on source B's
player, Play Video logged "No source the player can open", so its stream
was not tried there. That was Play Video clicking the wrong element of
JW Player
([`2026-12-18-play-video-clicks-the-icon-container.md`](2026-12-18-play-video-clicks-the-icon-container.md)),
and by then the site had moved source B to another stream: a `.txt`
master on one of source A's numbered media hosts, which the 1i page does
not copy.

## The guard

Whatever starts it, a loop like the device's now ends in the loader.
`PlaybackLoader` counts each address and range AVFoundation asks for
(`RequestRepeats` in BrowserCore). Past 10 requests for the same one in a
second it answers the repeats with an error instead of another redirect,
and leaves them out of the address log, until the requests stop for 2 s.
The first ten each second still go through, so a stream that only
re-reads a range now and then plays on. If AVFoundation fails the item
on the errors, the player's recovery ladder (`PlaybackRecovery`) reopens
it at its position, as closing and opening the player did on the TV; with
no loop to break in the simulator, that path is not seen yet. The
diagnostics log gets two lines per loop instead of thousands:

```
Native player loader: the same segment asked for more than 10 times in a second; refusing the repeats until it slows
Native player loader: the same segment was asked for 2200 times in 40 s; 1800 refused
```

`RequestRepeatsTests` replays the device's loop on one range, 55 requests
a second for 40 s: 400 answered, one start line, one count line. Normal playback, ranges of one segment and a second loop after a
pause are tested too.

## Open questions

- What makes AVFoundation loop on the TV. The next TV run (device
  checklist 95) shows whether the guard's lines appear and whether the
  player recovers by itself.
- Whether the freeze with Check Video Streams off, where the loader sees
  nothing, is the same loop inside AVFoundation. The guard cannot reach
  it.
- Whether Safari on a Mac or iPhone, or AVPlayer with no resource loader,
  stalls on the same stream.

## On the TV again, 2026-12-22

Main `70ccaf23` plus the mute flag, tvOS 27.2.1, a private tab, seeks sent as
the phone's commands (+600, -300, then 3000, 1000 and 3300 s), device
checklist 95:

| Stream | Check Video Streams | Seeks that played on |
|---|---|---|
| Test page 1i (this bug's old shape) | on | 5 of 5 |
| Source B | on, address log on | 15 of 15 |
| Source B | off (`loaded by AVFoundation`) | 5 of 5 |

No freeze, no `the same segment` line, no failure line. Source B is not the
stream that froze: since 2026-12-18 it is a `.txt` master whose segments sit
on five hosts, with no `.urlset`. The old shape does not freeze on the TV
from our own server either, so what froze was that stream on its own server,
and it is gone. Nothing is left to measure here unless a freeze comes back;
the guard and the stall watchdog stay.

## Closed, 2027-01-02

Read again against the three open questions:

- What made AVFoundation loop cannot be measured any more. Our copy of the
  stream's shape played on after every seek, in the simulator and on the TV,
  so what froze needed that stream on its own server, and the site has used
  another one since 2026-12-18.
- The same goes for the freeze with Check Video Streams off, and for a
  comparison with Safari: there is no stream left that freezes.

What a viewer had to do by hand then, close the player and open it again,
the player does now. `PlaybackWatchdog` sees a clock that stands still for
20 s while the film should play, and the recovery ladder opens the stream
again at its place (built on 2026-12-13, after this freeze,
[research](../research/2026-12-13-player-error-recovery.md)). It reads the
clock, not the loader, so it covers the freeze with the setting off too. That
path ran on test pages in the simulator, never on a freeze of this kind.

If it comes back, the log says so: a `the same segment` line, or the
recovery's own lines. Open a new note then, with that stream.
