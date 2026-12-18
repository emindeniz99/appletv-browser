# Why a video stays with the site, and Play Stream Address (C22)

In the page's own full screen, a video the native player could not take
stayed with the site's player without a word. And a stream address
found elsewhere had no way to the TV's player. The designs compared are
in [`c22-say-why-video-site.md`](../candidates/c22-say-why-video-site.md).

- One set of reasons (`VideoReason` in BrowserCore): format and network,
  which Can't Play This Video says, and protected, only inside the page,
  no source, another site's frame and a clip under a minute, for a video
  that stays with the site. The app says each one sentence the same way
  everywhere (`VideoReason+Text.swift`).
- In the page's full screen, a toast says why the native player did not
  open: on the page's full-screen request, and on a start that stays in
  the page (no source, or a clip under a minute). Play Video's enlarged
  video names the reason above "Playing in the page. Press Back to
  return." A video playing in the page outside full screen gets no line,
  as before.
- The phone's Media tab has Play Stream Address: a field and Play in the
  TV's Player, on with an http or https address. The TV plays it as if
  the page on screen had `<video src>` with it (Referer, cookies, Check
  Video Streams' loader); an address it would not open is refused with
  `stream-invalid`, and with the player open or something over the
  browser the phone hears `busy`.

## Checked

- `VideoReasonTests` (4) in BrowserCore: a playable video and a `blob:`
  one with a captured stream have no reason; a protected video is
  protected with or without a stream; a `blob:` video with nothing
  captured is page-only, no source is no source; only a short clip of
  the starts that stay gets a line.
- `CommandStateTests.parsesStreamAddress` and
  `RemoteServerTests.streamAddress` in BrowserRemote: only an http or
  https address with a host parses; anything else gets `stream-invalid`
  and never reaches the app.
- `mise run e2e:quick` in the tvOS 27.2 simulator, new checks: a
  `javascript:` address gets `stream-invalid`; the test clip's address
  opens in the TV's player, every request for it carries the page on
  screen as its Referer, and Back closes it.
- `mise run lint` and a Debug `build:sim`.

Not checked: the toast on the TV, over a real protected player
([device checklist](../../device-checklist.md) item 98).

Commits:

- `21f537cb` feat(video): say why a video stays with the site's player
- `0bec7c04` feat(remote): play a stream address from the phone
