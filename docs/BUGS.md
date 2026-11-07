# Bugs

Problems the owner hit while using the browser, newest first. Each entry
says what happened, what we know, and its status. A fixed bug keeps its
entry with the commit that fixed it. Planned features live in
[`ROADMAP.md`](ROADMAP.md); this file is only for things that misbehave.

## Open

None.

## Fixed

### Typing from the iPhone keyboard loses characters (2026-11-07)

Typing into the search screen from the iPhone's Apple TV keyboard lost
characters at normal speed. The cursor jumped back and forth, and on the
phone, text just typed disappeared and came back. Slow typing worked. The
phone remote's panel was not involved.

- Cause: SwiftUI's `.searchable` set the search bar's text from its
  binding on every update, and the binding lagged the field, so it wrote
  an older string and then the newer one. The iPhone keyboard edits the
  field through a remote text session, and every write sent the field's
  text back to the phone: about two updates per key, some of them older
  than what the phone already showed.
- Evidence: in the simulator, a breakpoint on `-[UISearchBar setText:]`
  logged 20 writes while 85 characters went in
  (`scripts/typing/field-writes.sh`). On the Apple TV, 207 keys sent like
  the iPhone keyboard at 30 ms each made the TV send 279 updates back, 7
  of them to an older text (`scripts/touch/atv.py`, `keys:` step).
- Fix: the search screen uses UIKit's `UISearchController`, and the text
  flows one way, from the field to the results; nothing writes the field
  while you type (`98c3fa4`). After it: no writes in the simulator, no
  updates at all on the TV, and all 207 characters landed.
- The page text prompt (`PageEntryViewController`) never had this: the
  system keyboard edits its own field and the app writes nothing until
  Done (checked with the same breakpoint).

### The TV ignored every press after an install (2026-11-07)

Two processes of the app ran at once after installing over a running app;
the stale one sat in front and ignored input. Not a code bug: the install
procedure now stops the running app first (`9a7e2c4`, `docs/testing.md`).

### Nothing focused after Home in the menu (2026-11-07)

The start page opened with no visible focus and no press moved. Focus had
stayed on the browsing surface under the fading-in start page. Fixed in
`b239828` and properly in the focus work merged in `50d70da` (the covered
surface refuses focus, a guard checks where focus is, 16 simulator focus
tests).
