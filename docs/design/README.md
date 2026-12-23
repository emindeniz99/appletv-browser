# Design

Mockups for the owner to try and choose from, and designs for features
before they are built. Neither is the product.

- [`../../DESIGN.md`](../../DESIGN.md): the design rules and tokens for
  every screen (agreed with the owner 2026-11-12 to 2026-11-14, not
  built), and
  [`2026-11-12-safari-for-tvos.md`](2026-11-12-safari-for-tvos.md): why,
  what was rejected, the decision log and each stage's files and risks
  (ROADMAP Next 6a to 6g are the stages).
- [`2026-11-12-safari-for-tvos-concept.html`](2026-11-12-safari-for-tvos-concept.html):
  the agreed screens as drawings, fifteen 1920 × 1080 mockups in inline
  SVG, in the Dark and the Light appearance, with made-up `.example`
  sites and no Apple artwork. One self-contained file; open it in a
  browser. It is
  generated: edit
  [`2026-11-12-safari-for-tvos-concept/gen.py`](2026-11-12-safari-for-tvos-concept/gen.py)
  and run
  `python3 -I docs/design/2026-11-12-safari-for-tvos-concept/gen.py docs/design/2026-11-12-safari-for-tvos-concept.html`.
- [`profiles.md`](profiles.md): browser profiles (ROADMAP Next 10).
- [`open-on-tv.md`](open-on-tv.md): the "Open on TV" Shortcut (ROADMAP
  Later).
- [`2026-11-16-loader-transport-security.md`](2026-11-16-loader-transport-security.md):
  the threat model of the phone remote's public loader and secure
  transport, the fixes compared, and what was built.
- [`2026-12-03-panel-language-tables.md`](2026-12-03-panel-language-tables.md):
  the phone gets the panel and its own language's table, one pin per
  table in the loader; the options compared and the sizes.
- [`2026-11-21-page-translation-plan.md`](2026-11-21-page-translation-plan.md):
  page translation with Bergamot in a web view, and the native trial (not
  built).
- [`2026-12-23-next-features.md`](2026-12-23-next-features.md): the next features
  to choose from (translation, the start page, privacy, right-to-left), each
  with what you get, its size and a yes or no.
- [`2026-11-21-name-and-icon.md`](2026-11-21-name-and-icon.md): five names
  ranked, checked against the App Store and GitHub, and three layered icon
  concepts with previews, for the owner to pick from.
- [`2026-12-01-name-and-icon-round2.md`](2026-12-01-name-and-icon-round2.md):
  round 2, names with a second meaning judged in the app's twelve
  languages, and six compass icons and two others, compared with Safari's.
- [`2026-12-01-name-and-icon-round3.md`](2026-12-01-name-and-icon-round3.md):
  round 3, six compass dials in two groups (own look, Safari-near), three
  of them finished, with large previews.
- [`2026-12-02-name-and-icon-round4.md`](2026-12-02-name-and-icon-round4.md):
  round 4, round 3's Ocean changed one part at a time, five finished on a
  scale of closeness to Safari, and all of them on the simulator's home
  screen beside the current icon.
- [`2026-12-03-name-round5.md`](2026-12-03-name-round5.md): round 5, the
  name alone: words in Safari's style (a journey, or the compass) judged as
  the project's name, with the look-ups for 58 of them and the reason each
  of 315 was kept or cut.
- [`2026-12-03-name-round6-familiar-words.md`](2026-12-03-name-round6-familiar-words.md):
  round 6, names from words all twelve languages already know (Caravan,
  Gondola, Panorama, Surf, Gulliver), whether to translate a "Browser"
  tile, and a plain project name if no word wins.
- [`2026-12-03-icon-in-the-app.md`](2026-12-03-icon-in-the-app.md):
  round 4's Closest, glass built into the app, and the app on the
  simulator's home screen beside round 4's stub of the same icon.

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

## Tab History on the TV, 2026-11-08

