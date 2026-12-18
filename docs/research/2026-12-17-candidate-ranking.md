# The roadmap candidates, ranked for the next batch

Date: 2026-12-17. Read: every file in
[`roadmap/candidates/`](../roadmap/candidates/) (55, C1 to C57), their rows
in the [comparison's candidates table](2026-11-08-comparison.md#candidates),
[`TARGET.md`](../TARGET.md), ROADMAP's Next and Later, the open bugs
(`mise run bugs -- --open`, ten on this day), the done entries up to
2026-12-17 and `main` at `037feb4a`. No code was run.

The ranking weighs what the owner does with the browser most: video sites
(one film site plays through a player in another site's frame), YouTube,
and the phone remote. Friendly defaults count for more than strictness, and
a newer platform feature counts in a candidate's favour. Effort: S is about
2 to 4 agent-hours, M about 6 to 12, L more. "TV" means the work can only be
finished with a check on the Apple TV.

## Update, 2026-12-18

The whole top ten, and C48 from the table below, shipped in
[0.8.0](https://github.com/emindeniz99/appletv-browser/releases/tag/v0.8.0)
on 2026-12-18; their rows are in [Done](#done-overtaken-or-waiting). Each
still has a device checklist item for the Apple TV. The next batch starts
at rank 12 of [Everything else](#everything-else-in-ranked-order).

Later the same day, after 0.8.0, ranks 12 to 17 and 21 landed on `main`:
C8, C32, C9's rest, C51, C39, C44's rest and C43, then ranks 23 and 24:
C52 and C49's rest, then ranks 19, 20 and 22: C2, C46 and C6, built in the
simulator with a stand-in controller and checked on the Apple TV later.
They wait for the next release, and each that needs the Apple TV has a
device checklist item. Only C41 is left in the list, and it is blocked.

## Top 10

1. **C14, subtitles from page players** (the part not built). Read the
   caption lists of JW Player, video.js and PlayerJS, also inside a frame
   from another site, and hand them to the existing WebVTT path.
   - Value: the film site's player sits in a frame, and its subtitles are
     what the native player is missing there.
   - Effort: S to M, about 4 to 8 h. TV: yes, on the film site; a test page
     in the simulator first.
   - Risks: player APIs change between versions; the frame needs the
     frame-world script, not the top page's.
   - Depends on: the per-site iPhone full-screen choice
     (`-WBFullscreenLikeIPhone`, [research](2026-12-13-webkit-video-fullscreen.md)),
     which already makes some players add a `<track>`. Land it first and
     build only for the players it leaves out. `FrameProbe` already
     recognises `.jwplayer`, `.video-js` and `.plyr`.
2. **C23, Skip Intro and Next Episode in another site's frame.** Built for
   the site's own frames on 2026-11-15; a player in a frame from another
   site is not asked.
   - Value: that is exactly where the film site's player lives.
   - Effort: S to M, about 4 to 6 h. TV: yes.
   - Risks: a press inside another site's frame; Trusted Clicks, on by
     default since `917cad05`, makes it count as the user's.
   - Depends on: the frame scripts that C14 uses too; do the two together.
3. **C22, say why a video stays with the site, and Play Stream Address
   from the phone.**
   - Value: one line in full screen (DRM, a `blob:` with no captured
     stream, too short) ends the guessing; pasting a stream address on the
     phone opens it in the native player.
   - Effort: S, about 3 to 5 h. TV: no for the phone half (e2e covers it),
     yes for the wording on real sites.
   - Risks: low. Can't Play This Video already names a format and a
     dropped connection, so reuse its reasons rather than add a second set.
   - Depends on: the phone panel and the native player's loader (Check
     Video Streams).
4. **C20, a chooser of captured streams.** Drop the "a video started"
   prompt: When You Start a Video (2026-11-15) already opens the native
   player by itself. Keep the chooser: a list of the streams the page
   fetched, to pick the film over a pre-roll or a trailer.
   - Value: the film site's pre-rolls and several sources per page.
   - Effort: M, about 6 to 10 h. TV: yes.
   - Risks: medium; an ad stream that looks like the film. Order by
     duration and hide the short ones, as the instant-player work does.
   - Depends on: stream capture and the native-player-instant rules.
5. **C3, pointer auto-hide.** The pointer fades after a few idle seconds
   (not in Scroll or Drag mode); the first Select only brings it back.
   - Value: no arrow over an in-page video or a page being read.
   - Effort: S, about 2 to 3 h. TV: only for the feel.
   - Risks: a swallowed first Select surprises; make it a setting, on by
     default.
   - Depends on: nothing.
6. **C24, Visit This Website Anyway on a certificate error** (the half not
   built; the sign-in prompts and the error page were fixed on 2026-11-08).
   - Value: a NAS, router or printer page on the home network with its own
     certificate opens after a second confirmation.
   - Effort: S to M, about 4 h. TV: no; a self-signed test server in the
     simulator.
   - Risks: a footgun if easy. For this session and host only, never in a
     private tab, never under HTTPS-Only or HSTS, as the comparison wrote.
   - Depends on: the challenge handler that already exists.
7. **C7, key mode per site.** Arrows send ArrowUp, Down, Left and Right
   with repeat, Select sends Enter, for sites with their own TV or keyboard
   layout and short-video feeds.
   - Value: sites built for a TV remote work as they were designed, with no
     pointer.
   - Effort: S to M, about 4 to 6 h. TV: yes, for repeat timing.
   - Risks: a site left in key mode must still let the remote out;
     Play/Pause for the toolbar has to keep working.
   - Depends on: per-site settings (This Site).
8. **C35, address completion from history**, together with the
   walkthrough's finding 15, a first row "Edit current address"
   ([walkthrough](2026-12-16-first-time-walkthrough.md)).
   - Value: fewer letters typed with the Siri Remote; fixing one character
     of an address no longer means typing all of it.
   - Effort: S to M, about 4 to 8 h. TV: no.
   - Risks: the field is tvOS's own (`UISearchController`), so completion
     is a top result row, not text written into the field.
   - Depends on: history and the search screen of 2026-12-05.
9. **C26, block third-party requests per site, with a "video sites"
   preset.**
   - Value: the film site's ad frames and pop-under scripts, beyond what
     the pop-up guard and the redirect block catch.
   - Effort: M, about 8 to 12 h. TV: yes, for compile time.
   - Risks: medium; it breaks a site whose player loads from another host.
     Off by default, per site, so the friendly default stays.
   - Depends on: the content rule lists (three groups of up to 150,000
     rules; a fourth list adds compile time).
10. **C36, only allowed websites for a profile.** The owner said on
    2026-11-16 it will be done, after going public.
    - Value: a profile for a child or a guest that opens only listed sites.
    - Effort: M, about 8 to 12 h. TV: yes, for the final check.
    - Risks: medium; block top-level documents only, or the allowed sites
      lose their own resources. Search must be off unless its engine is
      listed.
    - Depends on: profiles and PINs (done).

Two things push one of these up or down. If the iPhone full-screen work
brings the film site's subtitles on its own, C14 shrinks to a few players
and C23 takes first place. If the owner keeps no LAN devices with their own
certificates, C24 drops out of the ten and C48 (below) comes in.

## Done, overtaken or waiting

These need no decision. Each has its evidence.

| Id | State | Evidence |
| --- | --- | --- |
| C1 | done | [link mode](../roadmap/done/2026-11-09-link-mode.md) |
| C4 | done; on by default since `917cad05` | [trusted clicks](../roadmap/done/2026-11-09-trusted-clicks.md) |
| C5 | done | [link actions](../roadmap/done/2026-11-16-link-actions.md), `2fc1739` |
| C10 | done as a bug fix | [watchdog replay](../bugs/2026-11-08-watchdog-replay-under-player.md) |
| C11, C13 | done | [subtitle delay and frame rate](../roadmap/done/2026-11-09-subtitle-delay-frame-rate.md) |
| C15 | done; a stream's own audio and subtitle options not tried on the TV | [video site pack](../roadmap/done/2026-11-15-video-site-pack.md), `f59bef2` |
| C16 | done | [playback hardening](../roadmap/done/2026-11-09-playback-hardening.md) |
| C18 | done; TV check open | [Siri seek](../roadmap/done/2026-11-16-siri-seek-page.md) |
| C19 | done | [seeking](../roadmap/done/2026-11-15-seeking.md) |
| C21 | done as far as it goes: Infuse; VLC for Apple TV has no play link | [video site pack](../roadmap/done/2026-11-15-video-site-pack.md) |
| C24 | done on 2026-12-18 (Visit This Website Anyway); TV check open | [certificate exception](../roadmap/done/2026-12-18-certificate-visit-anyway.md) |
| C3 | done on 2026-12-18; TV check open | [pointer auto-hide](../roadmap/done/2026-12-18-pointer-auto-hide.md) |
| C7 | done on 2026-12-18; TV check open | [keyboard mode](../roadmap/done/2026-12-18-keyboard-mode.md) |
| C14, C23 | done on 2026-12-18; TV check open | [frame player captions and skip](../roadmap/done/2026-12-18-frame-player-captions-and-skip.md) |
| C20 | done on 2026-12-18 (Video Streams); TV check open | [video streams](../roadmap/done/2026-12-18-video-streams.md) |
| C22 | done on 2026-12-18; TV check open | [why a video stays, Play Stream Address](../roadmap/done/2026-12-18-say-why-video-stays-play-stream-address.md) |
| C26 | done on 2026-12-18; TV check open | [third-party requests](../roadmap/done/2026-12-18-third-party-requests.md) |
| C35 | done on 2026-12-18 | [address completion](../roadmap/done/2026-12-18-address-completion.md) |
| C36 | done on 2026-12-18; TV check open | [allowed websites only](../roadmap/done/2026-12-18-allowed-websites-only.md) |
| C48 | done on 2026-12-18 | [diagnostics extras](../roadmap/done/2026-12-18-diagnostics-extras.md) |
| C8 | done on 2026-12-18, after 0.8.0; TV check open | [dictated addresses](../roadmap/done/2026-12-18-dictated-addresses.md) |
| C9 | done on 2026-12-18, after 0.8.0; TV check open | [Leave This Site](../roadmap/done/2026-12-18-leave-this-site.md) |
| C32 | done on 2026-12-18, after 0.8.0; TV check open | [favourites as web apps](../roadmap/done/2026-12-18-favourites-as-web-apps.md) |
| C39 | done on 2026-12-18, after 0.8.0; TV check open | [desktop mouse mode](../roadmap/done/2026-12-18-desktop-mouse-mode.md) |
| C43 | done on 2026-12-18, after 0.8.0; TV check open | [the round trip](../roadmap/done/2026-12-18-round-trip.md) |
| C44 | done on 2026-12-18, after 0.8.0 | [userscripts hear full screen](../roadmap/done/2026-12-18-userscript-full-screen-listener.md) |
| C49 | done on 2026-12-18, after 0.8.0; TV check open | [Reader typeface and feeds](../roadmap/done/2026-12-18-reader-typeface-and-feeds.md) |
| C52 | done on 2026-12-18, after 0.8.0; TV check open | [remote visualizer](../roadmap/done/2026-12-18-remote-visualizer.md) |
| C2 | done on 2026-12-18, after 0.8.0; TV check open | [game controllers](../roadmap/done/2026-12-18-game-controllers.md) |
| C6 | done on 2026-12-18, after 0.8.0; TV check open | [magnifier](../roadmap/done/2026-12-18-magnifier.md) |
| C46 | done on 2026-12-18, after 0.8.0; TV check open | [Gamepad API for pages](../roadmap/done/2026-12-18-gamepad-api-for-pages.md) |
| C51 | done on 2026-12-18, after 0.8.0; TV check open | [search links](../roadmap/done/2026-12-18-url-scheme-search.md) |
| C25 | done | [blocked page](../roadmap/done/2026-11-15-blocked-page.md), `ae0a617` |
| C27 | done (Let Clicks Through) | [playback hardening](../roadmap/done/2026-11-09-playback-hardening.md) |
| C28, C29 | done | [idle tabs and crash reloads](../roadmap/done/2026-11-15-idle-tabs-crash-reloads.md) |
| C30 | done: Remove History Items (`7c90c85c`) and the history in a phone backup; the candidate file still says retention is open | [history retention](../roadmap/done/2026-12-05-history-retention.md), [phone backup](../roadmap/done/2026-11-10-phone-backup.md) |
| C31, C38 | done; no candidate file | [phone bookmarks](../roadmap/done/2026-11-09-phone-bookmarks.md) |
| C33 | done once the explicit App ID came; open tabs are not on the shelf | [Top Shelf layouts](../roadmap/done/2026-11-12-top-shelf-layouts.md), [explicit App ID](../roadmap/done/2026-11-12-explicit-app-id.md) |
| C37 | done in another form: a return after the TV slept asks for the PIN, not a timer | [easier profile unlock](../roadmap/done/2026-11-15-easier-profile-unlock.md), `018a5e5`, `8cbcf92` |
| C42 | done: every setting is on the phone, home page and On Launch included | [phone settings](../roadmap/done/2026-11-10-phone-settings.md) |
| C47 | done (PDF.js in a sandboxed web view since) | [PDF reader](../roadmap/done/2026-11-15-pdf-reader.md), [PDF.js reader](../roadmap/done/2026-11-15-pdfjs-reader.md) |
| C49 | done but a second typeface and RSS | [reader view](../roadmap/done/2026-11-15-reader-view.md) |
| C50 | done; the candidate file was never updated | [Send Feedback](../roadmap/done/2026-12-05-send-feedback.md) |
| C53 | done: the probe found no WebGPU on the Apple TV | ROADMAP Next step 14, `fdb184e` |
| C55 | done, off by default | [video site pack](../roadmap/done/2026-11-15-video-site-pack.md) |
| C12 | removed by the owner on 2026-11-16 (edge clicks already skip) | its candidate file |
| C17 | overtaken: the `Origin` retry after a 403 was decided against; the rule is never to send it | its candidate file |
| C34 | overtaken: the menu it would customise was removed in stage 6d, and DESIGN.md keeps the toolbar's places fixed | [stage 6d](../roadmap/done/2026-11-15-design-stage-6d-remove-the-menu.md) |
| C45 | overtaken: page translation moved to Firefox's local translator in the web view, and waits ("not yet", owner, 2026-12-05) | [translation plan](../design/2026-11-21-page-translation-plan.md) |
| C40 | left out by the owner ("the phone remote is good enough") | ROADMAP Next step 14 |
| C54, C56, C57 | waiting by the owner's choice (2026-12-05); not ranked up | ROADMAP, "Candidates worth a decision" |

Half done, the rest in the table below: C9 (the teaching hints exist,
`TeachingHints.swift`; the "back out of a single-page site" step does not)
and C44 (`GM_registerMenuCommand` buttons exist, `ScriptCommandsSection.swift`;
full-screen triggers do not).

ROADMAP's line "The top ten there are C24, C10, C11, …" under Candidates
from the comparison is out of date: eight of those eleven are done.

## Everything else, in ranked order

| Rank | Id | What | Effort | TV |
| --- | --- | --- | --- | --- |
| 11 | C48 | Diagnostics: the last captured streams (hosts and paths only) and the app's memory figure; would have helped with both film-site source bugs | S | no |
| 12 | C8 | Dictation clean-up for typed addresses, reusing `SpokenInput`, which already does it for Siri | XS to S | yes: what tvOS 27 dictation leaves in the field |
| 13 | C32 | Favourites as web apps: open full screen without the toolbar, optionally at launch | M | no |
| 14 | C9 | The rest: a "back out of this site" step past a single-page site's pushed history, next to Tab History | S | no |
| 15 | C51 | Document `appletvbrowser://open` and search for launchers and Shortcuts; the README names it only for `simctl` | XS | no |
| 16 | C39 | Desktop mouse mode in the phone panel: hover moves the pointer, wheel scrolls, Pointer Lock | S | no |
| 17 | C44 | The rest: userscript triggers on entering and leaving full screen | S to M | no |
| 18 | C41 | Air mouse from the phone's motion. Blocked today: iOS asks for motion only in a secure context, and the panel arrives over plain HTTP until a hosted loader returns (parked) | M | yes |
| 19 | C2 | Game controllers drive the pointer, scrolling and tabs | M | yes, with a pad |
| 20 | C46 | Gamepad API for page games: check a paired pad reaches `getGamepads()` (present in the runtime, per `engine.md`) | S test | yes, with a pad |
| 21 | C43 | Path and round trip in the panel ("Home network · 7 ms") | S | no |
| 22 | C6 | Magnifier lens under the pointer | M | yes |
| 23 | C52 | Remote visualizer for recordings | S | no |
| 24 | C49 | The rest: a second Reader typeface, RSS | S | no |

## Open bugs come first

ROADMAP's Next puts open bugs ahead of features. Of the ten open on this
day, two are on the film site (source A stuck at 00:00, source B stalling
after a long seek) and one is the Popup Blocker notice that ignores the
remote. If the next batch is about video, those two film-site bugs belong
in it before C14 and C23. Most of the rest need the Apple TV (held
Play/Pause, Control Center, the first Select after a held menu).
