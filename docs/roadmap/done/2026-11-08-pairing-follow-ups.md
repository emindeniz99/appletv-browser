# Pairing follow-ups

Pairing follow-ups (branch `fix/remote-pairing-followups`, 2026-11-08;
[`remote.md`](../../remote.md#add-to-home-screen), `c0fce89`):
- Add to Home Screen no longer touches the page's address or shows a
  sheet (owner, from his iPhone): the button shares a separate transfer
  address (`navigator.share` on the public page) or opens it in a new
  tab (the TV's own page); in a tab that address only says "Share → Add
  to Home Screen", and the Home Screen copy pairs with it.
- The public page's fallback link to the TV's own page carries no
  credential: the phone pairs there with the typed code.
- "Allow a new phone?" is answered with the Siri Remote only: no phone
  lists its buttons, agent access cannot press them, and phones'
  commands are refused while it is open.
- The phone page's "Not protected" banner is opaque and readable, and
  the media card's "In the page" and the status line stay on one line
  (a long title ends in an ellipsis); seen in Safari in the iOS 27.2
  simulator, light and dark.
- Paired phones can be told apart: a name asked once on the phone and
  renamable on the TV, the system and browser version from the user
  agent, Home Screen or tab, the last home-network address, first
  paired, last seen and the transport; 3 KB of the defaults budget (the
  settings room went to 13 KB). No MAC address or model: a web page
  cannot know them.
- 144 BrowserRemote tests (898 in the package); UI tests for the phone
  remote (the list, rename, the typed code with a paired phone's
  presses refused, This Network); `scripts/remote/e2e.mts` 65/65 and
  `e2e-secure.mts` 31/31 in the simulator; the Release build for tvOS
  builds. Not checked on an iPhone (whether its share sheet offers Add
  to Home Screen for a shared address) or the Apple TV.
