# Current UI audit (agent report, 2026-11-12, main 9005b28)

98 screenshots (1920×1080) in design-research/current/. 61-phone-remote-panel.png shows the Mac's LAN address and a pairing code: never publish uncropped.

## Screen map (Select = click, Back = Menu button, P/P = Play/Pause)
- Remote Controls Guide (01, 63): first launch / menu > Help / start page > Controls; 8 icons + "Start Browsing".
- Start page (02–04, 95, 96): "Web Browser" wordmark, greeting, big clock, search card, Favorites grid (5/row), Frequently Visited, Browse row (Tabs, Bookmarks, History, Private Tab, Controls, Settings). Private start page (31): purple radial tint, Private pill.
- Page (05, 06, 19, 22, 67, 77): full-bleed WebKit, grey pointer disc, glass status capsule top centre (host + mode) fading out; private adds purple pill (33).
- Pointer modes (70–74): hold Select cycles pointer → Links (blue ring) → Clicks Only → Scroll (anchor ring), bottom toast.
- Menu (07–10, 20, 23, 34, 68): P/P; dark-tinted glass over page; header (avatar, lock, title+host on site colour, blocked count, This Site, context slot); address bar; TABS (4 thumbnails, New, All, Close); GO (8); PAGE (6); LIBRARY (10, two rows); THIS SITE (8 switches); scrolls with focus.
- Search/address (16–18, 21, 30, 32): full-screen UISearchController, one-line system keyboard, RECENT, suggestions (Search Google for…, Go to…, Bookmarks & History).
- This Site panel (11–15): host title, quick row of 7 glass buttons, grouped rows (PAGE; Privacy & Security folds; DATA).
- All Tabs (35, 36): title, New Tab / New Private Tab / Reopen Closed / Close All, 4-col card grid.
- Bookmarks (37, 38): 6-col tiles with star badge. History (39): date-grouped rows. Tab History (40): tree map.
- Settings (41–48): one long Form (Search, Appearance, Reading, Browsing, Siri Remote, Profiles, Phone Remote, Privacy, About); sub-screens 83–91, 50, 53.
- Alerts (49, 75, 76, 97): UIAlertController. Profile picker (56, 58, 59): "Who's browsing?" cards. PIN pad (54, 55, 57): round glass keys.
- Native player (24–29): AVKit with Subtitles, Subtitle Delay, Speed, Audio menus.
- Text field prompt (78): full-screen dark "Sign In to <host>". System keyboard (51, 65). Find bar (64–66): solid dark bottom bar. Reader (68, 69). QR / Phone Remote (60, 61). Install sheets (79–82). Hide an Element (92). Load error (98): blank white page. Top Shelf (93, 94): sectioned Favorites cards, site colour + enlarged favicon (blurry), no titles.
- Not captured: Allow Trusted Rules (regularMaterial card radius 40), Continue Watching row, Allow a new phone, Drag mode, My Filters, Website Settings list, Guest settings, Tab History branches, PiP.

