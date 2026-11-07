# Bugs

Problems the owner hit while using the browser, newest first. Each entry
says what happened, what we know, and its status. A fixed bug keeps its
entry with the commit that fixed it. Planned features live in
[`ROADMAP.md`](ROADMAP.md); this file is only for things that misbehave.

## Open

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

### Peter Lowe's hosts not blocked: ads.tiktok.com, ads.pinterest.com (2026-11-07)

On adblock.turtlecute.org two hosts that Peter Lowe's list names were not
blocked. The cause was uBlock Unbreak, which joins every group:

- `||ads.pinterest.com^$badfilter` followed by `||ads.pinterest.com^$3p`
  means "block it only as a third party". The converter's `$badfilter`
  matching ignores the party options, so it cancelled the `$3p` rule as
  well and the host was blocked in no group. Fixed in `8800fc1`:
  `Badfilter` applies `$badfilter` before conversion with the options the
  converter leaves out (audit finding 15), with tests.
- The same shape covers 46 hosts in Unbreak, `analytics.google.com` among
  them: it stays allowed as a first party, as Unbreak intends, and is
  blocked again as a third party.
- `||ads.tiktok.com^$badfilter` cancels the block on purpose (uAssets
  #13655: TikTok's advertiser site), with no replacement. Left as it is;
  AdGuard Base's rule for the test page blocks it there (turtlecute 132 of
  132 on the TV).

Neither the list's `hostformat=adblockplus` lines nor the hosts-group
pruning was involved.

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
