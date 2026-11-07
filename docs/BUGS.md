# Bugs

Problems the owner hit while using the browser, newest first. Each entry
says what happened, what we know, and its status. A fixed bug keeps its
entry with the commit that fixed it. Planned features live in
[`ROADMAP.md`](ROADMAP.md); this file is only for things that misbehave.

## Open

### A thumb brushing the touch surface moves the pointer (2026-11-07)

Pressing the edges of the Siri Remote's clickpad to move the pointer step
by step, the thumb also touches the touch surface, and the pointer slides
away from where the arrows put it.

- Fix in two parts: ignore touch movement just before and during a
  directional press (and make touch less sensitive while arrows are in use),
  and a Settings choice "Touch Surface: Move Pointer / Clicks Only" for
  driving the pointer with the arrows alone.
- Needs the owner's thumb on the real remote to confirm; pyatv cannot brush
  the surface the way a thumb does.

### Peter Lowe's hosts not blocked: ads.tiktok.com, ads.pinterest.com (2026-11-07)

On adblock.turtlecute.org two hosts that Peter Lowe's list names were not
blocked, although the list is on by default and sits in the privacy group.
Not traced yet: check how the converter turns those lines into rules (the
list's `hostformat=adblockplus` syntax, `$third-party`, or the hosts-group
pruning) and whether a later exception cancels them.

### Typing from the phone remote loses input (2026-11-07)

Typing into a search box or a page's input from the phone remote is
unreliable: characters get lost and entering text on the phone is awkward.

- The owner used the iPhone's own Apple TV remote and its keyboard
  (Continuity keyboard), typing into the address/search screen and page
  text prompts. Our phone panel was not involved.
- Not yet reproduced. Continuity typing arrives through the system's remote
  text input, often as whole-string replacements, so any write-back from our
  side while it edits (state reset, suggestions re-rendering the field,
  trimming on change) can drop characters.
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
