# A YouTube playlist embed was read as a video

Status: fixed (4fe02b8e)

Found in the code on 2026-12-22, while Skip Sponsored Segments was
extended to embeds. Nobody hit it.

`/embed/videoseries?list=…` (a playlist) and
`/embed/live_stream?channel=…` (a channel's live stream) are words of 11
letters, the length of a video id, and `YouTubeLink.videoID` checks only
the length and the letters. On such a page Open in YouTube offered
`youtube://www.youtube.com/watch?v=videoseries`, and the native player
asked SponsorBlock for that id's bucket.

`YouTubeLink` now takes neither word for an id after `/embed/`.
`AppLinksTests.youtubePages` holds both addresses.
