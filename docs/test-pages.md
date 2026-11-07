# Test pages

The fixed list of pages to run after engine, input or video changes, in
the simulator and on the Apple TV. The local ones come from
`scripts/test-server.py`; the rest are public sites.

## Serving the local pages

```bash
/usr/bin/python3 scripts/test-server.py            # port 8000
/usr/bin/python3 scripts/test-server.py --port 8100
```

It prints the addresses to use, for example `http://192.168.1.20:8000/`.
The simulator reaches the Mac as `127.0.0.1`; the Apple TV needs the Mac's
LAN address, and the Mac's firewall must let Python accept connections.
The first run renders a 30-second test MP4 with ffmpeg into
`build/test-pages/` (git ignores `build/`). Every request is printed with
its `Cookie` and `Referer` headers, which is how the cookie and privacy
checks below read what the browser sent.

To open a page without typing on the TV, deep-link it from the Mac (the
simulator) or type the address once and keep it as a favourite:

```bash
xcrun simctl openurl <sim-udid> "appletvbrowser://open?url=http%3A%2F%2F127.0.0.1%3A8000%2Fvideo"
```

## The list

| # | Page | Check | Expect |
| --- | --- | --- | --- |
| 1 | `/video` (MP4 with a WebVTT track) | Play Video, then hold Play/Pause on the video | The native player starts at the page's time, shows "First subtitle line" from 1 s, and has a Subtitles menu. Closing it puts the page video at the player's position. |
| 2 | `/frame-video` (the same video in a same-origin frame) | Play Video | The native player opens; after closing it, Play Video again starts where the first one stopped. |
| 3 | `/blob-video` (a `blob:` source) | Play Video | The page's video fills the screen edge to edge and plays; Back returns to the page at its scroll position. |
| 2a | `/fullscreen` (two custom players without native controls: each has Play and Full buttons; player 1's button and double click ask `requestFullscreen` on its container, player 2's on the container of both) | Click player 1's Full, double click each player | The native player opens each time with that player's video: the log shows `/test.mp4?player=N` and `fs=resolved`. `fs=enabled-true&element=null` on load. |
| 2b | `/multi-video` (A: large and paused; B: smaller, paused, with a control bar under it; C: a small muted loop that plays) | Play Video from the menu; then put the pointer on B's control bar and hold Play/Pause (pyatv `key:play_pause:hold`) | The native player fetches `/test.mp4?video=A`, then `?video=B`. |
| 2c | `/lazy-video?kind=overlay` (a video with no source and a play overlay that sets it 0.3 s after a click), `?kind=preload` (a `preload=none` video that sets its source on its own `play` event) | Play Video | The native player opens: the log shows `lazy=overlay-clicked` then `/test.mp4?lazy=overlay`, or `lazy=play-event` then `/test.mp4?lazy=primed`. |
| 2d | `/site-captions` (a subtitle track that does not show, and a captions button with class `subtitles-button--enabled`); `?button=off` without the class | Play Video | With the button on, "First subtitle line" shows from 1 s; with it off, no line (unless the system's Closed Captions and SDH is on). |
| 2e | `/broken-video` (its file says `video/mp4` but holds text) | Play Video, then OK | The player shows "Can't Play This Video" with the reason and the host; OK returns to the page, and Play Video works again. |
| 3a | `/stream` (fetches the HLS master, a variant by XHR, a segment and an MP4, then plays the MP4 from a `blob:` URL) | Play Video | The native player plays: the server log shows a second `GET /hls/master.m3u8` (not `index.m3u8`) with the page as Referer. |
| 3b | `/stream?frame=1` (the same page in a frame on the server's other host, another site) | Play Video | The native player plays `/hls/master.m3u8` from the other host; that request carries the frame's address as Referer (the frame's own origin) and no cookie. |
| 3c | `/hotlink` (a video in a frame on the server's other host whose `/hotlink/` files answer 404 to any Referer but the frame's origin; `?kind=mp4` for a file) | Play Video | The native player plays; the server log shows `/hotlink/master.m3u8 -> 200` with the frame's address as Referer and no cookie. A 404 there and `NSURLErrorDomain -1100` in the diagnostics log is the bug of 2026-11-07. With `?kind=txt` (playlists as text/plain `.txt`, segments as `.jpg`) the log also says `The video's address holds an HLS playlist`; `-11850` there means the type was not given. |
| 4 | `/video?autoplay=1`, then open another tab | Watch the server log | `/beacon?paused=false` lines, then `paused=true` from the moment the other tab shows. |
| 4a | `/embeds` (a muted autoplaying YouTube embed with `enablejsapi=1` and a Vimeo embed, both reporting their state to the log) | Launch with `devicectl ... local.appletvbrowser -- -WBScriptMediaPause YES`, wait for `embed=youtube&state=1` and `embed=vimeo&state=play`, then open a new tab | `embed=youtube&state=2` and `embed=vimeo&state=pause`; the diagnostics log reads "Paused the page's media from script (media,embeds: 0,2)". |
| 4b | `/codecs` (`canPlayType` for H.264, HEVC, VP9, AV1, AAC, Opus and FLAC, Media Source in its three names, and `mediaCapabilities.decodingInfo` for the video codecs) | Load it | One `/beacon?codec=...&can=...` line per type, `mse=1&MediaSource=...` and `decoding=...` lines; the page shows the same table. |
| 5 | Apple HLS sample, `https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8` | Open it, then Play Video | Plays inline and in the native player. |
| 6 | w3schools video, `https://www.w3schools.com/html/html5_video.asp` | Page full-screen button, Play Video | Native player for both; the status capsule counts blocked trackers. |
| 7 | YouTube, `https://www.youtube.com/watch?v=aqz-KE-bpKQ` | Play Video | The mobile site loads (iPhone agent) and plays at 360p in the native player. |
| 8 | `/signin` (a `position: fixed` sign-in dialog, 30-day cookie) | Click the user name field, fill the prompt, Sign In | The prompt names `127.0.0.1` (or the LAN address) with "Not Secure"; the page then says "Signed in as ...". On the TV, AutoFill should offer the logins saved for that site. |
| 8a | `/signin-race` (starts a 25 s load to `localhost` two seconds after it opens; on the TV, to the Mac's `.local` name) | Once "Waiting for" shows, click the user name field and fill the prompt | The prompt names `127.0.0.1` (the page on screen), not `localhost`, and "Received user=..." appears. Opened again and left until the slow page loads, Sign In there leaves "Nothing received". |
| 9 | `/signin` after a relaunch | Quit and reopen the app | Still signed in. For the purge check, see [`device-checklist.md`](device-checklist.md). |
| 10 | `/forms` (what Enter submits) | Click each field, type, then Send Enter (the menu's context slot shows it while a field is active). `/forms?focus=A` (or B to E) focuses that form's first field, so Send Enter works without pointing | A and C submit (C through its button, `via=button` in the query); B, D and E do not. |
| 10a | `/popups` (asks for 5 windows on load and one every 3 s, without a click; a button in the middle asks for 40 on one click) | Load it, wait, then click the button; in each new tab click it again until more than 24 tabs are open | Nothing opens by itself ("Blocked a pop-up"). Each click opens exactly one tab, past 24 too, and no tab closes. |
| 10b | `/dialogs` (a button in the middle runs `alert`; `?kind=confirm` and `?kind=prompt` the others; `?frame=1` runs it from a frame on the server's other host, 2 s after load; `?delay=5&auto=1` runs it 5 s after load) | Click the button and answer the alert; with `?frame=1`, wait and check the title; with `?delay=5&auto=1`, switch to another tab within 5 s | A native alert titled `127.0.0.1` (with `?frame=1`, `localhost`), and the page shows what the call returned: OK gives `"undefined"`, `true` or the field's text, Cancel `false` or `null`. A tab in the background gets no alert, and the server log's `/beacon?dialog=` line shows the call returned at once. |
| 11 | `/heavy` (5,000 rows and 3 x 10^7 square roots on load) | Load it, scroll in Scroll mode | It loads; the page reports the build time and the longest frame since. Scrolling stays smooth. |
| 12 | `/trackers` (scripts from googletagmanager.com and google-analytics.com) | Load with Block Ads & Trackers on, then off. Load it again after choosing the blocked count in the menu's header (it turns to Blocking Off), then turn it back on | On: both lines say "blocked" and the capsule counts 2, once each although two lists block them. Off, and with blocking off for the site: both say "LOADED" (when the TV is online), and the capsule shows a crossed-out shield. In the first 12 s after an install the lists are still compiling and both load. |
| 13 | `/find` (the word "marmalade" in a fixed banner, in the text and far down) | Find on Page "marmalade" | 3 matches, the fixed banner's included. |
| 13b | `/narrow` (a full-width bar, then a fixed 1000-pixel column centred in a body with margins; reports the root's zoom to the log 2.5 s after load) | This Site > Fit to Width; or Settings > Fit Narrow Pages to Width on, then load it | The column fills the width without passing the right edge; the log shows `narrow-zoom=1.55` on a 1080p screen. |
| 13c | `/readability` (text at 12, 14 and 18 px, in rem and em, thin grey text, a fixed header, a sticky sub-navigation, a fixed footer, a bar added after 3 s, a header that turns fixed after a scroll, a cookie dialog, a privacy notice and a mini player; `?scroll=1500` scrolls there after 5 s, `?css=<rules>` adds a style sheet) | Settings > Reading, or This Site's reading rows | Every 2 s the log gets `/beacon?reading=` with each sample's size, weight, colour and width and each bar's state (`v` shown, `x` off the screen, `h` hidden). At 18 px and 150%: 12px reads 18px, the width stays 1920; with Hide Sticky Bars and `?scroll=1500` the bars read `x` or `h` and the privacy notice and mini player `v`. |
| 13a | `/article` (six long paragraphs in an `<article>`) | Reader in the menu, then Reader again | The reader view shows the paragraphs; the second press brings the page back. |
| 1b | `/video?signed=1&report=1` (a fresh `?token=` on the file at every load) | Play Video, wait 15 s, kill the app (`devicectl ... --terminate-existing`), open the page again, Play Video | The player starts at about 10 s (the last 10 s save), with Start Over offered. |
| 1a | `/video?report=1` (sends the video's time, pause state and `playbackRate` to the server log every 2 s) | Play Video, pick 1.5x in the transport bar's Playback Speed menu, close the player; Play Video again | The log shows `rate=1.5` after the first close; the second playback runs at 1.5x. Closed midway and opened again from the start (a new tab), the player resumes where it stopped. |
| 14a | `/late-title` (sets its title 2 s after the load) | Load it, then open History | The entry is titled "Late Title Arrived". |
| 14 | `/next?to=/find` (moves to `/find` by itself after a second) | Wait 3 s, then kill the app (simulator: `kill -9` its process) and relaunch | The tab comes back on `/find`. |

| 15 | `/drag` (a range slider, a box moved by mouse handlers in the middle of the screen, a canvas) | Click & hold on each, move with the arrows or a swipe, click to drop | "Dragging — click to drop" and a pointer with four arrows. The log shows `drag=box-down`, then `drag=box-up` with `dx`, `dy` and the moves; `drag=range-input` values and `drag=range-change`; `drag=canvas&points=N` and a red stroke. Holding on the empty page switches to Scroll mode instead. |
| 16 | `/dblclick` (a pad in the middle, a link whose address is set on mousemove) | Click once, then twice quickly (pyatv: `click,click`); click the link | `click=1`; then `click=1`, `click=2`, `dblclick=2`. The link logs `href=set-on-mousemove`. With Switch Modes With set to Double Click, two quick clicks change the mode and log nothing. |
| 17 | `/frames` (a field and a button in a same-origin frame, a button in an open shadow root); `?cross=1` loads the frame from the server's other name (another origin), `?cross=2` nests a frame from the page's own origin inside that | Click each; fill the field | `frame=click`, `shadow=click`, and `frame=input&v=...` with the text. With `?cross=`, `frame=click&origin=<the frame's host>&trusted=false&x=…&y=…` for each frame's button; the field there gets focus but no keyboard. |
| 18 | `/late-button` (a button appears under the resting pointer 3 s after the load) | Load it, touch nothing | The pointer shows the hover ring once the button appears. |
| 19 | `/storage` (writes localStorage and IndexedDB on the first visit, `?reset=1` starts over) | Visit, kill the app (`devicectl ... --terminate-existing`), visit again | Both lines show the first visit's time, and the server log shows it in `/beacon?storage=1&ls=...&idb=...`. |

| 20 | `/userscripts` (two boxes, links to install WB Sample and WB Page World Sample, a same-origin frame) | Open each install link, check the sheet, Install; reload | The sheet lists the patterns, grants, `@connect` hosts, size and digest. After the reload both boxes turn green, one alert asks "Let WB Sample Reach example.com?" (top and frame share it), and the log shows `us=top-world-isolated`, `us=top-bridge-hidden`, `us=top-lib-ok`, `us=top-xhr-200-true`, the same with `frame-`, and `us=page-world-string-gm-undefined-bootstrap-boolean` once. Don't Allow gives `us=top-xhr-other-refused` and `us=frame-xhr-other-refused`, and the next load asks nothing. `runs-N` goes up by one per load. |
| 20a | `/userscripts/bump`, then Settings > Userscripts > WB Sample > Check for Updates | Install the update | The sheet shows the new version and "Replaces version …"; the box then shows it, and the run count goes on. |
| 20b | `/userscripts/gm2` (sent with a strict Content-Security-Policy) | Install WB GM2 Sample from its link, reload; then menu > This Site > Script Commands > "Open the article in a new tab" | The log shows `gm2=body-true`, `style-rgb(0,128,0)`, `addelement-script-ran-string`, `res-a{}`, `img-loaded-blob:`, `clipboard-undefined`, `download-not_supported`, `tab-1`, `bin-1.2.3-states-1234`, `form-multipart/form-data`, `cookie-true`, `anonymous-false`, `cookie-list-1` and `urlchange-gm2%3Fpushed%3D1` (in a private tab `cookie-false`); the first line turns green; a toast reads "WB GM2 Sample: WB GM2: Hello from a userscript". The command logs `menu-ran` and opens `/article` in a background tab. |
| 21 | `/popups?hijack=1` (a document-wide click listener opens a window) | Turn on Settings > Userscripts > AdGuard Popup Blocker, load, click the text in the middle | No tab opens, AdGuard's notice shows at the top right, and the log reads `popups-hijack-returned=object`. With the blocker off, one tab opens and `popups-hijack-returned=null`. Row 10a behaves the same with it on. |
| 22 | `/extension` (a box, a link to `/extension/sample.crx`, a same-origin frame) | Install the sample from the link; reload | The box turns green with "Hello TV" and a green dot appears. The log shows `ext=top-content-ran`, `ext=top-world-isolated`, `ext=top-i18n-Hello%20TV`, `ext=top-webrequest-webRequest.onBeforeRequest.addListener%20is%20not%20supported%20by%20this%20browser`, `ext=top-runs-N`, `ext=top-pong-N-tab-true`, `ext=top-got-tab-message-frame0`, `ext=top-resource-loaded`, the same for `frame-` (frame 1), `ext=background-fetch-0` with the app's user agent, and `ext=background-got-thanks` twice. |
| 23 | `/extension/darkreader.crx` (Dark Reader 4.9.135's release zip, unchanged, behind an empty CRX3 header; start the server with `WB_DARKREADER_ZIP=<path to darkreader-chrome.zip>`), then `/article` | Install, then load the article | The page turns dark (a dark grey background, light text). |
| 24 | Any page, menu > This Site > Hide an Element | Move the pointer over an element, Up and Down to widen or narrow it, click, then Hide | A red box follows the pointer; after Hide the element is gone, stays gone after a reload, and Settings > Userscripts lists the rule. |

`/login?user=<name>` signs in with one request, for scripted checks.

The Polish step's pages (serve them with `--port 8300` when 8000 is taken):

| # | Page | Check | Expect |
| --- | --- | --- | --- |
| 20 | `/cookie-banner` (a consent pop-up no autoconsent rule knows, with Accept all and Reject all) | Load it with Answer Cookie Banners on; then turn it off for the site under This Site and reload | On: the log shows `/beacon?consent=reject` within a second or two, the pop-up goes, and the diagnostics log reads "Cookie banner on …: HEURISTIC-REJECT rejected". Off: the pop-up stays and nothing is clicked. |
| 21 | `/tracking-links` (one link with `utm_source`, `utm_medium` and `fbclid`, one through `google.com/url?q=`) | Click each link | The server log shows `GET /find?id=5` and `GET /find?via=google`, without the trackers. The same addresses opened by deep link or typed load clean too. |
| 22 | `127.0.0.1.nip.io:8300/find` typed without a scheme in the simulator (nip.io resolves to that IP; the server speaks no TLS). The TV's network drops nip.io answers for private addresses | Type it in the address bar | The page loads over http with "… has no secure connection. Opened over HTTP." The diagnostics log reads "HTTPS failed on … opened over http". |
| 23 | `/video?report=1`, played in the native player for 15 s, closed, then Home | Look at the start page, then choose the Continue Watching tile | The row shows "Video with subtitles", 127.0.0.1's icon, a third of a progress bar and "1 min left"; choosing it opens the page and the native player starts at about 15 s with Start Over offered. |
| 24 | `/audio?autoplay=1` (an `<audio>` element playing the test tone, reporting every 2 s; without `autoplay=1` a Play button starts it) | Open Control Center (hold the TV button), then press Home | Control Center shows "Audio page" from the Mac's address with the elapsed time; its pause and play reach the page. The `/beacon?audio=playing&hidden=…` lines show whether the audio went on in the background. |
| 25 | `/video` playing in the page (not the native player) | Leave it 15 minutes past the screen saver delay; then pause it | The screen saver does not start while it plays, and does once it is paused. |

The WebKit UI step's pages (site colour, favourite icons, per-site privacy):

| # | Page | Check | Expect |
| --- | --- | --- | --- |
| 30 | `/theme-color?c=%23cc0000` (a `theme-color`; `?late=1` adds it two seconds after the load, `?bg=` sets the page's background instead) | Open the menu; in a private tab too | The header's title and site sit on red with white text; with `c=%23ffcc00` on yellow with black text; with `c=%23ffffff` or none, the default header. The status capsule is navy for `c=%23123456`. A private tab keeps the default header and its purple capsule. |
| 31 | `/manifest` (a manifest with a 48 icon, a 192 maskable one, an SVG and a 512 "any" one, short name "WB Test", theme colour dark green; an apple-touch-icon of 180) | Menu > Favorite, then Home | The server log shows `GET /manifest.webmanifest` and `GET /icons/any-512.png` with the app's agent (`Browser/1 CFNetwork`) and no cookie; the favourite's tile shows the green icon edge to edge, named "WB Test". In a private tab nothing is fetched. |
| 32 | `/strict` (reports WebAssembly, WebGL, `AudioContext`, `FileReader`, speech synthesis and `getGamepads` to the log) | This Site > Strict Security > On, close the panel | Before: `strict={"wasm":true,...}`, all true. After the reload: all false. |
| 33 | `/referrer?go=1` (an image, a `fetch` and a scripted click to `/referrer-next`, each logged with its `Referer`) | This Site > Referrer > None, then Origin Only | None: `referer=''` on every request; Origin Only: `referer='http://127.0.0.1:8000/'`. `doc=` (the page's `document.referrer`) is unchanged. |
| 34 | `/cookie-probe` (sets `wbprobe=1` from the response and `wbjs=1` from script, reports `document.cookie`) | Settings > Block All Cookies on, on a host with no cookies | `cookies=none`, and the next request carries no `Cookie`. A host signed in before keeps sending its cookie. |
