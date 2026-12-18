# Video Streams, a chooser of the page's streams (C20)

On a page that loads an ad before the film, Play Video plays the stream
the page loaded last, which can be the ad, and nothing let the viewer
pick the film. The designs compared are in
[`c20-video-started-prompt-stream.md`](../candidates/c20-video-started-prompt-stream.md);
the "a video started" prompt half of C20 is dropped.

- Video Streams lists the streams the page loaded in one system sheet:
  live first, then longest first, then those whose length did not come
  in time. A clip of a minute or less is left out unless it plays now,
  by When You Start a Video's pre-roll length. A row reads
  "1:30:00 · 720p · host", with "Playing now" on the stream the player
  plays; it never shows an address's path or query.
- The browser reads each stream's length and size only when the sheet
  opens, through Check Video Streams' loader with the player's Referer,
  cookies and agent (`StreamProbe`): at most 12 streams, 4 s in all.
  A master playlist and its variants and audio make one row, by host and
  length.
- The page menu offers it above Zoom while the page loaded two streams
  the player can open. The native player's transport bar has a Video
  Streams button while the page loaded one besides the stream playing.
- A pick from the page plays in the native player as Play Video would,
  with the page video's title and subtitles. A pick in the player closes
  it without handing its time back to the page and opens the next one on
  the stream picked, at the place it stopped before or at its start.

## Checked

- `StreamChooserTests` (11) and `PageOffersTests.order` in BrowserCore:
  the film above the trailer and no pre-roll on a page whose own pick is
  the pre-roll; the one-minute boundary; the stream playing stays listed
  and marked; one row per master and its variants, another host's copy
  apart; live first and unread last; candidates newest first, once each,
  no DASH, at most 12; when the chooser is offered; the host alone; size
  names by width.
- `PlaybackHardening.testVideoStreamsFromThePageMenuPlaysTheFilm` and
  `testVideoStreamsInThePlayerSwitchesToTheFilm` on test page
  `/stream-choice` (3d) in the tvOS 27.2 simulator.
- `mise run lint` and a Debug `build:sim`.

Not checked: the sheet on the TV, and the film site's own pre-roll
([device checklist](../../device-checklist.md) item 100). The phone's
press on the sheet's rows was not run in e2e.

Commits:

- `f17f6a76` feat(video): choose the film among the streams a page loaded
- `008cdb4f` docs(device): add a Video Streams checklist item
