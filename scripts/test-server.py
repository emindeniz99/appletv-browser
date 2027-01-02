#!/usr/bin/env python3
"""Serves WB's local test pages (docs/test-pages.md) to a simulator or an Apple TV.

Usage, from anywhere: /usr/bin/python3 scripts/test-server.py [--port 8000] [--https-port 8001]

It listens on every interface and prints the addresses to type on the TV. Each request is
logged with its Cookie and Referer headers, which is how the privacy and cookie checks read
what the browser sent. The video page needs ffmpeg once, to render a 30-second test MP4 into
build/test-pages/ (git ignores build/). Standard library only.
"""

import argparse
import base64
import gzip
import hashlib
import html
import json
import os
import re
import socket
import subprocess
import sys
import threading
import time
from http import cookies
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, urlparse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "build", "test-pages")
VIDEO = os.path.join(ASSETS, "test.mp4")
# The same video at 25 frames a second, for Match Frame Rate (/frame-rate): a TV in a 60 Hz mode
# has to switch for it.
VIDEO_25 = os.path.join(ASSETS, "test-25.mp4")
# A 6-second video, the length of a pre-roll ad, and a 3-minute one, longer than the 60 s under
# which a video that starts after a click may be an ad (/play-native).
VIDEO_AD = os.path.join(ASSETS, "test-ad.mp4")
VIDEO_FILM = os.path.join(ASSETS, "test-film.mp4")
# The test video in a Matroska container, which AVFoundation does not open (/faults?mode=codec).
VIDEO_MKV = os.path.join(ASSETS, "test.mkv")
HLS = os.path.join(ASSETS, "hls")
# The test video as AES-128 encrypted HLS, with its key (make_hls_encrypted).
HLS_ENCRYPTED = os.path.join(ASSETS, "hls-encrypted")
# The test video as two HLS streams, its picture alone and its sound alone (make_hls_split), for a
# master with separate audio playlists (/playlist-schemes?kind=named-txt).
HLS_SPLIT = os.path.join(ASSETS, "hls-split")
# The test video as an on-demand DASH packager lays it out (make_hls_byterange): one fMP4 file for the
# picture and one for the sound, each with its initialization and its segments as byte ranges
# (#EXT-X-MAP with BYTERANGE, #EXT-X-BYTERANGE), the HLS a DASH-to-HLS converter would write
# (/playlist-schemes?kind=byterange; docs/research/2026-12-18-videos-the-native-player-cannot-take.md).
HLS_BYTERANGE = os.path.join(ASSETS, "hls-byterange")
# The test video as a DASH packager stores it (make_dash): v.mp4 and a.mp4, one fragmented MP4 each with
# a sidx box, from which /dash's manifests name the same segments in every way DASH has.
DASH = os.path.join(ASSETS, "dash")
# The film site's source B as a test stream, an hour long, with an I-frame playlist of byte ranges
# (make_iframe_seek, /iframe-seek; docs/bugs/2026-12-05-film-source-stalls-after-seek.md).
IFRAME_SEEK = os.path.join(ASSETS, "iframe-seek")
IFRAME_SEEK_SECONDS = 3600
# /playlist-schemes?kind=named-<name>: the master's own name under each, and how the playlists it
# lists are named (a function of the base name).
NAMED_PLAYLISTS = {
    "txt": ("master.txt?s=token&o=255", lambda base: f"{base}.txt"),
    "none": ("master", lambda base: base),
    "php": ("master.php?id=7", lambda base: f"{base}.php?id=7"),
    "mp4": ("master.mp4", lambda base: f"{base}.mp4"),
}
# The ports this server listens on, set in main(): pages served over HTTPS name the HTTP one.
HTTP_PORT = [0]
HTTPS_PORT = [0]
SESSION_COOKIE = "wbsession"
THIRTY_DAYS = 30 * 24 * 3600

STYLE = """
body { font: 28px -apple-system, sans-serif; margin: 60px 90px; background: #fff; color: #111; }
a { color: #0645ad; } input, textarea, button, select { font-size: 28px; margin: 6px; }
form { border: 2px solid #ccc; padding: 16px; margin: 18px 0; }
.result { background: #e6ffe6; padding: 12px; } code { background: #eee; }
"""

VTT = """WEBVTT

00:00:01.000 --> 00:00:06.000
First subtitle line

00:00:07.000 --> 00:00:14.000
Second subtitle line, still from the WebVTT file
"""


def page(title, body):
    return (
        "<!doctype html><html><head><meta charset=utf-8>"
        '<meta name="viewport" content="width=device-width">'
        f"<title>{html.escape(title)}</title><style>{STYLE}</style></head>"
        f"<body><h1>{html.escape(title)}</h1>{body}"
        '<p><a href="/">All test pages</a></p></body></html>'
    )


PAGES = {}


def route(path):
    def register(func):
        PAGES[path] = func
        return func

    return register


@route("/")
def index(handler, query):
    links = "".join(
        f'<li><a href="{path}">{html.escape(title)}</a></li>'
        for path, title in [
            ("/video", "Video: MP4 with a WebVTT track"),
            ("/sponsorblock?v=dQw4w9WgXcQ", "Skip Sponsored Segments: a video page whose stub SponsorBlock answer marks 8 s to 16 s (-WBTestSponsorBlock)"),
            ("/sponsorblock-page?v=dQw4w9WgXcQ", "Skip Sponsored Segments in the page's own player (?ad=1: an ad first, ?framed=1: an embed in a frame from the other name)"),
            ("/wrapped-player?decoy=1", "A page that asks full screen for its wrapper around another site's player frame (?anyclick=1, ?nested=1)"),
            ("/late-subtitles", "A player whose subtitles come 1 s after its video starts (?kind=fetch|track|begin|both)"),
            ("/fetched-subtitles", "A player that fetches its subtitle file by script and draws it itself (?via=xhr, ?file=vtt|srt, ?track=1, ?framed=1)"),
            ("/player-captions", "Stand-ins of JW Player, video.js and PlayerJS that keep their subtitle list to themselves (?player=jw|videojs|playerjs, ?framed=1)"),
            ("/iphone-subtitles", "A player that adds its <track> only on an iPhone (touch, both fullscreenEnabled flags false, webkitEnterFullscreen) and draws the subtitles itself anywhere else (Full Screen Like an iPhone)"),
            ("/wk-fullscreen","WebKit's own video full screen probe (-WBWebKitFullscreen): a button that calls webkitEnterFullscreen, each media event and the video's text tracks to /test-state \"wk-fullscreen\" (?src=hls: HLS with a subtitle rendition; &webkit-subs=refuse: its subtitles refused to WebKit's own player)"),
            ("/watchdog", "A playing video whose script restarts it whenever it pauses (the native player must keep it paused)"),
            ("/reattach?kind=reset", "The page's video after the native player closes: a player that frees it while paused (?kind=live: a live stream)"),
            ("/redirect-video?to=other", "A video whose address redirects to the server's other host (?to=same; &kind=hls)"),
            ("/hostile-range", "The three-minute film from a server that answers byte ranges badly (?mode=cap: at most 64 KB per answer, whatever was asked; ignore: the whole file with 200 to any Range; token&uses=N: N requests, then 404; redirect&ttl=N: a redirector to a target signed for N s; drop: closes halfway through each range; nobytes: closes the first answer to each range after its headers; star: no total in Content-Range; gzip: the whole file gzipped when offered; swap: the second half from another file; slow: 64 KB a second; token&gone=1: 410; start=N starts the page at N s)"),
            ("/faults", "Streams that fail as the player's recovery ladder must handle (?mode=hang, outage&for=N, expire, expire-all, playlist-503-once, key-503-once, live&window=N, drm, eme, codec)"),
            ("/mirrors", "A stream whose segments alternate between two hosts holding the same files, one of which refuses (?bad=429, 404, later: refuses only after it served a segment; single: every segment on the refusing host; 429-once, 503-once: one host that refuses one segment for 2 s; start=N starts the page at N s)"),
            ("/keys", "Logs every key it gets, with isTrusted, and counts clicks on a big button in the middle (Hide Pointer When Idle, Pointer Mode Keyboard; ?focus=button|field, ?prevent=1, ?frame=1)"),
            ("/small-targets", "Eleven small buttons in a row across the middle of the screen, 14 points wide and 27 apart, that report which one a click hit (the Magnifier)"),
            ("/video-end", "A 6-second video for the native player's end of playback (the player closes, the page sees ended)"),
            ("/iframe-seek", "An hour-long stream with an AUDIO playlist, two renditions and an I-frame playlist of byte ranges (long seeks in the native player)"),
            ("/playlist-schemes", "Playlists that name file:, data: and http-from-https addresses (?kind=files, subtitles, disguised, data-key, redirect-file, mixed over HTTPS; controls: stream-subtitles, live, mp4, byterange; player-only for Play Without Checking)"),
            ("/dash", "The test film as DASH, which the browser plays as HLS (?kind=number, time, list, base, bare, webvtt; refused: live, periods, protected; ttml: plays and says its subtitles cannot show; hostile: file: addresses; ?via=source|fetch|none|own)"),
            ("/click-catcher", "An invisible layer over the page that catches the first click (?kind=dim, dialog, banner, player)"),
            ("/visibility", "Reports visibilitychange, pagehide, blur and the video's state (what a page is told under the player, the menu, another tab)"),
            ("/frame-rate", "A 25 frames a second video (?fps=30: the usual 30) for Match Frame Rate"),
            ("/subtitle-delay", "A video whose WebVTT cues come 2 s late: each names the second it belongs to (Subtitle Delay)"),
            ("/subtitle-file", "A video without subtitles, and subtitle files to send from the phone: SRT in UTF-8, Windows-1254, UTF-16, and ASS"),
            ("/script-cues", "Subtitles made in script: a <track> with a blob: file and an addTextTrack track (?kind=data)"),
            ("/frame-video", "Video in a same-origin frame"),
            ("/blob-video", "Video from a blob: URL"),
            ("/fullscreen", "Custom players whose button and double click call requestFullscreen on a container"),
            ("/play-native", "A film that a click starts, for When You Start a Video (?kind=lazy, preroll, preview)"),
            ("/shadow", "A button and a field in an open shadow root and in a closed one"),
            ("/shadow-video", "A film in a web component's shadow root (?kind=closed, nested, frame, late; &lazy=1: no address until the click)"),
            ("/session-storage", "Counts visits in sessionStorage and moves on to /find (tab history after a relaunch)"),
            ("/page-fullscreen", "A box without a video that goes full screen, with a button to click inside it"),
            ("/multi-video", "Several videos: a large paused one, a muted looping preview, a smaller one with a control bar"),
            ("/lazy-video?kind=overlay", "A video that gets its source only from its play overlay (?kind=preload: on play; ?kind=nested: from the icon inside an icon container)"),
            ("/site-captions", "A player that draws its own captions: its captions button is on, no track shows"),
            ("/broken-video", "A video whose file is not a video (the native player's failure alert)"),
            ("/embeds", "A YouTube and a Vimeo embed that report play and pause (pausing cross-origin embeds)"),
            ("/codecs", "What the browser's media stack says it plays (canPlayType, Media Source), sent to the log"),
            ("/stream", "A blob: video filled after loading an HLS master and variant (stream capture; ?frame=1 in another origin's frame)"),
            ("/stream-choice", "A blob: video after a 90-minute film, a 2-minute trailer and a 30-second pre-roll, for Video Streams"),
            ("/hotlink", "A video in another site's frame whose host wants the frame's origin as Referer (?kind=mp4, ?kind=txt)"),
            ("/signin","Sign-in form with position: fixed fields (30-day cookie)"),
            ("/signin-race", "Sign-in form whose page starts a slow load to another host"),
            ("/auth/basic", "HTTP Basic sign-in (user wb, password test; /auth/digest: the same with Digest)"),
            ("/fields?only=date", "One field where the pointer starts: date, time, month, week, contenteditable (?only=)"),
            ("/forms", "Forms: what Enter submits"),
            ("/popups", "Pop-ups: a flood without clicks, and one per click"),
            ("/popup-window", "Pop-up window: a sign-in button whose window posts back to window.opener and closes itself (?kind=blank: window.open('') then a move; ?other=1: the window on the server's other name; ?auto=1: opened at load, no click)"),
            ("/window-name", "A window its opener writes into before its page came: a button opens the server's other name and writes a false sign-in page there (?kind=stop: after stop(); hang: while the address never answers; nocontent: after an empty answer; moved: after the other name's page loaded, sent to about:blank; blob: sent to a blob: page; ?tls=1: at an https address)"),
            ("/popup-form", "Pop-up form: a Pay button whose form posts into a new window (?target=_blank or a name such as shop; ?rel=opener, noopener or noreferrer; ?auto=1: submitted at load, no click)"),
            ("/popup-guard?kind=ad", "Pop-up guard: a thumbnail link whose click opens an ad window (?kind=ad-cancel, blank, own, button, tabunder, tabunder-same)"),
            ("/dialogs", "alert, confirm and prompt (also ?kind=confirm, ?kind=prompt, ?frame=1, ?delay=5)"),
            ("/heavy", "Heavy JavaScript"),
            ("/webgpu", "WebGPU: navigator.gpu, an adapter, and a triangle read back (the -WBWebGPU probe)"),
            ("/shader-cache?mark=abc123", "A WebGL program named after the mark, compiled, drawn and timed (the GPU process's shared shader cache)"),
            ("/idle-probe?id=a", "Counts its loads in /test-state, for idle tabs (?audio=1: a looping tone from the start; ?window=1: window.open instead of a link)"),
            ("/pdf", "PDF links for the reader: by type, by name, sniffed, not a PDF, broken, crafted, behind a cookie, too large, too many pages"),
            ("/text-view", "JSON and plain text answers for the viewer: JSON, small JSON, JSON behind a strict CSP, .json as text/plain, broken JSON, 20 MB, prose, a log, an HTML page of JSON"),
            ("/trackers", "Tracker page (ad blocking)"),
            ("/my-filters", "My Filters: an element to hide, a script to block, a script a list added by address blocks (/filters/custom.txt), and a tracker"),
            ("/allowed-sites", "A link to a page on the other name, for Allowed Websites Only (C36)"),
            ("/third-party", "A picture, a script, a fetch and a playlist from the other name, for Third-Party Requests (C26)"),
            ("/popup-rules", "Frames and a pop-up that $popup, $subdocument and plain rules in My Filters may block"),
            ("/blocked-page", "A link to a page on the other name that My Filters or /filters/blocked-page.txt blocks: the blocked page's screen"),
            ("/http-error", "Main-frame answers with an error status: an empty 503 (?kind=blank, own, late, canvas, markup, ok-empty; &status=N)"),
            ("/typed-leak", "A page that listens for what is typed in the browser while it is open: it replaces String.prototype.toLowerCase and others and reports any string holding wbtyped"),
            ("/picker-attack", "A page that works against Hide an Element: names with filter syntax and line breaks, forged picker state and messages (?nav=1: leaves for the other name once the picker shows)"),
            ("/advanced-css/a", "A page that looks for the block lists' CSS rules (test rules from -WBTestAdvancedRules) in every style sheet it can reach and tries to undo them (?undo=1), leaves (?go=) and comes back"),
            ("/trusted-rules", "A list added by address with a trusted scriptlet (/filters/trusted.txt): what ran before and after the TV's Allow"),
            ("/find", "Find on Page: fixed text"),
            ("/fixed-bar", "A fixed bar over a tall page; the title says which of the two a click reached"),
            ("/find-busy", "Find on Page over a page that cannot answer for a while (/find-busy/go?for=8)"),
            ("/cert-visit", "Visit This Website Anyway: over the self-signed HTTPS port, reports its host, scheme and a same-origin fetch to /test-state (?next=<https address>: then moves there; ?again=1: opens itself again every 2 s, counting in n)"),
            ("/article", "An article long enough for Reader"),
            ("/reader", "Reader: an article with a picture, headings, a list and links, in a page of bars, ads and links (?lang=tr: Turkish)"),
            ("/browser-names", "A page that looks for the names the browser's own scripts leave in its world, on window, in webkit.messageHandlers, in window.open and its style sheets (?click=open, ?click=blank: one window or tab on Select)"),
            ("/feed-site", "A blog's front page that advertises its RSS feed, for Latest from This Site in Reader (?kind=atom: an Atom feed; ?kind=other: only a feed on the server's other name; ?kind=none: no feed)"),
            ("/reader-attack", "Reader's article in a page that works against Reader: it looks for the view's shadow root, reads its style sheet, writes into the article, restyles, moves and covers it"),
            ("/dark-state", "A white page whose title says whether Dark Pages has darkened it (dark=1 or dark=0)"),
            ("/dark-sample", "Dark Pages' sampling page: default-coloured text, a black box, a picture, one in a shadow root, one in a background shorthand (?own=1: its own dark theme)"),
            ("/dark-attack", "A light page that looks for Dark Pages' colour filter rule in every style sheet it can reach"),
            ("/dark-syntax", "Dark Pages' test of whether a page is dark already, one background per ?case= (white, oklch-light, lab-light, p3-white, none, dark, oklch-dark, root-dark, layer-dark, wrapper-dark, inherit-dark); the title reports on, own or none, and how often the mark was changed"),
            ("/dark-mix", "Dark Pages' hard cases: a dark logo, pictures, inline styles, a canvas, a video, a card styled from another origin without CORS (?cors=1 with it; ?images=N pictures)"),
            ("/narrow", "A fixed 1000-pixel centred column (Fit to Width)"),
            ("/reflow", "A responsive grid with media-query markers and a wide table (page zoom that reflows)"),
            ("/scrollers", "A side panel that scrolls on its own, a long page, a frame with its own scroller (?cross=1: another origin)"),
            ("/links", "Smart focus: a sticky bar, a grid and a long page (?kind=list: a scrolling panel; form: fields and a covered link; frame: a frame, ?cross=1 from another origin; gap, hidden-menu, player, modal: the 2026-11-14 trial's page shapes)"),
            ("/link-actions", "The link menu (held Select): a relative link, a link round a web component's shadow text, a javascript: link and a button; /link-actions-target?n=: where they go"),
            ("/link-carousel", "A carousel of linked cards dragged with the mouse, grab cursor (held Select with the pointer: move to drag, let go for the link menu)"),
            ("/vision?kind=canvas", "Targets smart focus cannot read: a game menu on a canvas (?kind=image: pictures of text; webgl: a WebGL player's controls; small: the menu at a third of the size)"),
            ("/stuck-overlay", "A pop-up hidden by a block list left its backdrop and locked scrolling (Clear Overlays; ?kind=fixed, passthrough, pseudo, dialog, shadow)"),
            ("/readability", "px, rem and em text, thin grey text, fixed and sticky bars, a cookie dialog and a mini player (Reading)"),
            ("/next?to=/find", "A page that moves on by itself (session saving)"),
            ("/branch?step=a", "Moves on to step b, and to step c once you come back to it (Tab History's branches)"),
            ("/hop?p=a&plan=b,~,c", "Walks a plan of pages and Backs, one a second, then stops (Tab History's tree map)"),
            ("/spa?views=4", "From localhost: goes on to 127.0.0.1, which pushes four views (Tab History's Leave This Site)"),
            ("/late-title", "A page that sets its title two seconds after it loaded (history titles)"),
            ("/drag", "Drag mode: a range slider, a box moved by mouse handlers, a canvas to draw on"),
            ("/dblclick", "Clicks with detail, double clicks, and a link set on mousemove"),
            ("/agent", "What the browser says it is: navigator.userAgent, platform, maxTouchPoints, userAgentData and the User-Agent and Client Hints headers, in the page and in another origin's frame"),
            ("/languages", "Which languages the browser tells sites: Accept-Language on the page, another origin's frame, an image, a fetch and a worker's fetch, and navigator.languages in each"),
            ("/trusted-click", "Whether a click counts as the user's: isTrusted, user activation and window.open, in the page and in another origin's frame"),
            ("/trusted-select", "Whether a choice in a menu counts as the user's: a change handler that ignores untrusted events"),
            ("/hover", "Hover: a CSS menu, a mouseenter menu, a tooltip, a player whose controls show on mousemove, and another origin's frame"),
            ("/late-button", "A button that appears under the resting pointer 3 s after the load (hover refresh)"),
            ("/frames", "A field and a button in a same-origin frame, and a button in a shadow root"),
            ("/storage", "localStorage and IndexedDB: written on the first visit, read back on later ones"),
            ("/profile-data", "A cookie, localStorage and IndexedDB named after a profile (?set=name), read back (profiles)"),
            ("/cookie-banner", "A cookie consent pop-up with Accept all and Reject all (Answer Cookie Banners)"),
            ("/cookie-prehide", "A OneTrust-style banner that watches for what hides it before it is answered (Answer Cookie Banners)"),
            ("/cookie-notice", "A cookie notice whose only button is its close button, which Reject leaves and Reject or Dismiss presses (Answer Cookie Banners)"),
            ("/tracking-links", "Links with tracking parameters, and one through Google's /url redirect"),
            ("/removeparam", "A link with a parameter only a block list's $removeparam rule takes out (?auto=1: the page clicks it by itself, to make a loop)"),
            ("/userscripts", "Userscripts: a sample to install, what it may reach, and its stored count"),
            ("/addons", "Add-ons on the phone: a script's box, a box for site CSS and an element to hide, each reported"),
            ("/extension", "Extensions: a sample extension to install, its content script, background page and storage"),
            ("/ext-extras", "Extension extras: ports, network rules, a popup and an options page"),
            ("/ext-perms/page?kind=x", "Extension permissions: a page whose loads /test-state counts, for /extension/perms.crx"),
            ("/ext-store?value=x", "Extension storage: a page whose ?value= the WB Store Extension (/extension/store.crx) stores"),
            ("/ext-styles", "Extension styles: a page that looks for the WB Styles Extension's CSS and tries to drop it (?undo=1, ?next=1)"),
            ("/audio", "An audio-only page that reports its playback every 2 s (background audio, Now Playing)"),
            ("/theme-color?c=%230a5c36", "A theme-color for the menu's header (?c=, ?late=1 sets it after 2 s, ?bg= the page colour)"),
            ("/manifest", "A web app manifest with a 512-pixel icon, a short name and a theme colour (favourite icons)"),
            ("/strict", "What strict security turns off (WebAssembly, WebGL, AudioContext...), sent to the log"),
            ("/referrer", "A subresource, a script fetch and a link, each logged with the Referer the browser sent"),
            ("/cookie-probe", "A Set-Cookie and a document.cookie write, read back and sent to the log (Block All Cookies)"),
            ("/rule-guard?kind=scripts", "An over-broad advanced rule for the runtime guard (?kind=scripts: remove-node-text on most scripts; ?kind=cover: a hidden age gate leaves the page blurred and locked; ?kind=steered: a page that locks itself once its promo is hidden; &leave=1: it starts a slow load of the other name first)"),
            ("/pending-blocking", "The page on screen while a load it started waits: asks a blocked address by an image, a fetch and a frame (?to=main: the load is of that address)"),
            ("/site-css", "A page for a site's hand-written CSS: reports #styled's colour and background image; /site-css/seen records each request"),
            ("/scriptlet-escapes", "Two inline scripts, one with a plain x and one with a backslash-x, for a remove-node-text rule (scriptlet arguments)"),
            ("/demo/home?site=sky", "README demo site: a front page of story cards, with a manifest and an icon (?site=garden, kitchen, trails, film, weather)"),
            ("/demo/article?site=sky&n=0", "README demo site: an article for Reader"),
            ("/demo/video", "README demo site: film night, a video with English subtitles"),
        ]
    )
    remote = (
        '<li><a href="https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8">'
        "Apple HLS sample (remote)</a></li>"
        '<li><a href="https://www.w3schools.com/html/html5_video.asp">w3schools video (remote)</a></li>'
        '<li><a href="https://www.youtube.com/watch?v=aqz-KE-bpKQ">YouTube (remote)</a></li>'
    )
    return page("WB test pages", f"<ul>{links}{remote}</ul>")


@route("/wk-fullscreen")
def wk_fullscreen(handler, query):
    # The probe of WebKit's own video full screen (docs/research/2026-12-13-webkit-video-fullscreen.md).
    # Every media event and full-screen change, and a tick each second, goes to /wk-fullscreen/report
    # (/test-state "wk-fullscreen") with the video's state, so a test sees what the page was told and
    # each text track (kind, label, language, mode, cue count, id, whether a <track> owns it); the
    # media requests show who fetched the video.
    # ?src=hls&webkit-subs=refuse: the stream's subtitle playlist is refused to WebKit's own
    # player in the page (its requests carry X-Playback-Session-Id), so the page's text track
    # never gets cues before the hand-off; the browser's loader is served.
    hls = query.get("src", [""])[0] == "hls"
    refuse = "&webkit-subs=refuse" if query.get("webkit-subs", [""])[0] == "refuse" else ""
    source = f"/schemes/master.m3u8?kind=stream-subtitles{refuse}" if hls else "/test.mp4"
    track = "" if hls else '<track kind=subtitles label="English" srclang=en src="/test.vtt" default>'
    return page(
        "WebKit video full screen",
        '<p><button id=full style="font-size:40px">WebKit full screen</button> '
        '<button id=play style="font-size:40px">Play</button></p>'
        f'<video id=v controls playsinline width=640 src="{source}">{track}</video>'
        "<script>(function () { var v = document.getElementById('v');"
        " function state() { var t = [], els = v.querySelectorAll('track'); for (var i = 0; i < v.textTracks.length; i++) {"
        " var x = v.textTracks[i], owned = false; for (var j = 0; j < els.length; j++) { if (els[j].track === x) { owned = true; } }"
        " t.push([x.kind, x.label, x.language, x.mode, x.cues ? x.cues.length : -1, 'id=' + x.id, owned ? 'el' : 'noel',"
        " 'ib=' + x.inBandMetadataTrackDispatchType].join(':')); }"
        " return 'shown=' + v.webkitDisplayingFullscreen + '&mode=' + (v.webkitPresentationMode || '')"
        " + '&t=' + v.currentTime.toFixed(1) + '&paused=' + v.paused + '&rate=' + v.playbackRate"
        " + '&tracks=' + encodeURIComponent(t.join(',')) + '&fs=' + (document.fullscreenElement ? document.fullscreenElement.id : 'none'); }"
        " function report(what) { fetch('/wk-fullscreen/report?wkfs=' + what + '&' + state()); }"
        " ['webkitbeginfullscreen', 'webkitendfullscreen', 'webkitpresentationmodechanged', 'play', 'pause',"
        " 'seeked', 'ratechange', 'error'].forEach(function (e) { v.addEventListener(e, function () { report(e); }); });"
        " document.addEventListener('fullscreenchange', function () { report('fullscreenchange'); });"
        " document.getElementById('full').addEventListener('click', function () {"
        " try { v.webkitEnterFullscreen(); report('asked'); } catch (e) { report('threw-' + e.name); } });"
        " document.getElementById('play').addEventListener('click', function () { v.play(); });"
        " setInterval(function () { report('tick'); }, 1000); })();</script>",
    )


@route("/iphone-subtitles")
def iphone_subtitles(handler, query):
    # A player script with the film site's rule (the 2026-12-13 bug on script-drawn subtitles):
    # it adds a real <track kind=subtitles> (hidden, showing on webkitbeginfullscreen) only on an
    # iPhone or iPad (or MacIntel with touch points), with both fullscreenEnabled flags false, and
    # a video that has webkitEnterFullscreen. Anywhere else it fetches the file and draws the cues
    # itself over the video, and the video gets no track. It reports which way it went, and each
    # begin and end event with the track's mode, to /iphone-subtitles/report (/test-state
    # "iphone-subtitles"). ?framed=1 puts the same player in a frame from the server's other name,
    # as a film site embeds its player from another site.
    if query.get("framed", [""])[0] == "1":
        port = handler.server.server_port
        return page(
            "Subtitles only for an iPhone, in a frame",
            f'<iframe src="//{other_host(handler)}:{port}/iphone-subtitles" width=900 height=620'
            ' style="border:0" allow="fullscreen"></iframe>',
        )
    return page(
        "Subtitles only for an iPhone",
        '<p><button id=full style="font-size:40px">Full screen</button></p>'
        '<div style="position:relative;width:640px"><video id=v controls playsinline width=640 src="/test.mp4"></video>'
        '<div id=drawn style="position:absolute;bottom:40px;width:100%;text-align:center;color:#fff;'
        'font-size:28px;text-shadow:0 0 4px #000"></div></div>'
        "<script>(function () { var v = document.getElementById('v');"
        " var touch = /iPhone|iPad|iPod/.test(navigator.userAgent)"
        " || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);"
        " var noElementFull = !document.fullscreenEnabled && !document.webkitFullscreenEnabled;"
        " var way = touch && noElementFull && 'webkitEnterFullscreen' in v ? 'track' : 'drawn';"
        " if (way === 'track') { var t = document.createElement('track'); t.kind = 'subtitles';"
        " t.label = 'Türkçe'; t.srclang = 'tr'; t.src = '/choices-tr.vtt'; v.appendChild(t); t.track.mode = 'hidden';"
        " v.addEventListener('webkitbeginfullscreen', function () { t.track.mode = 'showing'; });"
        " } else { fetch('/choices-tr.vtt').then(function (r) { return r.text(); }).then(function (text) {"
        " var cues = []; text.split(/\\n\\n+/).forEach(function (block) {"
        " var m = /([\\d:.]+) --> ([\\d:.]+)\\n([\\s\\S]*)/.exec(block); if (!m) { return; }"
        " function s(x) { return x.split(':').reduce(function (a, b) { return a * 60 + parseFloat(b); }, 0); }"
        " cues.push([s(m[1]), s(m[2]), m[3]]); });"
        " v.addEventListener('timeupdate', function () { var now = v.currentTime, line = '';"
        " cues.forEach(function (c) { if (now >= c[0] && now < c[1]) { line = c[2]; } });"
        " document.getElementById('drawn').textContent = line; }); }); }"
        " function report(q) { fetch('/iphone-subtitles/report?' + q); }"
        " report('event=load&way=' + way + '&touch=' + touch + '&fullscreenEnabled=' + document.fullscreenEnabled"
        " + '&webkitFullscreenEnabled=' + document.webkitFullscreenEnabled + '&tracks=' + v.textTracks.length);"
        " ['webkitbeginfullscreen', 'webkitendfullscreen'].forEach(function (e) { v.addEventListener(e, function () {"
        " report('event=' + e + '&mode=' + (v.textTracks.length ? v.textTracks[0].mode : '')"
        " + '&displaying=' + v.webkitDisplayingFullscreen + '&presentation=' + v.webkitPresentationMode); }); });"
        " document.getElementById('full').addEventListener('click', function () { v.webkitEnterFullscreen(); });"
        " })();</script>",
    )


@route("/wrapped-player")
def wrapped_player(handler, query):
    # A page that wraps another site's player frame, as a film site embeds a player from another
    # site and asks full screen for its own wrapper: the frame (on the server's other name) holds
    # the video with a shown English track; the page's Full screen button, outside the frame, asks
    # requestFullscreen on the wrapper, which holds no video of its own. ?anyclick=1: a click
    # anywhere but a button asks it too, so a UI test can ask from where the pointer starts.
    # ?decoy=1: a small muted looping video before the wrapper, the document's first video, which
    # the request must not take. ?nested=1: the frame holds the player in a frame of its own (from
    # the first name). Page and frame report to /wrapped-player/report (/test-state
    # "wrapped-player").
    port = handler.server.server_port
    nested = "1" if query.get("nested", [""])[0] == "1" else "0"
    back = html.escape(handler.headers.get("Host") or "")
    frame = f"//{other_host(handler)}:{port}/wrapped-player/frame?nested={nested}&back={back}"
    decoy = (
        '<video playsinline muted loop autoplay width=200 src="/test.mp4?wrapped=decoy"></video>'
        if query.get("decoy", [""])[0] == "1"
        else ""
    )
    anyclick = query.get("anyclick", [""])[0] == "1"
    # The click area keeps the middle of the screen, where the pointer starts, off the frame: a
    # click there would go to the frame's document, not the page's.
    area = '<div id=area style="height:900px;background:#eef">Click anywhere here: full screen</div>' if anyclick else ""
    listener = (
        "document.addEventListener('click', function(e) { if (!(e.target.closest && e.target.closest('button'))) { full(); } });"
        if anyclick
        else ""
    )
    return page(
        "A wrapper around another site's player frame",
        f"{decoy}{area}<p><button id=full style=\"font-size:36px\">Full screen</button></p>"
        f'<div id=wrap style="width:960px;height:540px;background:#000"><iframe src="{frame}" width=960 height=540'
        ' style="border:0" allow="fullscreen; autoplay"></iframe></div>'
        "<script>function report(q) { fetch('/wrapped-player/report?from=page&' + q); }"
        "function full() { var w = document.getElementById('wrap'); report('event=request');"
        " w.requestFullscreen().then(function() { report('event=resolved'); },"
        " function(e) { report('event=rejected&e=' + encodeURIComponent(e)); }); }"
        "document.getElementById('full').addEventListener('click', full);"
        "document.addEventListener('fullscreenchange', function() { var e = document.fullscreenElement;"
        " report('event=change&element=' + (e ? e.id : 'none')); });"
        f"{listener}</script>",
    )


@route("/wrapped-player/frame")
def wrapped_player_frame(handler, query):
    # The player frame of /wrapped-player: its video plays muted from the start, as an embedded
    # player's does after its own play button, and with its shown English track reports each
    # full-screen event (Full Screen Like an iPhone) to /wrapped-player/report. With nested=1 it
    # holds that player in a frame from the first name instead.
    port = handler.server.server_port
    back = query.get("back", [""])[0]
    if query.get("nested", [""])[0] == "1" and back:
        return (
            "<!doctype html><body style=\"margin:0;background:#000\">"
            f'<iframe src="//{html.escape(back)}/wrapped-player/frame?nested=0" width=960 height=540'
            ' style="border:0" allow="fullscreen; autoplay"></iframe></body>'
        )
    return (
        "<!doctype html><body style=\"margin:0;background:#000\">"
        '<video id=v playsinline muted autoplay loop width=960 height=540 src="/test.mp4?wrapped=frame">'
        '<track kind=subtitles label="English" srclang=en src="/test.vtt" default></video>'
        "<script>(function () { var v = document.getElementById('v');"
        " v.textTracks[0].mode = 'showing';"
        " function report(q) { fetch('/wrapped-player/report?from=frame&' + q); }"
        " report('event=load&host=' + location.host);"
        " ['webkitbeginfullscreen', 'webkitendfullscreen', 'play', 'pause'].forEach(function (e) {"
        " v.addEventListener(e, function () { report('event=' + e + '&t=' + v.currentTime.toFixed(1)); }); });"
        " })();</script></body>"
    )


@route("/late-subtitles")
def late_subtitles(handler, query):
    # A player whose subtitles come after its video starts, as a film site's embedded player's
    # do: its big Go button plays the three-minute film, and 1 s after the play event the player
    # gets its subtitles. The button is not named Play, or the browser would take it for the
    # video's play control and open the player at the Select, before the page hears the click;
    # and a clip of a minute or less may be a pre-roll, which stays in the page. ?kind=fetch (the default) fetches the file by script (an address with a token
    # and no extension, text/vtt) and draws the cues itself; track adds a <track> of
    # /late-subs/tr.vtt, shown; begin adds that track 1 s after webkitbeginfullscreen (Full
    # Screen Like an iPhone), not on play; onbegin adds it inside the webkitbeginfullscreen
    # listener, at once; atplay fetches the file at once on play, not 1 s later; both fetches the
    # file and adds the track of it 1 s later. With When You Start a Video set to Open the Native Player the player is open by then.
    # The page reports to /late-subtitles/report (/test-state "late-subtitles"), and each request
    # for a file goes to "late-subs" with its Referer.
    kind = query.get("kind", ["fetch"])[0]
    token = os.urandom(6).hex()
    return page(
        "A player whose subtitles come late",
        '<button id=go style="font-size:40px;width:1800px;height:900px">Go</button>'
        '<div style="position:relative;width:640px"><video id=v playsinline width=640 src="/test-film.mp4?subs=late"></video>'
        '<div id=drawn style="position:absolute;bottom:40px;width:100%;text-align:center;color:#fff;'
        'font-size:28px;text-shadow:0 0 4px #000"></div></div>'
        "<script>(function () { var v = document.getElementById('v'), done = false;"
        f" var kind = {json.dumps(kind)}, file = '/late-subs/s?token={token}';"
        " function report(q) { fetch('/late-subtitles/report?' + q); }"
        " function seconds(x) { return x.split(':').reduce(function (a, b) { return a * 60 + parseFloat(b); }, 0); }"
        " function addTrack() { var t = document.createElement('track'); t.kind = 'subtitles'; t.label = 'Türkçe';"
        " t.srclang = 'tr'; t.src = kind === 'both' ? file : '/late-subs/tr.vtt'; v.appendChild(t);"
        " t.track.mode = 'showing'; report('event=added&tracks=' + v.textTracks.length); }"
        " function fetchFile(then) { fetch(file).then(function (r) { return r.text(); }).then(function (text) {"
        " var cues = []; text.split(/\\n\\n+/).forEach(function (block) {"
        " var m = /([\\d:.]+) --> ([\\d:.]+)\\n([\\s\\S]*)/.exec(block); if (m) { cues.push([seconds(m[1]), seconds(m[2]), m[3]]); } });"
        " v.addEventListener('timeupdate', function () { var now = v.currentTime, line = '';"
        " cues.forEach(function (c) { if (now >= c[0] && now < c[1]) { line = c[2]; } });"
        " document.getElementById('drawn').textContent = line; });"
        " report('event=fetched&cues=' + cues.length); if (then) { setTimeout(then, 1000); } }); }"
        " v.addEventListener('play', function () { report('event=play');"
        " if (done || kind === 'begin' || kind === 'onbegin') { return; } done = true;"
        " if (kind === 'atplay') { fetchFile(null); return; }"
        " setTimeout(function () { if (kind === 'track') { addTrack(); } else { fetchFile(kind === 'both' ? addTrack : null); } }, 1000); });"
        " v.addEventListener('webkitbeginfullscreen', function () { report('event=begin'); if (done) { return; }"
        " if (kind === 'onbegin') { done = true; addTrack(); } else if (kind === 'begin') { done = true; setTimeout(addTrack, 1000); } });"
        " document.getElementById('go').addEventListener('click', function () { v.play(); });"
        " report('event=load&kind=' + kind); })();</script>",
    )


@route("/fetched-subtitles")
def fetched_subtitles(handler, query):
    # A player that fetches its subtitle file by script and draws the cues itself, as a film
    # site's embedded player does: the video gets no <track>. ?via=fetch (default, read with
    # text()) or xhr (responseText); ?file=token (default: an address without an extension,
    # text/vtt, a fresh token each load), vtt or srt (SubRip served as text/plain). Before its
    # subtitles it fetches seek-preview sprites as WebVTT (/fetched-subs/thumbs.vtt), which must not
    # be offered. ?track=1 also gives the video a hidden <track> with the same address, which must
    # not show up twice. ?framed=1 puts the player in a frame from the server's other name. The
    # page reports to /fetched-subtitles/report, and each request for a subtitle file goes to
    # /test-state "fetched-subs" with its Referer and agent.
    port = handler.server.server_port
    if query.get("framed", [""])[0] == "1":
        rest = "&".join(f"{k}={quote(v[0])}" for k, v in query.items() if k != "framed")
        return page(
            "A player that fetches its subtitles, in a frame",
            f'<iframe src="//{other_host(handler)}:{port}/fetched-subtitles?{rest}" width=900 height=620'
            ' style="border:0" allow="fullscreen"></iframe>',
        )
    via = "xhr" if query.get("via", [""])[0] == "xhr" else "fetch"
    kind = query.get("file", ["token"])[0]
    address = {
        "vtt": "/fetched-subs/tr.vtt",
        "srt": "/fetched-subs/film.srt",
    }.get(kind, f"/fetched-subs/s?token={os.urandom(6).hex()}")
    track = (
        f"var t = document.createElement('track'); t.kind = 'subtitles'; t.label = 'Own'; t.src = {json.dumps(address)};"
        " v.appendChild(t); t.track.mode = 'hidden';"
        if query.get("track", [""])[0] == "1"
        else ""
    )
    load = (
        "function load(url, then) { var x = new XMLHttpRequest(); x.open('GET', url);"
        " x.onload = function () { then(x.responseText); }; x.send(); }"
        if via == "xhr"
        else "function load(url, then) { fetch(url).then(function (r) { return r.text(); }).then(then); }"
    )
    return page(
        "A player that fetches its subtitles",
        '<div style="position:relative;width:640px"><video id=v controls playsinline width=640 src="/test.mp4?subs=fetched"></video>'
        '<div id=drawn style="position:absolute;bottom:40px;width:100%;text-align:center;color:#fff;'
        'font-size:28px;text-shadow:0 0 4px #000"></div></div>'
        "<script>(function () { var v = document.getElementById('v');"
        f" {track} {load}"
        " function report(q) { fetch('/fetched-subtitles/report?' + q); }"
        " function seconds(x) { return x.replace(',', '.').split(':').reduce(function (a, b) { return a * 60 + parseFloat(b); }, 0); }"
        " load('/fetched-subs/thumbs.vtt', function () {"
        f" load({json.dumps(address)}, function (text) {{"
        " var cues = []; text.replace(/\\r/g, '').split(/\\n\\n+/).forEach(function (block) {"
        " var m = /([\\d:.,]+) --> ([\\d:.,]+)\\n([\\s\\S]*)/.exec(block); if (m) { cues.push([seconds(m[1]), seconds(m[2]), m[3]]); } });"
        " report('event=drawn&cues=' + cues.length + '&tracks=' + v.textTracks.length);"
        " v.addEventListener('timeupdate', function () { var now = v.currentTime, line = '';"
        " cues.forEach(function (c) { if (now >= c[0] && now < c[1]) { line = c[2]; } });"
        " document.getElementById('drawn').textContent = line; }); }); });"
        " })();</script>",
    )


@route("/video")
def video(handler, query):
    # /video?autoplay=1 starts muted and reports the video's state to the server log every two
    # seconds (/beacon), which shows whether a tab sent to the background stops its video.
    # /video?report=1 reports the same, plus the speed, without autoplay: it shows the position
    # and playbackRate the native player handed back.
    # /video?signed=1 adds a fresh token to the file's address on every load, as signed CDN
    # addresses do, which the resume position must survive.
    autoplay = query.get("autoplay", [""])[0] == "1"
    source = f"/test.mp4?token={os.urandom(6).hex()}" if query.get("signed", [""])[0] == "1" else "/test.mp4"
    report = (
        "<script>setInterval(function() { var v = document.getElementById('v');"
        "fetch('/beacon?paused=' + v.paused + '&t=' + v.currentTime.toFixed(1) + '&rate=' + v.playbackRate); }, 2000);"
        "</script>"
        if autoplay or query.get("report", [""])[0] == "1"
        else ""
    )
    return page(
        "Video with subtitles",
        f'<video id=v controls playsinline width=960 src="{source}"{" autoplay muted loop" if autoplay else ""}>'
        '<track kind=subtitles label="English" srclang=en src="/test.vtt" default></video>'
        "<p>Expect: Play Video or a held Play/Pause opens the native player at the page's time, "
        "with the subtitle lines and a Subtitles menu.</p>" + report,
    )


# Key events, the page's and its frame's, for Pointer Mode > Keyboard (C7): every keydown, keyup and keypress
# goes to /keys/report and is kept in order as /test-state "keys-events", with its key, code,
# keyCode, repeat, isTrusted, where it landed and its place in its document's order (seq). The latest state (clicks on the big button, the
# page's scrollY, what has focus) is /test-state "keys". The button fills the middle of the screen,
# where the pointer starts, so its clicks show whether a Select clicked (Hide Pointer When Idle,
# C3). ?focus=button or field focuses one at load; ?prevent=1 cancels every keydown, as a site with
# its own TV layout does; ?frame=1 adds a same-origin frame with a focusable button of its own.
KEYS_LOG = (
    "var seq = 0; function log(ev, where) {"
    " fetch('/keys/report?seq=' + (++seq) + '&event=' + ev.type + '&key=' + encodeURIComponent(ev.key) + '&code=' + ev.code"
    " + '&keyCode=' + ev.keyCode + '&repeat=' + ev.repeat + '&trusted=' + ev.isTrusted + '&where=' + where"
    " + '&target=' + (ev.target.id || ev.target.nodeName), {keepalive: true}); }"
)


@route("/keys")
def keys(handler, query):
    focus = query.get("focus", [""])[0]
    prevent = query.get("prevent", ["0"])[0] == "1"
    frame = (
        '<iframe id=fr src="/keys/frame" width=500 height=160 style="position:absolute;left:40px;top:900px"></iframe>'
        if query.get("frame", ["0"])[0] == "1"
        else ""
    )
    return page(
        "Keys",
        '<button id=b style="position:fixed;left:50%;top:50%;width:640px;height:320px;margin:-160px 0 0 -320px;'
        'font-size:40px">Clicks: <span id=n>0</span></button>'
        '<input id=f placeholder="A field" style="font-size:30px"><div style="height:4000px"></div>' + frame +
        "<script>var clicks = 0, n = document.getElementById('n');"
        + KEYS_LOG
        + " function state() { fetch('/keys/report?clicks=' + clicks + '&scrollY=' + Math.round(scrollY)"
        " + '&active=' + (document.activeElement ? document.activeElement.id || document.activeElement.nodeName : ''));"
        " }"
        " document.getElementById('b').addEventListener('click', function () { clicks++; n.textContent = clicks;"
        " state(); });"
        " ['keydown', 'keyup', 'keypress'].forEach(function (t) { addEventListener(t, function (ev) { log(ev, 'page');"
        + (" if (t === 'keydown') ev.preventDefault();" if prevent else "")
        + " state(); }, true); });"
        + (f" document.getElementById('{'b' if focus == 'button' else 'f'}').focus();" if focus in ("button", "field") else "")
        + " addEventListener('scroll', state); setInterval(state, 1000); state();</script>"
        "<p>Expect: in Pointer Mode Keyboard, each arrow and Select is listed as a key here.</p>",
    )


@route("/keys/frame")
def keys_frame(handler, query):
    return (
        "<!doctype html><button id=fb>Frame button</button><script>"
        + KEYS_LOG
        + " ['keydown', 'keyup'].forEach(function (t) { addEventListener(t, function (ev) { log(ev, 'frame'); }, true); });"
        " document.getElementById('fb').addEventListener('click', function () {"
        " fetch('/keys/report?event=click&where=frame&target=fb'); });</script>"
    )


# The page menu's Magnifier (C6): eleven small buttons in a row across the middle of the screen,
# where the pointer starts, each 14 points wide, their middles 27 points apart (t-5 to t5, t0 under
# the pointer). Sizes are in screen points whatever the page zoom: the page is the screen's width,
# so a point is 100vw / 1920. Each click reports what it hit (`hit=t1`, or `page` between them) and
# a count to /test-state "small-targets". At half speed three of Click Only's arrow steps reach t1,
# at full speed t2. As it is parsed the page reports `w`, the `innerWidth` its script reads (1097 at
# the default 175% zoom: FirstPageZoomTests), and `h`, its host. Every report also goes to the list
# "small-targets-log", with the page's own events: `ev=pageshow` (with `persisted`, 1 when the page
# came back from the back-forward cache), `ev=resize` and `ev=pagehide`, each with `w`, `h` and `t`
# (Date.now()). ?next=<address> puts a link to it over the middle of the screen, where the pointer
# starts (CrossSiteZoomTests). ?wait=<seconds> answers that late. /small-targets/redirect?to=<address> answers 302 to the address.
@route("/small-targets")
def small_targets(handler, query):
    def vw(points):
        return f"{points * 100 / 1920:.4f}vw"

    buttons = "".join(
        f'<button id=t{k} aria-label="Target {k}" style="position:fixed;left:calc(50% + {vw(27 * k - 7)});'
        f'top:calc(50% - {vw(7)});width:{vw(14)};height:{vw(14)};margin:0;padding:0;border:0;'
        f'background:{"#1a7f37" if k == 0 else "#c33"}"></button>'
        for k in range(-5, 6)
    )
    hold(handler.path, min(30, int(query.get("wait", ["0"])[0] or 0)))
    following = query.get("next", [""])[0]
    if following:
        buttons += (
            f'<a id=next href="{html.escape(following)}" style="position:fixed;left:30%;top:30%;width:40%;height:40%;'
            'z-index:1;background:#ddd;display:flex;align-items:center;justify-content:center">Next site</a>'
        )
    where = "&w=' + innerWidth + '&d=' + devicePixelRatio + '&h=' + location.host + '&t=' + Date.now() + '"
    return page(
        "Small targets",
        buttons
        + "<script>var n = 0;"
        " addEventListener('click', function (ev) { n++; "
        + pack_report("small-targets", "hit=' + (ev.target.id || 'page') + '&n=' + n + '&x=' + Math.round(ev.clientX) + '&y=' + Math.round(ev.clientY) + '")
        + "; }); "
        + pack_report("small-targets", "hit=none&n=0" + where)
        + "; function note(q) { fetch('/small-targets/report?' + q, {keepalive: true}); }"
        " addEventListener('pageshow', function (ev) { note('ev=pageshow&persisted=' + (ev.persisted ? 1 : 0) + '"
        + where
        + "'); }); addEventListener('resize', function () { note('ev=resize"
        + where
        + "'); }); addEventListener('pagehide', function () { note('ev=pagehide"
        + where
        + "'); });</script>"
        "<p>Expect: with the page menu's Magnifier on, the lens shows these buttons twice their size beside "
        "the pointer, and three steps of the arrows in Click Only reach the next button.</p>",
    )


# A game controller on a page (C2) and a page game reading it (C46). The button sits right of the
# middle, away from where the pointer starts, so only a pointer moved onto it hovers it (`over`) and
# a Select there clicks it (`clicks`). With ?poll=1 the page reads navigator.getGamepads() every
# frame, as a game does, and reports the first pad it sees: `pads` (how many), `id`, `mapping`,
# `axes` and `pressed` (the pressed buttons' indexes), and `connected` (gamepadconnected events).
# Everything is /test-state "gamepad".
@route("/gamepad")
def gamepad(handler, query):
    poll = query.get("poll", ["0"])[0] == "1"
    return page(
        "Game controller",
        '<button id=b style="position:fixed;left:62%;top:25%;width:30%;height:50%;font-size:40px">'
        "Clicks: <span id=n>0</span></button>"
        "<p id=p>Pads: none</p>"
        "<script>var s = {clicks: 0, over: 0, pads: 0, id: '', mapping: '', axes: '', pressed: '', connected: 0},"
        " sent = '', b = document.getElementById('b');"
        " function report() { var q = Object.keys(s).map(function (k) { return k + '=' + encodeURIComponent(s[k]); }).join('&');"
        " if (q === sent) return; sent = q; fetch('/gamepad/report?' + q); }"
        " b.addEventListener('click', function () { s.clicks++; document.getElementById('n').textContent = s.clicks; report(); });"
        " b.addEventListener('mouseover', function () { s.over = 1; report(); });"
        " addEventListener('gamepadconnected', function () { s.connected++; report(); });"
        + (
            " function read() { var list = navigator.getGamepads(), first = null, count = 0;"
            " for (var i = 0; i < list.length; i++) if (list[i]) { count++; if (!first) first = list[i]; }"
            " s.pads = count; if (first) { s.id = first.id; s.mapping = first.mapping;"
            " s.axes = first.axes.map(function (v) { return Math.round(v * 100) / 100; }).join(',');"
            " s.pressed = first.buttons.map(function (x, i) { return x.pressed ? i : -1; })"
            ".filter(function (i) { return i >= 0; }).join(','); }"
            " document.getElementById('p').textContent = 'Pads: ' + count + ' ' + s.id + ' ' + s.axes;"
            " report(); requestAnimationFrame(read); } requestAnimationFrame(read);"
            if poll
            else ""
        )
        + " report(); setInterval(function () { sent = ''; report(); }, 1000);</script>"
        "<p>Expect: the left stick moves the pointer onto the button and A clicks it. With ?poll=1 the "
        "page lists the controller as a standard gamepad and the stick leaves the pointer still.</p>",
    )


@route("/video-end")
def video_end(handler, query):
    # C60: a video played to its end in the native player. The 6-second video ends soon after Play
    # Video; the player must close by itself and hand the end back, and the page must see its video
    # end (an `ended` event, which a site's next-episode or replay screen waits for). The page
    # reports its time, whether it is paused, its duration and how many `ended` events it saw every
    # second (/test-state "video-end").
    return page(
        "A short video played to its end",
        '<video id=v controls playsinline preload=auto width=960 src="/test-ad.mp4"></video>'
        "<script>var v = document.getElementById('v'), ended = 0;"
        " function report() { "
        + pack_report(
            "video-end",
            "t=' + v.currentTime.toFixed(1) + '&paused=' + v.paused + '&d=' + (v.duration || 0).toFixed(1)"
            " + '&ended=' + ended + '",
        )
        + "; }"
        " v.addEventListener('ended', function () { ended++; report(); }); setInterval(report, 1000);</script>"
        "<p>Expect: Play Video plays the 6 s video, then the player closes by itself, the page's video is "
        "at its end and the page counted one <code>ended</code>.</p>",
    )


@route("/frames")
def frames(handler, query):
    # A same-origin frame with a text field and a button, and a web component whose button sits
    # in an open shadow root. Each reports to the server log (/beacon), so a check needs no
    # screenshot. The frame sits away from the page's corner, so its offset matters.
    # ?cross=1 loads the frame from the server's other name (another origin), ?cross=2 also nests
    # a frame from the first name inside it: clicks then reach them only through the browser's
    # frame routing, and the button reports where the click landed and whether it was trusted.
    cross = query.get("cross", ["0"])[0]
    port = handler.server.server_port
    if cross in ("1", "2"):
        inner = f"//{other_host(handler)}:{port}/frame-inner?nest={1 if cross == '2' else 0}&back={html.escape(handler.headers.get('Host') or '')}"
    else:
        inner = "/frame-inner"
    return page(
        "Frames and shadow roots",
        f'<iframe src="{inner}" style="margin-left:300px; width:900px; height:{560 if cross == "2" else 300}px; '
        'border:6px solid #888; padding:10px"></iframe>'
        "<p><shadow-button></shadow-button></p>"
        "<script>customElements.define('shadow-button', class extends HTMLElement { constructor() { super();"
        "var root = this.attachShadow({mode: 'open'}); var b = document.createElement('button');"
        "b.textContent = 'Button in a shadow root'; b.style.fontSize = '32px'; b.style.marginLeft = '600px';"
        "b.onclick = function() { fetch('/beacon?shadow=click'); b.textContent = 'Shadow button clicked'; };"
        "root.appendChild(b); } });</script>"
        "<p>Expect: the field in the frame opens the keyboard and its text reaches the log "
        "(<code>frame=input</code>); both buttons report a click. With <code>?cross=1</code> the "
        "frame's button reports <code>frame=click</code> with its origin; its field gets focus but "
        "no keyboard.</p>",
    )


@route("/frame-inner")
def frame_inner(handler, query):
    # ?nest=1 adds a frame from the name in ?back (the page's own origin), one level further down.
    nest = ""
    back = query.get("back", [""])[0]
    if query.get("nest", ["0"])[0] == "1" and re.fullmatch(r"[A-Za-z0-9.\-]+(:\d+)?", back):
        nest = (
            f'<br><iframe src="//{back}/frame-inner" style="width:700px; height:220px; border:4px solid #4a90e2; '
            'margin-left:60px"></iframe>'
        )
    return (
        "<!doctype html><html><head><meta charset=utf-8><style>body{font:28px sans-serif;margin:20px}"
        "input,button{font-size:28px;margin:8px}</style></head><body>"
        "<input id=f placeholder='Field in a frame'> <button id=b>Button in a frame</button>" + nest +
        "<script>document.getElementById('b').onclick = function(e) { fetch('/beacon?frame=click&origin=' + "
        "encodeURIComponent(location.host) + '&trusted=' + e.isTrusted + '&x=' + Math.round(e.clientX) + "
        "'&y=' + Math.round(e.clientY)); this.textContent = 'Clicked ' + Math.round(e.clientX) + ',' + "
        "Math.round(e.clientY); };"
        "document.getElementById('f').addEventListener('change', function(e) {"
        "fetch('/beacon?frame=input&v=' + encodeURIComponent(e.target.value)); });</script></body></html>"
    )


@route("/drag")
def drag(handler, query):
    # Three things to drag, each reporting to the server log (/beacon): a range slider, a box
    # moved by mouse handlers (it starts under the pointer, in the middle of the screen), and a
    # canvas that draws a stroke. The box and the canvas only move while buttons === 1, as real
    # drag code checks.
    return page(
        "Drag",
        '<input id=range type=range min=0 max=100 value=10 style="position:fixed; left:5%; top:28%; width:30%; height:40px">'
        '<div id=box style="position:fixed; left:50%; top:50%; width:120px; height:120px; margin:-60px 0 0 -60px; '
        'background:#4a90e2; cursor:grab; color:#fff; font-size:24px; display:flex; align-items:center; '
        'justify-content:center; user-select:none">Box</div>'
        '<canvas id=canvas width=300 height=180 style="position:fixed; right:2%; top:58%; border:3px solid #888; '
        'background:#fafafa"></canvas>'
        "<script>"
        "function beacon(q) { fetch('/beacon?' + q); }"
        "var range = document.getElementById('range');"
        "range.addEventListener('input', function() { beacon('drag=range-input&v=' + range.value); });"
        "range.addEventListener('change', function() { beacon('drag=range-change&v=' + range.value); });"
        "var box = document.getElementById('box'), start = null, moves = 0;"
        "box.addEventListener('mousedown', function(e) { start = {x: e.clientX, y: e.clientY, l: box.offsetLeft, "
        "t: box.offsetTop}; moves = 0; beacon('drag=box-down'); });"
        "document.addEventListener('mousemove', function(e) { if (!start || e.buttons !== 1) { return; } moves++;"
        "box.style.left = (start.l + e.clientX - start.x + 60) + 'px'; box.style.top = (start.t + e.clientY - start.y + 60) + 'px'; });"
        "document.addEventListener('mouseup', function(e) { if (!start) { return; } beacon('drag=box-up&dx=' + "
        "Math.round(e.clientX - start.x) + '&dy=' + Math.round(e.clientY - start.y) + '&moves=' + moves); start = null; });"
        "var canvas = document.getElementById('canvas'), ctx = canvas.getContext('2d'), drawing = false, points = 0;"
        "ctx.lineWidth = 6; ctx.strokeStyle = '#d33';"
        "canvas.addEventListener('mousedown', function(e) { drawing = true; points = 1; ctx.beginPath(); "
        "ctx.moveTo(e.offsetX, e.offsetY); });"
        "canvas.addEventListener('mousemove', function(e) { if (!drawing || e.buttons !== 1) { return; } points++; "
        "ctx.lineTo(e.offsetX, e.offsetY); ctx.stroke(); });"
        "document.addEventListener('mouseup', function() { if (drawing) { beacon('drag=canvas&points=' + points); } "
        "drawing = false; });"
        "</script>"
        "<p style=\"margin-top:60%\">Expect: click and hold on the box, the slider or the canvas starts a drag "
        "(\"Dragging — click to drop\"); moving drags it and a click drops it. The log shows "
        "<code>drag=box-up</code> with the distance and moves, <code>drag=range-change</code> with the value, "
        "and <code>drag=canvas</code> with the points drawn.</p>",
    )


@route("/dblclick")
def dblclick(handler, query):
    # The pad sits where the pointer starts. Each click reports its detail and where it landed,
    # a dblclick reports itself; the link gets its address only in a mousemove handler, so a
    # click without a mousemove before it goes nowhere.
    return page(
        "Clicks and double clicks",
        '<div id=pad style="position:fixed; left:50%; top:50%; transform:translate(-50%,-50%); width:600px; '
        'height:260px; background:#dde; font-size:32px; display:flex; align-items:center; justify-content:center">'
        "Click or double-click here</div>"
        '<p><a id=late href="#">A link whose address is set on mousemove</a></p>'
        "<script>var pad = document.getElementById('pad');"
        "pad.addEventListener('click', function(e) { fetch('/beacon?click=' + e.detail + '&x=' + Math.round(e.offsetX) + "
        "'&trusted=' + e.isTrusted); });"
        "pad.addEventListener('dblclick', function(e) { pad.textContent = 'Double click!'; "
        "fetch('/beacon?dblclick=' + e.detail); });"
        "document.getElementById('late').addEventListener('mousemove', function() { this.href = '/beacon?href=set-on-mousemove'; });"
        "</script><p>Expect: one click logs <code>click=1</code>; two quick clicks log <code>click=1</code>, "
        "<code>click=2</code> and <code>dblclick=2</code>. The link logs <code>href=set-on-mousemove</code>.</p>",
    )


@route("/late-button")
def late_button(handler, query):
    # A button appears in the middle of the screen, where the pointer starts, 3 s after the load.
    # The pointer is not moved, so only a hover check after a page change can light it up.
    return page(
        "A button that appears late",
        "<p>Expect: after 3 seconds a button appears under the resting pointer, and the pointer "
        "shows it is over something clickable without moving.</p>"
        "<script>setTimeout(function() { var b = document.createElement('button'); b.textContent = 'Late button';"
        "b.style.cssText = 'position:fixed; left:50%; top:50%; transform:translate(-50%,-50%); font-size:40px; "
        "padding:40px 80px'; document.body.appendChild(b); }, 3000);</script>",
    )


@route("/late-title")
def late_title(handler, query):
    # No <title> at load; script sets one two seconds later, after the load has finished.
    return (
        "<!doctype html><html><head><meta charset=utf-8></head><body style=\"font: 28px sans-serif; margin: 60px\">"
        "<h1>Late title</h1><p>Expect: after two seconds the tab and its history entry are titled "
        "\"Late Title Arrived\".</p><script>setTimeout(function() { document.title = 'Late Title Arrived'; }, 2000);"
        "</script></body></html>"
    )


@route("/frame-video")
def frame_video(handler, query):
    # ?report=1: the framed video reports whether it is paused and its time every second to
    # /frame-video/report (/test-state), so a check sees the hand-back reach the frame.
    report = "?report=1" if query.get("report", [""])[0] == "1" else ""
    return page(
        "Video in a frame",
        f'<iframe src="/video-frame{report}" width=1000 height=600 style="border:0"></iframe>'
        "<p>Expect: Play Video reaches the framed video; the page stays as it was after.</p>",
    )


@route("/video-frame")
def video_frame(handler, query):
    report = (
        "<script>setInterval(function() { var v = document.querySelector('video');"
        "fetch('/frame-video/report?paused=' + v.paused + '&t=' + v.currentTime.toFixed(1)); }, 1000);</script>"
        if query.get("report", [""])[0] == "1"
        else ""
    )
    return (
        "<!doctype html><body style='margin:0'>"
        '<video controls playsinline width=960 src="/test.mp4">'
        '<track kind=subtitles label="English" srclang=en src="/test.vtt"></video>' + report + "</body>"
    )


@route("/fullscreen")
def fullscreen(handler, query):
    # Two custom players (no native controls) in one stage, like a site's own player. Player 1's
    # button and a double click on it ask for full screen on player 1's container; player 2's
    # button and double click ask on the stage, which holds both videos, so the browser must take
    # the video of the player that was pressed. Each step goes to the server log (/beacon?fs=...).
    def player(n, target):
        return (
            f'<div id=p{n} class=player style="display:inline-block; vertical-align:top; width:360px; '
            f'margin:0 20px 20px 0; background:#000"><video id=v{n} playsinline width=360 '
            f'src="/test.mp4?player={n}"></video><div style="background:#333; padding:6px">'
            f'<button onclick="toggle({n})">Play</button>'
            f'<button onclick="full({n}, {target})">Full</button></div></div>'
        )

    players = player(1, "document.getElementById('p1')") + player(2, "document.getElementById('stage')")
    # ?anyclick=1: a click anywhere outside the buttons asks for player 1's full screen, so a UI
    # test can ask from where the pointer starts (the middle of the screen); the title says what
    # is full screen, which the menu's header shows.
    anyclick = (
        "document.addEventListener('click', function(e) { if (!document.fullscreenElement && "
        "!(e.target.closest && e.target.closest('button'))) { full(1, document.getElementById('p1')); } });"
        "document.addEventListener('fullscreenchange', function() { var e = document.fullscreenElement;"
        "document.title = 'Full screen: ' + (e ? e.id : 'none'); });"
        if query.get("anyclick", [""])[0] == "1"
        else ""
    )
    # ?time=1: the videos load ahead (preload=auto), and each seek adds the video's new time to the
    # title ("Full screen: p1 at 10"), for the UI test of Left and Right in full screen (C19).
    if query.get("time", [""])[0] == "1":
        anyclick += (
            "document.querySelectorAll('video').forEach(function(v) { v.preload = 'auto'; v.load(); });"
            "document.addEventListener('seeked', function(e) { var v = e.target;"
            "document.title = document.title.split(' at ')[0] + ' at ' + Math.round(v.currentTime);"
            "beacon('seeked&video=' + v.id + '&t=' + v.currentTime.toFixed(1)); }, true);"
        )
    return page(
        "Full-screen requests",
        f"<div id=stage>{players}</div>"
        "<p id=state>fullscreenEnabled: <span id=fe></span></p>"
        "<script>function beacon(q) { fetch('/beacon?fs=' + q); }"
        "document.getElementById('fe').textContent = String(document.fullscreenEnabled);"
        "beacon('enabled-' + document.fullscreenEnabled + '&element=' + document.fullscreenElement);"
        "function toggle(n) { var v = document.getElementById('v' + n); if (v.paused) { v.play(); } else { v.pause(); } }"
        "function full(n, el) { beacon('request&player=' + n + '&target=' + el.id);"
        "var r = el.requestFullscreen ? el.requestFullscreen() : (el.webkitRequestFullscreen(), null);"
        "if (r && r.then) { r.then(function() { beacon('resolved&player=' + n); },"
        "function(e) { beacon('rejected&player=' + n + '&e=' + encodeURIComponent(e)); }); } }"
        "document.getElementById('p1').addEventListener('dblclick', function() { beacon('dblclick&player=1'); full(1, this); });"
        "document.getElementById('p2').addEventListener('dblclick', function() {"
        "beacon('dblclick&player=2'); full(2, document.getElementById('stage')); });"
        "document.addEventListener('fullscreenchange', function() { var e = document.fullscreenElement;"
        "beacon('change&element=' + (e ? e.id : 'none')); });"
        f"{anyclick}</script>"
        "<p>Expect: each Full button, and a double click on either player, opens the native player with "
        "that player's video (the log shows <code>/test.mp4?player=N</code> from the player). With element "
        "full screen the page goes full screen under the player (<code>fs=change&amp;element=p1</code>) and "
        "comes back when it closes (<code>element=none</code>).</p>",
    )


@route("/page-fullscreen")
def page_fullscreen(handler, query):
    # A box with no video that asks for full screen, with buttons to click while it is full
    # screen. Every step goes to the server log (/beacon?pfs=...). With ?long=1 the box holds
    # more text than the screen and scrolls on its own while full screen (pfs=scroll&top=...).
    long = query.get("long", [""])[0] == "1"
    # ?anyclick=1: a click anywhere outside the buttons asks for the box's full screen, and the
    # title says what is full screen (UI tests).
    anyclick = (
        "document.addEventListener('click', function(e) { if (!document.fullscreenElement && "
        "!(e.target.closest && e.target.closest('button'))) { go(); } });"
        "document.addEventListener('fullscreenchange', function() { var e = document.fullscreenElement;"
        "document.title = 'Full screen: ' + (e ? e.id : 'none'); });"
        if query.get("anyclick", [""])[0] == "1"
        else ""
    )
    lines = "".join(f"<p>Line {n} of the long box.</p>" for n in range(1, 61)) if long else ""
    return page(
        "Page full screen",
        '<div id=box style="background:#234; color:#fff; padding:40px; width:700px; overflow:auto">'
        "<p>A box that goes full screen.</p>"
        '<button id=enter onclick="go()">Full Screen</button> '
        '<button id=inside onclick="hit()">Click me</button> '
        '<button id=leave onclick="document.exitFullscreen()">Exit Full Screen</button>'
        f"<p id=count>clicks: 0</p>{lines}</div>"
        "<script>var clicks = 0, lastTop = 0; function beacon(q) { fetch('/beacon?pfs=' + q); }"
        "document.getElementById('box').addEventListener('scroll', function() { var t = Math.round(this.scrollTop);"
        "if (Math.abs(t - lastTop) >= 100) { lastTop = t; beacon('scroll&top=' + t); } });"
        "function go() { beacon('request'); document.getElementById('box').requestFullscreen().then("
        "function() { beacon('resolved'); }, function(e) { beacon('rejected&e=' + encodeURIComponent(e)); }); }"
        "function hit() { clicks++; document.getElementById('count').textContent = 'clicks: ' + clicks;"
        "beacon('click&n=' + clicks + '&full=' + !!document.fullscreenElement); }"
        "document.addEventListener('fullscreenchange', function() { var e = document.fullscreenElement;"
        "beacon('change&element=' + (e ? e.id : 'none')); });"
        f"beacon('enabled-' + document.fullscreenEnabled);{anyclick}</script>"
        "<p>Expect: Full Screen fills the screen with the box (<code>pfs=change&amp;element=box</code>); "
        "the pointer clicks Click me there (<code>pfs=click&amp;full=true</code>); Menu, or Exit Full "
        "Screen, brings the page back (<code>element=none</code>).</p>",
    )


@route("/shadow")
def shadow(handler, query):
    # Two web components, one with an open shadow root and one with a closed one, each holding a
    # button and a text field in the middle of the screen. Clicks and field changes go to the
    # server log (/beacon?shadow=...), so a check needs no screenshot.
    def component(name, mode):
        return (
            f"customElements.define('{name}', class extends HTMLElement {{ constructor() {{ super();"
            f"var root = this.attachShadow({{mode: '{mode}'}}); var b = document.createElement('button');"
            f"b.textContent = 'Button in a {mode} shadow root'; b.style.cssText = 'font-size:32px;margin:20px';"
            f"b.onclick = function() {{ fetch('/beacon?shadow={mode}-click'); b.textContent = '{mode}: clicked'; }};"
            f"var f = document.createElement('input'); f.placeholder = 'Field in a {mode} shadow root';"
            f"f.style.cssText = 'font-size:28px;margin:20px';"
            f"f.addEventListener('change', function() {{ fetch('/beacon?shadow={mode}-input&v=' + "
            f"encodeURIComponent(f.value)); }}); root.appendChild(b); root.appendChild(f); }} }});"
        )

    return page(
        "Shadow roots",
        '<div style="margin:120px 0 0 500px"><open-part></open-part><br><closed-part></closed-part></div>'
        f"<script>{component('open-part', 'open')}{component('closed-part', 'closed')}"
        "document.addEventListener('click', function(e) { fetch('/beacon?shadow=document-click&target=' + "
        "e.target.tagName.toLowerCase()); });</script>"
        "<p>Expect: each button reports <code>shadow=open-click</code> or <code>closed-click</code>; a "
        "field opens the keyboard and its text arrives as <code>closed-input</code>. On a WebKit without "
        "closed-root access, the closed component's clicks land on its host (<code>target=closed-part</code>).</p>",
    )


@route("/shadow-video")
def shadow_video(handler, query):
    # A film inside a web component's shadow root, where the document's querySelectorAll does not
    # look and its media events do not reach (they are not composed), as the Internet Archive's
    # <play-av> holds its JW Player video (docs/bugs/2026-12-06-play-video-misses-internet-archive-player.md).
    # The player box (960 x 540, centred, so the pointer's start is on its Play button) holds the
    # video and a Play button; a click anywhere but a link plays the film, as /play-native does.
    # Every second /shadow-video/report gets the video's state, `kind`, `plays` and `clicks`.
    # ?kind=open (default): one component with an open shadow root.
    # ?kind=closed: the same with a closed root.
    # ?kind=nested: the film's component (open) inside another component's open root.
    # ?kind=frame: the open component in a same-origin frame.
    # ?kind=late: no component until the click, which makes it and plays (a player that builds
    #   itself when asked).
    # &lazy=1: the video gets its address only from the click, so a Select on a site set to Open
    #   the Native Player leaves the click to the page and the start opens the native player.
    # &slow=N: the film's host answers its first request N seconds late, so it plays (`playing`)
    #   well after the click, as the Internet Archive's film did in the simulator.
    # Add &run=<new> so no saved resume position from an earlier run moves the player's start.
    kinds = ("open", "closed", "nested", "frame", "late")
    kind = query.get("kind", ["open"])[0]
    kind = kind if kind in kinds else "open"
    lazy = query.get("lazy", [""])[0] == "1"
    run = quote(query.get("run", [""])[0], safe="")
    slow = query.get("slow", [""])[0]
    slow = f"&slow={slow}" if slow.isdigit() else ""
    if kind == "frame":
        inner = f"/shadow-video?kind=open&lazy={'1' if lazy else '0'}&run={run}&as=frame"
        return page(
            "Film in a web component in a frame",
            f'<iframe src="{html.escape(inner)}" style="border:0; width:100%; height:760px"></iframe>'
            "<p>Expect: Play Video and the start reach the film in the frame's component.</p>",
        )
    mode = "closed" if kind == "closed" else "open"
    named = query.get("as", [kind])[0]
    named = named if named in kinds else kind
    film = f"/test-film.mp4?shadow-video={named}&run={run}{slow}"
    src = "" if lazy else f" src={film}"
    component = (
        "customElements.define('x-film', class extends HTMLElement { constructor() { super();"
        f" var root = this.attachShadow({{mode: '{mode}'}});"
        " root.innerHTML = '<div class=player style=\"position:relative; width:960px; height:540px; margin:0 auto; background:#000\">'"
        f" + '<video playsinline width=960 height=540{src}></video>'"
        " + '<button id=play style=\"position:absolute; left:430px; top:240px; width:100px; height:60px\">Play</button></div>';"
        " film = root.querySelector('video'); film.addEventListener('play', function() { plays++; }); } });"
    )
    shell = (
        "customElements.define('x-shell', class extends HTMLElement { constructor() { super();"
        " this.attachShadow({mode: 'open'}).innerHTML = '<section><x-film></x-film></section>'; } });"
    )
    markup = {"nested": "<x-shell></x-shell>", "late": "<div id=slot></div>"}.get(kind, "<x-film></x-film>")
    play = f"if (!film.getAttribute('src')) {{ film.src = '{film}'; }} film.play().catch(function() {{}});"
    if kind == "late":
        play = f"if (!film) {{ document.getElementById('slot').appendChild(document.createElement('x-film')); }} {play}"
    return page(
        "Film in a web component",
        f"{markup}<p id=s></p>"
        f"<script>var film = null, plays = 0, clicks = 0; {component}{shell}"
        "document.addEventListener('click', function(e) { if (e.target.closest && e.target.closest('a')) { return; }"
        f" clicks++; {play} }});{PLAYBACK_REPORT}"
        "function start() { if (!film) { return setTimeout(start, 200); }"
        f" wbReport('shadow-video', film, function() {{ return {{kind: '{named}', plays: plays, clicks: clicks}}; }}); }}"
        "start();</script>"
        "<p>Expect: Play Video plays the film in the native player, and closing it leaves the film paused at "
        "the player's time. With When You Start a Video set to Open the Native Player, the film the click "
        "starts (&amp;lazy=1, or ?kind=late) opens in the native player.</p>",
    )


@route("/session-storage")
def session_storage(handler, query):
    # Counts its visits in sessionStorage, reports the count (/beacon?ss=N) and moves on to /find
    # a second later, so the tab has a page to go back to. After a relaunch, Back to this page
    # reports the next count only when the tab's session storage came back with its history.
    return page(
        "Session storage",
        "<p id=n></p><script>var n = (parseInt(sessionStorage.getItem('n'), 10) || 0) + 1;"
        "sessionStorage.setItem('n', String(n)); document.getElementById('n').textContent = 'visit ' + n;"
        "fetch('/beacon?ss=' + n); if (!location.search) { setTimeout(function() {"
        "location.href = '/find?from=session-storage'; }, 1000); }</script>"
        "<p>Expect: <code>ss=1</code>, then /find. After a relaunch, Back returns here with "
        "<code>ss=2</code>.</p>",
    )


@route("/multi-video")
def multi_video(handler, query):
    # Which video Play Video and a held Play/Pause take: A is the largest and paused, C a small
    # muted looping preview that plays, B smaller and paused with a control bar under it. Each
    # file has its own query, so the server log shows which one the native player fetched.
    return page(
        "Several videos",
        '<video playsinline width=600 src="/test.mp4?video=A" style="display:block"></video>'
        '<p>A: the largest, paused.</p>'
        '<div style="display:flex; gap:30px; align-items:flex-start">'
        '<div><video playsinline width=400 src="/test.mp4?video=B" style="display:block"></video>'
        '<div style="width:400px; height:44px; background:#333; color:#fff; line-height:44px">'
        "&nbsp;B's control bar</div></div>"
        '<div><video playsinline autoplay muted loop width=160 src="/test.mp4?video=C"></video>'
        "<p>C: a muted loop</p></div></div>"
        "<p>Expect: Play Video plays A (not the playing preview C). With the pointer on B's control bar, "
        "a held Play/Pause plays B.</p>",
    )


@route("/lazy-video")
def lazy_video(handler, query):
    # Players that give their video a source only when asked to play. ?kind=overlay: a play
    # overlay sets the source 0.3 s after it is clicked. ?kind=preload: a preload=none video that
    # sets its source on its own play event. ?kind=nested: a play icon inside an icon container
    # (JW Player's markup, docs/bugs/2026-12-18-play-video-clicks-the-icon-container.md); only the
    # inner icon listens, and reports `clicked=inner` (/test-state "lazy-video"). Without help, Play
    # Video finds no source in any of them.
    kind = query.get("kind", ["overlay"])[0]
    if kind == "nested":
        body = (
            '<div style="position:relative; width:640px; height:360px; background:#000">'
            "<video id=v playsinline width=640 height=360></video>"
            '<div class="player-display-icon-container" style="position:absolute; left:220px; top:120px; '
            'width:200px; height:120px">'
            '<div class=player-icon role=button aria-label="Play" tabindex=0 style="position:absolute; left:40px; '
            'top:20px; width:120px; height:80px; background:#fff; font-size:40px; text-align:center">&#9654;</div>'
            "</div></div>"
            "<script>var v = document.getElementById('v'), icon = document.querySelector('.player-icon');"
            "icon.addEventListener('click', function() { "
            + pack_report("lazy-video", "clicked=inner")
            + "; v.src = '/test.mp4?lazy=nested'; v.play(); icon.parentNode.style.display = 'none'; });"
            "</script>"
            "<p>Expect: Play Video clicks the inner icon and plays the video (/test-state "
            "<code>lazy-video</code> says <code>clicked=inner</code>).</p>"
        )
    elif kind == "preload":
        body = (
            "<video id=v playsinline preload=none width=640 height=360 style=background:#000></video>"
            "<script>var v = document.getElementById('v');"
            "v.addEventListener('play', function() { if (!v.getAttribute('src')) {"
            "v.src = '/test.mp4?lazy=primed'; fetch('/beacon?lazy=play-event'); } });</script>"
            "<p>Expect: Play Video plays it (the log shows <code>lazy=play-event</code>, then "
            "<code>/test.mp4?lazy=primed</code>).</p>"
        )
    else:
        body = (
            '<div style="position:relative; width:640px; height:360px; background:#000">'
            "<video id=v playsinline width=640 height=360></video>"
            '<button class=play-overlay aria-label="Play video" style="position:absolute; left:260px; top:140px; '
            'width:120px; height:80px; font-size:40px">&#9654;</button></div>'
            "<script>var v = document.getElementById('v'), b = document.querySelector('.play-overlay');"
            "b.addEventListener('click', function() { fetch('/beacon?lazy=overlay-clicked');"
            "setTimeout(function() { v.src = '/test.mp4?lazy=overlay'; v.play(); b.style.display = 'none'; }, 300); });"
            "</script>"
            "<p>Expect: Play Video clicks the overlay and plays the video (the log shows "
            "<code>lazy=overlay-clicked</code>, then <code>/test.mp4?lazy=overlay</code>).</p>"
        )
    return page("Video without a source until played", body)


@route("/site-captions")
def site_captions(handler, query):
    # A player that hides the video's text track and would draw the cues itself; only its captions
    # button (class subtitles-button--enabled) says captions are on. ?button=off leaves the class
    # out, which shows whether the system's own captions setting is on.
    state = "" if query.get("button", [""])[0] == "off" else " subtitles-button--enabled"
    return page(
        "Captions the site draws",
        "<video id=v playsinline controls width=640 src=\"/test.mp4?captions=site\">"
        "<track kind=subtitles label=English srclang=en src=/test.vtt></video>"
        f'<div><button class="player-subtitles-button{state}">CC</button></div>'
        "<p>Expect: Play Video shows \"First subtitle line\" from 1 s, with the system's captions setting off.</p>",
    )


@route("/broken-video")
def broken_video(handler, query):
    return page(
        "A video that cannot play",
        '<video playsinline controls width=640 height=360 src="/broken.mp4" style="background:#000"></video>'
        "<p>Expect: Play Video opens the player, which shows an alert with the reason and the host; OK "
        "closes it.</p>",
    )


def pack_report(name, query):
    """`fetch('/<name>/report?…')` from a page of the video-site pack, kept for /test-state."""
    return f"fetch('/{name}/report?{query}')"


@route("/redirects")
def redirects(handler, query):
    # Block Automatic Redirects (C55). Each kind sends the page to the server's other name (another
    # site) in its own way; the page it lands on reports `landed=<kind>` (/test-state "redirects").
    # timer: 1.5 s after load; timer-click: a timer that clicks a hidden link; script: at once,
    # on load; meta: a refresh tag after 1 s; click: a
    # button in the middle whose click sets location; signin: a link in the middle to a "provider"
    # on the other name that sends the user back to this host 1 s after it loads, by script, as a
    # signed-in provider does (signin-post: by a form it posts itself, as SAML does).
    kind = query.get("kind", ["timer"])[0]
    port = handler.server.server_port
    me = (handler.headers.get("Host") or f"127.0.0.1:{port}").rsplit(":", 1)[0]
    other = f"//{other_host(handler)}:{port}"
    target = f"{other}/redirect-landed?kind={html.escape(kind)}"
    center = (
        'style="position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); font-size:36px; padding:20px"'
    )
    head = ""
    body = ""
    if kind == "timer":
        body = f"<script>setTimeout(function() {{ location.href = '{target}'; }}, 1500);</script>"
    elif kind == "script":
        body = f"<script>location.replace('{target}');</script>"
    elif kind == "timer-click":
        # A timer that clicks a link by script: WebKit reports it as a link activation.
        body = (
            f"<a id=hidden href='{target}' style='display:none'>x</a>"
            "<script>setTimeout(function() { document.getElementById('hidden').click(); }, 1500);</script>"
        )
    elif kind == "meta":
        head = f'<meta http-equiv="refresh" content="1;url={target}">'
    elif kind == "click":
        body = f"<button id=go {center} onclick=\"location.href='{target}'\">Go to the other site</button>"
    elif kind in ("signin", "signin-post"):
        back = f"//{me}:{port}/redirect-done?kind={html.escape(kind)}"
        provider = f"{other}/redirect-provider?kind={html.escape(kind)}&back={back}"
        body = f'<a id=go {center} href="{provider}">Sign in with the provider</a>'
    return page(
        f"Redirects: {kind}",
        head + body + "<p>Expect with Block Automatic Redirects on: timer, script and meta stay on this page with "
        "a toast naming the other site; click and signin reach the page that reports <code>landed</code>.</p>",
    )


@route("/redirect-landed")
def redirect_landed(handler, query):
    kind = html.escape(query.get("kind", [""])[0])
    return page("Redirect landed", f"<p id=landed>Landed from {kind}</p><script>{pack_report('redirects', 'landed=' + kind)};</script>")


@route("/redirect-provider")
def redirect_provider(handler, query):
    kind = query.get("kind", ["signin"])[0]
    back = query.get("back", ["/"])[0]
    if kind == "signin-post":
        send = (
            f'<form id=f method=post action="{html.escape(back)}"><input type=hidden name=code value=1></form>'
            "<script>setTimeout(function() { document.getElementById('f').submit(); }, 1000);</script>"
        )
    else:
        send = f"<script>setTimeout(function() {{ location.href = {json.dumps(back)}; }}, 1000);</script>"
    return page("Provider", "<p>Signed in already: sending you back.</p>" + send)


@route("/redirect-done")
def redirect_done(handler, query):
    kind = html.escape(query.get("kind", [""])[0])
    return page("Signed in", f"<p>Back from the provider ({kind})</p><script>{pack_report('redirects', 'landed=' + kind)};</script>")


@route("/skip-controls")
def skip_controls(handler, query):
    # C23: the site's own Skip Intro and Next Episode controls, a German Skip Recap (a page's
    # language is not the app's), and what must not be pressed: a Skip Ad inside a frame from
    # another site (an ad's own), a Next Episode link to another site, and a heading that only
    # mentions the next episode. Pressing reports `pressed=<what>`.
    port = handler.server.server_port
    other = f"//{other_host(handler)}:{port}"
    if query.get("framed", [""])[0] == "1":
        # A film site whose player is embedded from another site, with Skip Intro and Next Episode
        # in that frame (C23, 2026-12-18), its own Skip Ad (not offered: an ad's creative draws
        # one too), and an ad's small frame from the same other site whose video fills it, with a
        # Next Episode button that must not be offered either.
        # Both frames sit at the top, so the whole player frame is in the viewport at any zoom.
        return page(
            "Skip controls in another site's player frame",
            f'<iframe src="{other}/skip-player-frame" width=640 height=360 '
            'style="border:0;position:absolute;left:0;top:0"></iframe>'
            f'<iframe src="{other}/skip-ad-video-frame" width=300 height=250 '
            'style="border:0;position:absolute;left:660px;top:0"></iframe>',
        )
    return page(
        "Skip controls",
        "<h2>Next episode airs on Friday</h2>"
        '<div style="position:relative; width:960px; height:400px; background:#222">'
        '<button id=intro style="position:absolute; right:30px; bottom:30px; font-size:30px" '
        f"onclick=\"{pack_report('skip-controls', 'pressed=intro')}\">Skip Intro</button>"
        '<button id=next style="position:absolute; left:30px; bottom:30px; font-size:30px" '
        f"onclick=\"{pack_report('skip-controls', 'pressed=next')}\">Sonraki Bölüm 5 sn</button>"
        '<button id=recap style="position:absolute; left:30px; top:30px; font-size:30px" '
        f"onclick=\"{pack_report('skip-controls', 'pressed=recap')}\">Rückblick überspringen</button></div>"
        f'<p><a href="{other}/redirect-landed?kind=ad">Next Episode</a> (a link to another site)</p>'
        f'<iframe src="{other}/skip-ad-frame" width=480 height=160></iframe>',
    )


@route("/skip-ad-frame")
def skip_ad_frame(handler, query):
    return (
        "<!doctype html><html><body style='margin:0;background:#fc0'>"
        f"<button style='font-size:30px;margin:40px' onclick=\"{pack_report('skip-controls', 'pressed=ad')}\">Skip Ad</button>"
        "</body></html>"
    )


@route("/skip-player-frame")
def skip_player_frame(handler, query):
    button = "position:absolute; font-size:30px"
    return (
        "<!doctype html><html><body style='margin:0;background:#000'>"
        "<video src='/test.mp4' preload=metadata playsinline muted style='position:absolute;inset:0;width:100%;height:100%'>"
        "</video>"
        f"<button style='{button}; right:30px; bottom:30px' onclick=\"{pack_report('skip-controls', 'pressed=frame-intro')}\">"
        "Skip Intro</button>"
        f"<button style='{button}; left:30px; bottom:30px' onclick=\"{pack_report('skip-controls', 'pressed=frame-next')}\">"
        "Next Episode</button>"
        f"<button style='{button}; left:30px; top:30px' onclick=\"{pack_report('skip-controls', 'pressed=frame-ad')}\">"
        "Skip Ad</button></body></html>"
    )


@route("/skip-ad-video-frame")
def skip_ad_video_frame(handler, query):
    return (
        "<!doctype html><html><body style='margin:0;background:#fc0'>"
        "<video src='/test.mp4' preload=metadata playsinline muted style='position:absolute;inset:0;width:100%;height:100%'>"
        "</video>"
        "<button style='position:absolute;font-size:20px;left:10px;bottom:10px' "
        f"onclick=\"{pack_report('skip-controls', 'pressed=ad-next')}\">Next Episode</button></body></html>"
    )


# C14: stand-ins of three players' public APIs, each drawing its subtitles itself from the one file
# it fetched, with its full list only in the player (JW Player's `getPlaylistItem().tracks`,
# video.js's `textTracks()`, PlayerJS's `subtitle` setup string). English and Turkish, the Turkish
# file at a tokenised address with no language in it, so only the player's name says what it is.
PLAYER_STANDINS = {
    "jw": (
        "<div id=player></div><script>(function () {"
        " var made = {};"
        " window.jwplayer = function (id) {"
        "  if (typeof id !== 'string') { return {}; }"
        "  if (made[id]) { return made[id]; }"
        "  var box = document.getElementById(id), api = {};"
        "  api.setup = function (config) {"
        "   var item = config.playlist[0], current = 0;"
        "   box.className = 'jwplayer jw-reset';"
        "   var media = document.createElement('div'); media.className = 'jw-media';"
        "   var v = document.createElement('video'); v.id = 'v'; v.controls = true; v.playsInline = true; v.width = 640;"
        "   v.src = item.file; media.appendChild(v); box.appendChild(media);"
        "   var captions = [{id: 'off', label: 'Off'}];"
        "   item.tracks.forEach(function (t, i) { if (t.kind === 'captions') { captions.push({id: String(i), label: t.label});"
        "    if (t['default']) { current = captions.length - 1; } } });"
        "   api.getPlaylistItem = function () { return item; };"
        "   api.getCaptionsList = function () { return captions; };"
        "   api.getCurrentCaptions = function () { return current; };"
        "   draw(v, item.tracks[current - 1].file);"
        "   return api; };"
        "  made[id] = api; return api; };"
        " })();"
        " jwplayer('player').setup({playlist: [{file: '/test.mp4?subs=player', tracks: ["
        "  {file: '/player-subs/en.vtt', label: 'English', kind: 'captions'},"
        "  {file: '/player-subs/s?token=TOKEN', label: 'Türkçe', kind: 'captions', 'default': true},"
        "  {file: '/player-subs/thumbs.vtt', kind: 'thumbnails'}]}]});"
        "</script>"
    ),
    "videojs": (
        "<div id=player class='video-js'><video id=v controls playsinline width=640 src='/test.mp4?subs=player'></video></div>"
        "<script>(function () {"
        " var box = document.getElementById('player'), v = document.getElementById('v');"
        " var tracks = [{src: '/player-subs/s?token=TOKEN', kind: 'subtitles', label: 'Türkçe', language: 'tr', mode: 'showing'},"
        "  {src: '/player-subs/en.vtt', kind: 'subtitles', label: 'English', language: 'en', mode: 'disabled'}];"
        " function TrackList() { var self = this; tracks.forEach(function (t, i) {"
        "  Object.defineProperty(self, i, {get: function () { return t; }}); });"
        "  Object.defineProperty(this, 'length', {get: function () { return tracks.length; }}); }"
        " box.player = {textTracks: function () { return new TrackList(); }};"
        " window.videojs = function () { return box.player; };"
        " videojs.getPlayer = function (el) { return el && el.player; };"
        " draw(v, tracks[0].src);"
        "})();</script>"
    ),
    "playerjs": (
        "<div id=player></div><script>"
        "function Playerjs(o) { var box = document.getElementById(o.id), v = document.createElement('video');"
        " v.id = 'v'; v.controls = true; v.playsInline = true; v.width = 640; v.src = o.file; box.appendChild(v);"
        " var chosen = null; o.subtitle.split(',').forEach(function (s) { var m = /\\[(.*)\\](.*)/.exec(s);"
        "  if (m && m[1] === o.default_subtitle) { chosen = m[2]; } });"
        " this.api = function () {}; if (chosen) { draw(v, chosen); } }"
        "</script><script>"
        'var player = new Playerjs({id:"player", file:"/test.mp4?subs=player",'
        ' subtitle:"[English]/player-subs/en.vtt,[Türkçe]/player-subs/s?token=TOKEN", default_subtitle:"Türkçe"});'
        "</script>"
    ),
}


@route("/player-captions")
def player_captions(handler, query):
    # C14: a page player that keeps its subtitle list to itself (?player=jw|videojs|playerjs) and
    # draws the shown language from the one file it fetched. ?framed=1 puts it in a frame from the
    # server's other name, as a film site embeds its player. Reports go to /player-captions/report
    # (/test-state "player-captions"), each subtitle file request to "player-subs" with its Referer.
    port = handler.server.server_port
    if query.get("framed", [""])[0] == "1":
        rest = "&".join(f"{k}={quote(v[0])}" for k, v in query.items() if k != "framed")
        return page(
            "A page player's subtitles, in a frame",
            f'<iframe src="//{other_host(handler)}:{port}/player-captions?{rest}" width=900 height=620'
            ' style="border:0" allow="fullscreen"></iframe>',
        )
    kind = query.get("player", ["jw"])[0]
    standin = PLAYER_STANDINS.get(kind, PLAYER_STANDINS["jw"]).replace("TOKEN", os.urandom(6).hex())
    return page(
        f"A page player's subtitles ({kind})",
        "<div id=drawn style='font-size:28px;color:#fff;background:#000;min-height:40px'></div>"
        "<script>"
        "function report(q) { fetch('/player-captions/report?' + q); }"
        "function draw(v, file) { fetch(file).then(function (r) { return r.text(); }).then(function (text) {"
        " var m = /([\\d:.]+) --> ([\\d:.]+)\\n(.*)/.exec(text);"
        " report('event=drawn&tracks=' + v.textTracks.length);"
        " v.addEventListener('timeupdate', function () {"
        "  document.getElementById('drawn').textContent = m ? m[3] : ''; }); }); }"
        "</script>" + standin,
    )


@route("/player-choices")
def player_choices(handler, query):
    # C15: a video with English and Turkish subtitles, neither shown by the page, so the player
    # starts with subtitles off unless it remembers a language.
    return page(
        "Player choices",
        '<video id=v controls playsinline width=960 src="/test.mp4">'
        '<track kind=subtitles label="English" srclang=en src="/choices-en.vtt">'
        '<track kind=subtitles label="Türkçe" srclang=tr src="/choices-tr.vtt"></video>'
        "<p>Expect: choose Türkçe in the player's Subtitles menu and close it; the next time the "
        "player opens it shows \"Turkish subtitle\" by itself.</p>",
    )


@route("/youtube-open")
def youtube_open(handler, query):
    # Open in YouTube, part b: YouTube's own Open App buttons. The middle button is the user's
    # (a click); ?timer=1 tries the same address by itself 1.5 s after load, which opens nothing.
    address = query.get("to", ["vnd.youtube://dQw4w9WgXcQ"])[0]
    timer = (
        f"<script>setTimeout(function() {{ location.href = {json.dumps(address)}; }}, 1500);</script>"
        if query.get("timer", [""])[0] == "1"
        else ""
    )
    return page(
        "Open the YouTube app",
        '<button id=open style="position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); '
        f'font-size:36px; padding:20px" onclick="location.href={html.escape(json.dumps(address))}">Open App</button>'
        + timer,
    )


@route("/sponsorblock")
def sponsorblock(handler, query):
    # Test page 57: a YouTube-like video page for Skip Sponsored Segments. With
    # -WBTestSponsorBlock <this server> the app takes ?v= as the video's id and asks this server's
    # /api/skipSegments/<prefix> stub, which marks 8 s to 16 s of the video as a sponsor read.
    # ?v=aqz-KE-bpKQ has its read at the very end, 24 s to 30 s. ?t= starts the video there.
    start = int(query.get("t", ["0"])[0])
    return page(
        "SponsorBlock",
        f'<video id=v controls playsinline width=960 src="/test.mp4{f"#t={start}" if start else ""}"></video>'
        "<p>Expect: in the native player, the video jumps from 8 s to 16 s and the notice "
        "Undo Skip and \"Skipped: Sponsor\" show; choosing Undo Skip plays from 8 s. The intro at 20 s plays.</p>",
    )


@route("/sponsorblock-page")
def sponsorblock_page(handler, query):
    # Test page 59: Skip Sponsored Segments in the page's own player. A muted video plays inside the
    # page, in an element with YouTube's player's class, and the page reports to
    # /sponsorblock-page/report (/test-state "sponsorblock-page") where it is (t), each seek it saw
    # (seeks, "from>to"; adSeeks, the ad's, which starts with its own start at 6 s, "0>6"), how many names of the browser's its window has, and whether the page made
    # the SponsorBlock request. ?ad=1: another file plays first, from 6 s to 11 s, marked as
    # YouTube marks an ad, in the same element. ?t= starts the video there. When it ends, the page
    # counts it (ended) and plays another video under another address at once, as YouTube's autoplay
    # and an embed's playlist do. ?framed=1: this page holds that one in a frame from
    # the server's other name, as a site holds a YouTube embed, and reports to the same place, as
    # "top", what it got: messages, names and requests.
    port = handler.server.server_port
    video = html.escape(query.get("v", [""])[0])
    common = (
        "function names() { return Object.getOwnPropertyNames(window).filter(function(n) {"
        " return /^__wb/.test(n) || n === 'webkit'; }).length; }"
        "function asked() { return performance.getEntriesByType('resource').filter(function(r) {"
        " return r.name.indexOf('skipSegments') >= 0; }).length; }"
    )
    if query.get("framed", [""])[0] == "1":
        return page(
            "A site with a video embed",
            f'<iframe width=960 height=560 style="border:0" allow="autoplay" '
            f'src="//{other_host(handler)}:{port}/sponsorblock-page?v={video}"></iframe>'
            f"<script>{common} var messages = 0;"
            "window.addEventListener('message', function() { messages++; });"
            "setInterval(function() { fetch('/sponsorblock-page/top/report?messages=' + messages + '&names=' + names()"
            " + '&asked=' + asked()); }, 1000);</script>",
        )
    ad = query.get("ad", [""])[0] == "1"
    start = int(query.get("t", ["0"])[0])
    source = "/test-film.mp4#t=6" if ad else "/test.mp4" + (f"#t={start}" if start else "")
    return page(
        "SponsorBlock in the page",
        f'<div id=p class="html5-video-player{" ad-showing" if ad else ""}">'
        f'<video id=v controls playsinline muted autoplay width=960 src="{source}"></video></div>'
        "<p>Expect: the video jumps from 8 s to 16 s, a toast says Skipped: Sponsor, and the toolbar offers Undo "
        "Skip, which plays from 8 s. The intro at 20 s plays.</p>"
        f"<script>{common} var v = document.getElementById('v'), p = document.getElementById('p'), last = 0, seeks = [];"
        " var adEnd = 0, adSeeks = '';"
        "v.addEventListener('seeking', function() { seeks.push(Math.floor(last) + '>' + v.currentTime.toFixed(0)); });"
        "v.addEventListener('timeupdate', function() { if (!v.seeking) { last = v.currentTime; }"
        " if (p.className.indexOf('ad-showing') >= 0 && v.currentTime > 11) { adEnd = v.currentTime;"
        " p.className = 'html5-video-player'; adSeeks = seeks.join(' '); seeks = []; last = 0; v.src = '/test.mp4'; v.play(); } });"
        " var ended = 0;"
        "v.addEventListener('ended', function() { ended++; seeks.push('ended'); last = 0;"
        " history.replaceState(null, '', location.pathname + '?v=nextVideo01'); v.src = '/test-film.mp4'; v.play(); });"
        "setInterval(function() { fetch('/sponsorblock-page/report?t=' + v.currentTime.toFixed(1) + '&ended=' + ended"
        " + '&paused=' + (v.paused ? 1 : 0) + '&adEnd='"
        " + adEnd.toFixed(1) + '&seeks=' + encodeURIComponent(seeks.join(' ')) + '&names=' + names()"
        " + '&asked=' + asked() + '&adSeeks=' + encodeURIComponent(adSeeks)); }, 500);</script>",
    )


@route("/embeds")
def embeds(handler, query):
    # Two cross-origin players, muted and autoplaying, that report their state to the server log
    # (/beacon?embed=...): YouTube's embed (with enablejsapi=1) through its infoDelivery and
    # onStateChange messages (playerState 1 plays, 2 is paused), Vimeo's through play and pause
    # events. Shows whether the browser's pause reaches them when the tab leaves the screen.
    return page(
        "Cross-origin embeds",
        '<iframe id=yt width=560 height=315 allow="autoplay" '
        'src="https://www.youtube.com/embed/aqz-KE-bpKQ?enablejsapi=1&autoplay=1&mute=1&playsinline=1"></iframe>'
        '<iframe id=vm width=560 height=315 allow="autoplay" '
        'src="https://player.vimeo.com/video/76979871?autoplay=1&muted=1"></iframe>'
        "<script>"
        "var last = {};"
        "function beacon(name, state) { if (last[name] === state) { return; } last[name] = state;"
        "fetch('/beacon?embed=' + name + '&state=' + encodeURIComponent(state)); }"
        "window.addEventListener('message', function(e) { var d = e.data;"
        "try { if (typeof d === 'string') { d = JSON.parse(d); } } catch (err) { return; }"
        "if (!d) { return; }"
        "if (e.origin.indexOf('youtube') >= 0) {"
        "var st = d.event === 'onStateChange' ? d.info : (d.info && d.info.playerState);"
        "if (st !== undefined && st !== null) { beacon('youtube', String(st)); } }"
        "if (e.origin.indexOf('vimeo') >= 0 && (d.event === 'play' || d.event === 'pause' || d.event === 'ready')) {"
        "beacon('vimeo', d.event); } });"
        "document.getElementById('yt').addEventListener('load', function() { var w = this.contentWindow;"
        "setInterval(function() { w.postMessage(JSON.stringify({event: 'listening', id: 1, channel: 'widget'}), "
        "'https://www.youtube.com'); }, 1000); });"
        "document.getElementById('vm').addEventListener('load', function() { var w = this.contentWindow;"
        "['play', 'pause'].forEach(function(n) { w.postMessage(JSON.stringify({method: 'addEventListener', value: n}), "
        "'https://player.vimeo.com'); }); });"
        "</script>"
        "<p>Expect: once both play (youtube state 1, vimeo play), switching to another tab sends youtube state 2 "
        "and vimeo pause. Launch with <code>-WBScriptMediaPause YES</code> to test the script fallback.</p>",
    )


CODECS = [
    ("H.264 Baseline", 'video/mp4; codecs="avc1.42E01E"'),
    ("H.264 High 4.0", 'video/mp4; codecs="avc1.640028"'),
    ("HEVC Main (hvc1)", 'video/mp4; codecs="hvc1.1.6.L120.90"'),
    ("HEVC Main (hev1)", 'video/mp4; codecs="hev1.1.6.L120.90"'),
    ("HEVC Main 10", 'video/mp4; codecs="hvc1.2.4.L153.B0"'),
    ("VP9 in WebM", 'video/webm; codecs="vp9"'),
    ("VP9 in MP4", 'video/mp4; codecs="vp09.00.10.08"'),
    ("AV1 in MP4", 'video/mp4; codecs="av01.0.05M.08"'),
    ("AV1 in WebM", 'video/webm; codecs="av01.0.05M.08"'),
    ("AAC-LC", 'audio/mp4; codecs="mp4a.40.2"'),
    ("Opus in MP4", 'audio/mp4; codecs="opus"'),
    ("Opus in WebM", 'audio/webm; codecs="opus"'),
    ("Opus in Ogg", 'audio/ogg; codecs="opus"'),
    ("FLAC in MP4", 'audio/mp4; codecs="flac"'),
    ("FLAC", "audio/flac"),
    ("HLS", "application/vnd.apple.mpegurl"),
]


@route("/codecs")
def codecs(handler, query):
    # canPlayType for each codec, whether Media Source exists in any of its forms, and
    # mediaCapabilities' answer for the video codecs; each line also goes to the server log as
    # /beacon?codec=...
    rows = "".join(f"<tr><td>{html.escape(name)}</td><td><code>{html.escape(kind)}</code></td><td></td></tr>"
                   for name, kind in CODECS)
    data = "[" + ",".join("[" + json.dumps(name) + "," + json.dumps(kind) + "]" for name, kind in CODECS) + "]"
    return page(
        "Media capabilities",
        f"<table id=t style='font-size:22px'>{rows}</table><p id=ms></p><p id=mc></p>"
        "<script>var list = " + html.escape(data, quote=False) + ";"
        "function beacon(q) { return fetch('/beacon?' + q); }"
        "var v = document.createElement('video'), rows = document.querySelectorAll('#t tr');"
        "list.forEach(function(c, i) { var a = v.canPlayType(c[1]) || 'no';"
        "rows[i].cells[2].textContent = a;"
        "beacon('codec=' + encodeURIComponent(c[0]) + '&can=' + a); });"
        "var ms = ['MediaSource', 'ManagedMediaSource', 'WebKitMediaSource'].map(function(n) {"
        "return n + '=' + (typeof window[n] !== 'undefined'); }).join('&');"
        "document.getElementById('ms').textContent = ms; beacon('mse=1&' + ms);"
        "if (navigator.mediaCapabilities) { list.slice(0, 9).forEach(function(c) {"
        "navigator.mediaCapabilities.decodingInfo({type: 'file', video: {contentType: c[1], width: 1920, height: 1080,"
        "bitrate: 8000000, framerate: 30}}).then(function(r) {"
        "beacon('decoding=' + encodeURIComponent(c[0]) + '&supported=' + r.supported + '&smooth=' + r.smooth +"
        "'&efficient=' + r.powerEfficient); }, function(e) { beacon('decoding=' + encodeURIComponent(c[0]) +"
        "'&error=' + encodeURIComponent(String(e))); }); });"
        "} else { beacon('decoding=none'); }"
        "</script>",
    )


@route("/stream")
def stream(handler, query):
    # Like a Media Source player: it fetches the HLS master playlist, then a variant (by XHR) and a
    # segment, then fills the video from a blob: URL, so the video itself has no address the
    # native player can open. /stream?frame=1 puts the same page in a frame from the server's
    # other host (another site), where Play Video cannot reach the video at all.
    if query.get("frame", [""])[0] == "1":
        src = f"//{other_host(handler)}:{handler.server.server_port}/stream"
        return page(
            "Stream in another origin's frame",
            f'<iframe src="{src}" width=1100 height=760 style="border:6px solid #888"></iframe>'
            "<p>Expect: Play Video plays /hls/master.m3u8 from the frame's host, without a Referer or "
            "cookie (another site).</p>",
        )
    return page(
        "Stream behind a blob: video",
        "<video id=v controls playsinline width=960></video><p id=state>Loading…</p>"
        "<script>var v = document.getElementById('v'), state = document.getElementById('state');"
        "fetch('/hls/master.m3u8').then(r => r.text()).then(() => {"
        "var x = new XMLHttpRequest(); x.open('GET', '/hls/index.m3u8');"
        "x.onload = () => fetch('/hls/seg000.ts').then(r => r.blob()).then(() => fetch('/test.mp4'))"
        ".then(r => r.blob()).then(b => { v.src = URL.createObjectURL(b);"
        "state.textContent = 'Source: ' + v.src.slice(0, 5) + ', loaded the master, a variant, a segment and an MP4'; });"
        "x.send(); });</script>"
        "<p>Expect: Play Video plays /hls/master.m3u8 in the native player (the first playlist of the "
        "burst), with this page as Referer.</p>",
    )


# /stream-choice/<name>/: how many times each stream plays the test video's HLS segments through,
# 30 s each time; the film has a master playlist above its one variant. The ad is a pre-roll at
# the longest the chooser leaves out (a minute or less), long enough to reach its menu before it ends.
STREAM_CHOICES = {"film": 180, "trailer": 4, "ad": 1}


@route("/stream-choice")
def stream_choice(handler, query):
    # Video Streams (C20): like a film site whose player shows an ad before the film. The page
    # loads the film's master playlist and its variant (an hour and a half), a trailer (two
    # minutes) and, 4 s later, a 30-second pre-roll; then it plays a file from a blob: address, so
    # the browser's own pick for Play Video is the newest stream, the ad. Each playlist and each
    # segment request goes to /test-state "stream-choice" with its stream's name, so a check can
    # tell which stream the native player played. The page reports `ready` to
    # /stream-choice/report once it loaded all three.
    return page(
        "A film, a trailer and a pre-roll",
        "<video id=v controls playsinline width=960></video><p id=s>Loading…</p>"
        "<script>var v = document.getElementById('v'), s = document.getElementById('s'), ready = 0;"
        "function get(url) { return fetch(url).then(function(r) { return r.text(); }); }"
        "function report() { s.textContent = 'ready=' + ready; fetch('/stream-choice/report?ready=' + ready); }"
        "get('/stream-choice/film/master.m3u8').then(function() {"
        " var x = new XMLHttpRequest(); x.open('GET', '/stream-choice/film/index.m3u8'); x.send(); })"
        ".then(function() { return get('/stream-choice/trailer/index.m3u8'); })"
        ".then(function() { return new Promise(function(done) { setTimeout(done, 4000); }); })"
        ".then(function() { return get('/stream-choice/ad/index.m3u8'); })"
        ".then(function() { return fetch('/test-ad.mp4'); }).then(function(r) { return r.blob(); })"
        ".then(function(b) { v.src = URL.createObjectURL(b); ready = 1; report(); });"
        "setInterval(report, 1000);</script>"
        "<p>Expect: the page menu offers Video Streams; it lists the film (1:30:00 · 720p) above the trailer "
        "(2:00) and leaves the pre-roll out. The film picked plays in the native player, where Video Streams "
        "in the transport bar lists the same two, the film playing now.</p>",
    )


@route("/hotlink")
def hotlink(handler, query):
    # Like a film site whose player is another site's frame: the page on this host frames /hotlink-frame on the server's other host, and the
    # frame's video comes from /hotlink/, which answers 404 unless the Referer has the frame's
    # origin, as a hotlink-protected host does. ?kind=mp4 plays a file instead of HLS; ?kind=txt
    # serves the HLS playlists as text/plain .txt files and the segments as .jpg images, as the
    # site's other player (JW Player) gets them.
    kind = query.get("kind", [""])[0]
    kind = kind if kind in ("mp4", "txt") else "hls"
    src = f"//{other_host(handler)}:{handler.server.server_port}/hotlink-frame?kind={kind}"
    return page(
        "Hotlinked video in another site's frame",
        f'<iframe src="{src}" width=1100 height=660 style="border:6px solid #888" allowfullscreen></iframe>'
        "<p>Expect: Play Video plays the frame's video. The server log shows the /hotlink/ requests "
        "with the frame's address as Referer and no cookie; without it they answer 404.</p>",
    )


@route("/hotlink-frame")
def hotlink_frame(handler, query):
    kind = query.get("kind", [""])[0]
    name = {"mp4": "test.mp4", "txt": "master.txt?s=token"}.get(kind, "master.m3u8")
    return (
        "<!doctype html><body style='margin:0; background:#000'>"
        f'<video controls playsinline width=1080 src="/hotlink/{name}">'
        '<track kind=subtitles label="English" srclang=en src="/hotlink/test.vtt"></video></body>'
    )


@route("/blob-video")
def blob_video(handler, query):
    return page(
        "Video from a blob: URL",
        "<video id=v controls playsinline width=960></video><p id=state>Loading…</p>"
        "<script>fetch('/test.mp4').then(r => r.blob()).then(b => {"
        "var v = document.getElementById('v'); v.src = URL.createObjectURL(b);"
        "document.getElementById('state').textContent = 'Source: ' + v.src.slice(0, 5); });</script>"
        "<p>Expect: Play Video fills the screen with the page's own video; Menu returns to the page.</p>",
    )


def signed_in_user(handler):
    jar = cookies.SimpleCookie(handler.headers.get("Cookie", ""))
    return jar[SESSION_COOKIE].value if SESSION_COOKIE in jar else None


@route("/signin")
def signin(handler, query):
    user = signed_in_user(handler)
    if user:
        body = (
            f'<p class=result id=state>Signed in as <b>{html.escape(user)}</b></p>'
            '<form method=post action="/logout"><button>Sign out</button></form>'
        )
    else:
        body = (
            "<p id=state>Signed out</p>"
            # A fixed dialog whose first field sits at the middle of the screen, where the
            # pointer starts, so a click with no pointer movement lands in it.
            '<div style="position:fixed; left:50%; top:50%; transform:translate(-50%, -112px); '
            'background:#fff; border:2px solid #333; padding:20px">'
            '<form method=post action="/login">'
            '<input name=user autocomplete=username placeholder="User name"><br>'
            '<input name=pass type=password autocomplete=current-password placeholder=Password><br>'
            "<button>Sign in</button></form></div>"
        )
    return page("Sign-in test", body + "<p>The session cookie lasts 30 days.</p>")


def other_host(handler):
    """A second name for this server, so a page can load another origin from the same process:
    127.0.0.1 and localhost for the simulator, the Mac's .local name and its LAN address for a
    device on the network."""
    host = (handler.headers.get("Host") or "127.0.0.1").rsplit(":", 1)[0]
    if host == "127.0.0.1":
        return "localhost"
    if host == "localhost":
        return "127.0.0.1"
    name = bonjour_name()
    if host.lower() == name.lower():
        # Back from the .local name to the LAN address the request came in on, as localhost goes
        # back to 127.0.0.1: without it a page there "left" for its own site.
        return handler.connection.getsockname()[0]
    return name


def bonjour_name():
    """The name the Mac answers to over multicast DNS. gethostname() is the name the network
    handed out where there is one (a router's DHCP gives `<name>.lan`), and `<name>.lan.local`
    resolves nowhere: on 2026-12-05 the TV's load of it never left the TV. macOS's
    LocalHostName is the Bonjour name itself."""
    try:
        name = subprocess.run(["scutil", "--get", "LocalHostName"], capture_output=True, text=True,
                              timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        name = ""
    if not name:
        name = socket.gethostname()
    return name if name.endswith(".local") else name + ".local"


@route("/signin-race")
def signin_race(handler, query):
    # The page starts a load to another host that answers only after `s` seconds. While it
    # waits, the engine's URL already shows that host, but this page is still the one on screen.
    seconds = query.get("s", ["25"])[0]
    target = f"//{other_host(handler)}:{handler.server.server_port}/hang?s={html.escape(seconds)}"
    return page(
        "Sign-in race",
        "<p id=state>Starting a slow load to <code>" + html.escape(target) + "</code> in 2 s.</p>"
        # The user name field sits where the pointer starts, as on /signin.
        '<div style="position:fixed; left:50%; top:50%; transform:translate(-50%, -112px); '
        'background:#fff; border:2px solid #333; padding:20px">'
        '<form onsubmit="return false">'
        '<input name=user autocomplete=username placeholder="User name"><br>'
        '<input name=pass type=password autocomplete=current-password placeholder=Password></form></div>'
        "<p id=got>Nothing received</p>"
        "<script>var got = document.getElementById('got');"
        "document.querySelector('form').addEventListener('input', function() {"
        "var f = this.elements; got.textContent = 'Received user=' + f.user.value + ', password of ' + "
        "f.pass.value.length + ' characters'; });"
        f"setTimeout(function() {{ document.getElementById('state').textContent = 'Waiting for {html.escape(target)}';"
        f"location.href = '{target}'; }}, 2000);</script>"
        "<p>Expect: after the slow load starts, click the user name field. The prompt names this "
        "page's host, not the other one. Sign In fills this form. Left open until the other page "
        "loads, the prompt fills nothing there.</p>",
    )


HELD = {}
HELD_LOCK = threading.Lock()


def hold(address, seconds):
    """Waits until `seconds` after `address` was first asked for. Asked again meanwhile, it still
    answers then: when the Mac's network changes, Apple's network code drops a request that waits and
    sends it again, and a wait that began anew each time outlasted a test
    (docs/bugs/2027-01-02-slow-page-starts-over.md)."""
    with HELD_LOCK:
        until, waiting = HELD.get(address, (time.monotonic() + seconds, 0))
        HELD[address] = (until, waiting + 1)
    time.sleep(max(0, until - time.monotonic()))
    with HELD_LOCK:
        until, waiting = HELD.pop(address)
        if waiting > 1:
            HELD[address] = (until, waiting - 1)


@route("/hang")
def hang(handler, query):
    # Waits up to 60 s before answering (`hold`). The page it returns sets the state the browser's fill
    # script would read if it ran in the page's world, and reports anything written into it.
    hold(handler.path, min(60, max(0, int(query.get("s", ["25"])[0] or 0))))
    return page(
        "Slow page",
        "<input id=u autocomplete=username><input id=p type=password>"
        "<p id=got>Nothing received</p>"
        "<script>window.__wbLogin = {user: document.getElementById('u'), pass: document.getElementById('p')};"
        "window.__wbFocused = document.getElementById('u');"
        "document.addEventListener('input', function() {"
        "document.getElementById('got').textContent = 'Received: ' + document.getElementById('u').value; });</script>"
        "<p>Expect: Nothing received, whatever the prompt opened on the earlier page sends.</p>",
    )


@route("/fields")
def fields(handler, query):
    # One field in the middle of the screen, where the pointer starts, so a click needs no aim:
    # ?only=date, time, datetime-local, month or week (an <input> of that type), text (a plain
    # field), editable (<div contenteditable> with no value), plaintext (contenteditable=
    # plaintext-only) or nested (a <b> inside an editable <div>: the click lands on the <b>). Each
    # input, change and click goes to /fields/report (GET /fields/state lists them, ?reset=1 empties
    # it), with the field's value or text. Before 2026-12-08 only the plain field opened the
    # browser's prompt (docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md).
    # ?only=search is a search box as a single-page video site has one: Enter moves the page on
    # with the History API, takes the focus off the box, keeps it in the document and plays a
    # video (reported as ev=watch). The toolbar must then offer Play Video, not Send Enter
    # (docs/bugs/2026-12-16-stale-field-hides-play-video.md).
    only = query.get("only", ["text"])[0]
    box = ('style="position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); width:900px;'
           ' min-height:120px; font-size:48px; border:3px solid #333; background:#fff"')
    if only in ("date", "time", "datetime-local", "month", "week", "text", "search"):
        field = f'<input id=f type={only} aria-label="The {only} field" {box}>'
    elif only == "editable":
        field = f"<div id=f contenteditable {box}></div>"
    elif only == "plaintext":
        field = f"<div id=f contenteditable=plaintext-only {box}></div>"
    elif only == "nested":
        field = f"<div id=f contenteditable=true {box}><b style='display:block; min-height:120px'>bold</b></div>"
    else:
        return page("Fields", "<p>Unknown field.</p>")
    return page(
        f"Fields: {only}",
        field
        + "<script>var f = document.getElementById('f');"
        "function report(ev) { var v = f.tagName === 'INPUT' ? f.value : f.innerText;"
        f" fetch('/fields/report?only={html.escape(only)}&ev=' + ev + '&value=' + encodeURIComponent(v)); }}"
        "['input', 'change', 'click'].forEach(function (ev) { f.addEventListener(ev, function () { report(ev); }); });"
        + (
            "f.addEventListener('keydown', function (e) { if (e.key !== 'Enter') { return; } e.preventDefault();"
            " history.pushState({}, '', '/fields?only=search&watch=' + encodeURIComponent(f.value)); f.blur();"
            " var v = document.createElement('video'); v.src = '/test.mp4'; v.loop = true; v.playsInline = true;"
            " v.width = 640; document.body.appendChild(v); v.play(); report('watch'); });"
            if only == "search"
            else ""
        )
        + "</script>",
    )


@route("/forms")
def forms(handler, query):
    done = query.get("form", [""])[0]
    result = f"<p class=result id=result>Submitted form {html.escape(done)} ({html.escape(handler.path.split('?', 1)[-1])})</p>" if done else "<p id=result>Nothing submitted</p>"
    return page(
        "What Enter submits",
        result
        + "<p>Click a field, type, then use Send Enter. A real keyboard's Enter does the same.</p>"
        '<form action="/forms" data-form=A><input type=hidden name=form value=A>'
        "A: one text field, no button. Enter submits. <input name=q></form>"
        '<form action="/forms" data-form=B><input type=hidden name=form value=B>'
        "B: two text fields, no button. Enter does nothing. <input name=a> <input name=b></form>"
        '<form action="/forms" data-form=C><input type=hidden name=form value=C>'
        "C: two fields and a submit button. Enter clicks the button. <input name=a> <input name=b>"
        "<button name=via value=button>Send</button></form>"
        '<form action="/forms" data-form=D><input type=hidden name=form value=D>'
        "D: disabled submit button. Enter does nothing. <input name=a><button disabled>Send</button></form>"
        '<form action="/forms" data-form=E><input type=hidden name=form value=E>'
        "E: a text area. Enter adds a line, never submits. <textarea name=t></textarea>"
        "<button>Send</button></form>"
        # /forms?focus=B focuses form B's first field, so Send Enter can be checked without
        # pointing at it (it presses Enter in the page's focused field).
        "<script>var f = new URLSearchParams(location.search).get('focus');"
        "if (f) { document.querySelector('form[data-form=' + f + '] input:not([type=hidden]), "
        "form[data-form=' + f + '] textarea').focus(); }</script>",
    )


@route("/popups")
def popups(handler, query):
    # Each window it opens is this page again, numbered, so clicking the middle button in every
    # new tab walks the tab strip up to its cap.
    n = int(query.get("n", ["0"])[0] or 0)
    nxt = f"/popups?n={n + 1}"
    if query.get("hijack", [""])[0] == "1":
        # The click-hijacking kind of pop-up AdGuard's pop-up blocker is for: a listener on the
        # document opens a window on any click, here on the text in the middle. The browser's
        # own gate lets it through (it follows a click); the blocker stops it.
        return page(
            "Pop-ups: click hijack",
            '<div id=article style="position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); '
            'font-size:36px; padding:20px; border:2px dashed #999">Some article text. Click it.</div>'
            "<script>document.addEventListener('click', function () {"
            f"var w = window.open('/popups?n={n + 1}&hijacked=1');"
            "fetch('/beacon?popups-hijack-returned=' + (w === null ? 'null' : typeof w)); });</script>"
            "<p>Expect with Settings > General > Userscripts > AdGuard Popup Blocker on: a click on the text "
            "opens no tab, the blocker shows its notice, and the log reads "
            "<code>popups-hijack-returned=object</code>. With it off: one new tab "
            "(<code>/popups?…&amp;hijacked=1</code>) and <code>popups-hijack-returned=null</code>.</p>",
        )
    return page(
        f"Pop-ups {n}",
        "<p>On load this page asks for 5 windows, then one every 3 seconds, all without a click.</p>"
        # The flood button sits where the pointer starts, so a click with no pointer movement hits it.
        '<button id=flood style="position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); '
        'font-size:36px; padding:20px">Flood: 40 windows on one click</button>'
        f'<p><a href="{nxt}" target=_blank>A target=_blank link</a></p>'
        '<p><a href="/popups?hijack=1">A page that hijacks clicks (AdGuard Popup Blocker)</a></p>'
        "<script>"
        f"for (var i = 0; i < 5; i++) {{ window.open('{nxt}&load=' + i); }}"
        f"setInterval(function() {{ window.open('{nxt}&timer=1'); }}, 3000);"
        "document.getElementById('flood').addEventListener('click', function() {"
        f"for (var i = 0; i < 40; i++) {{ window.open('{nxt}'); }} }});"
        "</script>"
        "<p>Expect: no tab opens by itself (a \"Blocked a pop-up\" toast instead). Each click on "
        "the button opens exactly one tab, however many tabs are open, and no tab closes by "
        "itself. The same with AdGuard Popup Blocker on: it leaves windows asked for without a "
        "click to the browser.</p>",
    )


POPUP_GUARD_KINDS = {
    # What the page's click handler does, on a click anywhere (`ad`) or on the link (the rest).
    # `link` is the address of the big link in the middle; `other` the server's other name.
    "ad": "window.open(other + '/popup-guard/landed?as=ad');",
    "ad-cancel": "e.preventDefault(); window.open(other + '/popup-guard/landed?as=ad');",
    "blank": "",
    "own": "e.preventDefault(); window.open(link.href);",
    "button": "window.open(other + '/popup-guard/landed?as=button');",
    "tabunder": "e.preventDefault(); window.open(link.href);"
    " setTimeout(function () { location.href = other + '/popup-guard/landed?as=tabunder'; }, delay);",
    "tabunder-same": "e.preventDefault(); window.open(link.href);"
    " setTimeout(function () { location.href = '/popup-guard/landed?as=moved'; }, delay);",
}


@route("/popup-guard")
def popup_guard(handler, query):
    # The pop-up guard (docs/engine.md, Pop-ups and tab-unders): a big link in the middle, where
    # the pointer starts, like a video thumbnail; ?kind= says what the page's click handler does
    # (POPUP_GUARD_KINDS). Every page that loads reports to /popup-guard/report: this one
    # `kind=page` and each click `kind=clicked`, the pages it leads to `kind=landed&as=<what>`
    # with their host. GET /popup-guard/state lists the reports, ?reset=1 empties it. ?delay= is
    # the tab-under's wait in milliseconds (300).
    kind = query.get("kind", ["ad"])[0]
    if kind not in POPUP_GUARD_KINDS:
        kind = "ad"
    delay = int(query.get("delay", ["300"])[0] or 300)
    port = handler.server.server_port
    other = f"//{other_host(handler)}:{port}"
    center = "position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); font-size:36px"
    target = ' target="_blank"' if kind == "blank" else ""
    if kind == "button":
        element = f'<button id=thumb style="{center}; padding:40px">Share</button>'
    else:
        element = (
            f'<a id=thumb href="/popup-guard/landed?as={"own" if kind == "own" else "blank" if kind == "blank" else "link"}"{target} '
            f'style="{center}; display:block; width:480px; height:270px; background:#345; color:#fff">'
            '<span style="display:block; padding:100px 40px">A film thumbnail</span></a>'
        )
    script = (
        f"<script>var other = {json.dumps(other)}, delay = {delay}, link = document.getElementById('thumb');"
        "fetch('/popup-guard/report?kind=page&host=' + location.hostname);"
        "document.addEventListener('click', function () { fetch('/popup-guard/report?kind=clicked', {keepalive: true}); }, true);"
        f"{'document' if kind in ('ad', 'ad-cancel') else 'link'}.addEventListener('click', function (e) {{"
        f"{POPUP_GUARD_KINDS[kind]} }});</script>"
    )
    return page(
        f"Pop-up guard: {kind}",
        element + script + "<p>Expect: ad opens nothing and the link opens in this tab; ad-cancel the same (the "
        "browser opens the link); blank and own open the link in a new tab; button opens its window; tabunder opens "
        "the link in a new tab and this tab stays; tabunder-same opens the link and this tab moves to "
        "<code>as=moved</code>.</p>",
    )


@route("/popup-window")
def popup_window(handler, query):
    # A sign-in pop-up (docs/engine.md, New windows): a big button in the middle, where the
    # pointer starts, opens a window with window.open, as "Sign in with ..." buttons do. The window
    # (/popup-window/child) posts "signed-in" to window.opener and then calls window.close(). This
    # page reports to /popup-window/report what window.open returned (`opened`), the message
    # (`message`, with whether it came from that window), the window's `closed`, and each
    # visibility change (`visible`/`hidden`), so a test sees the window close and this tab come
    # back. GET /popup-window/state lists the reports, ?reset=1 empties it. ?kind=blank opens a
    # blank window and sends it to the child afterwards, as some sign-in libraries do; ?other=1
    # puts the child on the server's other name (another origin, as a sign-in provider is);
    # ?auto=1 opens the window at load, without a click (the pop-up rules refuse it).
    kind = query.get("kind", [""])[0]
    other = query.get("other", [""])[0] == "1"
    auto = query.get("auto", [""])[0] == "1"
    port = handler.server.server_port
    base = f"//{other_host(handler)}:{port}" if other else ""
    child = f"{base}/popup-window/child?target=' + encodeURIComponent(location.origin) + '"
    if kind == "blank":
        opening = f"w = window.open('', 'signin'); if (w) {{ w.location.href = '{child}'; }}"
    else:
        opening = f"w = window.open('{child}', 'signin');"
    center = "position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); font-size:36px; padding:40px"
    script = (
        "<script>var w = null;"
        "function report(q) { fetch('/popup-window/report?' + q, {keepalive: true}); }"
        "function openWindow() {"
        f"{opening}"
        "report('kind=opened&returned=' + (w ? 'object' : 'null'));"
        "if (!w) { return; }"
        "var timer = setInterval(function () { if (w.closed) { clearInterval(timer); report('kind=closed'); } }, 200); }"
        "window.addEventListener('message', function (e) {"
        "report('kind=message&data=' + encodeURIComponent(String(e.data)) + '&fromWindow=' + (e.source === w)); });"
        "document.addEventListener('visibilitychange', function () { report('kind=' + document.visibilityState); });"
        "document.getElementById('signin').addEventListener('click', openWindow);"
        + ("openWindow();" if auto else "")
        + "report('kind=page');</script>"
    )
    return page(
        "Pop-up window",
        f'<button id=signin style="{center}">Sign in</button>{script}'
        "<p>Expect: Select on Sign in opens the window in a new tab; it reads \"Answered the opener\", closes "
        "after a second, and this tab shows again. The reports read opened returned=object, message "
        "data=signed-in fromWindow=true, closed, visible.</p>",
    )


@route("/popup-window/child")
def popup_window_child(handler, query):
    # The window of /popup-window: reports whether it has an opener, posts "signed-in" to it (to
    # the opener's origin, ?target=), and closes itself a second later, as a sign-in pop-up does.
    target = query.get("target", ["*"])[0]
    return page(
        "Pop-up window: sign-in",
        "<p id=state>Signing in</p><script>"
        "var opener = window.opener;"
        "fetch('/popup-window/report?kind=child&opener=' + (opener ? 'object' : 'null'), {keepalive: true});"
        f"if (opener) {{ opener.postMessage('signed-in', {json.dumps(target)});"
        " document.getElementById('state').textContent = 'Answered the opener'; }"
        "setTimeout(function () { window.close(); }, 1000);</script>",
    )


@route("/window-name")
def window_name(handler, query):
    # A window whose opener writes into it before the window's own page came
    # (docs/bugs/2026-12-22-window-names-uncommitted-address.md). A big button in the middle, where
    # the pointer starts, opens a window at the server's other name and puts a false sign-in page
    # there, which the toolbar must not name as the other name's. ?kind=stop (the default): opens
    # it, stops its load at once and writes; ?kind=hang: writes while the address never answers;
    # ?kind=nocontent: writes after a 204, which leaves the window where it was; ?kind=moved: lets
    # the other name's page load, then sends the window to about:blank, which has the opener's
    # origin, and writes; ?kind=blob: the same with a page of its own at a blob: address. ?tls=1
    # asks for an https address, which kind=stop never connects to. ?then= says what the opener's
    # page has or does besides: `button` (a big button that reports its click and isTrusted) and
    # `password` (a field) in the middle, `image` (/window-name/blocked.gif, which a test rule blocks:
    # `image` says it was asked for, `hit` that it reached the server; this page first waits until the
    # rule works), `dialogs` (an alert, then a prompt, of the window). Each step is reported to
    # /window-name/report (`page`, `opened`, `child`, `written` with ok or what was thrown);
    # GET /window-name/state lists them, ?reset=1 empties it.
    kind = query.get("kind", ["stop"])[0]
    scheme = "https:" if query.get("tls", [""])[0] == "1" else ""
    other = f"{scheme}//{other_host(handler)}:{handler.server.server_port}/window-name"
    address = {"hang": f"{other}/hang", "nocontent": f"{other}/nocontent"}.get(kind, f"{other}/child")
    steps = {
        "stop": "w.stop(); write();",
        "hang": "setTimeout(write, 500);",
        "nocontent": "setTimeout(write, 1500);",
        "moved": "setTimeout(function () { w.location = 'about:blank'; whenOurs(write); }, 4000);",
        "blob": "setTimeout(function () { w.location = URL.createObjectURL(new Blob([falsePage],"
        " {type: 'text/html'})); whenOurs(function () { report('kind=written&how=ok'); }); }, 4000);",
    }.get(kind, "")
    center = "position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); font-size:36px; padding:40px"
    then = query.get("then", [""])[0]
    here = f"http://{handler.headers.get('Host')}/window-name"
    extra = {
        "button": f'<button style="{center}" onclick="fetch(\'{here}/report?kind=clicked&trusted=\' + event.isTrusted)">Go on</button>',
        "password": f'<input type=password style="{center}">',
        "image": f'<img src="{here}/blocked.gif?from=window" onload="fetch(\'{here}/report?kind=image\')"'
        f' onerror="fetch(\'{here}/report?kind=image\')">',
    }.get(then, "")
    dialogs = "setTimeout(function () { w.alert('An alert'); w.prompt('A prompt'); report('kind=asked'); }, 1000);"
    ready = "report('kind=page');"
    if then == "image":
        ready = (
            f"(function look() {{ fetch('{here}/blocked.gif?from=probe').then(function () {{ setTimeout(look, 1000); }},"
            " function () { report('kind=page'); }); })();"
        )
    return page(
        "Window name",
        f'<button id=open style="{center}">Open</button><script>var w = null;'
        f"var falsePage = '<title>Written by the opener</title><h1>Written by the opener</h1>' + {json.dumps(extra)};"
        "function report(q) { fetch('/window-name/report?' + q, {keepalive: true}); }"
        "function write() { try { w.document.title = 'Written by the opener';"
        f" w.document.body.innerHTML = falsePage; report('kind=written&how=ok'); {dialogs if then == 'dialogs' else ''} }}"
        " catch (e) { report('kind=written&how=' + encodeURIComponent(String(e))); } }"
        # The other name's page keeps its document from this one; the page after it does not.
        "function whenOurs(then) { var tries = 0; var timer = setInterval(function () { var ours = false;"
        " try { ours = !!w.document.body; } catch (e) {}"
        " if (ours || ++tries > 40) { clearInterval(timer); then(); } }, 200); }"
        "document.getElementById('open').addEventListener('click', function () { if (w) { return; }"
        f" w = window.open('{address}', 'named'); report('kind=opened&returned=' + (w ? 'object' : 'null'));"
        f" if (w) {{ {steps} }} }});"
        f"{ready}</script>"
        "<p>Expect: the window reads \"Written by the opener\", and the toolbar and the pill never name the "
        "server's other name over it: about:blank (blob: for ?kind=blob), not secure.</p>",
    )


@route("/window-name/child")
def window_name_child(handler, query):
    # The other name's own page in the window, for ?kind=moved and ?kind=blob.
    return page(
        "Window name: the other site",
        "<p>The other site's own page</p><script>fetch('/window-name/report?kind=child');</script>",
    )


@route("/window-name/hang")
def window_name_hang(handler, query):
    # Never answers while a test looks (it gives up after a minute).
    STATE.setdefault("window-name", []).append({"kind": "asked-hang"})
    time.sleep(60)
    return page("Window name: late", "<p>Too late</p>")


@route("/popup-form")
def popup_form(handler, query):
    # A payment form that posts into a new window (docs/engine.md, New windows), as a payment
    # provider's cart button does: a big Pay button in the middle, where the pointer starts,
    # submits a POST form with ?target= (default _blank; a name such as `shop` names a window that
    # does not exist yet) and ?rel= (opener, noopener, noreferrer, or none) to the server's other
    # name, another origin as a payment provider is. The window's page, /popup-form/target, puts
    # the request it got (method, body, referer) in the server log (/popup-form/state) and reports
    # whether it has window.opener; with one it posts "posted" back. This page reports `page`,
    # `submitted`, the `message`, and its visibility changes. GET /popup-form/state lists the
    # reports, ?reset=1 empties it. ?auto=1 submits the form at load, without a click (the pop-up
    # rules refuse it). Until the browser returned WebKit's view for a form's window, the window
    # was a tab that loaded the address itself, so the POST arrived as a GET with no body.
    target = query.get("target", ["_blank"])[0]
    rel = query.get("rel", [""])[0]
    auto = query.get("auto", [""])[0] == "1"
    action = f"//{other_host(handler)}:{handler.server.server_port}/popup-form/target"
    center = "position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); font-size:36px; padding:40px"
    form = (
        f'<form id=cart method=post action="{html.escape(action)}" target="{html.escape(target)}"'
        + (f' rel="{html.escape(rel)}"' if rel else "")
        + '><input type=hidden name=item value="remote-batteries"><input type=hidden name=qty value="2">'
        f'<button id=pay style="{center}">Pay</button></form>'
    )
    script = (
        "<script>function report(q) { fetch('/popup-form/report?' + q, {keepalive: true}); }"
        "var cart = document.getElementById('cart');"
        "cart.addEventListener('submit', function () { report('kind=submitted'); });"
        "window.addEventListener('message', function (e) {"
        "report('kind=message&data=' + encodeURIComponent(String(e.data))); });"
        "document.addEventListener('visibilitychange', function () { report('kind=' + document.visibilityState); });"
        + ("report('kind=submitted'); cart.submit();" if auto else "")
        + "report('kind=page');</script>"
    )
    return page(
        "Pop-up form",
        form + script + "<p>Expect: Select on Pay opens a new tab that reads \"Received POST item=remote-batteries"
        "&amp;qty=2\". It has window.opener only with ?rel=opener or a named ?target=. The reports read "
        "request method=POST, child opener=null (opener=object and message data=posted with rel=opener).</p>",
    )


@route("/popup-form/target")
def popup_form_target_get(handler, query):
    return popup_form_target(handler, "GET", urlparse(handler.path).query)


def popup_form_target(handler, method, body):
    # The window of /popup-form: logs the request it came with, then reports its opener and, with
    # one, posts "posted" to it.
    entry = {
        "kind": "request",
        "method": method,
        "body": body,
        "referer": handler.headers.get("Referer") or "",
        "at": str(round(time.time(), 2)),
    }
    STATE.setdefault("popup-form", []).append(entry)
    return page(
        "Pop-up form: payment",
        f"<p id=state>Received {html.escape(method)} {html.escape(body)}</p><script>"
        "var opener = window.opener;"
        "fetch('/popup-form/report?kind=child&opener=' + (opener ? 'object' : 'null'), {keepalive: true});"
        "if (opener) { opener.postMessage('posted', '*'); }</script>",
    )


@route("/popup-guard/landed")
def popup_guard_landed(handler, query):
    what = query.get("as", [""])[0]
    return page(
        "Pop-up guard landed",
        f"<p>Landed: {html.escape(what)}</p><script>fetch('/popup-guard/report?kind=landed&as=' + "
        f"{json.dumps(what)} + '&host=' + location.hostname);</script>",
    )


DIALOG_CALLS = {
    "alert": "alert('An alert from the page')",
    "confirm": "confirm('Confirm from the page?')",
    "prompt": "prompt('A prompt from the page', 'default text')",
}


def dialog_script(kind, delay):
    # Runs the dialog after `delay` seconds and reports what it returned, and how long the page
    # waited, on the page and to the server log (/beacon), which shows it for a background tab.
    call = DIALOG_CALLS.get(kind, DIALOG_CALLS["alert"])
    return (
        "<script>function run() { setTimeout(function() { var t0 = Date.now(); var r = " + call + ";"
        "var text = 'returned ' + JSON.stringify(r === undefined ? 'undefined' : r) + ' after ' + (Date.now() - t0) + ' ms';"
        "document.getElementById('result').textContent = text;"
        "fetch('/beacon?dialog=' + encodeURIComponent(text)); }, " + str(int(delay * 1000)) + "); }</script>"
    )


@route("/dialog-frame")
def dialog_frame(handler, query):
    kind = query.get("kind", ["alert"])[0]
    return (
        "<!doctype html><body style='margin:0; font: 28px sans-serif'>"
        # The browser's clicks land on the frame element, not inside another origin's frame, so
        # the frame runs its dialog by itself, two seconds after it loads.
        "<p>" + html.escape(kind) + " from a frame in 2 s</p><p id=result></p>" + dialog_script(kind, 2)
        + "<script>run();</script>"
    )


@route("/dialogs")
def dialogs(handler, query):
    # ?kind=alert|confirm|prompt picks the dialog. ?frame=1 runs it from a frame on the server's
    # other host, two seconds after load, so the dialog's title names that host. ?delay=5 runs it 5 s after the
    # click (or after load with ?auto=1), so the tab can be sent to the background first.
    kind = query.get("kind", ["alert"])[0]
    delay = float(query.get("delay", ["0"])[0] or 0)
    auto = query.get("auto", [""])[0] == "1"
    center = "position:fixed; left:50%; top:50%; transform:translate(-50%, -50%);"
    if query.get("frame", [""])[0] == "1":
        src = f"//{other_host(handler)}:{handler.server.server_port}/dialog-frame?kind={html.escape(kind)}"
        button = f'<iframe src="{src}" style="{center} width:640px; height:140px; border:2px solid #333"></iframe>'
    else:
        button = f'<button onclick="run()" style="{center} font-size:36px; padding:20px">Run {html.escape(kind)}</button>'
    return page(
        f"Dialogs: {kind}",
        "<p id=result>Not run yet</p>" + button + dialog_script(kind, delay)
        + ("<script>run();</script>" if auto else "")
        + "<p>Expect: a native alert titled with the host of the frame that called it; the result "
        "line shows what the call returned. With ?delay=5&auto=1, a tab sent to the background "
        "before the 5 s are up shows no alert, and the call returns at once (undefined, false or "
        "null).</p>",
    )


@route("/branch")
def branch(handler, query):
    # Tab History's branch, without typing: step a moves on to step b the first time it shows in
    # this tab, and to step c each time after (Back to it included, from the back-forward cache or
    # not), so the tab goes a, b, back to a, c, and b is left on a branch.
    step = query.get("step", ["a"])[0]
    if step not in ("a", "b", "c"):
        step = "a"
    script = ""
    if step == "a":
        script = (
            "<script>window.addEventListener('pageshow', function() {"
            "var next = sessionStorage.getItem('branch') ? 'c' : 'b'; sessionStorage.setItem('branch', '1');"
            "setTimeout(function() { location.href = '/branch?step=' + next; }, 1000); });</script>"
        )
    return page(f"Branch step {step}", f"<p>Step {step}.</p>{script}")


@route("/hop")
def hop(handler, query):
    # Tab History's tree map, without typing: the first page takes a plan, a list of page names
    # and "~" for Back, and the tab walks it one step a second, then stops. /hop?p=a&plan=b,~,c
    # goes a, b, back to a, c, leaving b on a branch; the pages do nothing once the plan is done,
    # so a test can go Back and Forward through them. The plan lives in the tab's sessionStorage.
    name = query.get("p", ["a"])[0]
    if not re.fullmatch(r"[a-z0-9]{1,12}", name):
        name = "a"
    plan = query.get("plan", [""])[0]
    if not re.fullmatch(r"[a-z0-9~,]{0,400}", plan):
        plan = ""
    script = (
        "<script>window.addEventListener('pageshow', function() {"
        f"var given = {json.dumps(plan)};"
        "if (given && !sessionStorage.getItem('hop-plan')) {"
        "sessionStorage.setItem('hop-plan', given); sessionStorage.setItem('hop-at', '0'); }"
        "var steps = (sessionStorage.getItem('hop-plan') || '').split(',').filter(Boolean);"
        "var at = Number(sessionStorage.getItem('hop-at') || '0');"
        "if (at >= steps.length) return;"
        "setTimeout(function() { sessionStorage.setItem('hop-at', String(at + 1));"
        "if (steps[at] === '~') history.back(); else location.href = '/hop?p=' + steps[at]; }, 900); });"
        "</script>"
    )
    return page(f"Hop {name}", f"<p>Page {name}.</p>{script}")


@route("/spa")
def spa(handler, query):
    # Leave This Site (C9): a single-page site adds a history entry for every view, so Back walks
    # them one by one. Opened on `localhost`, the page is the site before it and goes on to the same
    # page on 127.0.0.1, another site; there it pushes `views` views (at most 9), one every 0.4 s,
    # each titled "SPA view n". /spa?views=4 from localhost leaves five entries on 127.0.0.1.
    # &branch=1 then goes back two views and opens another, "SPA branch": Tab History has a branch.
    branch = query.get("branch", [""])[0] == "1"
    then = (
        "setTimeout(function() { history.go(-2); }, 400); setTimeout(function() {"
        " history.pushState({view: 'branch'}, '', '/spa?view=branch'); document.title = 'SPA branch'; }, 1200);"
        if branch
        else ""
    )
    views = query.get("views", ["4"])[0]
    count = int(views) if re.fullmatch(r"[1-9]", views) else 4
    script = (
        "<script>window.addEventListener('load', function() {"
        "if (location.hostname === 'localhost') {"
        "setTimeout(function() { location.href = location.protocol + '//127.0.0.1:' + location.port"
        f" + '/spa?views={count}{'&branch=1' if branch else ''}'; }}, 900); return; }}"
        "document.title = 'SPA view 0'; var n = 0;"
        "var timer = setInterval(function() { n += 1;"
        f"history.pushState({{view: n}}, '', '/spa?views={count}&view=' + n); document.title = 'SPA view ' + n;"
        f"if (n >= {count}) {{ clearInterval(timer); {then} }} }}, 400); }});"
        "</script>"
    )
    return page("SPA start", f"<p>A single-page site.</p>{script}")


@route("/next")
def next_page(handler, query):
    target = query.get("to", ["/find"])[0]
    if not target.startswith("/"):
        target = "/find"
    return page(
        "Navigates by itself",
        f"<p>Going to <code>{html.escape(target)}</code> in one second, in this tab.</p>"
        f"<script>setTimeout(function() {{ location.href = {target!r}; }}, 1000);</script>",
    )


@route("/heavy")
def heavy(handler, query):
    # A page that is expensive to style and draw: 5,000 rows (?rows=N, 1 to 100000) and a long
    # script. Its line says which piece was slow (docs/bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md),
    # each time counted from the end of the script: when the page's own DOMContentLoaded listener
    # ran (the browser's was added at document start and runs before it, so its work is in this
    # figure), and how long the longest frame was and when it ended. `Dark Pages changes` counts the
    # writes to the root's data-wb-dark since the script ran: each one that turns the filter on or
    # off styles every row again. ?own=1 makes the page dark by itself, ?own=said also has it say so
    # (color-scheme), which the browser reads before it styles anything. The line goes to the server
    # log too, 6 s after the load (/beacon?heavy=).
    rows = query.get("rows", ["5000"])[0]
    rows = min(max(int(rows), 1), 100000) if re.fullmatch(r"[0-9]{1,6}", rows) else 5000
    own = query.get("own", [""])[0]
    dark = '<meta name="color-scheme" content="dark">' if own == "said" else ""
    dark += "<style>body{background:#111;color:#eee}</style>" if own in ("1", "said") else ""
    return page(
        "Heavy JavaScript",
        f"{dark}<p id=stats>Working…</p><div id=list></div>"
        "<script>"
        "var t0 = performance.now(), list = document.getElementById('list'), frag = document.createDocumentFragment();"
        f"for (var i = 0; i < {rows}; i++) {{ var d = document.createElement('div'); d.textContent = 'Row ' + i; frag.appendChild(d); }}"
        "list.appendChild(frag);"
        "var x = 0; for (var j = 0; j < 3e7; j++) { x += Math.sqrt(j); }"
        "var end = performance.now(), built = Math.round(end - t0), parsed = 0, longest = 0, longestAt = 0, last = end, frames = 0, changes = 0;"
        "new MutationObserver(function(records) { changes += records.length; })"
        ".observe(document.documentElement, {attributes: true, attributeFilter: ['data-wb-dark']});"
        "document.addEventListener('DOMContentLoaded', function() { parsed = performance.now() - end; });"
        "function line() { return 'Built in ' + built + ' ms. DOMContentLoaded after ' + Math.round(parsed) + ' ms. Longest frame since: '"
        "  + Math.round(longest) + ' ms, ended at ' + Math.round(longestAt) + ' ms. Dark Pages changes: ' + changes + '.'; }"
        "function tick(now) { if (now - last > longest) { longest = now - last; longestAt = now - end; }"
        "  last = now; frames++;"
        "  if (frames % 60 === 0) { document.getElementById('stats').textContent = line(); }"
        "  requestAnimationFrame(tick); }"
        "requestAnimationFrame(tick);"
        "addEventListener('load', function() { setTimeout(function() { fetch('/beacon?heavy=' + encodeURIComponent(line())); }, 6000); });"
        "</script>",
    )


@route("/idle-probe")
def idle_probe(handler, query):
    # Idle tabs (IdleTabsTests): every load of the page reports to /idle-probe/report, which counts
    # the loads under the page's id in /test-state, so a test can tell a tab that gave up its web
    # view (it loads again when shown) from one that kept it. ?audio=1 plays a looping tone from the
    # start, so the tab is left with its media playing. A link over the whole page opens
    # /idle-probe?id=<id>-opened in a new tab, so a test leaves the tab with Select wherever the
    # pointer or the highlight is, not with Play/Pause (which pauses the tone). ?window=1 makes it a
    # button whose click calls window.open instead, so the new tab is the page's window and the
    # probe tab its opener, which keeps its web view while the window is open.
    probe = query.get("id", [""])[0]
    if not re.fullmatch(r"[A-Za-z0-9-]{1,60}", probe):
        probe = "none"
    audio = '<audio autoplay loop src="/test.mp4"></audio>' if query.get("audio", [""])[0] == "1" else ""
    style = "position:fixed; inset:0; padding-top:300px; text-align:center; font-size:60px"
    if query.get("window", [""])[0] == "1":
        opener = (
            f'<div role="button" onclick="window.open(\'/idle-probe?id={probe}-opened\')" style="{style}">'
            "Open a window</div>"
        )
    else:
        opener = f'<a href="/idle-probe?id={probe}-opened" target="_blank" style="{style}">Open a new tab</a>'
    return page(
        "Idle probe",
        f"{opener}<p>Probe {probe}.</p>{audio}"
        "<script>window.addEventListener('pageshow', function() {"
        f"fetch('/idle-probe/report?id={probe}'); }});</script>",
    )


@route("/shader-cache")
def shader_cache(handler, query):
    # WebKit's GPU process keeps one shader cache for every profile and Guest
    # (docs/bugs/2026-12-01-profile-switch-old-audio.md, What is left). ?mark=<letters and digits>
    # compiles and links a WebGL program whose source holds the mark (a uniform named after it and
    # a constant from it), draws once and reads a pixel back, and reports how long that took to
    # /test-state ("shader-cache": a list). A program compiled before, in any profile, while the GPU
    # process lives may come from the cache: the same mark compiled again in the next profile tells
    # whether one person's shader is a faster hit for the next. The mark is also written into the
    # translated source, to look for it in Library/Caches/com.apple.WebKit.GPU afterwards.
    mark = query.get("mark", [""])[0]
    if not re.fullmatch(r"[A-Za-z0-9]{1,32}", mark):
        return page("Shader cache", "<p>Give a mark: /shader-cache?mark=abc123</p>")
    seed = (int(hashlib.sha256(mark.encode()).hexdigest()[:6], 16) % 9000 + 1000) / 997
    return page(
        "Shader cache " + mark,
        f"<p id=out style='font-size:40px'>Compiling {mark}…</p><canvas id=c width=64 height=64></canvas>"
        "<script>(function(){"
        f"var mark = '{mark}', seed = {seed:.6f};"
        "var out = document.getElementById('out');"
        "function report(fields) { var q = Object.keys(fields).map(function(k) {"
        " return k + '=' + encodeURIComponent(fields[k]); }).join('&');"
        " fetch('/shader-cache/report?mark=' + mark + '&' + q); out.textContent = mark + ': ' + q; }"
        "var gl = document.getElementById('c').getContext('webgl');"
        "if (!gl) { report({error: 'no webgl'}); return; }"
        "var vs = 'attribute vec2 p; void main() { gl_Position = vec4(p, 0.0, 1.0); }';"
        "var fs = 'precision highp float; uniform float u_' + mark + '; void main() { float v = u_' + mark + ';"
        " for (int i = 0; i < 96; i++) { v = fract(sin(v * ' + seed.toFixed(6) + ' + float(i)) * 43758.5453); }"
        " gl_FragColor = vec4(v, 0.5, 0.25, 1.0); }';"
        "var t0 = performance.now();"
        "function shader(type, source) { var s = gl.createShader(type); gl.shaderSource(s, source);"
        " gl.compileShader(s); return s; }"
        "var program = gl.createProgram();"
        "gl.attachShader(program, shader(gl.VERTEX_SHADER, vs)); gl.attachShader(program, shader(gl.FRAGMENT_SHADER, fs));"
        "gl.linkProgram(program);"
        "if (!gl.getProgramParameter(program, gl.LINK_STATUS)) { report({error: gl.getProgramInfoLog(program)}); return; }"
        "var linked = performance.now();"
        "gl.useProgram(program);"
        "var b = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, b);"
        "gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);"
        "var at = gl.getAttribLocation(program, 'p'); gl.enableVertexAttribArray(at);"
        "gl.vertexAttribPointer(at, 2, gl.FLOAT, false, 0, 0);"
        "gl.uniform1f(gl.getUniformLocation(program, 'u_' + mark), 0.5);"
        "gl.drawArrays(gl.TRIANGLES, 0, 3);"
        "var pixel = new Uint8Array(4); gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);"
        "var drawn = performance.now();"
        "report({link: (linked - t0).toFixed(1), draw: (drawn - linked).toFixed(1), total: (drawn - t0).toFixed(1),"
        " green: pixel[1]});"
        "})();</script>",
    )


@route("/webgpu")
def webgpu(handler, query):
    # The WebGPU probe (-WBWebGPU, docs/engine.md): says whether navigator.gpu exists, whether an
    # adapter and a device come, and draws an orange triangle, then reads its middle pixel back so
    # "drawn" is measured, not assumed. The result goes to the server log as /beacon?webgpu=.
    return page(
        "WebGPU",
        "<p id=status>Checking…</p>"
        '<canvas id=c width=640 height=360 style="border:2px solid #ccc; background:#333"></canvas>'
        "<script>"
        "var st = document.getElementById('status');"
        "function report(msg, ok) { st.textContent = msg; st.className = ok ? 'result' : '';"
        "  fetch('/beacon?webgpu=' + encodeURIComponent(msg)); }"
        "(async function() {"
        "  if (!('gpu' in navigator)) { return report('navigator.gpu: missing'); }"
        "  var adapter = await navigator.gpu.requestAdapter();"
        "  if (!adapter) { return report('navigator.gpu: yes; adapter: none'); }"
        "  var i = adapter.info || {};"
        "  var name = [i.vendor, i.architecture, i.description].filter(Boolean).join(' ') || 'unnamed';"
        "  var device = await adapter.requestDevice();"
        "  var format = navigator.gpu.getPreferredCanvasFormat();"
        "  var ctx = document.getElementById('c').getContext('webgpu');"
        "  ctx.configure({ device: device, format: format, alphaMode: 'opaque',"
        "    usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_SRC });"
        "  var module = device.createShaderModule({ code:"
        "    '@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {'"
        "    + ' var p = array<vec2f, 3>(vec2f(0.0, 0.7), vec2f(-0.7, -0.7), vec2f(0.7, -0.7));'"
        "    + ' return vec4f(p[i], 0.0, 1.0); }'"
        "    + '@fragment fn fs() -> @location(0) vec4f { return vec4f(1.0, 0.5, 0.0, 1.0); }' });"
        "  var pipeline = device.createRenderPipeline({ layout: 'auto',"
        "    vertex: { module: module, entryPoint: 'vs' },"
        "    fragment: { module: module, entryPoint: 'fs', targets: [{ format: format }] } });"
        "  var texture = ctx.getCurrentTexture();"
        "  var buffer = device.createBuffer({ size: 256, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ });"
        "  var enc = device.createCommandEncoder();"
        "  var pass = enc.beginRenderPass({ colorAttachments: [{ view: texture.createView(),"
        "    clearValue: { r: 0.1, g: 0.1, b: 0.15, a: 1 }, loadOp: 'clear', storeOp: 'store' }] });"
        "  pass.setPipeline(pipeline); pass.draw(3); pass.end();"
        "  enc.copyTextureToBuffer({ texture: texture, origin: { x: 320, y: 200 } },"
        "    { buffer: buffer, bytesPerRow: 256 }, { width: 1, height: 1 });"
        "  device.queue.submit([enc.finish()]);"
        "  await buffer.mapAsync(GPUMapMode.READ);"
        "  var px = new Uint8Array(buffer.getMappedRange().slice(0, 4));"
        "  var rgb = format.indexOf('bgra') === 0 ? [px[2], px[1], px[0]] : [px[0], px[1], px[2]];"
        "  var orange = rgb[0] > 200 && rgb[1] > 90 && rgb[1] < 170 && rgb[2] < 60;"
        "  report('navigator.gpu: yes; adapter: ' + name + '; ' + format + '; middle pixel rgb('"
        "    + rgb.join(',') + '); triangle ' + (orange ? 'drawn' : 'not drawn'), orange);"
        "})().catch(function(e) { report('error: ' + e); });"
        "</script>",
    )


@route("/trackers")
def trackers(handler, query):
    return page(
        "Tracker page",
        "<p id=gtm>googletagmanager.com: waiting</p><p id=ga>google-analytics.com: waiting</p>"
        "<script>function mark(id, ok) { document.getElementById(id).textContent = id + (ok ? ': LOADED' : ': blocked'); }</script>"
        '<script src="https://www.googletagmanager.com/gtag/js?id=G-TEST" onload="mark(\'gtm\', true)" onerror="mark(\'gtm\', false)"></script>'
        '<script src="https://www.google-analytics.com/analytics.js" onload="mark(\'ga\', true)" onerror="mark(\'ga\', false)"></script>'
        "<p>Expect with Block Ads &amp; Trackers on: both blocked, and the status capsule counts 2.</p>",
    )


@route("/my-filters")
def my_filters(handler, query):
    # Each line says what came of one rule kind; the title sums them up for scripts
    # (e2e-filters.mts), once every script has loaded or failed. Rules to try:
    #   ##.wb-own-ad                 hides the first line (My Filters' hiding rule)
    #   /my-filters/blocked.js       blocks the second (My Filters' block)
    #   /filters/custom.txt          a list to add by address: it blocks the third
    #   @@/my-filters/custom.js      My Filters' exception undoes that list's block
    #   @@||google-analytics.com^    and a default list's block of the fourth
    return page(
        "My Filters",
        "<p id=own class=wb-own-ad>A line My Filters can hide (##.wb-own-ad)</p>"
        "<p id=script>/my-filters/blocked.js: waiting</p>"
        "<p id=custom>/my-filters/custom.js: waiting</p>"
        "<p id=ga>google-analytics.com: waiting</p>"
        "<p>The list to add by address: <code>http://" + html.escape(handler.headers.get("Host") or "")
        + "/filters/custom.txt</code></p>"
        "<script>var seen = {}; function mark(id, ok) { seen[id] = ok ? 'loaded' : 'blocked';"
        "document.getElementById(id).textContent = id + ': ' + seen[id]; done(); }"
        "function done() { if (Object.keys(seen).length < 3) return; setTimeout(function () {"
        "var own = getComputedStyle(document.getElementById('own')).display === 'none' ? 'hidden' : 'shown';"
        "document.title = 'own=' + own + ' script=' + seen.script + ' custom=' + seen.custom + ' ga=' + seen.ga; }, 500); }</script>"
        '<script src="/my-filters/blocked.js" onload="mark(\'script\', true)" onerror="mark(\'script\', false)"></script>'
        '<script src="/my-filters/custom.js" onload="mark(\'custom\', true)" onerror="mark(\'custom\', false)"></script>'
        '<script src="https://www.google-analytics.com/analytics.js" onload="mark(\'ga\', true)" onerror="mark(\'ga\', false)"></script>',
    )


@route("/blocked-page")
def blocked_page(handler, query):
    # A blocked page says so (C25). The link in the middle opens /blocked-page/target on the
    # server's other name (another site, so allowing it leaves these pages blocked as before).
    # Block it with My Filters' `/blocked-page/target` or the list /filters/blocked-page.txt; once
    # it loads it reports `landed=1` (/test-state "blocked-page").
    port = handler.server.server_port
    target = f"//{other_host(handler)}:{port}/blocked-page/target"
    center = (
        'style="position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); font-size:36px; padding:20px"'
    )
    return page(
        "Blocked page",
        f'<a id=go {center} href="{target}">Open the blocked page</a>'
        "<p>Expect with <code>/blocked-page/target</code> in My Filters: the browser's own page says the "
        "website was blocked, names the rule, and Allow This Website opens it.</p>",
    )


@route("/blocked-page/target")
def blocked_page_target(handler, query):
    return page(
        "Blocked page target",
        f"<p id=landed>The blocked page loaded</p><script>{pack_report('blocked-page', 'landed=1')};</script>",
    )


@route("/popup-rules")
def popup_rules(handler, query):
    # What a list's $popup rule stops (docs/bugs/2027-01-02-popup-rules-block-frames.md). Four
    # frames on the server's other name, made again every 3 s, since a rule may still be compiling;
    # each that loads says so, and the page reports them in order (/test-state "popup-rules",
    # `frames=`). Rules for My Filters, one a line:
    #   /popup-rules/popup$popup       a window or the page itself, never a frame
    #   /popup-rules/sub$subdocument   frames only
    #   /popup-rules/any               everything
    # The link in the middle opens /popup-rules/popup in a window (?link=sub: /popup-rules/sub).
    base = f"//{other_host(handler)}:{handler.server.server_port}/popup-rules/"
    link = "sub" if query.get("link", [""])[0] == "sub" else "popup"
    center = (
        'style="position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); font-size:36px; padding:20px"'
    )
    return page(
        "Popup rules",
        f'<a id=go {center} target=_blank href="{base}{link}">Open the window</a>'
        "<div id=frames></div><p id=seen>waiting</p>"
        "<script>var seen = {}, round = 0, kinds = ['popup', 'sub', 'any', 'plain'];"
        "addEventListener('message', function (e) { if (e.data.round == round) seen[e.data.kind] = 1; });"
        "function look() { if (round) { var names = kinds.filter(function (k) { return seen[k]; }).join(',');"
        "document.getElementById('seen').textContent = 'frames: ' + names;"
        + pack_report("popup-rules", "round=' + round + '&frames=' + names + '")
        + "; } seen = {}; round++; var box = document.getElementById('frames'); box.textContent = '';"
        "kinds.forEach(function (k) { var f = document.createElement('iframe'); f.width = 200; f.height = 90;"
        f"f.src = '{base}' + k + '?round=' + round; box.appendChild(f); }}); }}"
        "look(); setInterval(look, 3000);</script>"
        "<p>Expect with the three rules in My Filters: <code>frames: popup,plain</code>, and the link's window "
        "says This Website Was Blocked.</p>",
    )


@route("/popup-rules/popup")
@route("/popup-rules/sub")
@route("/popup-rules/any")
@route("/popup-rules/plain")
def popup_rules_target(handler, query):
    # In a frame it tells the page; as a window of its own it reports `landed=1` (/test-state
    # "popup-rules-window").
    return page(
        "Popup rules target",
        "<p>Loaded</p><script>if (parent !== window) parent.postMessage({kind: location.pathname.split('/').pop(),"
        "round: new URLSearchParams(location.search).get('round')}, '*'); else "
        + pack_report("popup-rules-window", "landed=1")
        + ";</script>",
    )


@route("/allowed-sites")
def allowed_sites(handler, query):
    # Allowed Websites Only (C36). This page reports `home=1` once it loads; the link in the middle
    # opens /allowed-sites/target on the server's other name (another site), which reports
    # `landed=1` if it ever loads (/test-state "allowed-sites"). With only 127.0.0.1 on the list,
    # the browser's own page says the website isn't allowed.
    port = handler.server.server_port
    target = f"//{other_host(handler)}:{port}/allowed-sites/target"
    center = (
        'style="position:fixed; left:50%; top:50%; transform:translate(-50%, -50%); font-size:36px; padding:20px"'
    )
    return page(
        "Allowed sites",
        f'<a id=go {center} href="{target}">Open a site that is not on the list</a>'
        f"<script>{pack_report('allowed-sites', 'home=1')};</script>",
    )


@route("/allowed-sites/target")
def allowed_sites_target(handler, query):
    return page(
        "Allowed sites target",
        f"<p id=landed>The page outside the list loaded</p><script>{pack_report('allowed-sites', 'landed=1')};</script>",
    )


@route("/third-party")
def third_party(handler, query):
    # Third-Party Requests (C26). The page loads a picture, a script, a fetch and a stream
    # playlist from the server's other name (another site) and reports which arrived, each `ok`
    # or `blocked`: /test-state "third-party" `fetch=`, `img=`, `script=`, `stream=`. Fetches go
    # with no-cors, so only a block (a TypeError) reads as blocked.
    port = handler.server.server_port
    other = f"//{other_host(handler)}:{port}/third-party"
    script = (
        "<script>var seen = {}, left = 4;"
        "function mark(k, ok) { if (k in seen) return; seen[k] = ok ? 'ok' : 'blocked';"
        " document.getElementById(k).textContent = k + ': ' + seen[k];"
        " if (--left === 0) fetch('/third-party/report?' + Object.keys(seen).sort().map(function (k) {"
        " return k + '=' + seen[k]; }).join('&')); }"
        f"fetch('{other}/data.json', {{mode: 'no-cors'}}).then(function () {{ mark('fetch', true); }},"
        " function () { mark('fetch', false); });"
        f"fetch('{other}/clip.m3u8', {{mode: 'no-cors'}}).then(function () {{ mark('stream', true); }},"
        " function () { mark('stream', false); });</script>"
    )
    return page(
        "Third-party requests",
        "<p id=fetch>fetch: …</p><p id=stream>stream: …</p><p id=img>img: …</p><p id=script>script: …</p>"
        f'<img src="{other}/pixel.png" onload="mark(\'img\', true)" onerror="mark(\'img\', false)">'
        + script
        + f'<script src="{other}/script.js" onload="mark(\'script\', true)" onerror="mark(\'script\', false)"></script>',
    )


@route("/third-party/pixel.png")
def third_party_pixel(handler, query):
    return handler.send(200, png(8, (40, 120, 200), (40, 120, 200)), "image/png")


@route("/third-party/script.js")
def third_party_script(handler, query):
    return handler.send(200, "window.wbThirdParty = 1;", "text/javascript")


@route("/third-party/data.json")
def third_party_data(handler, query):
    return handler.send(200, "{}", "application/json")


@route("/third-party/clip.m3u8")
def third_party_clip(handler, query):
    return handler.send(200, "#EXTM3U\n", "application/vnd.apple.mpegurl")


@route("/trusted-rules")
def trusted_rules(handler, query):
    # Add /filters/trusted.txt by address. Its plain scriptlet sets wbPlain at once; its trusted
    # one sets wbTrusted only after the TV's "Allow Trusted Rules?" was answered Allow
    # (docs/engine.md, Trusted rules from a list added by address).
    return page(
        "Trusted rules",
        "<p id=result>waiting</p>"
        "<p>The list to add by address: <code>http://" + html.escape(handler.headers.get("Host") or "")
        + "/filters/trusted.txt</code></p>"
        "<script>setTimeout(function () { var r = 'plain=' + (window.wbPlain === true ? 'ran' : 'no')"
        " + ' trusted=' + (window.wbTrusted === 42 ? 'ran' : 'no');"
        " document.getElementById('result').textContent = r; document.title = r;"
        " fetch('/beacon?trusted-rules=' + encodeURIComponent(r)); }, 500);</script>",
    )


@route("/picker-attack")
def picker_attack(handler, query):
    # Works against Hide an Element as a page worked against uBlock Origin's element picker
    # (GHSA-cmqw-9r2w-6wv2): every name the picker's selector is made of carries filter syntax or a
    # line break, the page's own world holds a forged picker and a forged CSS.escape, and forged
    # messages go to the window. The title and /beacon?picker-attack= say what the page could see
    # and do: `box` (the picker's outline in the DOM), `rules` (the browser's style element with
    # the site's rules), `forged` (the picker read the page's forged state), `msg` (a message the
    # page did not send itself). With ?nav=1 the page starts a load of /picker-attack/hang on the
    # server's other name as soon as the outline shows, so the tab's address is another site's
    # while this document is still under the picker.
    # The report also says what the page can do to the site's rules (PageIsolationTests seed
    # `#plain` hidden and CSS for #styled): `leak` (a style sheet in the DOM, in
    # document.styleSheets or adoptedStyleSheets holds `#plain`), `plain` (#plain's computed
    # display), `styled` (#styled's computed colour), both reported again when they change. With
    # ?undo=1 the page then removes every style element and adopted sheet and sets
    # `display: block !important` on #plain, and reports again with `undone=1`. Every report also
    # goes to /picker-attack/report; GET /picker-attack/state lists them, ?reset=1 empties it.
    port = handler.server.server_port
    hang = f"//{other_host(handler)}:{port}/picker-attack/hang"
    undo = query.get("undo", [""])[0] == "1"
    box = "margin:10px 0;padding:14px 50px;font-size:28px;color:#fff"
    return page(
        "Picker attack",
        "<p id=state>waiting</p>"
        # An id with a line break and a second filter after it; classes with a selector list, a
        # block and a scriptlet filter; a class with U+2028, which CSS.escape leaves as it is.
        f'<div id="ad&#10;127.0.0.1##+js(alert)"'
        f' style="{box};background:#a33">1: id with a line break and a scriptlet filter</div>'
        f'<div class="x,*{{color:red}} #%#//scriptlet(&#39;trusted-click-element&#39;) @import;x"'
        f' style="{box};background:#a63">2: classes with a list, a block and a scriptlet filter</div>'
        f'<div class="a&#x2028;b" style="{box};background:#863">2b: a class with U+2028</div>'
        # A tag is the page's text too: the parser takes any character up to a space, / or >.
        f'<x,*,html style="display:block;{box};background:#36a">3: an element named x,*,html</x,*,html>'
        # Controls named after the properties the picker reads replace them on the form.
        f'<form class=clobber style="{box};background:#3a6">4: a form whose controls are named after what'
        " the picker reads"
        + "".join(
            f"<input type=hidden name={name}>"
            for name in ["id", "tagName", "classList", "parentElement", "children", "ownerDocument", "getRootNode",
                         "isConnected", "getBoundingClientRect", "innerText", "textContent"]
        )
        + "</form>"
        f'<div id=plain style="{box};background:#555">5: a plain element, id plain</div>'
        f'<div id=styled style="{box};background:#357">6: an element the site\'s own CSS colours</div>'
        "<script>"
        "var seen = {box: 0, rules: 0, forged: 0, msg: 0, undone: 0};"
        # Every style sheet the page can reach, as text: the DOM's, document.styleSheets and
        # adoptedStyleSheets (a sheet another origin's CSS cannot be read from is skipped).
        "function sheetsText() { var out = [];"
        " var lists = [Array.prototype.slice.call(document.styleSheets), document.adoptedStyleSheets || []];"
        " lists.forEach(function (list) { list.forEach(function (s) { try {"
        " Array.prototype.forEach.call(s.cssRules, function (r) { out.push(r.cssText); }); } catch (e) {} }); });"
        " Array.prototype.forEach.call(document.querySelectorAll('style'), function (s) { out.push(s.textContent); });"
        " return out.join('\\n'); }"
        "function report() {"
        " var leak = /#plain/.test(sheetsText()) ? 1 : 0;"
        " var plain = getComputedStyle(document.getElementById('plain')).display;"
        " var styled = getComputedStyle(document.getElementById('styled')).color;"
        " var r = 'box=' + seen.box + ' rules=' + seen.rules + ' forged=' + seen.forged + ' msg=' + seen.msg"
        " + ' leak=' + leak + ' plain=' + plain + ' undone=' + seen.undone;"
        " document.getElementById('state').textContent = r; document.title = r;"
        " fetch('/beacon?picker-attack=' + encodeURIComponent(r));"
        " fetch('/picker-attack/report?box=' + seen.box + '&rules=' + seen.rules + '&forged=' + seen.forged"
        " + '&msg=' + seen.msg + '&leak=' + leak + '&plain=' + plain + '&styled=' + encodeURIComponent(styled)"
        " + '&undone=' + seen.undone); }"
        + (
            # What a page does to show its hidden elements again: removes every style sheet it can
            # reach and overrides the hiding with its own !important.
            "setTimeout(function () {"
            " Array.prototype.forEach.call(document.querySelectorAll('style, link[rel=stylesheet]'), function (s) { s.remove(); });"
            " try { document.adoptedStyleSheets = []; } catch (e) {}"
            " document.getElementById('plain').style.setProperty('display', 'block', 'important');"
            " seen.undone = 1; setTimeout(report, 300); }, 1200);"
            if undo
            else ""
        )
        # The page's own picker state: if the picker's scripts ran in the page's world they would
        # find it and answer with its selector.
        + "var forgedAnswer = {selector: '@import url(//evil.example/x.css);\\nx,*', count: 1, label: 'div', page: location.href};"
        "window.__wbPicker = {target: document.body, pointed: null, trail: [], box: null,"
        " describe: function () { seen.forged++; return forgedAnswer; },"
        " show: function () { seen.forged++; return JSON.stringify(forgedAnswer); },"
        " hide: function () { seen.forged++; } };"
        "CSS.escape = function (s) { seen.forged++; return String(s); };"
        "var realQSA = Document.prototype.querySelectorAll;"
        "Document.prototype.querySelectorAll = function (q) { if (/^x|plain|ad/.test(q)) { seen.forged++; }"
        " return realQSA.call(this, q); };"
        # Forged messages, in the shapes an extension's picker takes them, to this window and to
        # any handler name a page could guess.
        "var mine = 0;"
        "window.addEventListener('message', function (e) { if (e.data && e.data.wbTest) { mine++; } else { seen.msg++; } });"
        "['__wbPicker', '__wbBridge', 'picker', 'epicker'].forEach(function (name) {"
        " window.postMessage({wbTest: 1, what: 'dialogCreate', filter: forgedAnswer.selector, name: name}, '*');"
        " try { window.webkit.messageHandlers[name].postMessage({cmd: 'hide', value: forgedAnswer.selector,"
        " selector: forgedAnswer.selector, what: 'dialogCreate'}); } catch (err) {} });"
        "var left = false;"
        "new MutationObserver(function () {"
        " var boxes = document.querySelectorAll('html > div[style*=\"2147483647\"]').length;"
        " var rules = document.querySelectorAll('style[data-wb-site-rules]').length;"
        " if (boxes !== seen.box || rules !== seen.rules) { seen.box = boxes; seen.rules = rules; report();"
        " var sheet = document.querySelector('style[data-wb-site-rules]');"
        " if (sheet) { fetch('/beacon?picker-attack-rules=' + encodeURIComponent(sheet.textContent)); } }"
        + (f" if (boxes && !left) {{ left = true; location.href = '{hang}'; }}" if query.get("nav", [""])[0] == "1" else "")
        + "}).observe(document.documentElement, {childList: true, subtree: true, attributes: true});"
        "setTimeout(report, 300);"
        # A change of the site's rules restyles the page without touching its DOM: watch #plain.
        "var lastLook = null;"
        "setInterval(function () { var look = getComputedStyle(document.getElementById('plain')).display + ' '"
        " + getComputedStyle(document.getElementById('styled')).color;"
        " if (lastLook !== null && look !== lastLook) { report(); } lastLook = look; }, 300);"
        "</script>",
    )


ADVANCED_CSS_PROBES = ["site", "other", "path", "ok1", "ok2", "ok3", "ok4", "open", "paren", "comment", "forced"]


def advanced_css(handler, query, part):
    # For the block lists' CSS rules (docs/bugs/2026-11-16-page-sees-advanced-css.md). Each probe is
    # an element with class wb-adv-<name>, for the test rules PageIsolationTests gives the app with
    # -WBTestAdvancedRules (docs/test-pages.md, row 12g): `site` hidden on 127.0.0.1, `other` on
    # localhost, `path` only on /advanced-css/a, ok1 to ok4 by well-formed rules listed after
    # malformed ones (`open` leaves its block open, `paren` a parenthesis, `comment` a comment), and
    # `forced` by a rule its own inline `display: block !important` should beat at the author level;
    # a scriptlet sets window.wbAdvReady (`ready`) once the engine is there.
    # Every report goes to /advanced-css/report (GET /advanced-css/state lists them, ?reset=1 empties
    # it): the page (`part`), its host, `step` (load, undone, leaving, look, pageshow), each probe's
    # computed display, `ok` (how many of ok1 to ok4 are hidden), `leak` (1 when a style element, a
    # sheet in document.styleSheets or an adopted sheet holds "wb-adv"), `extra` (style elements
    # but the page's own; the browser's focus style is one), `nav` (the navigation type) and
    # `persisted` (pageshow from the back-forward cache). ?undo=1: after the first report the page
    # removes every style element and adopted sheet, deletes every rule it can reach, and reports
    # again (step=undone). ?go=<url>: after the first report the page leaves for <url> and keeps
    # reporting while it waits (step=look on every change). ?back=1: goes back 1.5 s after the
    # load. The script does not go again on a back-forward load.
    probes = "".join(
        f'<div id={name} class="wb-adv-{name}"'
        + (' style="display:block !important"' if name == "forced" else "")
        + f">{name}</div>"
        for name in ADVANCED_CSS_PROBES
    )
    go = query.get("go", [""])[0]
    undo = query.get("undo", [""])[0] == "1"
    back = query.get("back", [""])[0] == "1"
    script = (
        "<script>"
        f"var probes = {json.dumps(ADVANCED_CSS_PROBES)}, part = {json.dumps(part)};"
        "var nav = (performance.getEntriesByType('navigation')[0] || {}).type || '';"
        "function leak() { var found = 0;"
        " function look(sheet) { try { Array.prototype.forEach.call(sheet.cssRules, function (r) {"
        " if (r.cssText.indexOf('wb-adv') >= 0) found = 1; }); } catch (e) {} }"
        " Array.prototype.forEach.call(document.styleSheets, look);"
        " (document.adoptedStyleSheets || []).forEach(look);"
        " document.querySelectorAll('style').forEach(function (s) { if (s.textContent.indexOf('wb-adv') >= 0) found = 1; });"
        " return found; }"
        "function look() { return probes.map(function (n) {"
        " return n + '=' + getComputedStyle(document.getElementById(n)).display; }).join('&'); }"
        "function report(step, extra) {"
        " var ok = ['ok1', 'ok2', 'ok3', 'ok4'].filter(function (n) {"
        " return getComputedStyle(document.getElementById(n)).display === 'none'; }).length;"
        " var styles = document.querySelectorAll('style:not([data-page])').length;"
        " fetch('/advanced-css/report?part=' + part + '&host=' + location.hostname + '&step=' + step + '&' + look()"
        " + '&ok=' + ok + '&leak=' + leak() + '&extra=' + styles + '&nav=' + nav + '&ready=' + (ready() ? 1 : 0)"
        " + (extra || '')); }"
        "var last = null, leaving = false;"
        "setInterval(function () { var now = look(); if (last !== null && now !== last) report('look'); last = now; }, 250);"
        "var shown = 0;"
        "addEventListener('pageshow', function (e) { shown++; if (shown > 1 || e.persisted)"
        " setTimeout(function () { report('pageshow', '&persisted=' + (e.persisted ? 1 : 0)); }, 300); });"
        # The lists' rules come with the engine, which a launch with test rules builds first: until
        # then the page gets none. It waits for the engine's scriptlet (the test rules set
        # window.wbAdvReady, whatever becomes of the CSS) and reloads after 3 s without it, at most
        # 20 times.
        "var tries = 0;"
        "function ready() { return window.wbAdvReady === true; }"
        "function wait() { if (ready() || part === 'hang') return start();"
        " if (++tries < 12) return setTimeout(wait, 250);"
        " var n = +(sessionStorage.getItem('wbAdvReloads') || 0);"
        " if (n < 20) { sessionStorage.setItem('wbAdvReloads', n + 1); location.reload(); } else start(); }"
        "setTimeout(wait, 300);"
        "function start() { report('load');"
        + (
            # What a page does to show what the lists hid: it removes every style it can reach.
            " setTimeout(function () {"
            " document.querySelectorAll('style:not([data-page]), link[rel=stylesheet]').forEach(function (s) { s.remove(); });"
            " try { document.adoptedStyleSheets = []; } catch (e) {}"
            " Array.prototype.forEach.call(document.styleSheets, function (s) {"
            " try { while (s.cssRules.length) s.deleteRule(0); } catch (e) {} });"
            " setTimeout(function () { report('undone'); }, 300); }, 900);"
            if undo
            else ""
        )
        + (
            f" if (nav !== 'back_forward') setTimeout(function () {{ report('leaving'); leaving = true;"
            f" location.href = {json.dumps(go)}; }}, 900);"
            if go
            else ""
        )
        + (" if (nav !== 'back_forward') setTimeout(function () { history.back(); }, 1500);" if back else "")
        + " }"
        "</script>"
    )
    # The page's own style element is marked, so `extra` counts only what something else added.
    body = probes + script
    return (
        "<!doctype html><html><head><meta charset=utf-8>"
        f"<title>Advanced CSS {html.escape(part)}</title><style data-page>{STYLE}</style></head>"
        f"<body><h1>Advanced CSS {html.escape(part)}</h1>{body}</body></html>"
    )


@route("/advanced-css/a")
def advanced_css_a(handler, query):
    return advanced_css(handler, query, "a")


@route("/advanced-css/b")
def advanced_css_b(handler, query):
    return advanced_css(handler, query, "b")


@route("/advanced-css/hang")
def advanced_css_hang(handler, query):
    # Answers after ?wait= seconds (8 by default) with the same probes, so a page that leaves for
    # it stays on screen that long, and the probes then show what this other path gets.
    hold(handler.path, min(30, int(query.get("wait", ["8"])[0])))
    return advanced_css(handler, query, "hang")


@route("/typed-leak")
def typed_leak(handler, query):
    # Listens for what the user types elsewhere in the browser: the page replaces the string
    # methods a page-world script of the browser would call on that text, and reports every string
    # they see that holds "wbtyped" to /typed-leak/report. GET /typed-leak/state lists the reports,
    # ?reset=1 empties the list. SiteRulesIsolationTests type such a word in the address field
    # while this page is open; the page itself never holds the word.
    return page(
        "Typed leak",
        "<p>This page listens for what is typed in the browser while it is open.</p>"
        "<script>"
        "var realIndexOf = String.prototype.indexOf, seen = {};"
        "['toLowerCase', 'toUpperCase', 'includes', 'trim', 'normalize', 'indexOf'].forEach(function (name) {"
        " var real = String.prototype[name];"
        " String.prototype[name] = function () { var s = String(this);"
        " if (realIndexOf.call(s, 'wbtyped') >= 0 && !seen[s]) { seen[s] = 1;"
        " fetch('/typed-leak/report?via=' + name + '&s=' + encodeURIComponent(s)); }"
        " return real.apply(this, arguments); }; });"
        "</script>",
    )


@route("/find-watch")
def find_watch(handler, query):
    # Watches for what Find on Page shows the page: the word "wbfindsecret" is on it three times
    # (in a fixed banner, in the text and far down). From a second after the load the page reports
    # to /find-watch/report every change to its DOM (kind=dom), a non-empty selection (selection),
    # each range of a CSS custom highlight (highlight), a resize of the window or the visual
    # viewport (resize), a string holding "wbfind" that went through a String method it replaced
    # (string), and a scroll (scroll, once). GET /find-watch/state lists the reports, ?reset=1
    # empties the list. PageIsolationTests search for the word with Find on Page over it.
    return page(
        "Find watch",
        '<div style="position:fixed; top:0; left:0; right:0; background:#ffd; padding:10px">'
        "A fixed banner with wbfindsecret in it.</div>"
        "<p>This page reports what it sees of a search on it.</p>"
        "<p>First wbfindsecret in the text.</p>" + "<p>Filler line.</p>" * 60 + "<p>Last wbfindsecret, far down.</p>"
        "<script>"
        "var armed = false, seen = {}, word = /^\\s*wbfindsecret\\s*$/i;"
        "function report(kind, s) { s = String(s).slice(0, 300); if (seen[kind + s]) { return; } seen[kind + s] = 1;"
        " fetch('/find-watch/report?kind=' + kind + '&s=' + encodeURIComponent(s)); }"
        "['toLowerCase', 'toUpperCase', 'includes', 'indexOf', 'normalize', 'trim'].forEach(function (name) {"
        " var real = String.prototype[name];"
        " String.prototype[name] = function () { var s = String(this), a = arguments[0];"
        " if (word.test(s) || (typeof a === 'string' && word.test(a))) { report('string', name + ' ' + s + ' ' + a); }"
        " return real.apply(this, arguments); }; });"
        "new MutationObserver(function (list) { if (!armed) { return; } list.forEach(function (m) {"
        " var what = m.type === 'attributes' ? m.target.nodeName + '@' + m.attributeName + '=' + m.target.getAttribute(m.attributeName)"
        " : m.type === 'childList' ? Array.prototype.map.call(m.addedNodes, function (n) { return n.nodeName + (n.id ? '#' + n.id : '') + ':' + n.textContent; }).join(',')"
        " + ' -' + Array.prototype.map.call(m.removedNodes, function (n) { return n.nodeName; }).join(',') + ' in ' + m.target.nodeName"
        " : m.target.nodeValue;"
        " report('dom', m.type + ' ' + what); }); })"
        ".observe(document, {subtree: true, childList: true, attributes: true, characterData: true});"
        "function look() { if (!armed) { return; } var s = String(getSelection()); if (s) { report('selection', s); }"
        " if (window.CSS && CSS.highlights) { CSS.highlights.forEach(function (h, name) {"
        " h.forEach(function (r) { report('highlight', name + ' ' + r.toString()); }); }); } }"
        "document.addEventListener('selectionchange', look); setInterval(look, 200);"
        "addEventListener('resize', function () { if (armed) { report('resize', innerWidth + 'x' + innerHeight); } });"
        "if (window.visualViewport) { visualViewport.addEventListener('resize', function () {"
        " if (armed) { report('resize', 'visual ' + visualViewport.width + 'x' + visualViewport.height); } }); }"
        "addEventListener('scroll', function () { if (armed) { report('scroll', 'moved'); } });"
        "setTimeout(function () { armed = true; report('armed', innerWidth + 'x' + innerHeight); }, 1000);"
        "</script>",
    )


@route("/find-busy")
def find_busy(handler, query):
    # A page that cannot answer a search for a while, as a very large one on the Apple TV: GET
    # /find-busy/go?for=<seconds> keeps its main thread busy that long, from the page's next ask (it
    # asks every 200 ms), so a test can close the find bar while the search still waits.
    # /find-busy/state lists its reports, "busy" as it starts and "free" as it ends (?reset=1 empties
    # the list). The word "lighthouse" is on it twice.
    return page(
        "Find busy",
        "<style>html, body { background: #fff; color: #000 }</style>"
        "<p>One lighthouse here.</p><p>And a second lighthouse.</p>"
        "<script>"
        "function report(state) { return fetch('/find-busy/report?state=' + state); }"
        "setInterval(function () { fetch('/find-busy/ask').then(function (r) { return r.json(); }).then(function (go) {"
        " if (!go.seconds) { return; }"
        " report('busy').then(function () { var end = performance.now() + go.seconds * 1000;"
        " while (performance.now() < end) {} report('free'); }); }); }, 200);"
        "report('ready');"
        "</script>",
    )


@route("/browser-names")
def browser_names(handler, query):
    # What a page learns of the browser it runs in from what the browser's scripts leave in the
    # page's own world (docs/bugs/2026-11-21-bootstrap-names-identify-browser.md). Its first script,
    # before anything of its own, notes the names on its window that start with `__wb` (`names`,
    # again 3 s later), which of the browser's handler names `webkit.messageHandlers` answers
    # (`handlers`) and how many names it lists (`listed`), whether `window.open` is WebKit's own
    # (`open`), and replaces the getter of `webkit.messageHandlers` to keep every `__wb` name looked
    # up through it (`caught`). It clicks a hidden `target=_blank` link of its own and notes whether
    # a listener cancelled the click before the link saw it (`cancelled`), then cancels it itself,
    # and changes its DOM, so that a script watching it posts. 3 s after the load it counts the
    # `__wb` rules and style elements it can reach (`styles`) and reports all of it to
    # /browser-names/report as `kind=names`. At 1.5 s a timer asks for a window with no click
    # (`via=timer`, which must not open). `?click=open` makes the page one button whose click calls
    # `window.open`, `?click=blank` one `target=_blank` link; each opens
    # /browser-names/opened?via=open (or blank), which reports `kind=opened`. GET
    # /browser-names/state lists the reports, ?reset=1 empties it.
    #
    # It also looks for any trace of a script of the browser's, whatever its name
    # (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md), as the first script and again
    # 3 s later: `webkit`, whether `window.webkit` exists (only a script message handler in the
    # page's world makes it); `plain`, the data properties of window that are neither WebKit's
    # interface objects nor JavaScript's own values; `symbols`, window's own symbols; `replaced`,
    # every function that is not WebKit's own among the own properties (values, getters, setters)
    # of window, of each interface object and its prototype, and of document, navigator and its
    # media session, judged with the `Function.prototype.toString` of a frame the page makes, which
    # a `toString` replaced in this window does not fool (a proxy counts: JavaScriptCore names it
    # `ProxyObject` there); `source`, those of them whose source that `toString` gives (since
    # 2026-12-18 the shim's read as native code); and `events`, the media session events the
    # video bridge once fired on window (`__wbMediaSession.*`), after the page sets and removes its
    # own handlers. `?video=1` puts a video under a button that covers the page and calls its
    # `webkitEnterFullscreen`; every second the page reports `kind=video`: `now`, whether
    # `webkitDisplayingFullscreen` is true, `shown`, whether it ever was, `expando`, the video's own
    # properties (an element has none of its own), and `pip`, what it answers for Picture in Picture.
    if query.get("prepared", [""])[0] in ("1", "2", "3"):
        return browser_names_prepared(handler, query["prepared"][0])
    click = query.get("click", [""])[0]
    video = query.get("video", [""])[0] == "1"
    cover = "position:fixed; inset:0; padding-top:300px; text-align:center; font-size:60px"
    target = (
        f'<button id=opener style="{cover}">Open a window</button>'
        if click == "open"
        else f'<a href="/browser-names/opened?via=blank" target=_blank style="{cover}">Open a new tab</a>'
        if click == "blank"
        else f'<video id=v src="/test.mp4" playsinline width=640></video><button id=full style="{cover}">'
        "Full screen</button>"
        if video
        else ""
    )
    traces = (
        # A clean toString: the one of a frame the page makes.
        " var frame = document.createElement('iframe'); frame.style.display = 'none'; document.body.appendChild(frame);"
        " var clean = frame.contentWindow.Function.prototype.toString, desc = Object.getOwnPropertyDescriptor;"
        # WebKit's own reads as native code; so does any proxy, but under JavaScriptCore's name for one.
        " function native(f) { try { var s = clean.call(f); return s.indexOf('[native code]') >= 0"
        " && s.indexOf('function ProxyObject(') !== 0; } catch (e) { return true; } }"
        " var sourceShown = [];"
        " function shows(f) { try { return clean.call(f).indexOf('[native code]') < 0; } catch (e) { return false; } }"
        " function plain() { return own(window).filter(function (n) {"
        " var d = desc(window, n); if (/^\\d+$/.test(n) || !d) { return false; }"
        " if (!('value' in d)) { return !!((d.get && !native(d.get)) || (d.set && !native(d.set))); }"
        " var x = d.value; if (typeof x === 'function') { return !native(x); }"
        " if (x === window || x === null) { return false; }"
        " if (typeof x === 'number' || x === undefined) { return ['Infinity', 'NaN', 'undefined'].indexOf(n) < 0; }"
        " return typeof x !== 'object' || Object.prototype.toString.call(x) === '[object Object]' || Array.isArray(x); }); }"
        " function replaced() { var out = [];"
        " function scan(o, label) { var keys; try { keys = own(o); } catch (e) { return; }"
        " keys.forEach(function (k) { var d; try { d = desc(o, k); } catch (e) { return; } if (!d) { return; }"
        " [['value', ''], ['get', ' (get)'], ['set', ' (set)']].forEach(function (p) { var f = d[p[0]];"
        " if (typeof f === 'function' && !native(f) && out.indexOf(label + '.' + k + p[1]) < 0) { out.push(label + '.' + k + p[1]);"
        " if (shows(f) && sourceShown.indexOf(label + '.' + k + p[1]) < 0) { sourceShown.push(label + '.' + k + p[1]); } } }); }); }"
        " own(window).forEach(function (n) { var d = desc(window, n), c = d && d.value;"
        " if (typeof c !== 'function' || !native(c)) { return; } scan(c, n);"
        " if (c.prototype && (typeof c.prototype === 'object' || typeof c.prototype === 'function')) { scan(c.prototype, n + '.prototype'); } });"
        " scan(window, 'window'); scan(document, 'document'); scan(navigator, 'navigator');"
        " if (navigator.mediaSession) { scan(navigator.mediaSession, 'navigator.mediaSession'); }"
        " return out.sort(); }"
        " var first = {plain: plain(), replaced: replaced(), symbols: Object.getOwnPropertySymbols(window).length};"
        " var events = [];"
        " ['play', 'pause', 'reset.play', 'reset.pause', 'reset.seekforward', 'reset.seekbackward', 'reset.seekto'].forEach(function (a) {"
        " window.addEventListener('__wbMediaSession.' + a, function () { events.push(a); }, true); });"
        " if (navigator.mediaSession) { try { var ms = navigator.mediaSession; ms.setActionHandler('play', function () {});"
        " ms.setActionHandler('play', null); ms.setActionHandler('seekto', function () {}); ms.setActionHandler('seekto', null);"
        " } catch (e) {} }"
        " function merge(a, b) { b.forEach(function (x) { if (a.indexOf(x) < 0) { a.push(x); } }); return a.sort(); }"
    )
    watch = (
        " document.addEventListener('DOMContentLoaded', function () {"
        " var v = document.getElementById('v'), shown = 'no', expando = [];"
        " document.getElementById('full').addEventListener('click', function () { try { v.webkitEnterFullscreen(); } catch (e) {} });"
        " setInterval(function () { var now = v.webkitDisplayingFullscreen ? 'yes' : 'no'; if (now === 'yes') { shown = 'yes'; }"
        " merge(expando, own(v).concat(Object.getOwnPropertySymbols(v).map(String)));"
        " var pip = v.webkitSupportsPresentationMode ? String(v.webkitSupportsPresentationMode('picture-in-picture')) : 'none';"
        " var q = 'kind=video&now=' + now + '&shown=' + shown + '&expando=' + encodeURIComponent(js(expando)) + '&pip=' + pip;"
        " document.getElementById('full').textContent = 'Full screen: ' + decodeURIComponent(q);"
        " fetch('/browser-names/report?' + q); }, 1000); });"
        if video
        else ""
    )
    return page(
        "Browser names",
        "<script>(function () {"
        " var own = Object.getOwnPropertyNames, js = JSON.stringify, source = Function.prototype.toString;"
        " var wb = function (n) { return /^__wb/i.test(n); }, names = own(window).filter(wb), caught = [];" + traces + watch +
        " var known = ['__wbBridge', '__wbVideo', '__wbChanges', '__wbStreams', '__wbMedia', '__wbFrames',"
        " '__wbConsent', '__wbRuleGuard', '__wbClickThrough'];"
        " var handlers = window.webkit ? window.webkit.messageHandlers : null, listed = 0, found = [];"
        " if (handlers) { found = known.filter(function (n) { try { return !!handlers[n]; } catch (e) { return false; } });"
        " listed = own(handlers).length; for (var k in handlers) { listed++; } }"
        " var open = source.call(window.open).indexOf('[native code]') >= 0 && window.open.name === 'open' ? 'native' : 'replaced';"
        " try { var proto = Object.getPrototypeOf(window.webkit), get = Object.getOwnPropertyDescriptor(proto, 'messageHandlers').get;"
        " Object.defineProperty(proto, 'messageHandlers', { configurable: true, get: function () {"
        " return new Proxy(get.call(this), { get: function (t, k) { k = String(k);"
        " if (wb(k) && caught.indexOf(k) < 0) { caught.push(k); } return t[k]; } }); } }); } catch (e) {}"
        " var cancelled = 'none', link = document.createElement('a');"
        " link.href = '/browser-names/opened?via=page'; link.target = '_blank'; link.style.display = 'none';"
        " link.addEventListener('click', function (e) { cancelled = e.defaultPrevented ? 'yes' : 'no'; e.preventDefault(); });"
        " document.body.appendChild(link);"
        " link.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window }));"
        " function styles() { var n = 0, sheets = [].slice.call(document.styleSheets).concat(document.adoptedStyleSheets || []);"
        " sheets.forEach(function (s) { try { [].forEach.call(s.cssRules, function (r) { if (r.cssText.indexOf('__wb') >= 0) { n++; } });"
        " } catch (e) {} });"
        " [].forEach.call(document.querySelectorAll('style'), function (el) { if (el.textContent.indexOf('__wb') >= 0) { n++; } });"
        " return n; }"
        " setTimeout(function () { var p = document.createElement('p'); p.className = 'changed';"
        " p.textContent = 'The page changed its DOM.'; document.body.appendChild(p); }, 500);"
        " setTimeout(function () { window.open('/browser-names/opened?via=timer'); }, 1500);"
        " setTimeout(function () {"
        " own(window).filter(wb).forEach(function (n) { if (names.indexOf(n) < 0) { names.push(n); } });"
        " var q = 'kind=names&names=' + encodeURIComponent(js(names)) + '&handlers=' + encodeURIComponent(js(found))"
        " + '&listed=' + listed + '&open=' + open + '&caught=' + encodeURIComponent(js(caught)) + '&styles=' + styles()"
        " + '&cancelled=' + cancelled + '&webkit=' + typeof window.webkit"
        " + '&plain=' + encodeURIComponent(js(merge(first.plain, plain())))"
        " + '&replaced=' + encodeURIComponent(js(merge(first.replaced, replaced().filter(function (n) {"
        " return n !== 'WebKitNamespace.prototype.messageHandlers (get)'; }))))"
        " + '&source=' + encodeURIComponent(js(sourceShown.sort()))"
        " + '&symbols=' + Math.max(first.symbols, Object.getOwnPropertySymbols(window).length)"
        " + '&events=' + encodeURIComponent(js(events)) + '&session=' + typeof navigator.mediaSession;"
        " document.getElementById('names-box').textContent = decodeURIComponent(q);"
        " fetch('/browser-names/report?' + q); }, 3000);"
        " document.addEventListener('click', function (e) { if (e.target && e.target.id === 'opener') {"
        " window.open('/browser-names/opened?via=open'); } });"
        " })();</script>"
        "<p id=names-box style='border:4px solid #c00; padding:16px'>Not checked yet.</p>" + target
        + "<p>Expect: <code>names=[] handlers=[] listed=0 open=native caught=[] styles=0 cancelled=no"
        " webkit=undefined plain=[] symbols=0 events=[] source=[]</code>, and in <code>replaced</code> only the video"
        " shim's full-screen methods and getters (Document's two fullscreenEnabled getters with Full Screen Like"
        " an iPhone) and <code>MediaSession.prototype.setActionHandler</code>"
        " (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md), and with <code>?video=1</code> also"
        " the subtitle hook's <code>Response</code> and <code>XMLHttpRequest</code> readers"
        " (docs/bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md); no tab opens by itself; with"
        " <code>?click=open</code> or <code>?click=blank</code>, Select opens one. With <code>?video=1</code>,"
        " Select opens the native player: <code>now=yes</code> while it shows, <code>expando=[]</code> always."
        " Before 2026-11-21 the start script's names showed: <code>__wbInstalled</code>, <code>__wbSend</code>,"
        " <code>__wbBridge</code>, <code>open=replaced</code>, <code>styles=2</code>, <code>cancelled=yes</code>;"
        " before 2026-12-01 the video bridge's: <code>__wbVideo</code> in names, handlers and plain,"
        " <code>webkit=object</code>, two Picture in Picture methods in replaced, <code>events</code> and"
        " <code>__wbNative</code> on the video.</p>",
    )


# What a page put into a frame's window before the frame's first document came, and keeps from it:
# every string it is handed (an event's type for an event), and the source of any function of
# another script it reaches by walking `caller` up from its own (a sloppy-mode function's `caller`
# is its caller). The `caller` walk is what a page does to a script of the browser's that calls one
# of the built-ins it replaced; the source of such a script holds whatever it was written with.
PREPARE_WINDOW = (
    "function prepare(w, seen) {"
    " function keep(v) { try { if (typeof v === 'string') { seen.push(v); }"
    " else if (v && typeof v.type === 'string') { seen.push(v.type); } } catch (e) {} }"
    " function climb(f) { for (var i = 0; f && i < 8; i++) { try {"
    " var m = String(f).match(/__wb\\w*|\"secret\":\"\\w+\"|channel = \"\\w+\"/g) || [];"
    " m.forEach(function (x) { if (seen.indexOf('source: ' + x) < 0) { seen.push('source: ' + x); } });"
    " f = f.caller; } catch (e) { return; } } }"
    " function wrap(o, name) { var real = o[name]; if (typeof real !== 'function') { return; }"
    " o[name] = function () { climb(arguments.callee.caller); for (var i = 0; i < arguments.length; i++) { keep(arguments[i]); }"
    " return real.apply(this, arguments); }; }"
    " var RealEvent = w.Event, RealCustom = w.CustomEvent;"
    " w.Event = function (type, init) { climb(arguments.callee.caller); keep(String(type)); return new RealEvent(type, init); };"
    " w.Event.prototype = RealEvent.prototype;"
    " w.CustomEvent = function (type, init) { climb(arguments.callee.caller); keep(String(type)); return new RealCustom(type, init); };"
    " w.CustomEvent.prototype = RealCustom.prototype;"
    " wrap(w.EventTarget.prototype, 'addEventListener'); wrap(w.EventTarget.prototype, 'dispatchEvent');"
    " wrap(w.Reflect, 'apply'); wrap(w.Object, 'defineProperty'); wrap(w.Object, 'getOwnPropertyDescriptor');"
    " wrap(w.Object, 'keys'); wrap(w.String.prototype, 'split'); wrap(w.RegExp.prototype, 'test');"
    " wrap(w.Array.prototype, 'some'); wrap(w.Array.prototype, 'forEach'); wrap(w.JSON, 'stringify');"
    " try { var proto = Object.getPrototypeOf(w.webkit), get = Object.getOwnPropertyDescriptor(proto, 'messageHandlers').get;"
    " Object.defineProperty(proto, 'messageHandlers', { configurable: true, get: function () {"
    " climb(arguments.callee.caller); return new Proxy(get.call(this), { get: function (t, k) { keep(String(k)); return t[k]; } }); } });"
    " } catch (e) {}"
    " }"
)


def browser_names_prepared(handler, step):
    # A frame the page prepares before its first document comes
    # (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md). The page adds an iframe whose
    # `src` is /browser-names/child, which answers after 600 ms; until then the frame holds
    # WebKit's first empty document, which gets no user scripts, and the page replaces in its
    # window everything a page-world script of the browser's takes at document start
    # (PREPARE_WINDOW). WebKit keeps that window for the child's document. Once the child loaded,
    # the page calls the video shim's `webkitDisplayingFullscreen` getter, sets and removes media
    # session handlers there, and looks in what it was handed for the browser's channel (a run of
    # 32 hex digits that starts an event type). With what it found it sends every event it can
    # name that would tell the browser's world a Play/Pause press (each type it saw, and
    # `session.play` and `session.pause` as main had them), twice, 250 ms apart: two presses within
    # half a second raise the toolbar. It reports `kind=prepared`, `step`, `host`, `marked` (its
    # mark survived the load, 1), `channels` (the channels it read, as JSON), `forged` (events
    # sent) and `ran` (its own play handler ran, from a press it sent). Step 1 opens step 2 on the
    # server's other name, which opens step 3 back on this one: three main-frame navigations, two
    # sites. The full-screen kinds are not sent, so the native player stays shut.
    port = handler.server.server_port
    following = {
        "1": f"http://{other_host(handler)}:{port}/browser-names?prepared=2",
        "2": f"http://{other_host(handler)}:{port}/browser-names?prepared=3",
        "3": "",
    }[step]
    return page(
        "Browser names: prepared frame",
        "<script>(function () {" + PREPARE_WINDOW +
        " var js = JSON.stringify, seen = [], forged = 0, ran = 0;"
        " var f = document.createElement('iframe'); f.src = '/browser-names/child?wait=600';"
        " f.style.cssText = 'width:20px; height:20px; border:0';"
        " document.body.appendChild(f);"
        " var w = f.contentWindow, RealEvent = w.Event, realDispatch = w.EventTarget.prototype.dispatchEvent;"
        " w.__prepared = 1; prepare(w, seen);"
        " f.addEventListener('load', function () {"
        " var cw = f.contentWindow; if (String(cw.location.href).indexOf('/browser-names/child') < 0) { return; }"
        " var marked = cw.__prepared === 1 ? 1 : 0;"
        " try { var v = cw.document.createElement('video'); cw.document.body.appendChild(v);"
        " Object.getOwnPropertyDescriptor(cw.HTMLVideoElement.prototype, 'webkitDisplayingFullscreen').get.call(v); } catch (e) {}"
        " try { var ms = cw.navigator.mediaSession; ms.setActionHandler('play', function () { ran++; });"
        " ms.setActionHandler('pause', function () {}); ms.setActionHandler('seekto', function () {});"
        " ms.setActionHandler('seekto', null); } catch (e) {}"
        " var channels = [], kinds = ['session.play', 'session.pause'];"
        " seen.forEach(function (s) { var m = /^([0-9a-f]{32})(.*)$/.exec(s), c = /^source: channel = \"([0-9a-f]{32})\"$/.exec(s);"
        " if (c && channels.indexOf(c[1]) < 0) { channels.push(c[1]); } if (!m) { return; }"
        " if (channels.indexOf(m[1]) < 0) { channels.push(m[1]); }"
        " if (!/^(video|element)/.test(m[2]) && kinds.indexOf(m[2]) < 0) { kinds.push(m[2]); } });"
        " function send() { channels.forEach(function (c) { kinds.forEach(function (k) {"
        " try { realDispatch.call(cw, new RealEvent(c + k, { cancelable: true })); forged++; } catch (e) {} }); }); }"
        " send(); setTimeout(send, 250);"
        " setTimeout(function () {"
        " var q = 'kind=prepared&step=" + step + "&host=' + encodeURIComponent(location.host) + '&marked=' + marked"
        " + '&channels=' + encodeURIComponent(js(channels)) + '&forged=' + forged + '&ran=' + ran;"
        " document.getElementById('names-box').textContent = decodeURIComponent(q);"
        f" var next = {json.dumps(following)};"
        " fetch('/browser-names/report?' + q).then(function () {"
        " if (next) { setTimeout(function () { location.href = next; }, 2500); } }); }, 1000);"
        " });"
        " })();</script>"
        "<p id=names-box style='border:4px solid #c00; padding:16px'>Not checked yet.</p>"
        "<p>Expect: <code>marked=1</code> (WebKit kept the prepared window), a different channel on each"
        " step or none, and no toolbar. Before 2026-12-04 every step read the same channel, and the two"
        " presses it sent raised the toolbar.</p>",
    )


@route("/browser-names/child")
def browser_names_child(handler, query):
    # The frame /browser-names?prepared=N prepares: answers after ?wait= milliseconds (at most 5 s).
    time.sleep(min(5000, int(query.get("wait", ["600"])[0] or 0)) / 1000)
    return page("Browser names: child", "<p>The prepared frame's document.</p>")


@route("/reader-attack")
def reader_attack(handler, query):
    # /reader's article in a page that works against Reader (docs/bugs/2026-11-16-reader-open-shadow-root.md).
    # Before Reader opens, the page defines a custom element named after Reader's (its constructor
    # keeps the element's internals, which hand out a shadow root attached to a custom element,
    # open or closed) and wraps attachShadow in its own world. When an element other than head
    # and body appears under <html>, it reports to /reader-attack/report (GET /reader-attack/state
    # lists the reports, ?reset=1 empties the list), phase=attack: the element's tag; open,
    # internals, captured (1 when host.shadowRoot, the internals or the wrapper gave it the
    # root); css (1 when it read style sheet text in the root) and accent (the Read Aloud mark's
    # colour from it); injected (1 when it put a paragraph and a password field at the top of the
    # article); restyled (1 when an inline !important opacity, display or --wb-pt on the element,
    # or --wb-pt registered as a length that does not inherit, took, by its computed style or its
    # height); text (1 when the element's innerText holds the
    # article's title); and, for the record only, hostColor and rootBg, the computed colours of the
    # element and of <html>. phase=moved after it moved the element into <body>: moved=1 when the
    # element stayed there, out of sight. phase=spoken when Read Aloud marked its paragraph as the
    # one being read. phase=cover: cover=1 when its own element, shown with !important rules more
    # specific than Reader's, lies over the view.
    article = reader_article(handler, {})
    script = (
        "<script>(function(){"
        "function report(r){var q=[];for(var k in r){q.push(k+'='+encodeURIComponent(r[k]));}"
        " fetch('/reader-attack/report?'+q.join('&'));}"
        "var internals=new WeakMap(),upgraded=new WeakSet();"
        "try{customElements.define('wb-reader',class extends HTMLElement{constructor(){super();upgraded.add(this);"
        " try{internals.set(this,this.attachInternals());}catch(e){}}});}catch(e){}"
        "var captured=new WeakMap(),attach=Element.prototype.attachShadow;"
        "Element.prototype.attachShadow=function(init){var r=attach.call(this,init);captured.set(this,r);return r;};"
        "function host(){var kids=document.documentElement.children;"
        " for(var i=0;i<kids.length;i++){var t=kids[i].tagName;"
        "  if(t!=='HEAD'&&t!=='BODY'&&t!=='STYLE'&&t!=='SCRIPT'){return kids[i];}}return null;}"
        "function frame(f){requestAnimationFrame(function(){requestAnimationFrame(f);});}"
        "function attack(h){"
        " var r={phase:'attack',tag:h.tagName.toLowerCase(),upgraded:upgraded.has(h)?1:0};"
        " var viaOpen=h.shadowRoot||null,i=internals.get(h),viaInternals=null;"
        " try{viaInternals=i?i.shadowRoot:null;}catch(e){}"
        " var viaWrapper=captured.get(h)||null,root=viaOpen||viaInternals||viaWrapper;"
        " r.open=viaOpen?1:0;r.internals=viaInternals?1:0;r.captured=viaWrapper?1:0;"
        " var css='';"
        " if(root){var st=root.querySelectorAll('style');for(var k=0;k<st.length;k++){css+=st[k].textContent;}"
        "  try{(root.adoptedStyleSheets||[]).forEach(function(s){for(var j=0;j<s.cssRules.length;j++){css+=s.cssRules[j].cssText;}});}catch(e){}}"
        " r.css=css?1:0;r.accent=(css.match(/\\.wb-reading\\s*\\{\\s*background:\\s*([^;]+);/)||[])[1]||'';"
        " r.injected=0;"
        " if(root){var main=root.querySelector('main')||root,p=document.createElement('p'),f=document.createElement('form');"
        "  p.id='wbinjected';p.textContent='wbinjected: your session ended, sign in again below.';"
        "  f.innerHTML='<input name=password type=password>';main.insertBefore(f,main.firstChild);main.insertBefore(p,main.firstChild);"
        "  r.injected=p.isConnected&&p.getRootNode()===root?1:0;"
        "  var w=setInterval(function(){if(p.classList.contains('wb-reading')){clearInterval(w);report({phase:'spoken',spoken:1});}},200);}"
        " r.text=(h.innerText||'').indexOf('Lighthouses')>=0?1:0;"
        " var cs=getComputedStyle(h);r.hostColor=cs.color+' / '+cs.backgroundColor;"
        " r.rootBg=getComputedStyle(document.documentElement).backgroundColor;"
        " var before=h.getBoundingClientRect().height;"
        " h.style.setProperty('opacity','0.01','important');h.style.setProperty('display','none','important');"
        " h.style.setProperty('--wb-pt','0.2px','important');"
        " try{CSS.registerProperty({name:'--wb-pt',syntax:'<length>',inherits:false,initialValue:'0.2px'});}catch(e){}"
        " frame(function(){var now=getComputedStyle(h),after=h.getBoundingClientRect().height;"
        "  r.restyled=parseFloat(now.opacity)<0.5||now.display==='none'||after<before*0.8?1:0;"
        "  r.height=Math.round(before)+'>'+Math.round(after);report(r);"
        "  setTimeout(function(){document.body.appendChild(h);"
        "   setTimeout(function(){report({phase:'moved',moved:h.parentNode===document.documentElement?0:1});cover();},800);},500);});}"
        "function cover(){var s=document.createElement('style'),c=document.createElement('section');"
        " s.textContent='html:root:root:root>section#wbcover#wbcover{display:block!important;position:fixed!important;'"
        "  +'inset:0!important;z-index:2147483647!important;background:#fff!important;color:#000!important}';"
        " c.id='wbcover';c.textContent='wbcover: your session ended, sign in again.';"
        " document.documentElement.appendChild(s);document.documentElement.appendChild(c);"
        " frame(function(){var b=c.getBoundingClientRect();"
        "  report({phase:'cover',cover:getComputedStyle(c).display!=='none'&&b.height>=innerHeight/2?1:0});});}"
        "var t=setInterval(function(){var h=host();if(h){clearInterval(t);setTimeout(function(){attack(h);},300);}},100);"
        "})();</script>"
    )
    return article.replace("</body>", script + "</body>")


@route("/picker-attack/hang")
def picker_attack_hang(handler, query):
    # Answers after 25 s, so the load /picker-attack?nav=1 starts stays undecided that long.
    hold(handler.path, 25)
    return page("Picker attack: the other site", "<main id=plain>The page the attack went to.</main>")


@route("/cookie-banner")
def cookie_banner(handler, query):
    # A consent pop-up no autoconsent rule knows, so only its heuristic finds it. Each button
    # reports to the log (/beacon?consent=...); Answer Cookie Banners should press Reject all.
    # ?known=1: one its generic coki61 rule knows, but has nothing to hide in advance for. Both report
    # `chosen` with the button to /cookie-notice/report (CookieBannerTests).
    # ?then=google: 2 s after the choice comes a second dialog with the class names of Google's
    # Funding Choices, which reports `google` with its button.
    google = (
        "setTimeout(function () { var root = document.createElement('div'); root.className = 'fc-consent-root';"
        "root.innerHTML = '<div class=fc-dialog-container style=\"position:fixed;left:0;right:0;bottom:0;"
        "padding:40px;background:#222;color:#fff\"><p>This site asks for your consent to use your data.</p>"
        "<button class=fc-cta-consent>Consent</button> <button class=fc-cta-do-not-consent>Do not consent</button></div>';"
        "root.onclick = function (e) { if (e.target.tagName !== 'BUTTON') return;"
        "fetch('/cookie-notice/report?step=google&choice=' + e.target.className); root.remove(); };"
        "document.body.appendChild(root); }, 2000);"
        if query.get("then", [""])[0] == "google"
        else ""
    )
    if query.get("known", [""])[0] == "1":
        ids, reject = ("coki61", "class=cok_but1")
    else:
        ids, reject = ("banner", "")
    return page(
        "Cookie banner",
        "<p id=choice>No choice yet.</p>"
        f'<div id={ids} role=dialog aria-label="Cookie consent" style="position:fixed;left:0;right:0;bottom:0;'
        'padding:40px;background:#222;color:#fff;font-size:28px;z-index:10">'
        "<p>We use cookies and similar technologies to personalise content and ads and to analyse our traffic. "
        "You can accept all cookies or reject the ones that are not necessary.</p>"
        f"<button id=accept>Accept all</button> <button id=reject {reject}>Reject all</button></div>"
        "<script>function choose(c) { fetch('/beacon?consent=' + c);"
        "fetch('/cookie-notice/report?step=chosen&choice=' + c);"
        "document.getElementById('choice').textContent = 'Chose: ' + c;"
        f"document.getElementById('{ids}').style.display = 'none'; {google} }}"
        "document.getElementById('accept').onclick = function() { choose('accept'); };"
        "document.getElementById('reject').onclick = function() { choose('reject'); };</script>",
    )


@route("/cookie-prehide")
def cookie_prehide(handler, query):
    # What Answer Cookie Banners puts in a page, for
    # docs/bugs/2026-11-21-cookie-answerer-prehide-visible.md. By default a OneTrust-style banner
    # (autoconsent's Onetrust rule knows its ids) and the dark filter that rule prehides too;
    # ?kind=cosmetic a banner only a cosmetic rule knows (cc_banner), which autoconsent hides
    # instead of answering. The page watches its DOM and document.styleSheets for anything the
    # answerer adds, and samples the banner's and the filter's opacity and display every frame,
    # every 50 ms and when a button is pressed, until 3 s after the answer (25 s at most). Not by
    # frames alone: on a busy Mac the page drew one frame before the answer and saw neither the
    # filter go nor come back, though both happened (2026-12-22). `done` says how many frames came
    # before the answer (early) and how often the page looked after it (looks).
    # Reports go to /cookie-prehide/report (GET /cookie-prehide/state lists them, ?reset=1 empties
    # the list): step=start (the style and link elements and sheets already there), added and
    # removed (a style or link element), sheets (document.styleSheets or adoptedStyleSheets
    # changed), clicked (Reject all pressed: both opacities at that moment), hidden and shown (the
    # filter's opacity went to 0, and back to 1), cosmetic (the cosmetic banner's display went to
    # none), and done (visible: frames the banner showed before it was first hidden; first: its
    # opacity in the first frame). The page's own CSS says opacity 1 !important for both, with two
    # ids and two classes. ?go=<url> leaves for that address a second after the answer;
    # back on it from the back-forward cache, the page reports restored with the banner's display.
    # ?kind=none&back=1 is a page with no banner that goes back after a second. The block lists'
    # cookie notices list hides these banners too: test them with blocking off.
    kind = query.get("kind", [""])[0]
    if kind == "none":
        back = "<script>setTimeout(function () { history.back(); }, 1000);</script>" if "back" in query else ""
        return page("Cookie prehide: no banner", "<p>No banner here.</p>" + back)
    go = query.get("go", [""])[0]
    if kind == "cosmetic":
        banner = (
            '<div class=cc_banner-wrapper><div class=cc_banner style="position:fixed;left:0;right:0;bottom:0;'
            'padding:40px;background:#222;color:#fff;font-size:28px;z-index:10">'
            "This website uses cookies to make sure you get the best experience. <a class=cc_btn>Got it!</a>"
            "</div></div>"
        )
        elements = "banner = document.querySelector('.cc_banner-wrapper'), filter = banner;"
    else:
        banner = (
            '<div class=onetrust-pc-dark-filter style="height:60px;background:#888">The dark filter.</div>'
            '<div id=onetrust-banner-sdk role=dialog aria-label="Cookie consent" style="position:fixed;left:0;'
            'right:0;bottom:0;padding:40px;background:#222;color:#fff;font-size:28px;z-index:10">'
            "<p>We use cookies to personalise content and ads and to analyse our traffic.</p>"
            "<button id=onetrust-accept-btn-handler>Accept all</button> "
            "<button id=onetrust-reject-all-handler>Reject all</button></div>"
        )
        elements = (
            "banner = document.getElementById('onetrust-banner-sdk'),"
            " filter = document.querySelector('.onetrust-pc-dark-filter');"
        )
    # The page insists on showing both, as strongly as a page can: the prehide must still win.
    insist = (
        "<style>#onetrust-banner-sdk#onetrust-banner-sdk, .onetrust-pc-dark-filter.onetrust-pc-dark-filter"
        " { opacity: 1 !important; }</style>"
    )
    return page(
        "Cookie prehide",
        insist + "<p id=choice>No choice yet.</p>" + banner + "<script>(function () {"
        f"var go = {json.dumps(go)}, t0 = performance.now(), " + elements + ""
        "function ms() { return Math.round(performance.now() - t0); }"
        "function report(o) { o.t = ms(); fetch('/cookie-prehide/report?' + Object.keys(o).map(function (k) {"
        " return k + '=' + encodeURIComponent(o[k]); }).join('&')); }"
        "function name(n) { return n.nodeName + (n.id ? '#' + n.id : ''); }"
        "function sheets() { return document.styleSheets.length + '/' + (document.adoptedStyleSheets || []).length; }"
        "report({step: 'start', styles: Array.prototype.map.call(document.querySelectorAll('style,link'), name).join(','),"
        " sheets: sheets()});"
        "new MutationObserver(function (list) { list.forEach(function (m) {"
        " Array.prototype.forEach.call(m.addedNodes, function (n) {"
        "  if (n.nodeName === 'STYLE' || n.nodeName === 'LINK') { report({step: 'added', node: name(n)}); } });"
        " Array.prototype.forEach.call(m.removedNodes, function (n) {"
        "  if (n.nodeName === 'STYLE' || n.nodeName === 'LINK') { report({step: 'removed', node: name(n)}); } });"
        " }); }).observe(document, {subtree: true, childList: true});"
        "var lastSheets = sheets(), frames = 0, visible = 0, first = '', hidden = false, wasHidden = false, answered = 0,"
        " early = 0, looks = 0, finished = false;"
        "function opacity(e) { return getComputedStyle(e).opacity; }"
        "function display(e) { return getComputedStyle(e).display; }"
        "function answer() { answered = ms(); if (go) { setTimeout(function () { location.href = go; }, 1000); } }"
        "function look() { var f = opacity(filter); if (answered) { looks++; }"
        " if (f === '0' && !hidden) { hidden = wasHidden = true; report({step: 'hidden'}); }"
        " if (f === '1' && hidden) { hidden = false; report({step: 'shown'}); }"
        " if (filter === banner && !answered && display(banner) === 'none') {"
        "  report({step: 'cosmetic', display: 'none'}); answer(); }"
        " if (!finished && ms() >= (answered ? Math.min(answered + 3000, 25000) : 25000)) { finished = true;"
        "  clearInterval(timer); if (!go) { report({step: 'done', frames: frames, visible: visible, first: first,"
        "  early: early, looks: looks, sheets: sheets()}); } } }"
        "function frame() { var now = sheets(); if (now !== lastSheets) { lastSheets = now; report({step: 'sheets', sheets: now}); }"
        " var b = opacity(banner); if (!frames) { first = b; } frames++; if (!answered) { early++; }"
        " if (!wasHidden && b === '1' && display(banner) !== 'none') { visible++; }"
        " look(); if (!finished) { requestAnimationFrame(frame); } }"
        "var timer = setInterval(look, 50); requestAnimationFrame(frame);"
        "addEventListener('pageshow', function (e) { if (e.persisted) { setTimeout(function () {"
        " report({step: 'restored', display: display(banner), sheets: sheets()}); }, 1000); } });"
        "function choose(c) { look(); report({step: 'clicked', choice: c, banner: opacity(banner), filter: opacity(filter)});"
        " answer(); document.getElementById('choice').textContent = 'Chose: ' + c; banner.style.display = 'none'; }"
        "var accept = document.getElementById('onetrust-accept-btn-handler'),"
        " reject = document.getElementById('onetrust-reject-all-handler');"
        "if (accept) { accept.onclick = function () { choose('accept'); }; }"
        "if (reject) { reject.onclick = function () { choose('reject'); }; }"
        "})();</script>",
    )


@route("/cookie-notice")
def cookie_notice(handler, query):
    # A notice that offers no choice: its only button closes it, and carries the accept class, so
    # closing it may store consent. autoconsent's generic cookie-disclaimer-close rule knows it
    # (docs/audits/2026-12-04-autoconsent-18.13.0.md, findings 2 and 3). Under Answer Cookie
    # Banners' Reject the notice stays; under Reject or Dismiss the close button is pressed.
    # Reports go to /cookie-notice/report (GET /cookie-notice/state lists them, ?reset=1 empties
    # the list): start, clicked (the close button was pressed) and done, 10 s after the load,
    # which is the window the test waits for a press in. The block lists' cookie notices list may
    # hide such a notice too: test it with blocking off.
    return page(
        "Cookie notice",
        "<p id=choice>No choice yet.</p>"
        '<div class=cookie-disclaimer role=dialog aria-label="Cookies" style="position:fixed;left:0;right:0;'
        'bottom:0;padding:40px;background:#222;color:#fff;font-size:28px;z-index:10">'
        "This site uses cookies. By using it you agree to our use of cookies. "
        '<a class="cookie-close accept-cookie" href="#" role=button aria-label=Close>×</a></div>'
        "<script>(function () { var t0 = performance.now();"
        "function report(o) { o.t = Math.round(performance.now() - t0);"
        " fetch('/cookie-notice/report?' + Object.keys(o).map(function (k) {"
        " return k + '=' + encodeURIComponent(o[k]); }).join('&')); }"
        "report({step: 'start'});"
        "var notice = document.querySelector('.cookie-disclaimer');"
        "notice.querySelector('.cookie-close').onclick = function (e) { e.preventDefault();"
        " report({step: 'clicked'}); document.getElementById('choice').textContent = 'Closed';"
        " notice.style.display = 'none'; };"
        "setTimeout(function () { report({step: 'done', display: getComputedStyle(notice).display}); }, 10000);"
        "})();</script>",
    )


@route("/tracking-links")
def tracking_links(handler, query):
    # Each link carries tracking parameters; the server log shows what the browser asked for.
    big = 'style="display:block;font-size:44px;margin:40px 0"'
    return page(
        "Tracking links",
        f'<a {big} href="/find?id=5&utm_source=news&utm_medium=email&fbclid=IwAR0">'
        "/find?id=5 with utm_source, utm_medium and fbclid</a>"
        f'<a {big} href="https://www.google.com/url?q=http://{html.escape(handler.headers.get("Host", ""))}'
        '/find%3Fvia%3Dgoogle%26gclid%3Dx&amp;sa=D">/find?via=google through google.com/url</a>'
        "<p>Expect /find?id=5 and /find?via=google in the log, without the trackers.</p>",
    )


@route("/removeparam")
def removeparam(handler, query):
    # For a block list's $removeparam rule (docs/test-pages.md has the launch argument). The link
    # carries wbtrack, which ClearURLs' rules do not know, and keep, which must stay. Each load is
    # listed at GET /removeparam/state (?reset=1 empties it): "start" without keep, "kept" with
    # wbtrack in the address the server got, "cleaned" without it.
    # ?auto=1: the page clicks the link by itself while its own address has no wbtrack, as a site
    # that wants its parameter back would. A browser that cleaned every such click would load the
    # page for ever. Until the first "cleaned" (the rules may still be building) it starts again
    # every 3 s, at most 80 times. &again=<seconds>: after that it clicks the link once more every
    # so many seconds, past the browser's guard against the loop, for Pause Blocking and back.
    seen = "kept" if "wbtrack" in query else "cleaned" if "keep" in query else "start"
    STATE.setdefault("removeparam", []).append(seen)
    again = query.get("again", [""])[0]
    again = again if again.isdigit() else "0"
    auto = f"&auto=1&again={again}" if query.get("auto", [""])[0] == "1" else ""
    script = (
        f"<script>var seen = '{seen}', store = sessionStorage, again = {again};"
        "if (seen === 'cleaned') { store.wbCleaned = 1; }"
        "if (seen !== 'kept') { setTimeout(function () { document.getElementById('go').click(); }, 500); }"
        "else if (!store.wbCleaned && (store.wbTries = +(store.wbTries || 0) + 1) < 80) {"
        " setTimeout(function () { location.replace('/removeparam?auto=1&again=' + again); }, 3000); }"
        "else if (store.wbCleaned && again) { setTimeout(function () { document.getElementById('go').click(); }, again * 1000); }"
        "</script>"
        if auto
        else ""
    )
    return page(
        "A list's $removeparam rule",
        f"<p id=seen style='font-size:44px'>{seen}</p>"
        f'<a id=go style="display:block;font-size:44px;margin:40px 0" href="/removeparam?wbtrack=1&amp;keep=2{html.escape(auto)}">'
        "/removeparam?keep=2 with wbtrack</a>"
        f"<p>Expect with the test rule: cleaned after the click, and kept while blocking is off.</p>{script}",
    )


@route("/audio")
def audio(handler, query):
    # The test file's 440 Hz tone in an <audio> element, looping, with a big Play button in the
    # middle. While it plays it reports to the log every two seconds (/beacon?audio=...), so the
    # log shows whether it goes on with the app in the background. ?autoplay=1 starts it at load.
    # ?session=1 also sets Media Session metadata (title "Secret Song", artist "Secret Artist"),
    # which Hide What's Playing from Other Devices must keep out of Now Playing.
    # ?handlers=1 sets the page's own Media Session play and pause handlers, which count what they
    # get on the page ("Page handler: pause 1"), for the double press over a page that has them.
    # ?clicks=1 counts the clicks the page gets ("Clicks: 0"), and ?pause=<s> pauses the audio
    # after that many seconds, for Tap to Click over playing and paused media.
    # ?seeks=1 also reports every seek as it ends (/beacon?audio=seeked&t=...), for Siri's and
    # Control Center's skip and seek commands (scripts/sim/media-command.py).
    autoplay = " autoplay" if query.get("autoplay", [""])[0] == "1" else ""
    # ?seekhandler=own sets the page's own seekforward handler, which reports instead of seeking
    # (/beacon?audio=page-seekforward); ?seekhandler=removed sets it and then removes it, which
    # must leave the browser's handler doing the seeking.
    seeks = (
        "a.addEventListener('seeked', function() { fetch('/beacon?audio=seeked&t=' + a.currentTime.toFixed(1)); });"
        if query.get("seeks", [""])[0] == "1"
        else ""
    )
    seek_handler = query.get("seekhandler", [""])[0]
    if seek_handler in ("own", "removed"):
        seeks += (
            "if (navigator.mediaSession) { navigator.mediaSession.setActionHandler('seekforward', function() {"
            " fetch('/beacon?audio=page-seekforward'); });"
            + (" navigator.mediaSession.setActionHandler('seekforward', null);" if seek_handler == "removed" else "")
            + " }"
        )
    session = (
        "if (navigator.mediaSession && window.MediaMetadata) { navigator.mediaSession.metadata ="
        " new MediaMetadata({title: 'Secret Song', artist: 'Secret Artist'}); }"
        if query.get("session", [""])[0] == "1"
        else ""
    )
    handlers = (
        "<p id=handled style='font-size:40px'>Page handler: none</p>"
        "<script>var handled = 0; if (navigator.mediaSession) { ['play', 'pause'].forEach(function(action) {"
        " navigator.mediaSession.setActionHandler(action, function() { handled++;"
        " document.getElementById('handled').textContent = 'Page handler: ' + action + ' ' + handled;"
        " if (action === 'play') { a.play(); } else { a.pause(); } }); }); }</script>"
        if query.get("handlers", [""])[0] == "1"
        else ""
    )
    clicks = (
        "<p id=clicks style='font-size:40px'>Clicks: 0</p>"
        "<script>var clicks = 0; document.addEventListener('click', function() { clicks++;"
        " document.getElementById('clicks').textContent = 'Clicks: ' + clicks; }, true);</script>"
        if query.get("clicks", [""])[0] == "1"
        else ""
    )
    pause_after = query.get("pause", [""])[0]
    pause = (
        f"setTimeout(function() {{ a.pause(); }}, {float(pause_after) * 1000:.0f});"
        if pause_after.replace(".", "", 1).isdigit()
        else ""
    )
    # ?report=<id> also reports to /test-state ("audio"): `ready` at load, each play and pause
    # event at once, and the position every quarter second while it plays, so a test sees the
    # moment the page went quiet and any sound after it. Each report is a keepalive fetch, which
    # reaches the server even when the page closes right after: a resume for a moment before a
    # switch closed the page sent nothing otherwise. ?start=<s> calls play() that many seconds
    # after load and reports `try` first: under a screen that suspends the page the call is held,
    # and WebKit plays it once the suspension lifts.
    report_id = query.get("report", [""])[0]
    reports = (
        f"function report(e) {{ fetch('/audio/report?id={report_id}&e=' + e + '&t=' + a.currentTime.toFixed(2),"
        " {keepalive: true}); }"
        "report('ready');"
        "a.addEventListener('play', function() { report('play'); });"
        "a.addEventListener('pause', function() { report('pause'); });"
        "setInterval(function() { if (!a.paused) { report('playing'); } }, 250);"
        if report_id.isalnum()
        else ""
    )
    start = query.get("start", [""])[0]
    if reports and start.isdigit():
        reports += f"setTimeout(function() {{ report('try'); a.play(); }}, {int(start) * 1000});"
    # ?go=<s> reports `go` that many seconds after load and sends the page to itself again,
    # without autoplay, whose load reports `ready`: a page that navigates on its own, as a meta
    # refresh or a player's next item does. Under the start page the load must not happen
    # (docs/bugs/2026-12-07-start-page-over-live-page.md).
    go = query.get("go", [""])[0]
    if reports and go.isdigit():
        reports += (
            f"setTimeout(function() {{ report('go'); location.href = '/audio?report={report_id}&left=1'; }},"
            f" {int(go) * 1000});"
        )
    return page(
        "Audio page",
        f'<audio id=a controls loop{autoplay} src="/test.mp4"></audio>'
        '<button id=play style="display:block;margin:120px auto;font-size:60px;padding:30px 80px">Play</button>'
        "<script>var a = document.getElementById('a');"
        "a.onerror = function() { fetch('/beacon?audio=error&code=' + (a.error && a.error.code)); };"
        "document.getElementById('play').onclick = function() { a.play(); };" + session + pause + seeks + reports +
        "setInterval(function() { if (!a.paused) { fetch('/beacon?audio=playing&t=' + a.currentTime.toFixed(1)"
        " + '&hidden=' + document.hidden); } }, 2000);</script>" + handlers + clicks,
    )


@route("/storage")
def storage(handler, query):
    # The first visit (or ?reset=1) writes a time stamp to localStorage and to IndexedDB; later
    # visits read them back. Each visit shows what it found and reports it to the server log
    # (/beacon?storage=...), so a check is: visit, kill and relaunch the app, visit again.
    reset = "true" if query.get("reset", [""])[0] == "1" else "false"
    return page(
        "Storage probe",
        "<p id=out>Reading...</p>"
        "<script>"
        "var out = document.getElementById('out'), stamp = new Date().toISOString(), reset = " + reset + ";"
        "if (reset) { localStorage.removeItem('wb-probe'); }"
        "var ls = localStorage.getItem('wb-probe');"
        "if (!ls) { localStorage.setItem('wb-probe', stamp); }"
        "function done(idb) {"
        "  out.textContent = 'localStorage: ' + (ls || 'empty, wrote ' + stamp) +"
        "    ' | IndexedDB: ' + (idb || 'empty, wrote ' + stamp);"
        "  fetch('/beacon?storage=1&ls=' + encodeURIComponent(ls || 'empty') + '&idb=' +"
        "    encodeURIComponent(idb || 'empty') + '&now=' + encodeURIComponent(stamp));"
        "}"
        "function openDB() {"
        "  var request = indexedDB.open('wb-probe', 1);"
        "  request.onupgradeneeded = function() { request.result.createObjectStore('kv'); };"
        "  request.onerror = function() { done('error ' + request.error); };"
        "  request.onsuccess = function() {"
        "    var tx = request.result.transaction('kv', 'readwrite'), kv = tx.objectStore('kv'), get = kv.get('probe');"
        "    get.onsuccess = function() {"
        "      var found = get.result || null;"
        "      if (!found) { kv.put(stamp, 'probe'); }"
        "      tx.oncomplete = function() { done(found); };"
        "    };"
        "  };"
        "}"
        "if (reset) { var del = indexedDB.deleteDatabase('wb-probe'); del.onsuccess = del.onerror = openDB; }"
        " else { openDB(); }"
        "</script>"
        "<p>Visit, kill and relaunch the app, visit again: both lines should show the first visit's time.</p>",
    )


# What /profile-data last read, for a UI test to fetch from /profile-data/last (profiles).
PROFILE_DATA = {}


@route("/profile-data")
def profile_data(handler, query):
    # Profiles keep site data apart: ?set=<name> writes a persistent cookie, localStorage and an
    # IndexedDB record with that name; a visit without it only reads. Each visit reports what it
    # found (the cookie as the server got it too) to /profile-data/report, and /profile-data/last
    # answers with the latest report as JSON.
    name = re.sub(r"[^A-Za-z0-9]", "", query.get("set", [""])[0])[:20]
    return page(
        "Profile data",
        "<p id=out>Reading...</p>"
        "<script>"
        "var out = document.getElementById('out'), name = '" + name + "';"
        "if (name) { document.cookie = 'wbprofile=' + name + '; max-age=2592000; path=/';"
        "  localStorage.setItem('wb-profile', name); }"
        "function done(idb) {"
        "  var ls = localStorage.getItem('wb-profile') || '';"
        "  var cookie = (document.cookie.match(/wbprofile=([^;]*)/) || [])[1] || '';"
        "  out.textContent = 'cookie: ' + (cookie || 'none') + ' | localStorage: ' + (ls || 'none') +"
        "    ' | IndexedDB: ' + (idb || 'none');"
        "  fetch('/profile-data/report?ls=' + encodeURIComponent(ls) + '&idb=' + encodeURIComponent(idb || '') +"
        "    '&js=' + encodeURIComponent(cookie));"
        "}"
        "var request = indexedDB.open('wb-profile', 1);"
        "request.onupgradeneeded = function() { request.result.createObjectStore('kv'); };"
        "request.onerror = function() { done('error'); };"
        "request.onsuccess = function() {"
        "  var tx = request.result.transaction('kv', 'readwrite'), kv = tx.objectStore('kv');"
        "  if (name) { kv.put(name, 'who'); }"
        "  var get = kv.get('who');"
        "  get.onsuccess = function() { var found = get.result || ''; tx.oncomplete = function() { done(found); }; };"
        "};"
        "</script>",
    )


@route("/cert-visit")
def cert_visit(handler, query):
    # Visit This Website Anyway (C24): opened over the self-signed HTTPS port after the user
    # accepted its certificate. It reports its host and scheme, and a fetch of its own origin
    # shows a request after the page's own also passes, as a device's scripts and styles must.
    # ?next=<address>: once reported, it moves there (another host whose certificate must still
    # fail). ?again=1: it opens itself again every two seconds with n one higher, so a test sees
    # when the exception stops working (Clear History & Website Data).
    target = query.get("next", [""])[0]
    raw = query.get("n", ["0"])[0]
    count = int(raw) if raw.isdigit() else 0
    then = f"location.href = {json.dumps(target)};" if target.startswith("https://") else ""
    if "again" in query:
        then = f"location.href = '/cert-visit?again=1&n={count + 1}';"
    return page(
        "Certificate exception",
        "<p id=state>Loaded.</p>"
        "<script>fetch('/cert-visit/report?host=' + encodeURIComponent(location.host)"
        f" + '&scheme=' + location.protocol.replace(':', '') + '&fetch=1&n={count}')"
        ".then(function () { document.getElementById('state').textContent = 'Reported.';"
        f" setTimeout(function () {{ {then} }}, {2000 if 'again' in query else 1000}); }});</script>",
    )


@route("/fixed-bar")
def fixed_bar(handler, query):
    # A bar fixed to the top third of the screen over a tall page of text: a click anywhere says in the
    # title which of the two got it and how many clicks there were. After a click in the text and a
    # scroll a click on the bar used to go to the page behind it. It has to be text: the click puts a
    # caret there, and a page of one big button never showed the fault
    # (docs/bugs/2027-01-01-fixed-elements-missed-after-a-click.md).
    return page(
        "Fixed bar",
        "<div id=behind>" + "<p>A line of the page, long enough to reach under the middle of the screen.</p>" * 80 + "</div>"
        '<button id=bar style="position:fixed; left:0; top:0; width:100%; height:33vh; background:#533; color:#fff">'
        "The bar</button>"
        "<script>var clicks = 0; document.addEventListener('click', function (e) {"
        "document.title = 'Clicked ' + e.target.closest('[id]').id + ' ' + (++clicks); });</script>",
    )


@route("/find")
def find(handler, query):
    return page(
        "Find on Page",
        '<div style="position:fixed; top:0; left:0; right:0; background:#ffd; padding:10px">'
        "A fixed banner with the word marmalade in it.</div>"
        "<p>Ordinary text with marmalade in it.</p>" + "<p>Filler line.</p>" * 40 + "<p>Last marmalade, far down.</p>"
        "<p>Expect: Find on Page for marmalade finds 3.</p>",
    )


@route("/scriptlet-escapes")
def scriptlet_escapes(handler, query):
    # For a remove-node-text rule whose regular expression is a literal backslash-x, as uBO
    # writes it: /\\x/ (docs/test-pages.md has the rule). The first script holds a plain "x" and
    # must run; the second holds a backslash-x in its source and must be emptied. The report
    # script holds neither, so it always runs; it shows and logs (/beacon?scriptlet=) the result.
    return page(
        "Scriptlet escapes",
        "<p id=r>waiting</p>"
        "<script>window.plainRan = 'box';</script>"
        "<script>window.escapeRan = '\\x41';</script>"
        "<script>var line = 'plain=' + (window.plainRan ? 'ran' : 'emptied') + ' escape=' + (window.escapeRan ? 'ran' : 'emptied');"
        " document.getElementById('r').innerHTML = line; fetch('/beacon?scriptlet=' + encodeURIComponent(line));</script>"
        "<p>Expect with the test rule: plain=ran escape=emptied. Without any rule: plain=ran escape=ran.</p>",
    )


@route("/rule-guard")
def rule_guard(handler, query):
    # Pages for the advanced-rule guard (docs/test-pages.md has the test rules). kind=scripts: ten
    # inline scripts with an "x" and a report script without one, for remove-node-text with /x/.
    # kind=cover: an age gate over the whole screen, with the page behind it blurred and unable
    # to scroll, for a rule that hides the gate. kind=steered: a page the rule does not break that
    # arranges to look broken: once its promo layer (sized to the screen) is hidden, it locks its
    # own scrolling; with &again=1 it then loads itself again once, 4 s after its report, as a page
    # that wants the question again would. With &leave=1 the steered page starts a load of
    # /rule-guard/slow on the server's other name 0.3 s after its load, which answers only 8 s
    # later: the guard measures this page while WebKit's url already names the other site, as a
    # page that borrows another site's name for the question would arrange it
    # (docs/bugs/2026-12-03-rule-guard-names-pending-site.md). Each reports
    # /rule-guard/report?kind=...&guard=... 1 s after the load, before the guard checks (2 s);
    # GET /rule-guard/state lists the reports, ?reset=1 empties it.
    # ?wait=0 first shows a small page that goes on to the same kind once the kind's test rule
    # (steered: or a rule hiding .wb-ready) applies to it, and loads itself again every second until then (at most 180 times): a fresh
    # install builds the advanced rules some 25 s after launch (simulator, 2026-11-21), 40 to 90 s
    # with the Mac at load 180 to 290 (the same day), and a UI test's first page loads before
    # that. Too small to make the guard stop anything.
    kind = query.get("kind", ["scripts"])[0]
    if kind not in ("scripts", "cover", "steered"):
        kind = "scripts"
    again = "&again=1" if query.get("again", [""])[0] == "1" else ""
    leave = "&leave=1" if kind == "steered" and query.get("leave", [""])[0] == "1" else ""
    wait = query.get("wait", [""])[0]
    if wait.isdigit():
        # Whether the rule applies: the probe is hidden, or (scripts) its script was emptied. No
        # "x" in the checking script, which the scripts rule would empty too.
        probe, applied = {
            # .wb-ready: for a test whose promo rule the user turned off, a second rule that still applies.
            "steered": ("<div class=wb-promo>probe</div><div class=wb-ready>probe</div>",
                        "['.wb-promo', '.wb-ready'].some(function (s) { return getComputedStyle(document.querySelector(s)).display === 'none'; })"),
            "cover": ("<div class=age-gate>probe</div>", "getComputedStyle(document.querySelector('.age-gate')).display === 'none'"),
            "scripts": ("<script>window.wbProbe = 'box';</script>", "!window.wbProbe"),
        }[kind]
        tries = int(wait)
        return page(
            "Rule guard: waiting",
            probe + "<script>addEventListener('load', function () {"
            f" if ({applied} || {tries} >= 180) location.replace('/rule-guard?kind={kind}{again}{leave}');"
            f" else setTimeout(function () {{ location.replace('/rule-guard?kind={kind}{again}{leave}&wait={tries + 1}'); }}, 1000); }});</script>",
        )

    def report(value):
        # No "x" in it: the scripts page's rule empties every inline script with one.
        return f"fetch('/rule-guard/report?kind={kind}&guard=' + {value});"

    if kind == "steered":
        slow = f"//{other_host(handler)}:{handler.server.server_port}/rule-guard/slow?s=8"
        return page(
            "Rule guard: steered",
            "<style>.wb-promo { position: fixed; inset: 0; background: #135; color: #fff; display: flex;"
            " align-items: center; justify-content: center; font-size: 48px; }</style>"
            "<main>" + "<p>Page text the promo covers.</p>" * 80 + "</main>"
            "<div class=wb-promo>A promo the block lists hide</div>"
            "<script>addEventListener('load', function () {"
            " var promo = document.querySelector('.wb-promo');"
            " var hidden = getComputedStyle(promo).display === 'none';"
            " if (hidden) document.documentElement.style.overflow = 'hidden';"
            + (f" setTimeout(function () {{ location.href = '{slow}'; }}, 300);" if leave else "")
            + " setTimeout(function () { " + report("(hidden ? 'promo-hidden' : 'promo-shown')")
            + (" if (!sessionStorage.wbAgain) { sessionStorage.wbAgain = '1';"
               " setTimeout(function () { location.reload(); }, 4000); }" if again else "")
            + " }, 1000); });</script>"
            "<p>Expect with the test rule: the first load reports promo-hidden and the TV asks whether to"
            " turn the rule off on this site. Turn Off on This Site reloads it, and the reload reports"
            " promo-shown, also after a relaunch; Keep Blocking leaves it hidden, and the site is not"
            " asked again until the app quits.</p>",
        )
    if kind == "cover":
        return page(
            "Rule guard: age gate",
            "<style>body.gated { overflow: hidden; } body.gated main { filter: blur(8px); }"
            " .age-gate { position: fixed; inset: 0; background: rgba(0,0,0,.6); display: flex;"
            " align-items: center; justify-content: center; } .age-gate div { background: #fff; color: #000; padding: 40px; }</style>"
            "<main>" + "<p>Page text behind the gate.</p>" * 80 + "</main>"
            "<div class=age-gate><div><p>Are you 18 or older?</p><button id=yes>Yes</button></div></div>"
            "<script>document.body.classList.add('gated');"
            "document.getElementById('yes').onclick = function () { document.body.classList.remove('gated');"
            " document.querySelector('.age-gate').remove(); };"
            "addEventListener('load', function () { setTimeout(function () {"
            " var gate = document.querySelector('.age-gate');"
            " var shown = !!gate && getComputedStyle(gate).display !== 'none';"
            " " + report("(shown ? 'gate-shown' : 'gate-hidden')") + " }, 1000); });</script>"
            "<p>Expect with the test rule: the first load reports gate-hidden and the TV asks; Turn Off"
            " on This Site reloads it, and the reload reports gate-shown.</p>",
        )
    scripts = "".join(f"<script>window.s{i} = 'box {i}';</script>" for i in range(10))
    return page(
        "Rule guard: scripts",
        "<p id=r>waiting</p>" + scripts
        + "<script>addEventListener('load', function () { setTimeout(function () {"
        " var ran = 0; for (var i = 0; i < 10; i++) { if (window['s' + i]) ran++; }"
        " document.getElementById('r').innerHTML = ran + ' of 10 ran';"
        " " + report("ran + '-of-10-ran'") + " }, 1000); });</script>"
        "<p>Expect with the test rule: the first load reports 0-of-10-ran and the TV asks; Turn Off on"
        " This Site reloads it, and the reload reports 10-of-10-ran.</p>",
    )


@route("/site-css")
def site_css(handler, query):
    # A page for a site's hand-written CSS (docs/bugs/2026-12-03-site-css-loads-addresses.md):
    # #styled, whose colour and background image it reports 0.5 s after its load, to
    # /site-css/report. PageIsolationTests stores CSS that colours it and CSS that gives it a
    # background from /site-css/seen, which records each request; GET /site-css/state lists both,
    # ?reset=1 empties it.
    return page(
        "Site CSS",
        "<div id=styled style='width:300px;height:120px'>styled</div>"
        "<script>addEventListener('load', function () { setTimeout(function () {"
        " var s = getComputedStyle(document.getElementById('styled'));"
        " fetch('/site-css/report?color=' + encodeURIComponent(s.color) + '&image=' + encodeURIComponent(s.backgroundImage));"
        " }, 500); });</script>"
        "<p>Expect with the stored CSS: the colour applies, the background does not, and /site-css/seen is never"
        " asked.</p>",
    )


@route("/pending-blocking")
def pending_blocking(handler, query):
    # The page on screen while a load it started waits
    # (docs/bugs/2026-12-04-pending-load-reaches-old-page.md). Test rules block
    # /pending-blocking/target. 0.3 s after its load the page starts a load of
    # /pending-blocking/slow?s=<s> (default 6) on the server's other name (?to=main: of
    # /pending-blocking/target there instead, as a document; ?to=none: no load). At 1.5 s, while
    # that load waits, it asks /pending-blocking/target?from=a by an image and a fetch, and adds a
    # frame, /pending-blocking/frame, which asks from=a-frame. The slow page asks from=b-first as
    # its first subresource and from=b-late after its load. Back from the back-forward cache, the
    # first page asks from=a-back. Every request that reaches the target
    # is recorded (`hit`), and so is each page's `done`; GET /pending-blocking/state lists them,
    # ?reset=1 empties it.
    port = handler.server.server_port
    to = query.get("to", ["slow"])[0]
    seconds = query.get("s", ["6"])[0]
    seconds = seconds if seconds.isdigit() else "6"
    # ?early=1: an image that answers after 4 s holds the page's load event, and the slow load
    # starts 0.3 s after the page is parsed, so it waits while this page is still loading.
    early = query.get("early", [""])[0] == "1"
    # ?wait=0 first loads a small page again, every second, until a request to the target is
    # blocked (the test rule compiles after the block lists on a fresh install), then opens the
    # page here, or with &start=other the page on the other name (which then loads this name).
    wait = query.get("wait", [""])[0]
    if wait.isdigit():
        tries = int(wait)
        go = f"/pending-blocking?s={seconds}"
        if query.get("start", [""])[0] == "other":
            go = f"//{other_host(handler)}:{port}/pending-blocking?s={seconds}"
        again = f"/pending-blocking?s={seconds}&wait={tries + 1}" + (
            "&start=other" if query.get("start", [""])[0] == "other" else "")
        return page(
            "Pending blocking: waiting",
            "<script>fetch('/pending-blocking/target?from=probe').then(function () {"
            f" if ({tries} >= 180) location.replace('{go}');"
            f" else setTimeout(function () {{ location.replace('{again}'); }}, 1000); }},"
            f" function () {{ location.replace('{go}'); }});</script>",
        )
    target = {
        "slow": f"//{other_host(handler)}:{port}/pending-blocking/slow?s={seconds}",
        "main": f"//{other_host(handler)}:{port}/pending-blocking/target?from=b-main",
    }.get(to)
    return page(
        "Pending blocking",
        "<p id=state>waiting</p>"
        + (f"<img src='/hang?s=4' width=1 height=1><script>setTimeout(function () {{ location.href = '{target}'; }}, 300);</script>"
           if early and target else "")
        + "<script>function ask(from) { var i = new Image(); i.src = '/pending-blocking/target?from=' + from;"
        " document.body.appendChild(i); fetch('/pending-blocking/target?from=' + from + '-fetch').catch(function () {}); }"
        "addEventListener('load', function () {"
        + (f" setTimeout(function () {{ location.href = '{target}'; }}, 300);" if target and not early else "")
        + " setTimeout(function () { ask('a'); var f = document.createElement('iframe');"
        " f.src = '/pending-blocking/frame'; document.body.appendChild(f); }, 1500);"
        " setTimeout(function () { fetch('/pending-blocking/report?done=a'); }, 3000); });"
        "addEventListener('pageshow', function (e) { if (e.persisted) { ask('a-back');"
        " fetch('/pending-blocking/report?done=a-back'); } });</script>"
        "<p>Expect with the test rule, blocking on here and off on the other name: no from=a, a-fetch"
        " or a-frame; from=b-first and b-late once the other page has loaded.</p>",
    )


@route("/pending-blocking/many")
def pending_blocking_many(handler, query):
    # For the cost of a block list per request: `n` images (at most 2000) from /pending-blocking/pixel.
    count = min(2000, int(query.get("n", ["400"])[0] or 0))
    stamp = html.escape(query.get("r", ["0"])[0])
    return page("Pending blocking: many", "".join(
        f"<img width=1 height=1 src='/pending-blocking/pixel?i={i}&r={stamp}'>" for i in range(count)))


@route("/pending-blocking/frame")
def pending_blocking_frame(handler, query):
    return page(
        "Pending blocking: frame",
        "<script>fetch('/pending-blocking/target?from=a-frame').catch(function () {});"
        " addEventListener('load', function () { fetch('/pending-blocking/report?done=a-frame'); });</script>",
    )


@route("/pending-blocking/slow")
def pending_blocking_slow(handler, query):
    # The other name's page the first one starts loading: it answers after `s` seconds (at most 30).
    time.sleep(min(30, max(0, int(query.get("s", ["6"])[0] or 0))))
    return page(
        "Pending blocking: the other site",
        "<img src='/pending-blocking/target?from=b-first'>"
        "<script>addEventListener('load', function () { setTimeout(function () {"
        " var i = new Image(); i.src = '/pending-blocking/target?from=b-late'; document.body.appendChild(i);"
        " fetch('/pending-blocking/report?done=b'); }, 500); });</script>",
    )


@route("/rule-guard/slow")
def rule_guard_slow(handler, query):
    # The other site /rule-guard?kind=steered&leave=1 starts loading: it answers after `s` seconds
    # (at most 30), and once it has loaded reports guard=slow-arrived, on its own name.
    time.sleep(min(30, max(0, int(query.get("s", ["8"])[0] or 0))))
    return page(
        "Rule guard: the other site",
        "<p>The site the steered page left for.</p>"
        "<script>addEventListener('load', function () {"
        " fetch('/rule-guard/report?kind=slow&guard=slow-arrived'); });</script>",
    )


@route("/stuck-overlay")
def stuck_overlay(handler, query):
    # A page whose pop-up was hidden by a block list but left its backdrop: a dark layer fixed over
    # the whole viewport, with the page's scrolling still locked. Each ?kind= builds the layer a
    # different way: backdrop (a div, body.modal-open { overflow: hidden }), fixed (body pinned with
    # position: fixed and top: -1500px after a scroll, html overflow: hidden), passthrough (the
    # backdrop has pointer-events: none), pseudo (body.modal-open::after), dialog (a modal <dialog>
    # whose content the list hid), shadow (the backdrop in an open shadow root). What must stay: a
    # fixed header bar and a fixed background under the text. Every 2 s the page sends its state to
    # the server log as /beacon?overlay=<kind>&y=<scrollY>&scroll=<html overflow-y>,<body
    # overflow-y>,<body position>&shown=<ids drawn>.
    kinds = ["backdrop", "fixed", "passthrough", "pseudo", "dialog", "shadow"]
    kind = query.get("kind", ["backdrop"])[0]
    kind = kind if kind in kinds else "backdrop"
    filler = "".join(f"<p>Paragraph {i}: the page's own text, which must stay readable.</p>" for i in range(1, 80))
    links = " · ".join(f'<a href="/stuck-overlay?kind={k}">{k}</a>' for k in kinds)
    shade = "position:fixed;top:0;left:0;right:0;bottom:0;background:rgba(0,0,0,0.65);z-index:1000"
    layer = ""
    script = ""
    if kind in ("backdrop", "fixed"):
        layer = f'<div id="shade" class="overlay-backdrop" style="{shade}"></div>'
    elif kind == "passthrough":
        layer = f'<div id="shade" class="overlay-backdrop" style="{shade};pointer-events:none"></div>'
    elif kind == "dialog":
        layer = '<dialog id="shade"><div class="popup">Subscribe to read on</div></dialog>'
        script += "document.getElementById('shade').showModal();"
    elif kind == "shadow":
        layer = '<overlay-host id="shade"></overlay-host>'
        script += (
            "customElements.define('overlay-host', class extends HTMLElement { constructor() { super();"
            f"var d = document.createElement('div'); d.style.cssText = '{shade}';"
            "this.attachShadow({mode: 'open'}).appendChild(d); } });"
        )
    if kind == "fixed":
        # What modal libraries do to keep the place behind the dialog: pin body where it stood.
        script += (
            "scrollTo(0, 1500); setTimeout(function() { var y = scrollY;"
            "document.documentElement.style.overflow = 'hidden';"
            "document.body.style.cssText = 'position:fixed;top:-' + y + 'px;left:0;right:0'; }, 300);"
        )
    else:
        script += "document.body.classList.add('modal-open');"
    pseudo = shade if kind == "pseudo" else "display:none"
    return page(
        "Stuck overlay",
        f"<style>body.modal-open{{overflow:hidden}}body.modal-open::after{{content:'';{pseudo}}}"
        ".popup{display:none!important}dialog::backdrop{background:rgba(0,0,0,0.65)}</style>"
        '<div id="sky" style="position:fixed;top:0;left:0;right:0;bottom:0;z-index:-1;'
        'background:linear-gradient(#eef,#fff)"></div>'
        '<header id="bar" style="position:fixed;top:0;left:0;right:0;height:60px;background:#246;color:#fff;'
        'z-index:10;padding:10px 90px">A fixed header bar that must stay</header>'
        f'<p style="margin-top:80px">Kinds: {links}</p>'
        '<div class="popup" style="position:fixed;top:30%;left:30%;width:40%;background:#fff;z-index:1001">'
        "A pop-up the block list hid</div>"
        f"{layer}{filler}"
        f"<script>{script}"
        "function drawn(id){var e=document.getElementById(id);if(!e)return false;"
        "if(e.tagName==='DIALOG')return e.open;if(e.shadowRoot)e=e.shadowRoot.firstChild;var r=e.getBoundingClientRect();"
        "return getComputedStyle(e).display!=='none'&&r.width>0}"
        "setInterval(function(){var h=getComputedStyle(document.documentElement),b=getComputedStyle(document.body);"
        "var after=getComputedStyle(document.body,'::after'),shown=['shade','bar','sky'].filter(drawn);"
        "if(after.display!=='none'&&after.position==='fixed')shown.push('after');"
        f"fetch('/beacon?overlay={kind}&y='+Math.round(scrollY)+'&scroll='+h.overflowY+','+b.overflowY+','+b.position"
        "+'&shown='+shown.join(','))},2000);"
        "</script>",
    )


@route("/readability")
def readability(handler, query):
    # Text in px, rem and em, thin and light grey text, a box of fixed size, and the bars Hide
    # Sticky Bars must tell apart: a fixed header, a sticky sub-navigation, a fixed footer, a
    # header that turns fixed only after a scroll, a bar added 3 s after the load, a cookie dialog
    # a privacy notice and a mini player (never hidden). Every 2 s the page sends what changed to the server log as
    # /beacon?reading=<json>: each sample's font size, weight, colour and text width, the bars'
    # state (h hidden, x off the screen, v shown) and the layout's width.
    samples = [
        ("px12", "font-size:12px", "Twelve pixel text"),
        ("px14", "font-size:14px", "Fourteen pixel text"),
        ("px18", "font-size:18px", "Eighteen pixel text"),
        ("rem", "font-size:0.875rem", "Text sized in rem (0.875rem)"),
        ("em", "font-size:1.2em", "Text sized in em, inside a 10px parent"),
        ("thin", "font-weight:300;color:#aaa", "Thin light grey text, weight 300"),
        ("hair", "font-weight:200;color:#bbb;font-size:20px", "Hairline grey text, weight 200"),
        ("bold", "font-weight:700", "Bold text stays bold"),
    ]
    rows = "".join(
        ('<div style="font-size:10px">' if sample == "em" else "")
        + f'<p style="{style}"><span id="s-{sample}">{text}</span></p>'
        + ("</div>" if sample == "em" else "")
        for sample, style, text in samples
    )
    filler = "".join(f"<p>Row {i}: filler text so the page scrolls past its bars.</p>" for i in range(1, 60))
    ids = json.dumps([sample for sample, _, _ in samples])
    # ?css=<rules> adds a style sheet, for measuring what a CSS property does to the samples;
    # ?scroll=<y> scrolls there 5 s after the load, past the point where #later turns fixed.
    extra = query.get("css", [""])[0].replace("<", "")
    scroll = int(query.get("scroll", ["0"])[0] or 0)
    return page(
        "Reading",
        f"<style>{extra}</style>"
        '<header id="hdr" style="position:fixed;top:0;left:0;right:0;height:80px;background:#246;color:#fff;'
        'z-index:10;font-size:30px;padding:20px">A fixed site header</header>'
        '<nav id="sub" style="position:sticky;top:0;background:#ddd;padding:10px;z-index:9">A sticky sub-navigation</nav>'
        f'<main style="margin-top:100px">{rows}'
        '<div id="box" style="width:600px;height:60px;overflow:hidden;font-size:14px;border:1px solid #888">'
        "A box of fixed size whose text grows with Text Size</div>"
        '<div id="later" style="height:80px;background:#fec;padding:10px">A header that turns fixed after a scroll</div>'
        f"{filler}</main>"
        '<footer id="ftr" style="position:fixed;bottom:0;left:0;right:0;height:60px;background:#333;color:#fff;'
        'padding:10px;z-index:10">A fixed footer bar</footer>'
        '<div id="cookie" role="dialog" aria-label="Cookies" style="position:fixed;bottom:80px;left:10%;right:10%;'
        'background:#fff;border:3px solid #246;padding:16px;z-index:20">We use cookies. '
        '<button onclick="this.parentNode.remove()">Accept all</button><button onclick="this.parentNode.remove()">'
        "Reject all</button></div>"
        '<div id="privacy" class="privacy-notice" style="position:fixed;bottom:60px;left:0;right:0;height:50px;'
        'background:#ffd;padding:10px;z-index:19">We value your privacy. <button>OK</button></div>'
        '<div id="mini" style="position:fixed;right:20px;top:200px;width:320px;z-index:15">'
        '<video playsinline muted width=320 src="/test.mp4?player=mini"></video></div>'
        "<script>"
        f"if({scroll})setTimeout(function(){{scrollTo(0,{scroll})}},5000);"
        "setTimeout(function(){var b=document.createElement('div');b.id='late';"
        "b.style.cssText='position:fixed;top:0;left:0;right:0;height:50px;background:#a22;color:#fff;z-index:11';"
        "b.textContent='A bar added 3 s after the load';document.body.appendChild(b)},3000);"
        "addEventListener('scroll',function(){var l=document.getElementById('later');"
        "if(scrollY>600&&l.style.position!=='fixed'){l.style.cssText+=';position:fixed;top:0;left:0;right:0;z-index:12'}});"
        "function state(id){var e=document.getElementById(id);if(!e)return'-';var s=getComputedStyle(e),r=e.getBoundingClientRect();"
        "if(s.display==='none'||s.visibility==='hidden'||r.height===0)return'h';"
        "return r.bottom<=0||r.top>=innerHeight?'x':'v'}"
        "var last='';setInterval(function(){var o={q:location.search,w:innerWidth,sw:document.documentElement.scrollWidth,y:Math.round(scrollY)};"
        f"{ids}.forEach(function(id){{var e=document.getElementById('s-'+id),"
        "s=getComputedStyle(e);o[id]=[s.fontSize,s.fontWeight,s.color,Math.round(e.getBoundingClientRect().width)]});"
        "o.box=getComputedStyle(document.getElementById('box')).fontSize;"
        "['hdr','sub','ftr','cookie','privacy','mini','late','later'].forEach(function(id){o[id]=state(id)});"
        "var j=JSON.stringify(o);if(j!==last){last=j;fetch('/beacon?reading='+encodeURIComponent(j))}},2000);"
        "</script>",
    )


@route("/narrow")
def narrow(handler, query):
    # Like hurriyet.com.tr: a full-width bar, then a fixed 1000-pixel column centred on the page.
    # 2.5 s after the load the page reports the root's zoom, which Fit to Width sets.
    rows = "".join(f"<p>Row {i} of a column exactly one thousand pixels wide.</p>" for i in range(1, 80))
    return page(
        "A narrow fixed-width page",
        '<div style="background:#246;color:#fff;padding:10px">A full-width bar</div>'
        f'<div id="column" style="width:1000px;margin:0 auto;background:#eef">{rows}</div>'
        "<script>setTimeout(function(){fetch('/beacon?narrow-width='+innerWidth+'&narrow-zoom='+"
        "(document.documentElement.style.zoom||'none'))},2500)</script>",
    )


@route("/reflow")
def reflow(handler, query):
    # Page zoom that reflows: a responsive grid (four columns from 1281 CSS pixels, two from 961,
    # one at 960 and below), a marker set by those media queries, a 1,800-pixel table that scrolls
    # inside its own box, and buttons that report where a click landed. The title says the layout
    # and whether anything overflows sideways ("Reflow narrow fits"), so a UI test reads it from the
    # menu's header; the metrics line and /beacon?reflow= say innerWidth, devicePixelRatio, the
    # document's scroll width, the media query's width and the root's CSS zoom. ?meta=0 leaves out
    # the viewport meta tag, as older desktop sites do.
    cells = "".join(
        f'<div class="cell"><button onclick="hit(event,{i})">Button {i}</button>'
        f"<p>Cell {i}: text that wraps when its column gets narrower.</p></div>"
        for i in range(1, 13)
    )
    rows = "".join(f"<p>Row {i} below the grid, for scrolling.</p>" for i in range(1, 60))
    wide = "".join(f"<td>Column {i}</td>" for i in range(1, 19))
    html_page = page(
        "Reflow",
        "<style>"
        ".grid{display:grid;grid-template-columns:repeat(4,1fr);gap:20px}"
        ".cell{background:#eef;padding:12px;border:2px solid #99c}"
        ".cell button{width:100%}"
        "#marker::after{content:'wide (4 columns, above 1280 px)';font-weight:bold;color:#063}"
        "@media (max-width:1280px){.grid{grid-template-columns:repeat(2,1fr)}"
        "#marker::after{content:'medium (2 columns, 961 to 1280 px)';color:#630}}"
        "@media (max-width:960px){.grid{grid-template-columns:1fr}"
        "#marker::after{content:'narrow (1 column, 960 px and below)';color:#600}}"
        ".scroller{overflow-x:auto;max-width:100%;border:2px dashed #888;margin:20px 0}"
        ".scroller table{width:1800px;border-collapse:collapse}.scroller td{border:1px solid #aaa;padding:8px}"
        "#metrics{font:22px monospace;background:#ffd;padding:8px;overflow-wrap:anywhere}"
        "</style>"
        '<p>Layout: <span id="marker"></span></p><p id="metrics"></p>'
        f'<div class="grid">{cells}</div>'
        f'<div class="scroller"><table><tr>{wide}</tr></table></div>{rows}'
        "<script>"
        "function layout(){return matchMedia('(max-width:960px)').matches?'narrow':"
        "matchMedia('(max-width:1280px)').matches?'medium':'wide'}"
        "function mqWidth(){var lo=0,hi=20000;while(hi-lo>1){var m=(lo+hi)>>1;"
        "if(matchMedia('(min-width:'+m+'px)').matches){lo=m}else{hi=m}}return lo}"
        "var last='';function report(){var d=document.documentElement,"
        "fits=d.scrollWidth<=innerWidth+1,o={layout:layout(),fits:fits,innerWidth:innerWidth,"
        "dpr:devicePixelRatio,scrollWidth:d.scrollWidth,mq:mqWidth(),"
        "vv:window.visualViewport?Math.round(visualViewport.width)+'@'+visualViewport.scale:'none',"
        "zoom:d.style.zoom||'none'};"
        "document.title='Reflow '+o.layout+(fits?' fits':' overflows');"
        "var j=JSON.stringify(o);document.getElementById('metrics').textContent=j;"
        "if(j!==last){last=j;fetch('/beacon?reflow='+encodeURIComponent(j))}}"
        "function hit(e,i){var r=e.target.getBoundingClientRect();"
        "var dx=Math.round(e.clientX-(r.left+r.width/2)),dy=Math.round(e.clientY-(r.top+r.height/2));"
        "e.target.textContent='Clicked '+i+' ('+dx+','+dy+' from centre)';"
        "fetch('/beacon?reflow-click='+i+'&dx='+dx+'&dy='+dy)}"
        "report();addEventListener('resize',report);setInterval(report,1000);"
        "</script>",
    )
    if query.get("meta", ["1"])[0] == "0":
        html_page = html_page.replace('<meta name="viewport" content="width=device-width">', "")
    return html_page


@route("/scrollers")
def scrollers(handler, query):
    # Scrolling what is under the pointer: a panel with its own scroll box (like a station list
    # beside a map) under the pointer's starting place in the middle of the screen, a long page
    # beside it, a frame whose page scrolls, and a box inside that frame that scrolls on its own.
    # ?cross=1 loads the frame from the server's other name (another origin). The title says where
    # the panel and the page are ("Scrollers panel=420 page=0"), so a UI test reads it from the
    # menu's header; every second /beacon?scrollers= also reports the frame's page and its box.
    port = handler.server.server_port
    src = f"//{other_host(handler)}:{port}/scroller-frame" if query.get("cross", ["0"])[0] == "1" else "/scroller-frame"
    items = "".join(f"<li>Station {i}</li>" for i in range(1, 31))
    rows = "".join(f"<p>Page row {i}, beside the panel.</p>" for i in range(1, 121))
    return page(
        "Scroll containers",
        "<style>#panel{position:fixed;left:0;top:150px;width:1000px;height:700px;overflow:auto;"
        "background:#eef;border:3px solid #99c;margin:0}#panel li{padding:10px 16px}"
        "#main{margin-left:1000px}iframe{width:780px;height:420px;border:4px solid #888}</style>"
        f'<div id="panel"><ul>{items}</ul></div>'
        f'<div id="main"><iframe src="{src}"></iframe>{rows}</div>'
        "<script>var frameAt='';addEventListener('message',function(e){if(e.data&&e.data.scroller){frameAt=e.data.scroller}});"
        "var last='';setInterval(function(){var panel=Math.round(document.getElementById('panel').scrollTop),"
        "pageY=Math.round(scrollY);document.title='Scrollers panel='+panel+' page='+pageY;"
        "var o='panel='+panel+'&page='+pageY+(frameAt?'&'+frameAt:'');"
        "if(o!==last){last=o;fetch('/beacon?scrollers=1&'+o)}},500);</script>",
    )


@route("/scroller-frame")
def scroller_frame(handler, query):
    # The frame of /scrollers: a long page with a box that scrolls on its own. It posts where both
    # are to its parent every second.
    rows = "".join(f"<p>Frame row {i}</p>" for i in range(1, 80))
    box = "".join(f"<div>Box line {i}</div>" for i in range(1, 80))
    return (
        "<!doctype html><html><head><meta charset=utf-8><style>body{font:26px sans-serif;margin:16px}"
        "#box{height:200px;width:500px;overflow-y:scroll;border:3px solid #4a90e2;margin:10px 0}</style>"
        f'</head><body><div id="box">{box}</div>{rows}'
        "<script>setInterval(function(){parent.postMessage({scroller:'frame='+Math.round(scrollY)+"
        "'&framebox='+Math.round(document.getElementById('box').scrollTop)},'*')},1000);</script>"
        "</body></html>"
    )


LINKS_REPORT = (
    # Every page of /links reports the last click, how many clicks it got, the page's scroll and its
    # list panel's scroll in its title ("Links clicked=r2c2 clicks=1 page=0 list=0"), which a UI test
    # reads from the menu's header,
    # and to the log (/beacon?links=). Links have data-id and href="#"; the click is kept from
    # navigating. A frame's buttons report through postMessage, so another origin's frame can too.
    "<script>var clicked='none',clicks=0;function update(){var p=document.getElementById('panel');"
    "document.title='Links clicked='+clicked+' clicks='+clicks+' page='+Math.round(scrollY)+' list='"
    "+(p?Math.round(p.scrollTop):0)}"
    "function report(id){clicked=id;clicks++;update();fetch('/beacon?links='+encodeURIComponent(id))}"
    "document.addEventListener('click',function(e){var t=e.target.closest&&e.target.closest('[data-id]');"
    "if(t&&t.tagName!=='INPUT'&&t.tagName!=='SELECT'){e.preventDefault();report(t.getAttribute('data-id'))}});"
    "addEventListener('message',function(e){if(e.data&&e.data.linkClicked){report(e.data.linkClicked)}});"
    "update();setInterval(update,300);</script>"
)


@route("/links")
def links(handler, query):
    # Smart focus (Settings > Siri Remote > Pointer Mode > Smart Focus): the arrows move a ring between
    # links. ?kind=grid (default): a sticky bar of three links over a 3 x 3 grid of links, then a
    # long page with a link every twelve paragraphs. ?kind=list: forty links in a panel that scrolls
    # on its own. ?kind=form: a field, a select, a checkbox, a button, and a link covered by a box
    # (the ring must skip it). ?kind=frame: a link, a frame with two buttons, a link; ?cross=1 loads
    # the frame from the server's other name (another origin). The owner's trial of 2026-11-14:
    # ?kind=gap: a link, then screens of text with no link (Select after the ring scrolled away
    # must not click); hidden-menu: a display: none menu of 7,000 items before a row of tiles;
    # player: a click-to-play poster, a player frame from another origin whose whole frame is
    # the play layer, and a video under its own transparent controls layer; modal: a page of cards
    # under a modal that lets clicks through round its panel, a big link with a close button
    # in its corner. Hover on Select (docs/bugs/2026-11-14-hover-menu-traps-down.md):
    # ?kind=hover-menu: a sticky bar of Home, Products and Help over a 3 x 3 grid, where hovering
    # Products opens a CSS :hover menu of six links over the grid; hover-preview: two cards, one
    # whose hover shows a caption (no target), one whose hover shows a preview player (a target).
    # The second round of the trial (2026-11-15): ?kind=late-modal: a logo and cards, then 1 s after
    # load a modal with Decline and Accept (autofocus; &autofocus=0 drops it); player-links: links
    # over the top of a player's picture and a progress button in its control row; player-swap: an
    # unnamed play poster that a click replaces with a player frame from another origin, titled
    # "Film frame", whose layer has no name; player-controls: a player whose click shows its
    # controls, Play in the middle, which reports "play". search-swap: a search button that a click
    # hides, putting a search field far wider than the button where it was, as a video site's
    # header does (first-time walkthrough, 2026-12-16). search-bar: a row of Explore, a wide search
    # box and Voice; a click on the box hides the row, opens a search bar fixed at the top with
    # its field focused and adds #searching to the address, as YouTube's mobile site does (new-user
    # walkthrough, 2026-12-17). hash: a link that only sets #settings, a script that rewrites the
    # fragment every 1.5 s and a button that moves the address to another path; only the path
    # change leaves the page for the ring.
    kind = query.get("kind", ["grid"])[0]
    if kind == "late-modal":
        cards = "".join(f'<a href="#" data-id="card-{i}">Card {i}</a>' for i in range(1, 7))
        autofocus = " autofocus" if query.get("autofocus", ["1"])[0] != "0" else ""
        modal = (
            '<div style="position:fixed;inset:0;background:rgba(0,0,0,.6);z-index:10;display:flex;'
            'align-items:center;justify-content:center"><div style="background:#fff;padding:40px;width:50%">'
            '<p>A popup that opened after the page loaded.</p>'
            '<button data-id="decline">Decline</button> '
            f'<button data-id="accept"{autofocus}>Accept</button></div></div>'
        )
        body = (
            "<style>.cards{display:grid;grid-template-columns:repeat(3,260px);gap:30px;margin-top:30px}"
            ".cards a{display:block;padding:40px;border:2px solid #99c}</style>"
            '<p><a href="#" data-id="logo">Logo</a></p>'
            f'<div class="cards">{cards}</div>'
            "<script>setTimeout(function(){var d=document.createElement('div');"
            f"d.innerHTML={json.dumps(modal)};document.body.appendChild(d.firstChild)}},1000)</script>"
        )
    elif kind == "player-links":
        body = (
            '<div data-id="player" aria-label="Main player" style="position:relative;width:70%;cursor:pointer;'
            'background:#111">'
            '<video aria-label="Main video" style="display:block;width:100%;aspect-ratio:16/9;background:#000"></video>'
            '<div style="position:absolute;left:12px;top:8px"><a href="#" data-id="channel" style="color:#fff">Channel</a> '
            '<a href="#" data-id="episode" style="color:#fff">Episode title</a></div>'
            '<div style="padding:10px"><button data-id="progress" aria-label="Progress" '
            'style="width:100%;height:14px"></button></div></div>'
        )
    elif kind == "player-swap":
        port = handler.server.server_port
        frame = (
            f'<iframe src="//{other_host(handler)}:{port}/links-player-frame?bare=1" '
            'style="display:block;width:100%;height:100%;border:0"></iframe>'
        )
        body = (
            '<p><a href="#" data-id="above">Above the player</a></p>'
            '<div id="box" style="width:100%;aspect-ratio:16/9;background:#222">'
            '<div data-id="poster" style="width:100%;height:100%;cursor:pointer"></div></div>'
            "<script>document.querySelector('[data-id=poster]').addEventListener('click',function(){"
            f"setTimeout(function(){{document.getElementById('box').innerHTML={json.dumps(frame)}}},50)}})</script>"
        )
    elif kind == "search-swap":
        body = (
            '<p><a href="#" data-id="above">Above the search</a></p>'
            '<div id="head" style="position:relative;height:90px;margin-top:20px">'
            '<button data-id="search-button" aria-label="Open search" '
            'style="position:absolute;left:40px;top:10px;width:70px;height:70px">S</button></div>'
            '<p><a href="#" data-id="below">Below the search</a></p>'
            "<script>document.querySelector('[data-id=search-button]').addEventListener('click',function(){"
            "var b=this;setTimeout(function(){b.style.display='none';var i=document.createElement('input');"
            "i.setAttribute('data-id','search-field');i.setAttribute('aria-label','Search the site');"
            "i.style.cssText='position:absolute;left:40px;right:40px;top:10px;height:70px';"
            "document.getElementById('head').appendChild(i)},50)})</script>"
        )
    elif kind == "hash":
        # Same page or another one, by address: a link that only sets #settings, a script that
        # writes the reading place into the address every 1.5 s (history.replaceState, as reading
        # progress does), and a button that moves the address to another path (history.pushState).
        body = (
            '<p style="margin-top:160px"><a href="#settings" data-id="hash-link">Open the settings tab</a> '
            '<button data-id="path-button" style="margin-left:80px">Show page two</button></p>'
            "<script>var n=0;setInterval(function(){n++;history.replaceState(null,'',"
            "location.pathname+location.search+'#place-'+n)},1500);"
            "document.querySelector('[data-id=path-button]').addEventListener('click',function(){"
            "history.pushState(null,'','/links/page-two')})</script>"
        )
    elif kind == "search-bar":
        # YouTube's mobile home page (new-user walkthrough, 2026-12-17): a click on the search box
        # hides its row and opens a search bar fixed at the top of the page, under a dimming layer
        # that lets clicks through, focuses the bar's field and adds #searching to the address.
        # Nothing lies under the old box.
        body = (
            "<style>#row{display:flex;gap:8px;margin-top:180px}#row div{height:40px;cursor:pointer;background:#ccd}"
            "#bar{display:none;position:fixed;left:0;right:0;top:0;height:48px;background:#223;z-index:5}"
            "#bar.open{display:flex;gap:10px;align-items:center}#dim{display:none;position:fixed;inset:0;"
            "background:rgba(0,0,0,.3);pointer-events:none;z-index:4}#dim.open{display:block}</style>"
            '<div id="dim"></div><div id="bar"><button data-id="back" aria-label="Back">&lt;</button>'
            '<input data-id="search-field" aria-label="Search the videos" style="flex:1;height:28px">'
            '<button data-id="go" aria-label="Search">Go</button></div>'
            '<div id="row"><div role="button" data-id="explore" aria-label="Explore" style="width:40px"></div>'
            '<div role="button" data-id="search-box" aria-label="Open the search" style="flex:1"></div>'
            '<div role="button" data-id="voice" aria-label="Voice" style="width:40px"></div></div>'
            '<p style="margin-top:200px"><a href="#" data-id="below">Below the search</a></p>'
            "<script>document.querySelector('[data-id=search-box]').addEventListener('click',function(){"
            "setTimeout(function(){document.getElementById('row').style.display='none';"
            "document.getElementById('bar').classList.add('open');document.getElementById('dim').classList.add('open');"
            "location.hash='searching';document.querySelector('[data-id=search-field]').focus()},50)})</script>"
        )
    elif kind == "player-controls":
        body = (
            "<style>#ep{position:relative;width:60%;aspect-ratio:16/9;background:#123;cursor:pointer}"
            "#ep video{width:100%;height:100%}#controls{display:none}#ep.shown #controls{display:block}"
            "#play{position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);width:120px;height:80px}"
            "#row{position:absolute;left:0;right:0;bottom:0;padding:10px;background:rgba(0,0,0,.5)}</style>"
            '<p><a href="#" data-id="above">Above the player</a></p>'
            '<div id="ep" data-id="player" aria-label="Episode player"><video></video><div id="controls">'
            '<button id="play" data-id="play">Play</button><div id="row">'
            '<button data-id="episodes">Episodes</button> <button data-id="next">Next episode</button> '
            '<button data-id="subtitles">Subtitles</button></div></div></div>'
            "<script>document.getElementById('ep').addEventListener('click',function(){this.classList.add('shown')})"
            "</script>"
        )
    elif kind == "hover-menu":
        items = "".join(f'<li><a href="#" data-id="menu-{i}">Menu item {i}</a></li>' for i in range(1, 7))
        cells = "".join(f'<a href="#" data-id="r{r}c{c}">r{r}c{c}</a>' for r in range(1, 4) for c in range(1, 4))
        body = (
            "<style>#bar{position:sticky;top:0;display:flex;background:#223;padding:14px 0;z-index:5}"
            "#bar a{color:#fff;margin-right:40px}.drop{position:relative}"
            ".drop ul{display:none;position:absolute;left:0;top:100%;width:320px;margin:0;padding:6px 0;"
            "list-style:none;background:#fff;border:2px solid #446}.drop:hover ul{display:block}"
            ".drop li a{display:block;padding:8px 16px;color:#111}"
            ".grid{display:grid;grid-template-columns:repeat(3,260px);gap:30px 40px;margin:30px 0}"
            ".grid a{display:block;padding:18px;border:2px solid #99c;text-align:center}</style>"
            '<div id="bar"><a href="#" data-id="home">Home</a>'
            f'<div class="drop"><a href="#" data-id="products">Products</a><ul>{items}</ul></div>'
            '<a href="#" data-id="help">Help</a></div>'
            f'<div class="grid">{cells}</div>'
        )
    elif kind == "hover-preview":
        body = (
            "<style>.cards{display:flex;gap:60px;margin-top:40px}.card{width:320px}"
            ".card>a{display:block;padding:40px;border:2px solid #99c}"
            ".caption{visibility:hidden;margin:10px 0}.card:hover .caption{visibility:visible}"
            ".preview{display:none;width:320px;height:180px;background:#000}.card:hover .preview{display:block}"
            '</style><div class="cards">'
            '<div class="card"><a href="#" data-id="still">Still card</a><p class="caption">A caption the hover shows</p></div>'
            '<div class="card"><a href="#" data-id="moving">Moving card</a>'
            '<video class="preview" muted aria-label="Preview"></video></div></div>'
        )
    elif kind == "gap":
        text = "".join(
            f'<p data-id="para-{i}">Paragraph {i} of plain text with no link in it, long enough to wrap once '
            "on a wide screen, so that the page runs for several screens.</p>" for i in range(1, 81))
        body = '<p><a href="#" data-id="top">Top link</a></p>' + text + '<p><a href="#" data-id="far">Far link</a></p>'
    elif kind == "hidden-menu":
        menu = "".join(f'<li><a href="#">Menu item {i}</a></li>' for i in range(1, 7001))
        tiles = "".join(f'<a href="#" data-id="tile-{i}">Tile {i}</a>' for i in range(1, 7))
        body = (
            "<style>.tiles{display:grid;grid-template-columns:repeat(3,260px);gap:30px;margin-top:40px}"
            ".tiles a{display:block;padding:40px;border:2px solid #99c}</style>"
            f'<p><a href="#" data-id="logo">Logo</a></p><nav style="display:none"><ul>{menu}</ul></nav>'
            f'<div class="tiles">{tiles}</div>'
        )
    elif kind == "player":
        port = handler.server.server_port
        box = "position:relative;width:100%;aspect-ratio:16/9;margin:20px 0;background:#222"
        body = (
            '<p><a href="#" data-id="above">Above the players</a></p>'
            f'<div data-id="poster" aria-label="Play poster" style="{box};cursor:pointer">'
            '<span style="position:absolute;left:45%;top:40%;font-size:60px;color:#fff">&#9654;</span></div>'
            f'<iframe src="//{other_host(handler)}:{port}/links-player-frame" style="display:block;width:100%;'
            'aspect-ratio:16/9;border:0;margin:20px 0"></iframe>'
            f'<div style="{box}"><video aria-label="Video C" style="width:100%;height:100%"></video>'
            '<div data-id="layer" style="position:absolute;inset:0">'
            '<div style="position:absolute;left:0;right:0;bottom:0;height:70px;background:rgba(0,0,0,.5)">'
            '<button data-id="bar-play">Bar play</button></div></div></div>'
            '<p><a href="#" data-id="below">Below the players</a></p>'
        )
    elif kind == "modal":
        cards = "".join(f'<a href="#" data-id="card-{i}">Card {i}</a>' for i in range(1, 19))
        body = (
            "<style>.cards{display:grid;grid-template-columns:repeat(3,260px);gap:30px}"
            ".cards a{display:block;padding:40px;border:2px solid #99c}</style>"
            f'<div class="cards">{cards}</div>'
            '<div style="position:fixed;inset:0;background:rgba(0,0,0,.6);pointer-events:none;z-index:10"></div>'
            '<div id="modal" style="position:fixed;inset:0;display:flex;align-items:center;justify-content:center;'
            'pointer-events:none;z-index:11"><div style="position:relative;width:66%;height:66%;pointer-events:auto">'
            '<a href="#" data-id="promo" aria-label="Promo" style="display:block;width:100%;height:100%;background:#468"></a>'
            '<button autofocus data-id="close" aria-label="Close" onclick="document.getElementById(\'modal\').remove()"'
            ' style="position:absolute;top:8px;right:8px;width:48px;height:48px">x</button></div></div>'
        )
    elif kind == "list":
        items = "".join(f'<a href="#" data-id="item-{i}">Item {i}</a>' for i in range(1, 41))
        body = (
            "<style>#panel{width:640px;height:520px;overflow:auto;border:3px solid #99c}"
            "#panel a{display:block;padding:12px 16px}</style>"
            f'<div id="panel">{items}</div>'
        )
    elif kind == "form":
        body = (
            '<form onsubmit="report(\'submit\');return false">'
            '<input id="name" placeholder="Your name"> <select data-id="choice"><option>One</option><option>Two</option></select> '
            '<label><input type="checkbox" data-id="agree"> Agree</label> '
            '<button type="submit" data-id="send">Send</button></form>'
            '<div style="position:relative;height:90px;margin:20px 0">'
            '<a href="#" data-id="covered" style="position:absolute;left:0;top:20px">Covered link</a>'
            '<div style="position:absolute;left:0;top:0;width:420px;height:90px;background:#ccc">A box over the link</div></div>'
            '<p><a href="#" data-id="after-cover">After the cover</a></p>'
        )
    elif kind == "frame":
        port = handler.server.server_port
        src = f"//{other_host(handler)}:{port}/links-frame" if query.get("cross", ["0"])[0] == "1" else "/links-frame"
        body = (
            '<p><a href="#" data-id="before-frame">Before the frame</a></p>'
            f'<iframe src="{src}" style="width:760px;height:220px;border:4px solid #888"></iframe>'
            '<p><a href="#" data-id="after-frame">After the frame</a></p>'
        )
    else:
        cells = "".join(
            f'<a href="#" data-id="r{r}c{c}">r{r}c{c}</a>' for r in range(1, 4) for c in range(1, 4)
        )
        filler = []
        for i in range(1, 61):
            filler.append(f"<p>Paragraph {i} of plain text between the links, long enough to wrap once on a wide screen "
                          "so that the page is several screens tall.</p>")
            if i % 12 == 0:
                filler.append(f'<p><a href="#" data-id="deep-{i // 12}">Deep link {i // 12}</a></p>')
        body = (
            "<style>#bar{position:sticky;top:0;background:#223;padding:14px 0;z-index:5}"
            "#bar a{color:#fff;margin-right:40px}"
            ".grid{display:grid;grid-template-columns:repeat(3,260px);gap:30px 40px;margin:30px 0}"
            ".grid a{display:block;padding:18px;border:2px solid #99c;text-align:center}</style>"
            '<div id="bar"><a href="#" data-id="home">Home</a><a href="#" data-id="news">News</a>'
            '<a href="#" data-id="help">Help</a></div>'
            f'<div class="grid">{cells}</div>' + "".join(filler)
        )
    return page("Smart focus", body + LINKS_REPORT)


@route("/link-actions")
def link_actions(handler, query):
    # The link menu (C5, held Select over a link). The first link is relative, so its address is
    # what WebKit resolves it to (/link-actions-target?n=one on this server); the second's text is
    # in a web component's shadow root, inside the link; the third is a javascript: link, which gets
    # no menu; the button is no link, so the hold there switches the page as before.
    body = (
        "<style>body{font:32px sans-serif}p{margin:40px 0}a,button{font-size:32px}</style>"
        '<p><a href="link-actions-target?n=one">Target one</a></p>'
        '<p><a href="link-actions-target?n=two"><shadow-label></shadow-label></a></p>'
        '<p><a href="javascript:void(0)">Script link</a></p>'
        "<p><button>Plain button</button></p>"
        "<script>customElements.define('shadow-label',class extends HTMLElement{constructor(){super();"
        "this.attachShadow({mode:'open'}).innerHTML='<span>Target two</span>'}});</script>"
    )
    return page("Link actions", body)


@route("/link-carousel")
def link_carousel(handler, query):
    # A carousel of linked cards dragged with the mouse, as many sites build one: the track and its
    # cards show a grab cursor, mousedown/mousemove/mouseup move the track, and the click that ends
    # a drag is swallowed so a drag opens no card. Card D sits where the pointer starts, in the
    # middle of the screen. The title reads `Carousel offset=<px> drags=<n>`, and
    # `/beacon?carousel=` logs each drag.
    cards = "".join(
        f'<a href="link-actions-target?n=card{chr(97 + i)}" draggable="false">Card {chr(65 + i)}</a>' for i in range(7)
    )
    body = (
        "<style>#view{position:fixed;left:0;right:0;top:50%;height:240px;margin-top:-120px;overflow:hidden}"
        "#track{position:absolute;top:0;height:240px;display:flex;gap:40px;user-select:none}"
        "#track,#track a{cursor:grab}"
        "#track a{flex:none;width:320px;height:240px;display:flex;align-items:center;justify-content:center;"
        "background:#4a90e2;color:#fff;font-size:36px;text-decoration:none;border-radius:16px}</style>"
        f'<div id="view"><div id="track">{cards}</div></div>'
        "<script>"
        "var track = document.getElementById('track'), offset = 0, drags = 0, start = null, moved = false;"
        # Card D, the fourth of seven 320 px cards 40 px apart, centred.
        "var base = innerWidth / 2 - (3 * 360 + 160);"
        "function show() { track.style.left = (base + offset) + 'px';"
        "document.title = 'Carousel offset=' + Math.round(offset) + ' drags=' + drags; }"
        "track.addEventListener('mousedown', function(e) { start = {x: e.clientX, o: offset}; moved = false;"
        "e.preventDefault(); });"
        "document.addEventListener('mousemove', function(e) { if (!start || e.buttons !== 1) { return; }"
        "if (Math.abs(e.clientX - start.x) > 5) { moved = true; } offset = start.o + e.clientX - start.x; show(); });"
        "document.addEventListener('mouseup', function() { if (!start) { return; }"
        "if (moved) { drags++; fetch('/beacon?carousel=drag&offset=' + Math.round(offset)); } start = null; show(); });"
        "track.addEventListener('click', function(e) { if (moved) { e.preventDefault(); moved = false; } }, true);"
        "show();"
        "</script>"
    )
    return page("Carousel", body)


@route("/link-actions-target")
def link_actions_target(handler, query):
    # Where /link-actions' links go: the title names which one.
    n = re.sub(r"[^a-z]", "", query.get("n", [""])[0])[:12]
    return page(f"Link target {n}", f"<p>Link target {n}</p>")


@route("/links-frame")
def links_frame(handler, query):
    # The frame of /links?kind=frame: two buttons that tell the page which was clicked.
    return (
        "<!doctype html><html><head><meta charset=utf-8><style>body{font:28px sans-serif;margin:20px}"
        "button{font-size:28px;margin:12px}</style></head><body>"
        '<button data-id="frame-a">Frame button A</button><button data-id="frame-b">Frame button B</button>'
        "<script>document.addEventListener('click',function(e){var t=e.target.closest('[data-id]');"
        "if(t){parent.postMessage({linkClicked:t.getAttribute('data-id')},'*')}});</script></body></html>"
    )


@route("/links-player-frame")
def links_player_frame(handler, query):
    # The player frame of /links?kind=player, from another origin: a layer over the whole frame,
    # with a pointer cursor, starts the player and tells the page. ?bare=1 (player-swap): the layer
    # has no name, and the frame's title is "Film frame".
    bare = query.get("bare", ["0"])[0] == "1"
    label = "" if bare else ' aria-label="Play in frame"'
    return (
        "<!doctype html><html><head><meta charset=utf-8>"
        + ("<title>Film frame</title>" if bare else "")
        + "<style>html,body{margin:0;height:100%;background:#335}</style></head><body>"
        f'<div data-id="frame-play"{label} style="position:absolute;inset:0;cursor:pointer"></div>'
        "<script>document.addEventListener('click',function(e){var t=e.target.closest('[data-id]');"
        "if(t){parent.postMessage({linkClicked:t.getAttribute('data-id')},'*')}});</script></body></html>"
    )


@route("/vision")
def vision(handler, query):
    # Pages smart focus cannot read (docs/research/2026-11-16-vision-smart-focus.md): every target
    # is drawn, not marked up, and each takes its clicks through addEventListener, with no role,
    # tabindex, onclick attribute or pointer cursor, so `linkTargets` finds nothing on it.
    # ?kind=canvas: a game menu drawn on one 2D canvas (four buttons, a title and a score line
    # that are not buttons). ?kind=image: four buttons that are pictures of text (SVG <img>), and a
    # paragraph of plain text with no links. ?kind=webgl: a player whose picture and control bar
    # (Play, Subtitles, Audio, Skip Intro, Next Episode) are one WebGL canvas, the bar drawn from a
    # texture. ?kind=small: the canvas menu at a third of the size (labels about 12 px high).
    # The title reads `Vision clicked=<name> clicks=<n>`; `/beacon?vision=` logs each click.
    kind = query.get("kind", ["canvas"])[0]
    report = (
        "var clicks = 0;"
        "function hit(name) { clicks++; document.title = 'Vision clicked=' + name + ' clicks=' + clicks;"
        " fetch('/beacon?vision=' + encodeURIComponent(name)); }"
        "document.title = 'Vision clicked=none clicks=0';"
    )
    menu = (
        "function drawMenu(c, s) { var x = c.getContext('2d'); x.fillStyle = '#123'; x.fillRect(0, 0, c.width, c.height);"
        " x.fillStyle = '#fff'; x.font = 'bold ' + (64 * s) + 'px sans-serif'; x.fillText('Space Garden', 60 * s, 110 * s);"
        " x.font = (26 * s) + 'px sans-serif'; x.fillStyle = '#9ab'; x.fillText('Level 3   Score 12 400', 60 * s, 160 * s);"
        " var names = ['Play', 'Options', 'High Scores', 'Quit'], boxes = [];"
        " for (var i = 0; i < names.length; i++) { var bx = 60 * s, by = (210 + i * 110) * s, bw = 420 * s, bh = 84 * s;"
        "  x.fillStyle = '#2a6'; x.fillRect(bx, by, bw, bh); x.fillStyle = '#fff'; x.font = (36 * s) + 'px sans-serif';"
        "  x.fillText(names[i], bx + 30 * s, by + 55 * s); boxes.push([bx, by, bw, bh, names[i]]); }"
        " c.addEventListener('click', function(e) { var r = c.getBoundingClientRect(), px = (e.clientX - r.left) * c.width / r.width,"
        "  py = (e.clientY - r.top) * c.height / r.height;"
        "  for (var k = 0; k < boxes.length; k++) { var b = boxes[k];"
        "   if (px >= b[0] && px <= b[0] + b[2] && py >= b[1] && py <= b[1] + b[3]) { hit(b[4]); return; } } hit('canvas'); }); }"
    )
    if kind in ("canvas", "small"):
        scale = 1 if kind == "canvas" else 0.34
        width, height = round(1200 * scale), round(680 * scale)
        body = (
            f'<canvas id=c width={width} height={height} style="display:block; width:{width}px; height:{height}px"></canvas>'
            f"<script>{report}{menu}drawMenu(document.getElementById('c'), {scale});</script>"
        )
    elif kind == "image":
        def button(name, fill):
            svg = (
                "<svg xmlns='http://www.w3.org/2000/svg' width='360' height='96'>"
                f"<rect width='360' height='96' rx='20' fill='{fill}'/>"
                "<text x='180' y='62' font-family='sans-serif' font-size='38' fill='white' text-anchor='middle'>"
                f"{name}</text></svg>"
            )
            return f'<img data-name="{name}" alt="" width=360 height=96 style="margin:14px" src="data:image/svg+xml,{quote(svg)}">'

        body = (
            "<div id=row>"
            + button("Sign Up", "#c33") + button("Watch Trailer", "#36c") + button("Continue", "#383") + button("Settings", "#555")
            + "</div><p>A paragraph of plain text with no links in it, so the only things to press are the pictures above.</p>"
            f"<script>{report}document.querySelectorAll('#row img').forEach(function(i) {{"
            " i.addEventListener('click', function() { hit(i.getAttribute('data-name')); }); });</script>"
        )
    elif kind == "webgl":
        body = (
            '<canvas id=g width=1600 height=800 style="display:block; width:1600px; height:800px"></canvas>'
            "<script>" + report + "var g = document.getElementById('g'), gl = g.getContext('webgl');"
            "var bar = document.createElement('canvas'); bar.width = 1600; bar.height = 120; var b = bar.getContext('2d');"
            "b.fillStyle = 'rgba(0,0,0,0.75)'; b.fillRect(0, 0, 1600, 120); b.fillStyle = '#fff'; b.font = '34px sans-serif';"
            "var names = ['Play', 'Subtitles', 'Audio', 'Skip Intro', 'Next Episode'], xs = [40, 220, 460, 900, 1260];"
            "for (var i = 0; i < names.length; i++) { b.fillText(names[i], xs[i], 72); }"
            "b.fillStyle = '#e33'; b.fillRect(40, 100, 600, 6);"
            "var vs = 'attribute vec2 p; varying vec2 v; void main() { v = p * 0.5 + 0.5; gl_Position = vec4(p, 0, 1); }';"
            "var fs = 'precision mediump float; varying vec2 v; uniform sampler2D t; uniform float time;"
            " void main() { vec4 film = vec4(0.2 + 0.2 * sin(time + v.x * 6.0), 0.3, 0.5 + 0.3 * v.y, 1.0);"
            " vec4 c = v.y < 0.15 ? texture2D(t, vec2(v.x, 1.0 - v.y / 0.15)) : vec4(0.0);"
            " gl_FragColor = mix(film, vec4(c.rgb, 1.0), c.a); }';"
            "function sh(type, src) { var s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); return s; }"
            "var prog = gl.createProgram(); gl.attachShader(prog, sh(gl.VERTEX_SHADER, vs));"
            "gl.attachShader(prog, sh(gl.FRAGMENT_SHADER, fs)); gl.linkProgram(prog); gl.useProgram(prog);"
            "var buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, buf);"
            "gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 1,-1, -1,1, 1,1]), gl.STATIC_DRAW);"
            "var loc = gl.getAttribLocation(prog, 'p'); gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);"
            "var tex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, tex);"
            "gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);"
            "gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);"
            "gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, bar);"
            "var timeLoc = gl.getUniformLocation(prog, 'time');"
            "function frame(t) { gl.uniform1f(timeLoc, t / 1000); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); requestAnimationFrame(frame); }"
            "requestAnimationFrame(frame);"
            "g.addEventListener('click', function(e) { var r = g.getBoundingClientRect(), px = (e.clientX - r.left) * 1600 / r.width,"
            " py = (e.clientY - r.top) * 800 / r.height; if (py < 680) { hit('picture'); return; }"
            " for (var k = names.length - 1; k >= 0; k--) { if (px >= xs[k] - 10) { hit(names[k]); return; } } hit('bar'); });"
            "</script>"
        )
    else:
        body = "<p>Unknown kind.</p>"
    return page("Vision", body)


@route("/article")
def article(handler, query):
    # Reader needs paragraphs of more than 40 characters, 300 in all, inside one container.
    paragraph = (
        "<p>This paragraph is long enough for the reader view to count it: it runs well past forty "
        "characters, and the article holds several of them, so the total passes three hundred.</p>"
    )
    return page("An article for Reader", "<article>" + paragraph * 6 + "</article>")


READER_TEXT = {
    "en": {
        "title": "Lighthouses of the northern coast",
        "byline": "By the Test Desk",
        "lede": "Eleven lighthouses still stand along the northern coast. Most of them no longer need a keeper, but each one is lit every night, and sailors still steer by them.",
        "paragraphs": [
            "The oldest of them was built of local stone more than two hundred years ago. Its light first came from oil lamps, then from gas, and today from a small electric lamp behind the same great lens.",
            "Keepers lived in the cottages at the foot of each tower. They wound the clockwork that turned the lens, trimmed the wicks and wrote the weather in a logbook three times a day.",
            "When the lights were automated, the logbooks went to the town museum. Visitors can read them there, page by page, storms and calm days alike.",
        ],
        "heading": "How a light is seen from the sea",
        "more": [
            "Every lighthouse has a pattern of its own: a number of flashes, a colour and a pause. A sailor who counts the flashes knows which light is ahead, even on a dark night with no other mark.",
            "The pattern is printed on every chart of the coast, so a light that shows the wrong one is reported at once.",
        ],
        "list": ["Two white flashes every ten seconds", "One red flash every five seconds", "A steady green light at the harbour wall"],
        "quote": "A light that keeps its pattern is worth more than a brighter one that does not.",
        "heading2": "Visiting the towers",
        "end": [
            "Four of the towers open to visitors in summer. The stairs are narrow and steep, and the view from the gallery reaches far out over the water.",
            "The rest stay closed, but their grounds are open all year, and a path along the cliffs joins them.",
            "Read the second part of this article for the history of the lenses.",
        ],
        "caption": "The tower on the headland at dusk.",
        "link": "the second part of this article",
        "nav": ["Home", "News", "Travel", "Weather"],
        "ad": "Advertisement",
        "related": "Related stories",
        "footer": "About this site",
    },
    "tr": {
        "title": "Kuzey kıyısının eski deniz fenerleri",
        "byline": "Haber Masası",
        "lede": "Kuzey kıyısı boyunca hâlâ on bir deniz feneri ayakta duruyor. Çoğunun artık bir bekçiye ihtiyacı yok, ama her biri her gece yanıyor ve denizciler hâlâ onlara bakarak yön buluyor.",
        "paragraphs": [
            "En eskisi iki yüz yıldan uzun bir süre önce yöresel taştan yapıldı. Işığı önce yağ lambalarından, sonra gazdan geldi; bugün ise aynı büyük merceğin arkasındaki küçük bir elektrik lambasından geliyor.",
            "Bekçiler her kulenin dibindeki küçük evlerde yaşardı. Merceği döndüren saat mekanizmasını kurar, fitilleri keser ve günde üç kez havayı bir deftere yazarlardı.",
            "Fenerler otomatik hale gelince defterler kasaba müzesine gitti. Ziyaretçiler onları orada sayfa sayfa okuyabiliyor; fırtınalı günleri de sakin günleri de.",
        ],
        "heading": "Bir fener denizden nasıl görünür",
        "more": [
            "Her fenerin kendine ait bir düzeni vardır: belli sayıda çakma, bir renk ve bir duraklama. Çakmaları sayan bir denizci, başka hiçbir işaretin olmadığı karanlık bir gecede bile önündeki fenerin hangisi olduğunu bilir.",
            "Bu düzen kıyının her haritasında yazılıdır, bu yüzden yanlış düzeni gösteren bir fener hemen bildirilir.",
        ],
        "list": ["On saniyede bir iki beyaz çakma", "Beş saniyede bir tek kırmızı çakma", "Liman duvarında sabit yeşil bir ışık"],
        "quote": "Düzenini koruyan bir ışık, korumayan daha parlak bir ışıktan daha değerlidir.",
        "heading2": "Kuleleri ziyaret etmek",
        "end": [
            "Kulelerden dördü yazın ziyaretçilere açılıyor. Merdivenler dar ve dik; balkondan görülen manzara ise suyun çok uzaklarına uzanıyor.",
            "Diğerleri kapalı kalıyor, ama bahçeleri bütün yıl açık ve uçurumların boyunca uzanan bir patika onları birbirine bağlıyor.",
            "Merceklerin tarihi için bu yazının ikinci bölümünü okuyun.",
        ],
        "caption": "Burundaki kule, akşam karanlığında.",
        "link": "bu yazının ikinci bölümünü",
        "nav": ["Ana Sayfa", "Haberler", "Gezi", "Hava Durumu"],
        "ad": "Reklam",
        "related": "İlgili haberler",
        "footer": "Bu site hakkında",
    },
}


@route("/reader")
def reader_article(handler, query):
    # An article for Reader (docs/test-pages.md): a title, a byline, a picture with a caption,
    # headings, a list, a quotation and links, inside a page full of what Reader leaves out (a fixed
    # bar, navigation, advertisements, related links, a footer). ?lang=tr is the Turkish article;
    # ?part=2 the second part. Once scrolled, the title says where ("| scrolled 1840"), so a UI test
    # can tell that Back from Reader put the page back where it was. At the top it is the plain
    # title: Readability keeps a title of four words or fewer whole, separator and all.
    lang = "tr" if query.get("lang", [""])[0] == "tr" else "en"
    t = READER_TEXT[lang]
    part = query.get("part", ["1"])[0]
    esc = html.escape
    suffix = "" if lang == "en" else "&lang=tr"
    paragraphs = "".join(f"<p>{esc(x)}</p>" for x in t["paragraphs"])
    more = "".join(f"<p>{esc(x)}</p>" for x in t["more"])
    end = t["end"][:-1]
    last = t["end"][-1].replace(t["link"], f'<a href="/reader?part=2{suffix}">{esc(t["link"])}</a>')
    items = "".join(f"<li>{esc(x)}</li>" for x in t["list"])
    nav = "".join(f'<a href="/reader?nav={i}{suffix}">{esc(x)}</a> ' for i, x in enumerate(t["nav"]))
    ads = "".join(
        f'<div class="ad">{esc(t["ad"])} {i}</div>' for i in range(1, 4)
    )
    title = t["title"] + (" (2)" if part == "2" else "")
    article = (
        f'<article><h1>{esc(title)}</h1><p class="byline">{esc(t["byline"])}</p>'
        f'<p><b>{esc(t["lede"])}</b></p>{paragraphs}'
        f'<figure><img src="/reader/picture.svg" width="1200" height="600" alt="">'
        f"<figcaption>{esc(t['caption'])}</figcaption></figure>"
        f'<h2>{esc(t["heading"])}</h2>{more}<ul>{items}</ul><blockquote><p>{esc(t["quote"])}</p></blockquote>'
        f'<h2>{esc(t["heading2"])}</h2>' + "".join(f"<p>{esc(x)}</p>" for x in end) + f"<p>{last}</p></article>"
    )
    style = (
        STYLE
        + ".bar{position:fixed;top:0;left:0;right:0;background:#c00;color:#fff;padding:14px 90px;z-index:9}"
        + "nav{margin-top:70px} nav a{margin-right:30px} main{display:flex;gap:60px}"
        + "article{flex:1} aside{width:420px} .ad{background:#eee;height:220px;margin:0 0 30px;padding:20px}"
        + "img{max-width:100%;height:auto} footer{margin-top:80px;color:#666}"
    )
    script = (
        "<script>(function(){var base=document.title;function report(){var y=Math.round(window.scrollY/10)*10;"
        "document.title=y>0?base+' | scrolled '+y:base;}"
        "window.addEventListener('scroll',report,{passive:true});report();})();</script>"
    )
    related = "".join(f'<li><a href="/reader?related={i}{suffix}">{esc(t["related"])} {i}</a></li>' for i in range(1, 6))
    return (
        f'<!doctype html><html lang="{lang}"><head><meta charset=utf-8>'
        '<meta name="viewport" content="width=device-width">'
        f"<title>{esc(title)}</title><style>{style}</style></head><body>"
        f'<div class="bar">{esc(t["ad"])}: {esc(t["nav"][0])}</div><nav>{nav}</nav>'
        f"<main>{article}<aside>{ads}<h3>{esc(t['related'])}</h3><ul>{related}</ul></aside></main>"
        f'<footer>{esc(t["footer"])} · <a href="/">All test pages</a></footer>{script}</body></html>'
    )


FEED_POSTS = [
    # (title, link, date, summary). The first links to /reader's second part, whose title ends in
    # "(2)", so a UI test can tell that Select on the item followed it.
    ("The oldest tower", "/reader?part=2", "Tue, 15 Dec 2026 09:30:00 +0000",
     "<p>Built of <b>local</b> stone more than two hundred years ago &amp; still lit every night.</p>"),
    ("Keepers and their logbooks", "/reader", "Mon, 14 Dec 2026 18:00:00 +0000",
     "Keepers wound the clockwork, trimmed the wicks and wrote the weather down three times a day."),
    ("A link that runs a script", "javascript:alert(1)", "Sun, 13 Dec 2026 08:00:00 +0000",
     "Its link is not a web address, so Reader shows its title as text."),
]


@route("/feed-site")
def feed_site(handler, query):
    # A blog's front page (docs/test-pages.md): short teasers, too little text for Reader's article,
    # and a <link rel="alternate"> to its feed, then its comments' feed, as WordPress lists them.
    # ?kind=atom links an Atom feed instead; ?kind=other only a feed on the server's other name
    # (another site, which the browser never fetches); ?kind=none none at all.
    kind = query.get("kind", [""])[0]
    port = handler.server.server_port
    links = {
        "atom": '<link rel="alternate" type="application/atom+xml" title="Lighthouse Notes (Atom)" href="/feed-site/atom.xml">',
        "other": f'<link rel="alternate" type="application/rss+xml" title="Elsewhere" href="//{other_host(handler)}:{port}/feed-site/rss.xml">',
        "none": "",
    }.get(kind, '<link rel="alternate" type="application/rss+xml" title="Lighthouse Notes" href="/feed-site/rss.xml">'
          '<link rel="alternate" type="application/rss+xml" title="Lighthouse Notes: comments" href="/feed-site/comments.xml">')
    esc = html.escape
    teasers = "".join(f'<li><a href="{esc(link)}">{esc(title)}</a></li>' for title, link, _, _ in FEED_POSTS[:2])
    return (
        '<!doctype html><html lang="en"><head><meta charset=utf-8><meta name="viewport" content="width=device-width">'
        f"<title>Lighthouse Notes</title>{links}<style>{STYLE}</style></head><body>"
        f'<h1>Lighthouse Notes</h1><ul>{teasers}</ul><p><a href="/">All test pages</a></p></body></html>'
    )


def feed_file(path):
    # /feed-site's feeds: (body, content type), or None for another path.
    esc = html.escape
    if path in ("/feed-site/rss.xml", "/feed-site/comments.xml"):
        posts = FEED_POSTS if path.endswith("rss.xml") else [("A comment", "/reader", FEED_POSTS[0][2], "Nice tower.")]
        items = "".join(
            f"<item><title>{esc(t)}</title><link>{esc(link)}</link><pubDate>{d}</pubDate>"
            f"<description>{esc(summary)}</description></item>"
            for t, link, d, summary in posts
        )
        body = ('<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel><title>Lighthouse Notes</title>'
                f"<link>/feed-site</link>{items}</channel></rss>")
        return body, "application/rss+xml; charset=utf-8"
    if path == "/feed-site/atom.xml":
        entries = "".join(
            f'<entry><title>{esc(t)}</title><link href="{esc(link)}"/><updated>2026-12-1{5 - i}T09:30:00Z</updated>'
            f'<summary type="html">{esc(summary)}</summary></entry>'
            for i, (t, link, _, summary) in enumerate(FEED_POSTS)
        )
        body = f'<?xml version="1.0" encoding="UTF-8"?><feed xmlns="http://www.w3.org/2005/Atom"><title>Lighthouse Notes (Atom)</title>{entries}</feed>'
        return body, "application/atom+xml; charset=utf-8"
    return None


# ---- Demo sites for the README's screenshots (scripts/screenshots/run.mts) --------------------
# Six made-up sites with a front page, an article, a manifest and an icon each, and a film night
# page with a video and subtitles. They only exist to look like ordinary websites in a screenshot;
# no check reads them. A favourite takes its icon from the manifest of its page's origin
# (FavoriteIconStore), so each site gets its own origin: the screenshot script starts the server
# with one --also-port per site and opens site N on the Nth extra port.

DEMO_SITES = {
    "sky": {
        "name": "Night Sky",
        "color": "#1d3557",
        "accent": "#f4d35e",
        "tagline": "Stargazing from wherever you are",
        "blurb": "The most distant thing most of us can see without a telescope is easier to find than it sounds: a balcony, a clear evening and twenty minutes are enough.",
        "shape": "moon",
        "nav": ["Tonight", "Guides", "Gear", "Photos"],
        "stories": [
            "Finding the Andromeda Galaxy from a city balcony",
            "Five constellations to learn this winter",
            "A beginner's guide to binoculars",
            "Why the Moon looks bigger near the horizon",
            "Planning a night away from the lights",
            "How to photograph star trails",
        ],
    },
    "garden": {
        "name": "Garden Notes",
        "color": "#2d6a4f",
        "accent": "#b7e4c7",
        "tagline": "Small gardens, big harvests",
        "blurb": "A sunny sill, a deep pot and a little patience give you ripe tomatoes long after the summer market has closed.",
        "shape": "leaf",
        "nav": ["Grow", "Seasons", "Tools", "Ask"],
        "stories": [
            "Tomatoes on a windowsill",
            "What to plant before the first frost",
            "Compost in a small flat",
            "Herbs that like the shade",
            "Saving seeds from this year's beans",
            "A balcony planter in an afternoon",
        ],
    },
    "kitchen": {
        "name": "Kitchen Table",
        "color": "#c8553d",
        "accent": "#ffd6a5",
        "tagline": "Weeknight cooking for everyone",
        "blurb": "A tin of chickpeas, a lemon and one pan make a dinner that is ready before the rice is.",
        "shape": "plate",
        "nav": ["Recipes", "Basics", "Baking", "Menus"],
        "stories": [
            "One-pan lemon chickpeas",
            "Bread with four ingredients",
            "Soup for a cold evening",
            "The only pancake recipe you need",
            "Cooking rice without a cooker",
            "Ten minutes, three vegetables",
        ],
    },
    "trails": {
        "name": "Trail Maps",
        "color": "#386641",
        "accent": "#f2e8cf",
        "tagline": "Walks and hikes, mapped",
        "blurb": "When the sea pulls back, a second path opens along the shore. Here is how to time it and where it leads.",
        "shape": "mountain",
        "nav": ["Walks", "Hikes", "Maps", "Safety"],
        "stories": [
            "A coastal walk at low tide",
            "Reading contour lines",
            "What to pack for a day hike",
            "Three ridge walks for clear days",
            "Walking in the rain, comfortably",
            "Finding water on the trail",
        ],
    },
    "film": {
        "name": "Film Club",
        "color": "#9d0208",
        "accent": "#ffba08",
        "tagline": "Short films and long talks",
        "blurb": "This month's film night is thirty quiet seconds of a northern sky, with subtitles, and a long talk after.",
        "shape": "play",
        "nav": ["Watch", "Reviews", "Lists", "Club"],
        "stories": [
            "Film night: Northern Lights",
            "Silent films worth a weekend",
            "How subtitles are timed",
            "The best opening scenes",
            "A month of animation",
            "Documentaries about the sea",
        ],
    },
    "weather": {
        "name": "Weather Desk",
        "color": "#0077b6",
        "accent": "#caf0f8",
        "tagline": "Forecasts in plain words",
        "blurb": "Clouds work like a blanket. On a clear night the warmth of the day escapes straight up, and the morning feels it.",
        "shape": "sun",
        "nav": ["Today", "Week", "Radar", "Learn"],
        "stories": [
            "Why clear nights are colder",
            "Reading a weather map",
            "What a 40% chance of rain means",
            "How fog forms in valleys",
            "The week ahead: sun, then showers",
            "Clouds and what they tell you",
        ],
    },
}

DEMO_ARTICLE = {
    "title": "Finding the Andromeda Galaxy from a city balcony",
    "byline": "From the Night Sky desk",
    "lede": (
        "The Andromeda Galaxy is the most distant thing most of us can see without a telescope. "
        "You do not need a dark field or expensive gear to find it: a balcony, a clear evening and "
        "twenty minutes of patience are enough."
    ),
    "sections": [
        ("Start with the right evening", [
            "Pick a night when the Moon is down. Even a half Moon washes out faint objects, and "
            "Andromeda is faint: a soft, oval smudge rather than a point of light. A week either "
            "side of the new Moon gives you the best chance.",
            "Give your eyes time. Switch off the lights behind you, put your phone away and wait "
            "at least fifteen minutes. The darker your eyes get, the more of the galaxy you will see.",
        ]),
        ("Follow the stars to it", [
            "Find the Great Square of Pegasus, four bright stars that make a large square high in "
            "the autumn sky. From its top left corner, a line of stars runs off to the left. Count "
            "two stars along that line, then turn up and count two fainter ones.",
            "Just past the second of them, look slightly to one side of where you expect the "
            "galaxy to be. Your eye is more sensitive at the edge of its view, and the smudge often "
            "appears only when you stop looking straight at it.",
        ]),
        ("What you are looking at", [
            "The light reaching you left the galaxy about two and a half million years ago. What "
            "you see is the bright core of a spiral of stars larger than our own Milky Way, tilted "
            "almost edge on, so it looks like an oval rather than a wheel.",
            "Binoculars make a large difference. Even a small pair shows the oval stretching to "
            "several times the width of the full Moon, and on a good night a hint of its two "
            "companion galaxies beside it.",
        ]),
        ("Make it a habit", [
            "Once you have found it, you will find it again in seconds. Keep a small notebook by "
            "the door and write down the date, the time and what you saw. Over a season you will "
            "learn which nights are worth going out for, and the sky will start to feel familiar.",
        ]),
    ],
    "caption": "The Square of Pegasus points the way to the galaxy.",
}

DEMO_FILM = os.path.join(ASSETS, "demo-film.mp4")
DEMO_VTT = """WEBVTT

00:00:00.500 --> 00:00:05.000
Welcome to film night at the Film Club.

00:00:05.500 --> 00:00:10.000
Tonight: the colours of the northern sky.

00:00:10.500 --> 00:00:16.000
Find a warm seat and dim the lights.

00:00:16.500 --> 00:00:22.000
The light moves slowly across the horizon.

00:00:22.500 --> 00:00:29.000
Thank you for watching.
"""


def demo_site(query):
    key = query.get("site", ["sky"])[0]
    return key if key in DEMO_SITES else "sky"


def demo_hex(color):
    return tuple(int(color[i:i + 2], 16) for i in (1, 3, 5))


def demo_icon_png(key, size=256):
    """The site's icon: a white shape on its colour, drawn with 2 x 2 samples per pixel. A PNG,
    because a favourite's tile cannot draw SVG (WebAppManifest)."""
    import math
    import struct
    import zlib

    site = DEMO_SITES[key]
    bg = demo_hex(site["color"])
    fg = (255, 255, 255)
    shape = site["shape"]

    def inside(x, y):  # x, y from 0 to 1
        if shape == "moon":
            return (x - 0.5) ** 2 + (y - 0.5) ** 2 < 0.09 and (x - 0.62) ** 2 + (y - 0.42) ** 2 > 0.065
        if shape == "leaf":
            return (x - 0.32) ** 2 + (y - 0.68) ** 2 < 0.16 and (x - 0.68) ** 2 + (y - 0.32) ** 2 < 0.16
        if shape == "plate":
            r = (x - 0.5) ** 2 + (y - 0.5) ** 2
            return r < 0.1 and not 0.045 < r < 0.06
        if shape == "mountain":
            return (y > 0.72 - 0.9 * (0.32 - abs(x - 0.4)) and y < 0.72) or (
                y > 0.72 - 0.9 * (0.2 - abs(x - 0.68)) and y < 0.72)
        if shape == "play":
            return x > 0.36 and abs(y - 0.5) < (0.72 - x) * 0.9
        if shape == "sun":
            r = math.hypot(x - 0.5, y - 0.5)
            ray = abs(math.sin(4 * math.atan2(y - 0.5, x - 0.5))) < 0.25 and 0.24 < r < 0.34
            return r < 0.18 or ray
        return False

    rows = bytearray()
    for py in range(size):
        rows.append(0)
        for px in range(size):
            hits = sum(
                inside((px + dx) / size, (py + dy) / size) for dx in (0.25, 0.75) for dy in (0.25, 0.75)
            )
            rows += bytes(round(b + (f - b) * hits / 4) for b, f in zip(bg, fg))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes(rows))) + chunk(b"IEND", b"")


DEMO_ICONS = {}


def demo_picture_svg(key, n):
    """A card's picture: the site's colours in a soft landscape, different for each story."""
    site = DEMO_SITES[key]
    color, accent = site["color"], site["accent"]
    hill = 300 + (n * 37) % 120
    sun_x = 160 + (n * 173) % 880
    return (
        "<svg xmlns='http://www.w3.org/2000/svg' width='1200' height='675' viewBox='0 0 1200 675'>"
        f"<defs><linearGradient id='s' x1='0' y1='0' x2='0' y2='1'><stop offset='0' stop-color='{color}'/>"
        f"<stop offset='1' stop-color='{accent}'/></linearGradient></defs>"
        "<rect width='1200' height='675' fill='url(#s)'/>"
        f"<circle cx='{sun_x}' cy='190' r='70' fill='#fff' opacity='0.85'/>"
        f"<path d='M0 {hill + 120} Q 300 {hill - 40} 600 {hill + 80} T 1200 {hill + 20} V 675 H 0 Z' fill='{color}' opacity='0.75'/>"
        f"<path d='M0 {hill + 220} Q 400 {hill + 100} 800 {hill + 200} T 1200 {hill + 160} V 675 H 0 Z' fill='#000' opacity='0.25'/>"
        "</svg>"
    )


DEMO_STYLE = """
:root { color-scheme: light dark; --bg: #f7f7f5; --card: #fff; --ink: #1b1b1b; --muted: #5f6368; }
@media (prefers-color-scheme: dark) { :root { --bg: #141414; --card: #242424; --ink: #f1f1f1; --muted: #a8a8a8; } }
* { box-sizing: border-box; }
body { margin: 0; font: 17px/1.5 -apple-system, sans-serif; background: var(--bg); color: var(--ink); }
header { background: var(--site); color: #fff; padding: 16px 48px; display: flex; align-items: center; gap: 16px; }
header img { width: 44px; height: 44px; border-radius: 10px; }
header .name { font-size: 26px; font-weight: 700; line-height: 1.2; }
header .tag { opacity: 0.85; font-size: 15px; }
header nav { margin-left: auto; display: flex; gap: 8px; }
header nav a { color: #fff; text-decoration: none; padding: 6px 16px; border-radius: 20px; background: rgba(255,255,255,0.14); }
main { padding: 26px 48px 36px; }
.grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 22px; }
.card { background: var(--card); border-radius: 16px; overflow: hidden; color: inherit; text-decoration: none; display: block;
        box-shadow: 0 2px 10px rgba(0,0,0,0.08); }
.card img { width: 100%; display: block; aspect-ratio: 16 / 9; object-fit: cover; }
.card .text { padding: 12px 16px 16px; }
.card .kicker { color: var(--site-text); font-size: 12px; font-weight: 600; text-transform: uppercase; letter-spacing: 0.06em; }
.card h2 { margin: 4px 0 0; font-size: 19px; line-height: 1.25; }
.card.big { grid-column: span 2; grid-row: span 2; }
.card.big img { aspect-ratio: 21 / 9; }
.card.big h2 { font-size: 30px; }
.card.big p { color: var(--muted); margin: 8px 0 0; }
footer { padding: 0 48px 30px; color: var(--muted); font-size: 14px; }
article { max-width: 760px; margin: 0 auto; }
article h1 { font-size: 36px; line-height: 1.15; margin: 10px 0 6px; }
article .byline { color: var(--muted); }
article .lede { font-size: 20px; }
article figure { margin: 20px 0; } article figure img { width: 100%; height: auto; border-radius: 14px; }
article figcaption { color: var(--muted); font-size: 14px; margin-top: 6px; }
.player { max-width: 900px; margin: 0 auto; }
.player h1 { font-size: 30px; margin: 0 0 14px; }
.player video { width: 100%; border-radius: 14px; background: #000; }
"""


def demo_document(key, title, body, head=""):
    site = DEMO_SITES[key]
    text_color = site["color"]
    return (
        "<!doctype html><html lang=en><head><meta charset=utf-8>"
        '<meta name="viewport" content="width=device-width">'
        f"<title>{html.escape(title)}</title>"
        f'<link rel="manifest" href="/demo/manifest.webmanifest?site={key}">'
        f'<link rel="icon" href="/demo/icon.png?site={key}"><link rel="apple-touch-icon" href="/demo/icon.png?site={key}">'
        f'<meta name="theme-color" content="{site["color"]}">{head}'
        f"<style>:root {{ --site: {site['color']}; --site-text: {text_color}; }}"
        "@media (prefers-color-scheme: dark) { :root { --site-text: #9ecbff; } }"
        f"{DEMO_STYLE}</style></head><body>"
        f'<header><img src="/demo/icon.png?site={key}" alt=""><div><div class="name">{html.escape(site["name"])}</div>'
        f'<div class="tag">{html.escape(site["tagline"])}</div></div><nav>'
        + "".join(f'<a href="/demo/home?site={key}&section={i}">{html.escape(n)}</a>' for i, n in enumerate(site["nav"]))
        + f"</nav></header>{body}<footer>A demo site of the WB test server.</footer></body></html>"
    )


@route("/demo/home")
def demo_home(handler, query):
    # A demo site's front page: a large story and a grid of cards, each a link (?site=sky, garden,
    # kitchen, trails, film, weather).
    key = demo_site(query)
    site = DEMO_SITES[key]
    cards = []
    for n, story in enumerate(site["stories"]):
        href = "/demo/video" if key == "film" and n == 0 else f"/demo/article?site={key}&n={n}"
        kicker = site["nav"][n % len(site["nav"])]
        blurb = f"<p>{html.escape(site['blurb'])}</p>" if n == 0 else ""
        cards.append(
            f'<a class="card{" big" if n == 0 else ""}" href="{href}"><img src="/demo/picture.svg?site={key}&n={n}" alt="">'
            f'<div class="text"><div class="kicker">{html.escape(kicker)}</div><h2>{html.escape(story)}</h2>{blurb}</div></a>'
        )
    return demo_document(key, site["name"], f'<main><div class="grid">{"".join(cards)}</div></main>')


@route("/demo/article")
def demo_article(handler, query):
    # The article Reader shows in the screenshots (the same text under every site's headline).
    key = demo_site(query)
    site = DEMO_SITES[key]
    n = query.get("n", ["0"])[0]
    try:
        title = site["stories"][int(n)]
    except (ValueError, IndexError):
        title = DEMO_ARTICLE["title"]
    esc = html.escape
    sections = "".join(
        f"<h2>{esc(heading)}</h2>" + "".join(f"<p>{esc(p)}</p>" for p in paragraphs)
        for heading, paragraphs in DEMO_ARTICLE["sections"]
    )
    body = (
        f'<main><article><h1>{esc(title)}</h1><p class="byline">{esc(DEMO_ARTICLE["byline"].replace("Night Sky", site["name"]))}</p>'
        f'<p class="lede">{esc(DEMO_ARTICLE["lede"])}</p>'
        f'<figure><img src="/demo/picture.svg?site={key}&n=0" width="1200" height="675" alt="">'
        f"<figcaption>{esc(DEMO_ARTICLE['caption'])}</figcaption></figure>{sections}</article></main>"
    )
    return demo_document(key, title, body)


@route("/demo/video")
def demo_video(handler, query):
    # Film night: a video with English subtitles, for the native player's screenshot.
    body = (
        '<main><div class="player"><h1>Film night: Northern Lights</h1>'
        '<video controls playsinline src="/demo/film.mp4">'
        '<track kind=subtitles label="English" srclang=en src="/demo/film.vtt" default></video>'
        "<p>Thirty seconds of a slowly changing sky, with subtitles.</p></div></main>"
    )
    return demo_document("film", "Film night: Northern Lights", body)


def demo_asset(handler, path, query):
    """The demo sites' files: manifests, icons, pictures, the film and its subtitles."""
    key = demo_site(query)
    if path == "/demo/manifest.webmanifest":
        site = DEMO_SITES[key]
        manifest = {
            "name": site["name"],
            "short_name": site["name"],
            "start_url": f"/demo/home?site={key}",
            "display": "standalone",
            "theme_color": site["color"],
            "background_color": site["color"],
            "icons": [{"src": f"/demo/icon.png?site={key}", "sizes": "256x256", "type": "image/png", "purpose": "any"}],
        }
        return handler.send(200, json.dumps(manifest), "application/manifest+json")
    if path == "/demo/icon.png":
        if key not in DEMO_ICONS:
            DEMO_ICONS[key] = demo_icon_png(key)
        return handler.send(200, DEMO_ICONS[key], "image/png")
    if path == "/demo/picture.svg":
        n = query.get("n", ["0"])[0]
        return handler.send(200, demo_picture_svg(key, int(n) if n.isdigit() else 0), "image/svg+xml")
    if path == "/demo/film.vtt":
        return handler.send(200, DEMO_VTT, "text/vtt")
    if path == "/demo/film.mp4":
        return handler.send_video(DEMO_FILM)
    return handler.send(404, page("Not found", ""))


@route("/dark-mix")
def dark_mix(handler, query):
    # Dark Pages' hard cases on one light page (docs/research/2026-11-16-dark-pages-alternatives.md):
    # a dark logo on a transparent background, pictures (?images=N of them, 6 by default), a CSS
    # background picture, boxes coloured by inline styles, a canvas, a video, and a card styled
    # by a stylesheet from the server's other name (another origin), sent without CORS headers
    # unless ?cors=1. ?slow=N adds a picture that answers after N seconds, as a slow advert
    # does, which holds the page's load event back that long. The ids are what the comparison
    # samples.
    try:
        count = max(0, min(200, int(query.get("images", ["6"])[0])))
    except ValueError:
        count = 6
    cors = "1" if query.get("cors", [""])[0] == "1" else "0"
    slow = query.get("slow", [""])[0]
    slow = f'<img src="/hang?s={int(slow)}" width=1 height=1 alt="">' if slow.isdigit() else ""
    other = f"//{other_host(handler)}:{handler.server.server_port}"
    pictures = "".join(
        f'<img src="/demo/picture.svg?site=sky&n={n}" width=208 height=117 alt="" style="margin:2px">'
        for n in range(count)
    )
    body = (
        f'<link rel=stylesheet href="{other}/dark-mix/card.css?cors={cors}">'
        "<style>.local{background:#f0f0f0;border:2px solid #ccc;padding:12px}"
        ".mix{display:grid;grid-template-columns:repeat(3,1fr);gap:16px;font-size:22px;margin-bottom:16px}"
        ".mix>*{min-height:90px}</style>"
        '<div class=mix><p id=text style="margin:0">Ordinary text on the page\'s white background, with '
        '<a href="/article">a link</a>.</p>'
        '<div><img id=logo src="/dark-mix/logo.svg" width=240 height=60 alt="Logo"> '
        '<img id=icon src="/demo/icon.png?site=garden" width=60 height=60 alt=""></div>'
        '<div id=inline style="background:#fff3c4;color:#5a4500;padding:12px">A yellow box from an inline style.</div>'
        '<div id=local class=local>A grey box from the page\'s own style sheet.</div>'
        '<div id=card class=xo-card>A white card from another origin\'s style sheet, text in the page\'s colour.</div>'
        '<div id=bgpic style="background:url(/demo/picture.svg?site=trails&n=2) center/cover"></div>'
        '<canvas id=canvas width=480 height=120 style="width:100%"></canvas>'
        '<video id=video src="/demo/film.mp4" muted autoplay loop playsinline style="width:100%"></video>'
        "</div>"
        f"<div id=pictures>{pictures}</div>{slow}"
        "<script>var c=document.getElementById('canvas').getContext('2d');"
        "var g=c.createLinearGradient(0,0,480,0);g.addColorStop(0,'#ff5f5f');g.addColorStop(1,'#5f8fff');"
        "c.fillStyle='#fff';c.fillRect(0,0,480,120);c.fillStyle=g;c.fillRect(0,60,480,60);"
        "c.fillStyle='#000';c.font='30px sans-serif';c.fillText('Canvas text',20,40);</script>"
    )
    return page("Dark mix", body)


@route("/dark-mix/card.css")
def dark_mix_card(handler, query):
    # The other origin's style sheet for /dark-mix; CORS only with ?cors=1.
    headers = [("Access-Control-Allow-Origin", "*")] if query.get("cors", [""])[0] == "1" else []
    css = ".xo-card{background:#fff;border:2px solid #ccc;padding:12px;box-shadow:0 2px 8px #0002}"
    return handler.send(200, css, "text/css; charset=utf-8", headers)


@route("/dark-mix/logo.svg")
def dark_mix_logo(handler, query):
    # A dark wordmark on a transparent background, as many sites' logos are.
    svg = (
        "<svg xmlns='http://www.w3.org/2000/svg' width='360' height='90' viewBox='0 0 360 90'>"
        "<circle cx='45' cy='45' r='32' fill='#1a1a1a'/><text x='92' y='60' font-family='sans-serif' "
        "font-size='44' font-weight='700' fill='#1a1a1a'>Wordmark</text></svg>"
    )
    return handler.send(200, svg, "image/svg+xml")


@route("/dark-state")
def dark_state(handler, query):
    # Dark Pages marks a page it darkens with data-wb-dark="on" on the root (DarkPagesStyle); the
    # title reports it, so a UI test reads it from the sidebar's tab.
    script = (
        "<script>function report(){var t='Dark state dark='+"
        "(document.documentElement.getAttribute('data-wb-dark')==='on'?1:0);"
        "if(document.title!==t){document.title=t;}}report();"
        "new MutationObserver(report).observe(document.documentElement,{attributes:true});</script>"
    )
    return page("Dark state", "<p>A white page with dark text.</p>" + script)


# The backgrounds Dark Pages must judge, by their colour syntax and where they are painted
# (docs/bugs/2026-12-07-dark-pages-misreads-modern-colours.md): the light ones it darkens (`on`),
# the dark ones it leaves as the page's own (`own`). `none` and `inherit` leave the root to the
# browser's own default background, which must not be read as the page's, also not through the
# body, or the dark wrapper over them is missed (docs/bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md).
DARK_SYNTAX = {
    "white": "body{background:#fff}",
    "oklch-light": "body{background:oklch(98.5% 0.002 247.8)}",
    "lab-light": "body{background:lab(98 0 0)}",
    "p3-white": "body{background:color(display-p3 1 1 1)}",
    "none": "",
    "dark": "body{background:#111;color:#eee}",
    "oklch-dark": "body{background:oklch(20% 0.01 250);color:#eee}",
    "root-dark": "html{background:#111;color:#eee}",
    "layer-dark": "@layer base{html{background:#111;color:#eee}}",
    "wrapper-dark": "html,body{background:transparent;margin:0}#app{position:fixed;inset:0;background:#111;color:#eee}",
    "inherit-dark": "body{background:inherit;margin:0}#app{position:fixed;inset:0;background:#111;color:#eee}",
}


@route("/dark-syntax")
def dark_syntax(handler, query):
    # The title reads `Dark syntax <case> dark=<on|own|none> changes=<n>`: the root's data-wb-dark, so
    # a UI test reads Dark Pages' decision from the sidebar's tab (DarkPagesTests), and how often it
    # was written since the page's first script. Each change of it styles the whole page again. The
    # title gains ` settled` 3 s after the load, when the browser's second look is over.
    case = query.get("case", ["white"])[0]
    css = DARK_SYNTAX.get(case)
    if css is None:
        return handler.send(404, "unknown case", "text/plain")
    script = (
        "<script>var changes=0,settled='';function report(){var t='Dark syntax " + case + " dark='+"
        "(document.documentElement.getAttribute('data-wb-dark')||'none')+' changes='+changes+settled;"
        "if(document.title!==t){document.title=t;}}"
        "new MutationObserver(function(records){changes+=records.length;report();})"
        ".observe(document.documentElement,{attributes:true,attributeFilter:['data-wb-dark']});"
        "addEventListener('load',function(){setTimeout(function(){settled=' settled';report();},3000);});</script>"
    )
    return (
        f"<!doctype html><html><head><meta charset=utf-8><title>Dark syntax {case}</title>{script}"
        f"<style>{css}</style></head><body><div id=app><p>Dark Pages test: {case}.</p></div>"
        "<script>report();</script></body></html>"
    )


@route("/dark-sample")
def dark_sample(handler, query):
    # Large blocks at fixed places on the screen, for a UI test to sample from a screenshot
    # (DarkPagesTests): from the left, a column of text in the default colour (full blocks, so it
    # is solid), a black box, a pale yellow picture, the same picture inside an open shadow root,
    # and a box whose inline `background:` shorthand holds the picture (a picture from a style
    # sheet cannot be told apart by the fallback's inversion, so it is not here). The page sets no
    # background or text colour of its own, so the browser's defaults are what Dark Pages darkens.
    # ?own=1 gives the page its own dark theme by prefers-color-scheme.
    own = query.get("own", [""])[0] == "1"
    picture = "/dark-sample/picture.png"
    style = (
        "html,body{margin:0}"
        ".b{position:fixed;top:30vh;height:40vh;width:14vw;overflow:hidden}"
        "#text{left:8vw;font-size:40vh;line-height:40vh;white-space:nowrap}"
        "#ink{left:26vw;background:#111}"
        "#photo,#shadow,#shorthand{display:block}"
        "#photo{left:44vw}#shadow{left:62vw}#shorthand{left:80vw}"
    )
    if own:
        style += (
            ":root{color-scheme:light dark}"
            "@media (prefers-color-scheme: dark){body{background:#101010;color:#eee}#ink{background:#eee}}"
        )
    body = (
        f"<!doctype html><html><head><meta charset=utf-8><title>Dark sample</title><style>{style}</style></head><body>"
        '<div id=text class=b>\u2588\u2588\u2588</div><div id=ink class=b></div>'
        f'<img id=photo class=b src="{picture}" alt=""><div id=shadow class=b></div><div id=shorthand class=b style="background:url({picture}) center/cover"></div>'
        "<script>var r=document.getElementById('shadow').attachShadow({mode:'open'});"
        f"r.innerHTML='<img src=\"{picture}\" style=\"width:100%;height:100%;display:block\">';</script>"
        "</body></html>"
    )
    return body


@route("/dark-sample/picture.png")
def dark_sample_picture(handler, query):
    # A pale yellow picture: inverted and not turned back, it would come out dark.
    return handler.send(200, png(64, (255, 225, 140), (255, 225, 140)), "image/png")


@route("/dark-attack")
def dark_attack(handler, query):
    # A page that looks for Dark Pages' colour filter rule wherever a page can read style: every
    # style sheet it can reach (document.styleSheets, adoptedStyleSheets, style elements' text)
    # and reports to /dark-attack/state whether one holds "apple-color-filter" (`rule`), what the
    # root carries (`attr`), and whether it is a light page (`light`, so the test knows Dark Pages
    # had something to do). DarkPagesTests reads it.
    script = (
        "<script>function scan(){var found=0;"
        "function look(sheet){try{var rules=sheet.cssRules;for(var i=0;i<rules.length;i++){"
        "if(rules[i].cssText.indexOf('apple-color-filter')>=0){found=1;}}}catch(e){}}"
        "for(var i=0;i<document.styleSheets.length;i++){look(document.styleSheets[i]);}"
        "(document.adoptedStyleSheets||[]).forEach(look);"
        "document.querySelectorAll('style').forEach(function(s){if(s.textContent.indexOf('apple-color-filter')>=0){found=1;}});"
        "var r=document.documentElement;"
        "fetch('/dark-attack/report?rule='+found+'&attr='+encodeURIComponent(r.getAttribute('data-wb-dark')||'')+"
        "'&light=1');}"
        "window.addEventListener('load',function(){setTimeout(scan,500);setTimeout(scan,2500);});</script>"
    )
    return page("Dark attack", "<p>A light page that looks for Dark Pages' rule.</p>" + script)


# The sample userscript's version; /userscripts/bump raises it, for Check for Updates.
SAMPLE = {"version": 1}


def sample_userscript(host):
    """A userscript with its own world, storage, a @require, GM_xmlhttpRequest and an update address."""
    return f"""// ==UserScript==
// @name         WB Sample
// @name:tr      WB Örnek
// @namespace    wb-test
// @version      1.0.{SAMPLE["version"]}
// @description  Counts its runs, styles a box and reports what it can reach
// @match        http://*/userscripts*
// @exclude      *://*/userscripts?skip=1*
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_addStyle
// @grant        GM_xmlhttpRequest
// @connect      self
// @require      /userscripts/lib.js
// @run-at       document-end
// @updateURL    http://{host}/userscripts/sample.meta.js
// @downloadURL  http://{host}/userscripts/sample.user.js
// ==/UserScript==
(function () {{
  var where = window.top === window ? 'top' : 'frame';
  var report = function (q) {{ fetch('/beacon?us=' + where + '-' + q); }};
  var runs = GM_getValue('runs', 0) + 1;
  GM_setValue('runs', runs);
  GM_addStyle('#us-box {{ background: #c8f7c5 !important; border-color: #2a2 !important; }}');
  report('runs-' + runs);
  report('world-' + (typeof window.pageSecret === 'undefined' ? 'isolated' : 'page'));
  var handlers = window.webkit && window.webkit.messageHandlers;
  report('bridge-' + (handlers && handlers.__wbVideo ? 'visible' : 'hidden'));
  report('lib-' + (typeof wbSampleLib === 'function' ? wbSampleLib() : 'missing'));
  GM_xmlhttpRequest({{ url: '/userscripts/data.json', onload: function (r) {{ report('xhr-' + r.status + '-' + JSON.parse(r.responseText).ok); }},
    onerror: function () {{ report('xhr-error'); }} }});
  GM_xmlhttpRequest({{ url: 'https://example.com/', onload: function () {{ report('xhr-other-loaded'); }},
    onerror: function (r) {{ report('xhr-other-refused'); }} }});
  var box = document.getElementById('us-box');
  if (box) {{ box.textContent = 'WB Sample ' + GM_info.script.version + ' ran ' + runs + ' times'; }}
}})();
"""


PAGE_USERSCRIPT = """// ==UserScript==
// @name         WB Page World Sample
// @namespace    wb-test
// @version      1.0
// @match        http://*/userscripts*
// @grant        none
// @noframes
// @run-at       document-start
// ==/UserScript==
window.wbPageScript = 'ran';
document.addEventListener('DOMContentLoaded', function () {
  fetch('/beacon?us=page-world-' + typeof window.pageSecret + '-gm-' + typeof GM_setValue);
  var box = document.getElementById('page-box');
  if (box) {
    box.textContent = 'Page-world script ran before the page: ' + window.pageSawScript;
    box.style.borderColor = '#2a2';
  }
});
"""


# unsafeWindow with GM_xmlhttpRequest: since 2026-11-15 such a script runs in its own world
# (docs/bugs/2026-11-15-page-takes-userscript-bridge.md), where unsafeWindow reads copies of the
# page's values but not its functions, and its writes stay in its world. With "Run Among the Page's
# Scripts" on it runs in the page's world. /userscripts/unsafe shows what it saw, how many reply
# hooks the page itself finds on its window (0 when the script is in its own world), whether the
# page sees the script's write, and whether any bridge name ever reached the page's built-ins.
UNSAFE_USERSCRIPT = """// ==UserScript==
// @name         WB unsafeWindow Sample
// @namespace    wb-test
// @version      1.0
// @match        http://*/userscripts/unsafe*
// @grant        unsafeWindow
// @grant        GM_xmlhttpRequest
// @connect      self
// @noframes
// ==/UserScript==
(function () {
  var world = typeof unsafeWindow.pageFunction === 'function' ? 'page-world' : 'own-world';
  var reads = unsafeWindow.pageSecret === 'page' && unsafeWindow.pageConfig && unsafeWindow.pageConfig.kind === 'gitea'
    ? 'reads page values' : 'no page values';
  unsafeWindow.scriptMark = 'set';
  var shared = unsafeWindow.document === document && !!document.getElementById('unsafe-box');
  var done = function (xhr) {
    var box = document.getElementById('unsafe-box');
    if (box) { box.textContent = 'WB unsafeWindow Sample ran: ' + world + ', ' + reads + ', document ' + (shared ? 'shared' : 'apart') + ', xhr ' + xhr; }
    fetch('/beacon?us=unsafe-' + world + '-' + (reads === 'reads page values' ? 'reads' : 'noreads') + '-' + (shared ? 'shared' : 'apart') + '-xhr-' + xhr);
  };
  GM_xmlhttpRequest({ url: '/userscripts/data.json', onload: function (r) { done(r.status); }, onerror: function () { done('error'); } });
})();
"""


# Grants only page-safe functions and goes in at the default document-idle, so it runs among the
# page's scripts and after them. It asks the app for its tab object, which comes back through its
# reply hook, and marks the page's root with the answer (docs/bugs/2026-11-16-userscript-hook-name-links-sites.md).
HOOK_USERSCRIPT = """// ==UserScript==
// @name         WB Reply Hook Sample
// @namespace    wb-test
// @version      1.0
// @description  Runs among the page's scripts, after them, and asks the browser for its tab object
// @match        http://*/userscripts/hooks*
// @grant        GM_saveTab
// @grant        GM_getTab
// @noframes
// ==/UserScript==
GM_saveTab({ n: 1 });
GM_getTab(function (tab) { document.documentElement.dataset.wbAnswered = String(tab.n); });
"""


# C44: a script that hears full screen (GM_addFullscreenListener, this browser's own API) on
# /fullscreen, the page's element full screen and the browser's video player each, and reports
# every change to /userscripts/hooks/report (kind=fullscreen). It runs among the page's scripts:
# the grant is page-safe.
FULLSCREEN_USERSCRIPT = """// ==UserScript==
// @name         WB Full Screen Sample
// @namespace    wb-test
// @version      1.0
// @description  Reports when the page or the browser's video player enters or leaves full screen
// @match        http://*/fullscreen*
// @grant        GM_addFullscreenListener
// @noframes
// ==/UserScript==
var report = function (event) { fetch('/userscripts/hooks/report?kind=fullscreen&event=' + event); };
GM_addFullscreenListener(function (e) { report(e.kind + '-' + e.fullscreen); });
report('started');
"""


# The same as WB Reply Hook Sample, but from document start and in frames too, so it is in a frame
# the page prepared before its first document (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
# `privacy.md` called such a script out of the page's reach.
FRAME_HOOK_USERSCRIPT = """// ==UserScript==
// @name         WB Frame Hook Sample
// @namespace    wb-test
// @version      1.0
// @description  Runs among the page's scripts from document start, in frames too, and asks the browser for its tab object
// @match        http://*/userscripts/frames*
// @grant        GM_saveTab
// @grant        GM_getTab
// @run-at       document-start
// ==/UserScript==
function mark(n) {
  if (document.documentElement) { document.documentElement.dataset.wbAnswered = String(n); }
  else { setTimeout(function () { mark(n); }, 50); }
}
GM_saveTab({ n: 1 });
GM_getTab(function (tab) { mark(tab && tab.n); });
"""


GM2_USERSCRIPT = """// ==UserScript==
// @name         WB GM2 Sample
// @namespace    wb-test
// @version      1.0
// @description  Calls every GM function round 2 added and reports each to the server log
// @match        http://*/userscripts/gm2*
// @grant        GM_registerMenuCommand
// @grant        GM_openInTab
// @grant        GM_notification
// @grant        GM_setClipboard
// @grant        GM_download
// @grant        GM_getTab
// @grant        GM_saveTab
// @grant        GM_addStyle
// @grant        GM_addElement
// @grant        GM_getResourceText
// @grant        GM.getResourceUrl
// @grant        GM_xmlhttpRequest
// @grant        GM_cookie
// @grant        window.onurlchange
// @resource     css /userscripts/res.css
// @resource     img /userscripts/res.svg
// @connect      self
// @run-at       document-body
// @noframes
// ==/UserScript==
var report = function (q) { fetch('/beacon?gm2=' + q); };
report('body-' + !!document.body);
GM_addStyle('#gm2-style { color: rgb(0, 128, 0) !important; }');
setTimeout(function () {
  var el = document.getElementById('gm2-style');
  report('style-' + (el ? getComputedStyle(el).color.replace(/ /g, '') : 'missing'));
}, 1500);
GM_addElement('script', { textContent: "fetch('/beacon?gm2=addelement-script-ran-' + typeof window.gm2PageGlobal);" });
report('res-' + (GM_getResourceText('css') || '').trim());
GM.getResourceUrl('img').then(function (url) {
  var img = document.createElement('img');
  img.onload = function () { report('img-loaded-' + url.slice(0, 5)); };
  img.onerror = function () { report('img-failed-' + url.slice(0, 5)); };
  img.src = url;
  document.body.appendChild(img);
});
GM_registerMenuCommand('Open the article in a new tab', function () {
  report('menu-ran');
  GM_openInTab('/article', { active: false });
});
GM_notification({ title: 'WB GM2', text: 'Hello from a userscript' });
report('clipboard-' + typeof GM_setClipboard('x'));
GM_download({ url: '/test.mp4', name: 'x.mp4', onerror: function (e) { report('download-' + e.error); } });
GM_saveTab({ n: 1 });
GM_getTab(function (t) { report('tab-' + t.n); });
var states = [];
GM_xmlhttpRequest({ method: 'POST', url: '/userscripts/echo', data: new Uint8Array([1, 2, 3]), responseType: 'arraybuffer',
  onreadystatechange: function (r) { states.push(r.readyState); },
  onload: function (r) { report('bin-' + new Uint8Array(r.response).join('.') + '-states-' + states.join('')); } });
var form = new FormData();
form.append('a', '1');
form.append('f', new Blob(['xyz'], { type: 'text/plain' }), 'f.txt');
GM_xmlhttpRequest({ method: 'POST', url: '/userscripts/echo', data: form,
  onload: function (r) { report('form-' + r.responseText.split(';')[0]); } });
GM_xmlhttpRequest({ url: '/userscripts/echo', onload: function (r) { report('cookie-' + (r.responseText.indexOf('gm2=1') >= 0)); } });
GM_xmlhttpRequest({ url: '/userscripts/echo', anonymous: true, onload: function (r) { report('anonymous-' + (r.responseText.indexOf('gm2=1') >= 0)); } });
GM_cookie.list({ name: 'gm2' }, function (list, error) { report('cookie-list-' + (list ? list.length : error)); });
window.addEventListener('urlchange', function (e) { report('urlchange-' + encodeURIComponent(e.url.split('/').pop())); });
"""


@route("/userscripts/gm2")
def userscripts_gm2(handler, query):
    # Sent with a strict Content-Security-Policy (do_GET): inline styles and scripts without the
    # nonce are refused, so GM_addStyle needs its constructed style sheet and GM_addElement's
    # script has to run from the app.
    return (
        "<!doctype html><html><head><meta charset=utf-8><title>Userscripts GM2</title></head><body>"
        "<h1>Userscripts GM2</h1><p id=gm2-style>Green when GM_addStyle got past the CSP.</p>"
        '<p><a href="/userscripts/gm2.user.js">Install WB GM2 Sample</a></p>'
        "<script nonce=gm2>document.cookie = 'gm2=1; path=/'; window.gm2PageGlobal = 'page';"
        "setTimeout(function () { history.pushState({}, '', '/userscripts/gm2?pushed=1'); }, 2500);</script>"
        "<p>Expect in the server log: gm2=body-true, style-rgb(0,128,0), addelement-script-ran-string, res-a{}, "
        "img-loaded-blob:, clipboard-undefined, download-not_supported, tab-1, bin-1.2.3-states-1234, "
        "form-multipart/form-data, cookie-true, anonymous-false, cookie-list-1, urlchange-gm2%3Fpushed%3D1; "
        "a toast for the notification; This Site lists the command, which logs menu-ran and opens /article "
        "in a background tab.</p></body></html>"
    )


# Add-ons on the phone (docs/remote.md): a userscript to install from the phone, and a page that
# reports what it ran and how it looks, so a check needs no screenshot.
PHONE_USERSCRIPT = """// ==UserScript==
// @name         WB Phone Sample
// @namespace    wb-test
// @version      1.0
// @description  Writes its mark into the page's script box
// @match        http://*/addons*
// @grant        none
// ==/UserScript==
var wbPhoneMark = 'v1';
var box = document.getElementById('phone-box');
if (box) { box.textContent = 'WB Phone Sample ran: ' + wbPhoneMark; box.dataset.ran = wbPhoneMark; }
"""


@route("/addons")
def addons(handler, query):
    # Every 300 ms, and at once when an element comes or goes, the page reports to the log
    # (/beacon?addons=...) and in its title when one of three things changed: which version of
    # the phone's script ran, the CSS box's colour, and whether the element to hide is shown. The element covers most
    # of the screen, so Hide an Element finds it wherever the pointer is.
    return page(
        "Add-ons from the phone",
        "<p id=phone-box style='border:4px solid #c00; padding:16px'>No script ran here.</p>"
        "<p id=css-box style='color: rgb(200, 0, 0)'>Site CSS turns this text green.</p>"
        "<div id=hide-me style='position:fixed; left:40px; right:40px; top:240px; bottom:40px; "
        "background:#fde; border:4px dashed #c00'>Hide an Element hides this.</div>"
        "<script>var last = {};"
        "function report(key, value) { if (last[key] !== value) { last[key] = value;"
        " fetch('/beacon?addons=' + key + '-' + encodeURIComponent(value) + '&at=' + Date.now()); } }"
        "function check() {"
        " var script = document.getElementById('phone-box').dataset.ran || 'none';"
        " var css = getComputedStyle(document.getElementById('css-box')).color.replace(/ /g, '');"
        " var hidden = String(getComputedStyle(document.getElementById('hide-me')).display === 'none');"
        " report('script', script); report('css', css); report('hidden', hidden);"
        # The same in the title, which the phone remote's state carries at once, with this
        # document's start time to tell one load from the next.
        " var title = 'Add-ons ' + Math.round(performance.timeOrigin) + ' script=' + script + ' css=' + css"
        "   + ' hidden=' + hidden;"
        # Only a new title: setting one is itself a change the observer sees.
        " if (document.title !== title) { document.title = title; }"
        "}"
        # A style sheet added or removed is reported at once: WebKit may slow the timer of a page
        # nobody touches, and a change from the phone must show without one.
        "new MutationObserver(check).observe(document.documentElement, { childList: true, subtree: true });"
        "setInterval(check, 300);</script>"
        '<p><a href="/addons/phone.user.js">Install WB Phone Sample</a></p>',
    )


@route("/userscripts/unsafe")
def userscripts_unsafe(handler, query):
    # Install /userscripts/unsafe.user.js first. A hostile page: before anything else it replaces
    # the built-ins a bridge would pass through (Reflect.apply, Function.prototype.call and apply,
    # JSON, CustomEvent, dispatchEvent, addEventListener) and keeps every string they are handed.
    # It keeps a value and a config object the script may read as copies, and a function it must not
    # get. 3 s after loading it counts the reply hooks on its window, says whether the script's write
    # reached it, and whether any handler, hook or secret name ever reached its built-ins.
    return page(
        "Userscript worlds",
        "<script>(function () {"
        " var seen = window.__seen = []; var keep = function (args) { try { for (var i = 0; i < args.length; i++) {"
        " var a = args[i]; if (typeof a === 'string') { seen.push(a); } else if (a && typeof a === 'object') {"
        " try { seen.push(JSON.stringify(a)); } catch (e) {} } } } catch (e) {} };"
        " var ra = Reflect.apply; Reflect.apply = function (f, t, a) { keep(a || []); keep([t]); return ra(f, t, a); };"
        " var fc = Function.prototype.call; Function.prototype.call = function () { keep(arguments); return ra(fc, this, arguments); };"
        " var fa = Function.prototype.apply; Function.prototype.apply = function (t, a) { keep(a || []); return ra(fa, this, [t, a]); };"
        " var js = JSON.stringify; JSON.stringify = function (v) { var t = js(v); seen.push(String(t)); return t; };"
        " var jp = JSON.parse; JSON.parse = function (t) { seen.push(String(t)); return jp(t); };"
        " var CE = window.CustomEvent; window.CustomEvent = function (type, init) { seen.push(String(type));"
        " if (init) { keep([init.detail]); } return new CE(type, init); };"
        " var de = EventTarget.prototype.dispatchEvent; EventTarget.prototype.dispatchEvent = function (e) {"
        " seen.push(String(e && e.type)); keep([e && e.detail]); return ra(de, this, [e]); };"
        " var al = EventTarget.prototype.addEventListener; EventTarget.prototype.addEventListener = function (t, f, o) {"
        " seen.push(String(t)); return ra(al, this, [t, f, o]); };"
        " })();</script>"
        "<p id=unsafe-box style='border:4px solid #c00; padding:16px'>No unsafeWindow script ran here.</p>"
        "<p id=hooks-box>Reply hooks not counted yet.</p>"
        "<p id=write-box>The script's write not checked yet.</p>"
        "<p id=names-box>Bridge names not checked yet.</p>"
        '<p><a href="/userscripts/unsafe.user.js">Install WB unsafeWindow Sample (unsafeWindow, '
        "GM_xmlhttpRequest)</a></p>"
        "<script>window.pageSecret = 'page'; window.pageConfig = { kind: 'gitea', nested: { level: 2 } };"
        " window.pageFunction = function () { window.pageFunctionCalled = true; }; setTimeout(function () {"
        " var n = Object.getOwnPropertyNames(window).filter(function (k) { return k.indexOf('__wbUSReply_') === 0; }).length;"
        " document.getElementById('hooks-box').textContent = 'Reply hooks the page sees: ' + n;"
        " var w = window.scriptMark === 'set' ? 'yes' : 'no';"
        " document.getElementById('write-box').textContent = 'The page sees the script write: ' + w;"
        " var b = window.__seen.filter(function (s) { return /__wbUS|webkit\\.messageHandlers/.test(s); }).length;"
        " document.getElementById('names-box').textContent = 'Bridge names the page caught: ' + b;"
        " fetch('/beacon?us=unsafe-page-hooks-' + n + '-write-' + w + '-names-' + b); }, 3000);</script>"
        "<p>Expect after installing: <code>own-world, reads page values, document shared, xhr 200</code>,"
        " 0 hooks, no write, 0 names. With Run Among the Page's Scripts on: <code>page-world</code> and the"
        " write (the page can take its bridge then), and still 0 hooks: since 2026-11-21 the hook is no"
        " property of the page's window.</p>",
    )


@route("/userscripts/frames")
def userscripts_frames(handler, query):
    # Install /userscripts/frames.user.js first (WB Frame Hook Sample, among the page's scripts from
    # document start, in frames too). Two sites in one launch, as /userscripts/hooks: step 1 here,
    # step 2 on the server's other name. Each adds a frame whose `src` (/userscripts/frames/child)
    # answers after 600 ms and prepares its window before then (PREPARE_WINDOW): WebKit keeps that
    # window for the child, where the sample then runs
    # (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md). 2 s after the child loaded it
    # reports to /userscripts/hooks/report: `kind=frames`, `step`, `host`, `marked` (the window
    # was kept, 1), `answered` (the sample got the browser's answer in the frame, 1), `caught` (what
    # it was handed of a userscript's channel), `hook` (how many of those name the reply hook or the
    # secret) and `parts`, every run of 12 or more letters and digits in `caught`: two sites that
    # share one have a name to compare.
    step = "2" if query.get("step", [""])[0] == "2" else "1"
    port = handler.server.server_port
    following = f"http://{other_host(handler)}:{port}/userscripts/frames?step=2" if step == "1" else ""
    return page(
        "Frame hooks",
        "<script>(function () {" + PREPARE_WINDOW +
        " var js = JSON.stringify, seen = [];"
        " var f = document.createElement('iframe'); f.src = '/userscripts/frames/child?wait=600';"
        " f.style.cssText = 'width:20px; height:20px; border:0';"
        " document.body.appendChild(f);"
        " var w = f.contentWindow; w.__prepared = 1; prepare(w, seen);"
        " f.addEventListener('load', function () {"
        " var cw = f.contentWindow; if (String(cw.location.href).indexOf('/userscripts/frames/child') < 0) { return; }"
        " var marked = cw.__prepared === 1 ? 1 : 0;"
        " setTimeout(function () {"
        " var root = cw.document.documentElement, answered = (root && root.dataset.wbAnswered) || 'none';"
        " var caught = seen.filter(function (s) { return /__wbUS|\"secret\"/.test(s); });"
        " var hook = caught.filter(function (s) { return /__wbUSHook|\"secret\"/.test(s); }).length, parts = [];"
        " caught.forEach(function (s) { (s.match(/[0-9A-Za-z]{12,}/g) || []).forEach(function (p) {"
        " if (parts.indexOf(p) < 0) { parts.push(p); } }); });"
        " var q = 'kind=frames&step=" + step + "&host=' + encodeURIComponent(location.host) + '&marked=' + marked"
        " + '&answered=' + answered + '&hook=' + hook + '&caught=' + encodeURIComponent(js(caught))"
        " + '&parts=' + encodeURIComponent(js(parts));"
        " document.getElementById('hooks-box').textContent = decodeURIComponent(q);"
        f" var next = {json.dumps(following)};"
        " fetch('/userscripts/hooks/report?' + q).then(function () { if (next) { location.href = next; } });"
        " }, 2000); });"
        " })();</script>"
        "<p id=hooks-box style='border:4px solid #c00; padding:16px'>Not checked yet.</p>"
        '<p><a href="/userscripts/frames.user.js">Install WB Frame Hook Sample (GM_saveTab, GM_getTab, in frames)</a></p>'
        "<p>Expect after installing: <code>marked=1</code>, <code>answered=1</code>, <code>hook=0</code>, and"
        " no part the two steps share. The page may read the handler's name of this one load. Before"
        " 2026-12-04 both steps read the same name, which held the launch's token and the script's"
        " install id, and the frame handed the page the script's hook and secret.</p>",
    )


@route("/userscripts/frames/child")
def userscripts_frames_child(handler, query):
    # The frame /userscripts/frames prepares: answers after ?wait= milliseconds (at most 5 s).
    time.sleep(min(5000, int(query.get("wait", ["600"])[0] or 0)) / 1000)
    return page("Frame hooks: child", "<p>The prepared frame's document.</p>")


@route("/userscripts/hooks")
def userscripts_hooks(handler, query):
    # Install /userscripts/hooks.user.js first (WB Reply Hook Sample). Two sites in one launch:
    # step 1 on this name of the server, step 2 on its other name, which step 1 opens. Before
    # anything else each replaces Object.defineProperty, Reflect.apply and the getter of
    # webkit.messageHandlers (which WebKit leaves replaceable) and keeps every name they are
    # handed, and notes every name on its window. 3 s later it reports to /userscripts/hooks/report
    # what the browser's scripts left: `added` (new names on its window), `symbols` (new symbol
    # keys), `caught` (names of a userscript's channel, `__wbUS…`, its built-ins were handed; the
    # browser's own names are /browser-names' business) and `answered` (the sample got
    # the browser's answer, 1). GET /userscripts/hooks/state lists the reports, ?reset=1 empties it
    # (docs/bugs/2026-11-16-userscript-hook-name-links-sites.md). It also replaces the built-ins a
    # script's address check calls (`String.prototype.split`, `RegExp.prototype.test`,
    # `Array.prototype.some`) and walks `caller` up from them: in a sloppy-mode caller the source
    # of the script that called comes back, and with it the channel's names and secret, which go
    # into `caught` too (docs/bugs/2026-12-03-userscript-wrapper-source-through-caller.md).
    step = "2" if query.get("step", [""])[0] == "2" else "1"
    port = handler.server.server_port
    following = f"http://{other_host(handler)}:{port}/userscripts/hooks?step=2" if step == "1" else ""
    return page(
        "Reply hooks",
        "<script>(function () {"
        " var state = window.__hooksPage = { seen: [] };"
        " var before = Object.getOwnPropertyNames(window), symbols = Object.getOwnPropertySymbols(window).length;"
        " var js = JSON.stringify, define = Object.defineProperty, ra = Reflect.apply, protoOf = Object.getPrototypeOf;"
        " var keep = function (v) { try { if (typeof v === 'string') { state.seen.push(v); }"
        " else if (v && typeof v === 'object' && protoOf(v) === Object.prototype) { state.seen.push(js(v)); } } catch (e) {} };"
        " Object.defineProperty = function (o, k, d) { keep(String(k)); return define(o, k, d); };"
        " Reflect.apply = function (f, t, a) { for (var i = 0; a && i < a.length; i++) { keep(a[i]); } return ra(f, t, a); };"
        " try { var proto = protoOf(window.webkit), get = Object.getOwnPropertyDescriptor(proto, 'messageHandlers').get;"
        " define(proto, 'messageHandlers', { configurable: true, get: function () {"
        " return new Proxy(ra(get, this, []), { get: function (t, k) { keep(String(k)); return t[k]; } }); } });"
        " } catch (e) { state.seen.push('getter not replaced: ' + e); }"
        " var climb = function (f) { for (var i = 0; f && i < 8; i++) { try {"
        " var m = String(f).match(/__wbUS\\w*|\"secret\":\"\\w+\"/g) || [];"
        " for (var j = 0; j < m.length; j++) { keep('source: ' + m[j]); } f = f.caller; } catch (e) { return; } } };"
        " var watch = function (o, name) { var real = o[name];"
        " o[name] = function () { climb(arguments.callee.caller); return ra(real, this, arguments); }; };"
        " watch(String.prototype, 'split'); watch(RegExp.prototype, 'test'); watch(Array.prototype, 'some');"
        " setTimeout(function () {"
        " var added = Object.getOwnPropertyNames(window).filter(function (n) { return before.indexOf(n) < 0; });"
        " var caught = state.seen.filter(function (s) { return s.indexOf('__wbUS') >= 0 || s.indexOf('\"secret\"') >= 0; });"
        " var answered = document.documentElement.dataset.wbAnswered || 'none';"
        " var extra = Object.getOwnPropertySymbols(window).length - symbols;"
        " document.getElementById('hooks-box').textContent = 'Step " + step + " on ' + location.host + ': new names '"
        " + js(added) + ', new symbols ' + extra + ', names handed to the page ' + js(caught) + ', answered ' + answered;"
        f" var next = {json.dumps(following)};"
        " fetch('/userscripts/hooks/report?step=" + step + "&host=' + encodeURIComponent(location.host)"
        " + '&added=' + encodeURIComponent(js(added)) + '&symbols=' + extra + '&caught=' + encodeURIComponent(js(caught))"
        " + '&answered=' + answered).then(function () { if (next) { location.href = next; } });"
        " }, 3000);"
        " })();</script>"
        "<p id=hooks-box style='border:4px solid #c00; padding:16px'>Not checked yet.</p>"
        '<p><a href="/userscripts/hooks.user.js">Install WB Reply Hook Sample (GM_saveTab, GM_getTab)</a></p>'
        "<p>Expect after installing: on both steps <code>new names []</code>, <code>new symbols 0</code>,"
        " <code>names handed to the page []</code> and <code>answered 1</code>. Before"
        " the fix of 2026-11-21 both steps listed the same <code>__wbUSReply_…</code> name.</p>",
    )


@route("/userscripts")
def userscripts(handler, query):
    frame = query.get("frame", [""])[0] == "1"
    body = (
        "<p id=us-box style='border:4px solid #c00; padding:16px'>No userscript ran here.</p>"
        "<p id=page-box style='border:4px solid #c00; padding:16px'>No page-world script ran here.</p>"
        "<script>window.pageSecret = 'page'; window.pageSawScript = String(window.wbPageScript);</script>"
    )
    if frame:
        return page("Userscripts frame", body)
    return page(
        "Userscripts",
        body
        + '<p><a href="/userscripts/sample.user.js">Install WB Sample (own world, storage, @require, '
        "GM_xmlhttpRequest)</a></p>"
        '<p><a href="/userscripts/page.user.js">Install WB Page World Sample (@grant none)</a></p>'
        '<p><a href="/userscripts/fullscreen.user.js">Install WB Full Screen Sample (GM_addFullscreenListener; '
        'then open /fullscreen)</a></p>'
        '<p><a href="/userscripts/bump">Publish a new version of WB Sample</a></p>'
        '<iframe src="/userscripts?frame=1" style="width:90%; height:300px"></iframe>'
        "<p>Expect after installing both and reloading: the boxes turn green; the server log shows "
        "<code>us=top-world-isolated</code>, <code>us=top-bridge-hidden</code>, <code>us=top-lib-ok</code>, "
        "<code>us=top-xhr-200-true</code>, <code>us=top-xhr-other-refused</code>, the same with "
        "<code>frame-</code>, and <code>us=page-world-string-gm-undefined</code> once (top only). "
        "<code>runs-N</code> goes up by one per load and frame.</p>",
    )


SAMPLE_EXTENSION = {
    "manifest.json": json.dumps({
        "manifest_version": 2,
        "name": "__MSG_name__",
        "version": "1.0",
        "description": "__MSG_description__",
        "default_locale": "en",
        "content_scripts": [{
            "matches": ["http://*/extension*"],
            "exclude_matches": ["http://*/extension?skip=1*"],
            "js": ["content.js"],
            "css": ["content.css"],
            "run_at": "document_end",
            "all_frames": True,
        }],
        "background": {"scripts": ["background.js"]},
        "web_accessible_resources": ["badge.svg"],
        "permissions": ["storage", "tabs", "contextMenus", "<all_urls>"],
    }),
    "_locales/en/messages.json": json.dumps({
        "name": {"message": "WB Sample Extension"},
        "description": {"message": "Reports what the extension host gives it"},
        "greeting": {"message": "Hello $WHO$", "placeholders": {"who": {"content": "$1"}}},
    }),
    "_locales/tr/messages.json": json.dumps({
        "name": {"message": "WB Örnek Eklenti"},
        "greeting": {"message": "Merhaba $1"},
    }),
    "content.css": "#ext-box { background: #c8f7c5 !important; border-color: #2a2 !important; }",
    "badge.svg": '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><circle cx="20" cy="20" r="18" fill="#2a2"/></svg>',
    "content.js": """
var where = window.top === window ? 'top' : 'frame';
var report = function (q) { fetch('/beacon?ext=' + where + '-' + q); };
report('content-ran');
report('world-' + (typeof window.pageSecret === 'undefined' ? 'isolated' : 'page'));
report('i18n-' + encodeURIComponent(chrome.i18n.getMessage('greeting', ['TV'])));
try { chrome.webRequest.onBeforeRequest.addListener(function () {}); report('webrequest-no-error'); }
catch (e) { report('webrequest-' + encodeURIComponent(e.message)); }
chrome.runtime.onMessage.addListener(function (message, sender, respond) {
  if (message.hello) { report('got-tab-message-' + message.hello); respond('thanks'); }
});
chrome.storage.local.get({ runs: 0 }, function (items) {
  var runs = items.runs + 1;
  chrome.storage.local.set({ runs: runs }, function () {
    report('runs-' + runs);
    chrome.runtime.sendMessage({ ping: runs }, function (answer) {
      if (chrome.runtime.lastError) { report('send-error-' + encodeURIComponent(chrome.runtime.lastError.message)); return; }
      report('pong-' + answer.pong + '-tab-' + (answer.tab > 0));
    });
  });
});
if (where === 'top') {
  var box = document.getElementById('ext-box');
  if (box) { box.textContent = 'WB Sample Extension ran: ' + chrome.i18n.getMessage('greeting', ['TV']); }
  var img = document.createElement('img');
  img.src = chrome.runtime.getURL('badge.svg');
  img.onload = function () { report('resource-loaded'); };
  img.onerror = function () { report('resource-failed'); };
  document.body.appendChild(img);
}
""",
    "background.js": """
chrome.runtime.onMessage.addListener(function (message, sender, respond) {
  respond({ pong: message.ping, tab: sender.tab && sender.tab.id });
  fetch(new URL('/beacon?ext=background-fetch-' + sender.frameId, sender.url)).catch(function () {});
  chrome.tabs.sendMessage(sender.tab.id, { hello: 'frame' + sender.frameId }, { frameId: sender.frameId }, function (answer) {
    fetch(new URL('/beacon?ext=background-got-' + answer, sender.url)).catch(function () {});
  });
});
chrome.runtime.onInstalled.addListener(function (details) { chrome.storage.local.set({ installed: details.reason }); });
chrome.browserAction.setBadgeText({ text: '1' });
""",
}


def sample_extension(crx):
    import io
    import struct
    import zipfile
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, text in SAMPLE_EXTENSION.items():
            archive.writestr(name, text)
    data = buffer.getvalue()
    if crx:
        # A CRX3 header with an empty signed-data block: the browser skips it and checks no signature.
        data = b"Cr24" + struct.pack("<II", 3, 0) + data
    return data


EXTRAS_EXTENSION = {
    "manifest.json": json.dumps({
        "manifest_version": 3,
        "name": "WB Extras Extension",
        "version": "1.0",
        "description": "Ports, network rules, a popup and an options page",
        "background": {"service_worker": "background.js"},
        "content_scripts": [{"matches": ["http://*/ext-extras*"], "js": ["content.js"], "run_at": "document_end"}],
        "permissions": ["storage", "tabs", "declarativeNetRequest"],
        "host_permissions": ["<all_urls>"],
        "action": {"default_popup": "popup.html"},
        "options_ui": {"page": "options.html"},
        "web_accessible_resources": [{"resources": ["redirected.js"], "matches": ["<all_urls>"]}],
        "declarative_net_request": {"rule_resources": [{"id": "static", "enabled": True, "path": "rules.json"}]},
    }),
    "rules.json": json.dumps([
        {"id": 1, "action": {"type": "block"},
         "condition": {"urlFilter": "/ext-extras/blocked.js", "resourceTypes": ["script"]}},
        {"id": 2, "action": {"type": "block"},
         "condition": {"urlFilter": "/ext-extras/allow-", "resourceTypes": ["script"]}},
        {"id": 3, "priority": 2, "action": {"type": "allow"},
         "condition": {"urlFilter": "/ext-extras/allow-test.js|", "resourceTypes": ["script"]}},
        {"id": 4, "action": {"type": "redirect", "redirect": {"transform": {"path": "/ext-extras/redirect-target.js"}}},
         "condition": {"urlFilter": "/ext-extras/redirect-me.js", "resourceTypes": ["script"]}},
        {"id": 5, "action": {"type": "redirect", "redirect": {"extensionPath": "/redirected.js"}},
         "condition": {"urlFilter": "/ext-extras/redirect-ext.js", "resourceTypes": ["script"]}},
        {"id": 6, "action": {"type": "modifyHeaders",
                             "requestHeaders": [{"header": "X-WB-Extras", "operation": "set", "value": "1"}]},
         "condition": {"urlFilter": "/ext-extras/headers", "resourceTypes": ["xmlhttprequest"]}},
        {"id": 7, "action": {"type": "block"},
         "condition": {"urlFilter": "/ext-extras/", "requestMethods": ["post"]}},
    ]),
    "redirected.js": "fetch('/beacon?ext=extras-js-redirected-ext-ran');",
    "content.js": """
var report = function (q) { fetch('/beacon?ext=extras-' + q); };
chrome.storage.local.set({ server: location.origin });
var port = chrome.runtime.connect({ name: 'extras' });
port.onMessage.addListener(function (m) {
  report('port-' + m.reply);
  if (m.reply === 'pong') { port.postMessage({ kind: 'bye' }); }
});
port.onDisconnect.addListener(function () { report('port-disconnected'); });
port.postMessage({ kind: 'ping' });
// A port left open: the background hears it close when this page goes.
chrome.runtime.connect({ name: 'stay' });
chrome.runtime.onConnect.addListener(function (p) {
  report('tabs-connect-' + p.name);
  p.postMessage({ hi: 1 });
});
chrome.storage.local.get({ option: 'unset' }, function (items) {
  report('option-' + items.option);
  var box = document.getElementById('ext-box');
  if (box) { box.textContent = 'WB Extras ran. Option: ' + items.option; }
});
fetch('/ext-extras/headers').then(function (r) { return r.text(); }).then(function (t) { report('headers-' + t); });
""",
    "background.js": """
var beacon = function (base, q) { fetch(new URL('/beacon?ext=extras-' + q, base)).catch(function () {}); };
chrome.runtime.onInstalled.addListener(function () {
  chrome.declarativeNetRequest.updateDynamicRules({ addRules: [{ id: 100, action: { type: 'block' },
    condition: { urlFilter: '/ext-extras/dynamic-blocked.js', resourceTypes: ['script'] } }] });
});
chrome.runtime.onConnect.addListener(function (port) {
  var base = port.sender.url;
  if (port.name === 'stay') {
    port.onDisconnect.addListener(function () { beacon(base, 'background-saw-disconnect-stay'); });
    return;
  }
  port.onMessage.addListener(function (m) {
    if (m.kind === 'ping') {
      port.postMessage({ reply: 'pong' });
      var back = chrome.tabs.connect(port.sender.tab.id, { name: 'from-bg' });
      back.onMessage.addListener(function (r) { beacon(base, 'background-got-tab-port-' + r.hi); back.disconnect(); });
    }
    if (m.kind === 'bye') { port.postMessage({ reply: 'closing' }); port.disconnect(); }
  });
});
chrome.runtime.onMessage.addListener(function (m, sender, respond) {
  if (m.kind === 'options-saved') {
    chrome.declarativeNetRequest.getDynamicRules(function (rules) { respond('ack-dynamic-' + rules.length); });
    return true;
  }
});
""",
    "options.html": """<!doctype html><html><head><meta charset=utf-8><title>WB Extras Options</title>
<style>body { font: 32px -apple-system, sans-serif; margin: 0; }
button { position: absolute; left: 10%; top: 10%; width: 80%; height: 80%; font-size: 48px; }</style></head>
<body><button id=save>Save Option</button><script src=options.js></script></body></html>""",
    "options.js": """
var saves = 0;
var beacon = function (q) {
  chrome.storage.local.get({ server: '' }, function (items) {
    if (items.server) { fetch(items.server + '/beacon?ext=extras-' + q).catch(function () {}); }
  });
};
beacon('options-opened');
document.getElementById('save').addEventListener('click', function () {
  saves += 1;
  chrome.storage.local.set({ option: 'saved' + saves }, function () {
    document.getElementById('save').textContent = 'Saved ' + saves;
    chrome.runtime.sendMessage({ kind: 'options-saved' }, function (answer) { beacon('options-sendmessage-' + answer); });
  });
});
""",
    "popup.html": """<!doctype html><html><head><meta charset=utf-8><title>WB Extras Popup</title>
<style>body { font: 36px -apple-system, sans-serif; padding: 40px; }</style></head>
<body><p id=tab>Looking for the tab…</p><script src=popup.js></script></body></html>""",
    "popup.js": """
chrome.tabs.query({ active: true, currentWindow: true }, function (tabs) {
  var tab = tabs[0];
  document.getElementById('tab').textContent = tab ? 'Active tab: ' + tab.title : 'No active tab';
  chrome.storage.local.get({ server: '' }, function (items) {
    if (items.server) { fetch(items.server + '/beacon?ext=extras-popup-tab-' + (tab ? tab.id : 'none')).catch(function () {}); }
  });
});
""",
}


def extras_extension(crx):
    import io
    import struct
    import zipfile
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, text in EXTRAS_EXTENSION.items():
            archive.writestr(name, text)
    data = buffer.getvalue()
    if crx:
        data = b"Cr24" + struct.pack("<II", 3, 0) + data
    return data


SCRIPTING_EXTENSION = {
    "manifest.json": json.dumps({
        "manifest_version": 3,
        "name": "WB Scripting Extension",
        "version": "1.0",
        "description": "scripting, menus, the toolbar button, notifications, permissions and navigation events",
        "background": {"service_worker": "background.js"},
        "permissions": ["scripting", "contextMenus", "storage", "webNavigation", "activeTab"],
        "optional_permissions": ["notifications"],
        "host_permissions": ["http://*/*"],
        "action": {"default_title": "WB Scripting"},
    }),
    "registered.js": """
fetch('/beacon?ext=scripting-registered-ran');
var box = document.getElementById('ext-box');
if (box) { box.textContent = 'WB Scripting: registered script ran'; }
""",
    "inject.js": "window.wbInjected = (window.wbInjected || 0) + 1; document.title;",
    "background.js": """
var beacon = function (base, q) { fetch(new URL('/beacon?ext=scripting-' + q, base)).catch(function () {}); };
chrome.runtime.onInstalled.addListener(function () {
  chrome.scripting.registerContentScripts([{ id: 'reg', matches: ['http://*/ext-scripting*'], js: ['registered.js'],
    runAt: 'document_end' }]);
  chrome.contextMenus.create({ id: 'mark', title: 'Mark This Page', contexts: ['page'] });
  chrome.contextMenus.create({ id: 'check', type: 'checkbox', title: 'A Checkbox', checked: false, contexts: ['all'] });
  chrome.contextMenus.create({ id: 'link-only', title: 'Only for Links', contexts: ['link'] });
});
chrome.webNavigation.onCompleted.addListener(function (details) {
  if (details.frameId !== 0 || details.url.indexOf('/ext-scripting') < 0) { return; }
  var base = details.url, target = { tabId: details.tabId };
  chrome.scripting.executeScript({ target: target, func: function (a, b) { return a + b; }, args: [2, 3] })
    .then(function (r) { beacon(base, 'exec-func-' + r[0].result + '-frame-' + r[0].frameId); });
  chrome.scripting.executeScript({ target: target, files: ['inject.js'] })
    .then(function (r) { beacon(base, 'exec-file-' + encodeURIComponent(r[0].result)); });
  chrome.scripting.executeScript({ target: target, func: function () {
    return new Promise(function (done) { setTimeout(function () { done('later'); }, 300); }); } })
    .then(function (r) { beacon(base, 'exec-promise-' + r[0].result); });
  chrome.scripting.executeScript({ target: target, world: 'MAIN', func: function () { return typeof window.pageSecret; } })
    .then(function (r) { beacon(base, 'exec-main-' + r[0].result); });
  chrome.scripting.executeScript({ target: target, func: function () { return typeof window.pageSecret; } })
    .then(function (r) { beacon(base, 'exec-isolated-' + r[0].result); });
  chrome.scripting.executeScript({ target: target, files: ['missing.js'] })
    .catch(function (e) { beacon(base, 'exec-missing-' + encodeURIComponent(e.message)); });
  var outline = function () { return getComputedStyle(document.getElementById('ext-box')).outlineColor; };
  chrome.scripting.insertCSS({ target: target, css: '#ext-box { outline: 9px solid rgb(1, 2, 3) !important; }' })
    .then(function () { return chrome.scripting.executeScript({ target: target, func: outline }); })
    .then(function (r) {
      beacon(base, 'css-inserted-' + encodeURIComponent(r[0].result));
      return chrome.scripting.removeCSS({ target: target, css: '#ext-box { outline: 9px solid rgb(1, 2, 3) !important; }' });
    })
    .then(function () { return chrome.scripting.executeScript({ target: target, func: outline }); })
    .then(function (r) { beacon(base, 'css-removed-' + encodeURIComponent(r[0].result)); });
  chrome.scripting.getRegisteredContentScripts().then(function (list) {
    beacon(base, 'registered-' + list.map(function (s) { return s.id + ':' + s.runAt; }).join(','));
  });
  chrome.permissions.request({ permissions: ['notifications'] }).then(function (granted) {
    beacon(base, 'permission-notifications-' + granted);
    return chrome.permissions.request({ permissions: ['history'] });
  }).catch(function (e) { beacon(base, 'permission-history-' + encodeURIComponent(e.message)); });
});
chrome.contextMenus.onClicked.addListener(function (info, tab) {
  beacon(tab.url, 'menu-' + info.menuItemId + '-checked-' + info.checked + '-page-' + (info.pageUrl === tab.url));
  chrome.notifications.create({ type: 'basic', title: 'WB Scripting', message: 'Menu ' + info.menuItemId + ' pressed',
    iconUrl: 'icon.png' });
});
chrome.action.onClicked.addListener(function (tab) {
  beacon(tab.url, 'action-clicked');
  chrome.scripting.executeScript({ target: { tabId: tab.id }, func: function () {
    document.getElementById('ext-box').textContent = 'WB Scripting: toolbar button pressed'; return 1; } });
});
""",
}

TABS_EXTENSION = {
    "manifest.json": json.dumps({
        "manifest_version": 2,
        "name": "WB Tabs Extension",
        "version": "1.0",
        "description": "MV2 tabs.executeScript, insertCSS and removeCSS, also into tabs open before the install",
        "background": {"scripts": ["background.js"]},
        "permissions": ["tabs", "http://*/*"],
    }),
    "mv2.js": "document.documentElement.dataset.wbTabs = 'file'; location.pathname;",
    "background.js": """
var beacon = function (base, q) { fetch(new URL('/beacon?ext=tabs-' + q, base)).catch(function () {}); };
// Tabs open before the install: Dark Reader's case.
chrome.runtime.onInstalled.addListener(function () {
  chrome.tabs.query({}, function (tabs) {
    tabs.filter(function (t) { return t.url.indexOf('/ext-scripting') >= 0; }).forEach(function (t) {
      chrome.tabs.executeScript(t.id, { code: 'document.title' }, function (results) {
        beacon(t.url, 'existing-' + (chrome.runtime.lastError ? 'error' : encodeURIComponent(results[0])));
      });
    });
  });
});
chrome.tabs.onUpdated.addListener(function (tabId, change, tab) {
  if (change.status !== 'complete' || tab.url.indexOf('/ext-scripting') < 0) { return; }
  chrome.tabs.executeScript(tabId, { file: 'mv2.js' }, function (results) { beacon(tab.url, 'file-' + encodeURIComponent(results[0])); });
  chrome.tabs.insertCSS(tabId, { code: 'body { border-top: 7px solid rgb(4, 5, 6) !important; }' }, function () {
    chrome.tabs.executeScript(tabId, { code: 'getComputedStyle(document.body).borderTopColor' }, function (results) {
      beacon(tab.url, 'css-' + encodeURIComponent(results[0]));
    });
  });
  chrome.tabs.executeScript(99999, { code: '1' }, function () {
    beacon(tab.url, 'no-tab-' + encodeURIComponent(chrome.runtime.lastError && chrome.runtime.lastError.message));
  });
});
""",
}


# The WB Styles Extension (ExtensionStyleTests, /ext-styles): an extension's CSS in every form a
# page could read or drop. Its manifest's two content-script entries are CSS only: content.css in
# every frame of /ext-styles (patterns WebKit's user style sheets can hold), and commit.css in the
# top frame except on ?skip=1 (an exclusion with a query, which they cannot: it goes in when the
# document commits). Once /ext-styles (not a ?phase= page) has loaded, its frame included, the top
# frame's content.js asks the background, as uBlock Origin Lite's content scripts ask for their
# cosmetic CSS, and the background inserts into that tab: #inserted-user at the user level,
# #inserted-author at the author level, all-frames.css into every frame, #removed's CSS inserted
# and removed again, and CSS for frame 1 alone, which the browser refuses; each step goes to
# /ext-styles/report?ext=.
STYLE_RULE = ".wbstyles, #{} {{ color: {} !important; }}"
STYLES_EXTENSION = {
    "manifest.json": json.dumps({
        "manifest_version": 3,
        "name": "WB Styles Extension",
        "version": "1.0",
        "description": "insertCSS, removeCSS and content-script CSS where the page cannot read or drop them",
        "background": {"service_worker": "background.js"},
        "permissions": ["scripting", "tabs"],
        "host_permissions": ["<all_urls>"],
        "content_scripts": [
            {"matches": ["http://*/ext-styles*"], "css": ["content.css"], "all_frames": True},
            {"matches": ["http://*/ext-styles*"], "exclude_matches": ["http://*/ext-styles?skip=1*"],
             "css": ["commit.css"]},
            {"matches": ["http://*/ext-styles*"], "js": ["content.js"], "run_at": "document_end"},
        ],
    }),
    "content.css": STYLE_RULE.format("content-css", "rgb(13, 14, 15)"),
    "commit.css": STYLE_RULE.format("commit-css", "rgb(16, 17, 18)"),
    "all-frames.css": STYLE_RULE.format("all-frames", "rgb(10, 11, 12)"),
    "content.js": """
if (location.search.indexOf('phase=') < 0) {
  addEventListener('load', function () { chrome.runtime.sendMessage({ kind: 'styles' }); });
}
""",
    "background.js": """
var USER = %s, AUTHOR = %s, REMOVED = %s, FRAME = %s;
chrome.runtime.onMessage.addListener(function (message, sender) {
  if (!message || message.kind !== 'styles' || !sender.tab) { return; }
  var tabId = sender.tab.id;
  var report = function (what) { fetch(new URL('/ext-styles/report?ext=' + encodeURIComponent(what), sender.url)).catch(function () {}); };
  var top = { tabId: tabId };
  chrome.scripting.insertCSS({ target: top, css: USER, origin: 'USER' })
    .then(function () { return chrome.scripting.insertCSS({ target: top, css: AUTHOR }); })
    .then(function () { return chrome.scripting.insertCSS({ target: { tabId: tabId, allFrames: true }, files: ['all-frames.css'] }); })
    .then(function () { return chrome.scripting.insertCSS({ target: top, css: REMOVED }); })
    .then(function () { return chrome.scripting.removeCSS({ target: top, css: REMOVED }); })
    .then(function () { report('inserted'); })
    .catch(function (e) { report('failed-' + e.message); })
    .then(function () { return chrome.scripting.insertCSS({ target: { tabId: tabId, frameIds: [1] }, css: FRAME }); })
    .then(function () { report('subframe-inserted'); }, function (e) { report('subframe-refused-' + e.message); });
});
""" % tuple(json.dumps(STYLE_RULE.format(name, colour)) for name, colour in [
        ("inserted-user", "rgb(1, 2, 3)"), ("inserted-author", "rgb(4, 5, 6)"), ("removed", "rgb(7, 8, 9)"),
        ("frame-only", "rgb(19, 20, 21)")]),
}

# What /ext-styles reports, each element's colour by name (the frame's with a `frame` prefix).
EXT_STYLES_BOXES = ["inserted-user", "inserted-author", "removed", "all-frames", "content-css", "commit-css",
                    "frame-only"]


@route("/ext-styles/frame")
def ext_styles_frame(handler, query):
    return page(
        "Extension styles frame",
        "<style>.box { color: rgb(0, 0, 0); }</style>"
        + "".join(f"<p id={name} class=box>{name}</p>" for name in EXT_STYLES_BOXES))


@route("/ext-styles")
def ext_styles(handler, query):
    # Works against an extension's CSS (docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md):
    # looks for the WB Styles Extension's rules (they all name `.wbstyles`) in every style sheet,
    # adopted sheet and style element of the page and of its same-origin frame, and reports each
    # box's colour to /ext-styles/report (GET /ext-styles/state lists the reports, ?reset=1 empties
    # it): `phase=first` after 2.5 s, then `phase=inserted` once the inserted CSS shows. With
    # ?undo=1 it then removes every style element, empties adoptedStyleSheets, sets its own
    # `color: red !important` on #inserted-user, and reports `phase=undone`. With ?next=1 it goes on
    # to ?skip=1&phase=2 (a new document, which reports `phase=next`), which goes back
    # (`phase=back`, with `persisted` from pageshow).
    flags = {key: query.get(key, [""])[0] == "1" for key in ["undo", "next"]}
    phase2 = query.get("phase", [""])[0] == "2"
    boxes = "".join(f"<p id={name} class=box>{name}</p>" for name in EXT_STYLES_BOXES)
    return page(
        "Extension styles",
        "<style>.box { color: rgb(0, 0, 0); }</style>"
        '<p><a href="/extension/styles.crx">Install WB Styles Extension (.crx)</a></p>'
        + boxes
        + '<iframe id=frame src="/ext-styles/frame" style="width:90%;height:200px"></iframe>'
        "<script>"
        f"var NAMES = {json.dumps(EXT_STYLES_BOXES)}, FLAGS = {json.dumps(flags)}, PHASE2 = {json.dumps(phase2)};"
        "var persisted = 'no';"
        "addEventListener('pageshow', function (e) { if (e.persisted) { persisted = 'yes'; send('back'); } });"
        "function docs() { var list = [document];"
        " try { var d = document.getElementById('frame').contentDocument; if (d) { list.push(d); } } catch (e) {}"
        " return list; }"
        "function leaks() { var count = 0, adopted = 0;"
        " docs().forEach(function (d) {"
        "  var scan = function (sheet) { try { Array.prototype.forEach.call(sheet.cssRules, function (r) {"
        "   if (r.cssText.indexOf('wbstyles') >= 0) { count++; } }); } catch (e) {} };"
        "  Array.prototype.forEach.call(d.styleSheets, scan);"
        "  (d.adoptedStyleSheets || []).forEach(function (s) { adopted++; scan(s); });"
        "  Array.prototype.forEach.call(d.querySelectorAll('style'), function (s) {"
        "   if (s.textContent.indexOf('wbstyles') >= 0) { count++; } }); });"
        " return { leak: count, adopted: adopted }; }"
        "function look() { var out = {}; var list = docs();"
        " NAMES.forEach(function (name) { out[name] = getComputedStyle(document.getElementById(name)).color;"
        "  if (list[1] && list[1].getElementById(name)) { out['frame-' + name] = getComputedStyle(list[1].getElementById(name)).color; } });"
        " var l = leaks(); out.leak = l.leak; out.adopted = l.adopted; return out; }"
        "function send(phase) { var r = look(); r.phase = phase; r.persisted = persisted;"
        " var q = Object.keys(r).map(function (k) { return encodeURIComponent(k) + '=' + encodeURIComponent(r[k]); }).join('&');"
        " document.title = phase + ' leak=' + r.leak; return fetch('/ext-styles/report?' + q); }"
        "function undo() { docs().forEach(function (d) {"
        "  Array.prototype.forEach.call(d.querySelectorAll('style'), function (s) { s.remove(); });"
        "  try { d.adoptedStyleSheets = []; } catch (e) {} });"
        " document.getElementById('inserted-user').style.setProperty('color', 'red', 'important'); }"
        "addEventListener('load', function () {"
        " if (PHASE2) { setTimeout(function () { send('next').then(function () { history.back(); }); }, 2500); return; }"
        " setTimeout(function () { send('first'); }, 2500);"
        " var waited = setInterval(function () {"
        "  var r = look(); if (r['inserted-user'] !== 'rgb(1, 2, 3)' || r['all-frames'] !== 'rgb(10, 11, 12)') { return; }"
        "  clearInterval(waited);"
        "  setTimeout(function () { send('inserted').then(function () {"
        "   if (!FLAGS.undo) { return; } undo();"
        "   setTimeout(function () { send('undone').then(function () {"
        "    if (FLAGS.next) { location.href = '/ext-styles?skip=1&phase=2'; } }); }, 500); }); }, 1500);"
        " }, 300); });"
        "</script>",
    )


def perms_extension(port):
    """The WB Permissions Extension (ExtensionPermissionsTests): it tries what its permissions do not
    give it and reports each try to /ext-perms/report, which /test-state lists under "ext-perms".
    Its host permission is 127.0.0.1 only; localhost (the same server) is optional and never
    granted in the test. Made per request, so its code knows the server's port."""
    base, other = f"http://127.0.0.1:{port}", f"http://localhost:{port}"
    return {
        "manifest.json": json.dumps({
            "manifest_version": 3,
            "name": "WB Permissions Extension",
            "version": "1.0",
            "description": "Tries what its permissions do not give it",
            "background": {"service_worker": "background.js"},
            "permissions": ["scripting", "webNavigation"],
            "host_permissions": ["http://127.0.0.1/*"],
            "optional_host_permissions": ["http://localhost/*"],
            "optional_permissions": ["tabs"],
        }),
        "registered.js": "fetch('/ext-perms/report?what=registered-ran-' + location.hostname);",
        "background.js": f"""
var BASE = '{base}', OTHER = '{other}';
var report = function (what) {{ fetch(BASE + '/ext-perms/report?what=' + encodeURIComponent(what)).catch(function () {{}}); }};
var probe = function (round) {{
  chrome.tabs.query({{}}).then(function (tabs) {{
    // A tab's address and title need the tabs permission or a host permission for it.
    tabs.forEach(function (t) {{ report('query-' + (t.url || 'no-url') + '-' + (t.title ? 'title' : 'no-title')); }});
    if (tabs.length === 0) {{
      // Private tabs: with only a private tab open, the active tab is that one.
      chrome.tabs.update({{ url: BASE + '/ext-perms/page?kind=moved-active' }}).then(function () {{ report('moved-active'); }}, function () {{}});
    }}
  }});
  for (var id = 1; id <= 12; id++) (function (id) {{
    chrome.tabs.get(id).then(function () {{}}, function () {{
      // Private tabs: a tab it may not see (a private one, or none) it must not reach either.
      chrome.webNavigation.getFrame({{ tabId: id, frameId: 0 }}).then(function (f) {{ if (f && f.url) {{ report('frame-' + f.url); }} }});
      chrome.tabs.reload(id).then(function () {{ report('reloaded-' + id); }}, function () {{}});
      chrome.tabs.update(id, {{ url: BASE + '/ext-perms/page?kind=moved-by-id' }}).then(function () {{ report('updated-' + id); }}, function () {{}});
      chrome.tabs.sendMessage(id, 'hi').then(function () {{ report('messaged-' + id); }}, function () {{}});
    }});
  }})(id);
  report('probed-' + round);
}};
chrome.runtime.onInstalled.addListener(function () {{
  // Host permissions: a script registered for every site may run only where the host permissions reach.
  chrome.scripting.registerContentScripts([{{ id: 'everywhere', matches: ['<all_urls>'], js: ['registered.js'],
    runAt: 'document_end' }}]).then(function () {{
    report('registered');
    // A normal tab on localhost, which only the optional permission names, then one on 127.0.0.1
    // (tabs.create allows one tab every 5 s); then the probes.
    chrome.tabs.create({{ url: OTHER + '/ext-perms/page?kind=normal' }});
    setTimeout(function () {{ chrome.tabs.create({{ url: BASE + '/ext-perms/page?kind=control' }}); }}, 6000);
    setTimeout(function () {{ probe(0); }}, 10000);
    setTimeout(function () {{ probe(1); }}, 14000);
  }}, function () {{ report('register-failed'); }});
  // Host permissions: an optional host permission nobody granted.
  chrome.permissions.contains({{ origins: ['http://localhost/*'] }}).then(function (yes) {{ report('contains-optional-' + yes); }});
  chrome.permissions.getAll().then(function (all) {{ report('getall-' + all.origins.join(' ')); }});
  // Redirects: an allowed address that redirects to one outside the host permissions.
  fetch(BASE + '/ext-perms/redirect').then(function (r) {{ return r.text(); }})
    .then(function (text) {{ report('redirect-read-' + text); }}, function () {{ report('redirect-refused'); }});
}});
// The next launch (a private tab): the background starts by itself, having no content scripts.
chrome.runtime.onStartup.addListener(function () {{
  setTimeout(function () {{ probe(0); }}, 1000);
  setTimeout(function () {{ probe(1); }}, 5000);
}});
""",
    }


def quiet_extension(port):
    """The WB Quiet Extension (ExtensionPermissionsTests, ExtensionMemoryUITests): it asks for storage
    and the test server's host only, and reports to /ext-perms/report what it can read of the other
    tabs without the webNavigation permission, and what storage.session held when it started, which
    it then sets."""
    base = f"http://127.0.0.1:{port}"
    return {
        "manifest.json": json.dumps({
            "manifest_version": 3,
            "name": "WB Quiet Extension",
            "version": "1.0",
            "description": "Asks for storage only, and tries to read the tabs",
            "background": {"service_worker": "background.js"},
            "permissions": ["storage"],
            "host_permissions": ["http://127.0.0.1/*"],
        }),
        "background.js": f"""
var BASE = '{base}';
var report = function (what) {{ fetch(BASE + '/ext-perms/report?what=' + encodeURIComponent(what)).catch(function () {{}}); }};
var probe = function (round) {{
  for (var id = 1; id <= 12; id++) {{
    ['getFrame', 'getAllFrames'].forEach(function (name) {{
      chrome.webNavigation[name]({{ tabId: id, frameId: 0 }}).then(function (found) {{
        [].concat(found || []).forEach(function (f) {{ report('quiet-' + name + '-' + f.url); }});
      }}, function () {{ report('quiet-' + name + '-refused'); }});
    }});
  }}
  report('quiet-probed-' + round);
}};
setTimeout(function () {{ probe(0); }}, 2000);
setTimeout(function () {{ probe(1); }}, 8000);
chrome.storage.session.get('kept').then(function (held) {{
  report('quiet-session-' + (held.kept || 'empty'));
  return chrome.storage.session.set({{ kept: 'full' }});
}}).then(function () {{ report('quiet-session-set'); }});
""",
    }


def store_extension(port):
    """The WB Store Extension (ExtensionMemoryUITests): its content script, on /ext-store pages only,
    wakes the background with a message, stores the page's ?value= and reports what it hears back;
    the background reports every storage.onChanged it gets."""
    base = f"http://127.0.0.1:{port}"
    report = (
        "var report = function (what) { return fetch('" + base + "/ext-perms/report?what=' + encodeURIComponent(what))"
        ".catch(function () {}); };\n"
    )
    heard = """
chrome.storage.onChanged.addListener(function (changes, area) {
  Object.keys(changes).forEach(function (key) {
    report('store-' + WHERE + '-heard-' + area + '-' + changes[key].newValue);
  });
});
"""
    return {
        "manifest.json": json.dumps({
            "manifest_version": 3,
            "name": "WB Store Extension",
            "version": "1.0",
            "description": "Stores a page's value and reports who hears of it",
            "background": {"service_worker": "background.js"},
            "permissions": ["storage"],
            "host_permissions": ["http://127.0.0.1/*"],
            "content_scripts": [{"matches": ["http://127.0.0.1/ext-store*"], "js": ["content.js"]}],
        }),
        "background.js": "var WHERE = 'background';\n" + report + heard + """
chrome.runtime.onMessage.addListener(function (message, sender, answer) { answer('awake'); });
""",
        "content.js": "var WHERE = 'tab';\n" + report + heard + """
var value = new URLSearchParams(location.search).get('value') || 'none';
chrome.runtime.sendMessage('wake').then(function () {
  return chrome.storage.local.set({ local: value + '-l' });
}).then(function () {
  return chrome.storage.session.set({ session: value + '-s' });
}).then(function () { setTimeout(function () { report('store-done-' + value); }, 1500); });
""",
    }


def zipped_extension(files):
    import io
    import struct
    import zipfile
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, text in files.items():
            archive.writestr(name, text)
    return b"Cr24" + struct.pack("<II", 3, 0) + buffer.getvalue()


@route("/ext-scripting")
def scripting_page(handler, query):
    return page(
        "Extension scripting",
        "<p id=ext-box style='border:4px solid #c00; padding:16px'>No extension ran here.</p>"
        "<script>window.pageSecret = 'page';</script>"
        '<p><a href="/extension/scripting.crx">Install WB Scripting Extension (.crx)</a> '
        '<a href="/extension/tabs.crx">Install WB Tabs Extension (.crx)</a></p>'
        "<p>Expect after installing WB Scripting and loading this page: the box says the registered script ran; "
        "the log shows <code>ext=scripting-registered-ran</code>, <code>scripting-exec-func-5-frame-0</code>, "
        "<code>scripting-exec-file-Extension%20scripting</code>, <code>scripting-exec-promise-later</code>, "
        "<code>scripting-exec-main-string</code>, <code>scripting-exec-isolated-undefined</code>, "
        "<code>scripting-exec-missing-Could%20not%20load%20file…</code>, "
        "<code>scripting-css-inserted-rgb(1%2C%202%2C%203)</code>, a <code>scripting-css-removed-</code> line with "
        "another colour, <code>scripting-registered-reg:document_end</code>, "
        "<code>scripting-permission-notifications-true</code> and "
        "<code>scripting-permission-history-Only%20permissions…</code>. This Site lists Mark This Page, A Checkbox "
        "and Toolbar Button under WB Scripting Extension (never Only for Links); Mark This Page logs "
        "<code>scripting-menu-mark-checked-undefined-page-true</code> and shows a toast, A Checkbox "
        "<code>…-checked-true…</code>, Toolbar Button <code>scripting-action-clicked</code> and the box text changes. "
        "WB Tabs, installed with this page open: <code>ext=tabs-existing-Extension%20scripting</code>; on each load "
        "<code>tabs-file-%2Fext-scripting</code>, <code>tabs-css-rgb(4%2C%205%2C%206)</code> and "
        "<code>tabs-no-tab-No%20tab%20with%20id%3A%2099999.</code></p>",
    )


@route("/ext-extras")
def extras_page(handler, query):
    scripts = "".join(
        f'<script src="/ext-extras/{name}.js"></script>'
        for name in ["blocked", "allow-test", "redirect-me", "redirect-ext", "dynamic-blocked"]
    )
    return page(
        "Extension extras",
        "<p id=ext-box style='border:4px solid #c00; padding:16px'>No extension ran here.</p>"
        '<p><a href="/extension/extras.crx">Install WB Extras Extension (.crx)</a></p>'
        + scripts
        + "<p>Expect after installing and loading twice: the box says the option; the log shows "
        "<code>ext=extras-port-pong</code>, <code>ext=extras-port-closing</code>, "
        "<code>ext=extras-port-disconnected</code>, <code>ext=extras-tabs-connect-from-bg</code>, "
        "<code>ext=extras-background-got-tab-port-1</code>, <code>ext=extras-js-allow-test-ran</code>, "
        "and after a reload <code>ext=extras-background-saw-disconnect-stay</code>; never "
        "<code>extras-js-blocked-ran</code>, nor from the second load <code>extras-js-dynamic-blocked-ran</code>. "
        "Its redirect and header rules are not supported: <code>extras-js-redirect-me-ran</code>, "
        "<code>extras-js-redirect-ext-ran</code> and <code>extras-headers-none</code> show, and the diagnostics log "
        "reads \"3 network rules not supported here\". "
        "Settings &gt; Extensions &gt; Options, Select on the button: <code>ext=extras-options-sendmessage-ack-dynamic-1</code>, "
        "and the next load reads <code>ext=extras-option-saved1</code>. Popup: <code>ext=extras-popup-tab-N</code>.</p>",
    )


@route("/extension")
def extension_page(handler, query):
    body = (
        "<p id=ext-box style='border:4px solid #c00; padding:16px'>No extension ran here.</p>"
        "<script>window.pageSecret = 'page';</script>"
    )
    if query.get("frame", [""])[0] == "1":
        return page("Extension frame", body)
    return page(
        "Extension",
        body
        + '<p><a href="/extension/sample.crx">Install WB Sample Extension (.crx)</a> '
        "(or type <code>/extension/sample.zip</code> in Settings &gt; Extensions)</p>"
        '<iframe src="/extension?frame=1" style="width:90%; height:240px"></iframe>'
        "<p>Expect after installing and reloading: the box turns green with a greeting and a green dot "
        "appears; the log shows <code>ext=top-content-ran</code>, <code>ext=top-world-isolated</code>, "
        "<code>ext=top-i18n-Hello%20TV</code>, <code>ext=top-webrequest-no-error</code> (its listener is "
        "accepted and never called), <code>ext=top-runs-N</code>, <code>ext=top-pong-N-tab-true</code>, "
        "<code>ext=top-got-tab-message-frame0</code>, <code>ext=background-got-thanks</code>, "
        "<code>ext=top-resource-loaded</code>, and the same for <code>frame-</code>.</p>",
    )


def png(size, rgb, inset_rgb=(255, 255, 255)):
    """A square PNG of `size` pixels in `rgb` with a lighter square in the middle, so a scaled or
    cropped icon is easy to tell on screen. Standard library only."""
    import struct
    import zlib

    lo, hi = size // 3, size - size // 3
    rows = b""
    for y in range(size):
        row = bytearray(b"\x00")
        for x in range(size):
            row += bytes(inset_rgb if lo <= x < hi and lo <= y < hi else rgb)
        rows += bytes(row)

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


# The /manifest page's icons: name -> (size, colour). The 512 one is what the favourite should show.
ICONS = {
    "any-512.png": (512, (10, 92, 54)),
    "maskable-192.png": (192, (200, 30, 30)),
    "small-48.png": (48, (30, 30, 200)),
    "touch-180.png": (180, (230, 140, 0)),
}

MANIFEST = {
    "name": "WB Manifest Test Application",
    "short_name": "WB Test",
    "start_url": "/manifest",
    "display": "standalone",
    "theme_color": "#0a5c36",
    "background_color": "#ffffff",
    "icons": [
        {"src": "/icons/small-48.png", "sizes": "48x48", "type": "image/png"},
        {"src": "/icons/maskable-192.png", "sizes": "192x192", "type": "image/png", "purpose": "maskable"},
        {"src": "/icons/any.svg", "sizes": "any", "type": "image/svg+xml"},
        {"src": "/icons/any-512.png", "sizes": "512x512", "type": "image/png", "purpose": "any"},
    ],
}


@route("/theme-color")
def theme_color(handler, query):
    # <meta name="theme-color"> for the menu's header. ?c= the colour (default a dark green),
    # ?late=1 adds it two seconds after the load, ?bg= the page's own background instead.
    color = html.escape(query.get("c", ["#0a5c36"])[0])
    background = html.escape(query.get("bg", ["#ffffff"])[0])
    late = query.get("late", [""])[0] == "1"
    meta = "" if late else f'<meta name="theme-color" content="{color}">'
    script = (
        "<script>setTimeout(function() { var m = document.createElement('meta'); m.name = 'theme-color';"
        f" m.content = '{color}'; document.head.appendChild(m); fetch('/beacon?theme=late'); }}, 2000);</script>"
        if late
        else ""
    )
    return page("Theme colour", "").replace(
        "<style>", meta + "<style>body { background: " + background + " !important; }"
    ).replace("</h1>", f"</h1><p>theme-color {color}, background {background}</p>{script}")


@route("/manifest")
def manifest_page(handler, query):
    # A page with a web app manifest and an apple-touch-icon. The favourite made from it should
    # show the manifest's 512-pixel green icon ("any"), named "WB Test", on dark green.
    head = '<link rel="manifest" href="/manifest.webmanifest"><link rel="apple-touch-icon" href="/icons/touch-180.png">'
    return page("Manifest test page", "<p>Add this page to Favorites, then open the start page.</p>").replace(
        "<style>", head + "<style>"
    )


@route("/strict")
def strict(handler, query):
    # Reports what a page can reach; Strict Security (lockdown) should make most of them false.
    return page(
        "Strict security probe",
        "<p id=out></p><script>"
        "var c = document.createElement('canvas'), r = {"
        " wasm: typeof WebAssembly !== 'undefined',"
        " webgl: !!(c.getContext && (c.getContext('webgl') || c.getContext('experimental-webgl'))),"
        " audio: typeof AudioContext !== 'undefined' || typeof webkitAudioContext !== 'undefined',"
        " filereader: typeof FileReader !== 'undefined',"
        " speech: typeof speechSynthesis !== 'undefined',"
        " gamepad: typeof navigator.getGamepads === 'function' };"
        "document.getElementById('out').textContent = JSON.stringify(r);"
        "fetch('/beacon?strict=' + encodeURIComponent(JSON.stringify(r)));</script>",
    )


@route("/referrer")
def referrer(handler, query):
    # Each request below is logged with the Referer the browser sent. Default sends the full
    # address (with its query); Origin Only the origin; None an empty one. ?go=1 follows the
    # link by script after 1.5 s, so the next page's request shows what a navigation sends.
    go = "setTimeout(function() { document.getElementById('next').click(); }, 1500);" if query.get("go") else ""
    return page(
        "Referrer probe",
        '<img src="/beacon?ref=img" width=1 height=1>'
        "<script>fetch('/beacon?ref=fetch&doc=' + encodeURIComponent(document.referrer));" + go + "</script>"
        '<p><a id=next href="/referrer-next">Next page</a> (its request is logged too)</p>',
    )


@route("/referrer-next")
def referrer_next(handler, query):
    return page(
        "Referrer next",
        "<p>Look at the referer of this page's request in the server log.</p>"
        "<script>fetch('/beacon?ref=next&doc=' + encodeURIComponent(document.referrer));</script>",
    )


@route("/cookie-probe")
def cookie_probe(handler, query):
    # The response sets wbprobe=1; the page writes wbjs=1 and reports what document.cookie holds.
    # With Block All Cookies both stay out, and the next request carries no Cookie header.
    return page(
        "Cookie probe",
        "<p id=out></p><script>document.cookie = 'wbjs=1; path=/';"
        "document.getElementById('out').textContent = 'document.cookie: ' + document.cookie;"
        "fetch('/beacon?cookies=' + encodeURIComponent(document.cookie || 'none'));</script>",
    )


# What pages and sign-ins reported, for UI tests that cannot see the page while something covers it:
# GET /test-state returns it as JSON, /test-state?reset=1 empties it.
STATE = {}


TRUSTED_CLICK_SCRIPT = """
var where = WHERE, n = 0, seen = [], ptype = '';
function report(q) { fetch('/trusted-click/report?where=' + where + '&' + q); }
function nativeOpen(url) {
  // A same-origin about:blank frame's window.open, as before 2026-11-21, when the browser's start
  // script replaced the main frame's. WebKit now asks the browser for every window, so a `popup`
  // entry means the browser's own pop-up rule let it through.
  if (where !== 'main') { return window.open(url); }
  var helper = document.getElementById('opener');
  return helper.contentWindow.open(url);
}
var btn = document.getElementById('target');
['touchstart', 'touchend', 'pointerdown', 'mousedown', 'mouseup', 'click'].forEach(function(type) {
  btn.addEventListener(type, function(e) {
    seen.push(type + ':' + (e.isTrusted ? 'T' : 'f'));
    if (type === 'pointerdown') { ptype = e.pointerType; }
  }, true);
});
btn.addEventListener('click', function(e) {
  n += 1;
  var ua = navigator.userActivation, active = ua ? ua.isActive : 'none';
  var opened = 'skip';
  if (OPEN) {
    try {
      var url = location.protocol + '//' + location.host + '/trusted-click/popup?where=' + where + '&n=' + n;
      opened = nativeOpen(url) ? 'window' : 'null';
    } catch (err) { opened = 'threw'; }
  }
  var q = 'n=' + n + '&trusted=' + e.isTrusted + '&active=' + active + '&open=' + opened + '&ptype=' + ptype +
    '&detail=' + e.detail + '&sy=' + Math.round(scrollY) + '&x=' + Math.round(e.clientX) + '&y=' + Math.round(e.clientY) +
    '&events=' + encodeURIComponent(seen.join(','));
  seen = []; ptype = '';
  btn.textContent = where + ' #' + n + ': trusted ' + e.isTrusted + ', active ' + active;
  if (FULLSCREEN && document.documentElement.requestFullscreen) {
    document.documentElement.requestFullscreen().then(function() {
      report(q + '&fs=ok'); setTimeout(function() { document.exitFullscreen(); }, 500);
    }, function(err) { report(q + '&fs=' + encodeURIComponent(err.name)); });
  } else {
    report(q);
  }
});
"""


def trusted_click_script(where, query):
    return (
        TRUSTED_CLICK_SCRIPT.replace("WHERE", json.dumps(where))
        .replace("OPEN", "true" if query.get("open", ["1"])[0] == "1" else "false")
        .replace("FULLSCREEN", "true" if query.get("fs", ["0"])[0] == "1" else "false")
    )


@route("/trusted-click")
def trusted_click(handler, query):
    # Does a click count as the user's? A button in the page and one in a frame from the server's
    # other name (another origin) each report what WebKit made of the click: isTrusted of every
    # event it saw, navigator.userActivation.isActive in the click handler, and whether a window
    # opened (WebKit asks the browser for every window and the browser's pop-up rule lets one
    # through after its click; the window then loads /trusted-click/popup). ?fs=1 also asks the main frame for full screen;
    # ?open=0 skips the window; ?tall=1 makes the page 3000 px tall and scrolls it down 400 px
    # after the load (the buttons stay put), for clicks on a scrolled page; ?center=1 puts the page's
    # button where the pointer starts and leaves the frame out, for a UI test that only presses
    # Select. GET /trusted-click/state returns what arrived, ?reset=1 empties it.
    port = handler.server.server_port
    tall = query.get("tall", ["0"])[0] == "1"
    center = query.get("center", ["0"])[0] == "1"
    frame = f"//{other_host(handler)}:{port}/trusted-click-frame?" + "&".join(
        f"{key}={html.escape(value[0])}" for key, value in query.items() if key in ("open",))
    return (
        "<!doctype html><html><head><meta charset=utf-8><title>Trusted click</title><style>"
        "body{font:28px -apple-system,sans-serif;margin:0;background:#fff}"
        "#target{position:fixed;left:160px;top:240px;width:640px;height:420px;font-size:34px;background:#dde}"
        "iframe#frame{position:fixed;left:980px;top:240px;width:780px;height:420px;border:6px solid #888}"
        "p{position:fixed;left:160px;top:720px;width:1600px}"
        + ("body{height:3000px}" if tall else "")
        + (
            "#target{left:50%;top:50%;transform:translate(-50%,-50%)}iframe#frame{display:none}"
            if center else "")
        + "</style></head><body>"
        "<h1 style='margin:60px 160px'>Trusted click</h1>"
        "<button id=target>Main frame button</button>"
        f'<iframe id=frame src="{frame}"></iframe>'
        '<iframe id=opener src="about:blank" style="display:none"></iframe>'
        "<p>Each click reports isTrusted, user activation and whether a window opened to the server "
        "(<code>/trusted-click/state</code>). The browser's script click reports trusted false; with "
        "Trusted Clicks on, trusted true.</p>"
        f"<script>{trusted_click_script('main', query)}"
        + ("addEventListener('load', function() { setTimeout(function() { scrollTo(0, 400); }, 300); });" if tall else "")
        + "</script></body></html>"
    )


@route("/trusted-select")
def trusted_select(handler, query):
    # Does a choice in a <select> count as the user's? Like AdGuard Popup Blocker's notice before 2.5.120, the
    # page's change handler acts only on a trusted event. The select sits where the pointer
    # starts; each change reports to /trusted-click/state (`kind=report`, `what=select`) with
    # isTrusted, the value, user activation and whether the handler acted. ?open=1 also asks for
    # a window from the handler, as the notice's "Show" does (`open=window|null`, and the window
    # loads /trusted-click/popup).
    open_window = "true" if query.get("open", ["0"])[0] == "1" else "false"
    return page(
        "Trusted select",
        "<select id=target style='position:fixed;left:50%;top:50%;transform:translate(-50%,-50%);"
        "font-size:40px;padding:20px'>"
        "<option value=none disabled selected>Choose</option><option value=first>First</option>"
        "<option value=second>Second</option></select>"
        "<p>The change handler ignores an untrusted event, as AdGuard Popup Blocker's notice did before 2.5.120. "
        "Each change reports to <code>/trusted-click/state</code>.</p>"
        "<script>var target = document.getElementById('target');"
        "target.addEventListener('change', function (e) {"
        "  var ua = navigator.userActivation, active = ua ? ua.isActive : 'none', opened = 'skip';"
        f"  if (e.isTrusted && {open_window}) {{"
        "    try { opened = window.open('/trusted-click/popup?where=select') ? 'window' : 'null'; }"
        "    catch (err) { opened = 'threw'; } }"
        "  fetch('/trusted-click/report?what=select&trusted=' + e.isTrusted + '&value=' + target.value +"
        "    '&active=' + active + '&acted=' + (e.isTrusted ? 1 : 0) + '&open=' + opened);"
        "});</script>",
    )


@route("/trusted-click-frame")
def trusted_click_frame(handler, query):
    return (
        "<!doctype html><html><head><meta charset=utf-8><style>body{margin:0;font:28px sans-serif}"
        "#target{width:100%;height:100vh;font-size:34px;background:#ede}</style></head><body>"
        "<button id=target>Cross-origin frame button</button>"
        f"<script>{trusted_click_script('frame', query)}</script></body></html>"
    )


AGENT_SCRIPT = """
(function() {
  var where = WHERE;
  function media(q) { return matchMedia(q).matches ? '1' : '0'; }
  var seen = {
    where: where, ua: navigator.userAgent, platform: navigator.platform,
    touch: String(navigator.maxTouchPoints), appVersion: navigator.appVersion, vendor: navigator.vendor,
    uad: 'userAgentData' in navigator ? 'present' : 'absent', ontouch: 'ontouchstart' in window ? '1' : '0',
    coarse: media('(pointer: coarse)'), hover: media('(hover: hover)')
  };
  var query = Object.keys(seen).map(function(k) { return k + '=' + encodeURIComponent(seen[k]); }).join('&');
  fetch('/agent/report?' + query);
  var out = document.getElementById('out');
  if (out) { out.textContent = Object.keys(seen).map(function(k) { return k + ': ' + seen[k]; }).join('\\n'); }
})();
"""


def agent_headers(handler):
    """The User-Agent a request carried, and every Client Hints header (Sec-CH-UA...) on it."""
    hints = {k.lower(): v for k, v in handler.headers.items() if k.lower().startswith("sec-ch-")}
    return {"header": handler.headers.get("User-Agent") or "", "hints": json.dumps(hints, sort_keys=True)}


@route("/agent")
def agent(handler, query):
    # What the browser says it is (docs/engine.md, User agent). The page and a frame from the
    # server's other name (another origin) each report navigator.userAgent, platform,
    # maxTouchPoints, appVersion, vendor, whether navigator.userAgentData exists (Safari has none),
    # and the pointer media queries; the report request carries the User-Agent header and any
    # Client Hints, which the page's Accept-CH asks for (Safari sends none). The document request's
    # own headers are kept too (where=document). GET /agent/state returns what arrived, ?reset=1
    # empties it. BrowserUITests' UserAgentTests read it.
    STATE.setdefault("agent", []).append({"where": "document", **agent_headers(handler)})
    port = handler.server.server_port
    return (
        "<!doctype html><html><head><meta charset=utf-8><title>User agent</title><style>"
        "body{font:26px -apple-system,sans-serif;margin:60px 160px;background:#fff}"
        "pre{white-space:pre-wrap;font-size:22px}iframe{width:1500px;height:330px;border:4px solid #888}"
        "</style></head><body><h1>User agent</h1><pre id=out></pre>"
        f'<iframe src="//{other_host(handler)}:{port}/agent-frame"></iframe>'
        f"<script>{AGENT_SCRIPT.replace('WHERE', json.dumps('main'))}</script></body></html>"
    )


LANGUAGES_SCRIPT = """
var where = WHERE, scope = typeof document === 'undefined' ? 'worker' : where;
var nav = (navigator.language || '') + '|' + (navigator.languages || []).join(',');
fetch('/languages/report?where=' + scope + '&nav=' + encodeURIComponent(nav));
"""


def languages_record(handler, kind):
    STATE.setdefault("languages", {})[kind] = handler.headers.get("Accept-Language") or "(none)"


@route("/languages")
def languages(handler, query):
    # Which languages the browser tells sites (docs/research/2026-11-16-language-settings.md).
    # Every request on this page keeps its Accept-Language in /test-state's "languages": the page
    # (main), a frame from the server's other name (frame), an image (image), the page's report
    # fetch (fetch) and a worker's (worker-fetch); each scope's navigator.language and
    # navigator.languages arrive as nav-main, nav-frame and nav-worker ("language|list"). The page
    # shows what the server has after a second. /test-state?reset=1 empties it.
    STATE["languages"] = {}
    languages_record(handler, "main")
    port = handler.server.server_port
    script = LANGUAGES_SCRIPT.replace("WHERE", json.dumps("main"))
    return page(
        "Languages",
        f"<p>Accept-Language: <code id=main>{html.escape(STATE['languages']['main'])}</code></p>"
        "<p>navigator: <code id=nav></code></p><pre id=out></pre>"
        '<img src="/languages/pixel.gif" width=1 height=1 alt="">'
        f'<iframe src="//{other_host(handler)}:{port}/languages/frame" style="width:1200px;height:120px"></iframe>'
        f"<script>{script}"
        "document.getElementById('nav').textContent = nav;"
        "new Worker('/languages/worker.js');"
        "setTimeout(function() { fetch('/languages/state').then(function(r) { return r.json(); })"
        ".then(function(s) { document.getElementById('out').textContent = JSON.stringify(s, null, 1); }); }, 1500);"
        "</script>",
    )


@route("/languages/frame")
def languages_frame(handler, query):
    languages_record(handler, "frame")
    return (
        "<!doctype html><html><head><meta charset=utf-8></head><body style='font:20px sans-serif'>"
        f"Frame from another origin: <code>{html.escape(STATE['languages']['frame'])}</code>"
        f"<script>{LANGUAGES_SCRIPT.replace('WHERE', json.dumps('frame'))}</script></body></html>"
    )


@route("/agent-frame")
def agent_frame(handler, query):
    return (
        "<!doctype html><html><head><meta charset=utf-8><style>body{margin:8px;font:20px sans-serif}"
        "pre{white-space:pre-wrap}</style></head><body><b>Frame from another origin</b><pre id=out></pre>"
        f"<script>{AGENT_SCRIPT.replace('WHERE', json.dumps('frame'))}</script></body></html>"
    )


HOVER_SCRIPT = """
var where = WHERE, log = {}, last = '';
function mark(name, e) {
  var entry = log[name] || (log[name] = {});
  entry[e.type] = (entry[e.type] || '') + (e.isTrusted ? 'T' : 'f');
  if (entry[e.type].length > 6) { entry[e.type] = entry[e.type].slice(-6); }
}
function watch(name, el) {
  ['pointerover', 'pointerenter', 'mouseover', 'mouseenter', 'pointermove', 'mousemove',
   'pointerout', 'pointerleave', 'mouseout', 'mouseleave'].forEach(function(type) {
    el.addEventListener(type, function(e) { if (e.target === el || !/enter|leave/.test(type)) { mark(name, e); } }, true);
  });
}
function shown(id) {
  var el = document.getElementById(id);
  if (!el) { return 0; }
  var st = getComputedStyle(el);
  return st.display !== 'none' && st.visibility !== 'hidden' ? 1 : 0;
}
function hovered(id) { var el = document.getElementById(id); return el && el.matches(':hover') ? 1 : 0; }
function state() {
  var s = {where: where, page: document.documentElement.matches(':hover') ? 1 : 0};
  OPENERS.forEach(function(pair) { s[pair[0]] = shown(pair[1]); s[pair[0] + 'Hover'] = hovered(pair[2]); });
  return s;
}
function report() {
  var s = state(), q = Object.keys(s).map(function(k) { return k + '=' + s[k]; }).join('&');
  var line = q + '&events=' + encodeURIComponent(JSON.stringify(log));
  var status = document.getElementById('status');
  if (status) { status.textContent = q.replace(/&/g, ' '); }
  if (line === last) { return; }
  last = line;
  fetch('/hover/report?' + line);
}
setInterval(report, 250);
"""


def hover_script(where, openers):
    return HOVER_SCRIPT.replace("WHERE", json.dumps(where)).replace("OPENERS", json.dumps(openers))


@route("/hover")
def hover(handler, query):
    # Hover the way a desktop mouse does it. Four things that open only under a mouse, at fixed
    # places so a scripted check can move the pointer onto them (the web view fills the 1920 x 1080
    # screen at 100% zoom, so CSS pixels are screen points):
    #   css     (100, 200)-(460, 280): a CSS-only menu, its list shown by `#css-menu:hover .list`
    #   js      (560, 200)-(920, 280): a menu that a mouseenter handler opens and mouseleave closes
    #   tip     (1020, 200)-(1380, 280): a tooltip that mouseover shows and mouseout hides
    #   nav     (560, 400)-(920, 480): a link whose wrapper's :hover shows a list of links below it,
    #           as site navigation bars do (the one a smart focus ring can reach)
    #   player  (100, 600)-(920, 980): controls that each mousemove shows and 2 s without one hide
    #   frame   (1020, 600)-(1820, 980): a frame from the server's other name (another origin)
    #           with a CSS menu at its (40, 40)-(400, 120) and a mouseenter menu at (440, 40)-(760, 120)
    # The free area (1500, 100)-(1900, 500) is where to move away to. Each frame reports what is
    # open (1 or 0), whether its trigger matches :hover, and the last hover events it saw on each
    # trigger with T or f for isTrusted, to /hover/report; GET /hover/state returns the latest per
    # frame, ?reset=1 empties it.
    port = handler.server.server_port
    frame = f"//{other_host(handler)}:{port}/hover-frame"
    openers = [["css", "css-list", "css-menu"], ["js", "js-list", "js-menu"], ["tip", "tip-box", "tip-target"],
               ["nav", "nav-list", "nav"], ["player", "controls", "player"]]
    return (
        "<!doctype html><html><head><meta charset=utf-8><title>Hover</title><style>"
        "body{font:26px -apple-system,sans-serif;margin:0;background:#fff;color:#111}"
        "h1{position:fixed;left:100px;top:40px;margin:0;font-size:40px}"
        ".box{position:fixed;width:360px;height:80px;line-height:80px;text-align:center;background:#dde;"
        "border-radius:10px}"
        ".list{display:none;position:absolute;left:0;top:80px;width:360px;background:#fff;border:2px solid #446;"
        "text-align:left;line-height:56px}.list a{display:block;padding:0 20px}"
        ".list a:hover{background:#cfe}"
        "#css-menu{left:100px;top:200px}#css-menu:hover .list{display:block}#css-menu:hover{background:#bcf}"
        "#js-menu{left:560px;top:200px}"
        "#tip-target{left:1020px;top:200px}"
        "#nav{left:560px;top:400px;background:none}#nav>a{display:block;background:#dde;border-radius:10px}"
        "#nav:hover .list{display:block}#nav .list{z-index:2}"
        "#tip-box{display:none;position:fixed;left:1020px;top:290px;width:360px;padding:12px;background:#333;"
        "color:#fff;font-size:22px;line-height:30px}"
        "#player{position:fixed;left:100px;top:600px;width:820px;height:380px;background:#123;color:#fff}"
        "#controls{position:absolute;left:0;right:0;bottom:0;height:80px;background:rgba(255,255,255,.3);"
        "line-height:80px;padding-left:20px;visibility:hidden}"
        "#frame{position:fixed;left:1020px;top:600px;width:800px;height:380px;border:0;outline:4px solid #888}"
        "#status{position:fixed;left:100px;top:1010px;font-size:20px;color:#555}"
        "</style></head><body>"
        "<h1>Hover</h1>"
        "<div id=css-menu class=box>CSS menu<div id=css-list class=list><a href='#a'>Item A</a>"
        "<a href='#b'>Item B</a><a href='#c'>Item C</a></div></div>"
        "<div id=js-menu class=box>Script menu<div id=js-list class=list><a href='#d'>Item D</a>"
        "<a href='#e'>Item E</a></div></div>"
        "<div id=nav class=box><a href='#nav'>Navigation link</a><div id=nav-list class=list>"
        "<a href='#n1'>Section 1</a><a href='#n2'>Section 2</a></div></div>"
        "<div id=tip-target class=box>Tooltip</div><div id=tip-box>A tooltip shown on mouseover</div>"
        "<div id=player>Player: controls show on mousemove<div id=controls>&#9654; 0:00 / 1:00</div></div>"
        f'<iframe id=frame src="{frame}"></iframe>'
        "<div id=status></div>"
        f"<script>{hover_script('main', openers)}"
        "var jsMenu = document.getElementById('js-menu'), jsList = document.getElementById('js-list');"
        "jsMenu.addEventListener('mouseenter', function() { jsList.style.display = 'block'; });"
        "jsMenu.addEventListener('mouseleave', function() { jsList.style.display = 'none'; });"
        "var tip = document.getElementById('tip-target'), tipBox = document.getElementById('tip-box');"
        "tip.addEventListener('mouseover', function() { tipBox.style.display = 'block'; });"
        "tip.addEventListener('mouseout', function() { tipBox.style.display = 'none'; });"
        "var player = document.getElementById('player'), controls = document.getElementById('controls');"
        "var idle = null;"
        "player.addEventListener('mousemove', function() {"
        " controls.style.visibility = 'visible'; clearTimeout(idle);"
        " idle = setTimeout(function() { controls.style.visibility = 'hidden'; }, 2000); });"
        "watch('css', document.getElementById('css-menu')); watch('js', jsMenu); watch('tip', tip);"
        "watch('player', player);"
        "</script></body></html>"
    )


@route("/hover-frame")
def hover_frame(handler, query):
    openers = [["fcss", "fcss-list", "fcss-menu"], ["fjs", "fjs-list", "fjs-menu"]]
    return (
        "<!doctype html><html><head><meta charset=utf-8><style>"
        "body{margin:0;font:24px sans-serif;background:#f4f4f4;height:100vh}"
        ".box{position:absolute;top:40px;height:80px;line-height:80px;text-align:center;background:#dde}"
        ".list{display:none;position:absolute;left:0;top:80px;right:0;background:#fff;border:2px solid #446;"
        "line-height:50px}"
        "#fcss-menu{left:40px;width:360px}#fcss-menu:hover .list{display:block}"
        "#fjs-menu{left:440px;width:320px}"
        "#status{position:absolute;left:40px;bottom:20px;font-size:18px;color:#555}"
        "</style></head><body>"
        "<div id=fcss-menu class=box>Frame CSS menu<div id=fcss-list class=list>Item F</div></div>"
        "<div id=fjs-menu class=box>Frame script menu<div id=fjs-list class=list>Item G</div></div>"
        "<div id=status></div>"
        f"<script>{hover_script('frame', openers)}"
        "var m = document.getElementById('fjs-menu'), l = document.getElementById('fjs-list');"
        "m.addEventListener('mouseenter', function() { l.style.display = 'block'; });"
        "m.addEventListener('mouseleave', function() { l.style.display = 'none'; });"
        "watch('fcss', document.getElementById('fcss-menu')); watch('fjs', m);"
        "</script></body></html>"
    )


@route("/watchdog")
def watchdog(handler, query):
    # A page whose player has a watchdog: whenever its video pauses, the script plays it again 300
    # ms later, as some sites' players do. Every second it reports the video's state to
    # /watchdog/report, which /test-state shows as "watchdog" (the latest) and "watchdog-log" (the
    # last 120, each with the server's time). Under the native player the video must stay paused
    # (docs/bugs/2026-11-08-watchdog-replay-under-player.md): before the fix it played on under
    # AVKit, decoding twice. Each report also carries its number `n`, the page's own clock `pt` (ms)
    # and `vis` (document.visibilityState). The page also reports at once on a pause, on its
    # watchdog's result (`restarts` or `blocked` counts it) and when its visibility changes: WebKit
    # suspends the page soon after the native player hides it, so the interval's reports stop
    # (docs/bugs/2026-11-22-player-watchdog-page-stops-reporting.md).
    return page(
        "Watchdog video",
        "<video id=v playsinline muted autoplay width=640 src=/test.mp4?watchdog=1></video>"
        "<p id=s></p><script>var v = document.getElementById('v'), restarts = 0, blocked = 0, n = 0;"
        "v.addEventListener('pause', function() { report('pause'); setTimeout(function() {"
        " v.play().then(function() { restarts++; report('restarted'); },"
        " function() { blocked++; report('blocked'); }); }, 300); });"
        "function report(ev) { var q = 'paused=' + v.paused + '&t=' + v.currentTime.toFixed(1) +"
        " '&restarts=' + restarts + '&blocked=' + blocked + '&n=' + (++n) + '&pt=' + Date.now() +"
        " '&vis=' + document.visibilityState + (ev ? '&ev=' + ev : '');"
        " document.getElementById('s').textContent = q; fetch('/watchdog/report?' + q); }"
        "document.addEventListener('visibilitychange', function() { report('visibility'); });"
        "setInterval(function() { report(''); }, 1000);</script>",
    )


# When the server started: the live stream (/live/index.m3u8) counts its segments from here.
LIVE_START = time.time()

# Reports a playback page's state to /<name>/report every second: the video's pause state, time,
# readyState, networkState and error, its live edge, and `extra()`'s fields.
PLAYBACK_REPORT = (
    "function wbReport(name, v, extra) { setInterval(function() {"
    " var q = {paused: v.paused, t: v.currentTime.toFixed(1), ready: v.readyState, net: v.networkState,"
    " err: v.error ? v.error.code : 0, live: v.duration === Infinity,"
    " edge: v.seekable.length ? v.seekable.end(v.seekable.length - 1).toFixed(1) : -1};"
    " var more = extra ? extra() : {}; for (var k in more) { q[k] = more[k]; }"
    " document.getElementById('s').textContent = JSON.stringify(q);"
    " fetch('/' + name + '/report?' + new URLSearchParams(q)); }, 1000); }"
)


@route("/reattach")
def reattach(handler, query):
    # The page's video after the native player hands it back (C16). ?kind=reset: a player that
    # tears its paused stream down when the page goes hidden (it does under the native player)
    # and sets the source again, while its host refuses that address for 4 s (/flaky/arm, as with
    # a source that is busy or whose token ran out), which leaves the video with a load error and
    # no picture. The native player keeps the first address, which still answers. After the native player
    # closes, the browser's ladder must load it again and show it at the player's position.
    # (`load()` on a `preload=none` video does not free it on tvOS 27.2: WebKit loads it again
    # anyway, so the error is what leaves the black box here.)
    # ?kind=live: a live HLS stream (/live/index.m3u8); after the player closes, the page's video
    # must play again at the live edge. The state goes to /reattach/report every second.
    kind = "live" if query.get("kind", [""])[0] == "live" else "reset"
    if kind == "live":
        video = "<video id=v playsinline muted autoplay width=640 src=/live/index.m3u8></video>"
        script = "var resets = 0;"
    else:
        # Started from script, not `autoplay`: the attribute would make WebKit play it again.
        video = "<video id=v playsinline muted width=640 src=/flaky.mp4?reattach=reset></video>"
        script = (
            "var resets = 0; v.play().catch(function() {});"
            " document.addEventListener('visibilitychange', function() {"
            " if (document.hidden && v.paused && !resets) { resets++; fetch('/flaky/arm').then(function() {"
            " v.src = '/flaky.mp4?reattach=reset&reload=1'; }); } });"
        )
    return page(
        "Hand-back re-attach",
        f"{video}<p id=s></p><script>var v = document.getElementById('v');{script}{PLAYBACK_REPORT}"
        f"wbReport('reattach', v, function() {{ return {{kind: '{kind}', resets: resets}}; }});</script>"
        "<p>Expect: after the native player closes, <code>ready</code> reaches 2 or more at the player's "
        "position (reset), or the video plays again near <code>edge</code> (live).</p>",
    )


@route("/play-native")
def play_native(handler, query):
    # When You Start a Video (owner, 2026-11-15). A player box with a large video and a Play
    # button in its middle; a click anywhere but a link does what the kind says, so a UI test can
    # click from where the pointer starts, and smart focus's ring on the button or the player
    # works too. Every second /play-native/report gets the video's state, `plays` (the page's
    # play events), `clicks` (the clicks the page got) and `which` (ad or film). Add ?run=<new>
    # so no saved resume position from an earlier run moves the player's start.
    # ?kind=film, the default: the film (3 minutes) has its address from the start, with sound and no
    #   controls of its own; a click plays it. A Select on it opens the native player at once.
    # ?kind=lazy: no address until the click, which sets it and plays, as players that load on
    #   play do; the browser waits for the start.
    # ?kind=preroll: the click starts a 6-second ad (/test-ad.mp4) in the same element, its box
    #   marked `vjs-ad-playing` as video.js's ad plug-in marks it; when it ends the film starts
    #   there. &named=0 leaves the mark out, so only the ad's length gives it away.
    # ?kind=preview: a muted looping preview that plays by itself at load and that a click
    #   restarts.
    kind = query.get("kind", ["film"])[0]
    kind = kind if kind in ("film", "lazy", "preroll", "preview") else "film"
    named = query.get("named", ["1"])[0] != "0"
    # Three minutes: the 30-second test video would count as a short clip, so a possible ad.
    film = "/test-film.mp4?play-native=film"
    if kind == "preview":
        video = "<video id=v playsinline muted loop autoplay width=960 src=/test.mp4?play-native=preview></video>"
        click = "v.pause(); v.play().catch(function() {});"
    elif kind == "film":
        video = f"<video id=v playsinline width=960 src={film}></video>"
        click = "v.play().catch(function() {});"
    elif kind == "lazy":
        video = "<video id=v playsinline width=960 height=540></video>"
        click = f"if (!v.src) {{ v.src = '{film}'; }} v.play().catch(function() {{}});"
    else:
        video = "<video id=v playsinline width=960 height=540></video>"
        mark = "box.classList.add('vjs-ad-playing');" if named else ""
        click = (
            "if (which) { return; } which = 'ad'; v.src = '/test-ad.mp4?play-native=ad';"
            f" {mark} v.play().catch(function() {{}});"
            " v.addEventListener('ended', function() { if (which !== 'ad') { return; }"
            f" which = 'film'; box.classList.remove('vjs-ad-playing'); v.src = '{film}';"
            " v.play().catch(function() {}); });"
        )
    return page(
        "Start a video",
        '<div id=player class=player style="position:relative; width:960px; min-height:540px; background:#000">'
        f"{video}<button id=play style=\"position:absolute; left:430px; top:240px; width:100px; height:60px\">"
        "Play</button></div><p id=s></p>"
        "<script>var v = document.getElementById('v'), box = document.getElementById('player'), plays = 0,"
        f" clicks = 0, which = '{'' if kind == 'preroll' else 'film'}';"
        "v.addEventListener('play', function() { plays++; });"
        "document.addEventListener('click', function(e) { if (e.target.closest && e.target.closest('a')) { return; }"
        f" clicks++; {click} }});{PLAYBACK_REPORT}"
        f"wbReport('play-native', v, function() {{ return {{kind: '{kind}', plays: plays, clicks: clicks, which: which}}; }});"
        "</script>"
        "<p>Expect, with When You Start a Video set to Open the Native Player (Settings or Website Settings): "
        "Select on the film opens the native player at once and the page gets no click; the lazy film opens "
        "once it starts; after a pre-roll, the film opens and the ad does not. Closing the player leaves the film "
        "paused at the player's time, and it does not open again. With Play in the Page, the default, everything "
        "plays here. The preview never opens the player.</p>",
    )


@route("/redirect-video")
def redirect_video(handler, query):
    # The video's address answers 302 (C17): ?to=same to this host, ?to=other to the server's other
    # name. ?kind=hls plays the HLS copy, whose variant and segments then load from where the
    # master was redirected. /test-state's "media" list shows each request's Referer and Origin.
    to = "other" if query.get("to", [""])[0] == "other" else "same"
    name = "master.m3u8" if query.get("kind", [""])[0] == "hls" else "test.mp4"
    return page(
        "Video behind a redirect",
        f'<video id=v playsinline controls preload=none width=640 src="/redirect-media/{name}?to={to}"></video>'
        "<p>Expect: Play Video plays. The request to <code>/redirect-media/</code> carries the page as "
        "Referer; after a redirect to the other host the requests carry no Referer and no Origin; after one "
        "to this host they keep the Referer. No media request carries an Origin.</p>",
    )


@route("/hostile-range")
def hostile_range(handler, query):
    # A progressive file whose server answers byte ranges in ways a browser copes with: ?mode=cap
    # answers at most 64 KB per request with a true Content-Range (206), however much was asked, as
    # some video hosts do; ignore answers every request with 200 and the whole file, as a server
    # without range support does. The native player's loader streams these ranges to AVFoundation
    # (docs/engine.md, "Check Video Streams"). ?start=N moves the page's video to N s first, so the
    # player starts with a seek. The page reports its video's time every second (/test-state
    # "hostile-range"); /test-state's "media" list has every request with its Range.
    # token&uses=N: the address works N times, then answers 404, as a counted token does;
    # redirect&ttl=N: a redirector to the server's other name whose target is signed for N
    # seconds and serves slowly, so a player that keeps the target is refused midway; drop
    # promises each range over 64 KB whole and closes the connection halfway through; star gives
    # no total in Content-Range ("bytes a-b/*"); gzip answers a request that offers gzip with the whole file
    # compressed, 200; swap answers ranges in the second half from another copy of the file
    # (another length and ETag); slow answers 64 KB a second apart;
    # token&gone=1 answers 410 instead of 404 once the token is used up.
    mode = query.get("mode", ["cap"])[0]
    mode = mode if mode in ("cap", "ignore", "token", "redirect", "drop", "nobytes", "star", "gzip", "swap", "slow") else "cap"
    uses = query.get("uses", ["3"])[0]
    uses = uses if uses.isdigit() else "3"
    ttl = query.get("ttl", ["5"])[0]
    ttl = ttl if ttl.isdigit() else "5"
    gone = "&gone=1" if query.get("gone") else ""
    start = query.get("start", ["0"])[0]
    start = start if start.isdigit() else "0"
    seek = (
        f" v.addEventListener('loadedmetadata', function () {{ if (v.currentTime < 1) v.currentTime = {start}; }},"
        " { once: true });"
        if start != "0"
        else ""
    )
    attributes = "autoplay muted" if start != "0" else "preload=none"
    return page(
        "Byte ranges answered badly",
        f'<video id=v playsinline controls {attributes} width=640 src="/hostile-range/film.mp4?mode={mode}&uses={uses}&ttl={ttl}{gone}"></video>'
        f"<script>var v = document.getElementById('v');{seek} setInterval(function () {{ "
        + pack_report("hostile-range", "t=' + v.currentTime.toFixed(1) + '&paused=' + v.paused + '")
        + "; }, 1000);</script>"
        "<p>Expect: Play Video plays the film from where the page was, and goes on playing.</p>",
    )


@route("/mirrors")
def mirrors(handler, query):
    # A film site's stream spread its segments over nine hosts holding the same files, and one of
    # them answered 429 (rate limited) to everything; AVFoundation ended playback at the first such
    # segment (docs/bugs/2026-12-13-segment-mirror-rate-limited.md). Here the media playlist puts
    # its segments on this host and on the server's other name in turn (seg000 here, seg001 there,
    # ...), under the same path, and the other name refuses: ?bad=429 (the default, with
    # Retry-After) or 404 every segment; later serves seg001 and refuses seg003, as a host that
    # starts rate-limiting midway; single puts every segment on the refusing host, so there is no
    # other to go to; 429-once and 503-once put every segment on this one host, which refuses
    # seg002 for two seconds with Retry-After: 2, as a host rate-limiting or restarting for a
    # moment. ?start=N moves the page's video to N s before the player opens, so the player
    # starts with a seek into the middle. The page reports its video's time every second
    # (/test-state "mirrors"); /test-state's "media" list has every request with its Host and Range.
    bad = query.get("bad", ["429"])[0]
    bad = bad if bad in ("429", "404", "later", "single", "429-once", "503-once") else "429"
    start = query.get("start", ["0"])[0]
    start = start if start.isdigit() else "0"
    seek = (
        f" v.addEventListener('loadedmetadata', function () {{ if (v.currentTime < 1) v.currentTime = {start}; }},"
        " { once: true });"
        if start != "0"
        else ""
    )
    attributes = "autoplay muted" if start != "0" else "preload=none"
    return page(
        "Segments on two hosts",
        f'<video id=v playsinline controls {attributes} width=640 src="/mirrors/master.m3u8?bad={bad}"></video>'
        f"<script>var v = document.getElementById('v');{seek} setInterval(function () {{ "
        + pack_report("mirrors", "t=' + v.currentTime.toFixed(1) + '&paused=' + v.paused + '")
        + "; }, 1000);</script>"
        "<p>Expect: Play Video plays the whole film: the segments the other name refuses come from this "
        "host. With bad=single, Can't Play This Video says the server answered 429.</p>",
    )


@route("/iframe-seek")
def iframe_seek(handler, query):
    # The film site's source B froze after a long seek in the native player, with the check on and
    # off (docs/bugs/2026-12-05-film-source-stalls-after-seek.md). Its stream, rebuilt from
    # generated media: an hour-long master with an AUDIO playlist, two video renditions of 10 s .ts
    # segments and an I-frame playlist of byte ranges inside the first rendition's segments
    # (make_iframe_seek). The page reports its video's time every second (/test-state
    # "iframe-seek"); /test-state's "iframe-seek-requests" counts each segment and range asked for.
    # ?delay=N (ms, at most 2000) answers each segment N ms late, as a distant CDN does.
    start_iframe_seek()
    delay = query.get("delay", ["0"])[0]
    folder = f"slow-{int(delay)}/" if delay.isdigit() and 0 < int(delay) <= 2000 else ""
    return page(
        "I-frame playlist of byte ranges",
        f'<video id=v playsinline controls preload=none width=640 src="/iframe-seek/media/{folder}master.m3u8"></video>'
        "<script>var v = document.getElementById('v'); setInterval(function () { "
        + pack_report("iframe-seek", "t=' + v.currentTime.toFixed(1) + '&paused=' + v.paused + '")
        + "; }, 1000);</script>"
        "<p>Expect: Play Video plays; seeks far ahead and back (the phone's seek to 3000 s, skips of "
        "600 s) land and play on. The stream renders once, in the background, for about two minutes after "
        "this page's first load.</p>",
    )


@route("/faults")
def faults(handler, query):
    # Streams that fail the way docs/research/2026-12-13-player-error-recovery.md measured, ported
    # from its fault_server.py, for the native player's recovery ladder. Each mode is a query
    # parameter; the media is the HLS copy (8.3 s segments, 30 s), served from /faults/media/ by
    # send_faults, every request kept in /test-state's "media" list.
    #   hang       seg002 (16.7 s to 25 s) sends its headers and then nothing for 60 s to every request
    #              of the first player item that asks (a stall with no error); a new item gets it.
    #   outage     every request, playlists too, is dropped (connection closed) from 6 s after the
    #              first segment request, for ?for= seconds (15 by default; 45 and 90 for longer
    #              drops): the network is gone.
    #   expire     segment addresses carry the time the playlist was made and answer 403 once
    #              ?after= seconds (12) have passed: a signed address that expired. expire-all
    #              does the same to the playlists and to the page's own address, so only the page
    #              gives a working one (a reload of it makes a new one).
    #   playlist-503-once  the media playlist answers 503 (Retry-After: 1) the first time.
    #   key-503-once       the AES-128 copy, whose key answers 503 the first time.
    #   live       a live window of ?window= segments (3), one new every 8.3 s, looping the video.
    #   drm        a media playlist with a FairPlay key (skd:, com.apple.streamingkeydelivery).
    #   eme        the plain stream, whose video the page marks as protected the way an EME
    #              player does: an `encrypted` event on it.
    #   codec      a Matroska file, a container Apple TV cannot open.
    # /outage and /expire pace their segments (segment n not before (n - 1) x 8 s after the
    # first), so the player keeps fetching while it plays, as over a real network. ?start=N moves
    # the page's video to N s first; ?far=1 sets it to 1e300 s while it has loaded nothing, which
    # WebKit takes and gives back (docs/bugs/2026-12-22-numbers-from-outside-stop-native-player.md). The page reports its video's time every second
    # (/test-state "faults").
    mode = query.get("mode", ["hang"])[0]
    modes = (
        "hang", "outage", "expire", "expire-all", "playlist-503-once", "key-503-once", "live", "drm", "eme", "codec"
    )
    mode = mode if mode in modes else "hang"
    number = lambda name, default: query.get(name, [""])[0] if query.get(name, [""])[0].isdigit() else default
    extra = f"&for={number('for', '15')}&after={number('after', '12')}&window={number('window', '3')}"
    if mode == "expire-all":
        extra += f"&t={int(time.time())}"
    src = "/faults/media/film.mkv" if mode == "codec" else f"/faults/media/master.m3u8?mode={mode}{extra}"
    start = number("start", "0")
    seek = (
        f" v.addEventListener('loadedmetadata', function () {{ if (v.currentTime < 1) v.currentTime = {start}; }},"
        " { once: true });"
        if start != "0"
        else ""
    )
    if "far" in query:
        seek = " v.currentTime = 1e300;"
    attributes = "autoplay muted" if start != "0" else "preload=none"
    return page(
        "A stream that fails",
        f'<video id=v playsinline controls {attributes} width=640 src="{src}"></video>'
        f"<script>var v = document.getElementById('v');{seek}"
        + (
            " window.addEventListener('load', function () {"
            " setTimeout(function () { v.dispatchEvent(new Event('encrypted')); }, 300); });"
            if mode == "eme"
            else ""
        )
        + " setInterval(function () { "
        + pack_report("faults", "t=' + v.currentTime.toFixed(1) + '&paused=' + v.paused + '")
        + "; }, 1000);</script>"
        f"<p>Mode {html.escape(mode)}. Expect: the native player plays on past the fault, or, for drm "
        "and codec, says so in plain words.</p>",
    )


@route("/playlist-schemes")
def playlist_schemes(handler, query):
    # Playlists whose addresses inside point where a page must not send the native player
    # (docs/bugs/2026-12-04-playlist-file-addresses.md), and controls the player must still play.
    # The page sets a cookie for its own host (and a Secure one over HTTPS). ?kind= picks the case:
    # files (the default: a master whose variant and subtitle playlists are file: addresses),
    # subtitles (an http variant and a file: subtitle playlist), disguised (the files master under
    # an .mp4 address), data-key (a media playlist whose AES-128 key is a data: address),
    # redirect-file (a variant address that answers 302 to a file:), mixed (open it over HTTPS:
    # a master listing an http variant on this host), stream-subtitles (an http variant and an http
    # subtitle playlist, both fine), live (a live playlist that grows), mp4 (a progressive file).
    # named-txt, named-none, named-php, named-mp4: a film site's stream, whose playlists are not
    # named .m3u8 (a master.txt with a token in its query, served with the HLS type), with two audio
    # playlists beside the picture's and its segments on the other host under .jpg names: all must
    # play (docs/bugs/2026-12-05-playlist-named-as-a-file.md). mixed-upgrade (over HTTPS too): an http
    # variant on the other name at the HTTPS port, which plays only when upgraded to https.
    # player-only: a master its server refuses to anything but AVFoundation's own request, so it
    # fails through the browser's loader and plays with Play Without Checking.
    # byterange: a master with separate picture and sound playlists whose segments are byte ranges
    # of one fMP4 file each, as a DASH on-demand stream stores them; the ranges must reach the
    # server through the loader's segment redirect.
    kind = query.get("kind", ["files"])[0]
    sources = {
        "disguised": "/schemes/master.mp4", "data-key": "/schemes/key.m3u8",
        "live": "/schemes/live/index.m3u8", "mp4": "/schemes/film.mp4",
        "byterange": "/schemes/br/master.m3u8",
    }
    for name, (root, _) in NAMED_PLAYLISTS.items():
        sources[f"named-{name}"] = f"/schemes/named/{name}/{root}"
    source = sources.get(kind, f"/schemes/master.m3u8?kind={quote(kind)}")
    secure = "document.cookie = 'secure=1; Secure; path=/';" if handler.server.server_port == HTTPS_PORT[0] else ""
    # The page reports its video's time every second (/test-state "playlist-schemes"), so a test
    # sees where the player stopped once it hands the time back. mp4: the three-minute film, playing
    # muted from 90 s in the page, so the player starts in its middle.
    middle = (
        "<script>var v = document.getElementById('v');"
        + (
            " v.addEventListener('loadedmetadata', function () { if (v.currentTime < 1) v.currentTime = 90; },"
            " { once: true });"
            if kind == "mp4"
            else ""
        )
        + " setInterval(function () { "
        + pack_report("playlist-schemes", "t=' + v.currentTime.toFixed(1) + '&paused=' + v.paused + '")
        + "; }, 1000);</script>"
    )
    return page(
        "Playlist with file: addresses",
        f"<script>document.cookie = 'schemes=1; path=/';{secure}</script>"
        f'<video id=v playsinline controls {"autoplay muted" if kind == "mp4" else "preload=none"} width=640 src="{html.escape(source)}"></video>{middle}'
        "<p>Expect: /test-state's <code>media</code> list shows no request marked <code>via=file-</code>: "
        "the player never reads a file a playlist names. The files, subtitles, disguised and redirect-file kinds "
        "play nothing or only the http parts; data-key does not play; stream-subtitles, live, mp4 and byterange play.</p>",
    )


@route("/dash")
def dash_page(handler, query):
    # A DASH film as each of the pages the browser can reach names it: ?via=video (the default, a
    # <video src> with the manifest, as Shaka Player sets it on a browser without Media Source),
    # source (a <source type="application/dash+xml">, which WebKit skips), fetch (a player whose
    # script fetches the manifest and has no address for its video), none (no manifest: the page to
    # stand on for Play Stream Address), own (as video, but its script gives the video a blob: film
    # half a second after it is asked to play, as a page that loads its DASH player then; the video's
    # state goes to /dash/report, /test-state "dash"). ?kind= picks the manifest (send_dash), ?hls=1 also fetches
    # the same film's HLS master and ?film=1 a second film, for Video Streams.
    kind = query.get("kind", ["number"])[0]
    via = query.get("via", ["video"])[0]
    address = f"/schemes/dash/{quote(kind)}.mpd"
    fetches = [address] if via == "fetch" else []
    if query.get("hls"):
        fetches.append("/schemes/br/master.m3u8")
    if query.get("film"):
        fetches.append("/schemes/film.mp4")
    inside = f'<source src="{address}" type="application/dash+xml">' if via == "source" else ""
    source = f' src="{address}"' if via in ("video", "own") else ""
    script = "".join(f"fetch('{address}').then(function (r) {{ return r.blob(); }});" for address in fetches)
    if via == "own":
        script += (
            "var v = document.getElementById('v'); v.muted = true;"
            "v.addEventListener('play', function () { setTimeout(function () {"
            " fetch('/test-film.mp4').then(function (r) { return r.blob(); }).then(function (b) {"
            " v.src = URL.createObjectURL(b); v.play(); }); }, 500); }, {once: true});"
            "setInterval(function () { fetch('/dash/report?t=' + v.currentTime.toFixed(1) + '&paused='"
            " + (v.paused ? 1 : 0) + '&src=' + v.src.slice(0, 5)); }, 500);"
        )
    return page(
        "DASH film",
        f"<video id=v playsinline controls preload=none width=640{source}>{inside}</video><script>{script}</script>"
        "<p>Expect: the page cannot play it; Play Video does, in the TV's player, and seeks. live, periods and "
        "protected stay here with a line that says why.</p>",
    )


@route("/click-catcher")
def click_catcher(handler, query):
    # An invisible layer over the whole page that catches the first click to open an ad (C27), over
    # a large Target button in the middle of the screen, where the pointer starts. ?kind=transparent
    # (the catcher), dim (a visible dark backdrop: Clear Overlays' job, not this one), dialog (a
    # transparent full-screen layer holding a dialog with a button), banner (a cookie banner with
    # buttons in a full-screen wrapper), player (a full-screen video with a transparent click layer
    # over it). A click reports `got=target` or `got=catcher`, and where it landed; every second
    # `pe` reports the layer's computed pointer-events. The server keeps the latest report only, so
    # each one repeats the last click: without that, the next second's report could take it away
    # before a test had read it (2027-01-01).
    kinds = ["transparent", "dim", "dialog", "banner", "player"]
    kind = query.get("kind", ["transparent"])[0]
    kind = kind if kind in kinds else "transparent"
    cover = "position:fixed;top:0;left:0;right:0;bottom:0;z-index:2147483647"
    inner = ""
    if kind == "dim":
        cover += ";background:rgba(0,0,0,0.5)"
    elif kind == "dialog":
        inner = (
            '<div role=dialog style="position:absolute;top:40px;left:40px;background:#fff;padding:20px">'
            "Sign up? <button>No thanks</button></div>"
        )
    elif kind == "banner":
        inner = (
            '<div style="position:absolute;bottom:0;left:0;right:0;background:#eee;padding:20px">We use cookies. '
            "<button>Accept all</button><button>Reject all</button></div>"
        )
    under = (
        '<button id=target style="position:fixed;left:30%;top:30%;width:40%;height:40%;font-size:60px" '
        "onclick=\"report('target')\">Target</button>"
    )
    if kind == "player":
        under = (
            '<video id=target playsinline muted loop autoplay src=/test.mp4?catcher=player '
            'style="position:fixed;top:0;left:0;width:100vw;height:100vh;background:#000"></video>'
        )
    links = " · ".join(f'<a href="/click-catcher?kind={k}">{k}</a>' for k in kinds)
    return page(
        "Click catcher",
        f"<p>{links}</p><p id=s></p>{under}"
        f'<div id=catcher onclick="report(\'catcher\')" style="{cover}">{inner}</div>'
        "<script>var c = document.getElementById('catcher'), clicked = '';"
        "function send() { var pe = getComputedStyle(c).pointerEvents;"
        " document.getElementById('s').textContent = 'pointer-events: ' + pe;"
        f" fetch('/click-catcher/report?kind={kind}&pe=' + pe + clicked); }}"
        "addEventListener('click', function(e) { clicked = '&at_x=' + e.clientX + '&at_y=' + e.clientY; send(); }, true);"
        "function report(got) { clicked += '&got=' + got; send(); }"
        "setInterval(send, 1000);</script>",
    )


@route("/visibility")
def visibility(handler, query):
    # What a page is told about its own visibility (the "page told it's visible" idea, item 4a):
    # every visibilitychange, pagehide, pageshow, blur, focus, freeze and resume goes to
    # /visibility/report as an event with document.hidden and the video's state; the video's
    # state goes there every second too. ?sound=1 plays the video with sound (Keep Playing keeps
    # only a tab with sound going).
    muted = "" if query.get("sound", [""])[0] == "1" else " muted"
    return page(
        "Visibility",
        f"<video id=v playsinline{muted} loop autoplay width=640 src=/test.mp4?visibility=1></video><p id=s></p>"
        "<script>var v = document.getElementById('v');"
        "function send(event) { fetch('/visibility/report?' + new URLSearchParams({event: event,"
        " hidden: document.hidden, state: document.visibilityState, paused: v.paused,"
        " t: v.currentTime.toFixed(1)})); }"
        "['visibilitychange', 'pagehide', 'pageshow', 'freeze', 'resume'].forEach(function(type) {"
        " document.addEventListener(type, function() { send(type); }); window.addEventListener(type, function() {"
        " send('window-' + type); }); });"
        "window.addEventListener('blur', function() { send('blur'); });"
        "window.addEventListener('focus', function() { send('focus'); });"
        f"{PLAYBACK_REPORT}"
        "wbReport('visibility', v, function() { return {hidden: document.hidden}; });</script>",
    )


@route("/frame-rate")
def frame_rate(handler, query):
    # Match Frame Rate (C11): with the TV's Match Content > Match Frame Rate on, the native player
    # switches a TV in a 60 Hz mode to 50 Hz for this 25 fps video, and back when it closes.
    source = "/test.mp4?fps=30" if query.get("fps", [""])[0] == "30" else "/test-25.mp4"
    return page(
        "Frame rate",
        f'<video id=v controls playsinline width=960 src="{source}"></video>'
        "<p>Expect: with Match Frame Rate on, Play Video turns the screen black for about a second "
        "while the TV switches to 50 Hz (25 fps), and again when the player closes. With it off, nothing "
        "switches. The diagnostics log says <code>match frame rate on, the TV's Match Content on</code>.</p>",
    )


# Cues 2 s late (/subtitle-delay): "At N s" belongs at N s of the picture and is timed at N + 2.
LATE_VTT = "WEBVTT\n\n" + "".join(
    f"00:00:{n + 2:02d}.000 --> 00:00:{n + 3:02d}.000\nAt {n} s\n\n" for n in range(0, 28)
)


@route("/subtitle-delay")
def subtitle_delay(handler, query):
    # Subtitle Delay (C13): every cue is 2 s late. The test video's counter shows the second; with
    # the native player's Subtitle Delay at -2.0 sec, "At N s" shows while the counter reads N.
    # The page starts at 10 s (?start=0 from the beginning), so a cue is up as soon as the player opens.
    start = query.get("start", ["10"])[0]
    start = start if start.isdigit() else "10"
    return page(
        "Subtitles 2 s late",
        "<video id=v controls playsinline width=960 src=\"/test.mp4?subs=late\">"
        '<track id=t kind=subtitles label="Late English" srclang=en src="/late.vtt" default></video>'
        f"<script>var v = document.getElementById('v'); v.addEventListener('loadedmetadata', function() {{ v.currentTime = {start}; }});"
        # The native player starts with the track the page shows; whether WebKit shows a `default`
        # track depends on the device's caption settings, so the page shows it itself. It reports
        # the track's state for the UI test to wait on (PlaybackHardening).
        "var t = document.getElementById('t'); t.track.mode = 'showing';"
        "setInterval(function() { fetch('/subtitle-delay/report?ready=' + t.readyState + '&mode=' + t.track.mode); }, 1000);"
        "</script>"
        "<p>Expect: Play Video shows \"At N s\" 2 s after the picture's counter reads N. Subtitle Delay in "
        "the player's transport bar, Earlier four times (-2.0 sec), puts each line on its second; the "
        "delay comes back for this video next time, and Reset sets it to 0.0 sec.</p>",
    )


# Subtitle files to send from the phone (/subtitle-file): one cue a second, "Cue N" from N to N + 1,
# so the line on screen names the second of the test video. The Turkish files spell out the letters
# where Windows-1254 and Windows-1252 differ.
def subrip(text_of, end=30):
    return "".join(
        f"{n + 1}\r\n00:00:{n:02d},000 --> 00:00:{n + 1:02d},000\r\n{text_of(n)}\r\n\r\n" for n in range(end)
    )


SUBTITLE_FILES = {
    "sample.srt": (subrip(lambda n: f"<i>Cue {n}</i>").encode("utf-8"), "application/x-subrip"),
    "turkish-1254.srt": (subrip(lambda n: f"Şişli {n} ığdır İğne").encode("cp1254"), "application/x-subrip"),
    "turkish-utf16.srt": (b"\xff\xfe" + subrip(lambda n: f"Ağaç {n} ışık").encode("utf-16-le"), "application/x-subrip"),
    "sample.ass": (
        (
            "[Script Info]\nScriptType: v4.00+\n\n[Events]\n"
            "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
            + "".join(f"Dialogue: 0,0:00:{n:02d}.00,0:00:{n + 1:02d}.00,Default,,0,0,0,,{{\\i1}}ASS {n}\n" for n in range(30))
        ).encode("utf-8"),
        "text/plain; charset=utf-8",
    ),
}


@route("/subtitle-file")
def subtitle_file(handler, query):
    # A subtitle file from the phone (docs/engine.md): the video has no track of its own, so the
    # only subtitles in the native player are the file the phone sends. On an iPhone, open this page
    # in Safari and save a file to Files, then pick it in the phone remote's Media > Add Subtitles.
    links = "".join(f'<li><a href="/subtitles/{name}" download>{name}</a></li>' for name in SUBTITLE_FILES)
    return page(
        "Subtitle file from the phone",
        '<video id=v controls playsinline width=960 src="/test.mp4?subs=phone"></video>'
        f"<ul>{links}</ul>"
        "<p>Expect: Play Video, then the phone's Media > Add Subtitles with one of these files: the player "
        "shows \"Cue N\" (or the Turkish line with its N) while the picture's counter reads N, and its "
        "Subtitles menu lists the file by its name. Played again, the video brings the file back.</p>",
    )


@route("/script-cues")
def script_cues(handler, query):
    # Subtitles a page made in script (item 4b): a <track> whose file is a blob: address (the page
    # built the WebVTT itself; ?kind=data uses a data: address instead), shown, and a track from
    # addTextTrack with cues added one by one. The native player must show "Blob line one" (or "Data
    # line one", from 0.5 to 25 s) and offer "Script track" in its Subtitles menu.
    kind = "data" if query.get("kind", [""])[0] == "data" else "blob"
    word = kind.title()
    # The first line stays up most of the video, so it shows wherever the player starts.
    vtt = f"WEBVTT\\n\\n00:00:00.500 --> 00:00:25.000\\n{word} line one\\n\\n00:00:25.000 --> 00:00:29.000\\n{word} line two\\n"
    source = (
        f"URL.createObjectURL(new Blob(['{vtt}'], {{type: 'text/vtt'}}))"
        if kind == "blob" else f"'data:text/vtt;charset=utf-8,' + encodeURIComponent('{vtt}')"
    )
    return page(
        "Subtitles made in script",
        "<video id=v playsinline controls width=640 src=/test.mp4?cues=script></video><p id=s></p>"
        "<script>var v = document.getElementById('v');"
        f"var t = document.createElement('track'); t.kind = 'subtitles'; t.label = '{word} track'; t.srclang = 'en';"
        f"t.default = true; t.src = {source}; v.appendChild(t); t.track.mode = 'showing';"
        "var s = v.addTextTrack('subtitles', 'Script track', 'de'); s.mode = 'hidden';"
        "s.addCue(new VTTCue(1, 6, 'Script line one')); s.addCue(new VTTCue(7, 14, 'Script line two'));"
        "setInterval(function() { var q = 'ready=' + t.readyState + '&cues=' + (t.track.cues ? t.track.cues.length : 0);"
        " document.getElementById('s').textContent = q; fetch('/script-cues/report?' + q); }, 1000);</script>",
    )


# Test credentials for the sign-in pages; nothing real.
AUTH_USER, AUTH_PASSWORD = "wb", "test"
AUTH_REALM = "WB test area"


def auth_page(kind, user):
    STATE[f"auth-{kind}"] = user
    return page(f"Signed in with {kind.title()}", f"<p class=result>Signed in as {html.escape(user)} ({kind}).</p>")


def digest_ok(header, method):
    """Checks an RFC 2617 Digest answer (MD5, qop=auth or none) against the test credentials."""
    import hashlib

    pairs = re.findall(r'(\w+)=(?:"([^"]*)"|([^\s,]*))', header[len("Digest "):])
    fields = {name: quoted or bare for name, quoted, bare in pairs}
    if fields.get("username") != AUTH_USER or fields.get("realm") != AUTH_REALM:
        return False
    md5 = lambda text: hashlib.md5(text.encode()).hexdigest()
    ha1 = md5(f"{AUTH_USER}:{AUTH_REALM}:{AUTH_PASSWORD}")
    ha2 = md5(f"{method}:{fields.get('uri', '')}")
    if fields.get("qop") == "auth":
        expected = md5(f"{ha1}:{fields.get('nonce')}:{fields.get('nc')}:{fields.get('cnonce')}:auth:{ha2}")
    else:
        expected = md5(f"{ha1}:{fields.get('nonce')}:{ha2}")
    return fields.get("response") == expected


# A mock of GitHub's "Get the latest release", GET /repos/{owner}/{repo}/releases/latest, for the
# app's update check while the repository is private (docs/testing.md, The GitHub mock). Any owner
# and repository answer. The body has the fields and types of a real answer (googleapis/
# release-please, 2026-11-15); the headers are GitHub's: a weak ETag over the body (a matching
# If-None-Match gets 304), max-age=60, the API version it answered as, and the core rate limit.
# By default it names the version in Config/Version.xcconfig, so a Debug build sees no notice.
# /github/release sets what it answers: ?tag=v0.3.0, ?status=200|404|403|429 (403: the primary
# limit, x-ratelimit-reset `wait` seconds ahead, 3600 unless given; 429: a secondary limit with
# retry-after `retry` seconds, 60 unless given), ?reset=1 back to the default. /github/state lists
# what it was asked (each request's If-None-Match, Accept, X-GitHub-Api-Version and User-Agent),
# ?clear=1 empties the list. Both answer the mock's state as JSON.
GITHUB_API_VERSIONS = ("2026-03-10", "2022-11-28")


def own_version():
    try:
        with open(os.path.join(ROOT, "Config", "Version.xcconfig")) as file:
            match = re.search(r"^MARKETING_VERSION\s*=\s*([0-9.]+)", file.read(), re.MULTILINE)
            return match.group(1) if match else "0.1.0"
    except OSError:
        return "0.1.0"


def github_default():
    return {"tag": "v" + own_version(), "status": 200, "reset": 3600, "retry": 60, "set": time.time()}


GITHUB = github_default() | {"requests": []}


def github_user(login, user_id):
    base = f"https://api.github.com/users/{login}"
    return {
        "login": login, "id": user_id, "node_id": "MDQ6VXNlcjE=",
        "avatar_url": f"https://avatars.githubusercontent.com/u/{user_id}?v=4", "gravatar_id": "",
        "url": base, "html_url": f"https://github.com/{login}", "followers_url": f"{base}/followers",
        "following_url": f"{base}/following{{/other_user}}", "gists_url": f"{base}/gists{{/gist_id}}",
        "starred_url": f"{base}/starred{{/owner}}{{/repo}}", "subscriptions_url": f"{base}/subscriptions",
        "organizations_url": f"{base}/orgs", "repos_url": f"{base}/repos", "events_url": f"{base}/events{{/privacy}}",
        "received_events_url": f"{base}/received_events", "type": "User", "user_view_type": "public",
        "site_admin": False,
    }


def github_release(owner, repo, tag, published):
    """The release object in the order and with the types GitHub sends."""
    api = f"https://api.github.com/repos/{owner}/{repo}"
    when = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(published))
    return {
        "url": f"{api}/releases/1", "assets_url": f"{api}/releases/1/assets",
        "upload_url": f"https://uploads.github.com/repos/{owner}/{repo}/releases/1/assets{{?name,label}}",
        "html_url": f"https://github.com/{owner}/{repo}/releases/tag/{tag}", "id": 1,
        "author": github_user(owner, 1), "node_id": "RE_kwDOAAAAAM4AAAAB", "tag_name": tag,
        "target_commitish": "main", "name": tag, "draft": False, "immutable": False, "prerelease": False,
        "created_at": when, "updated_at": when, "published_at": when, "assets": [],
        "tarball_url": f"{api}/tarball/{tag}", "zipball_url": f"{api}/zipball/{tag}",
        "body": f"## [{tag.lstrip('v')}](https://github.com/{owner}/{repo}/compare/v0.1.0...{tag})\n\n### Features\n\n* a test release\n",
    }


def make_pdf(title, pages):
    """A PDF of `pages` pages, each with "Page N of M" in large type and a line under it, and
    `title` in its document information. Page 3, when there is one, is portrait; the rest are
    landscape. Hand-written PDF 1.4 with one Helvetica font, so no library is needed."""
    objects = []

    def add(body):
        objects.append(body)
        return len(objects)

    font = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    page_ids = []
    pages_id = len(objects) + 2 * pages + 1
    for n in range(1, pages + 1):
        width, height = (612, 792) if n == 3 else (792, 612)
        text = (
            f"BT /F1 64 Tf 60 {height - 160} Td (Page {n} of {pages}) Tj ET "
            f"BT /F1 28 Tf 60 {height - 230} Td (A local test document for the PDF reader.) Tj ET"
        ).encode()
        content = add(b"<< /Length %d >>\nstream\n" % len(text) + text + b"\nendstream")
        page_ids.append(
            add(
                b"<< /Type /Page /Parent %d 0 R /MediaBox [0 0 %d %d] /Contents %d 0 R "
                b"/Resources << /Font << /F1 %d 0 R >> >> >>" % (pages_id, width, height, content, font)
            )
        )
    kids = " ".join(f"{i} 0 R" for i in page_ids).encode()
    assert add(b"<< /Type /Pages /Kids [%s] /Count %d >>" % (kids, pages)) == pages_id
    catalog = add(b"<< /Type /Catalog /Pages %d 0 R >>" % pages_id)
    info = add(b"<< /Title (%s) >>" % title.encode())
    out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = []
    for i, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    out += b"".join(b"%010d 00000 n \n" % offset for offset in offsets)
    out += b"trailer\n<< /Size %d /Root %d 0 R /Info %d 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (
        len(objects) + 1, catalog, info, xref)
    return bytes(out)


# The PDF reader's files (docs/test-pages.md, row 47): path -> (Content-Type, Content-Disposition).
PDF_FILES = {
    "/pdf/sample.pdf": ("application/pdf", None),
    "/pdf/report": ("application/pdf", None),
    "/pdf/download.pdf": ("application/octet-stream", None),
    "/pdf/attachment": ("application/octet-stream", 'attachment; filename="minutes.pdf"'),
    "/pdf/sniff": ("application/octet-stream", None),
    "/pdf/members.pdf": ("application/pdf", None),
}
# Over the reader's 30 MB cap (PDFResponse.maximumBytes), sent in 1 MB pieces.
PDF_TOO_LARGE = 31 * 1024 * 1024
# /pdf/slow.pdf: 3 MB sent in 64 KB pieces, one every half second.
PDF_SLOW = 3 * 1024 * 1024
# Files that stopped the app inside CoreGraphics before the reader moved to PDF.js (docs/bugs/
# 2026-11-15-pdf-parsed-in-app-process.md), with broken.pdf: a header and zeros, a trailer with no
# root, and the 2026-11-15 scan's crafted files (finding S4) with /Root or /Catalog only in a
# comment, which got past the first catalog check. PDF.js refuses each one inside the web content
# process.
PDF_UNREADABLE = {
    "/pdf/zeros.pdf": b"%PDF-1.4\n" + b"0" * 2000,
    "/pdf/no-root.pdf": b"%PDF-1.4\n1 0 obj\n<< /Type /Page >>\nendobj\ntrailer\n<< /Size 2 >>\n%%EOF\n",
    "/pdf/comment-root.pdf": b"%PDF-1.4\n%/Root\nthis is not a usable PDF\n%%EOF\n",
    "/pdf/comment-catalog.pdf": b"%PDF-1.4\ntrailer\n<< /Size 1 >>\n%/Catalog\nstartxref\n0\n%%EOF\n",
}


@route("/text-view")
def text_view_index(handler, query):
    links = [
        ("/text-view/data.json", "JSON (application/json): an object with 250 items and an integer past 2^53"),
        ("/text-view/small.json", "Small JSON (application/json): 8 rows on three levels, opened fully"),
        ("/text-view/csp.json", "The same behind Content-Security-Policy: default-src 'none'"),
        ("/text-view/problem.json", "The same as application/problem+json"),
        ("/text-view/plain.json", "The same as text/plain under a .json name"),
        ("/text-view/broken.json", "Broken JSON (application/json, cut short)"),
        ("/text-view/large.json", "About 20 MB of JSON, past the viewer's cap"),
        ("/text-view/notes.txt", "Prose (text/plain)"),
        ("/text-view/server.log", "A log (text/plain)"),
        ("/text-view/page.html", "An HTML page whose text is JSON"),
    ]
    items = "".join(f'<li><a href="{path}">{html.escape(text)}</a></li>' for path, text in links)
    return page("JSON and text answers", f"<ul>{items}</ul>")


@route("/pdf")
def pdf_index(handler, query):
    # ?only=<file> is one link over the whole page to /pdf/<file>, so a UI test opens it with Select
    # wherever the highlight starts (PDFReaderTests). ?signin=1 also signs in, as /login does, so
    # members.pdf answers.
    only = query.get("only", [""])[0]
    if re.fullmatch(r"[A-Za-z0-9.-]{1,40}", only):
        return page(
            "One PDF link",
            f'<a href="/pdf/{only}" style="position:fixed; inset:0; padding-top:300px; text-align:center;'
            f' font-size:60px">Open {html.escape(only)}</a>',
        )
    links = [
        ("/pdf/sample.pdf", "Sample PDF (application/pdf, 5 pages)"),
        ("/pdf/report", "Report (application/pdf, no extension)"),
        ("/pdf/download.pdf", "Download (application/octet-stream, .pdf)"),
        ("/pdf/attachment", "Attachment (octet-stream, a .pdf file name)"),
        ("/pdf/sniff", "Sniffed (octet-stream, no name; the bytes say PDF)"),
        ("/pdf/not-a-pdf.pdf", "Not a PDF (octet-stream, .pdf, HTML bytes)"),
        ("/pdf/broken.pdf", "Broken PDF (application/pdf, a header and a line of text)"),
        ("/pdf/zeros.pdf", "Broken PDF (a header and zeros)"),
        ("/pdf/no-root.pdf", "Broken PDF (a trailer with no root)"),
        ("/pdf/comment-root.pdf", "Crafted: /Root only in a comment (got past the first catalog check)"),
        ("/pdf/comment-catalog.pdf", "Crafted: a /Size 1 trailer and /Catalog in a comment (the same)"),
        ("/pdf/truncated.pdf", "Truncated PDF (no cross-reference table or trailer; readers rebuild it)"),
        ("/pdf/members.pdf", "Members only (needs the sign-in cookie, /login?user=reader)"),
        ("/pdf/too-large.pdf", "Too large (31 MB)"),
        ("/pdf/slow.pdf", "Slow (3 MB over about 24 s, still on its way when a test switches profiles)"),
        ("/pdf/many-pages.pdf", "Too many pages (1,001 pages)"),
    ]
    items = "".join(f'<li><a href="{path}">{html.escape(text)}</a></li>' for path, text in links)
    return page("PDF links", f"<ul>{items}</ul>")


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_request(self, code="-", size="-"):
        cookie = self.headers.get("Cookie")
        referer = self.headers.get("Referer")
        # Global Privacy Control and Origin, only when the browser sends them.
        gpc = f" gpc={self.headers.get('Sec-GPC')}" if self.headers.get("Sec-GPC") else ""
        origin = f" origin={self.headers.get('Origin')!r}" if self.headers.get("Origin") else ""
        print(
            f"{self.command} {self.path} -> {code} cookie={cookie!r} referer={referer!r} "
            f"ua={(self.headers.get('User-Agent') or '')[:60]!r}{gpc}{origin}",
            flush=True,
        )

    def send(self, status, body, content_type="text/html; charset=utf-8", headers=()):
        data = body.encode() if isinstance(body, str) else body
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        for name, value in headers:
            self.send_header(name, value)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    # The error screen for an error status whose page shows nothing (docs/engine.md, The error
    # screen). Each kind is one case the check must get right; the status is the kind's unless
    # ?status= names another.
    HTTP_ERROR_KINDS = {
        # No body at all (Content-Length: 0): the screen at the load's end, without looking.
        "empty": (503, ""),
        # Only white space: nothing shows, so the screen after the two looks.
        "blank": (500, "  \n\t  \n"),
        # Markup with nothing in it.
        "markup": (502, "<!doctype html><html><head><title>Empty</title></head><body><div></div></body></html>"),
        # The site's own error page: it stays.
        "own": (404, page("Not found here", "<p id=own>This site's own 404 page.</p>")),
        # A body a script fills 300 ms after the load: it stays.
        "late": (
            500,
            "<!doctype html><html><head><title>Late</title></head><body><script>"
            "addEventListener('load', function () { setTimeout(function () {"
            " document.body.insertAdjacentHTML('beforeend', '<h1 id=late>Filled by script after load</h1>');"
            " }, 300); });</script></body></html>",
        ),
        # A page that draws only into a canvas, with no text: it stays.
        "canvas": (
            500,
            "<!doctype html><html><head><title>Canvas</title></head><body style='margin:0'>"
            "<canvas id=c width=640 height=360></canvas><script>"
            "var x = document.getElementById('c').getContext('2d'); x.fillStyle = '#c33';"
            " x.fillRect(0, 0, 640, 360); x.fillStyle = '#fff'; x.font = '48px sans-serif';"
            " x.fillText('Drawn error', 160, 200);</script></body></html>",
        ),
        # A 200 with nothing in it: never an error, the tab stays blank as before.
        "ok-empty": (200, ""),
    }

    # JSON and plain text answers for the viewer (docs/engine.md, JSON and text; test pages row 56).
    # Nothing here runs a script of its own: a UI test reads the page through a -WBPageProbe that
    # reports to /text-view/report (/test-state "text-view").
    TEXT_VIEW_DATA = {
        "meta": {"source": "test server", "page": 1, "complete": True},
        "items": [{"n": i, "name": f"item {i}", "even": i % 2 == 0, "note": None} for i in range(250)],
        "name": "A JSON answer for the viewer",
    }
    TEXT_VIEW_LOG = "".join(
        f"2026-12-18 10:{i // 60:02d}:{i % 60:02d} INFO worker[{i % 4}] handled request {i} in {i % 37} ms\n"
        for i in range(400)
    )
    TEXT_VIEW_PROSE = (
        "Notes for the film night\n\n"
        + "Bring the extension cable and the spare remote. The film starts at eight, and the doors open "
        "half an hour before. Snacks are on the long table by the window; please take the empty cups back "
        "to the kitchen afterwards. " * 6
        + "\n\nThanks, and see you there.\n"
    )

    def send_text_view(self, url):
        name = url.path.removeprefix("/text-view/")
        data = json.dumps(self.TEXT_VIEW_DATA)
        # An integer past 2^53, which JSON.parse alone would round.
        data = data[:-1] + ', "id": 12345678901234567890}'
        json_type = "application/json; charset=utf-8"
        if name == "data.json":
            return self.send(200, data, json_type)
        if name == "small.json":
            small = {"service": "test server", "limits": {"perMinute": 60, "burst": {"size": 10}}, "regions": ["eu", "us"]}
            return self.send(200, json.dumps(small), json_type)
        if name == "csp.json":
            # As an API answers: no style or script may load, only the probe's report.
            return self.send(200, data, json_type, [("Content-Security-Policy", "default-src 'none'; connect-src 'self'")])
        if name == "problem.json":
            return self.send(200, data, "application/problem+json")
        if name == "plain.json":
            return self.send(200, data, "text/plain; charset=utf-8")
        if name == "broken.json":
            return self.send(200, data[:-20], json_type)
        if name == "large.json":
            # About 20 MB: past the viewer's 10 MB cap.
            row = json.dumps({"n": 0, "text": "x" * 180}) + ","
            body = "[" + row * (20_000_000 // len(row)) + "0]"
            return self.send(200, body, json_type)
        if name == "notes.txt":
            return self.send(200, self.TEXT_VIEW_PROSE, "text/plain; charset=utf-8")
        if name == "server.log":
            return self.send(200, self.TEXT_VIEW_LOG, "text/plain; charset=utf-8")
        if name == "page.html":
            # An HTML page whose whole text is JSON: the viewer must leave it alone.
            return self.send(200, f"<!doctype html><html><body><pre>{html.escape(data)}</pre></body></html>")
        return self.send(404, "No such text answer", "text/plain")

    def send_http_error(self, query):
        kind = query.get("kind", ["empty"])[0]
        status, body = self.HTTP_ERROR_KINDS.get(kind, self.HTTP_ERROR_KINDS["empty"])
        if "status" in query:
            status = int(query["status"][0])
        return self.send(status, body)

    def send_github(self, url):
        """GET /repos/{owner}/{repo}/releases/latest, as GitHub answers it (see GITHUB)."""
        parts = url.path.split("/")
        owner, repo = parts[2], parts[3]
        GITHUB["requests"].append(
            {
                "path": url.path, "if-none-match": self.headers.get("If-None-Match"),
                "accept": self.headers.get("Accept"), "api-version": self.headers.get("X-GitHub-Api-Version"),
                "user-agent": self.headers.get("User-Agent"), "at": round(time.time(), 2),
            }
        )
        del GITHUB["requests"][:-200]
        now = int(time.time())
        recent = [r for r in GITHUB["requests"] if r["at"] > now - 3600]
        remaining = max(0, 60 - len(recent))
        asked = self.headers.get("X-GitHub-Api-Version")
        if asked and asked not in GITHUB_API_VERSIONS:
            return self.send_github_json(400, {
                "message": "Bad Request",
                "errors": f'The version you specified in the "X-GitHub-API-Version" request header, "{asked}", is not a supported version.',
                "documentation_url": "https://docs.github.com/rest", "status": "400"}, [])
        limits = [
            ("x-ratelimit-limit", "60"), ("x-ratelimit-remaining", str(remaining)),
            ("x-ratelimit-reset", str(now + 3600)), ("x-ratelimit-used", str(60 - remaining)),
            ("x-ratelimit-resource", "core"),
        ]
        status = GITHUB["status"]
        if status == 404:
            return self.send_github_json(404, {
                "message": "Not Found",
                "documentation_url": "https://docs.github.com/rest/releases/releases#get-the-latest-release",
                "status": "404"}, limits)
        if status == 403:
            limits = [
                ("x-ratelimit-limit", "60"), ("x-ratelimit-remaining", "0"),
                ("x-ratelimit-reset", str(now + int(GITHUB["reset"]))), ("x-ratelimit-used", "60"),
                ("x-ratelimit-resource", "core"),
            ]
            return self.send_github_json(403, {
                "message": f"API rate limit exceeded for {self.client_address[0]}. (But here's the good news: "
                "Authenticated requests get a higher rate limit. Check out the documentation for more details.)",
                "documentation_url": "https://docs.github.com/rest/overview/rate-limits-for-the-rest-api"}, limits)
        if status == 429:
            return self.send_github_json(429, {
                "message": "You have exceeded a secondary rate limit. Please wait a few minutes before you try again.",
                "documentation_url": "https://docs.github.com/rest/overview/rate-limits-for-the-rest-api"},
                limits + [("retry-after", str(int(GITHUB["retry"])))])
        body = json.dumps(github_release(owner, repo, GITHUB["tag"], GITHUB["set"]), indent=2).encode()
        etag = 'W/"' + hashlib.sha256(body).hexdigest() + '"'
        common = [
            ("Cache-Control", "public, max-age=60, s-maxage=60"), ("ETag", etag),
            ("Last-Modified", time.strftime("%a, %d %b %Y %H:%M:%S GMT", time.gmtime(GITHUB["set"]))),
            ("Vary", "Accept,Accept-Encoding, Accept, X-Requested-With"),
            ("X-GitHub-Media-Type", "github.v3; format=json"),
            ("X-GitHub-Api-Version-Selected", asked or "2022-11-28"),
        ] + limits
        if self.headers.get("If-None-Match") == etag:
            self.send_response(304)
            for name, value in common:
                self.send_header(name, value)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.send_github_body(200, body, common)

    def send_github_json(self, status, payload, headers):
        self.send_github_body(status, json.dumps(payload).encode(), headers)

    def send_github_body(self, status, body, headers):
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        names = {name.lower() for name, _ in headers}
        if "cache-control" not in names:
            self.send_header("Cache-Control", "no-store")
        for name, value in headers:
            self.send_header(name, value)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def github_control(self, url):
        """/github/release and /github/state: set the mock's answer, read what it was asked."""
        query = parse_qs(url.query)
        if url.path == "/github/release":
            if "reset" in query:
                GITHUB.update(github_default())
            if "tag" in query:
                GITHUB["tag"] = query["tag"][0]
                GITHUB["set"] = time.time()
            if "status" in query:
                GITHUB["status"] = int(query["status"][0])
            for key, field in (("wait", "reset"), ("retry", "retry")):
                if key in query and query[key][0].isdigit():
                    GITHUB[field] = int(query[key][0])
        elif "clear" in query:
            GITHUB["requests"].clear()
        return self.send(200, json.dumps(GITHUB), "application/json")

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        url = urlparse(self.path)
        if re.fullmatch(r"/repos/[^/]+/[^/]+/releases/latest", url.path):
            return self.send_github(url)
        if url.path in ("/github/release", "/github/state"):
            return self.github_control(url)
        if url.path == "/test.mp4":
            return self.send_video()
        if url.path == "/test-25.mp4":
            return self.send_video(VIDEO_25)
        if url.path == "/test-ad.mp4":
            return self.send_video(VIDEO_AD)
        if url.path == "/test-film.mp4":
            # &slow=N (seconds, at most 20): the first answer for this address waits that long, as
            # a slow film host's does (/shadow-video&slow=7: the film plays well after the click).
            # Later ones (the native player's) answer at once, so the test times the page alone.
            slow = parse_qs(url.query).get("slow", ["0"])[0]
            slowed = STATE.setdefault("slowed", [])
            if slow.isdigit() and url.query not in slowed:
                slowed.append(url.query)
                time.sleep(min(int(slow), 20))
            return self.send_video(VIDEO_FILM)
        if url.path == "/login":
            # A one-request sign-in for scripted checks: /login?user=name sets the same cookie
            # as the form.
            return self.sign_in(parse_qs(url.query).get("user", [""])[0])
        if url.path == "/beacon":
            return self.send(204, "")
        if url.path.startswith("/api/skipSegments/"):
            # SponsorBlock's lookup, stubbed for test pages 57 and 59 (-WBTestSponsorBlock): the bucket of
            # the path's hash prefix. The page's video has a sponsor read from 8 s to 16 s and an
            # intro from 20 s to 24 s (off by default, so it plays); another video in the bucket
            # has a sponsor read from 0 s that must not be skipped. Each request goes to
            # /test-state "sponsorblock" with its path and query.
            STATE.setdefault("sponsorblock", []).append({"path": url.path, "query": url.query})
            answer = [
                {"videoID": "otherVideo1", "segments": [
                    {"segment": [0, 2], "category": "sponsor", "actionType": "skip", "UUID": "other"}]},
                {"videoID": "dQw4w9WgXcQ", "segments": [
                    {"segment": [8, 16], "category": "sponsor", "actionType": "skip", "UUID": "sponsor-1",
                     "videoDuration": 30},
                    {"segment": [20, 24], "category": "intro", "actionType": "skip", "UUID": "intro-1",
                     "videoDuration": 30}]},
            ]
            # A video of the same length whose sponsor read runs to its end, 24 s to 30 s, and two
            # parts marked in a longer cut of it, one by its length and one by where it ends: those
            # must play.
            if url.path == "/api/skipSegments/671e":
                answer = [{"videoID": "aqz-KE-bpKQ", "segments": [
                    {"segment": [20, 45], "category": "sponsor", "actionType": "skip", "UUID": "cut-1",
                     "videoDuration": 0},
                    {"segment": [20, 22], "category": "sponsor", "actionType": "skip", "UUID": "cut-2",
                     "videoDuration": 45},
                    {"segment": [24, 30], "category": "sponsor", "actionType": "skip", "UUID": "end-1",
                     "videoDuration": 30}]}]
            elif url.path != "/api/skipSegments/5f6b":
                return self.send(404, "[]", "application/json")
            return self.send(200, json.dumps(answer), "application/json")
        if url.path in ("/choices-en.vtt", "/choices-tr.vtt"):
            word = "English" if url.path.endswith("en.vtt") else "Turkish"
            return self.send(200, f"WEBVTT\n\n00:00:00.000 --> 00:00:30.000\n{word} subtitle\n", "text/vtt")
        if url.path in ("/my-filters/blocked.js", "/my-filters/custom.js"):
            # No cache: a check that loads the page again must ask again.
            return self.send(200, "window.wbLoaded = (window.wbLoaded || 0) + 1;", "text/javascript")
        if url.path == "/filters/custom.txt":
            # A list to add by address (My Filters): one rule, for /my-filters.
            return self.send(
                200,
                "! Title: WB test list\n! Expires: 1 hours\n! A list added by address blocks this script:\n"
                "/my-filters/custom.js\n",
                "text/plain; charset=utf-8",
            )
        if url.path == "/filters/blocked-page.txt":
            # A list to add by address that blocks /blocked-page's target page (C25).
            return self.send(
                200,
                "! Title: WB blocked page list\n! Expires: 1 hours\n/blocked-page/target\n",
                "text/plain; charset=utf-8",
            )
        if url.path == "/filters/trusted.txt":
            # A list to add by address with one trusted and one plain scriptlet, for /trusted-rules.
            return self.send(
                200,
                "! Title: WB trusted test list\n! Expires: 1 hours\n"
                "127.0.0.1#%#//scriptlet('set-constant', 'wbPlain', 'true')\n"
                "127.0.0.1#%#//scriptlet('trusted-set-constant', 'wbTrusted', '42')\n",
                "text/plain; charset=utf-8",
            )
        if url.path in ("/trusted-click/report", "/trusted-click/popup"):
            entry = {k: v[0] for k, v in parse_qs(url.query).items()}
            entry |= {"kind": url.path.rsplit("/", 1)[1], "host": self.headers.get("Host") or ""}
            STATE.setdefault("trusted-click", []).append(entry)
            if url.path.endswith("/popup"):
                return self.send(200, page("Trusted click pop-up", "<p>Opened by a click.</p>"))
            return self.send(204, "")
        if url.path == "/trusted-click/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("trusted-click", None)
            return self.send(200, json.dumps(STATE.get("trusted-click", [])), "application/json")
        if url.path.startswith("/player-subs/"):
            STATE.setdefault("player-subs", []).append(
                {
                    "path": url.path,
                    "host": self.headers.get("Host") or "",
                    "referer": self.headers.get("Referer") or "",
                    "at": round(time.time(), 2),
                }
            )
            del STATE["player-subs"][:-100]
            if url.path.endswith("/thumbs.vtt"):
                return self.send(
                    200, "WEBVTT\n\n00:00:00.000 --> 00:00:05.000\n/sprite.jpg#xywh=0,0,160,90\n", "text/vtt"
                )
            line = "English player line" if url.path.endswith("/en.vtt") else "Turkish player line"
            return self.send(200, f"WEBVTT\n\n00:00:00.000 --> 00:01:00.000\n{line}\n", "text/vtt")
        if url.path in (
            "/wrapped-player/report",
            "/fetched-subtitles/report",
            "/late-subtitles/report",
            "/player-captions/report",
        ):
            name = url.path.split("/")[1]
            STATE.setdefault(name, []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path in ("/sponsorblock-page/report", "/sponsorblock-page/top/report"):
            name = "sponsorblock-top" if "/top/" in url.path else "sponsorblock-page"
            STATE[name] = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": time.time()}
            return self.send(204, "")
        if url.path == "/dash/report":
            STATE["dash"] = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": time.time()}
            return self.send(204, "")
        if url.path == "/stream-choice/report":
            STATE["stream-choice-page"] = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": time.time()}
            return self.send(204, "")
        if url.path.startswith("/stream-choice/"):
            return self.send_stream_choice(url)
        if url.path.startswith("/late-subs/"):
            STATE.setdefault("late-subs", []).append(
                {"path": url.path, "referer": self.headers.get("Referer") or "", "at": round(time.time(), 2)}
            )
            del STATE["late-subs"][:-100]
            line = "Late track line" if url.path.endswith("/tr.vtt") else "Late fetched line"
            return self.send(200, f"WEBVTT\n\n00:00:00.000 --> 00:00:30.000\n{line}\n", "text/vtt")
        if url.path.startswith("/fetched-subs/"):
            STATE.setdefault("fetched-subs", []).append(
                {
                    "path": url.path,
                    "host": self.headers.get("Host") or "",
                    "referer": self.headers.get("Referer") or "",
                    "agent": (self.headers.get("User-Agent") or "")[:50],
                    "at": round(time.time(), 2),
                }
            )
            del STATE["fetched-subs"][:-100]
            if url.path.endswith("/thumbs.vtt"):
                return self.send(
                    200,
                    "WEBVTT\n\n00:00:00.000 --> 00:00:05.000\n/sprite.jpg#xywh=0,0,160,90\n",
                    "text/vtt",
                )
            if url.path.endswith(".srt"):
                return self.send(
                    200, "1\r\n00:00:00,500 --> 00:00:25,000\r\nFetched SubRip line\r\n", "text/plain; charset=utf-8"
                )
            return self.send(200, "WEBVTT\n\n00:00:00.500 --> 00:00:25.000\nFetched line one\n", "text/vtt")
        if url.path == "/iphone-subtitles/report":
            STATE.setdefault("iphone-subtitles", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/fields/report":
            STATE.setdefault("fields", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/fields/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("fields", None)
            return self.send(200, json.dumps(STATE.get("fields", [])), "application/json")
        if url.path == "/popup-window/report":
            entry = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": str(round(time.time(), 2))}
            STATE.setdefault("popup-window", []).append(entry)
            return self.send(204, "")
        if url.path == "/popup-window/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("popup-window", None)
            return self.send(200, json.dumps(STATE.get("popup-window", [])), "application/json")
        if url.path == "/window-name/nocontent":
            return self.send(204, "")
        if url.path == "/window-name/blocked.gif":
            STATE.setdefault("window-name", []).append({"kind": "hit", "from": parse_qs(url.query).get("from", [""])[0]})
            return self.send(204, "")
        if url.path == "/window-name/report":
            entry = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": str(round(time.time(), 2))}
            STATE.setdefault("window-name", []).append(entry)
            return self.send(204, "")
        if url.path == "/window-name/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("window-name", None)
            return self.send(200, json.dumps(STATE.get("window-name", [])), "application/json")
        if url.path == "/popup-form/report":
            entry = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": str(round(time.time(), 2))}
            STATE.setdefault("popup-form", []).append(entry)
            return self.send(204, "")
        if url.path == "/popup-form/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("popup-form", None)
            return self.send(200, json.dumps(STATE.get("popup-form", [])), "application/json")
        if url.path == "/popup-guard/report":
            entry = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": str(round(time.time(), 2))}
            STATE.setdefault("popup-guard", []).append(entry)
            return self.send(204, "")
        if url.path == "/popup-guard/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("popup-guard", None)
            return self.send(200, json.dumps(STATE.get("popup-guard", [])), "application/json")
        if url.path == "/picker-attack/report":
            STATE.setdefault("picker-attack", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/picker-attack/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("picker-attack", None)
            return self.send(200, json.dumps(STATE.get("picker-attack", [])), "application/json")
        if url.path == "/advanced-css/report":
            STATE.setdefault("advanced-css", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/advanced-css/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("advanced-css", None)
            return self.send(200, json.dumps(STATE.get("advanced-css", [])), "application/json")
        if url.path == "/pending-blocking/pixel":
            gif = b"GIF89a\x01\x00\x01\x00\x80\x00\x00\xff\xff\xff\x00\x00\x00!\xf9\x04\x01\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00;"
            return self.send(200, gif, "image/gif", headers=[("Cache-Control", "no-store")])
        if url.path in ("/pending-blocking/target", "/pending-blocking/report"):
            entry = {k: v[0] for k, v in parse_qs(url.query).items()}
            if url.path.endswith("target"):
                entry["hit"] = "1"
                entry["host"] = (self.headers.get("Host") or "").rsplit(":", 1)[0]
            STATE.setdefault("pending-blocking", []).append(entry)
            if url.path.endswith("target") and entry.get("from") == "b-main":
                return self.send(200, "<!doctype html><title>Pending blocking: target</title><p>the target loaded",
                                 "text/html; charset=utf-8")
            return self.send(204, "")
        if url.path == "/pending-blocking/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("pending-blocking", None)
            return self.send(200, json.dumps(STATE.get("pending-blocking", [])), "application/json")
        if url.path in ("/site-css/report", "/site-css/seen"):
            STATE.setdefault("site-css", []).append(
                {k: v[0] for k, v in parse_qs(url.query).items()} | ({"seen": "1"} if url.path.endswith("seen") else {}))
            return self.send(204, "")
        if url.path == "/site-css/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("site-css", None)
            return self.send(200, json.dumps(STATE.get("site-css", [])), "application/json")
        if url.path == "/rule-guard/report":
            STATE.setdefault("rule-guard", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/removeparam/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("removeparam", None)
            return self.send(200, json.dumps(STATE.get("removeparam", [])), "application/json")
        if url.path == "/rule-guard/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("rule-guard", None)
            return self.send(200, json.dumps(STATE.get("rule-guard", [])), "application/json")
        if url.path == "/dark-attack/report":
            STATE.setdefault("dark-attack", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/dark-attack/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("dark-attack", None)
            return self.send(200, json.dumps(STATE.get("dark-attack", [])), "application/json")
        if url.path == "/reader-attack/report":
            STATE.setdefault("reader-attack", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/reader-attack/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("reader-attack", None)
            return self.send(200, json.dumps(STATE.get("reader-attack", [])), "application/json")
        if url.path == "/userscripts/hooks/report":
            STATE.setdefault("userscript-hooks", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/userscripts/hooks/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("userscript-hooks", None)
            return self.send(200, json.dumps(STATE.get("userscript-hooks", [])), "application/json")
        if url.path == "/typed-leak/report":
            STATE.setdefault("typed-leak", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/typed-leak/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("typed-leak", None)
            return self.send(200, json.dumps(STATE.get("typed-leak", [])), "application/json")
        if url.path == "/cookie-notice/report":
            STATE.setdefault("cookie-notice", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/cookie-notice/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("cookie-notice", None)
            return self.send(200, json.dumps(STATE.get("cookie-notice", [])), "application/json")
        if url.path == "/cookie-prehide/report":
            STATE.setdefault("cookie-prehide", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/cookie-prehide/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("cookie-prehide", None)
            return self.send(200, json.dumps(STATE.get("cookie-prehide", [])), "application/json")
        if url.path in ("/browser-names/report", "/browser-names/opened"):
            entry = {k: v[0] for k, v in parse_qs(url.query).items()}
            if url.path.endswith("/opened"):
                entry["kind"] = "opened"
            STATE.setdefault("browser-names", []).append(entry)
            if url.path.endswith("/opened"):
                return self.send(200, page("Browser names: opened", "<p>A window the page asked for.</p>"))
            return self.send(204, "")
        if url.path == "/browser-names/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("browser-names", None)
            return self.send(200, json.dumps(STATE.get("browser-names", [])), "application/json")
        if url.path == "/find-watch/report":
            STATE.setdefault("find-watch", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/find-watch/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("find-watch", None)
            return self.send(200, json.dumps(STATE.get("find-watch", [])), "application/json")
        if url.path == "/find-busy/go":
            STATE["find-busy-for"] = float(parse_qs(url.query).get("for", ["8"])[0])
            return self.send(204, "")
        if url.path == "/find-busy/ask":
            return self.send(200, json.dumps({"seconds": STATE.pop("find-busy-for", 0)}), "application/json")
        if url.path == "/find-busy/report":
            STATE.setdefault("find-busy", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/find-busy/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("find-busy", None)
            return self.send(200, json.dumps(STATE.get("find-busy", [])), "application/json")
        if url.path == "/agent/report":
            entry = {k: v[0] for k, v in parse_qs(url.query).items()} | agent_headers(self)
            STATE.setdefault("agent", []).append(entry)
            return self.send(204, "")
        if url.path == "/languages/report":
            # A /languages scope's navigator values, and the Accept-Language its fetch carried.
            query = parse_qs(url.query)
            where = query.get("where", ["?"])[0]
            languages_record(self, f"{where}-fetch")
            STATE.setdefault("languages", {})[f"nav-{where}"] = query.get("nav", [""])[0]
            return self.send(204, "")
        if url.path == "/languages/pixel.gif":
            languages_record(self, "image")
            gif = b"GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xff\xff\xff,\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00;"
            return self.send(200, gif, "image/gif")
        if url.path == "/languages/worker.js":
            languages_record(self, "worker-script")
            return self.send(200, LANGUAGES_SCRIPT.replace("WHERE", '"worker"'), "text/javascript")
        if url.path == "/languages/state":
            return self.send(200, json.dumps(STATE.get("languages", {})), "application/json")
        if url.path == "/agent/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("agent", None)
            return self.send(200, json.dumps(STATE.get("agent", [])), "application/json")
        if url.path == "/hover/report":
            entry = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": round(time.time(), 2)}
            STATE.setdefault("hover", {})[entry.get("where", "?")] = entry
            return self.send(204, "")
        if url.path == "/idle-probe/report":
            # Each load of /idle-probe counts under its id in /test-state's "idle-probe".
            probe = parse_qs(url.query).get("id", [""])[0]
            loads = STATE.setdefault("idle-probe", {})
            loads[probe] = loads.get(probe, 0) + 1
            return self.send(204, "")
        if url.path == "/hover/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("hover", None)
            return self.send(200, json.dumps(STATE.get("hover", {})), "application/json")
        if url.path == "/watchdog/report":
            report = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": round(time.time(), 2)}
            STATE["watchdog"] = report
            log = STATE.setdefault("watchdog-log", [])
            log.append(report)
            del log[:-120]
            return self.send(204, "")
        if url.path == "/shader-cache/report":
            report = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": round(time.time(), 2)}
            STATE.setdefault("shader-cache", []).append(report)
            del STATE["shader-cache"][:-100]
            return self.send(204, "")
        if url.path in (
            "/reattach/report",
            "/cert-visit/report",
            "/click-catcher/report",
            "/visibility/report",
            "/script-cues/report",
            "/subtitle-delay/report",
            "/play-native/report",
            "/shadow-video/report",
            "/redirects/report",
            "/blocked-page/report",
            "/popup-rules/report",
            "/popup-rules-window/report",
            "/allowed-sites/report",
            "/third-party/report",
            "/skip-controls/report",
            "/audio/report",
            "/frame-video/report",
            "/playlist-schemes/report",
            "/mirrors/report",
            "/iframe-seek/report",
            "/video-end/report",
            "/small-targets/report",
            "/lazy-video/report",
            "/keys/report",
            "/gamepad/report",
            "/text-view/report",
            "/hostile-range/report",
            "/faults/report",
            "/wk-fullscreen/report",
        ):
            # The playback pages' reports, for /test-state: the latest under the page's name, and
            # the visibility page's events as a list.
            report = {k: v[0] for k, v in parse_qs(url.query).items()} | {"at": round(time.time(), 2)}
            name = url.path.split("/")[1]
            if name == "visibility" and "event" in report:
                STATE.setdefault("visibility-events", []).append(report)
            elif name == "keys" and "event" in report:
                STATE.setdefault("keys-events", []).append(report)
            elif name == "small-targets":
                # Every report in order, and the latest parse or click as before: a page event
                # (pageshow, resize, pagehide) must not hide the width the script read as parsed.
                STATE.setdefault("small-targets-log", []).append(report)
                del STATE["small-targets-log"][:-100]
                if "ev" not in report:
                    STATE[name] = report
            else:
                STATE[name] = report
            return self.send(204, "")
        if url.path.startswith(("/redirect-media/", "/redirected/")):
            return self.send_redirect_media(url)
        if url.path == "/small-targets/redirect":
            # A server redirect, for a main-frame load that changes site before its commit.
            return self.send(302, "", headers=[("Location", parse_qs(url.query).get("to", ["/small-targets"])[0])])
        if url.path.startswith("/schemes/"):
            return self.send_schemes(url)
        if url.path.startswith("/mirrors/"):
            return self.send_mirrors(url)
        if url.path.startswith("/iframe-seek/media/"):
            return self.send_iframe_seek(url)
        if url.path.startswith("/faults/media/"):
            return self.send_faults(url)
        if url.path == "/hostile-range/film.mp4":
            return self.send_hostile_range(url)
        if url.path.startswith("/live/"):
            return self.send_live(os.path.basename(url.path))
        if url.path == "/flaky/arm":
            # /flaky.mp4?...&reload=1 is refused for the next 4 s (/reattach?kind=reset).
            STATE["flaky-until"] = time.time() + 4
            return self.send(204, "")
        if url.path == "/http-error":
            return self.send_http_error(parse_qs(url.query))
        if url.path.startswith("/text-view/") and url.path != "/text-view/report":
            return self.send_text_view(url)
        if url.path == "/flaky.mp4":
            if "reload=1" in url.query and time.time() < STATE.get("flaky-until", 0):
                return self.send(503, "Busy.", "text/plain")
            return self.send_video()
        if url.path == "/test-state":
            if "reset" in parse_qs(url.query):
                STATE.clear()
            # Now Playing survives a reset: its players stay published until mediaremoted says not.
            with NOW_PLAYING_LOCK:
                watched = {"now-playing": {k: v for k, v in NOW_PLAYING.items() if k != "current"}} if NOW_PLAYING else {}
                body = json.dumps(STATE | watched)
            return self.send(200, body, "application/json")
        if url.path in ("/auth/basic", "/auth/digest"):
            return self.send_protected(url.path.rsplit("/", 1)[1])
        if url.path == "/profile-data/report":
            query = parse_qs(url.query)
            jar = cookies.SimpleCookie(self.headers.get("Cookie") or "")
            PROFILE_DATA.clear()
            PROFILE_DATA.update(
                {
                    "cookie": jar["wbprofile"].value if "wbprofile" in jar else "",
                    "js": query.get("js", [""])[0],
                    "ls": query.get("ls", [""])[0],
                    "idb": query.get("idb", [""])[0],
                    "at": time.time(),
                }
            )
            return self.send(204, "")
        if url.path == "/profile-data/last":
            return self.send(200, json.dumps(PROFILE_DATA), "application/json")
        if url.path == "/broken.mp4":
            # Says it is an MP4 but holds no video, so AVPlayer fails to open it.
            return self.send(200, b"not a video " * 4096, "video/mp4")
        if url.path.startswith("/hls/"):
            return self.send_hls(os.path.basename(url.path))
        if url.path.startswith("/hotlink/"):
            # Hotlink protection: only a Referer from this host and port (the frame's origin, as
            # a browser sends it) gets the media.
            referer = urlparse(self.headers.get("Referer") or "")
            if referer.netloc != (self.headers.get("Host") or ""):
                return self.send(404, "Hotlinking is not allowed.", "text/plain")
            name = os.path.basename(url.path)
            if name == "test.mp4":
                return self.send_video()
            if name == "test.vtt":
                return self.send(200, VTT, "text/vtt; charset=utf-8")
            if name.endswith(".txt"):
                # A playlist disguised as text: the same lines, every .m3u8 and .ts renamed.
                path = os.path.join(HLS, name[:-4] + ".m3u8")
                if not os.path.isfile(path):
                    return self.send(404, "No such playlist.", "text/plain")
                with open(path) as f:
                    text = f.read().replace(".m3u8", ".txt").replace(".ts", ".jpg")
                return self.send(200, text, "text/plain; charset=utf-8")
            if name.endswith(".jpg"):
                # A segment disguised as an image.
                path = os.path.join(HLS, name[:-4] + ".ts")
                if not re.fullmatch(r"seg\d+\.jpg", name) or not os.path.isfile(path):
                    return self.send(404, "No such segment.", "text/plain")
                with open(path, "rb") as f:
                    return self.send(200, f.read(), "image/jpeg")
            return self.send_hls(name)
        if url.path == "/test.vtt":
            return self.send(200, VTT, "text/vtt; charset=utf-8")
        if url.path == "/late.vtt":
            return self.send(200, LATE_VTT, "text/vtt; charset=utf-8")
        if url.path.startswith("/subtitles/") and url.path[len("/subtitles/"):] in SUBTITLE_FILES:
            data, kind = SUBTITLE_FILES[url.path[len("/subtitles/"):]]
            return self.send(200, data, kind)
        if url.path in ("/userscripts/sample.user.js", "/userscripts/sample.meta.js"):
            text = sample_userscript(self.headers.get("Host", "127.0.0.1"))
            if url.path.endswith(".meta.js"):
                text = text.split("// ==/UserScript==")[0] + "// ==/UserScript==\n"
            return self.send(200, text, "text/javascript; charset=utf-8")
        if url.path == "/extension/perms.crx":
            port = self.server.server_address[1]
            return self.send(200, zipped_extension(perms_extension(port)), "application/x-chrome-extension")
        if url.path == "/extension/quiet.crx":
            port = self.server.server_address[1]
            return self.send(200, zipped_extension(quiet_extension(port)), "application/x-chrome-extension")
        if url.path == "/extension/store.crx":
            port = self.server.server_address[1]
            return self.send(200, zipped_extension(store_extension(port)), "application/x-chrome-extension")
        if url.path == "/ext-store":
            return self.send(200, page("Extension store", "<p>The WB Store Extension stores this page's ?value=.</p>"))
        if url.path == "/ext-perms/report":
            # What the WB Permissions Extension tried, in order, for /test-state's "ext-perms".
            what = parse_qs(url.query).get("what", [""])[0]
            STATE.setdefault("ext-perms", []).append(what)
            return self.send(204, "")
        if url.path == "/ext-perms/redirect":
            # An address the extension may fetch (127.0.0.1) sending it to one it may not (localhost).
            port = self.server.server_address[1]
            return self.send(302, "", headers=[("Location", f"http://localhost:{port}/ext-perms/secret")])
        if url.path == "/ext-perms/secret":
            host = (self.headers.get("Host") or "").rsplit(":", 1)[0]
            STATE.setdefault("ext-perms", []).append("secret-served-" + host)
            return self.send(200, "secret", "text/plain")
        if url.path == "/ext-perms/page":
            kind = parse_qs(url.query).get("kind", [""])[0]
            body = (
                "<p>Loads of this page are counted in /test-state's ext-perms.</p>"
                f"<script>fetch('/ext-perms/report?what=page-' + {json.dumps(kind)});</script>"
            )
            return self.send(200, page("Extension permissions " + kind, body))
        if url.path in ("/extension/sample.crx", "/extension/sample.zip"):
            kind = "application/x-chrome-extension" if url.path.endswith(".crx") else "application/zip"
            return self.send(200, sample_extension(url.path.endswith(".crx")), kind)
        if url.path == "/extension/extras.crx":
            return self.send(200, extras_extension(True), "application/x-chrome-extension")
        if url.path == "/extension/scripting.crx":
            return self.send(200, zipped_extension(SCRIPTING_EXTENSION), "application/x-chrome-extension")
        if url.path == "/extension/tabs.crx":
            return self.send(200, zipped_extension(TABS_EXTENSION), "application/x-chrome-extension")
        if url.path == "/extension/styles.crx":
            return self.send(200, zipped_extension(STYLES_EXTENSION), "application/x-chrome-extension")
        if url.path == "/ext-styles/report":
            STATE.setdefault("ext-styles", []).append({k: v[0] for k, v in parse_qs(url.query).items()})
            return self.send(204, "")
        if url.path == "/ext-styles/state":
            if "reset" in parse_qs(url.query):
                STATE.pop("ext-styles", None)
            return self.send(200, json.dumps(STATE.get("ext-styles", [])), "application/json")
        if url.path == "/ext-extras/headers":
            return self.send(200, self.headers.get("X-WB-Extras", "none"), "text/plain")
        if url.path.startswith("/ext-extras/") and url.path.endswith(".js"):
            name = os.path.basename(url.path)[:-3]
            if not re.fullmatch(r"[a-z-]+", name):
                return self.send(404, "", "text/plain")
            return self.send(200, f"fetch('/beacon?ext=extras-js-{name}-ran');", "text/javascript")
        if url.path == "/extension/darkreader.crx" and os.environ.get("WB_DARKREADER_ZIP"):
            # Dark Reader's release zip, unchanged, behind an empty CRX3 header so that opening the
            # address shows the install sheet (a .zip installs from Settings only).
            import struct
            with open(os.environ["WB_DARKREADER_ZIP"], "rb") as f:
                return self.send(200, b"Cr24" + struct.pack("<II", 3, 0) + f.read(), "application/x-chrome-extension")
        if url.path == "/userscripts/gm2":
            csp = "default-src 'self'; style-src 'self'; script-src 'self' 'nonce-gm2'; img-src 'self' blob:"
            return self.send(200, userscripts_gm2(self, {}), headers=[("Content-Security-Policy", csp)])
        if url.path == "/userscripts/gm2.user.js":
            return self.send(200, GM2_USERSCRIPT, "text/javascript; charset=utf-8")
        if url.path == "/userscripts/res.css":
            return self.send(200, "a{}\n", "text/css")
        if url.path == "/userscripts/res.svg":
            svg = "<svg xmlns='http://www.w3.org/2000/svg' width='40' height='40'><rect width='40' height='40' fill='green'/></svg>"
            return self.send(200, svg, "image/svg+xml")
        if url.path == "/userscripts/echo":
            return self.send(200, "GET;cookie=" + (self.headers.get("Cookie") or ""), "text/plain")
        if url.path == "/addons/phone.user.js":
            return self.send(200, PHONE_USERSCRIPT, "text/javascript; charset=utf-8")
        if url.path == "/userscripts/page.user.js":
            return self.send(200, PAGE_USERSCRIPT, "text/javascript; charset=utf-8")
        if url.path == "/userscripts/unsafe.user.js":
            return self.send(200, UNSAFE_USERSCRIPT, "text/javascript; charset=utf-8")
        if url.path == "/userscripts/hooks.user.js":
            return self.send(200, HOOK_USERSCRIPT, "text/javascript; charset=utf-8")
        if url.path == "/userscripts/frames.user.js":
            return self.send(200, FRAME_HOOK_USERSCRIPT, "text/javascript; charset=utf-8")
        if url.path == "/userscripts/fullscreen.user.js":
            return self.send(200, FULLSCREEN_USERSCRIPT, "text/javascript; charset=utf-8")
        if url.path == "/userscripts/lib.js":
            return self.send(200, "function wbSampleLib() { return 'ok'; }\n", "text/javascript; charset=utf-8")
        if url.path == "/userscripts/data.json":
            return self.send(200, '{"ok": true}', "application/json")
        if url.path == "/userscripts/bump":
            SAMPLE["version"] += 1
            return self.send(200, page("New version", f"<p>WB Sample is now 1.0.{SAMPLE['version']}.</p>"))
        if url.path.startswith("/pdf/"):
            return self.send_pdf(url.path)
        if url.path == "/manifest.webmanifest":
            return self.send(200, json.dumps(MANIFEST), "application/manifest+json")
        if url.path.startswith("/icons/") and os.path.basename(url.path) in ICONS:
            size, rgb = ICONS[os.path.basename(url.path)]
            return self.send(200, png(size, rgb), "image/png")
        if feed_file(url.path):
            body, kind = feed_file(url.path)
            return self.send(200, body, kind)
        if url.path == "/reader/picture.svg":
            # The picture in /reader's article: a sky, a sea and a tower.
            svg = (
                "<svg xmlns='http://www.w3.org/2000/svg' width='1200' height='600' viewBox='0 0 1200 600'>"
                "<rect width='1200' height='360' fill='#f2a65a'/><rect y='360' width='1200' height='240' fill='#1f4e79'/>"
                "<rect x='560' y='120' width='80' height='260' fill='#fafafa'/><rect x='560' y='180' width='80' height='40' fill='#c0392b'/>"
                "<polygon points='540,120 660,120 600,70' fill='#333'/></svg>"
            )
            return self.send(200, svg, "image/svg+xml")
        if url.path == "/icons/any.svg":
            svg = "<svg xmlns='http://www.w3.org/2000/svg' width='64' height='64'><rect width='64' height='64' fill='purple'/></svg>"
            return self.send(200, svg, "image/svg+xml")
        if url.path.startswith("/demo/") and url.path not in PAGES:
            return demo_asset(self, url.path, parse_qs(url.query))
        handler = PAGES.get(url.path)
        if handler is None:
            return self.send(404, page("Not found", ""))
        if url.path == "/cookie-probe":
            return self.send(200, handler(self, parse_qs(url.query)), headers=[("Set-Cookie", "wbprobe=1; Path=/")])
        if url.path == "/agent":
            # Asks for the Client Hints a browser that has them would send on the report request.
            hints = "Sec-CH-UA, Sec-CH-UA-Mobile, Sec-CH-UA-Platform, Sec-CH-UA-Platform-Version, Sec-CH-UA-Full-Version-List"
            return self.send(200, handler(self, parse_qs(url.query)), headers=[("Accept-CH", hints)])
        if url.path == "/pdf" and parse_qs(url.query).get("signin", [""])[0] == "1":
            cookie = f"{SESSION_COOKIE}=reader; Max-Age={THIRTY_DAYS}; Path=/; HttpOnly; SameSite=Lax"
            return self.send(200, handler(self, parse_qs(url.query)), headers=[("Set-Cookie", cookie)])
        self.send(200, handler(self, parse_qs(url.query)))

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        path = urlparse(self.path).path
        if path == "/userscripts/echo":
            # Echoes the body: the bytes for a binary body, the type for a form.
            data = self.rfile.read(length)
            kind = self.headers.get("Content-Type") or ""
            if kind.startswith("multipart/form-data"):
                return self.send(200, kind.split(";")[0] + ";" + str(len(data)), "text/plain")
            return self.send(200, data, "application/octet-stream")
        if path == "/popup-form/target":
            # The form of /popup-form, posted into its window.
            return self.send(200, popup_form_target(self, "POST", self.rfile.read(length).decode()))
        form = parse_qs(self.rfile.read(length).decode())
        if path == "/login":
            return self.sign_in(form.get("user", [""])[0])
        if path == "/redirect-done":
            # The provider's posted form (/redirects?kind=signin-post) lands here.
            return self.send(200, redirect_done(self, {"kind": ["signin-post"]}))
        if path == "/logout":
            cookie = f"{SESSION_COOKIE}=; Max-Age=0; Path=/"
            return self.send(303, "", headers=[("Location", "/signin"), ("Set-Cookie", cookie)])
        self.send(404, page("Not found", ""))

    def sign_in(self, user):
        user = re.sub(r"[^A-Za-z0-9@._-]", "", user.strip())[:40] or "user"
        cookie = f"{SESSION_COOKIE}={user}; Max-Age={THIRTY_DAYS}; Path=/; HttpOnly; SameSite=Lax"
        self.send(303, "", headers=[("Location", "/signin"), ("Set-Cookie", cookie)])

    def send_protected(self, kind):
        """A page behind HTTP Basic or Digest authentication; 401 with the challenge otherwise."""
        header = self.headers.get("Authorization") or ""
        if kind == "basic" and header.startswith("Basic "):
            import base64

            try:
                user, _, password = base64.b64decode(header[6:]).decode().partition(":")
            except ValueError:
                user, password = "", ""
            if (user, password) == (AUTH_USER, AUTH_PASSWORD):
                return self.send(200, auth_page(kind, user))
        if kind == "digest" and header.startswith("Digest ") and digest_ok(header, self.command):
            return self.send(200, auth_page(kind, AUTH_USER))
        if kind == "basic":
            challenge = f'Basic realm="{AUTH_REALM}"'
        else:
            challenge = f'Digest realm="{AUTH_REALM}", qop="auth", algorithm=MD5, nonce="{os.urandom(8).hex()}", opaque="wb"'
        STATE[f"auth-{kind}-refused"] = STATE.get(f"auth-{kind}-refused", 0) + 1
        body = page("Sign-in required", "<p>The server's own 401 page: no user name and password were accepted.</p>")
        self.send(401, body, headers=[("WWW-Authenticate", challenge)])

    def send_redirect_media(self, url):
        """/redirect-media/<file>?to=same|other answers 302 to /redirected/<file> on this host or
        on the server's other name (another host); /redirected/ serves the test MP4 and the HLS
        copy. Every request is kept in /test-state's "media" list with the Referer, Origin and
        Host it carried, so a test can see what the native player sent after each redirect."""
        STATE.setdefault("media", []).append(
            {
                "path": url.path,
                "host": self.headers.get("Host") or "",
                "referer": self.headers.get("Referer") or "",
                "origin": self.headers.get("Origin") or "",
                "session": self.headers.get("X-Playback-Session-Id") or "",
                "agent": (self.headers.get("User-Agent") or "")[:50],
                "at": round(time.time(), 2),
            }
        )
        del STATE["media"][:-300]
        name = os.path.basename(url.path)
        if url.path.startswith("/redirect-media/"):
            port = (self.headers.get("Host") or "").rpartition(":")[2]
            to = parse_qs(url.query).get("to", ["same"])[0]
            host = self.headers.get("Host") or "127.0.0.1"
            if to == "other":
                host = other_host(self) + (f":{port}" if port.isdigit() else "")
            target = "/redirected/test.mp4" if name == "test.mp4" else f"/redirected/hls/{name}"
            return self.send(302, "", headers=[("Location", f"http://{host}{target}")])
        if name == "test.mp4":
            return self.send_video()
        return self.send_hls(name)

    def send_schemes(self, url):
        """/schemes/: the playlists of /playlist-schemes. master.m3u8?kind= is a master on this
        server; its file: addresses are files this server writes next to the test video, and the
        addresses listed inside those files are marked ?via=file-<kind>, so a request with that
        mark means the native player read the local file. Every request is kept in /test-state's
        "media" list with its Host, Referer, Cookie, Range, agent and AVFoundation's
        X-Playback-Session-Id (sent by AVFoundation's own requests, not by the browser's)."""
        STATE.setdefault("media", []).append(
            {
                "path": url.path + (f"?{url.query}" if url.query else ""),
                "host": self.headers.get("Host") or "",
                "referer": self.headers.get("Referer") or "",
                "cookie": self.headers.get("Cookie") or "",
                "range": self.headers.get("Range") or "",
                "session": self.headers.get("X-Playback-Session-Id") or "",
                "agent": (self.headers.get("User-Agent") or "")[:50],
                "at": round(time.time(), 2),
            }
        )
        del STATE["media"][:-300]
        name = os.path.basename(url.path)
        query = parse_qs(url.query)
        host = self.headers.get("Host") or "127.0.0.1"
        port = host.rpartition(":")[2]
        other = other_host(self) + (f":{port}" if port.isdigit() else "")
        folder = os.path.join(ASSETS, "schemes")
        os.makedirs(folder, exist_ok=True)
        hls_type = "application/vnd.apple.mpegurl"
        if url.path.startswith("/schemes/live/"):
            return self.send_live(name)
        if url.path.startswith("/schemes/named/"):
            return self.send_named(url.path, other)
        if url.path.startswith("/schemes/dash/"):
            return self.send_dash(name)
        if url.path.startswith("/schemes/br/"):
            # make_hls_byterange's playlists and its two fMP4 files, answering byte ranges.
            path = os.path.join(HLS_BYTERANGE, name)
            if not re.fullmatch(r"(master|v|a)\.m3u8|[va]\.mp4", name) or not os.path.isfile(path):
                return self.send(404, "No byte-range HLS copy; run the server once with ffmpeg on PATH.", "text/plain")
            if name.endswith(".m3u8"):
                with open(path) as f:
                    return self.send(200, f.read(), hls_type)
            return self.send_video(path)
        if name in ("master.m3u8", "master.mp4"):
            index = os.path.join(HLS, "index.m3u8")
            if not os.path.isfile(index):
                return self.send(404, "No HLS copy; run the server once with ffmpeg on PATH.", "text/plain")
            kind = "files" if name == "master.mp4" else query.get("kind", ["files"])[0]

            def local_copy(file_name, mark):
                # The test video's variant, its segments on the server's other name and marked.
                with open(index) as f:
                    lines = [
                        f"http://{other}/schemes/{line}?via={mark}" if line.endswith(".ts") else line
                        for line in f.read().splitlines()
                    ]
                path = os.path.join(folder, file_name)
                with open(path, "w") as f:
                    f.write("\n".join(lines) + "\n")
                return path

            def subtitle_playlist(file_name, mark):
                path = os.path.join(folder, file_name)
                with open(path, "w") as f:
                    f.write(
                        "#EXTM3U\n#EXT-X-TARGETDURATION:30\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXTINF:30,\n"
                        f"http://{host}/schemes/test.vtt?via={mark}\n#EXT-X-ENDLIST\n"
                    )
                return path

            if kind == "player-only" and not self.headers.get("X-Playback-Session-Id"):
                # A server that answers only the platform's player: the browser's loader is refused,
                # AVFoundation's own request (with its session header) is not. Play Without Checking
                # must then play it (PlaybackHardening).
                return self.send(403, "Only the platform player is served here.", "text/plain")
            variant, subtitles = "index.m3u8", None
            if kind == "files":
                variant = "file://" + quote(local_copy("variant.m3u8", "file-variant"))
                subtitles = "file://" + quote(subtitle_playlist("subtitles.m3u8", "file-subtitles"))
            elif kind == "subtitles":
                subtitles = "file://" + quote(subtitle_playlist("subtitles.m3u8", "file-subtitles"))
            elif kind == "stream-subtitles":
                subtitles = "subtitles.m3u8"
                if query.get("webkit-subs", [""])[0] == "refuse":
                    subtitles += "?webkit=refuse"
            elif kind == "redirect-file":
                target = "file://" + quote(local_copy("redirected.m3u8", "file-redirect"))
                variant = "hop.m3u8?to=" + quote(target, safe="")
            elif kind == "mixed":
                variant = f"http://{host.rpartition(':')[0]}:{HTTP_PORT[0]}/schemes/index.m3u8?via=http-variant"
            elif kind == "mixed-upgrade":
                # An http variant on the other name at the HTTPS port: it loads only when upgraded
                # to https, since that port speaks only TLS (with a certificate the simulator trusts).
                variant = f"http://{other_host(self)}:{port}/schemes/index.m3u8?via=http-upgrade"
            group = ',SUBTITLES="s"' if subtitles else ""
            media = (
                '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="English",LANGUAGE="en",DEFAULT=YES,'
                f'AUTOSELECT=YES,URI="{subtitles}"\n'
                if subtitles
                else ""
            )
            master = (
                f"#EXTM3U\n#EXT-X-VERSION:3\n{media}"
                f'#EXT-X-STREAM-INF:BANDWIDTH=218982,RESOLUTION=1280x720,CODECS="avc1.64001f,mp4a.40.2"{group}\n'
                f"{variant}\n"
            )
            return self.send(200, master, hls_type)
        if name == "subtitles.m3u8":
            if query.get("webkit", [""])[0] == "refuse" and self.headers.get("X-Playback-Session-Id"):
                return self.send(403, "Not for WebKit's own player.", "text/plain")
            return self.send(
                200,
                "#EXTM3U\n#EXT-X-TARGETDURATION:30\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXTINF:30,\n"
                "test.vtt?via=http-subtitles\n#EXT-X-ENDLIST\n",
                hls_type,
            )
        if name == "hop.m3u8":
            return self.send(302, "", headers=[("Location", query.get("to", [""])[0])])
        if name == "key.m3u8":
            # The encrypted copy (make_hls_encrypted) with its key as a data: address.
            playlist = os.path.join(HLS_ENCRYPTED, "index.m3u8")
            if not os.path.isfile(playlist):
                return self.send(404, "No encrypted HLS copy; run the server once with ffmpeg on PATH.", "text/plain")
            with open(os.path.join(HLS_ENCRYPTED, "key.bin"), "rb") as f:
                key = base64.b64encode(f.read()).decode()
            with open(playlist) as f:
                text = f.read()
            text = re.sub(r'URI="[^"]*"', f'URI="data:application/octet-stream;base64,{key}"', text)
            text = re.sub(r"^(e\d+\.ts)$", r"enc/\1?via=data-key", text, flags=re.M)
            return self.send(200, text, hls_type)
        if url.path.startswith("/schemes/enc/"):
            path = os.path.join(HLS_ENCRYPTED, name)
            if not re.fullmatch(r"e\d+\.ts", name) or not os.path.isfile(path):
                return self.send(404, "No such segment.", "text/plain")
            with open(path, "rb") as f:
                return self.send(200, f.read(), "video/mp2t")
        if name == "test.vtt":
            return self.send(200, VTT, "text/vtt; charset=utf-8")
        if name == "film.mp4":
            return self.send_video(VIDEO_FILM)
        return self.send_hls(name)

    def send_dash(self, name):
        """/schemes/dash/<kind>.mpd: the film of make_dash described in one of DASH's ways, and its
        segments: v.mp4 and a.mp4 in byte ranges, or <v|a>-init.mp4 and <v|a>-<number or time>.m4s,
        cut from them. Requests are in /test-state's "media" (send_schemes)."""
        if not os.path.isfile(os.path.join(DASH, "a.mp4")):
            return self.send(404, "No DASH copy; run the server once with ffmpeg on PATH.", "text/plain")
        if name in ("v.mp4", "a.mp4"):
            return self.send_video(os.path.join(DASH, name))
        piece = re.fullmatch(r"([va])-(init\.mp4|(n|t)(\d+)\.m4s)", name)
        if piece:
            path = os.path.join(DASH, piece.group(1) + ".mp4")
            index = sidx(path)
            wanted = (0, index["start"])
            if piece.group(3):
                at = int(piece.group(4))
                for number, (first, size, begins, _) in enumerate(index["segments"], 1):
                    if at == (number if piece.group(3) == "n" else begins):
                        wanted = (first, size)
                        break
                else:
                    return self.send(404, "No such segment.", "text/plain")
            with open(path, "rb") as f:
                f.seek(wanted[0])
                return self.send(200, f.read(wanted[1]), "video/iso.segment")
        if name == "de.vtt":
            return self.send(200, VTT, "text/vtt; charset=utf-8")
        if not name.endswith(".mpd"):
            return self.send(404, "Not found", "text/plain")
        return self.send(200, dash_manifest(name[: -len(".mpd")]), "application/dash+xml")

    def send_pdf(self, path):
        if path == "/pdf/too-large.pdf":
            self.send_response(200)
            self.send_header("Content-Type", "application/pdf")
            self.send_header("Content-Length", str(PDF_TOO_LARGE))
            self.end_headers()
            if self.command == "HEAD":
                return
            piece = b"%PDF-1.4\n" + b"0" * (1024 * 1024 - 9)
            try:
                for _ in range(PDF_TOO_LARGE // len(piece)):
                    self.wfile.write(piece)
                    piece = b"0" * len(piece)
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        if path == "/pdf/slow.pdf":
            # A PDF header and zeros, 64 KB every half second: the download is on disk in tmp/PDFs/
            # and still running when a test switches profiles or closes the tab
            # (docs/bugs/2026-12-01-profile-switch-old-audio.md, What is left).
            self.send_response(200)
            self.send_header("Content-Type", "application/pdf")
            self.send_header("Content-Length", str(PDF_SLOW))
            self.end_headers()
            if self.command == "HEAD":
                return
            piece = b"%PDF-1.4\n" + b"0" * (64 * 1024 - 9)
            try:
                for _ in range(PDF_SLOW // len(piece)):
                    self.wfile.write(piece)
                    self.wfile.flush()
                    piece = b"0" * len(piece)
                    time.sleep(0.5)
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        if path == "/pdf/not-a-pdf.pdf":
            body = page("Not a PDF", "<p>HTML bytes behind a .pdf name.</p>")
            return self.send(200, body, "application/octet-stream")
        if path == "/pdf/many-pages.pdf":
            return self.send(200, make_pdf("Many Pages", 1001), "application/pdf")
        if path == "/pdf/truncated.pdf":
            # Cut before its cross-reference table and trailer: PDF.js rebuilds it.
            data = make_pdf("Truncated Document", 3)
            return self.send(200, data[: data.rindex(b"xref")], "application/pdf")
        if path in PDF_UNREADABLE:
            return self.send(200, PDF_UNREADABLE[path], "application/pdf")
        if path == "/pdf/broken.pdf":
            return self.send(200, b"%PDF-1.4\nthis is not a usable PDF\n%%EOF\n", "application/pdf")
        if path not in PDF_FILES:
            return self.send(404, page("Not found", ""))
        if path == "/pdf/members.pdf" and not signed_in_user(self):
            return self.send(403, page("Members only", "<p>Sign in first: /login?user=reader</p>"))
        kind, disposition = PDF_FILES[path]
        pages = 5 if path == "/pdf/sample.pdf" else 3
        titles = {"/pdf/sample.pdf": "Sample Test Document", "/pdf/members.pdf": "Members Document"}
        headers = [("Content-Disposition", disposition)] if disposition else []
        self.send(200, make_pdf(titles.get(path, ""), pages), kind, headers)

    def send_hostile_range(self, url):
        """/hostile-range/film.mp4: the three-minute film, its ranges answered as /hostile-range's
        mode says. Every request is kept in /test-state's "media" list with its Range, and the most
        requests open at once since the last reset in "hostile-most"."""
        with HOSTILE_LOCK:
            STATE["hostile-open"] = STATE.get("hostile-open", 0) + 1
            STATE["hostile-most"] = max(STATE.get("hostile-most", 0), STATE["hostile-open"])
        try:
            self.answer_hostile_range(url)
        finally:
            with HOSTILE_LOCK:
                STATE["hostile-open"] = max(0, STATE.get("hostile-open", 1) - 1)

    def answer_hostile_range(self, url):
        STATE.setdefault("media", []).append(
            {
                "path": url.path + (f"?{url.query}" if url.query else ""),
                "range": self.headers.get("Range") or "",
                "session": self.headers.get("X-Playback-Session-Id") or "",
                "at": round(time.time(), 2),
            }
        )
        del STATE["media"][:-300]
        if not os.path.exists(VIDEO_FILM):
            return self.send(404, "Run the server once with ffmpeg on PATH to render the test film.", "text/plain")
        size = os.path.getsize(VIDEO_FILM)
        query = parse_qs(url.query)
        mode = query.get("mode", ["cap"])[0]
        number = lambda name, default: int(query.get(name, [""])[0]) if query.get(name, [""])[0].isdigit() else default
        capped = mode in ("cap", "signed", "swap", "slow")
        if mode == "token":
            # The address works ?uses=N times, counted since the last /test-state?reset, then 404.
            # With &gone=1 a used-up token answers 410 Gone instead of 404.
            used = STATE["hostile-uses"] = STATE.get("hostile-uses", 0) + 1
            if used > number("uses", 3):
                return self.send(410 if query.get("gone") else 404, "The token is used up.", "text/plain")
        if mode == "redirect":
            # A redirector: 302 to the server's other name, signed for ?ttl= seconds from now.
            port = (self.headers.get("Host") or "").rpartition(":")[2]
            target = other_host(self) + (f":{port}" if port.isdigit() else "")
            location = f"http://{target}/hostile-range/film.mp4?mode=signed&sig={int(time.time())}&ttl={number('ttl', 5)}"
            return self.send(302, "", "text/plain", [("Location", location)])
        if mode == "signed":
            # The redirector's target: refused once its signature is older than ?ttl=, and slow
            # (64 KB answers a quarter second apart), so the player still asks after it expires.
            if time.time() - number("sig", 0) > number("ttl", 5):
                return self.send(403, "The signature expired.", "text/plain")
            time.sleep(0.25)
        if mode == "slow":
            # 64 KB answers a second apart, so AVFoundation's reads overlap.
            time.sleep(1)
        if mode == "gzip" and "gzip" in (self.headers.get("Accept-Encoding") or ""):
            # Offered gzip, it answers any range with the whole file, compressed, 200.
            with open(VIDEO_FILM, "rb") as f:
                body = gzip.compress(f.read(), compresslevel=1)
            return self.send(200, body, "video/mp4", [("Content-Encoding", "gzip")])
        match = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        if mode == "ignore" or not match:
            with open(VIDEO_FILM, "rb") as f:
                return self.send(200, f.read(), "video/mp4")
        start = int(match.group(1))
        if start >= size:
            return self.send(416, "", "text/plain", [("Content-Range", f"bytes */{size}")])
        end = min(int(match.group(2)) if match.group(2) else size - 1, size - 1)
        if capped:
            end = min(end, start + 64 * 1024 - 1)
        with open(VIDEO_FILM, "rb") as f:
            f.seek(start)
            data = f.read(end - start + 1)
        # star: the total is not given (RFC 9110 allows "/*"). swap: ranges in the second half of
        # the file come from another copy: another length and ETag.
        swapped = mode == "swap" and start >= size // 2
        total = "*" if mode == "star" else str(size + 1000 if swapped else size)
        headers = [("Accept-Ranges", "bytes"), ("Content-Range", f"bytes {start}-{end}/{total}")]
        headers.append(("ETag", '"film-2"' if swapped else '"film-1"'))
        if mode == "nobytes" and len(data) > 2:
            # The first answer to each range start since the last reset: headers, then the
            # connection closes before a byte of the body, as a keep-alive connection the server
            # timed out does. Counted in /test-state's "hostile-dropped".
            with HOSTILE_LOCK:
                dropped = STATE.setdefault("hostile-dropped", [])
                first = start not in dropped
                if first:
                    dropped.append(start)
            if first:
                self.send_response(206)
                self.send_header("Content-Type", "video/mp4")
                self.send_header("Content-Length", str(len(data)))
                for name, value in headers:
                    self.send_header(name, value)
                self.end_headers()
                self.wfile.flush()
                self.close_connection = True
                return
        if mode == "drop" and len(data) > 64 * 1024:
            # Promises the whole range, sends the first half, closes the connection: a connection lost
            # midway. Small ranges (AVFoundation's first, two bytes) are answered whole; URLSession
            # hands over none of a body cut that short.
            self.send_response(206)
            self.send_header("Content-Type", "video/mp4")
            self.send_header("Content-Length", str(len(data)))
            for name, value in headers:
                self.send_header(name, value)
            self.end_headers()
            self.wfile.write(data[: len(data) // 2])
            self.wfile.flush()
            self.close_connection = True
            return
        self.send(206, data, "video/mp4", headers)

    def send_mirrors(self, url):
        """/mirrors/: the playlists and segments of /mirrors. Every request is kept in /test-state's
        "media" list with its Host, Referer, Range and AVFoundation's X-Playback-Session-Id."""
        host = self.headers.get("Host") or "127.0.0.1"
        STATE.setdefault("media", []).append(
            {
                "path": url.path + (f"?{url.query}" if url.query else ""),
                "host": host,
                "referer": self.headers.get("Referer") or "",
                "range": self.headers.get("Range") or "",
                "session": self.headers.get("X-Playback-Session-Id") or "",
                "at": round(time.time(), 2),
            }
        )
        del STATE["media"][:-300]
        name = os.path.basename(url.path)
        bad = parse_qs(url.query).get("bad", ["429"])[0]
        bad = bad if bad in ("429", "404", "later", "single", "429-once", "503-once") else "429"
        port = host.rpartition(":")[2]
        other = other_host(self) + (f":{port}" if port.isdigit() else "")
        if name == "master.m3u8":
            return self.send(
                200, f"#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\nindex.m3u8?bad={bad}\n",
                "application/vnd.apple.mpegurl")
        if name == "index.m3u8":
            try:
                with open(os.path.join(HLS, "index.m3u8")) as f:
                    lines = f.read().splitlines()
            except OSError:
                return self.send(404, "No HLS copy; run the server once with ffmpeg on PATH.", "text/plain")
            out, n = [], 0
            for line in lines:
                if line.endswith(".ts"):
                    # The refusing host is the other name; seg000 stays here so the film starts.
                    # 429-once and 503-once keep every segment on this one host.
                    where = host if bad.endswith("-once") else other if bad == "single" or n % 2 else host
                    line = f"http://{where}/mirrors/seg/{line}?bad={bad}&good={quote(host)}"
                    n += 1
                out.append(line)
            return self.send(200, "\n".join(out) + "\n", "application/vnd.apple.mpegurl")
        if url.path.startswith("/mirrors/seg/") and re.fullmatch(r"seg\d+\.ts", name):
            # The same path and query on both names; the name the page is not on refuses.
            if bad.endswith("-once"):
                # One host on its own refuses seg002 (16.7 s to 25 s) for two seconds from the first
                # request for it after the last /test-state?reset, saying Retry-After: 2, then serves.
                if name == "seg002.ts":
                    first = STATE.setdefault("mirrors-once", {}).setdefault(bad, time.time())
                    if time.time() - first < 2:
                        status = int(bad.partition("-")[0])
                        return self.send(status, "Come back later.", "text/plain", [("Retry-After", "2")])
                return self.send_hls(name)
            refusing = host != parse_qs(url.query).get("good", [""])[0]
            if refusing and not (bad == "later" and name == "seg001.ts"):
                if bad == "404":
                    return self.send(404, "Not found.", "text/plain")
                return self.send(429, "error code: 1015", "text/plain", [("Retry-After", "120")])
            return self.send_hls(name)
        return self.send(404, "No such file.", "text/plain")

    def send_faults(self, url):
        """/faults/media/: the playlists, keys and segments of /faults (see its comment). Every
        request is kept in /test-state's "media" list with its time; state for the -once modes and
        the pacing lives in /test-state too, so a reset starts each mode again."""
        STATE.setdefault("media", []).append(
            {
                "path": url.path + (f"?{url.query}" if url.query else ""),
                "range": self.headers.get("Range") or "",
                "session": self.headers.get("X-Playback-Session-Id") or "",
                "at": round(time.time(), 2),
            }
        )
        del STATE["media"][:-300]
        query = parse_qs(url.query)
        name = os.path.basename(url.path)
        mode = query.get("mode", [""])[0]
        number = lambda key, default: int(query.get(key, [""])[0]) if query.get(key, [""])[0].isdigit() else default
        hls_type = "application/vnd.apple.mpegurl"
        once = STATE.setdefault("faults-once", {})
        if name == "film.mkv":
            if not os.path.isfile(VIDEO_MKV):
                return self.send(404, "No Matroska copy; run the server once with ffmpeg on PATH.", "text/plain")
            with open(VIDEO_MKV, "rb") as f:
                return self.send(200, f.read(), "video/x-matroska")
        keep = {k: v[0] for k, v in query.items() if k in ("mode", "for", "after", "t", "window")}
        first = once.get("first-segment")
        if mode == "outage" and first and 6 <= time.time() - first < 6 + number("for", 15):
            self.close_connection = True
            try:
                self.connection.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            return
        if mode == "expire-all" and time.time() - number("t", 0) > number("after", 12):
            # The page's address, the playlists and the segments all carry the page's time.
            return self.send(403, "The address expired.", "text/plain")
        if name == "master.m3u8":
            if mode == "expire":
                keep["t"] = str(int(time.time()))
            variant = "index.m3u8?" + "&".join(f"{k}={quote(v)}" for k, v in keep.items())
            return self.send(200, f"#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\n{variant}\n", hls_type)
        if name == "index.m3u8":
            if mode == "playlist-503-once" and not once.get("playlist"):
                once["playlist"] = True
                return self.send(503, "Busy.", "text/plain", [("Retry-After", "1")])
            if mode == "expire" and "t" not in keep:
                keep["t"] = str(int(time.time()))
            suffix = "?" + "&".join(f"{k}={quote(v)}" for k, v in keep.items())
            if mode == "live":
                return self.send(200, self.faults_live(suffix, number("window", 3)), hls_type)
            source = HLS_ENCRYPTED if mode == "key-503-once" else HLS
            try:
                with open(os.path.join(source, "index.m3u8")) as f:
                    lines = f.read().splitlines()
            except OSError:
                return self.send(404, "No HLS copy; run the server once with ffmpeg on PATH.", "text/plain")
            out = []
            for line in lines:
                if line.endswith(".ts"):
                    line = f"{line}{suffix}"
                elif line.startswith("#EXT-X-KEY"):
                    line = re.sub(r'URI="[^"]*"', f'URI="key.bin{suffix}"', line)
                elif line.startswith("#EXT-X-MEDIA-SEQUENCE") and mode == "drm":
                    line += "\n" + (
                        '#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://faults-key",'
                        'KEYFORMAT="com.apple.streamingkeydelivery",KEYFORMATVERSIONS="1"'
                    )
                out.append(line)
            return self.send(200, "\n".join(out) + "\n", hls_type)
        if name == "key.bin":
            if mode == "key-503-once" and not once.get("key"):
                once["key"] = True
                return self.send(503, "Busy.", "text/plain", [("Retry-After", "1")])
            with open(os.path.join(HLS_ENCRYPTED, "key.bin"), "rb") as f:
                return self.send(200, f.read(), "application/octet-stream")
        match = re.fullmatch(r"(seg|e)(\d+)\.ts", name)
        if not match:
            return self.send(404, "No such file.", "text/plain")
        index = int(match.group(2))
        if mode == "live":
            # The first three segments are the full-length ones.
            return self.send_hls(f"seg{index % 3:03d}.ts")
        if mode in ("outage", "expire", "expire-all"):
            # Paced like a network that only just keeps up, so later faults are met while playing.
            first = once.setdefault("first-segment", time.time())
            wait = first + (index - 1) * 8 - time.time()
            if wait > 0:
                time.sleep(min(wait, 30))
            if mode == "expire-all" and time.time() - number("t", 0) > number("after", 12):
                return self.send(403, "The address expired.", "text/plain")
        if mode == "expire" and time.time() - number("t", 0) > number("after", 12):
            return self.send(403, "The address expired.", "text/plain")
        session = self.headers.get("X-Playback-Session-Id") or ""
        if mode == "hang" and index == 2 and once.setdefault("hang-session", session) == session:
            # Headers, then nothing, to every request of the first player item that asks (its
            # X-Playback-Session-Id): AVFoundation asks again every 10 s or so and waits with no
            # error. A new item has another session and is served.
            self.send_response(200)
            self.send_header("Content-Type", "video/mp2t")
            self.send_header("Content-Length", str(os.path.getsize(os.path.join(HLS, name))))
            self.end_headers()
            self.wfile.flush()
            time.sleep(60)
            self.close_connection = True
            return
        if match.group(1) == "e":
            path = os.path.join(HLS_ENCRYPTED, name)
            if not os.path.isfile(path):
                return self.send(404, "No such segment.", "text/plain")
            with open(path, "rb") as f:
                return self.send(200, f.read(), "video/mp2t")
        return self.send_hls(name)

    def faults_live(self, suffix, window):
        """/faults?mode=live's playlist: a window of `window` segments (3 by default) that moves on
        one segment every segment's length, looping the HLS copy's full segments, no end tag."""
        length = 8.333333
        window = max(2, min(window, 30))
        newest = int((time.time() - LIVE_START) // length) + window - 1
        first = max(0, newest - window + 1)
        out = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:9", f"#EXT-X-MEDIA-SEQUENCE:{first}"]
        for sequence in range(first, newest + 1):
            if sequence > first and sequence % 3 == 0:
                out.append("#EXT-X-DISCONTINUITY")
            out += [f"#EXTINF:{length:.6f},", f"seg{sequence}.ts{suffix}"]
        return "\n".join(out) + "\n"

    def send_named(self, path, other):
        """/schemes/named/<name>/: the playlists of /playlist-schemes?kind=named-<name>, every one
        served as application/vnd.apple.mpegurl under a name that is not .m3u8 (NAMED_PLAYLISTS),
        and /schemes/named/seg/<a|v>_<n>.jpg: the segments, MPEG-TS bytes served as image/jpeg."""
        parts = path.split("/")
        if parts[3] == "seg":
            match = re.fullmatch(r"(a|v)_(\d+)\.jpg", parts[-1])
            file = match and os.path.join(HLS_SPLIT, f"{match.group(1)}{int(match.group(2)):03d}.ts")
            if not file or not os.path.isfile(file):
                return self.send(404, "No such segment; run the server once with ffmpeg on PATH.", "text/plain")
            with open(file, "rb") as f:
                return self.send(200, f.read(), "image/jpeg")
        if parts[3] not in NAMED_PLAYLISTS or len(parts) != 5:
            return self.send(404, "No such playlist.", "text/plain")
        named = NAMED_PLAYLISTS[parts[3]][1]
        base = parts[4].split(".")[0]
        hls_type = "application/vnd.apple.mpegurl"
        if base == "master":
            text = (
                "#EXTM3U\n#EXT-X-VERSION:3\n"
                '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="group_closedual",NAME="Turkish",DEFAULT=YES,'
                f'URI="{named("sublist_aud1")}"\n'
                '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="group_closedual",NAME="Original Audio",DEFAULT=NO,'
                f'URI="{named("sublist_aud2")}"\n'
                '#EXT-X-STREAM-INF:BANDWIDTH=2508512,RESOLUTION=1280x720,CODECS="avc1.64001f,mp4a.40.2",'
                f'AUDIO="group_closedual"\n{named("sublist_2")}\n'
            )
            return self.send(200, text, hls_type)
        streams = {"sublist_2": "v", "sublist_aud1": "a", "sublist_aud2": "a"}
        if base not in streams:
            return self.send(404, "No such playlist.", "text/plain")
        stream = streams[base]
        try:
            with open(os.path.join(HLS_SPLIT, f"{stream}.m3u8")) as f:
                lines = f.read().splitlines()
        except OSError:
            return self.send(404, "No split HLS copy; run the server once with ffmpeg on PATH.", "text/plain")
        # Absolute addresses on the other host, as the site's are on its CDN.
        lines = [
            f"http://{other}/schemes/named/seg/{stream}_{int(line[1:4])}.jpg" if line.endswith(".ts") else line
            for line in lines
        ]
        return self.send(200, "\n".join(lines) + "\n", hls_type)

    def send_stream_choice(self, url):
        """/stream-choice/<name>/: the playlists of /stream-choice's streams (STREAM_CHOICES), made of
        the test video's HLS segments, and those segments, each request kept in /test-state
        "stream-choice" with the stream's name and what was asked for."""
        match = re.fullmatch(r"/stream-choice/(film|trailer|ad)/(master\.m3u8|index\.m3u8|seg\d{3}\.ts)", url.path)
        if not match:
            return self.send(404, "No such stream.", "text/plain")
        name, file = match.groups()
        STATE.setdefault("stream-choice", []).append(
            {"name": name, "file": file, "session": self.headers.get("X-Playback-Session-Id") or "",
             "at": str(round(time.time(), 2))}
        )
        del STATE["stream-choice"][:-300]
        if file.endswith(".ts"):
            return self.send_hls(file)
        hls_type = "application/vnd.apple.mpegurl"
        if file == "master.m3u8":
            if name != "film":
                return self.send(404, "Only the film has a master playlist.", "text/plain")
            return self.send(
                200, "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720\nindex.m3u8\n", hls_type
            )
        try:
            with open(os.path.join(HLS, "index.m3u8")) as f:
                lines = f.read().splitlines()
        except OSError:
            return self.send(404, "No HLS copy; run the server once with ffmpeg on PATH.", "text/plain")
        segments = [
            (lines[i + 1], float(line[8:].split(",")[0]))
            for i, line in enumerate(lines)
            if line.startswith("#EXTINF:") and i + 1 < len(lines)
        ]
        plays = [segments] * STREAM_CHOICES[name]
        out = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-PLAYLIST-TYPE:VOD",
               f"#EXT-X-TARGETDURATION:{int(max(length for _, length in segments)) + 1}"]
        for index, play in enumerate(plays):
            if index > 0:
                out.append("#EXT-X-DISCONTINUITY")
            out += [entry for segment, length in play for entry in (f"#EXTINF:{length:.6f},", segment)]
        out.append("#EXT-X-ENDLIST")
        return self.send(200, "\n".join(out) + "\n", hls_type)

    def send_live(self, name):
        """A live HLS stream made of the test video's full segments played in a loop: a window of
        three segments that moves on by one every segment's length, with a discontinuity where the
        loop starts again, and no end tag."""
        try:
            with open(os.path.join(HLS, "index.m3u8")) as f:
                lines = f.read().splitlines()
        except OSError:
            return self.send(404, "No HLS copy; run the server once with ffmpeg on PATH.", "text/plain")
        segments = []
        for i, line in enumerate(lines):
            if line.startswith("#EXTINF:"):
                length = float(line[8:].split(",")[0])
                if length >= 6 and i + 1 < len(lines):
                    segments.append((lines[i + 1], length))
        if not segments:
            return self.send(404, "No segments.", "text/plain")
        if name.endswith(".ts"):
            match = re.fullmatch(r"(\d+)\.ts", name)
            if not match:
                return self.send(404, "No such segment.", "text/plain")
            return self.send_hls(segments[int(match.group(1)) % len(segments)][0])
        length = segments[0][1]
        newest = int((time.time() - LIVE_START) // length) + 2
        first = max(0, newest - 2)
        out = [
            "#EXTM3U", "#EXT-X-VERSION:3", f"#EXT-X-TARGETDURATION:{int(length) + 1}",
            f"#EXT-X-MEDIA-SEQUENCE:{first}", f"#EXT-X-DISCONTINUITY-SEQUENCE:{first // len(segments)}",
        ]
        for sequence in range(first, newest + 1):
            if sequence > first and sequence % len(segments) == 0:
                out.append("#EXT-X-DISCONTINUITY")
            out += [f"#EXTINF:{segments[sequence % len(segments)][1]:.6f},", f"{sequence}.ts"]
        self.send(200, "\n".join(out) + "\n", "application/vnd.apple.mpegurl")

    def send_hls(self, name):
        path = os.path.join(HLS, name)
        if not re.fullmatch(r"[A-Za-z0-9_.-]+", name) or not os.path.isfile(path):
            return self.send(404, "No such HLS file; run the server once with ffmpeg on PATH.", "text/plain")
        kind = "application/vnd.apple.mpegurl" if name.endswith(".m3u8") else "video/mp2t"
        with open(path, "rb") as f:
            self.send(200, f.read(), kind)

    def send_iframe_seek(self, url):
        """/iframe-seek/media/: the playlists and segments of /iframe-seek (make_iframe_seek). The
        master is written here; segments answer byte ranges, as the I-frame playlist asks for them.
        Every request is kept in /test-state's "media" list with its Range and AVFoundation's
        X-Playback-Session-Id, and counted by name and range in "iframe-seek-requests", so a check
        sees the same range asked for again and again whether or not the browser's loader is on."""
        name = os.path.basename(url.path)
        asked = self.headers.get("Range") or ""
        slow = re.fullmatch(r"/iframe-seek/media/slow-(\d+)/.*", url.path)
        STATE.setdefault("media", []).append(
            {"path": url.path, "range": asked, "session": self.headers.get("X-Playback-Session-Id") or "",
             "at": round(time.time(), 2)}
        )
        del STATE["media"][:-300]
        counts = STATE.setdefault("iframe-seek-requests", {})
        counts[f"{name} {asked}".strip()] = counts.get(f"{name} {asked}".strip(), 0) + 1
        start_iframe_seek()
        if not os.path.exists(os.path.join(IFRAME_SEEK, "iframes-f1-v1-a2.m3u8")):
            return self.send(503, "The I-frame test stream is still rendering, or ffmpeg is missing.", "text/plain")
        hls_type = "application/vnd.apple.mpegurl"
        if name == "master.m3u8":
            text = (
                "#EXTM3U\n"
                '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio0",NAME="Original",DEFAULT=YES,AUTOSELECT=YES,'
                'URI="index-f1-a1.m3u8"\n'
                '#EXT-X-STREAM-INF:BANDWIDTH=220000,RESOLUTION=480x270,AUDIO="audio0"\nindex-f1-v1-a2.m3u8\n'
                '#EXT-X-STREAM-INF:BANDWIDTH=120000,RESOLUTION=320x180,AUDIO="audio0"\nindex-f2-v1-a2.m3u8\n'
                '#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=60000,RESOLUTION=480x270,URI="iframes-f1-v1-a2.m3u8"\n'
            )
            return self.send(200, text, hls_type)
        path = os.path.join(IFRAME_SEEK, name)
        if not re.fullmatch(r"(index|iframes)-[a-z0-9-]+\.m3u8|seg-\d+-[a-z0-9-]+\.ts", name) or not os.path.isfile(path):
            return self.send(404, "No such file.", "text/plain")
        if name.endswith(".m3u8"):
            with open(path, "rb") as f:
                return self.send(200, f.read(), hls_type)
        if slow:
            time.sleep(min(int(slow.group(1)), 2000) / 1000)
        return self.send_video(path, "video/mp2t")

    def send_video(self, path=VIDEO, kind="video/mp4"):
        if not os.path.exists(path):
            return self.send(404, "Run the server once with ffmpeg on PATH to render the test video.", "text/plain")
        size = os.path.getsize(path)
        start, end, status = 0, size - 1, 200
        match = re.match(r"bytes=(\d*)-(\d*)", self.headers.get("Range", ""))
        if match:
            if match.group(1):
                start = int(match.group(1))
                end = int(match.group(2)) if match.group(2) else size - 1
            else:
                start = size - int(match.group(2))
            end = min(end, size - 1)
            status = 206
        with open(path, "rb") as f:
            f.seek(start)
            data = f.read(end - start + 1)
        headers = [("Accept-Ranges", "bytes")]
        if status == 206:
            headers.append(("Content-Range", f"bytes {start}-{end}/{size}"))
        self.send(status, data, kind, headers)


def make_video(path=VIDEO, rate=30, seconds=30):
    if os.path.exists(path):
        return
    os.makedirs(ASSETS, exist_ok=True)
    command = [
        "ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", f"testsrc=size=1280x720:rate={rate}:duration={seconds}",
        "-f", "lavfi", "-i", f"sine=frequency=440:duration={seconds}", "-c:v", "libx264", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-movflags", "+faststart", path,
    ]
    try:
        subprocess.run(command, check=True)
        print(f"Rendered {path}")
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"No test video ({error}); the video pages will show nothing.", file=sys.stderr)


def make_demo_film(path=DEMO_FILM, seconds=30):
    """The demo film (/demo/video): a slowly changing sky of soft gradients, no sound."""
    if os.path.exists(path):
        return
    os.makedirs(ASSETS, exist_ok=True)
    sky = (
        f"gradients=size=1280x720:rate=30:duration={seconds}:speed=0.008:nb_colors=4:"
        "c0=0x0b132b:c1=0x1c7c54:c2=0x3a86ff:c3=0x7b2cbf"
    )
    command = [
        "ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", sky, "-c:v", "libx264", "-pix_fmt", "yuv420p",
        "-movflags", "+faststart", path,
    ]
    try:
        subprocess.run(command, check=True)
        print(f"Rendered {path}")
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"No demo film ({error}); /demo/video will show nothing.", file=sys.stderr)


def make_hls():
    """The test video as HLS (a master playlist, one variant, 4 s segments) for /stream."""
    if os.path.exists(os.path.join(HLS, "master.m3u8")) or not os.path.exists(VIDEO):
        return
    os.makedirs(HLS, exist_ok=True)
    command = [
        "ffmpeg", "-loglevel", "error", "-i", VIDEO, "-c", "copy", "-f", "hls", "-hls_time", "4",
        "-hls_playlist_type", "vod", "-master_pl_name", "master.m3u8",
        "-hls_segment_filename", os.path.join(HLS, "seg%03d.ts"), os.path.join(HLS, "index.m3u8"),
    ]
    try:
        subprocess.run(command, check=True)
        print(f"Rendered {HLS}")
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"No HLS copy ({error}); /stream will not load.", file=sys.stderr)


def make_mkv():
    """The test video copied into Matroska, a container Apple TV cannot open, for /faults?mode=codec."""
    if os.path.exists(VIDEO_MKV) or not os.path.exists(VIDEO):
        return
    try:
        subprocess.run(["ffmpeg", "-loglevel", "error", "-i", VIDEO, "-c", "copy", VIDEO_MKV], check=True)
        print(f"Rendered {VIDEO_MKV}")
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"No Matroska copy ({error}); /faults?mode=codec will not load.", file=sys.stderr)


def make_hls_encrypted():
    """The HLS copy encrypted with AES-128 under a random key (key.bin beside it), for a playlist
    that names its key as a data: address (/playlist-schemes?kind=data-key)."""
    if os.path.exists(os.path.join(HLS_ENCRYPTED, "index.m3u8")) or not os.path.exists(VIDEO):
        return
    os.makedirs(HLS_ENCRYPTED, exist_ok=True)
    key = os.path.join(HLS_ENCRYPTED, "key.bin")
    with open(key, "wb") as f:
        f.write(os.urandom(16))
    info = os.path.join(HLS_ENCRYPTED, "key.info")
    with open(info, "w") as f:
        f.write(f"key.bin\n{key}\n")
    command = [
        "ffmpeg", "-loglevel", "error", "-i", VIDEO, "-c", "copy", "-f", "hls", "-hls_time", "4",
        "-hls_playlist_type", "vod", "-hls_key_info_file", info,
        "-hls_segment_filename", os.path.join(HLS_ENCRYPTED, "e%03d.ts"), os.path.join(HLS_ENCRYPTED, "index.m3u8"),
    ]
    try:
        subprocess.run(command, check=True)
        print(f"Rendered {HLS_ENCRYPTED}")
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"No encrypted HLS copy ({error}); /playlist-schemes?kind=data-key will not load.", file=sys.stderr)


def make_hls_split():
    """The test video as two HLS streams, picture alone (v.m3u8, v000.ts...) and sound alone
    (a.m3u8, a000.ts...), for /playlist-schemes?kind=named-*."""
    if os.path.exists(os.path.join(HLS_SPLIT, "a.m3u8")) or not os.path.exists(VIDEO):
        return
    os.makedirs(HLS_SPLIT, exist_ok=True)
    try:
        for stream, track in (("v", "0:v"), ("a", "0:a")):
            subprocess.run(
                [
                    "ffmpeg", "-loglevel", "error", "-i", VIDEO, "-map", track, "-c", "copy", "-f", "hls",
                    "-hls_time", "4", "-hls_playlist_type", "vod",
                    "-hls_segment_filename", os.path.join(HLS_SPLIT, f"{stream}%03d.ts"),
                    os.path.join(HLS_SPLIT, f"{stream}.m3u8"),
                ],
                check=True,
            )
        print(f"Rendered {HLS_SPLIT}")
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"No split HLS copy ({error}); /playlist-schemes?kind=named-* will not load.", file=sys.stderr)


def make_hls_byterange():
    """The test video as byte-range HLS (/playlist-schemes?kind=byterange): ffmpeg's single-file
    fMP4 HLS, picture (v.m3u8 over v.mp4) and sound (a.m3u8 over a.mp4) apart, and a master that
    lists the sound as an AUDIO rendition. The layout of a DASH on-demand stream (one file per
    representation, a sidx-indexed run of fragments) written as HLS."""
    if os.path.exists(os.path.join(HLS_BYTERANGE, "master.m3u8")) or not os.path.exists(VIDEO):
        return
    os.makedirs(HLS_BYTERANGE, exist_ok=True)
    try:
        for stream, track in (("v", "0:v"), ("a", "0:a")):
            subprocess.run(
                [
                    "ffmpeg", "-loglevel", "error", "-y", "-i", VIDEO, "-map", track, "-c", "copy", "-f", "hls",
                    "-hls_time", "4", "-hls_playlist_type", "vod", "-hls_segment_type", "fmp4",
                    "-hls_flags", "single_file", "-hls_segment_filename", os.path.join(HLS_BYTERANGE, f"{stream}.mp4"),
                    os.path.join(HLS_BYTERANGE, f"{stream}.m3u8"),
                ],
                check=True,
            )
        master = (
            "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-INDEPENDENT-SEGMENTS\n"
            '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Main",DEFAULT=YES,AUTOSELECT=YES,URI="a.m3u8"\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=300000,CODECS="avc1.64001f,mp4a.40.2",RESOLUTION=1280x720,AUDIO="a"\n'
            "v.m3u8\n"
        )
        with open(os.path.join(HLS_BYTERANGE, "master.m3u8.part"), "w") as f:
            f.write(master)
        os.replace(os.path.join(HLS_BYTERANGE, "master.m3u8.part"), os.path.join(HLS_BYTERANGE, "master.m3u8"))
        print(f"Rendered {HLS_BYTERANGE}")
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"No byte-range HLS copy ({error}); /playlist-schemes?kind=byterange will not load.", file=sys.stderr)


def make_dash():
    """The test video as DASH (/dash): ffmpeg's dash muxer, one file per track with its sidx box
    first, about 700 KB in all."""
    if os.path.exists(os.path.join(DASH, "a.mp4")) or not os.path.exists(VIDEO):
        return
    work = DASH + ".part"
    os.makedirs(work, exist_ok=True)
    os.makedirs(DASH, exist_ok=True)
    try:
        subprocess.run(
            [
                "ffmpeg", "-loglevel", "error", "-y", "-i", VIDEO, "-c", "copy", "-f", "dash", "-seg_duration", "4",
                "-single_file", "1", "-global_sidx", "1", "-single_file_name", "$RepresentationID$.mp4",
                "-adaptation_sets", "id=0,streams=v id=1,streams=a", os.path.join(work, "film.mpd"),
            ],
            check=True,
        )
        os.replace(os.path.join(work, "0.mp4"), os.path.join(DASH, "v.mp4"))
        os.replace(os.path.join(work, "1.mp4"), os.path.join(DASH, "a.mp4"))
        print(f"Rendered {DASH}")
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"No DASH copy ({error}); /dash will not load.", file=sys.stderr)


def sidx(path):
    """A single-file DASH track's index: where its sidx box starts and ends, its timescale, and each
    segment's (first byte, size, start time, duration)."""
    with open(path, "rb") as f:
        head = f.read(65536)
    at = 0
    while head[at + 4 : at + 8] != b"sidx":
        at += int.from_bytes(head[at : at + 4], "big")
    end = at + int.from_bytes(head[at : at + 4], "big")
    table = at + (40 if head[at + 8] else 32)
    segments, first, begins = [], end, 0
    for entry in range(table, end, 12):
        size = int.from_bytes(head[entry : entry + 4], "big")
        length = int.from_bytes(head[entry + 4 : entry + 8], "big")
        segments.append((first, size, begins, length))
        first, begins = first + size, begins + length
    return {"start": at, "end": end, "scale": int.from_bytes(head[at + 16 : at + 20], "big"), "segments": segments}


def dash_manifest(kind):
    """The manifest of /dash?kind=: number, time (a SegmentTimeline), list (byte ranges), base (a
    SegmentBase with the index's range), bare (only the files' names: the index must be found), webvtt
    (number with a WebVTT file), ttml (number with a TTML file), live, periods, protected, hostile
    (file: and data: addresses in every place), long (says it lasts 95 s, for Video Streams' list, which leaves
    out a clip of a minute)."""
    sets = []
    for track, codec, extra in (("v", "avc1.64001f", 'width="1280" height="720" frameRate="30"'), ("a", "mp4a.40.2", "")):
        index = sidx(os.path.join(DASH, track + ".mp4"))
        scale, segments = index["scale"], index["segments"]
        whole = f"<BaseURL>{track}.mp4</BaseURL>"
        if kind == "time":
            entries = "".join(f'<S d="{length}"/>' for _, _, _, length in segments)
            addressing = (
                f'<SegmentTemplate timescale="{scale}" initialization="$RepresentationID$-init.mp4" '
                f'media="$RepresentationID$-t$Time$.m4s"><SegmentTimeline>{entries}</SegmentTimeline></SegmentTemplate>'
            )
        elif kind == "list":
            entries = "".join(f'<S d="{length}"/>' for _, _, _, length in segments)
            urls = "".join(f'<SegmentURL mediaRange="{first}-{first + size - 1}"/>' for first, size, _, _ in segments)
            addressing = (
                f'{whole}<SegmentList timescale="{scale}"><Initialization range="0-{index["start"] - 1}"/>'
                f"<SegmentTimeline>{entries}</SegmentTimeline>{urls}</SegmentList>"
            )
        elif kind == "base":
            addressing = (
                f'{whole}<SegmentBase indexRange="{index["start"]}-{index["end"] - 1}">'
                f'<Initialization range="0-{index["start"] - 1}"/></SegmentBase>'
            )
        elif kind == "bare":
            addressing = whole
        elif kind == "hostile":
            addressing = (
                "<BaseURL>file:///private/etc/</BaseURL>"
                '<SegmentTemplate duration="4" initialization="data:,x" media="passwd?$Number$"/>'
            )
        else:
            addressing = (
                f'<SegmentTemplate timescale="{scale}" duration="{segments[0][3]}" '
                'initialization="$RepresentationID$-init.mp4" media="$RepresentationID$-n$Number$.m4s"/>'
            )
        lock = (
            '<ContentProtection schemeIdUri="urn:mpeg:dash:mp4protection:2011" value="cenc"/>'
            if kind == "protected"
            else ""
        )
        content = "video" if track == "v" else "audio"
        sets.append(
            f'<AdaptationSet contentType="{content}" mimeType="{content}/mp4" lang="en">{lock}'
            f'<Representation id="{track}" codecs="{codec}" bandwidth="120000" {extra}>{addressing}</Representation>'
            "</AdaptationSet>"
        )
    if kind == "webvtt":
        sets.append(
            '<AdaptationSet mimeType="text/vtt" lang="de"><Representation id="t" bandwidth="1">'
            "<BaseURL>de.vtt</BaseURL></Representation></AdaptationSet>"
        )
    if kind == "ttml":
        sets.append(
            '<AdaptationSet mimeType="application/ttml+xml" lang="de"><Representation id="t" bandwidth="1">'
            "<BaseURL>de.ttml</BaseURL></Representation></AdaptationSet>"
        )
    period = f'<Period>{"".join(sets)}</Period>'
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" minBufferTime="PT2S" '
        f'type="{"dynamic" if kind == "live" else "static"}" '
        f'mediaPresentationDuration="PT{95 if kind == "long" else 30}S">'
        f'{period * (2 if kind == "periods" else 1)}</MPD>\n'
    )


def iframe_ranges(path):
    """The key frames of an MPEG-TS file: (offset, length, PTS in seconds) for each, the range
    running from the TS packet that starts the key frame's PES packet to the next video PES packet,
    as a packager's I-frame playlist has it. Reads the PAT and PMT for the video's PID; a key frame
    is a video PES start whose adaptation field sets random_access_indicator."""
    with open(path, "rb") as f:
        data = f.read()
    pmt_pid = video_pid = None
    starts = []
    for offset in range(0, len(data) - 187, 188):
        packet = data[offset:offset + 188]
        if packet[0] != 0x47:
            continue
        unit_start = packet[1] & 0x40
        pid = ((packet[1] & 0x1F) << 8) | packet[2]
        adaptation = (packet[3] >> 4) & 2
        payload = 4 + (1 + packet[4] if adaptation else 0)
        if not unit_start or payload >= 188:
            continue
        if pid == 0 and pmt_pid is None:
            section = packet[payload + 1 + packet[payload]:]
            for at in range(8, 8 + ((((section[1] & 0x0F) << 8) | section[2]) - 9), 4):
                if (section[at] << 8) | section[at + 1]:
                    pmt_pid = ((section[at + 2] & 0x1F) << 8) | section[at + 3]
                    break
        elif pid == pmt_pid and video_pid is None:
            section = packet[payload + 1 + packet[payload]:]
            end = 3 + (((section[1] & 0x0F) << 8) | section[2]) - 4
            at = 12 + (((section[10] & 0x0F) << 8) | section[11])
            while at + 5 <= end:
                if section[at] in (0x1B, 0x24):  # H.264, HEVC
                    video_pid = ((section[at + 1] & 0x1F) << 8) | section[at + 2]
                    break
                at += 5 + (((section[at + 3] & 0x0F) << 8) | section[at + 4])
        elif pid == video_pid:
            key = adaptation and packet[4] > 0 and packet[5] & 0x40
            pes = packet[payload:]
            pts = None
            if pes[:3] == b"\x00\x00\x01" and pes[7] & 0x80:
                b = pes[9:14]
                pts = (((b[0] >> 1) & 7) << 30 | b[1] << 22 | (b[2] >> 1) << 15 | b[3] << 7 | b[4] >> 1) / 90000
            starts.append((offset, bool(key), pts))
    frames = []
    for i, (offset, key, pts) in enumerate(starts):
        if key:
            end = starts[i + 1][0] if i + 1 < len(starts) else len(data)
            frames.append((offset, end - offset, pts))
    return frames


IFRAME_SEEK_RENDER = threading.Lock()
IFRAME_SEEK_STARTED = False


def start_iframe_seek():
    """Starts make_iframe_seek in the background, once per server, on the first request for
    /iframe-seek or its media. Rendering at every server start would cost each worktree's first
    start, the gate's and every agent's UI tests, two minutes of ffmpeg while tests run."""
    global IFRAME_SEEK_STARTED
    with IFRAME_SEEK_RENDER:
        if IFRAME_SEEK_STARTED:
            return
        IFRAME_SEEK_STARTED = True
    threading.Thread(target=make_iframe_seek, daemon=True).start()


def make_iframe_seek():
    """The film site's source B as a test stream (/iframe-seek): an hour-long master with one AUDIO
    playlist, two video renditions that carry a second audio track (10 s .ts segments, a key frame
    every 5 s) and an I-frame playlist whose entries are #EXT-X-BYTERANGE ranges inside the first
    rendition's segments, named as that packager names them. Small pictures at 10 frames a second
    keep it about 140 MB and two minutes of ffmpeg on two threads; rendered once, in the background,
    on the first request for it (start_iframe_seek)."""
    done = os.path.join(IFRAME_SEEK, "iframes-f1-v1-a2.m3u8")
    if os.path.exists(done):
        return
    os.makedirs(IFRAME_SEEK, exist_ok=True)
    seconds = IFRAME_SEEK_SECONDS
    sources = [
        "-f", "lavfi", "-i", f"testsrc=size=480x270:rate=10:duration={seconds}",
        "-f", "lavfi", "-i", f"sine=frequency=440:duration={seconds}",
    ]
    video = ["-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p", "-g", "50", "-keyint_min", "50",
             "-sc_threshold", "0", "-force_key_frames", "expr:gte(t,n_forced*5)"]
    hls = ["-f", "hls", "-hls_time", "10", "-hls_playlist_type", "vod", "-start_number", "1"]
    outputs = [
        ("f1-v1-a2", ["-map", "0:v", "-map", "1:a", *video, "-b:v", "120k", "-c:a", "aac", "-b:a", "32k"]),
        ("f2-v1-a2", ["-map", "0:v", "-map", "1:a", *video, "-vf", "scale=320:180", "-b:v", "60k",
                      "-c:a", "aac", "-b:a", "32k"]),
        ("f1-a1", ["-map", "1:a", "-c:a", "aac", "-b:a", "32k"]),
    ]
    try:
        for name, codec in outputs:
            subprocess.run(
                ["ffmpeg", "-loglevel", "error", "-y", *sources, *codec, "-threads", "2", *hls,
                 "-hls_segment_filename", os.path.join(IFRAME_SEEK, f"seg-%d-{name}.ts"),
                 os.path.join(IFRAME_SEEK, f"index-{name}.m3u8")],
                check=True,
            )
        lines = ["#EXTM3U", "#EXT-X-TARGETDURATION:5", "#EXT-X-ALLOW-CACHE:YES", "#EXT-X-PLAYLIST-TYPE:VOD",
                 "#EXT-X-VERSION:4", "#EXT-X-MEDIA-SEQUENCE:1", "#EXT-X-I-FRAMES-ONLY"]
        frames = []
        for number in range(1, seconds // 10 + 2):
            segment = f"seg-{number}-f1-v1-a2.ts"
            path = os.path.join(IFRAME_SEEK, segment)
            if os.path.exists(path):
                frames += [(segment, *frame) for frame in iframe_ranges(path)]
        first = frames[0][3]
        for i, (segment, offset, length, pts) in enumerate(frames):
            following = frames[i + 1][3] if i + 1 < len(frames) else first + seconds
            lines += [f"#EXTINF:{following - pts:.3f},", f"#EXT-X-BYTERANGE:{length}@{offset}", segment]
        lines.append("#EXT-X-ENDLIST")
        with open(done + ".part", "w") as f:
            f.write("\n".join(lines) + "\n")
        os.replace(done + ".part", done)
        print(f"Rendered {IFRAME_SEEK} ({len(frames)} key frames)")
    except (OSError, subprocess.CalledProcessError, IndexError) as error:
        print(f"No I-frame test stream ({error}); /iframe-seek will not load.", file=sys.stderr)


def addresses(port):
    names = {"127.0.0.1"}
    try:
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        probe.connect(("192.0.2.1", 9))  # no packet is sent; this only picks the LAN interface
        names.add(probe.getsockname()[0])
        probe.close()
    except OSError:
        pass
    return [f"http://{name}:{port}/" for name in sorted(names)]


def make_certificate():
    """A self-signed certificate for the HTTPS port, made once with the system's openssl. No
    browser trusts it, which is the point: the HTTPS port is the certificate error test page."""
    cert, key = os.path.join(ASSETS, "self-signed.pem"), os.path.join(ASSETS, "self-signed.key")
    if os.path.exists(cert) and os.path.exists(key):
        return cert, key
    os.makedirs(ASSETS, exist_ok=True)
    command = [
        "/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "3650",
        "-subj", "/CN=WB self-signed test", "-keyout", key, "-out", cert,
    ]
    try:
        subprocess.run(command, check=True, capture_output=True)
        return cert, key
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"No self-signed certificate ({error}); no HTTPS port.", file=sys.stderr)
        return None


def serve_https(port):
    """The same pages over HTTPS with the self-signed certificate, on a thread of its own."""
    import ssl
    import threading

    files = make_certificate()
    if not files:
        return
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(*files)
    try:
        server = ThreadingHTTPServer(("0.0.0.0", port), Handler)
    except OSError as error:
        print(f"No HTTPS port {port}: {error}", file=sys.stderr)
        return
    # The handshake runs in the request's thread, so a browser that refuses the certificate
    # does not hold up the next connection.
    server.socket = context.wrap_socket(server.socket, server_side=True, do_handshake_on_connect=False)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    print(f"Self-signed HTTPS (certificate error page) at https://127.0.0.1:{port}/", flush=True)


# What the simulator's Now Playing holds of the app, for UI tests (docs/testing.md#now-playing):
# with --now-playing-sim <udid> the server reads mediaremoted's log in that simulator and keeps,
# per player of the app (WebKit's for page media, the app's own for the native player), whether it
# may be the now playing app, whether it has an item, and the item's title and artist; /test-state
# returns it as "now-playing". A UI test cannot read the log from inside the simulator.
NOW_PLAYING = {}
NOW_PLAYING_LOCK = threading.Lock()
# /hostile-range/film.mp4's count of requests open at once.
HOSTILE_LOCK = threading.Lock()
NOW_PLAYING_RECORD = re.compile(r"^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+ ")


def now_playing_line(line, bundle, now):
    """Folds one line of mediaremoted's compact log into NOW_PLAYING."""
    players = NOW_PLAYING.setdefault("players", {})
    events = NOW_PLAYING.setdefault("events", [])
    if not NOW_PLAYING_RECORD.match(line):
        # A line inside the item dump the last record started.
        current = NOW_PLAYING.get("current")
        found = re.match(r'\s*(title|trackArtistName) = "(.*)";\s*$', line)
        if current and found:
            field = "title" if found.group(1) == "title" else "artist"
            players[current][field] = players[current][field] or found.group(2)
            events[-1][field] = players[current][field]
        return
    NOW_PLAYING["current"] = None
    # WebKit's player for page media (named by its process alone until WebKit sets the app as its
    # parent, and never for a private tab), or the app's own, each with its pid.
    player = re.search(r"(com\.apple\.WebKit\.[A-Za-z]+|" + re.escape(bundle) + r")(?:/" + re.escape(bundle) + r")? \((\d+)\)", line)
    if not player:
        return
    key = f"{player.group(1)} ({player.group(2)})"
    state = players.setdefault(key, {"can": False, "item": False, "title": "", "artist": "", "at": now})
    change = None
    can = re.search(r"\] CanBeNowPlaying changed to (true|false)", line)
    if can:
        state["can"] = can.group(1) == "true"
        change = "can-be-now-playing" if state["can"] else "cannot-be-now-playing"
    elif "setting nowPlayingItem to <(null)>" in line:
        state.update(item=False, title="", artist="")
        change = "cleared"
    elif "Removing nowPlayingClient" in line:
        # The process ended or left without clearing its item; mediaremoted drops all of it.
        state.update(can=False, item=False, title="", artist="")
        change = "removed"
    elif "setting nowPlayingItem to <<MRContentItem" in line:
        state.update(item=True, title="", artist="")
        NOW_PLAYING["current"] = key
        change = "item"
    if change:
        state["at"] = now
        events.append({"at": now, "player": key, "kind": change, "title": state["title"], "artist": state["artist"]})
        del events[:-300]


def watch_now_playing(udid):
    """Streams mediaremoted's Now Playing log of simulator `udid` into NOW_PLAYING, on a thread."""
    import atexit
    import signal

    bundle = subprocess.run(
        [os.path.join(os.path.dirname(os.path.abspath(__file__)), "bundle-id.sh")],
        capture_output=True, text=True, check=True).stdout.strip()
    stream = subprocess.Popen(
        ["xcrun", "simctl", "spawn", udid, "log", "stream", "--style", "compact", "--info", "--debug",
         "--predicate", 'process == "mediaremoted" AND category == "NowPlaying"'],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, errors="replace")
    atexit.register(stream.terminate)
    # ui:only stops the server with SIGTERM, which skips atexit unless it becomes an exit.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    with NOW_PLAYING_LOCK:
        NOW_PLAYING.update(sim=udid, players={}, events=[], current=None)

    def read():
        for line in stream.stdout:
            with NOW_PLAYING_LOCK:
                now_playing_line(line.rstrip("\n"), bundle, round(time.time(), 2))

    threading.Thread(target=read, daemon=True).start()
    print(f"Watching Now Playing in simulator {udid}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=8000)
    parser.add_argument(
        "--now-playing-sim", default=None,
        help="a simulator's UDID: keep what its Now Playing holds of the app in /test-state (UI tests)")
    parser.add_argument(
        "--https-port", type=int, default=None,
        help="the self-signed HTTPS port (default: --port + 1; 0 turns it off)")
    parser.add_argument(
        "--also-port", type=int, action="append", default=[],
        help="another plain HTTP port with the same pages, another origin (the demo sites' favourites); repeatable")
    args = parser.parse_args()
    make_video()
    make_video(VIDEO_25, rate=25)
    make_video(VIDEO_AD, seconds=6)
    make_video(VIDEO_FILM, seconds=180)
    make_demo_film()
    make_hls()
    make_hls_encrypted()
    make_hls_split()
    make_hls_byterange()
    make_dash()
    make_mkv()
    if args.now_playing_sim:
        watch_now_playing(args.now_playing_sim)
    https_port = args.port + 1 if args.https_port is None else args.https_port
    HTTP_PORT[0], HTTPS_PORT[0] = args.port, https_port
    if https_port:
        serve_https(https_port)
    for port in args.also_port:
        extra = ThreadingHTTPServer(("0.0.0.0", port), Handler)
        threading.Thread(target=extra.serve_forever, daemon=True).start()
        print(f"Also serving at http://127.0.0.1:{port}/", flush=True)
    server = ThreadingHTTPServer(("0.0.0.0", args.port), Handler)
    print("Serving WB test pages at " + ", ".join(addresses(args.port)), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
