# Link actions on a held Select

Candidate C5 ([`c05-link-pointer-actions.md`](../candidates/c05-link-pointer-actions.md)):
a held Select over a link opens a menu of what can be done with it, as
touch and hold on a link does in Safari on iOS. Done on `feat/link-actions`.
The inputs are in [`remote-controls.md`](../../remote-controls.md#link-actions).

- **Which link:** in smart focus, the one around the highlighted element,
  only while the highlight is on screen; with the pointer, the one around
  the element under it. The element or its nearest `<a href>` or
  `<area href>` ancestor, out of shadow roots to their hosts
  (`PageFunctions.linkAround`). A frame from another origin is asked in
  that frame, as a click is.
- **The address is WebKit's**, the link's resolved `href` property
  (`PageFunctions.linkAddress`). Only http and https links open the menu;
  `javascript:`, `mailto:`, `tel:`, `data:` and `blob:` do what the hold
  does off a link (`LinkActions`). The scripts run in the pointer world or
  a frame's client world, never the page's.
- **The menu** is tvOS's action sheet: the link's name as its title, its
  address under it. Rows (`LinkActions.rows`): Open in New Tab, Open in New
  Private Tab, Add Bookmark, Save for Later (Remove from Save for Later on a
  saved link), Share…, then Use Pointer (Use Click Only) in smart focus or
  Use Smart Focus with the pointer, and Cancel. Send to Phone and QR Code
  were rows of their own until 2026-11-16 (below). A private
  tab and Guest offer only Open in New Private Tab, so a private tab's link
  never reaches History; Guest and a saved link get no Add Bookmark. A new
  tab opens after this one and is shown, and Back on its first page returns
  here.
- **It opens when Select is let go.** Shown while Select was still down,
  the sheet took the release as a press of its first row and opened the new
  tab by itself (simulator, tvOS 27.2).
- **What changed:** on a link, the hold used to switch the page between
  smart focus and the pointer, or grab with the pointer. That switch is now
  the menu's last row, one hold and one press away; off a link the hold
  works as before. Drag mode's hold and VoiceOver's are unchanged.
- **A link inside something draggable** (`fix/held-select-round`): with
  the pointer, a move of 24 points while Select is held grabs and drags
  it, as before; let go without the move, it gets the menu
  (`LinkActions.holdBecomesGrab`). First built, the menu always won and a
  carousel of linked cards could no longer be dragged.
- **Send to Phone uses the same lookup.** Before, a link in a frame from
  another origin was never found, and with the highlight in such a frame
  the main frame's last highlighted link could be sent.

Tests: `LinkActionsTests`, 15 cases (the walk through wrappers, named
anchors, shadow roots, `<area>` and SVG links; WebKit's resolved address;
the scheme rule; the name; the rows for normal, private and Guest tabs,
Add Bookmark, the switch row, the holds that open no menu, and the
move that turns the pointer's hold into a grab). The carousel is test page
13k, checked by hand in the simulator (XCUIRemote cannot move the pointer
while Select is held). UI tests:
`LinkModeTests.testHeldSelectOnALinkOpensItInANewTab` on the new
`/link-actions` page (test page 13i), and
`FocusTransitions.testHoldSelectSwitchesThisPageToThePointerAndBack`,
which now switches through the menu's row. The TV check is item 22f of
[`device-checklist.md`](../../device-checklist.md).

Save for Later came with `fix/held-select-round`, after Add Bookmark, by
Share's rule: offered in a private tab, never for Guest (an action sheet
cannot dim a row, so it is left out), Remove from Save for Later when the
link is saved.

**Share… in place of Send to Phone and QR Code** (owner, 2026-11-16,
`fix/owner-picks-1116`): the design review cited the HIG's preference for
short action sheets, and seven actions plus Cancel was long; the owner
agreed to put the two under Share. Share… opens the toolbar's Share menu,
the same code (`presentShareMenu(for:)`), for the link's address instead
of the page's: Add Bookmark, Add to Favorites, Save for Later, Send to
Phone, QR Code and Open in YouTube act on the link, with the private-tab
rules Share already has (the private platter, the private mark on what is
sent, the QR screen's pill). Open in Infuse is not offered, since it asks
the page for its own video. Guest gets Share… too: Share dims what Guest
cannot keep. Tests: `LinkActionsTests.shareHoldsTheSendRows` (the rows in
order, for a normal tab and for Guest) and
`LinkModeTests.testLinkMenuShareActsOnTheLink` (no Send to Phone or QR
Code row; Share… opens Share, whose QR Code shows the link's address).

Not built: Add to Favourites and Play in Native Player from the
comparison's row (Add to Favorites is now in the link's Share menu).

The owner's answers, made through the coordinator on 2026-11-16:

- A held Select on a link inside something draggable: hold and move grabs
  and drags, as before; hold and let go without moving opens the link
  menu, as the iPhone does.
- The pointer switch (Use Pointer, Use Smart Focus) stays the menu's last
  row.
- A private tab offers only Open in New Private Tab, of the two ways to
  open the link.
- No menu under VoiceOver for now: the hold does nothing there, as before.

Commits: `a2d15f6` (the menu, its rules and tests), and the docs commit after it.
