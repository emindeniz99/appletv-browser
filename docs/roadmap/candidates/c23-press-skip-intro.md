# C23: press a site's own Skip Intro

Area: Video. Row C23 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-11-15 as rows of the page menu, for the site's own frames
([`2026-11-15-video-site-pack.md`](../done/2026-11-15-video-site-pack.md)).
Done on 2026-12-18 for a player in another site's frame (`7192707c`)
([`2026-12-18-frame-player-captions-and-skip.md`](../done/2026-12-18-frame-player-captions-and-skip.md)).

## Which frame from another site counts

A film site embeds its player from another site, so the controls sit in a
frame from another site, where an ad's creative also runs with its own
"Skip" that opens the ad.

| Rule | Keeps out | Lets in | Taken |
| --- | --- | --- | --- |
| The frame holds a film's player: a video with a source over at least 40% of the frame, no ad name on it, in a frame at least 400 by 225 on the page; from it Skip Intro, Skip Recap and Next Episode, never Skip Ad | A creative's small frame (300 by 250, 728 by 90), an ad named as one, every Skip Ad | A large ad frame with a video and a button named Skip Intro or Next Episode | Yes |
| The frame reported media to the tab (`mediaFrames`) | Frames without media | Every video ad's frame | No |
| The frame Play Video would play (`pickFramedVideo`) | Every frame but one | The same; costs a video read per scan, and a pre-roll in its own frame wins while it plays | Runner-up |
| Press through the player's own API (JW Player's `next()`) | Anything not the player | Only players with such a call; Skip Intro has none | No |

The press is the click Select sends at the control's middle. Trusted
Clicks (on by default) lets WebKit enter the frame and click as the user;
with it off the click script runs in that frame. Both count as the user's
click for pop-ups, redirects and the native player, as before.
