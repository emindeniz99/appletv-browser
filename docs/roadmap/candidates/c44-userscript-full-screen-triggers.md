# C44: userscript full-screen triggers and menu commands

Area: Other. Row C44 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as the first option below
([`2026-12-18-userscript-full-screen-listener.md`](../done/2026-12-18-userscript-full-screen-listener.md)).
`GM_registerMenuCommand` entries had been buttons in This Site's Script
Commands since 2026-11-07 (`ScriptCommandsSection.swift`;
[`engine.md`](../../engine.md#userscripts-and-extensions)).

**The problem.** A script that hides a site's overlays, or changes the
page while a video plays, needs to know when the video goes full screen.
On the TV that is usually the browser's own video player, which is no
element of the page: the page's `fullscreenchange` never tells it.

**What the managers offer** (their documentation, read 2026-12-18). None
has a full-screen API, grant, `@run-at` value or event.

| Manager | Licence | Closest thing |
| --- | --- | --- |
| Tampermonkey | proprietary (GPL 3 up to 2.9) | `@grant window.onurlchange`: a `urlchange` event with `url`; `GM_addValueChangeListener` returns an id |
| Violentmonkey | MIT | `GM_addValueChangeListener`, its id a string |
| Userscripts (Safari) | GPL 3 | none |
| Greasemonkey 4 | MIT | none |
| ScriptCat | GPL 3 | `GM_addValueChangeListener`, its id a number |

Scripts that react to full screen today listen for `fullscreenchange` and
`webkitfullscreenchange` on the document and read `fullscreenElement`.
Those events reach a script in its own world too, since the worlds share
the DOM, so they keep working here for the page's element full screen.

**Options.**

1. A GM-style listener, `GM_addFullscreenListener(fn)`, with
   `GM_removeFullscreenListener(id)`, shaped like
   `GM_addValueChangeListener`: `fn({ fullscreen, kind })`, `kind` `page`
   or `player`. Taken: one call covers both kinds, the player's changes
   come from the app through the script's own hook, so the page learns
   nothing, and the grant says what the script uses. The id's type is not
   promised, as the managers disagree on it.
2. Dispatch `fullscreenchange` for the player too. Scripts would need no
   change, but an event on the document reaches the page's own listeners,
   which would then read a `fullscreenElement` of null and leave their
   full-screen layout, and the page would learn the player opened by an
   event WebKit never sends.
3. A `@run-at`-like key that runs the script on entering full screen. It
   runs the whole script again on each change, tells nothing on leaving,
   and another manager reading the key falls back to its default and runs
   the script at load.

No code from the managers came in; the name is this browser's own.
