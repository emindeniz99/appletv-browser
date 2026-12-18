# Captured streams and the app's memory in the diagnostics log (C48)

A report of a video that would not open said what the browser tried, not
what the page had loaded, and a report of the app ending said nothing
about its memory. The choice between log lines and a live figure on
screen is in
[`c48-diagnostics-extras.md`](../candidates/c48-diagnostics-extras.md).

- Each time the native player is asked for (Play Video, the page's full
  screen, a started video, the phone), a `video` line gives the trigger,
  the app's memory footprint in MB and the tab's newest three captured
  streams: `Native player asked (userRequest); app memory 312 MB.
  Captured streams: 4, newest first manifest https://cdn.example/hls/…/master.m3u8, …`.
- A started video that stays in the page with no source gets the same
  streams.
- The memory warning line names the footprint.
- A stream is written as scheme, host and path, with every path segment
  that could be a token written as "…" (`DiagnosticsLog.stream`); never
  the query. A private tab's streams are "(private tab)". Each address is
  one word the phone's reader finds, so another profile's phone sees
  `(another profile)` in its place.
- `StreamCapture.recent(_:)` gives the newest captured streams, newest
  first, for C20.
- Send Feedback's bug form and `privacy.md` say the log names the video
  streams pages loaded, as it names the pages.

## Checked

- `DiagnosticsLogTests` (4 new) in BrowserCore: a stream keeps its host
  and short segments and loses its query, a 43-character token segment, a
  film's long file name and in-path parameters; the line names the newest
  three, newest first; a private tab's line names none; another profile's
  phone gets every address replaced.
- `mise run lint` and a Debug `build:sim`.

Not checked: the TV itself (the lines read the same there).

Commits:

- `577e0faf` feat(video): log captured streams and the app's memory
