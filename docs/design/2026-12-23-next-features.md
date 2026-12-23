# The next features: what to choose

2026-12-23. Nothing here is built. The owner picks; a builder can start the
same hour from the item's section.

| | Feature | What you get | Size | Build it? |
| --- | --- | --- | --- | --- |
| **B1** | [Switch to Tab](#b1-switch-to-tab) | Type a few letters and go to the tab that has the page, instead of opening it twice | 1 to 2 h | **Yes, first** |
| **A** | [Translate a page](#a-translate-a-page), through Apple's service | Page Menu > Translate, and the article turns Turkish in place | 1 h trial, then 6 to 9 h | **Yes, if the trial works on your TV** |
| **B3** | [Choose the start page's shelves](#b3-choose-the-start-pages-shelves) | Switches that hide Frequently Visited, Recently Closed and the others | 1.5 to 2.5 h | Yes, switches only |
| **C57** | [Fingerprinting protection](#c57-fingerprinting-protection) | Private tabs are harder to recognise between visits | 1 h trial, then 1.5 to 2.5 h | Maybe, in private tabs only |
| B2 | [From Your iPhone shelf](#b2-from-your-iphone-shelf) | A list of pages the phone sent, which already opened | 2 to 3 h | No |
| B4 | [Privacy Report](#b4-privacy-report) | A count of what the block lists stopped this week | 2 to 3 h | No |
| C56 | [Bookmarks behind the PIN](#c56-bookmarks-behind-the-pin) | What a profile with a PIN gives today | 3 to 5 h | No |
| C54 | [Passkeys](#c54-passkeys) | Nothing: tvOS does not let a browser use them | – | No |
| D | [Arabic and Hebrew](#d-arabic-and-hebrew) | The app's own screens in both, from right to left | 9 to 14 h | Not until someone asks |

**Order: B1, the trial for A, A, B3, then the trial for C57.** B1 is small and
sure. A is worth the most, and its trial needs 15 minutes on the Apple TV,
which can wait for you while B1 is built.

**The one question that matters:** may a page's text go to Apple when you
press Translate? ([All the questions](#questions-for-the-owner))

**How the sizes were made.** An hour is one agent's hour from starting a
branch to handing it back; the merge gate and the Apple TV come on top.
Fourteen features merged since 2026-11-15 took 0.6 to 4.3 hours that way,
for 760 to 4,200 changed lines, by their commit times (Save for Later 1.6,
Favourites as web apps 2.0, Suggested Sites 4.3); others lay idle for days
and cannot be timed. The sizes here are estimates set against those
fourteen, and lower than the scale in the
[ranking of 2026-12-17](../research/2026-12-17-candidate-ranking.md).

## What changed since the last research

1. **Apple's translator may be within reach after all.** Its public API is
   still closed: `TranslationSession` is marked unavailable in the tvOS 27.2
   SDK, and [Apple's page](https://developer.apple.com/documentation/translation/translationsession)
   lists iOS, iPadOS, macOS and Mac Catalyst. But another Apple TV browser
   calls the private classes under it and reports page translation working on
   an Apple TV 4K (3rd generation) with tvOS 27.2
   ([its notes](https://github.com/dennisek-lab/tvOSBrowser/blob/main/docs/ERWEITERUNGEN.md)).
   Our survey of 2026-12-04 had listed that in one line, after the
   translation plan was written, and the plan never took it in.
   Checked here by reading the tvOS 27.2 simulator's own files: the
   classes, the text service and Turkish pairs are there. Not run by us.
2. **WebKit's own page walker for translators is in tvOS 27.2**
   (`_startTextManipulationsWithConfiguration:completion:`). It is a second
   way to do the plan's largest part.
3. **WebKit's fingerprinting switch is in tvOS 27.2 too**
   (`_setNetworkConnectionIntegrityPolicy:`). Not run by us.
4. **A tvOS browser still cannot use passkeys.** The entitlement for it is
   [macOS and Mac Catalyst only](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.web-browser.public-key-credential).

tvOS 27.3 came out on 2026-12-14. Nothing here was checked against it;
[a report on it](https://9to5mac.com/2026/12/14/tvos-27-3-available-now-with-these-new-apple-tv-4k-features/)
names no translation feature.

## A. Translate a page

**What you get.** An English article turns Turkish where it stands, with its
pictures, links and sign-in kept. Show Original brings the English back.

**With the remote.** Play/Pause for the toolbar, the page menu, Translate to
Turkish. The site's next pages in that tab come translated, until Show
Original. Website Settings has Translate Automatically for a site you read
often. These are the owner's answers of 2026-11-22
([plan](2026-11-21-page-translation-plan.md#the-owners-answers)), and they
stand.

### The ways to build it

| | 1. Apple's service, private classes | 2. Bergamot in a web view (the plan of 2026-11-21) | 3. The iPhone translates (C45) |
| --- | --- | --- | --- |
| Speed | 30 paragraphs in 0.2 to 1.2 s; the first text after 0.6 to 1.1 s (the other project's Apple TV, by its notes) | 12 to 17 words a second; the first sentence after 2.4 s, a screen in 6 to 17 s (measured on the owner's TV) | not measured |
| Turkish | listed with all eleven other languages of the app | small model, clearly below Google's | Apple's |
| Languages | 21 language and region codes, nothing to download | English and Turkish in the app, others by download | Apple's |
| Leaves the TV | **the page's text, to Apple** | nothing | the text, to your phone |
| Needs | internet; no account seen in the other project's notes | 49 MB more in the app, about 225 MB of memory | a native iPhone app |
| Can break | any tvOS update; Apple offers no promise for it | when Mozilla moves its files | with each iOS |
| Size | 1 h trial + 6 to 9 h | 10 to 16 h | not sized |

**Take 1, after a trial.** It answers 30 paragraphs in the time Bergamot
needs for its first sentence, so the main weakness of the plan goes. The app
already runs on private API (WebKit itself). Runner-up: 2, which stays ready
in the plan if Apple closes the door or you do not want the text to leave.
Not 3: a second app to keep, for one feature.

This changes a decision. On 2026-11-22 the owner chose Bergamot, before
anyone here knew of way 1. The quality of Apple's Turkish has not been
compared with Bergamot's: read one article in both in the trial.

### The trial (one hour, and 15 minutes on the TV)

- A test launch flag translates twenty paragraphs of our own text, English to
  Turkish and back, and logs the time, the route and any error. Simulator
  first, then the Apple TV.
- **Go:** both directions work twice on the TV, each in under 3 seconds,
  and the result reads at least as well as Bergamot's in
  [the research note](../research/2026-11-16-page-translation.md).
- **No go:** the sandbox refuses the service, or it asks for an account or
  an entitlement. Then stop and ask about way 2.

What the other project's notes say to watch for (ideas only: its code has no
licence, so nobody copies it; work from the class and method names in the
runtime):

- An app reaches only the text service, `com.apple.translation.text`. The
  working request is `_LTParagraphTranslationRequest`, sent with
  `translate:useDedicatedTextMachPort:`.
- Languages need their region (`en_US`, `tr_TR`).
- Offline models cannot be loaded from an app, so it works online only.
- Two calls crashed the system's translator: language detection given one
  string in place of a list, and marked ranges around a single short word.
  It restarts by itself; send the failed paragraphs again one at a time. For
  detection use Apple's public `NLLanguageRecognizer`, as Read Aloud does.

### Exists, and missing

- **Exists:** the design of the page side, the language rule, the menu row,
  the settings, the isolation tests and the draft strings, all in the
  [plan](2026-11-21-page-translation-plan.md#architecture-and-data-flow).
  In code: `BrowserTab.evaluateClientWorld`, `ReadAloudVoice.language`,
  `PageMenuRow` (`MenuLayout.swift`), `SitePreferences`,
  `PrivateSiteChoices`, `BridgeCheck` for private classes, `ReaderOffer.row`
  as the row's model.
- **Missing:** everything named "Translation". With way 1 the plan's engine
  page, worker, model files, download screen and licences (M1 and M4) are
  not needed. The engine is one file behind the plan's `TranslationEngine`
  protocol.
- **The page walker:** write our own, as planned: it sends what is on screen
  first, and Show Original is exact. Runner-up: WebKit's walker, less code,
  and it also covers `alt`, `title` and `placeholder`. It forgets an item once
  translated
  ([source](https://github.com/WebKit/WebKit/blob/main/Source/WebCore/editing/TextManipulationController.cpp)),
  so Show Original would have to reload the page and lose what you typed.
- **Two branches:** first the engine, walker, menu row and Show Original (4 to
  6 h); then Reader, Read Aloud, Translate Automatically and the phone's
  row (2 to 3 h).

**Tests.** The plan's package tests without the model ones, with a stand-in
engine so no test needs Apple. `TranslationTests` on `/translate`,
`/translate-dynamic` and `/translate-attack`, the whole `PageIsolationTests`
class, `SettingsCatalog`, and `e2e` for the phone's row. **Only the Apple
TV proves** the sandbox, the speed and the reading quality.

**Privacy.** The text of the paragraphs near the screen goes to Apple. Send
no page address, and log no text. Apple says of Safari that it discards a
page's contents after translating and stores the address for up to five
years, except from Private Browsing
([Safari & Privacy](https://www.apple.com/legal/privacy/data/en/safari/)).
Those words cover Safari, not our calls; nobody promises the same for us, and
the app must not claim it. So the first Translate asks once: "The page's
text goes to Apple to be translated." A private tab translates when you press
the row and never by itself. `privacy.md` gets a row.

**Worth it?** Yes. It is the one item in the four groups that makes pages
usable which are not usable now.

## B. Start page

### B1. Switch to Tab

**What you get.** Type "wiki" and a row says Switch to Tab, with the
article's title. Select goes to that tab as you left it.

**With the remote.** Play/Pause, Select on the address, type, Down to the
row, Select.

**Ways.**

1. *A row of its own under the one Return acts on* (recommended). At most three
   tabs, matched by title and host. A Bookmarks and History row for the same
   address goes away, so nothing shows twice. Return keeps doing what it
   says.
2. *A label on the existing site rows.* Half an hour less, but it misses a
   tab whose page is not in history, and one row gets two meanings.
3. *Switch without asking.* Rejected: sometimes you want a second copy.

**Rules.** The tab on screen is not offered. A normal tab's search never
names a private tab, and a private one offers private tabs only.

**Exists:** `SearchSuggestions.rows` and `SearchRow` (BrowserCore),
`AddressSearchView.swift`, `presentSearch` in `BrowserViewController.swift`,
`TabManager.select`. **Missing:** a `SearchRow` case, the list of open tabs
passed to the screen, one string in twelve languages.

**Tests.** `SearchSuggestionsTests` (match, order, no doubles, both sides of
private) and one `SearchScreenTests` case. The TV proves nothing extra.
**Privacy:** nothing leaves the TV. **Worth it?** Yes. A heavy page opened
twice costs memory that the TV is short of.

### B2. "From Your iPhone" shelf

**What you get.** A shelf of the pages your phone sent. Select opens one
again.

**Ways.** (1) A list kept at `openShared` in `PhoneRemote.swift`, a new
stored list with its budget, clearing and backup rules, and a new case in
`StartPageShelf`: 2 to 3 h. (2) *Save for Later on the phone*: the panel gets
Save for Later beside Open, and the page waits on the shelf that exists: 1
to 2 h with the panel and loader rebuilt.

**Worth it?** No to the shelf. A sent page opens at once, so it is already in
the tabs, in History or in Recently Closed, and the shelf would be a fourth
copy. Way 2 is the better idea if you want to send something for tonight.
The panel can list, mark and delete saved pages today, not add one
(`LibraryCommand.swift`).

**Tests** (way 2): `SavedPages` and command parsing in the package, `e2e` and
`e2e-secure` in full. **A real iPhone** proves only the feel. **Privacy:**
phone to TV over the paired session, nothing else.

### B3. Choose the start page's shelves

**What you get.** Switches for each shelf. On a family TV, Frequently
Visited, Recently Closed and Continue Watching tell the room what you
watched, and today they cannot be hidden.

**With the remote.** Settings > Search, where Suggested Sites on Start Page
is, becomes a Start Page group with a switch for each shelf.

**Ways.**

1. *Switches only* (recommended): 1.5 to 2.5 h. The order stays as you
   agreed it, Continue Watching first.
2. *An Edit screen with order and switches*, as Safari has: 3 to 4 h, with the
   Move behaviour of `TileCarry`. An order is set once and then never
   touched; empty shelves already hide themselves.

**Exists:** `StartPageShelf.shelves` (the one place that decides),
`showSuggestedSites` as the pattern in `BrowserSettings`, `SettingsCatalog`,
`BackupSettings` and `SettingsDescription`. **Missing:** five settings and
their strings.

**Rules.** Hiding a shelf hides it and deletes nothing. Top Shelf keeps its
own setting. With every shelf off, focus starts on the address, as it does
now with no shelves.

**Tests.** `StartPageShelvesTests`, `SettingsCatalog`, the backup round trip,
one start page UI test. The TV proves nothing extra. **Privacy:** nothing
leaves the TV; the switches sync through iCloud as other settings do.
**Worth it?** Yes, at this size.

### B4. Privacy Report

**What you get.** "1,204 trackers blocked in the last seven days" on the
start page. Select shows the days.

**Ways.** (1) A shelf with daily totals: 2 to 3 h. (2) One line in Settings >
Privacy: 1 to 1.5 h.

**Exists:** `webViewDidBlockLoad` in `BrowserTab.swift` and
`BlockedLoadCounter`. **Missing:** a store of seven daily totals (no site
names, nothing from a private tab, cleared with history), and an honest word
for the number: the lists count ads and annoyances with trackers, and one
file blocked twice counts twice.

**Worth it?** No. It is a number you can do nothing with, on the screen
meant for opening things. The page menu shows the count for the page you are
on, where it helps when a site breaks. If you want it, take way 2.

**Tests:** the day change, clearing, private tabs, all in the package.
**Privacy:** nothing leaves the TV; the totals stay out of iCloud.

## C. Privacy

### C56. Bookmarks behind the PIN

**What you get.** A folder of bookmarks that opens with your PIN.

**With the remote.** Today's way: open the sidebar, Select on the profile at
its top, choose the locked profile, enter the PIN. A hidden folder would take
Bookmarks, Hidden, then the PIN.

**Ways.** (1) A hidden list in the profile: 3 to 5 h. Every place that names a
bookmark must leave it out: the start page, the search screen, address
completion, Top Shelf, Siri, the phone's library, backups and iCloud. History
and Frequently Visited would still name the site after one visit. (2) *A
second profile with a PIN*, which exists: its bookmarks, history, tabs and
cookies are its own, Top Shelf and Siri never show them, and it does not
sync (`privacy.md`, Profile PINs).

**Worth it?** No. Way 2 hides more and costs nothing. Way 1 would look like a
lock and leak through history.

**Tests** (way 1): one per place named above, and all of them again for each
new place later. **Privacy:** nothing leaves the TV either way.

### C57. Fingerprinting protection

**What you get.** In private tabs, a site that draws hidden pictures or
sounds to recognise your TV gets a slightly different answer each session.
You do nothing.

**Ways.**

1. *WebKit's own switch, in private tabs* (recommended if the trial works).
   Safari has done this in Private Browsing since 17.0: noise in canvas, WebGL
   and audio readings, and fixed screen numbers
   ([WebKit](https://webkit.org/blog/15697/private-browsing-2-0/)). One value
   on the page preferences per navigation, beside Global Privacy Control in
   `BrowserWebView.swift`; set only the fingerprinting bit
   (`EnhancedTelemetry`,
   [source](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/API/Cocoa/WKWebpagePreferences.mm)).
2. *The same for every tab.* Safari 26 limits this to
   [known fingerprinting scripts](https://webkit.org/blog/17333/webkit-features-in-safari-26-0/).
   That list lives in a system part, `WebPrivacy.framework`, which is not in
   the tvOS 27.2 simulator's files. Without it every site would get the
   noise, sign-in checks and games too.
3. *Our own scripts in the page.* Rejected: a page can detect them, and they
   break sites. The bugs of November and December took our own traces out of
   the page.

**The trial (one hour, simulator):** a test page that reads canvas, audio and
screen size twice in two private sessions, with the switch off and on. If
nothing changes, close C57.

**Exists:** `BridgeCheck`, the per-navigation hook, `PrivateSession` for a
per-site Off. **Missing:** the bridge part, the setting (Settings > Privacy,
on), This Site's switch, the test page.

**Tests.** A package test of the rule, the new page in `PageIsolationTests`,
`SettingsCatalog`. The Apple TV proves that real sites still play video in a
private tab: the switch makes the screen look as large as the window, which
a player may use to choose quality.

**Privacy:** nothing leaves the TV. **Worth it?** Maybe. Few people browse on
an Apple TV, and a site can still tell the browser from ordinary Safari
([`privacy.md`](../privacy.md#what-a-page-can-tell-about-the-browser)), so it
makes you harder to follow, not invisible. The price is low if WebKit does
the work.

### C54. Passkeys

**What you would get.** Sign in with the iPhone's Face ID.

**Why not.** Apple's rule for a web view: an app cannot use passkeys "for
services that you haven't configured as the app's associated domains"
([Supporting passkeys](https://developer.apple.com/documentation/authenticationservices/supporting-passkeys)).
The way out for browsers is
[`ASAuthorizationWebBrowserPublicKeyCredentialManager`](https://developer.apple.com/documentation/authenticationservices/asauthorizationwebbrowserpublickeycredentialmanager)
and its entitlement, and the tvOS SDK marks the class unavailable. Our
measurement of 2026-11-15 fits: a page finds the passkey object and almost no
abilities behind it
([note](../research/2026-11-15-web-platform-support.md)).

**Ways.** (1) A spike to confirm it: one hour for an answer the SDK already
gives. (2) Our own passkey client that shows a QR code for the phone: weeks of
security code that sits between you and your bank. **Do neither.** Close C54,
and look again with each new tvOS SDK. Sites fall back to a password, which
the iPhone can fill, or to a code.

**Tests, privacy:** none, nothing is built.

## D. Arabic and Hebrew

**What you get.** Menus, Settings and the phone remote in Arabic and Hebrew,
with everything mirrored. Arabic and Hebrew *pages* need nothing from this:
WebKit lays out their direction itself.

**Steps.** Settings > App Language, or the TV's own language: both are
languages of the Apple TV since
[tvOS 11](https://developer.apple.com/videos/play/wwdc2017/248), and in
27.2's own Settings app.

**Ways.**

1. *Mirror the whole app* (the right one): 9 to 14 h. System parts flip by
   themselves, custom ones do not
   ([Apple's guide](https://developer.apple.com/design/human-interface-guidelines/right-to-left)).
2. *Translate the text, keep the layout left to right:* 4 to 5 h. Rejected: it
   looks broken to anyone who reads these languages.
3. *Only the mirroring, checked with Xcode's pseudo-language:* 5 to 8 h, no
   new language. It finds the layout bugs, and gives no viewer anything.

**Exists.** Views written with leading and trailing; the translation tools
(`mise run l10n`); a new language needs no code. **Missing:**

- Places that count from the left: the toolbar (`ToolbarGeometry`), the
  sidebar and the Left press that opens it
  (`BrowserViewController+Sidebar.swift`, `openSidebarFromLeftEdge`), Tab
  History's map, the Share and page menus, a carried tile
  (`TileCarry.swift`), the arrows for Back and Forward. The pointer must *not* flip.
- The phone: 26 lines in three of its CSS files name left or right.
- Text: about 2,000 strings per language, a `PageWords` file, and the plural
  forms (six in Arabic, three in Hebrew).

**Tests.** `lint:strings`, a mirrored run of the toolbar, sidebar and start
page UI tests, `e2e`, screenshots of every screen. The TV proves how the
sidebar and Back feel. **Nobody here can read the result**; a reader of each
language must look.

**Privacy:** nothing leaves the TV. **Worth it?** Not now. No issue on GitHub
asks for it, and afterwards every new screen has to be checked in both
directions. Do it when a reader of either language offers to check it.

## The order, and why

1. **B1.** Sure, small, needs no TV.
2. **The trial for A**, in the simulator at once and on the TV when you give
   15 minutes.
3. **A**, in its two branches, if the trial says go.
4. **B3.** Settings only; it can also run beside A.
5. **The trial for C57**, then C57 if it does anything.

Together 12 to 18 hours of agent work, about half of it A.

## Questions for the owner

| | Question | If you do not answer |
| --- | --- | --- |
| 1 | May a page's text go to Apple when you press Translate? | Yes, after the TV asks each profile once. Our trial sends only our own test text. |
| 2 | May Translate be pressed in a private tab? | Yes by hand, never automatically |
| 3 | If Apple's service does not work on your TV, build Bergamot (10 to 16 h, slower, nothing leaves the TV)? | No, ask you again with the trial's result |
| 4 | Start page: are switches enough, or do you want to change the order too? | Switches only |
| 5 | Do you want Save for Later on the phone, in place of the "From Your iPhone" shelf? | No, neither |
| 6 | Fingerprinting protection in private tabs can break a site there. Do you want it? | Try it; if it works, on in private tabs, with a switch for each site |
| 7 | Do you know someone who would read the Arabic or Hebrew? | Wait |
| 8 | Close C45, C54, C56, the "From Your iPhone" shelf and Privacy Report for good? | They stay listed as "not recommended" |

## How this was checked

Reading only: no build, no simulator run, no Apple TV.

- The tvOS 27.2 SDK's interfaces for Translation, FoundationModels (also
  closed) and AuthenticationServices; Apple's documentation, for the
  platforms each class lists.
- The tvOS 27.2 simulator's system files, searched for names. A name found
  there says that the code exists, not that it works for an app.
- WebKit's source on `main`, which can be newer than tvOS 27.2.
- The other project at its state of 2026-11-21, its notes and header, as a
  claim by its author. The 2nd generation Apple TV here is not the model it
  measured.
- Firefox's Turkish models are still the ones the plan names (version 3.0,
  2025-09-26).
