# The phone remote in React

The phone remote in React (owner, 2026-11-08, branch
`feat/react-remote`, `abf8991`; [`remote.md`](../../remote.md#the-panel)): the
panel rebuilt in React 19 and TypeScript from the owner's mix of the
three mockup directions ([`design/`](../../design/README.md)): C's mode bar
(Pointer, Scroll, Type, Tabs, Media), A's round Back, Menu, Home and
Select, B's page title and site in the status pill, This Site as a sheet
from its aA. React Aria Components, Lucide icons, glass in plain CSS,
light and dark, solid under Reduce Transparency, laid out inside the
safe areas (the "Not protected" banner no longer sits under the status
bar, [`2026-11-08-banner-under-status-bar.md`](../../bugs/2026-11-08-banner-under-status-bar.md)), English and Turkish. Bundled by `bun build`
into one JS and one CSS file and sent by the loader as before; the
loader's pairing screens got the same look, and it hands the panel what
it shows above itself. Two small protocol additions: `btn` `history`
(held Back opens Tab History, `517ad6b`) and `menuhold` (held
play/pause opens the menu with the media playing, `84cd7a7`). Found on
the way and fixed: Tab History showed a private tab's earlier pages to
the phone (`a7faa1d`, [`2026-11-08-tab-history-private-pages.md`](../../bugs/2026-11-08-tab-history-private-pages.md)).
- Checked on 2026-11-08 in Safari on an iOS 27.2 iPhone 17 simulator
  against the app in a tvOS 27.2 simulator, light and dark: QR and
  typed-code pairing with the number, Name this phone, the trackpad's
  move, click and double click, the four keys, held Back, the screen
  list over the menu, scrolling, Page Up and Down, zoom and Fit, the
  TV's text and password prompts, Open and Open in New Tab, favorites,
  tabs, Now Playing's buttons and seek, This Site's pickers, switches and
  confirmations, a private tab, pointer speed, Rename, Add to Home
  Screen's sheet, and the pages in Turkish. `e2e.mts` 65/65,
  `e2e-secure.mts` 33/33, the BrowserRemote package tests, lint and a
  Release simulator build pass.
- Not checked: on the owner's iPhone and Apple TV; two-finger scroll
  (the simulator tools send one finger); held play/pause over media
  with sound (the test clip is silent, and the TV suspends silent media
  under the menu for the remote's hold too).
- Open: a Tab History list on the phone (needs the tab's back and
  forward entries in `state`), Reload and live typing (no commands for
  them), the phone's Menu closing This Site or Settings as the remote's
  does, and a "Forget this TV" on the phone.
- Polish after the owner's review (2026-11-08, branch
  `fix/remote-polish`): the panel stays in place while the iOS keyboard
  is up in Type; Fit to Width has a label; Add to Home Screen lives only
  in This phone; "Not protected" closes for good and comes back on a new
  pairing or a switch from Shared to Home (the state's `network`); Turn
  Off is no longer shown as destructive. Checked in the simulators; the
  keyboard not in the Home Screen copy.
