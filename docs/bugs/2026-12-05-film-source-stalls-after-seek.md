# The film site's source B stops after a long seek in the native player

Status: open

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

## Open questions

- Whether the I-frame playlist is the cause: a seek far ahead makes
  AVFoundation read I-frames first. A test stream with an I-frame
  playlist of byte ranges (test page 1p has none) would show whether a
  redirected byte-range segment loops through the loader.
- Whether Safari on a Mac or iPhone, or AVPlayer with no resource loader,
  stalls on the same stream.
- Whether the request loop needs a guard in the loader (the same segment
  asked for many times a second) regardless of the cause.