[`2026-11-08-tab-history-mockup.html`](2026-11-08-tab-history-mockup.html):
three layouts for Tab History ([`engine.md`'s Tab History](../engine.md#tab-history)),
after the owner's note that the current list starts with the first page at
the top, so picking the page you want takes too many presses. Fake trees
shaped like `NavigationTree`, no network apart from React 19.3.1 and htm
3.1.1 from jsDelivr. Open it in a desktop browser; the TV is a 1920 × 1080
canvas scaled to the window.

The keyboard stands in for the Siri Remote: arrows move focus, Enter is
Select, Escape or Backspace is Back, Space is Play/Pause. Clicking an item
focuses it and a second click selects it. The dashed purple bar is the
mockup's own control: it picks the layout and the tree (Linear, Branches,
Deep with 48 pages, Private), counts the presses since Tab History opened,
and resets the trees. After Select the mockup shows the page with what Back
and Forward now hold, so you can see what a choice did to Forward.
`?dir=b&data=deep&nomock&keys=LLU` opens a given state and replays presses.

Every layout opens on the current page, says on the hint bar what Select
will do ("Go back 3 pages, Forward then holds 5"), opens the focused page in
a new tab on Play/Pause, and marks a private tab ("Private · not saved").

### The three directions

- **A, Timeline.** WebKit's Back and Forward list as a row of page cards,
  the current page in the middle. Left goes back a page, Right forward.
  Up and Down take another path at the nearest fork behind focus: the cards
  after the fork swap for that branch, and a stack of ghost cards and the
  titles above the row say which paths are left. A held arrow glides a whole
  site at a time, and a map of the whole tree sits under the row. Closest to
  how Back and Forward already feel.
- **B, Tree map.** The whole tree as a subway map: WebKit's list is the
  blue line (dotted past the current page), branches sit above it where
  they forked, and Yesterday and Today are marked. Left and Right follow a
  line, Up and Down jump to the nearest line above or below. A straight run
  of five plain pages folds into a pill ("··· 11"); Select opens it. Best
  for seeing where you have been, at the cost of small labels from the
  couch.
- **C, Smart list.** A list with the current page pinned on top and the
  rest newest first, under Last hour, Earlier today and Yesterday. Four or
  more pages in a row on one site fold into a group (Right opens it).
  Two more orders sit in the bar: Back & Forward (Forward at the top, Back
  below, each branch as a chip under the page it left from) and By Site.
  Typing a letter, or Siri dictation, filters the list. Best for a long
  history and for finding a page by name.

Presses to reach a page on another branch, in the Branches tree (from
"Weeknight Kitchen — Videos" to "Red lentil soup with lemon"): A takes four
(Left, Left, Up, Up), B three (Left, Left, Up), C eight Downs in Recent or
three letters typed ("red").

**Chosen (owner, 2026-11-09) and built:** B, the tree map, with C's
type-to-search and B's detail panel; Back and Forward follow the tree, as
git's `HEAD~1` does; a snapshot per page, kept on disk for normal tabs and
in memory for private ones; Play/Pause opens the page in a new tab and
switches to it. What was built and how it behaves:
[`engine.md`'s Tab History](../engine.md#tab-history). The answers to the
open questions below: 1, B plus C's search; 2, yes, Back goes to the tree
parent ([Back and Forward follow the tree](../engine.md#back-and-forward-follow-the-tree));
3, snapshots, best effort; 4 and 5, not built (A was not chosen); 6, a new
tab, switched to; 7, open (the phone lists the map's pages as its screen
list today).

### Recommendation

A, with two parts of the others: C's type-to-filter (letters or dictation
narrow the row to matching pages) and B's folding of long runs in A's map.
A matches the remote: Left and Right already mean Back and Forward, the
first press always moves to the page next to the one you are on, and
the big cards stay readable from the couch. Its weak spot is a long
straight history, where the held-arrow glide and the filter carry the load.

### What was checked

Rendered in headless Chrome at 1920 × 1080 and at 1280 × 800 and
1100 × 760 with the mock bar, every layout with every tree, a press
sequence for each (moving, changing branch, opening a pill, Select, the
search), and played with the keyboard in the app's browser pane. Not seen on
a TV or with a Siri Remote.

### Open questions for the owner

1. Which direction, or which parts of each?
2. Choosing a page on another branch loads it after the current page, as
   `NavigationTree.choose` does today: Back then returns to the current
   page and the Forward pages move to a branch. Should it go back to the
   fork first and load from there, so Back and Forward match the tree?
3. A's cards would look best with a snapshot of each page. The tree keeps
   none; the mockup draws the site's colour and letter instead. Keep
   snapshots (memory, the 64 KB limit, private tabs), or stay with icons?
4. tvOS sends no key repeat for a held clickpad edge, so A's glide needs a
   timer on the press, or a fast swipe instead. Worth building?
5. In A, Up and Down switch at the nearest fork behind focus, which can sit
   far back on a long list. Should they act only on a fork's own card?
6. Play/Pause opens the page in a new tab. Behind the current tab, or
   switch to it? (Play/Pause is free in panels today, remote-controls.md.)
7. The phone's screen list mirrors the TV's rows. B has no rows; should the
   phone show C's list for every layout?
