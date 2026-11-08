# Clear Overlays in the menu's GO row

Clear Overlays in the menu's GO row (2026-11-08): once, on the page on
screen, hides the layers a hidden pop-up left over it (backdrops,
dialogs, `body::after`, modal `<dialog>`s, open and on tvOS 27 closed
shadow roots) and unlocks its scrolling, keeping the place of a pinned
body; it spares the page's player, its content and small bars
(`ClearOverlays`). Hide an Element's Up now reaches a backdrop with
`pointer-events: none`
([`engine.md`](../../engine.md#clear-overlays)). Checked in the simulator on
`/stuck-overlay` ([`test-pages.md`](../../test-pages.md) row 24a); not yet on
the Apple TV.
