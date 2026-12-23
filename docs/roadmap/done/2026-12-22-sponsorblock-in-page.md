# Skip Sponsored Segments in the page's own player and in embeds

Until now only the native player skipped what SponsorBlock marks
([`2026-12-18-sponsorblock.md`](2026-12-18-sponsorblock.md)). YouTube's
own player, in its page or in an embed on another site, now skips the same
parts by the same rules. A toast says "Skipped: Sponsor" and that Undo Skip
is in the toolbar, where it stays for 30 s.

- `SponsorSkipper`, the lookup, its cache and the five-minute wait after a
  failure are unchanged. `PageSponsorSkipper` (BrowserCore) stands in front
  of them and decides whether a time sample is the video at all.
- `PageSponsorSkips` (one per tab) connects a frame's samples, the lookup
  and the seek. How it works: [`engine.md`](../../engine.md#video).
- The setting is the same switch and kinds. Private tabs send the same
  request, as in the native player.
- `/embed/videoseries` and `/embed/live_stream` have the length of a video
  id and were read as one; `YouTubeLink` now says they name no video, so
  Open in YouTube no longer offers a video that does not exist there.

## How the page's time is read and set

| Choice | For | Against |
| --- | --- | --- |
| The media state script posts `timeupdate`, in the browser's world, only in YouTube's frames (chosen) | The page sees no name, listener or handler; the script already runs in every frame and already seeks for Siri; the frame says its own address, so an embed works as the page does | About four messages a second while a YouTube video plays |
| The app asks each frame for the time on a timer | No new listener | A round trip per question, also while paused; late by up to the interval on top |
| YouTube's own player object (`getVideoData`, `seekTo`) | Knows the id and the ads exactly | It is in the page's world: the browser would leave a trace there ([`privacy.md`](../../privacy.md)) and break when YouTube renames it |
| YouTube's `postMessage` API for embeds | Documented | Works only with `enablejsapi=1`, and the embedding page hears the messages |

The SponsorBlock extension also works on the `<video>` element from an
isolated world. That was read from its behaviour and documentation; no
code of it (GPL-3.0) is here.

## Ads and the wrong video

One `<video>` plays the ads, the video and, on YouTube's site, the next
video. Two signs are used together:

- YouTube's player has the class `ad-showing` or `ad-interrupting` while an
  ad plays. `PageFunctions.looksLikeAdVideo` was not used: it takes any
  `ad` word for an ad, and a player that keeps a word such as `ad-created`
  after its ad would then never be skipped in.
- SponsorBlock's answer says how long the video was when a segment was
  marked (`videoDuration`, 0 when unknown). A source of another length is
  not that video. This also covers the moment when the address is already
  the next video's, and an ad YouTube does not mark.

A sample that fails either is dropped with its time. When in doubt nothing
is skipped: a missed skip costs a sponsor read, a wrong one cuts a part
nobody marked.

## Where Undo is

On a page every press may be the page's: Select clicks, the arrows move
the highlight, Back goes back, and tvOS gives Play/Pause to the playing
media before the app sees it.

| Choice | For | Against |
| --- | --- | --- |
| Toast, with Undo Skip in the toolbar's offer slot and the page menu (chosen) | Takes no focus and no press; both places already hold what a page offers for a few seconds (Skip Intro); reachable on the TV while media plays (Play/Pause twice) and from the phone | Two or three presses more than the native player |
| A notice that takes focus for 8 s, as in the native player | One press | The next Select, arrow or Back, meant for the page, goes to the notice. In the native player Select has nothing else to do then |
| A notice the pointer can click | One press once the pointer is there | It covers part of the page, so a click meant for what is under it is lost; no way to it in smart focus |
| Play/Pause means Undo while the toast shows | One press | A viewer who pauses gets a jump instead; on the TV the press goes to the media, not to the app |
| Back means Undo while the toast shows | One press | Back is how a viewer leaves the page or the full screen |

The offer lasts 30 s, not the native player's 8: it holds no press, and
getting there takes a few. While an ad plays there is no offer.

## Checked

- `PageSponsorSkipperTests` (11) in BrowserCore: one lookup, and none for
  an embed that only sits in the page; a seek into a part; an ad, marked
  or known by its length, that is neither skipped in nor shifts the time;
  the next video's address over the last one's picture; Undo; samples on
  their way while a skip lands; which frames are asked. With the suites
  the change touches: 62 tests.
- In the tvOS 27.2 simulator, test page 59 with the stub API
  (`PlaybackHardening`): the page's player with an ad first, an embed in a
  frame from another origin, Undo Skip in both, and the switch off. The
  page and the site around the embed found no name, message or request.
- `PageIsolationTests`: 24 of 25 passed in one run. In
  `testTwoSitesFindNoNameOfAPageWorldScript` the install sheet stayed open
  after a press; run again by itself it passed.
- One real video by hand, in a private tab and without signing in: in a
  `youtube-nocookie.com` embed and on m.youtube.com playback jumped from
  66 s to 125 s, and in the embed Undo Skip went back. YouTube asked for no
  consent. In the bucket used, 55 of 58 segments had a `videoDuration`.

Changed on 2026-12-23: a part that runs to the video's end now waits for
Undo Skip, and parts marked in another cut are left out in both players
([bug](../../bugs/2026-12-22-sponsor-skip-to-the-end-has-no-undo.md)).

## What is left

- An ad and a change of video on the real site were not seen: both rest on
  the unit tests, and the ad on the test page. The Apple TV is not tried.
  Device checklist item 122.
- Ads YouTube stitches into the video itself would change its length, so
  nothing would be skipped then.

Commits:

- `f22d8120` feat(video): skip sponsored segments in the page's own player
- `9d68c016` test(video): read the ad's own seek and the log after launch
- `4fe02b8e` fix(video): read no video id from a YouTube playlist or live embed
- the docs commit after them
