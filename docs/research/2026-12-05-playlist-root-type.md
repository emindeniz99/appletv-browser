# How AVFoundation decides that a loader's address holds a playlist

Measured on macOS 27.2, 2026-12-05, for
[`bugs/2026-12-05-playlist-named-as-a-file.md`](../bugs/2026-12-05-playlist-named-as-a-file.md):
a film site's HLS stream fails in the native player with Check Video
Streams on (AVFoundationErrorDomain -11828 "Cannot Open", underlying
NSOSStatusErrorDomain -12847) and plays with it off.

## The probe

[`2026-12-05-playlist-root-type-probe/`](2026-12-05-playlist-root-type-probe/):
a command-line tool that loads a stream as `PlaybackLoader` does, with
the app's own `PlaylistRewrite.swift` compiled in (every playlist fetched,
rewritten and answered with the type `public.m3u-playlist`; segments
answered with a redirect), and a server with the site's shape: a master
with two `#EXT-X-MEDIA` AUDIO playlists and one variant, every playlist
served as `application/vnd.apple.mpegurl`, segments on another host under
`.jpg` names holding MPEG-TS bytes, served as `image/jpeg`. `run.sh` runs
the matrix below. "Played" means the item reached 3 s within 12 s.

## Results

The video's own address (the root) and the names of the playlists it
lists, varied apart:

| Root's name | Names it lists | Result |
| --- | --- | --- |
| `master.txt?s=…&o=255` | `.txt` | fails, -11828 / -12847 |
| `master.m3u8?s=…&o=255` | `.m3u8` | plays |
| `master.txt?s=…` | `.m3u8` | fails, -11828 / -12847 |
| `master.m3u8?s=…` | `.txt` | plays |
| `master` (no extension) | `.m3u8` | fails, -11828 / -12847 |
| `master.m3u8` | none, `.php?x=y`, `.mp4` | plays |
| `master.mp4` | `.mp4` | fails, -11829 / -12848 |
| `master.txt`, no AUDIO groups | `.m3u8` | fails, -11828 / -12847 |
| `master.txt?s=…&o=255`, AVFoundation loading it itself with the HLS type as override (the setting off) | `.txt` | plays |

When the root's name is not `.m3u8`, AVFoundation asks the loader for
2 bytes with a content information request, then for the whole body
without one, and fails without asking for anything the master lists. With
a `.m3u8` root it asks for the whole body at once, then for the audio and
video playlists, whatever their names.

So the root's name decides; the names inside the playlist do not, nor do
the query string, the AUDIO groups, or the `.jpg` segment names. A
playlist's entries are playlists by their place in the master, while the
root has nothing but its name.

What the loader can change for a root named `.txt`:

| Change | Result |
| --- | --- |
| `isByteRangeAccessSupported` false in the answer | fails, the same |
| content type `com.apple.m3u8-playlist` | fails, the same |
| content type `application/vnd.apple.mpegurl` | fails, the same |
| answer the root with a redirect to a loader address ending in `.m3u8` | fails, NSURLErrorDomain -1002: AVFoundation does not ask the loader for a custom-scheme redirect target |
| `AVURLAssetOverrideMIMETypeKey` = `application/vnd.apple.mpegurl` on the loader's asset | plays |

With the override, a root named `master` (no extension),
`master.php?x=y` and `master.mp4` plays too.

The type AVFoundation reads a root as is fixed when the asset is made, by
the address's extension or the override. The content information the
loader answers with afterwards does not change it.

## Ways to fix it, compared

1. **The loader reads the root before the asset is made and sets the
   override when it holds a playlist.** The read is the one the loader
   already made on the root's first request (`classify`), moved earlier
   and kept, so the player makes no extra request. Covers every name.
   Chosen.
2. **A loader address ending in `.m3u8` for the root**, with
   `MediaLoaderAddress.original(of:)` taking the suffix off again. It
   needs the same read before the asset is made (an MP4 under `.m3u8`
   would be read as a playlist and fail), and adds an address encoding to
   get right. Runner-up: no better than 1, and more code.
3. **The browser's own first look (`PlaylistSniff`, used with the
   setting off) for both settings**, keeping the override when it found
   a playlist. Two requests for the same bytes (the look, then the
   loader's), and `.mp4` addresses are never looked at, so a playlist
   behind `.mp4` would still fail.
4. **An `.m3u8` name for every playlist address inside a playlist**, the
   first guess before measuring. Changes nothing: those load whatever
   their name.
