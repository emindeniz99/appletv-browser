# Full-Screen Player

Full-Screen Player (owner, 2026-11-08, branch `feat/site-fullscreen`, `59d731e`):
Settings > Browsing, This Site > Page and THIS SITE's Site's Player
button choose what a site's own `requestFullscreen` opens: Native Player
(the default) or Site's Player, which leaves the page full screen with the
site's controls, so a player that goes full screen on a double click no
longer opens the native player. A video's `webkitEnterFullscreen`, Play
Video and a held Play/Pause still open it (`FullScreenPlayer`;
[`engine.md`](../../engine.md#video)). Found on the way and fixed: after a page
had been full screen, the menu opened with nothing focused and Menu left
the app (`98415a8`; [`2026-11-08-menu-unfocused-after-full-screen.md`](../../bugs/2026-11-08-menu-unfocused-after-full-screen.md)). Simulator only; not checked on the Apple
TV.
