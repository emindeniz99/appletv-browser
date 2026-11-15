# Edit the address from the phone

The owner asked on 2026-11-15 for the phone remote to edit the current
tab's address, as a tap on Safari's address bar on the iPhone shows the
address ready to edit. The panel's Type mode could already open a typed
address or search; it could not start from the one on screen. Done on
`feat/phone-edit-address`. The behaviour is in
[`remote.md`](../../remote.md#the-panel).

- **The empty field names the TV's site** (`example.com`) where it showed
  "Address or search".
- **A tap fills it with the whole address, selected.** Typing replaces it;
  a second tap places the cursor. The selection is made in the focus event
  itself, with the value set by hand first, so it holds on iOS and in a
  window nobody sees (the e2e page).
- **✕ (Clear Text)** empties the field, in English and Turkish.
- **Open loads the edited address in the tab on screen**, Open in New Tab
  in a new one, through the existing `open` command. An untouched fill
  follows the next page on the TV; an edit in progress is kept.
- **Private tabs:** the TV sends no `page` over a private tab, so the field
  fills nothing and shows "Address or search", as the pill shows "Private
  tab" without a title. The address follows the title's rule; no new
  choice was needed. A profile waiting for its PIN sends no `page` either.
- No change to the protocol or the TV's code.

Tests: `checkEditAddress` in the new `scripts/remote/e2e-address.mts`, run
by `e2e-secure.mts` in both tiers (5 checks): the placeholder, the selected
fill, the edit reaching the TV in the same tab, the field emptied after
sending, and a private tab's state filling nothing.

Commits: `ee4a1e7` (the field, its strings and `checkEditAddress`), and
the docs commit after it.
