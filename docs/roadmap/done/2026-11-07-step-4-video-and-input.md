# Step 4, video and input

Step 4, video and input (details in [`engine.md`](../../engine.md#video)):
page videos play in AVPlayerViewController from the page's full-screen
button, Play Video, or a held Play/Pause, start at the page's time and
hand the time back, with the page's Referer and cookies only on its own
site (`024e93e`); WebVTT subtitles over the native player with a track
menu in the transport bar (`49b3a5b`); Send Enter in the menu, and sign-in
detection for fields that are `position: fixed` (`01eeb28`); a clearer
toast for videos without a source (`57a7751`). Remote input stays on
UIKit presses, touches and gesture recognizers, with no `sendEvent:`
swizzling. Media Source is absent on this WebKit even with Nebula's
private preferences, so YouTube plays only from its mobile site at 360p.
