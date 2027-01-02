# Remote controls

Every input the app can receive, in every context, as the code handles it
on 2026-11-07. Built from the code; where a cell says "unverified", nobody
has watched it happen. [`engine.md`](engine.md#remote-input) explains how the
pointer, the modes, the toolbar and the sidebar work; this page is the map.

File names in the cells are short:

| Short | File |
| --- | --- |
| BVC | `Browser/Browser/BrowserViewController.swift` |
| KB | `Browser/Browser/BrowserViewController+Keyboard.swift` |
| PM | `Browser/UI/PageMenuView.swift`, `Browser/UI/ShareMenuView.swift` |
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

- **Page**: a web page with nothing over it, in smart focus (the default
  since stage 6c: no pointer, a highlight; [Smart focus](#smart-focus)), or
  with the pointer in Cursor or Drag mode. The table's Cursor column
  covers both: smart focus is Cursor mode with Pointer Mode > Smart Focus.
  Scroll mode and Settings > Siri Remote > Switch Modes With, its only way
  in, were removed on 2026-11-15 (ROADMAP 6i,
  [`design/2026-11-15-old-input-modes.md`](design/2026-11-15-old-input-modes.md)).
  `BrowserViewController` takes the presses (`pressesBegan`, BVC:837) and
  four press recognizers: Select tap, Select hold (0.55 s, BVC:167),
  Play/Pause tap and Play/Pause hold (0.6 s, BVC:187). A press the
  Play/Pause tap takes that lasted 0.6 s or more is a hold too, so a hold
  whose timer fired late on a busy launch still holds (`handlePlayPauseTap`,
  `PlayPauseHold.isHold`). Hide an Element's picker takes Back and
  Up/Down first (BVC:876).
- **Toolbar**: the floating toolbar over the page (`ToolbarView`, design
  stage 6a), with focus in it. Play/Pause, a fresh Up at the top of the page
  and Back on a tab's first page raise it (`ToolbarMachine`, `BackPress`); on
  the start page it always shows.
- **App**: a favourite opened as an app (C32, `WebApp`), on its own site.
  Everything is as on a page, except that Up at the top and Left at the
  leading edge stay the page's (web apps keep their own menus there) and
  no pill shows. Play/Pause and Back on the app's first page raise the
  toolbar; a second Back leaves the app, as on any first page.
- **Sidebar**: the tab list beside the toolbar (`SidebarView`, stage 6b),
  the Play/Pause cycle's second step; Left at the page's leading edge, from
  the toolbar's first control and from a shelf's first item opens it too.
  It is in the Toolbar column.
- **Page menu and Share**: the menus that hang from the toolbar
  (`PageMenuView` since stage 5, `ShareMenuView` since stage 6b): arrows
  move focus, Select activates, Play/Pause closes them. Back closes them
  onto the control that opened them, or from Pointer Mode's three choices
  goes back to the rows first. The old Play/Pause menu (`BrowserMenuView`)
  had this column until stage 6d removed it; [`engine.md`](engine.md#the-old-menu-and-where-its-buttons-went)
  lists where its buttons went.
- **Start page**: SwiftUI over the page; the browser's Play/Pause
  recognizers still see its presses, the Select ones are off.
- **Error screen**: the same cover for a page that could not load or
  stopped working ([`engine.md`](engine.md#the-error-screen)): Reload and
  Edit Address are its buttons. Back shows the page behind the failed
  address, if the tab has one; else it does what it does on a first page.
  Play/Pause raises the toolbar, as on a page, and so does Up from its
  buttons, as Up at a page's top does.
- **PDF reader**: a PDF link's document over the page the link was on
  (`PDFReaderViewController`, a cover like the error screen, with PDF.js
  drawing in a web view of its own;
  [`engine.md`](engine.md#pdfs)). Its own table is
  [In the PDF reader](#in-the-pdf-reader).
- **Tabs grid**: All Tabs (`TabSwitcherView`).
- **Panels**: Website Settings, Settings, Bookmarks, Save for Later, History, QR Code, Phone
  Remote and the Remote Controls Guide (Settings > Siri Remote; since stage
  6d a profile's first launch no longer opens it), all in `PanelContainer`.
  The install's first launch opens a short guide over the start page
  (`FirstLaunchGuideView`, C58): OK and Back close it, Play/Pause closes it
  and takes the cycle's next step, as over the Remote Controls Guide.
  Settings, its pages, Website Settings and the profile editor are list
  panels (DESIGN.md, Panels and Settings): only the list on the trailing
  half takes focus, and Left from it goes nowhere. Back pops a pushed
  page; only a panel's first page closes it.
- **Search**: the search screen (`UISearchController` with the system
  keyboard). The text prompt for a page's field (`PageEntryViewController`)
  behaves the same for Back. Down from its field goes to Go (or Search),
  which fills the field and submits it; Done, beside it, only fills it.
  Down went to Done, under the field's middle, until 2026-12-17.
- **Native player**: `AVPlayerViewController` (AVKit's own controls; the app
  adds only the Subtitles and speed menus).
- **In-page full screen**: a `blob:` video the native player cannot open,
  enlarged in the page. Everything is as on a page, except Back.
  The same column covers a page's own element full screen
  (`requestFullscreen`, shown in WebKit's window under the browser's):
  everything is as on a page, and Back ends the full screen
  ([`engine.md`](engine.md#page-full-screen)). Over a video in either,
  Left and Right skip it 10 s
  ([Seeking in full screen](#seeking-in-full-screen)).
- **Native player**: AVKit's own click on the clickpad's left or right
  edge skips 10 s; the app adds no skip buttons
  ([Seeking in full screen](#seeking-in-full-screen)). A held Select plays
  at 2× ([In the native player](#in-the-native-player)).

## The table

"Free" means the app does nothing with the input there today. "System"
means tvOS keeps the input and the app never receives it. Double presses
outside a page are worked out from the single press, not watched.
A free Select hold is a press: it acts when Select is let go, after a second
too. In the app's lists that takes `SlowSelect`, and tvOS drops a press of two
seconds there ([why](bugs/2027-01-02-slow-select-ignored.md)).

| Input | Page: Cursor | Page: Drag | Toolbar | Page menu, Share | Start page | Tabs grid | Panels | Search | Native player | In-page full screen |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Select press** | Smart focus: clicks the highlighted element (`activateLink`); with no highlight, shows it. After a click that changed the page, the highlight follows to what the page put there (`followSelect`: what took the clicked element's place, the field the page focused, or what lies under the click), so the next Select acts on it; one it moved less than 0.5 s ago is left as it is ([`engine.md`](engine.md#smart-focus)). Pointer: click at the pointer; with Hide Pointer When Idle on, the press after the pointer faded only shows it again ([Pointer auto-hide](#pointer-auto-hide)). Keyboard (a site's Pointer Mode): Enter for the page, no pointer ([Keyboard mode](#keyboard-mode)). Either way it reloads a stopped page and hides the picked element while picking. Where When You Start a Video is Open the Native Player, Select on a paused video or its Play button whose address the player can open opens the native player at once and the page gets no click; a video the click starts opens when it starts, the film after an ad included ([`engine.md`](engine.md#video)) | Drop (BVC:738) | Activates the focused control | Activates the focused row | Activates the focused item; a carried tile: drops it (`TileCarry`) | Opens the tab | Activates the row; a Settings choice opens its list; a carried tile in Bookmarks: drops it | System keyboard key or result row (a Favorites tile before anything is typed; Find on This Page) | AVKit | As Cursor |
| **Select double** | Two clicks, the second with `detail` 2 and a `dblclick` (BVC:1298) | Drop, then a click | Two activations | Two activations | Two activations | Two activations | Two activations | Two keys | AVKit | As Cursor |
| **Select hold** | Over an http or https link (the highlighted one, or the one under the pointer): the link menu, Open in New Tab and the rest, its last row the switch below; with the pointer, a move while Select is down grabs a draggable thing around the link instead ([Link actions](#link-actions)). Elsewhere, smart focus switches this page to the pointer, with a toast ("Pointer", or "Click Only"); the pointer grabs a draggable thing, else returns this page to smart focus, no toast (`HeldSelect`, `switchPage`). Keyboard: switches this page to the pointer, the way out of it. A new page forgets it | Drop (BVC:758) | Back or Forward: Tab History. New Tab: New Private Tab, Reopen Closed Tab. All Tabs: New Private Tab, Close This Tab, Close Other Tabs (TB; the menu opens on its first row, so the safe one comes first). Sidebar row: Close Tab, Close Other Tabs, Move, Add Bookmark, Save for Later, Show All Tabs | Free | Continue Watching card: Remove (`WatchCard`); Favorites tile: Move and Remove from Start Page (`StartPageView`, `TileCarry`); Save for Later cell: Mark as Read and Remove from Save for Later (`StartPageView`); elsewhere free | Card: the held menu, Close Tab first, then Close Other Tabs, Add Bookmark and Save for Later (Lib; the first time All Tabs opens a hint says so) | Bookmarks: Start Page, Move and Delete (Lib, `TileCarry`); Save for Later: Mark as Read or Mark as Unread, and Delete (`SavedForLaterView`); History: Delete (Lib:309); Tab History: Open in New Tab (`TabHistoryView`); Website Settings: Remove (Site:418); others free | System keyboard (unverified) | Over a playing video with the transport bar hidden: 2× while held, a "2×" badge in the top corner, the speed before at the release ([In the native player](#in-the-native-player)); else AVKit | As Cursor |
| **Back press** | Go back; on a tab's first page the tab that opened it, else the toolbar, and a Back right after leaves the app (`BackPress`); stops the picker (BVC:878); closes the Magnifier's lens first while it shows ([Magnifier](#magnifier)). Acts when the button goes down | Drop (BVC:890) | Collapses it, focus to the page; when Back on a first page raised it, tvOS leaves the app (`BackPress`). In the sidebar: closes it, back to what opened it: the Sidebar button (pressed, or Left from it), the page with the toolbar down (Left at its edge), the tile (Left from it), the address (Play/Pause) (focus audit, 2026-11-16; `SidebarOpener`); a row being moved is dropped where it is first | Closes it, focus to the toolbar control that opened it; Pointer Mode's choices go back to the rows first (PM) | Back to the tab's page if it has one (left by Siri's start page or the phone's Home); else the tab that opened it, else closes to the tab used before, else tvOS leaves the app (`BackPress`); a carried tile: drops it where it is, nothing else | Closes it (Lib) | Closes it (Comp:283, Set:40); a carried tile in Bookmarks: drops it where it is | Results to keyboard, else closes (Search:82); the prompt closes (Prompt:94) | AVKit: hides the controls, then closes the player | Puts the video back in the page; ends a page's element full screen (BVC:890) |
| **Back double** | Two Backs: each acts at once | Two Backs | Collapses it, then Back on the page | Closes it, then collapses the toolbar | Two Backs | Closes, then Back underneath | Closes, then Back underneath | Two Backs | AVKit | Two Backs |
| **Back hold** | System: goes to the Home Screen ([Apple](https://support.apple.com/102337)); the press-down Back runs first | System | System | System | System | System | System | System | System | System |
| **Play/Pause press** | The toolbar, focus on the address (`ToolbarMachine`) | The toolbar; drops the grab | The sidebar beside it, focus on the current tab's row; from the sidebar, the page: the cycle's end (stage 6b) | Closes it (PM) | Focus to the toolbar's address, and from it back to the shelves; over a card or a tile too: Continue Watching's Remove moved to held Select (stage 3, 2026-11-14) | Returns to the page: closes the screen and closes no card (owner, 2026-11-13; Lib) | Tab History: returns to the page, as everywhere (owner, 2026-11-14; before, it opened the focused page in a new tab, which is held Select now). Remote Controls Guide: closes it, back to Settings > Siri Remote, as if it were not there (owner, 2026-11-12; `handlePlayPause`); Settings takes no Play/Pause. Free in the others | Free (unverified what the system keyboard does) | AVKit: play or pause | The toolbar |
| **Play/Pause double** | The toolbar, then the sidebar. While page media plays and tvOS gives the presses to it: the toolbar, the media as it was (`MediaDoublePress`) | Same | The sidebar, then the page | Closes it, then the sidebar (unverified) | The address, then the shelves | Returns to the page, then raises the toolbar | Free | Free | AVKit | Same as Cursor |
| **Play/Pause hold** | While page media plays: raises the toolbar, the media playing on under it. Otherwise plays the video under the pointer in the native player (`handlePlayPauseHold`). Any press of 0.6 s or more counts, also one the tap took (`PlayPauseHold.isHold`) | Drops, then as Cursor | As on the page under it | Unverified (SwiftUI's command) | Free | Unverified | Free | Free | AVKit | As Cursor |
| **Arrow press** | Smart focus (default): moves the highlight that way, or jumps the page when nothing is near (`LinkNavigation`); Up with nothing above, pressed with the page and the highlight's scroller already at the top: the toolbar. Left with nothing further left, pressed with the page at its leading edge: the sidebar, the toolbar beside it (stage 6b), focus on the row level with the highlight, or with the pointer (owner, 2026-11-16; `SidebarEntry.pageHeight`). Pointer: jumps what scrolls under the pointer, a panel by 0.6 of its height (half its width sideways), else the page by 0.6 screen up or down, half a screen sideways (`ArrowPress`, `jumpScroll`; owner 2026-11-08: the thumb already moves the pointer). Click Only: an 18-point pointer step (Arrow Buttons > Move Pointer) or a page jump (Scroll Page) Up whose jump would go up (Pointer), with the page and what scrolls under the pointer already at the top: the toolbar. Keyboard: the arrow key, for the page; never the toolbar or the sidebar | Moves the grab one step | Moves focus along it; Down: back to the page. Left from its first control (Sidebar), with nothing further left: the sidebar, focus on its top row, level with the toolbar: the profile row, or with one profile the switch's selected segment (owner, 2026-11-15 and 2026-11-16; `ToolbarLeftCatcher`, `SidebarEntry`). In the sidebar: moves focus; Right from a row below the top one closes the sidebar and the toolbar raised with it, focus back on the page where the highlight was (on the start page the toolbar stays, focus to the shelves: to the tile a Left opened the sidebar from, focus audit 2026-11-16); Right from the top row (the switch or the profile row) goes into the toolbar (owner, 2026-11-15; `SidebarRightCatcher`). A control that dims while it has focus (Back on the first page) hands it to the nearest one that applies (`ToolbarLayout.focus(after:in:)`). On the start page, Down goes back to the shelf item left | Moves focus; in a row's choices Left (Right when they opened on the leading side) goes back to the row, as Back (PM) | Moves focus; Left from a shelf's first item: the sidebar, the toolbar beside it, focus on the row at that item's height (owner, 2026-11-15 and 2026-11-16; `StartPageLeftCatcher`, `SidebarEntry`); a carried tile: one cell that way, nothing at an edge (`TileCarryHost`) | Moves focus; Down from the header returns to the card left | Moves focus; Down from a list panel's header button reaches the list (History's Clear History, Save for Later's filter); Down into Pair a Phone's buttons lands on Done, Forget All Phones last; Down from the PIN pad's 7 reaches 0; Left and Right step a choice in Settings (Set:271) and This Site (Site:91); a carried tile in Bookmarks: one cell that way | Moves on the keyboard | AVKit: Left and Right skip back or ahead | Over a video: Left and Right skip it 10 s back or ahead, Up and Down as Cursor; Click Only and Drag keep the arrows for the pointer ([Seeking in full screen](#seeking-in-full-screen)). Else as Cursor |
| **Arrow hold** | Smart focus: the highlight moves on every 0.16 s from 0.45 s. Pointer: one jump. Click Only: glides from 0.25 s, faster, and scrolls at the edges (BVC:960, BVC:1179). Keyboard: the key repeats every 0.1 s from 0.4 s, with `repeat` set (`KeyRepeat`) | Glides the grab | Focus repeats | Focus repeats (system) | Focus repeats | Focus repeats | Focus repeats | Focus repeats | AVKit: rewind or fast-forward | Over a video: Left and Right skip again every 0.5 s while held, to the release or an end of the video (`MediaSeek.HeldSkip`). Else as Cursor |
| **Touch swipe** | Smart focus: each 260 touch points along one axis moves the highlight once (`LinkSwipe`); a swipe up begun with the page at its top raises the toolbar, and a swipe left begun at its leading edge opens the sidebar, when nothing lies that way. Pointer: moves it (BVC:1027). Click Only: nothing. Keyboard: each 260 touch points is one press of that arrow key | Move Pointer: drags. Click Only: nothing | Moves focus (system); a swipe down over a page closes it, as Down does: the focus engine reaches a strip under the toolbar (`ToolbarDownCatcher`). In the sidebar: moves focus (system); a swipe right from a row below the top one closes the sidebar, as Right does: the focus engine reaches a strip past the rows (`SidebarRightCatcher`) | Moves focus (system) | Moves focus; as the arrows, a carried tile and the sidebar from a shelf's first item included | Moves focus: no swipe closes a card (owner, 2026-11-12) | Moves focus | Moves on the keyboard | AVKit: scrub | As Cursor: no scrubbing ([Seeking in full screen](#seeking-in-full-screen)) |
| **Touch click** | The clickpad's press is Select: see Select press | | | | | | | | | |
| **Touch tap, no click** | Nothing: 8 touch points of travel before a move. With Settings > Siri Remote > Tap to Click on, a light tap does what Select does, in smart focus and with the pointer, not in Click Only, and not while the page's own media plays ([Tap to Click](#tap-to-click)) | Nothing | Tap to Click: activates the focused control; else nothing | Tap to Click: activates the focused row | Tap to Click: activates the focused item | Tap to Click: opens the tab | Tap to Click: activates the row, the PIN pad's key; the pattern pad takes none | Nothing: a tap would type | AVKit | As Cursor |
| **Touch rest** | At a screen edge, with Move Pointer, keeps the page scrolling (BVC:1179); the phone's touchpad gets the same from its pushes against an edge (`EdgePush`, [`remote.md`](remote.md)) | As Cursor | System | System | System | System | System | System | AVKit | As Cursor |
| **Siri / mic button** | System: hold for Siri | System | System | System | System | System | System | System: hold to dictate into the field | System: Siri | System |
| **TV button** | System: TV app or Home; hold for Control Center; double for the App Switcher ([Apple](https://support.apple.com/102337)) | System | System | System | System | System | System | System | System | System |
| **Volume, Mute, Power** | System | System | System | System | System | System | System | System | System | System |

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
row 16); then one press only pauses or plays it, and pressing Play/Pause
twice within half a second raises the toolbar, the media as it was
([Play/Pause twice over page media](#playpause-twice-over-page-media)). On the owner's TV (2026-11-08) a
tap paused a page's radio this way, so the old menu could not be reached
without stopping the music. Holding Play/Pause now raises the toolbar while
page media plays (the shown tab's, or a tab playing behind it) when the
press reaches the app, which on the Apple TV it never does; the toolbar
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

### In the PDF reader

The reader takes the arrows and Select itself; Back and Play/Pause reach
the browser, as on a page. PDF.js draws the pages in a web view of the
reader's own that takes no input: the reader's view keeps focus and sends
it each turn ([`engine.md`](engine.md#pdfs)). Checked in the tvOS 27.2
simulator (`PDFReaderTests` and by hand), not on the Apple TV.

| Input | What happens |
| --- | --- |
| **Right, Down** (press or keyboard arrow; Page Down) | The next page. At the last page, nothing |
| **Left, Up** (Page Up) | The previous page. At the first page Up raises the toolbar and Left opens the sidebar, as at a page's top and leading edge (`PDFPageTurn`) |
| **Select** | Zooms the page to twice its fitted size, top first; again, back to fitted. A page turn also fits it again |
| **Touch swipe** | While zoomed: scrolls the page, which follows the finger. Fitted: nothing |
| **Back** | Closes the reader onto the page the link was on, with the highlight back on the link; a toolbar raised over the reader collapses first |
| **Play/Pause** | The toolbar, showing the document's address; the cycle goes on as on a page. Back from the toolbar returns to the reader. The toolbar's page menu has one row over the reader, Find on Page, which searches the document's text; the find bar's Next and Previous turn to the match's page |
| **Select hold, Play/Pause hold** | Nothing of the reader's; the held Play/Pause raises the toolbar while page media plays, as elsewhere |
| **Phone** | Back closes the reader, Menu raises the toolbar, Home leaves for the home page. The touchpad, clicks and the Page tab rest; there are no page buttons |

### In the native player

AVKit takes every input in the full-screen player, with one addition
(owner, 2026-12-17; the idea is sofa-tv-browser's, `2cf52ae` and `efa6da8`,
GPL-3.0, idea only):

- **Select held** (0.5 s, `HeldDoubleSpeed` in BrowserCore) plays the
  video at 2× while it is down, with a small "2×" badge in the picture's
  top corner. At the release the speed from before comes back, a speed
  picked in the speed menu included; a pause during the hold stays.
- **Only over a playing video with the transport bar hidden**, and only
  for an item AVFoundation can play fast (`canPlayFastForward`; a live
  stream at its live edge cannot). With the bar up, Select belongs to its
  focused control; on a paused video, AVKit's own Select plays it.
- **A short press is still AVKit's.** The hold is a press recognizer on
  the player's view that AVKit's own Select recognizers wait for: a short
  press ends it at once and AVKit clicks as before; a hold cancels the
  press, so it never also clicks. The browser's own held Select (the link
  menu, the pointer switch) sits on the browser's view, under the
  presented player, and never sees it.
- The log says `Native player: 2× while Select is held` and `Select let
  go, back to 1×`. `PlaybackHardening/testHeldSelectPlaysTheNativePlayerAtDoubleSpeed`
  checks it in the simulator; how it feels on the Siri Remote is a TV
  check ([`device-checklist.md`](device-checklist.md)).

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
- **Game controller** (Xbox, DualSense, MFi): on a page, the sticks move the
  pointer and scroll, and its buttons open tabs, history and zoom; A, B and
  the d-pad are Select, Back and the arrows as tvOS makes them. See
  [Game controllers](#game-controllers).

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

| Phone input | Page (any mode) | Page menu, Share | Start page | Tabs grid | Panels | Search | Native player |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Back** | Lowers the raised toolbar; then as the remote's Back up to the tab's first page (stops the picker, puts an enlarged video back, drop, go back), then nothing: never closes the tab or leaves the app (`phoneBack`, Phone:297) | Closes it, through its own dismiss (PScreen:186) | Back to the tab's page if it has one, else nothing | Closes it | One level: an alert's Cancel, a pushed page, else the panel through its own dismiss (PScreen:186) | Closes it | Closes the player |
| **Menu** | The Play/Pause cycle: the toolbar, the sidebar, the page (Play/Pause without the double-press wait) | Nothing | Focus to the toolbar's address, and back | Nothing | Remote Controls Guide: closes it, back to Settings, as the remote's Play/Pause. Nothing in the others | Nothing | Nothing |
| **Home** | Home page or start page, as the old menu's Home did | Closes it, then Home | Home | Closes it, then Home | Closes it, then Home | Closes it, then Home | Refused (`busy`) |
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
   Free in panels but the Remote Controls Guide, which it closes
   (owner, 2026-11-12). In Tab History and the tabs grid it returns to the
   page (owner, 2026-11-13 and 2026-11-14), so it is spoken for in every
   screen that had a use for it.
2. **Select hold in the page menu and Share.** Free. (The old menu took it
   on Back and Forward for Tab History; the toolbar's Back and Forward do now.)
3. **Play/Pause hold on the start page.** Free, but Play/Pause there puts
   focus on the toolbar's address, so voice search is two presses away.
4. **`tvRemoteOneTwoThree`, `tvRemoteFourColors`.** Free, but only some
   other remotes have them (unverified which).

Not free, though they look it: **Back double** (each Back acts on its own,
when the button goes down), **Back hold** (system), **Select double** on a
page (the page's own double click), and the Siri, TV and volume buttons
(system).

Taken on 2026-11-07: **Play/Pause double on a page** switches the touch
surface between Move Pointer and Click Only.

None of these is a hold on a page with the pointer, which is where the
Magnifier (C6) needed one: a held Select, a held Play/Pause and a held Back
are all taken there, so the page menu turns it on ([Magnifier](#magnifier)).

## The touch surface switch

Owner's request: switch Settings > Siri Remote > Touch Surface without
opening Settings. Two places were weighed:

- **Double click of the touch surface** (Nebula's and HSBTV's mode
  switch). Select's double is the page's: today the second click reaches the
  page with `detail` 2 and a `dblclick`, and the first click is never
  delayed. Taking it would hold back every single click on every page until
  a second one is ruled out (Nebula waits 0.3 s), break double clicks on
  pages, and clash with Switch Modes With > Double Click, which then used
  it for Cursor, Scroll and Drag (both removed on 2026-11-15).
- **Double Play/Pause on a page.** Built first: free before, but a single
  Play/Pause on a page then had to wait 0.25 s before the menu opened, to
  rule out a second press (`XCUIRemote`'s double press left 0.17 to 0.20 s
  between presses; 0.2 s missed one in four).
- **Holding Select** (chosen, owner, 2026-11-07). It was already the mode
  switch (grab a draggable thing, else Scroll mode), so it now steps on
  through three: the pointer moving with the thumb (Touch Surface: Move
  Pointer), Click Only, Scroll mode, then the pointer again (`ModeCycle` in
  BrowserCore, with tests; UI test `testHoldSelectCyclesModes`). Link mode
  joined the cycle on 2026-11-09, as the second step ([Smart focus](#smart-focus)). On a
  draggable thing it still grabs it. Play/Pause opens the menu at once
  again, and its double press is free. The toasts say "Touch Surface:
  Clicks Only", "Scroll Mode — swipe to scroll" and "Touch Surface: Move
  Pointer"; the touch setting changes itself, so Settings shows it.
- **One page, two modes** (owner, 2026-11-14, stage 6c). Smart focus became
  the default, and the hold became a switch for the page on screen: smart
  focus to the pointer and back, a grab where the pointer is over something
  draggable (`HeldSelect` in BrowserCore, with tests; UI test
  `testHoldSelectSwitchesThisPageToThePointerAndBack`). It writes nothing:
  a site's lasting choice is the page menu's Pointer Mode, the profile's is
  Settings > Siri Remote > Pointer Mode (Touch Surface before). Click Only
  and Scroll mode left the hold; Click Only is reached in Pointer Mode.
  Scroll mode, then reached only from Switch Modes With > Double Click (the
  old menu's Scroll Mode went in stage 6d), was removed with that setting on
  2026-11-15 (ROADMAP 6i).

## Smart focus

Built 2026-11-09 as link mode (candidate C1), the default since stage 6c
(owner, 2026-11-13). How it works: [`engine.md`](engine.md#smart-focus).

- **A Pointer Mode choice, not a new switch.** Settings > Siri Remote >
  Pointer Mode (Touch Surface until stage 6c, `settings.pointerMode` since
  2026-11-16) says what the
  thumb and the arrows do: Smart Focus, Pointer or Click Only, the same
  three as a site's Pointer Mode in the page menu. Drag mode stays what it
  is and comes back to the page's mode when it ends (a drop).
- **Held Select switches the page** between smart focus and the pointer
  ([The touch surface switch](#the-touch-surface-switch)). No toast names
  smart focus; the pointer's toast names it ("Pointer", "Click Only").
  On a link the hold opens the link menu instead, whose last row is the
  same switch ([Link actions](#link-actions)).
- **VoiceOver.** The pointer is a picture; nobody using VoiceOver can aim
  it. While VoiceOver runs every page is in smart focus, whatever the site
  or a hold says, a hold does nothing but drop a grab, each move posts the
  element's name as an announcement, and the surface's hint describes the
  arrows. Not checked: whether tvOS VoiceOver hands the arrows to the
  page's surface at all, or moves its own cursor instead (the simulator has
  no VoiceOver; needs the TV).
- **What does not change:** Play/Pause and its hold, Back, Page Up and
  Page Down, the phone's buttons. Arrow Buttons and
  Snap to Links do not apply in smart focus. The phone's touchpad shows the
  pointer for the page, as a held Select does; the phone's Select clicks
  the highlighted element while smart focus lasts.
- **No focus click.** tvOS gives an app its focus sound only for its own
  focus engine's updates, and the highlight is not one
  ([`engine.md`](engine.md#smart-focus)), so it moves in silence.

## Pointer auto-hide

Built 2026-12-18 (candidate C3), after TV Bro and tvOSofaBrowse, which
both hide a still pointer after 5 s and take the next press to show it.

- **Settings > Siri Remote > Hide Pointer When Idle**, on by default, and
  on the phone's settings page. With the pointer (Pointer or Click Only),
  5 s without a move fades it out (`PointerIdle`).
- **The first Select after the fade only shows the pointer.** A click on a
  pointer nobody can see would land where the viewer did not aim. The next
  Select clicks. A held Select also only shows it.
- **What brings it back:** a move by the thumb, the arrows, the phone's
  touchpad, edge scrolling, a click, or that first Select.
- **Where it never fades:** smart focus and Keyboard (no pointer there),
  Drag mode, a held Select or arrow, the toolbar raised over the page, and
  any panel or menu over the page. Closing one starts the 5 s again.

## Keyboard mode

Built 2026-12-18 (candidate C7), after aiostreams-tvos, which sends a
site's arrows as keys. For a site with its own TV or keyboard layout (a TV
web app, a game) that reads the keyboard and ignores the pointer.

- **A site's Pointer Mode,** in This Site, the page menu and the phone's
  This Site: Keyboard. The profile's Pointer Mode does not offer it
  (`PointerMode.profileChoices`): it suits single sites, not the web.
- **What the page gets:** the arrows send ArrowUp, ArrowDown, ArrowLeft and
  ArrowRight (keyCode 38, 40, 37, 39) as keydown, repeats while held
  (`KeyRepeat`: from 0.4 s, every 0.1 s) and keyup. A swipe sends one press
  per 260 touch points. Select and Tap to Click send Enter (keyCode 13).
  The pointer and the highlight are hidden.
- **The way out stays the browser's:** Play/Pause and its hold, Back,
  Page Up and Page Down never reach the page. A held Select switches the
  page to the pointer, with a toast, and a new page starts in Keyboard
  again. The phone's touchpad also switches it to the pointer. A toast
  says this when a page enters Keyboard.
- **How the keys arrive** (`KeyDelivery`, measured in
  [`2026-12-18-key-delivery.md`](research/2026-12-18-key-delivery.md)):
  with Trusted Clicks on, WebKit presses the key itself (`isTrusted`
  true); off, or where WebKit refuses, the pointer world's script
  dispatches the events at the focused element (`isTrusted` false). On
  both, a focused button's Enter clicks it, and the arrows do not scroll
  the page.
- **Under VoiceOver** the page is in smart focus, as for every Pointer Mode.
- **Over a full-screen video** the arrows stay keys: the site's own player
  takes them, not the browser's 10 s skip.

## Magnifier

Built 2026-12-18 (candidate C6), after tvOSofaBrowse, whose held Select
opens a lens at half pointer speed. Here every hold on a page was taken
([Free slots](#free-slots)), so the page menu's Magnifier row turns it on
and off ([`c06-magnifier.md`](roadmap/candidates/c06-magnifier.md)).

- **What it shows:** a lens 480 by 300 points beside the pointer, with the
  page around the pointer at 2×, and a ring in its middle where Select
  clicks (`Magnifier`, `MagnifierView`). The page keeps its zoom.
- **Where it sits:** above the area it shows, or below it near the top of
  the screen, centred on the pointer and inside the safe area. It never
  covers that area, so the target stays in view beside its enlargement.
- **What changes while it shows:** the pointer moves at half speed (a
  swipe, the arrows' step and glide, the phone's touchpad); Snap to Links
  waits, and Hide Pointer When Idle does not fade the pointer. Select,
  Tap to Click and the phone's Select click at the pointer as always.
- **What ends it:** Back (before anything else Back would do), the page
  menu's row again, another tab, and the page leaving the pointer (a held
  Select back to smart focus, or a new page that forgets the hold). The
  toolbar, the page menu, a panel or Drag mode hide it until they close.
- **Smart focus and Keyboard:** Magnifier switches the page to the pointer
  for this page, as a held Select does, and the lens follows the pointer.
  Under VoiceOver the row is dimmed: the page is in smart focus and nobody
  aims the pointer.

## Game controllers

Built 2026-12-18 (candidates C2 and C46). A paired extended gamepad (Xbox,
DualSense, MFi) drives a page; the Siri Remote, a micro gamepad, is left
alone.

| Input | On a page | Where it comes from |
| --- | --- | --- |
| Left stick | Moves the pointer: round dead zone 0.2, then squared, up to 1500 points a second at the default Pointer Speed. In smart focus it switches the page to the pointer, as the phone's touchpad does. In Keyboard mode it sends arrow keys, repeating as a held arrow does | The browser (`GamepadDriver`) |
| Right stick | Scrolls the page under the pointer, up to 2400 points a second at the default Scroll Speed | The browser |
| A | Select, with its hold (the link menu, Drag), its Enter in Keyboard mode and its reveal of a faded pointer | tvOS: a Select press |
| B | Back | tvOS: a Menu press |
| D-pad | The arrows, as the remote's | tvOS: arrow presses |
| X | New tab | The browser; tvOS's Play/Pause copy of it is dropped |
| Y | Tab History | The browser; tvOS's Play/Pause copy, if any, is dropped |
| LB, RB | The previous or next tab of the same side (normal or private), round the end | The browser |
| LT, RT | Zoom out, zoom in | The browser |
| Menu, Options, Home | Left to tvOS | tvOS |

- **Only on the page:** nothing presented over it, the toolbar down and
  not focused, no sidebar. On every focus screen (menus, Settings, the
  start page, the sidebar) tvOS's own handling stays: its A, B and d-pad
  move focus as the remote's buttons do, and the sticks and other buttons
  do nothing.
- **tvOS's copies:** tvOS turns a controller's input into events sent
  through the responder chain unless an app opts out
  ([Apple's Game Controller programming guide](https://developer.apple.com/library/archive/documentation/ServicesDiscovery/Conceptual/GameControllerPG/ControllingInputontvOS/ControllingInputontvOS.html)),
  and the HIG has A activate and B go back. An open-source tvOS browser
  logged which: A as Select, B as Menu, the d-pad and the left stick as
  arrows, X as Play/Pause ([shishiv30/tvOSBrowser](https://github.com/shishiv30/tvOSBrowser),
  `docs/input-signals.md`; ideas only, it has no licence). Opting out
  (`GCEventViewController`) takes the Siri Remote's presses from UIKit too,
  so the browser keeps tvOS's copies and works with them. The browser
  drops an arrow press while the left stick leans (0.3 s), unless the d-pad
  is down, and a Play/Pause within 0.6 s of X or Y (`GamepadPresses`). A
  remote's own presses outside those windows pass.
- **Read each frame, no handlers:** the browser reads the controller's
  state on the display link and sets no handler on it: WebKit sets its own
  on the same buttons once a page uses the Gamepad API, and each would
  replace the other's.
- **A page's game owns the pad** while it polls `navigator.getGamepads()`:
  two reads within a second, the last under a second ago
  (`GamepadOwner`). Then the sticks leave the pointer still, X, Y, the
  bumpers and the triggers do nothing, and tvOS's A, B and d-pad presses
  made from the pad are dropped too, so B does not leave the game. The
  Siri Remote still works. The ownership ends a second after the last read
  and with the page. A toggle was the other option: it asks the viewer to
  know which pages read the pad, and the polling says it already.
- **What the page sees** (C46): WebKit on tvOS builds the Gamepad API but
  gives a pad's input only to a web view whose content view is the first
  responder ([`engine.md`, Gamepad API](engine.md#gamepad-api)), which this
  app's never is. So the browser bridges it: `navigator.getGamepads()`
  lists the pad in the W3C standard mapping, named `<vendor> Extended
  Gamepad` as WebKit names it, after the first button press, with
  `gamepadconnected` and `gamepaddisconnected` (`PageFunctions.gamepadBridge`).
  The bridge comes in once the controller is used (a button down or a
  stick pushed), not when it connects, and goes with it: a paired pad
  nobody holds, and the controller the tvOS simulator reports with nothing
  attached, change no page. A page that started earlier gets it in its
  main frame when it is on screen, its other frames at their next load.

## Link actions

Built 2026-11-16 (candidate C5). A held Select over a link opens a menu of
what can be done with it, as touch and hold on a link does in Safari on
iOS. tvOS's own action sheet draws it: the link's name as its title, its
address under it, so the viewer sees where it goes before choosing, and
Back or Cancel closes it.

- **Which link:** in smart focus, the one around the highlighted element,
  and only while the highlight is on screen (Select acts only on what is
  highlighted). With the pointer, the one around the element under it. The
  link is the element or its nearest `<a href>` or `<area href>` ancestor,
  out of shadow roots to their hosts (`PageFunctions.linkAround`). A frame
  from another origin is asked in that frame, as a click is.
- **The address is WebKit's:** the link's `href` property, resolved
  against the document's base. Only http and https links get the menu; a
  `javascript:` link (it runs the page's code), `mailto:`, `tel:`, `data:`
  and `blob:` do what the hold does off a link (`LinkActions`).
- **Read in an isolated world:** the main frame's pointer world, a frame's
  client world, never the page's own, so the page cannot change the answer.
- **The rows** (`LinkActions.rows`): Open in New Tab, Open in New Private
  Tab, Add Bookmark, Save for Later (Remove from Save for Later when the
  link is saved), Share…, then the hold's own switch: Use Pointer (or Use
  Click Only) in smart focus, Use Smart Focus with the pointer, and Cancel.
  Both new tabs open after this tab and are shown; Back on their first
  page closes them and returns here, as for a link the page opens in a new
  tab.
- **Share…** opens the toolbar's Share menu for the link's address instead
  of the page's (`presentShareMenu(for:)`): Send to Phone, QR Code and the
  rest act on the link, with the private tab's rules Share already has.
  Open in Infuse is left out, since it asks the page for its video. Send to
  Phone and QR Code were rows of their own until 2026-11-16, when the owner
  moved them under Share to keep the sheet short.
- **A private tab** offers only Open in New Private Tab: a normal tab would
  put the link in History. Guest, whose tabs are all private, gets the same
  and no Add Bookmark. A link saved already has no Add Bookmark. Save for
  Later follows Share's row: a private tab has it, Guest does not (Share
  dims it; the sheet leaves it out).
- **What changed:** on a link, smart focus's hold used to switch the page
  to the pointer, and the pointer's hold to grab or switch back. Both are
  now the menu's last row, so the pointer is one hold and one press away
  from a link, and one hold anywhere else.
- **A link inside something draggable** (a carousel of linked cards with a
  grab cursor), with the pointer: hold and move grabs it and drags, as
  before the menu; hold and let go without moving opens the menu, as touch
  and hold does on the iPhone (owner, 2026-11-16). The menu waits for the
  release, so a move of `LinkActions.grabDistance` (24 points) while Select
  is down turns the hold into a grab of what is under the point where it
  began (`holdBecomesGrab`); Drag mode then lasts until a click drops it.
  A thumb resting on the clickpad drifts less than that. With nothing
  draggable there, the move changes nothing and the menu opens on release.
  Smart focus has no pointer to move: its hold always opens the menu.
- **Not changed:** Drag mode's hold still drops the grab, and under
  VoiceOver the hold still does nothing. Share's Send to Phone sends the
  same link, by the same rules.

## Tap to Click

Settings > Siri Remote > Tap to Click, off by default (built 2026-11-15,
[research](research/2026-11-15-pin-entry-and-clickpad-touch.md), part B).
With it on, a light tap on the clickpad does what a Select press does, on
the page and on the other screens (owner, 2026-11-15). How it is wired:
[`engine.md`](engine.md#tap-to-click).

- **On a page:** a click at the pointer, or in smart focus the highlighted
  element (with no highlight on screen, the tap shows it). Held Select
  stays a press: a tap never switches the page to the pointer or grabs.
  Click Only and Drag mode ignore taps.
- **Not while the page's own video or audio plays** (owner, 2026-11-15):
  a thumb resting on the clickpad would pause the film. A press still
  clicks. Once the media is paused, taps click again at once.
- **On every other screen** a tap activates the focused control: the
  toolbar's buttons, the sidebar's rows, the page menu, Share, a held
  Select's menu and other alerts, Settings and its switches, choices and
  pages, the other panels, All Tabs, the start page, the error screen, the
  profile picker and the PIN pad's keys (owner, 2026-11-15).
- **Taken by nothing:** the pattern pad, AVKit's player and the keyboard.
  A pattern is entered with arrow clicks and swipes; a tap has no
  direction, so it enters no step, and a stray one costs nothing. AVKit
  answers the touch itself. On the search screen and a page field's
  prompt a stray tap would type a key or pick a result.

A touch is a tap only when all of these hold (`TapToClick` in BrowserCore,
with tests), on every screen alike:

- It lifts within 0.18 s of landing (libinput's tap timeout; its own
  measurement put 95% of taps under 0.12 s).
- It travels no more than 8 touch points, the pointer's dead zone, so a
  touch that moved the pointer never clicks.
- No press began or ended while it was down, and none was held when it
  landed. A click on the clickpad is the Select; the touch under it adds
  no second click.
- It landed at least 0.3 s after the last touch lifted and 0.5 s after the
  last press. This keeps a thumb that comes back down after a swipe, or
  settles after an arrow, from clicking. It also means a quick double tap
  clicks once; a double click needs two presses.

Apple's guidelines ask that only a press selects in the focus engine. The
owner chose taps there too, under the same opt-in setting.

What only the TV can show: whether the clickpad's touches reach the
window's recognizer on every screen (the simulator sends none; the UI
tests feed taps through agent access's `key tap`), and whether a resting
thumb, picking the remote up or handing it over makes taps that pass the
rule ([`device-checklist.md`](device-checklist.md), items 22b and 22c).
`atv.py`'s `tap` step sends one to the TV
([`testing.md`](testing.md#touch-surface-swipes-and-clicks-pyatv)).

## Play/Pause twice over page media

Built 2026-11-15, design C of
[the held Play/Pause bug](bugs/2026-11-08-held-play-pause-missed.md). While
page media plays, tvOS gives the Siri Remote's Play/Pause to WebKit's Now
Playing player instead of the app, so a press can only play or pause it,
and a hold never reaches the app on the Apple TV.

- **One press** pauses or plays the media, as before.
- **Two within half a second** raise the toolbar, as a held Play/Pause
  does when it reaches the app. Each press toggled the media, so it ends
  as it was before the first: playing media plays on under the toolbar.
- **The second press reaching the app** (WebKit may already have told
  tvOS the media paused): the app's own Play/Pause raises the toolbar, and
  the media the first press paused plays again.

How the presses reach the app: WebKit gives the command to the page's
`navigator.mediaSession` handler for `play` or `pause`. The browser sets
both in every frame, in its client world; they play or pause the media
and tell the app (`MediaDoublePress` in BrowserCore counts them). A page
that sets its own handlers gets them wrapped, so its handler still runs
([`engine.md`](engine.md#playpause-twice-over-page-media)). Not with Hide
What's Playing: that setting turns the Media Session API off, so no
handler can be set, and a press there only pauses or plays.

## Show Remote Presses

Settings > Advanced > Show Remote Presses (C52, 2026-12-18; off by default,
per profile) draws a see-through Siri Remote in the bottom-right corner and
lights up each press on it, so a screen recording shows what was pressed.
The drawing is the app's own: plain shapes, no artwork of Apple's.

- **What lights.** Up, Down, Left, Right, Select, Back and Play/Pause, from
  the moment the press starts until a quarter second after it ends. A press
  held half a second or longer keeps a thicker outline while held (Select
  hold, a held Back). A finger on the clickpad shows as a dot that moves
  with it. TV, Siri, volume, mute and power are drawn but never light:
  tvOS keeps those presses and the app never sees them
  (`RemoteButton.canLight`).
- **Never in the way.** The drawing is a window of its own over the app's,
  never key and with touches off, so focus and every press stay where they
  were. It reads presses and touches with recognizers that never recognize,
  as Tap to Click does, on the key window only, so each press shows once
  (`RemoteVisualizerWindow`, `RemoteVisualizer`). The page's snapshots and
  the tab grid's thumbnails come from the web view and do not hold it; the
  privacy cover goes over it.
- **Identifier.** `remoteVisualizer`; its accessibility value is the last
  press it showed (`down`, `select held`), which
  `RemoteVisualizerTests` reads.

## What other TV browsers map

Read from their code or READMEs (2026-11-07); nothing was taken.

| Browser | Mode switch | Play/Pause | Back | Video keys |
| --- | --- | --- | --- | --- |
| Nebula / tvOSBrowser (`BrowserRemoteInputController.m`) | Double click of the touch surface toggles cursor and scroll; each single click waits 0.3 s for it | Press: quick menu. Double: side menu | Back, or an "Exit App?" alert | Native player: a double press of Left or Right skips 5 s; a single press does nothing |
| Webby (our base) | Select held 0.55 s toggles Cursor and Scroll | Press: menu | Back, close the tab, start page | None |
| Eugene's AppleTVBrowser (README) | Double click toggles cursor and scroll | Press: quick menu. Double: side menu | Back; on a tab's first page offers to quit | Edge presses skip 10 s; swipe down shows -10, play, +10 |
| HSBTVBrowser / Tanghulu (README) | Double click cycles Click, Scroll, Touch and Drag | Press: play or pause the page video. Double: advanced menu. Held: full screen. Its README notes tvOS takes the first press while a video plays | Back | Left and Right seek the page's video |
| TV Bro, Android (`CursorDrawerDelegate.kt`, `ShortcutMgr.kt`) | A long OK press opens a cursor menu | Media keys go to the page | Back; held B on a game controller only | Every key can be bound as a short or a long press |

For a game controller, Microsoft Edge on Xbox
([its guide](https://www.microsoft.com/en-us/edge/learning-center/how-to-use-microsoft-edge-on-xbox),
read through a search summary on 2026-12-18) moves a cursor with the left
stick and scrolls with the right; B goes back, X opens a new tab, Y shows
history, and the bumpers switch tabs. This app's mapping (C2) is the same,
with the triggers for zoom. shishiv30/tvOSBrowser has a Game Mode that
drops every press, the remote's too, while a page game plays; here only
the pad's presses are dropped. Downloader and Sofa TV, also named in the
C2 row, were not read.

None of them maps a held Back on a TV remote to anything, which fits tvOS
keeping it. Only TV Bro lets people bind keys themselves.

Holding the Siri Remote's Back button never reaches the app (tvOS takes it
for the Home Screen, measured above), so Tab History, a desktop browser's
held Back, sits on a held Select over the toolbar's Back or Forward instead.
The phone has its own Back button, which the app does see: a held Back on
the phone can open Tab History through `BrowserAction.tabHistory` once the
phone panel sends it (left to the phone remote's rewrite).

## Seeking in full screen

Built 2026-11-15 (candidate C19; C12's skip buttons were removed on
2026-11-16). The TV app's way: a click on the clickpad's left or right edge
jumps 10 s back or ahead.

- **Over a page's video in full screen** (its own element full screen, or
  a `blob:` video enlarged in the page), Left and Right skip the video
  10 s. A full-screen element that shows no video (a game, a map, a slide
  show) keeps the arrows for the page. Up still raises the toolbar, Down
  is the page's, and Back ends the full screen.
- **Smart focus and the pointer alike.** In smart focus Left and Right
  moved the highlight among the player's buttons; with the pointer Right
  scrolled a page with nowhere to go and Left opened the sidebar, so a
  site's player in full screen could not be skipped. A swipe still moves
  the highlight or the pointer, so the player's buttons stay in reach.
  Click Only and Drag mode keep the arrows: there they are the only way to
  move the pointer or the grab.
- **Where it lands:** within 0 and the video's duration; a live stream,
  which has none, only within the range it can seek in, and not at all
  with none (`MediaSeek` in BrowserCore). Clicks quicker than the page
  answers add up. A toast says where the video is ("0:52 / 3:00", "0:30
  behind live", "Live"); at an end nothing moves and no toast shows.
- **Not built: swipe to scrub and held arrows that scan.** The TV app
  scrubs with a swipe while paused, over its own timeline with a preview
  picture, and scans with a held edge. A page's full screen has no
  timeline of ours to scrub along: drawing one would put the browser's own
  transport bar over the site's, and a swipe there is what moves the
  highlight or the pointer onto the site's own controls. Scanning would
  need a negative `playbackRate`, which WebKit's media elements do not
  play.
- **Held, Left or Right repeats the skip** every 0.5 s (owner,
  2026-11-16), the toast following each step. It ends at the release, at
  either end of the video and at a live stream's live edge, and when a
  screen covers the page. A step that comes due while the one before is
  still applied waits for it (`MediaSeek.HeldSkip` in BrowserCore). The
  native player keeps AVKit's own hold: Right held 3 s took the 30 s test
  video from about 0:02 to 0:29 (simulator, 2026-11-16).
- **The native player** keeps AVKit's own Left and Right (skip), held
  arrows (scan) and swipes (scrub), and nothing more. Skip Back and Skip
  Forward 10 Seconds buttons in its transport bar (C12) were built on
  2026-11-15 and removed on 2026-11-16 (owner): the clickpad's edge
  already skips 10 s, and Apple's TV app has no such buttons.
- **What stays:** Tap to Click still never clicks over a playing page
  video; Play/Pause twice raises the toolbar over page media; a Play/Pause
  of 0.6 s or more is a hold. Siri's and Control Center's skip and seek
  commands reach page media through WebKit's Now Playing player and the
  browser's media session handlers, which seek by `MediaSeek.target` and
  show the same toast (C18,
  [`engine.md`](engine.md#siris-skip-and-seek-over-page-media)); in the
  native player AVKit answers them. The phone remote's skip follows the
  same `MediaSeek` rule: over a page video it reads where the video stands
  and seeks to `MediaSeek.target` (`PhoneMediaScript`), and in the native
  player it is the player's own skip.
