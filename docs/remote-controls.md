# Remote controls

Every input the app can receive, in every context, as the code handles it
on 2026-11-07. Built from the code; where a cell says "unverified", nobody
has watched it happen. [`engine.md`](engine.md#remote-input) explains how the
pointer, the modes and the menu work; this page is the map.

File names in the cells are short:

| Short | File |
| --- | --- |
| BVC | `Browser/Browser/BrowserViewController.swift` |
| KB | `Browser/Browser/BrowserViewController+Keyboard.swift` |
| Menu | `Browser/UI/BrowserMenuView.swift` |
| TB | `Browser/UI/ToolbarView.swift` |
| Lib | `Browser/UI/LibraryViews.swift` |
| CW | `Browser/UI/ContinueWatchingRow.swift` |
| Comp | `Browser/UI/Components.swift` (`PanelContainer`) |
| Set | `Browser/UI/SettingsView.swift` |
| Search | `Browser/UI/AddressSearchView.swift` |
| Site | `Browser/UI/SiteSettingsView.swift` |
| Prompt | `Browser/UI/PageEntryViewController.swift` |
| Phone | `Browser/Remote/PhoneRemote.swift` |
| PScreen | `Browser/Remote/PhoneScreen.swift` |
| PPage | `Browser/Remote/PhonePage.swift` |

## Contexts

- **Page**: a web page with nothing over it, in Cursor, Scroll or Drag mode.
  Cursor mode with Touch Surface > Links is link mode: no pointer, a ring
  ([Link mode](#link-mode)).
  `BrowserViewController` takes the presses (`pressesBegan`, BVC:837) and
  three press recognizers: Select tap, Select hold (0.55 s, BVC:167) or
  Select double (Settings > Siri Remote > Switch Modes With), Play/Pause tap and
  Play/Pause hold (0.6 s, BVC:187). Hide an Element's picker takes Back and
  Up/Down first (BVC:876).
- **Toolbar**: the floating toolbar over the page (`ToolbarView`, design
  stage 6a), with focus in it. Play/Pause, a fresh Up at the top of the page
  and Back on a tab's first page raise it (`ToolbarMachine`, `BackPress`); on
  the start page it always shows.
- **Menu**: the old Play/Pause menu (`BrowserMenuView`), opened from the
  toolbar's More until stage 6d removes it.
- **Page menu**: the page's and its site's choices (`PageMenuView`, since
  stage 5), opened by the menu's This Site until stage 6 moves it to the
  toolbar. It is a menu, so in the table it behaves as the Menu column:
  arrows move focus, Select activates, Play/Pause closes it. Back closes
  it, or from Pointer Mode's three choices goes back to the rows first.
- **Start page**: SwiftUI over the page; the browser's Play/Pause
  recognizers still see its presses, the Select ones are off.
- **Error screen**: the same cover for a page that could not load or
  stopped working ([`engine.md`](engine.md#the-error-screen)): Reload and
  Edit Address are its buttons. Back shows the page behind the failed
  address, if the tab has one; else it does what it does on a first page.
  Play/Pause raises the toolbar, as on a page.
- **Tabs grid**: All Tabs (`TabSwitcherView`).
- **Panels**: Website Settings (This Site), Settings, Bookmarks, History, QR Code, Phone
  Remote, Help and the Remote Controls Guide (which a profile's first
  launch opens over the browser), all in `PanelContainer`.
  Settings, its pages, Website Settings and the profile editor are list
  panels (DESIGN.md, Panels and Settings): only the list on the trailing
  half takes focus, and Left from it goes nowhere. Back pops a pushed
  page; only a panel's first page closes it.
- **Search**: the search screen (`UISearchController` with the system
  keyboard). The text prompt for a page's field (`PageEntryViewController`)
  behaves the same for Back.
- **Native player**: `AVPlayerViewController` (AVKit's own controls; the app
  adds only the Subtitles and speed menus).
- **In-page full screen**: a `blob:` video the native player cannot open,
  enlarged in the page. Everything is as on a page, except Back.
  The same column covers a page's own element full screen
  (`requestFullscreen`, shown in WebKit's window under the browser's):
  everything is as on a page, and Back ends the full screen
  ([`engine.md`](engine.md#page-full-screen)).

## The table

"Free" means the app does nothing with the input there today. "System"
means tvOS keeps the input and the app never receives it. Double presses
outside a page are worked out from the single press, not watched.

| Input | Page: Cursor | Page: Scroll | Page: Drag | Toolbar | Menu | Start page | Tabs grid | Panels | Search | Native player | In-page full screen |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Select press** | Click at the pointer; reloads a stopped page; hides the picked element while picking (BVC:738). Link mode: clicks the ring's element (`activateLink`); with no ring, shows it | Back to Cursor mode (BVC:738) | Drop (BVC:738) | Activates the focused control | Activates the focused button | Activates the focused item | Opens the tab | Activates the row; a Settings choice opens its list | System keyboard key or result row (a Favorites tile before anything is typed; Find on This Page) | AVKit | As Cursor |
| **Select double** | Click & Hold (default): two clicks, the second with `detail` 2 and a `dblclick` (BVC:1298). Double Click: Scroll mode (BVC:770) | Click & Hold: Cursor, then a click. Double Click: grabs what is under the pointer (BVC:770) | Click & Hold: drop, then a click. Double Click: drop (BVC:770) | Two activations | Two activations | Two activations | Two activations | Two activations | Two keys | AVKit | As Cursor |
| **Select hold** | Click & Hold: grab a draggable thing, else the next of pointer → link mode → Clicks Only → Scroll mode, with a toast (BVC:758, `cycleMode`). Double Click: free | Click & Hold: back to the pointer (BVC:758). Double Click: free | Click & Hold: drop (BVC:758). Double Click: free | Back or Forward: Tab History. New Tab: New Private Tab, Reopen Closed Tab. All Tabs: Close This Tab, Close Other Tabs, New Private Tab (TB) | On Back or Forward: Tab History. Elsewhere free | Continue Watching card: Remove (`WatchCard`); Favorites tile: Move to Front and Remove from Start Page (`StartPageView`); elsewhere free | Card: the held menu, Close Tab first, then Close Other Tabs and Add Bookmark (Lib; the first time All Tabs opens a hint says so) | Bookmarks: Start Page and remove (Lib:238); History: Delete (Lib:309); Tab History: Open in New Tab (`TabHistoryView`); Website Settings: Remove (Site:418); others free | System keyboard (unverified) | AVKit | As Cursor |
| **Back press** | Go back; on a tab's first page the tab that opened it, else the toolbar, and a Back right after leaves the app (`BackPress`); stops the picker (BVC:878). Acts when the button goes down | Cursor mode (BVC:890) | Drop (BVC:890) | Collapses it, focus to the page; when Back on a first page raised it, tvOS leaves the app (`BackPress`) | Closes the menu (Menu:88) | Back to the tab's page if it has one (the old menu's Home); else the tab that opened it, else closes to the tab used before, else tvOS leaves the app (`BackPress`) | Closes it (Lib) | Closes it (Comp:283, Set:40) | Results to keyboard, else closes (Search:82); the prompt closes (Prompt:94) | AVKit: hides the controls, then closes the player | Puts the video back in the page; ends a page's element full screen (BVC:890) |
| **Back double** | Two Backs: each acts at once | Two Backs | Two Backs | Collapses it, then Back on the page | Closes the menu, then Back on the page | Two Backs | Closes, then Back underneath | Closes, then Back underneath | Two Backs | AVKit | Two Backs |
| **Back hold** | System: goes to the Home Screen ([Apple](https://support.apple.com/102337)); the press-down Back runs first | System | System | System | System | System | System | System | System | System | System |
| **Play/Pause press** | The toolbar, focus on the address (`ToolbarMachine`) | The toolbar | The toolbar; drops the grab | The page: the cycle's end (the sidebar's step comes in 6b) | Closes the menu (Menu:89) | Focus to the toolbar's address, and from it back to the shelves; over a card or a tile too: Continue Watching's Remove moved to held Select (stage 3, 2026-11-14) | Returns to the page: closes the screen and closes no card (owner, 2026-11-13; Lib) | Tab History: returns to the page, as everywhere (owner, 2026-11-14; before, it opened the focused page in a new tab, which is held Select now). Remote Controls Guide: closes it and raises the toolbar, as if it were not there (owner, 2026-11-12; `handlePlayPause`). Free in the others | Free (unverified what the system keyboard does) | AVKit: play or pause | The toolbar |
| **Play/Pause double** | The toolbar, then the page | Same | Same | The page, then the toolbar again | Closes the menu, then raises the toolbar | The address, then the shelves | Returns to the page, then raises the toolbar | Free | Free | AVKit | Same as Cursor |
| **Play/Pause hold** | While page media plays: raises the toolbar, the media playing on under it. Otherwise plays the video under the pointer in the native player (`handlePlayPauseHold`) | While media plays: the toolbar. Otherwise plays the page's main video | Drops, then as Cursor | As on the page under it | Unverified (SwiftUI's command) | Free | Unverified | Free | Free | AVKit | As Cursor |
| **Arrow press** | Touch Surface > Move Pointer (default): jumps what scrolls under the pointer, as in Scroll mode (`ArrowPress`, owner 2026-11-08: the thumb already moves the pointer). Clicks Only: an 18-point pointer step (Arrow Buttons > Move Pointer) or a page jump (Scroll Page). Link mode: moves the ring that way, or jumps the page when nothing is near (`LinkNavigation`). Up whose jump would go up, with the page and what scrolls under the pointer already at the top: the toolbar | Jumps what scrolls under the anchor: a panel by 0.6 of its height (half its width sideways), else the page by 0.6 screen up or down, half a screen sideways (`jumpScroll`). Up with all of it already at the top: the toolbar | Moves the grab one step | Moves focus along it; Down: back to the page | Moves focus | Moves focus | Moves focus | Moves focus; Left and Right step a choice in Settings (Set:271) and This Site (Site:91) | Moves on the keyboard | AVKit: Left and Right skip back or ahead | As Cursor |
| **Arrow hold** | Move Pointer: one jump. Clicks Only: glides from 0.25 s, faster, and scrolls at the edges (BVC:960, BVC:1179). Link mode: the ring moves on every 0.16 s from 0.45 s | One jump; the hold adds nothing | Glides the grab | Focus repeats | Focus repeats (system) | Focus repeats | Focus repeats | Focus repeats | Focus repeats | AVKit: rewind or fast-forward | As Cursor |
| **Touch swipe** | Move Pointer: moves it (BVC:1027). Clicks Only: nothing. Link mode: each 260 touch points along one axis moves the ring once (`LinkSwipe`) | Scrolls what is under the anchor (the pointer's place when Scroll mode began, marked by a ring), with inertia; at its end the page (`scroll(by:)`). A fresh swipe up that began with all of it at the top: the toolbar (`UpSwipe`) | Move Pointer: drags. Clicks Only: nothing | Moves focus (system) | Moves focus (system) | Moves focus | Moves focus: no swipe closes a card (owner, 2026-11-12) | Moves focus | Moves on the keyboard | AVKit: scrub | As Cursor |
| **Touch click** | The clickpad's press is Select: see Select press | | |  | | | | | | | |
| **Touch tap, no click** | Nothing: 8 touch points of travel before a move | Nothing | Nothing | System | System | System | System | System | System | AVKit | Nothing |
| **Touch rest** | At a screen edge, with Move Pointer, keeps the page scrolling (BVC:1179); the phone's touchpad gets the same from its pushes against an edge (`EdgePush`, [`remote.md`](remote.md)) | Nothing | As Cursor | System | System | System | System | System | System | AVKit | As Cursor |
| **Siri / mic button** | System: hold for Siri | System | System | System | System | System | System | System | System: hold to dictate into the field | System: Siri | System |
| **TV button** | System: TV app or Home; hold for Control Center; double for the App Switcher ([Apple](https://support.apple.com/102337)) | System | System | System | System | System | System | System | System | System | System |
| **Volume, Mute, Power** | System | System | System | System | System | System | System | System | System | System | System |

Sources for "system": Apple's guide to the Siri Remote
([support.apple.com/102337](https://support.apple.com/102337)) gives Back
held as the Home Screen, the TV button's three actions and the Siri button
held as Siri or dictation. `UIPress.PressType` has no case for the Siri, TV,
volume, mute or power buttons: its cases are the arrows, Select, Menu,
Play/Pause, Page Up, Page Down and two buttons of other TV remotes
(`tvRemoteOneTwoThree`, `tvRemoteFourColors`), so an app cannot see those.

Back held, measured in the tvOS 27.2 simulator with `XCUIRemote`
(2026-11-07): held 0.6 s the app stayed in front; held 1.0 s and 2.0 s
tvOS sent it to the background (diagnostics: `App in the background`). On
the Apple TV (tvOS 27.2, pyatv `key:menu:hold`, one second) the press-down
Back closed the test tab and tvOS then showed the Home Screen.

While a page's video plays with sound, tvOS may send Play/Pause to the
video instead of the app ([`device-checklist.md`](device-checklist.md),
row 16); then the menu does not open. On the owner's TV (2026-11-08) a
tap paused a page's radio this way, so the menu could not be reached
without stopping the music. Holding Play/Pause now raises the toolbar while
page media plays (the shown tab's, or a tab playing behind it); the toolbar
is not presented, so the media plays on under it (design stage 6a; before,
the hold opened the menu, which then did not suspend it either). A fresh Up
at the top of the page and Back on a first page reach the toolbar too. With
nothing playing the hold still plays the page's video; the toolbar's offer
slot shows Play Video either way. Whether
tvOS also sends the hold's press-down to the media as a tap, pausing it,
is unchecked on the TV (the simulator delivers every press to the app).

### While Picture in Picture plays

The native player's video can play in a corner while the browser is used
under it ([`engine.md`](engine.md#picture-in-picture)). None of this was
seen: the tvOS 27.2 simulator has no Picture in Picture. What the system
does comes from Apple's guide
([support.apple.com/HT210525](https://support.apple.com/HT210525)).

| Input | What happens |
| --- | --- |
| Native player: rest a finger, then the Picture in Picture button | System (AVKit): the video moves to a corner, the browser comes back under it |
| Select, arrows, swipes, Back | As in the context under the small window (page, menu, panels); the small window takes none of them |
| **TV button** | System: the small window's options, Move (next corner), Full Screen, Close. Full Screen presents the player again at its position, closing a menu or panel first; Close ends the session as Menu does in the player |
| TV button held, double | System, as always (Control Center, App Switcher) |
| **Play/Pause press** | Expected: tvOS gives it to the small window's player, which pauses or plays, as it does with a page's playing media; the toolbar comes only when the press reaches the app. Unverified |
| **Play/Pause hold** | Raises the toolbar, the small window playing on (`isMediaPlaying`), when the press reaches the app. Unverified on the TV |
| Menu > Play Video, a page's full-screen button | The small window's video stops (position saved, handed back) and the new video opens full screen |
| Phone: play, pause, skip, seek, Now Playing | Act on the small window's video (`browser.nativePlayer`); the title is the player's own, "Private Tab" for a private tab's video |
| Phone: Back, Home | As on the screen under the small window; neither closes it |

The browser ends the small window by itself on a PIN lock, a profile
switch, and when its private tab closes.

### Other inputs

- **Keyboard** (Bluetooth): ⌘L search, ⌘T new tab, ⌘W close tab, ⌘R
  reload, ⌘[ and ⌘] back and forward, ⌘F Find on Page (KB:25), only with
  nothing over the page. Arrows act like the clickpad's; Page Up and Page
  Down jump the page (BVC:922). The `tvRemoteOneTwoThree` and
  `tvRemoteFourColors` buttons of other remotes are free.
- **Phone remote**: pointer moves, scrolls, clicks and double clicks, an
  address to open, text to type, tabs, favourites, and play, pause, skip and
  seek for the page's video or the native player (Phone:227 to Phone:286,
  Phone:395, Phone:513); the page's zoom and This Site's choices in the Page
  tab (PPage:55 to PPage:120); and the buttons and the screen list below.
  See [`remote.md`](remote.md).

### The phone's buttons

The phone has no arrows: on screens without the pointer it lists the
screen's controls instead, and a tap presses one (PScreen:143). Alerts and
lists to choose from are tvOS's own alerts, as in Safari, and the phone
lists and presses their buttons like the rest: the TV chooses the action
through UIKit's private path (`SystemAlertPress`; before 2026-11-12 a tap
on one did nothing, [bug](bugs/2026-11-10-phone-alert-buttons-do-nothing.md)).
On a tvOS without that path the phone says "Answer on the TV". The phone's
Back chooses an alert's Cancel (a page's `alert`, with only OK, closes),
and its Select the focused button.

| Phone input | Page (any mode) | Menu | Start page | Tabs grid | Panels | Search | Native player |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Back** | Lowers the raised toolbar; then as the remote's Back up to the tab's first page (stops the picker, puts an enlarged video back, Cursor mode, drop, go back), then nothing: never closes the tab or leaves the app (`phoneBack`, Phone:297) | Closes the menu (PScreen:186) | Back to the tab's page if it has one, else nothing | Closes it | One level: an alert's Cancel, a pushed page, else the panel through its own dismiss (PScreen:186) | Closes it | Closes the player |
| **Menu** | Raises the toolbar; again, the page (Play/Pause without the double-press wait) | Closes the menu | Focus to the toolbar's address, and back | Nothing | Remote Controls Guide: closes it and raises the toolbar, as the remote's Play/Pause. Nothing in the others | Nothing | Nothing |
| **Home** | Home page or start page, as the menu's Home | Closes the menu, then Home | Home | Closes it, then Home | Closes it, then Home | Closes it, then Home | Refused (`busy`) |
| **Select** | As the remote's Select press (BVC:739) | Activates the focused button (PScreen:174) | Activates the focused item | Opens the focused tab | Activates the focused row | A focused result row (unverified); the keyboard's keys are not listed, so with focus there it answers `nothing-focused`: use the Type tab | Activates the player's focused control (unverified); Now Playing drives the player |
| **List tap** | No list | Presses that button | Presses that item | Opens that tab; a card's held-menu actions are rows under it, pressed the same way | Presses that row | Presses that row | No list |

### Quick search by voice

There is no hold-Back shortcut (tvOS keeps a held Back). The fastest way
today: Play/Pause raises the toolbar with focus on the address, Select
opens the search screen, then hold the Siri button and say the address or
the search.

## Free slots

Ranked by how natural each would be for a new action:

1. **Play/Pause in a panel** (This Site, Settings, Bookmarks, History).
   Free in panels but the Remote Controls Guide, where it raises the toolbar
   (owner, 2026-11-12). In Tab History and the tabs grid it returns to the
   page (owner, 2026-11-13 and 2026-11-14), so it is spoken for in every
   screen that had a use for it.
2. **Arrow hold in Scroll mode.** A held arrow jumps once and then nothing;
   it could keep scrolling while held, as the clickpad's edges do in tvOS's
   own lists.
3. **Select hold with Switch Modes With > Double Click.** That setting frees
   the hold on a page. Only for people who chose that setting, so a poor
   home for anything everyone needs.
4. **Select hold in the menu.** Taken on Back and Forward (Tab History,
   2026-11-08); free elsewhere. A long press on a tab thumbnail could close
   that tab.
5. **Play/Pause hold on the start page.** Free, but Play/Pause there puts
   focus on the toolbar's address, so voice search is two presses away.
6. **`tvRemoteOneTwoThree`, `tvRemoteFourColors`.** Free, but only some
   other remotes have them (unverified which).

Not free, though they look it: **Back double** (each Back acts on its own,
when the button goes down), **Back hold** (system), **Select double** on a
page (the page's own double click), and the Siri, TV and volume buttons
(system).

Taken on 2026-11-07: **Play/Pause double on a page** switches the touch
surface between Move Pointer and Clicks Only.

## The touch surface switch

Owner's request: switch Settings > Siri Remote > Touch Surface without
opening Settings. Two places were weighed:

- **Double click of the touch surface** (Nebula's and HSBTV's mode
  switch). Select's double is the page's: today the second click reaches the
  page with `detail` 2 and a `dblclick`, and the first click is never
  delayed. Taking it would hold back every single click on every page until
  a second one is ruled out (Nebula waits 0.3 s), break double clicks on
  pages, and clash with Switch Modes With > Double Click, which already uses
  it for Cursor, Scroll and Drag.
- **Double Play/Pause on a page.** Built first: free before, but a single
  Play/Pause on a page then had to wait 0.25 s before the menu opened, to
  rule out a second press (`XCUIRemote`'s double press left 0.17 to 0.20 s
  between presses; 0.2 s missed one in four).
- **Holding Select** (chosen, owner, 2026-11-07). It was already the mode
  switch (grab a draggable thing, else Scroll mode), so it now steps on
  through three: the pointer moving with the thumb (Touch Surface: Move
  Pointer), Clicks Only, Scroll mode, then the pointer again (`ModeCycle` in
  BrowserCore, with tests; UI test `testHoldSelectCyclesModes`). Link mode
  joined the cycle on 2026-11-09, as the second step ([Link mode](#link-mode)). On a
  draggable thing it still grabs it. Play/Pause opens the menu at once
  again, and its double press is free. The toasts say "Touch Surface:
  Clicks Only", "Scroll Mode — swipe to scroll" and "Touch Surface: Move
  Pointer"; the touch setting changes itself, so Settings shows it.

## Link mode

Built 2026-11-09 (candidate C1; the owner picked it, and left where it
sits to this proposal). How it works: [`engine.md`](engine.md#link-mode).

- **A Touch Surface choice, not a new switch.** Touch Surface already says
  what the thumb does and which of the arrows' jobs apply; link mode is a
  third answer (Move Pointer, Clicks Only, Links), so it is per profile like
  the other input settings and Settings shows it. Scroll and Drag mode stay
  what they are and come back to link mode when they end (Select or Back
  out of Scroll mode, a drop out of Drag mode).
- **Second in the held-Select cycle:** pointer → link mode → Clicks Only →
  Scroll mode → pointer. One hold reaches it from the default, and one more
  leaves it for the arrow-driven pointer, its nearest relative. At the end
  of the cycle it would sit after Scroll mode, which nobody stays in; under
  Clicks Only it would take the arrows from the only way that mode has to
  move the pointer. The order is one switch in `ModeCycle` if the owner
  wants another. The toast says "Touch Surface: Links".
- **VoiceOver.** The pointer is a picture; nobody using VoiceOver can aim
  it. While VoiceOver runs the page is in link mode whatever Touch Surface
  says, the held-Select cycle is link mode and Scroll mode only, each move
  posts the element's name as an announcement, and the surface's hint
  describes the arrows. Not checked: whether tvOS VoiceOver hands the
  arrows to the page's surface at all, or moves its own cursor instead
  (the simulator has no VoiceOver; needs the TV).
- **What does not change:** Play/Pause and its hold, Back, Page Up and
  Page Down, the menu's Scroll Mode, the phone's buttons. Arrow Buttons and
  Snap to Links do not apply in link mode. The phone's touchpad moves the
  hidden pointer (not checked further); its Select clicks the ring's
  element.

## What other TV browsers map

Read from their code or READMEs (2026-11-07); nothing was taken.

| Browser | Mode switch | Play/Pause | Back | Video keys |
| --- | --- | --- | --- | --- |
| Nebula / tvOSBrowser (`BrowserRemoteInputController.m`) | Double click of the touch surface toggles cursor and scroll; each single click waits 0.3 s for it | Press: quick menu. Double: side menu | Back, or an "Exit App?" alert | Native player: a double press of Left or Right skips 5 s; a single press does nothing |
| Webby (our base) | Select held 0.55 s toggles Cursor and Scroll | Press: menu | Back, close the tab, start page | None |
| Eugene's AppleTVBrowser (README) | Double click toggles cursor and scroll | Press: quick menu. Double: side menu | Back; on a tab's first page offers to quit | Edge presses skip 10 s; swipe down shows -10, play, +10 |
| HSBTVBrowser / Tanghulu (README) | Double click cycles Click, Scroll, Touch and Drag | Press: play or pause the page video. Double: advanced menu. Held: full screen. Its README notes tvOS takes the first press while a video plays | Back | Left and Right seek the page's video |
| TV Bro, Android (`CursorDrawerDelegate.kt`, `ShortcutMgr.kt`) | A long OK press opens a cursor menu | Media keys go to the page | Back; held B on a game controller only | Every key can be bound as a short or a long press |

None of them maps a held Back on a TV remote to anything, which fits tvOS
keeping it. Only TV Bro lets people bind keys themselves.

Holding the Siri Remote's Back button never reaches the app (tvOS takes it
for the Home Screen, measured above), so Tab History, a desktop browser's
held Back, sits on a held Select over the menu's Back or Forward instead.
The phone has its own Back button, which the app does see: a held Back on
the phone can open Tab History through `BrowserAction.tabHistory` once the
phone panel sends it (left to the phone remote's rewrite).

## Proposal: Left and Right seek a page's video

Not built. On a page, Left and Right move the pointer (or jump the page in
Scroll mode), so seeking there would take the arrows from the pointer.
Two narrower places would not:

- **In-page full screen** (a `blob:` video the native player cannot open):
  the pointer is rarely needed there, and Left and Right could seek 10 s,
  as AVKit does in the native player.
- **The phone remote** already skips and seeks the page's video
  (Phone:436).

The native player keeps AVKit's own keys. Worth building only if in-page
full screen gets used: most page videos open in the native player.
