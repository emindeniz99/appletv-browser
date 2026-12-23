# Settings still sends you to "This Site", which is called Website Settings

Status: fixed (67816967, 4c7e2679)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2
simulator, Debug build of main `3bf48350`.

Under Hide Sticky Bars, Settings > Reading says "This Site can choose
differently for one site." No row or screen a viewer passes has that name:
the page menu's row is Website Settings. The Extensions page's text about
"menus in This Site" has the same words in the code; that page was not
opened.

`lint:strings` checks Settings paths
([`2026-12-17-tv-text-names-moved-settings-pages.md`](2026-12-17-tv-text-names-moved-settings-pages.md))
and does not know a panel's old name used in a sentence.

**Fix.** Three texts on the TV (Reading's, the Extensions page's and the toast
after overlays are cleared) and two on the phone (the empty list of websites
and a backup's parts) name Website Settings, or say what they count. The
Extensions page also said there is no toolbar, which there is.

`lint:strings` fails on "This Site" used as a place, and checks a path that
starts at Website Settings as it does one from Settings. "Reset This Site" and
"Block Ads on This Site" are buttons and stay.
