# Design

Mockups for the owner to try and choose from, and designs for features
before they are built. Neither is the product.

- [`profiles.md`](profiles.md): browser profiles (ROADMAP Next 10).
- [`open-on-tv.md`](open-on-tv.md): the "Open on TV" Shortcut (ROADMAP
  Later).

## Phone remote, 2026-11-08

[`2026-11-08-phone-remote-mockup.html`](2026-11-08-phone-remote-mockup.html):
three layouts for the React rewrite of the phone panel (ROADMAP, phone
remote), with fake state. One file: React 19.3.1 and htm 3.1.1 load as ES
modules from jsDelivr, so it needs the internet and no build step.

To try it on the iPhone, serve the folder on the Mac
(`python3 -m http.server 8000 --directory docs/design`) and open
`http://<mac>.local:8000/2026-11-08-phone-remote-mockup.html` in Safari. Add
it to the Home Screen to see it without Safari's bars.

The dashed purple bar at the top is the mockup's own control, not part of the
design: it switches the layout, and ☰ jumps to any screen (pairing, errors,
typing, tabs, media, This Site, naming, Add to Home Screen) and flips the
state (Home or Shared network, media playing, the TV's menu, a private tab,
light or dark, glass or solid, English or Turkish). ⤒ hides it; the "Mock"
tab on the left edge brings it back. `?dir=b&screen=not-paired&nomock&theme=dark`
opens a given state directly.

**Chosen (owner, 2026-11-08) and built:** C's frame (the mode bar, C's
Scroll and Media screens), A's
round keys, B's page line in the status pill, This Site as a sheet, and
since the owner tried it, A and B's scroll strip on the trackpad. The
panel is [`remote.md`'s The panel](../remote.md#the-panel); held Back
opens Tab History on the TV (its rows reach the phone as the screen
list), and Reload, live typing and "Forget this TV" stay open.

### The three directions

- **A, Remote.** Built like the Siri Remote: the trackpad fills the screen,
  Back, Menu, Home and Select sit under the thumb as round buttons, and Type,
  Tabs and Page open sheets from one row below them. Media shows as a small
  player above the buttons. Best when the phone is mostly a pointer.
- **B, Browser.** Built like Safari: a card with the page on the TV, a
  smaller trackpad, the four buttons, a row of the TV's tabs and an address
  bar at the bottom (aA for This Site, the tabs button for all tabs). Best
  when the phone is used to go somewhere: switch tabs, type an address.
- **C, Modes.** One job per screen, picked from a bar at the bottom:
  Pointer, Scroll (a one-finger scroll surface, Page Up and Down, zoom), Type,
  Tabs and Media. A red dot on Type or Media says the TV is asking for text
  or something is playing. Best for one-handed use, at the cost of a tap to
  switch.

The main screen of each, as the iPhone 17 simulator showed it (the mockup bar
hidden; the published mockup is the source of truth, these are a glance):

| | Light | Dark |
| --- | --- | --- |
| A, Remote | ![A, light](2026-11-08-phone-remote-mockup/a-light.png) | ![A, dark](2026-11-08-phone-remote-mockup/a-dark.png) |
| B, Browser | ![B, light](2026-11-08-phone-remote-mockup/b-light.png) | ![B, dark](2026-11-08-phone-remote-mockup/b-dark.png) |
| C, Modes | ![C, light](2026-11-08-phone-remote-mockup/c-light.png) | ![C, dark](2026-11-08-phone-remote-mockup/c-dark.png) |

Pairing (not paired, typed code, the number to check while the TV asks
"Allow a new phone?", every error the loader shows) is the same in all
three: the steps do not depend on the layout.

### What every direction has

- The "Not protected" banner below the status bar: the page uses
  `viewport-fit=cover` and pads the column with `env(safe-area-inset-*)`
  (docs/bugs/2026-11-08-banner-under-status-bar.md, "Not protected" banner sits under the status bar). Tapping it
  explains Home and Shared and that the choice is on the TV.
- Trackpad: a drag leaves a trail, a tap draws a ripple, a second tap within
  300 ms is a double click, two fingers scroll, and a strip on the right edge
  scrolls with one finger (A and B).
- Holding Back opens Tab History: tvOS keeps the Siri Remote's held Back,
  but the phone's reaches the app (remote-controls.md). Holding play/pause opens the TV's menu while the media
  plays on, as the Siri Remote's hold does. A ring fills while you hold; both
  actions are also reachable without holding (Tab History in Tabs, Menu).
- The screen list replaces the trackpad when the TV shows its menu.
- Liquid-Glass-like look in plain CSS (`backdrop-filter: blur() saturate()`,
  a translucent fill, a thin highlight), light and dark, a solid look under
  Reduce Transparency, text that follows the iPhone's text size
  (`font: -apple-system-body`), 44-point targets, reduced motion respected.

Checked in Safari on an iOS 27.2 iPhone 17 simulator (light and dark, a
held Back and a drag with real touches) and in Chrome at 375 × 600,
390 × 760 and 430 × 932 with every screen of every direction: no sideways
scrolling and nothing cut off with the mockup bar hidden. With the bar shown,
some screens of B scroll on small phones. Not checked on a real iPhone.

### Open questions for the owner

1. Which direction, or which parts of each? (For example C's Media and
   Scroll screens inside A's More.)
2. Holding Back for Tab History needs a new phone command
   (`BrowserAction.tabHistory`); the history list needs the tab's back and
   forward entries in `state`, which the TV does not send today.
3. B's page card shows the zoom level and a Reload button; Reload is not a
   phone command yet.
4. Should the phone offer "Forget this TV"? Today a phone unpairs only when
   the TV removes it.
5. Safari's bottom bar in iOS 26 and later floats over the page. The mockup
   keeps the controls above it with `100dvh`; whether that holds on the
   owner's iPhone, and in the Home Screen copy, needs a look.
6. The prompt card mirrors what is typed under "On the TV:" before it is
   sent. The protocol fills the TV's field only on Fill; live typing would be
   a new command.
