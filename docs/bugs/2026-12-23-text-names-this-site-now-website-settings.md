# Settings still sends you to "This Site", which is called Website Settings

Status: open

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
