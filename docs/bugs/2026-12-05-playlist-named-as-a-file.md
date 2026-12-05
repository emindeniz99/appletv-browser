# A playlist whose address is not named .m3u8 fails with Check Video Streams on

Status: fixed (20e67636)

A film site's HLS stream failed in the native player since the stream
loader (Settings > Advanced > Check Video Streams, on by default;
[`2026-12-04-playlist-file-addresses.md`](2026-12-04-playlist-file-addresses.md)):
Can't Play This Video, AVFoundationErrorDomain -11828 "Cannot Open",
underlying NSOSStatusErrorDomain -12847. With the setting off it played.
Seen on the owner's Apple TV, tvOS 27.2.1, build `e1e80cf1`.

## The stream

- The video's address: `https://cdn.example/hls/<name>.mp4/txt/master.txt?s=<token>&o=255`,
  served as `application/vnd.apple.mpegurl` (206 to a Range request, 200
  to a whole one). A master: two `#EXT-X-MEDIA` AUDIO playlists
  (`URI="sublist_aud1.txt"`, `"sublist_aud2.txt"`) and one variant,
  `sublist_2.txt`.
- The media playlists (`.txt`, the same type) list absolute segment
  addresses on another host ending in `.jpg`, MPEG-TS bytes under an
  image's name.

## The trace

With `-WBMediaAddressLog YES` (the loader logs every address it handles,
[`testing.md`](../testing.md)): AVFoundation asked for the video's address
twice, the loader answered the rewritten master (its URIs absolute
`wbmedia-playlist-https://…/sublist_aud1.txt` addresses, the master's
query rightly dropped from them), and the item failed. AVFoundation never
asked for a `wbmedia-playlist-` address: it gave up on the master itself.

## The cause

AVFoundation decides how to read an asset's own address when the asset is
made, from the address's extension or `AVURLAssetOverrideMIMETypeKey`,
and the type a resource loader answers with afterwards does not change
it. Under any name but `.m3u8` it reads the address as a file: it asks the
loader for 2 bytes, then the rest, and fails on a playlist with -11828
(-11829 under `.mp4`). The loader had removed the override, saying "the
type is the loader's to tell", which held for everything except this.

Measured on macOS 27.2 with the loader's own rewrite
([`research/2026-12-05-playlist-root-type.md`](../research/2026-12-05-playlist-root-type.md)):
only the root's name matters. A root named `.txt`, `.php`, `.mp4` or with
no extension fails; the same root named `.m3u8` plays whatever the
playlists it lists are named. The query string, the AUDIO groups and the
`.jpg` segments play no part. Answering the root as `public.m3u-playlist`,
`com.apple.m3u8-playlist` or `application/vnd.apple.mpegurl`, without byte
ranges, or with a redirect to an address ending in `.m3u8`, all fail.
The override on the loader's asset plays every one of them.

The 2026-12-04 tests did not catch it: every stream they play through the
loader has a master named `.m3u8`, and the `.mp4`-named master
(`testDisguisedPlaylistIsChecked`) only checks that no file is read, not
that the stream plays.

## The fix (20e67636)

The loader reads the video's address before the asset is made
(`PlaybackLoader.prepare`, called by the browser before it opens the
player), the read it made on AVFoundation's first request before, now
kept for that request. When the address holds a playlist (named `.m3u8`
or `.m3u`, served with an HLS type, or opening with `#EXTM3U`),
`makeAsset` sets `AVURLAssetOverrideMIMETypeKey` to the HLS type on the
loader's asset. Every address still goes through the loader and the
rewrite: the override only tells AVFoundation to read the loader's answer
as a playlist, and the loader answers a playlist only rewritten.

Opening the player now waits for that read (one round trip, 1 KB) for an
address not named `.m3u8`; it used to happen right after, on
AVFoundation's first request, so the time to the first picture is the
same.

## Tests

`PlaybackHardening` (UI, tvOS 27.2 simulator), against the test server's
`/playlist-schemes?kind=named-<name>` (test page 1p): the site's shape,
with the test video split into a picture stream and a sound stream.

- `testPlaylistNamedAsATextFilePlays`: the `.txt` stream plays through the
  loader; both streams' segments are requested and the time handed back
  has moved. Before the fix it failed: the master was fetched and nothing
  it lists.
- `testPlaylistNamedAsATextFilePlaysWithTheSettingOff`: the same with the
  setting off.
- `testPlaylistUnderAnyNamePlays`: the class, a master with no extension,
  `master.php?id=7` and `master.mp4`.

The other playlist tests in `PlaybackHardening` (each kind of
`/playlist-schemes` but `mixed`, the Check Video Streams switch, and both
redirect tests) passed with the fix, except
`testProgressiveVideoStartsInItsMiddle`, which fails as often without it
([`2026-12-05-progressive-middle-test-flake.md`](2026-12-05-progressive-middle-test-flake.md)).

## Left for the TV

The owner's Apple TV: the film site's stream with the setting on, and
device checklist 83 as before.

## On the Apple TV (2026-12-05)

Build `a32c8dad` (this branch with main merged in), tvOS 27.2.1, Check
Video Streams on: the film site's stream, whose master is named `.txt`,
opened in the native player from the page's own play button and logged
`Native player: first picture after 1595 ms, loaded through the browser`.
Before the fix the same press logged `-11828 Cannot Open`.
