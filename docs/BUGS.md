# Bugs

Problems the owner hit while using the browser, newest first. Each entry
says what happened, what we know, and its status. A fixed bug keeps its
entry with the commit that fixed it. Planned features live in
[`ROADMAP.md`](ROADMAP.md); this file is only for things that misbehave.

## Open

### Typing from the phone remote loses input (2026-11-07)

Typing into a search box or a page's input from the phone remote is
unreliable: characters get lost and entering text on the phone is awkward.

- Not yet reproduced. First find out which path loses text: the phone
  panel's Type box, the TV's text prompt mirrored on the phone, or the
  iPhone's own Apple TV keyboard notification.
- Likely suspects: sending each keystroke as its own message (a lost or
  reordered message drops a character), the TV prompt being replaced while
  the phone still edits it, or focus moving on the TV while text arrives.
- Fix with a test that types quickly from the end-to-end script
  (`scripts/remote/e2e.mjs`) and checks the exact text that lands.

## Fixed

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