## Visual language now
- No DESIGN.md. Only token module: enum Theme in Browser/UI/Components.swift (accent from 10 AccentTheme colours; backdrop gradient #0D0F1C → #050509; 8 monogram colours). Rule in TARGET.md: glass on controls/chrome, solid panels.
- System: Form/List, NavigationStack, .buttonStyle(.card), .glass/.glassProminent (menu header, ChromeButton, PIN keys), UISearchController, UIAlertController, contextMenu, AVPlayerViewController, system keyboard.
- Custom: MenuBackdrop (glassEffect regular tint black 0.5), PanelContainer/PanelBackground (solid gradient, 56 pt bold title left, 90 pt side padding), ChromeButton (124×100, 38 pt symbol, 20 pt semibold, radius 24, accent when on), SiteTile, FaviconView (radius size×0.24), SectionHeader (24 pt bold uppercase tracking 2), PrivatePill (purple), start header (76 pt heavy rounded gradient wordmark, 54 pt clock), Tab History map, PIN layout. UIKit CursorView.swift: CursorView 34 pt disc, LinkRingView r12, StatusHUDView glass (UIGlassEffect tint 0.75 black, r30, 26/22 pt), PrivatePillView r18, ToastView glass r26 30 pt. PageEntryViewController backdrop duplicate. Stopped-load notice BrowserViewController.swift:294. FindBarView.
- Fonts: fixed .system(size:) everywhere (18…140); text styles only 18 times; no type scale, no Dynamic Type.
- Radii: 40, 24, 28, 22, 18, 14, 56, 8, 4, 3, UIKit 30/26/18/17/12, size×0.24.
- Colours: accent, purple private, yellow star, red/orange warnings, stray literals (Tab History 0.11/0.12/0.16, PIN 1/0.55/0.5); backdrop duplicated.

## Navigation now
- No persistent chrome; address bar, tabs, navigation, library live in the full-screen P/P menu; Settings and This Site are full-screen panels (presentPanel); start page is a second home.
- P/P: page → menu, menu → close; All Tabs → close focused card; Tab History → open in new tab. Hold P/P: play video / menu while media plays. Back: page back → close tab → start page; closes menus/panels. Hold Select: modes on page; Tab History on Back/Forward; context menu on cards. Swipe: pointer / scroll.
- Bugs seen: Back in a pushed Settings page (NavigationLink: Search Engines, Ad Blocking, Userscripts, Edit Profile) closes all of Settings (ChoiceList fixed earlier, NavigationLink not). Remote Controls Guide out of date (hold P/P, 4-step mode cycle/Links mode, "Start Browsing" when opened from Help).

## Pain points
- Three title treatments; different grids for the same site object (start 5×250 with domain, bookmarks 6×250, tabs 4×380, menu thumbs 220×158); "Profiles" header not uppercase; "Forget All Phones" not red; Find bar solid custom; private search screen has no private look.
- Not Apple-like: 46-button control-panel menu; menu over white page goes muddy grey; Settings shows engine internals (counts, times, SHA-256, orange warnings); start page wordmark/greeting/clock; IP hosts get green "1" monograms; Top Shelf blurry favicons, no titles.
- Legibility: much 18–22 pt secondary text; Settings rows 66 pt with 22 pt captions; little focus lift on search results; menu address bar x 42–1878 outside 90 pt margin.
- Focus: All Tabs opens on first card not current; long-press menu anchored over neighbour once; Down from second Favorites row skipped Frequently Visited; new profile name field blank white with no placeholder; picture row icon overflows; PIN bottom row off grid.
- Feedback: unreachable address = blank white page; Send to Phone with no phone shows nothing.
- Conflicts with Safari-like design: no toolbar today (HUD/focus guard assume nothing focusable above the page); no sidebar; All Tabs close to an overview but needs private grouping and current-tab focus; start page close to Safari's sections but crowded; This Site ≈ page menu; owner-decided menu rules (fixed button places, dimmed never removed, 8 per row, MenuFocusMemory, MenuBehavior) need revisiting.

## Code structure and effort
- Tokens: UI/Components.swift (390) — low; build the token module first.
- Floating chrome: Browser/CursorView.swift (449) UIKit — low–medium.
- Menu: UI/BrowserMenuView.swift (614) + BrowserCore BrowserAction.menuBehavior, MenuRows, MenuFocusMemory, RecentTabs, SiteSwitches; UI tests testMenuRowsFitTheScreen, FocusTransitions — high (input model + docs).
- Start page: UI/StartPageView.swift (186), ContinueWatchingRow.swift — low (mind RemoteSurfaceView.isCovered, fade-in focus).
- Tabs/Bookmarks/History: UI/LibraryViews.swift (408), PageThumbnail.swift — medium.
- Tab History: UI/TabHistoryView.swift (645) + TabHistoryMap — medium (restyle).
- This Site: UI/SiteSettingsView.swift (718) — medium.
- Settings: UI/SettingsView.swift (909) + AdBlocking (329) etc., ChoiceRow/ChoiceStepper — medium–high; fix Back; internals behind Advanced.
- Search: UI/AddressSearchView.swift (216), UISearchContainerViewController — medium.
- Profiles: ProfilePicker (324), PinPadView (422), ProfileEditView (233) — low–medium.
- Prompts/sheets: PageEntryViewController, FindBarView, UserscriptInstallView, ExtensionsView, TVQuestionViews, PhoneRemoteView, PhoneApprovalView, SharePromptView, PageQRCodeView — low each.
- Host: Browser/BrowserViewController.swift (3,642): presentPanel, presentSearch, start-page host, HUD, FocusGuard, coveringScreen media suspension — high for persistent chrome.
- Top Shelf: low.
- Suggested order: tokens → one panel style (+ Back fix) → start page + Top Shelf → tabs/bookmarks/history → This Site → menu → toolbar/sidebar (plan changes in engine.md "The menu", remote-controls.md, BrowserCore tests).

Testing note: axe arrow presses into the tvOS 27.2 simulator dropped after reboots unless held ≥0.1 s with ≥0.7 s gaps.
