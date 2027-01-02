# Profiles

Design, 2026-11-08, for ROADMAP Next item 10, built on branch
`feat/profiles` the same day; [As built](#as-built-2026-11-08) lists where
the build differs from the design below. The feasibility measurements are in
[`research/2026-11-08-profiles-feasibility.md`](../research/2026-11-08-profiles-feasibility.md).

Several people use the TV. A profile keeps one person's browsing apart from
everyone else's: sign-ins and all site storage, history, bookmarks and
favourites, settings, per-site choices and open tabs. A PIN is optional per
profile, and it is a lock, not encryption (owner, 2026-11-08). These are
the browser's own profiles, not tvOS users: "Runs as Current User" needs an
explicit App ID and has no lock.

## As built (2026-11-08)

- **One layout for every profile.** The owner decided on 2026-11-08 that
  the app is unreleased and the data of earlier builds may be lost, so the
  default profile does not keep today's places: every profile, the default
  one included, has a UserDefaults suite `<bundle id>.p.<id>`, one folder
  `Library/Caches/Profiles/<id>/` (the store file `Store/browser.store`,
  `WebKit/WebsiteData`, `WebKit/NetworkCache`, `WebKit/CacheStorage`,
  `AddOns/Userscripts`, `AddOns/Extensions`, `ExtensionRuleLists`) and a
  cookie file `Library/Cookies/<id>.binarycookies` (`ProfilePaths` in
  BrowserCore). The default profile's id is `default`; the others are 8 hex
  digits. Deleting a profile removes its one folder and its cookie file.
  The places of builds before profiles (`Caches/WebKit/WebsiteData`,
  `Caches/Store`, `Caches/AddOns`, `Caches/ExtensionRuleLists`, the probe's
  `Caches/WebKit/Profiles/cfgA`, `cfgB`, `libC` and
  `Library/Cookies/probe-libC.binarycookies`) and the old Keychain cookie
  copy are removed once at launch, before any store is made. The old keys in
  the standard suite are left unread; WebKit's default cookie file is left
  alone, since its network process may hold it.
- **The UserDefaults limit counts per suite on the Apple TV too.** Run on
  2026-11-08 (Apple TV 4K 2nd generation, tvOS 27.2, main `d3e652d`,
  `-WBDefaultsLimitProbe YES`, [`testing.md`](../testing.md#launch-flags-in-release-builds)):
  "A (2 x 300 KB): 0 warnings; B (1 x 600 KB): 9 warnings; the limit counts
  per suite", as in the simulator. So each profile keeps the full 400 KB
  budget in its own suite, and bookmarks stay in UserDefaults.
- **The storage seam** is `ProfileStorage` (app): every per-profile suite,
  folder, store file, cookie file and Keychain service comes from it, and
  feature code reads `ProfileStorage.current` (or the `.shared` objects,
  which come from `ProfileContext`). Encryption later changes that object.
- **Paired phones: option A** (owner's answer 2): a phone drives whichever
  profile is active, but each phone session to a profile with a PIN
  starts locked and must type the PIN on the phone (owner, 2026-11-08,
  after a family member's phone could drive an unlocked profile;
  [`remote.md`](../remote.md#profiles)), also while the TV has that
  profile open with its PIN (owner, 2026-12-17: two PINs, the safest).
  Option C, a phone trusted for one profile, stays a later step.
- **Hide What's Playing from Other Devices** (owner, 2026-11-08): per
  profile, on by default for a profile with a PIN; Now Playing then gets
  the app's name and nothing of the page, from page media and the native
  player ([`privacy.md`](../privacy.md)).
- **Lock After and sleep.** A profile with a PIN locks when the app comes
  back after Lock After (30 minutes by default) or after the TV slept,
  whatever Ask at Launch and Lock After say (owner, 2026-11-15; before, a
  sleep locked only with Ask at Launch on). The app tells a sleep by the
  continuous clock running on while the system's uptime stood still
  (`ProfileLock`); not yet seen on the TV. A cold launch honours Lock After
  as well, and always asks after a restart or a sleep
  ([Coming back](#coming-back), 2026-11-15).
- **The phone** (step 6): the state carries the active profile, the
  profiles (id, name, symbol, colour; Guest last, never whether one has a
  PIN) and, while the TV shows its pad, `pin` with the digit count; the
  panel shows the picture in its status pill, a Profiles sheet and a PIN
  sheet; `profile` switches and `pin` types one key (remote.md, Profiles).
  A switch to a profile with a PIN from the phone puts the TV's own pad
  over the screen. Added beyond the design: a locked profile sends the
  phone none of its pages, and the phone's Back and Home cannot close the
  locked picker, which would have opened the pages without the PIN.
- **Long press** on a card offers Edit Profile; Delete is inside it, and in
  Settings > Profiles, since XCUITest cannot long-press a card.

## What a profile is

| Part | Per profile | Shared by the app |
| --- | --- | --- |
| Cookies | yes: a WebKit store with its own cookie file | |
| localStorage, IndexedDB, service workers, HTTP and Cache API caches | yes: the store's own folders | |
| History, the tab session, Back and Forward lists, video positions (Continue Watching), Tab History trees | yes: a store file of its own | |
| What userscripts and extensions stored, their network rules, the hosts allowed for a script's requests | yes: in the same store file | |
| Bookmarks and favourites | yes | |
| Settings (the Browsing, Search, Privacy, Reading and Appearance sections) | yes | |
| This Site's choices, per-site zoom, sites with blocking, cookie banners or tracking parameters off, site CSS and hidden elements | yes | |
| Installed userscripts and extensions, and the built-in ones' switches | yes | |
| The Keychain copy of the cookies | yes: one Keychain service per profile | |
| Private tabs and their store | yes: they end when the profile is left | |
| Recently Closed, `PrivateSession` | yes (memory) | |
| Input settings: Touch Surface, Arrow Buttons, Cursor and Scroll Speed, Switch Modes With, Snap to Links, Scroll at Screen Edges | yes (owner's answer 3: one person wants Clicks Only, another Move Pointer) | |
| Which block lists are on | yes (owner's answer 5) | |
| The fetched lists and catalogs, the compiled rule lists and the advanced-rule engines | | yes, shared by profiles with the same choices: rule lists attach to each web view whatever its store (measured); see [engine.md](../engine.md#block-lists-and-profiles) |
| The phone remote: on or off, This Network, the paired phones, the TV's certificate | | yes, with the profile choices in [Paired phones](#paired-phones) |
| Site icons, favourites' large icons | | yes: files named by a hash of the host or the image, never listed anywhere a person can browse |
| Diagnostics log | | yes: it names no profile, only a short profile number on the switch line |

## Where the data lives

### WebKit

Measured in the tvOS 27.2 simulator (research note); the Apple TV check
is still to run. Each profile other than the default gets a store made the way the normal
store is made today (`WebsiteData.makePersistentStore`), with its folders
under `Caches/WebKit/Profiles/<id>/` and, new, `_setCookieStorageFile:`
pointing at the profile's own cookie file:

```text
Library/Caches/WebKit/Profiles/<id>/WebsiteData/Default/…   localStorage, IndexedDB
Library/Caches/WebKit/Profiles/<id>/WebsiteData/{LocalStorage,IndexedDB,ServiceWorkers}
Library/Caches/WebKit/Profiles/<id>/CacheStorage, NetworkCache
<cookie file>   Caches/WebKit/Profiles/<id>/Cookies/Cookies.binarycookies, or
                Library/Cookies/<id>.binarycookies if the TV keeps it there
```

Without its own cookie file a configured store uses the app's default cookie
storage, the same file as the default profile and `HTTPCookieStorage.shared`
(measured: the probe's cookies showed up in the main store). So the cookie
file is not optional: a profile store made without it fails closed, as a
private tab does without a non-persistent store.

The default profile keeps today's store and paths unchanged: site storage
in `Caches/WebKit/WebsiteData`, cookies in WebKit's default cookie storage
(`Library/Cookies`). Nothing moves, so the owner's sign-ins survive the
update.

`WKWebsiteDataStore.dataStoreForIdentifier:` (the public API since iOS 17)
is not used: it keeps everything under `Library/WebKit/<bundle>/WebsiteDataStore/<uuid>`,
which WebKit cannot write on the TV, and its configuration refuses other
folders ([webkit-capabilities](../research/2026-11-07-webkit-capabilities.md), row 8).

`WebsiteData.persistentStore` becomes `WebsiteData.store(for: profile)`,
made once per launch for the active profile only. Leaving a profile drops
the app's references to its store, so WebKit can close the session; nothing
of an inactive profile is loaded.

### The store in Caches

One SwiftData file per profile: the default profile keeps
`Library/Caches/Store/wb.store`, another profile gets
`Library/Caches/Store/<id>.store`. Same schema, so `BrowserStore` only
takes the URL. A separate file instead of a profile column means a delete
is removing a file, and no query can forget its filter. Video positions,
Continue Watching and userscript storage come along for free.

### UserDefaults

Today the app keeps 400 KB at most in `UserDefaults` (`DefaultsBudget`),
328 KB of it for bookmarks. tvOS warns at 512 KB and ends the app at 1 MB.
In the simulator that limit counts each suite on its own (two suites of
300 KB raised no warning, one of 600 KB did; research note). On the TV it
is not measured yet. That decides the layout:

- **If the TV counts per suite (expected from the simulator): one suite per
  profile.** The default profile keeps the standard suite and today's
  keys; another profile's settings, bookmarks and per-site lists live in
  `UserDefaults(suiteName: "<bundle id>.p.<id>")` with the same
  keys and today's full shares. `BrowserSettings` and `LibraryStore`
  already take a `UserDefaults`, so the change is the object they are given.
  `DefaultsBudget` then checks each suite against 400 KB, and
  `DefaultsSize` measures each suite.
- **If the TV counts the whole app: one plist, prefixed keys, smaller
  shares.** A profile's keys go into the standard suite as
  `p.<id>.settings.searchEngine` and so on (`ProfileKeys` in BrowserCore,
  tested: the default profile's prefix is empty, and no profile's prefix
  is a prefix of another's), and the profiles share the 400 KB as in the
  table below.

Device-wide data (the profiles list, input settings, block lists, paired
phones) stays in the standard suite in both layouts.

The profiles list itself is one key, `profiles.list`: id (8 hex digits),
name (at most 20 characters), avatar (one of 12 symbols and 8 colours,
stored as two small numbers), whether it has a PIN, and the order. About
80 bytes each. `profiles.last` holds the id last used and
`profiles.askAtLaunch` the switch.

Budget for the second layout, with at most four profiles besides the
default and Guest:

| Share | Default profile | Each other profile | Total, four others |
| --- | --- | --- | --- |
| Bookmarks | one pool of 296 KB for all profiles, 2 KB per item | from the pool | 296 KB |
| Settings room | 13 KB (device-wide settings live here) | 2 KB | 21 KB |
| Fallback tabs | 8 KB | 4 KB (the selected tab and 10 others) | 24 KB |
| Per-site zoom, This Site's choices | 8 KB each | 3 KB each | 40 KB |
| Sites with blocking off, cookie banners off, tracking parameters kept | 6, 4, 4 KB | 2, 1, 1 KB | 30 KB |
| Site CSS and hidden elements | 3 KB | 1 KB | 7 KB |
| Installed userscripts and extensions | 5 KB | 2 KB | 13 KB |
| Block list state, disabled advanced rules, paired phones | 8, 2, 3 KB (shared) | | 13 KB |
| Profiles list | 1 KB | | 1 KB |
| | | | **445 KB** |

That is over 400 KB, so something has to give. The options, for the owner
(question 1):

- **A. Shrink the bookmark pool to 250 KB** (about 1,100 typical bookmarks
  for everyone together). Simplest; a household rarely keeps 1,500.
- **B. Bookmarks to the Keychain**, in 16 KB chunks like the cookie copy,
  and out of the budget entirely. The owner decided on 2026-11-07 that only
  the cookie copy goes to the Keychain; this would change that.
- **C. Raise the total to 450 KB**, still under the 512 KB warning. Less
  margin for a key someone forgets to budget.

Recommendation: A, and B later if anyone runs out. A full profile's
per-site lists hold fewer sites than the default's (about 80 zoomed sites
rather than 200); a new one pushes out the oldest, as today.

None of this applies if the TV counts per suite: then each profile has
today's shares in its own suite.

### Keychain

- **The cookie copy, per profile.** `CookieVault`'s service becomes
  `<bundle id>.cookie-backup` for the default profile (unchanged) and
  `<bundle id>.cookie-backup.<id>` for the others, 128 KB each for the
  others (256 KB for the default). The install marker deletes them all
  after a reinstall, as today. Needed whichever cookie file location the
  TV allows: a profile's cookie file in `Caches` is gone at a purge, and
  even one in `Library/Cookies` is outside what tvOS promises to keep.
- **The PIN verifier, per profile**, service `<bundle id>.profile-pin`,
  account `<id>`, this device only: a random 16-byte salt, PBKDF2-SHA256
  with 100,000 rounds over the PIN, and the failed-attempt count with the
  time of the last failure on the device's continuous clock (so a kill
  does not reset the wait, and setting the clock does not end it). Not
  reversible from the plist or a backup, but four digits are four digits:
  this is a lock against the family, not against someone with the device
  and a Mac.

### Migration

None. The default profile is today's data in today's places, and the
first launch of the build with profiles has one profile, the default, named
"Me" until renamed, with no PIN and Ask at Launch off. Nothing changes for
a TV whose owner never adds a profile.

## The picker

### At launch

With Ask at Launch on (off by default; turning it on needs a second
profile), the app opens on the picker instead of the restored tabs:

```text
                       Who's browsing?

   [ (A) ]      [ (E) ]      [ (K) 🔒 ]      [ (?) ]       [  +  ]
    Ayşe         Emin           Kids          Guest      Add Profile
```

- Large round avatar cards in one row, the profile used last focused
  first. The 🔒 badge marks a PIN.
- A card for Guest, then Add Profile (absent at the limit).
- Select on a card opens it, or the PIN pad first. Long press: Edit
  (name, avatar, PIN) and, for a profile other than the default, Delete.
- Menu on the picker at launch leaves the app (tvOS's Home); there is
  nothing behind it.
- With Ask at Launch off the app opens the last profile. One with a PIN
  asks for it, unless it was unlocked within Lock After and the Apple TV
  has neither restarted nor slept since ([Coming back](#coming-back)).
  With Ask at Launch on the picker comes up either way, and a card with a
  PIN asks for it.

### In the menu

The menu's header gets the profile's avatar at its left, before the
title; Select on it opens the picker over the page. Menu then closes the
picker and stays where it was. Settings has a Profiles section (the list,
Add Profile, Ask at Launch, Lock After). Switching from the picker over a
page asks nothing more: the current profile's tabs are saved anyway.

### Coming back

Lock After (Never, 5 minutes, 30 minutes, 4 hours; default 30 minutes):
when the app comes back to the front after being in the background that
long, a profile with a PIN shows the picker again with its own card
focused, its pages hidden behind it. It does the same after the Apple TV
slept while the app was in the background, however short the time and
whatever Lock After (Never too) and Ask at Launch say (owner, 2026-11-15).
A profile without a PIN just comes back. The privacy cover the private tabs use already hides the page in
the app switcher; the same cover stays up until the PIN is right. As it
locks, every tab's media is suspended until the right PIN, the tabs
playing behind included, Read Aloud stops, and a video in Picture in
Picture ends without going back to its page.

**A cold launch honours Lock After too** (2026-11-15). tvOS often ends an
app in the background, and before this every launch asked for the PIN, even
a minute after it was typed. Now the PIN's Keychain item keeps the last
moment the profile was open and unlocked: when the right PIN opens or
unlocks it, and when the app leaves the front with it unlocked. It is
removed when the profile locks or is left for another one. A profile that
only a test launch's `-WBProfile` opened is not written down until its PIN is
typed ([bug](../bugs/2027-01-02-test-launch-leaves-a-profile-unlocked.md)). At launch
(`ProfileRelaunch` in BrowserCore) the profile opens without the PIN only
when all of these hold:

- the stamp is younger than Lock After (Never: any age);
- the Apple TV has not restarted since;
- the Apple TV has not slept since.

tvOS tells an app neither a restart nor a sleep: when the TV sleeps, the
app only goes to the background, as for the Home button. Two documented
clocks tell afterwards. `mach_continuous_time` runs on while the device
sleeps and starts again at a restart; `systemUptime` stops while it sleeps.
On one boot the continuous clock moves as far as the wall clock, so a gap
of a minute or more between them (or a continuous clock below the stamp's)
counts as a restart; a clock set by more than a minute counts as one too,
and asks. The continuous clock minus the uptime is time asleep: a minute
or more counts as a sleep. The boot session id (`kern.bootsessionuuid`) is
not used: Apple says it was never API, and iOS 18 stopped answering it
([Apple forums](https://developer.apple.com/forums/thread/774658)).

Why a sleep asks: a TV goes to sleep when it is turned off or left alone,
which is when the person at it may change. A launch that asked before this
change still asks, so nothing got weaker. Ask at Launch, Guest and private
tabs are unchanged: Guest is never the profile a launch opens, and private
tabs end with the app.

**A return from the background after a sleep asks too** (owner,
2026-11-15). Until then a return followed answer 8: it asked after a sleep
only with Ask at Launch on, while a cold launch after the same sleep always
asked, so whether tvOS happened to end the app decided whether the PIN was
asked. Now both ask, for every profile with a PIN or a pattern, whatever
Ask at Launch and Lock After say. The return uses the cold launch's
measure, taken from the moment the app went to the background: the
continuous clock against the uptime (`ProfileLock.slept`), a minute or
more apart. The wall clock against the uptime, the measure before, also
counted a clock set forward as a sleep. A return without a sleep keeps
Lock After on the wall clock, as before. The phones' sessions lock with
the TV, as they did after a sleep already. Guest and private tabs are
unchanged. The diagnostics log's line ends in "(slept)". In the simulator,
which never sleeps, `-WBTestSleepSeconds <n>` makes every return count as
after a sleep ([`testing.md`](../testing.md), Launch flags).

## The PIN

Four digits, optional per profile, set by typing it twice in Add Profile
or in the profile's Edit sheet. Changing or removing it asks for the old
one.

Add Profile shows Edit Profile's lock rows and footer above its button
(candidate C62, 2026-12-17;
[`c62-pin-in-add-profile.md`](../roadmap/candidates/c62-pin-in-add-profile.md)
compares this with a step after the add). The pad turns the two entries
into the lock's record at once, salted and hashed (`PINRecord`), and the
page keeps only that until Add Profile (`NewProfileLock`). The add then
writes it for the new profile's id in the same turn, so the profile is
never listed without its lock and iCloud never copies it. A refused add
writes nothing. Before the add, Change PIN and Use a Pattern Instead ask for
no old lock, and Remove PIN forgets the lock without a pad. If the Keychain
refuses the lock, an alert says the profile was added without it.

### On the TV

A pad drawn by the app rather than the system's text entry screen, so the
profile's name and the four dots stay on screen and nothing offers to
remember or dictate the digits:

```text
             Emin
          ●  ●  ○  ○

       1     2     3
       4     5     6
       7     8     9
             0     ⌫
```

- Focus starts on 5; the arrows move between keys, Select presses one.
  The digits 0–9 of a keyboard type directly. Play/Pause deletes the last
  digit. Menu cancels.
- The fourth digit checks at once; no OK button.
- A wrong PIN shakes the dots (a fade under Reduce Motion) and clears
  them. After 5 wrong PINs the pad waits 30 seconds, then doubles each
  further wrong one up to 15 minutes, and says how long. The count is in
  the Keychain, so killing the app does not reset it.
- The digits are never shown, logged or read aloud; VoiceOver says
  "2 of 4 digits entered".

### From the phone

When the TV shows the PIN pad, the phone remote's state says so
(`{"pin": {"profile": "<name>", "digits": 2}}`) and the phone shows the
same pad. A tap sends `{"t":"pin","digit":7}` digit by digit (so the TV
draws the same dots) inside the phone remote's sealed channel: every
message is already encrypted with the phone's own key
([`remote.md`](../remote.md), Pairing), so the PIN never crosses the
network readable, and only a paired phone can send it. The same attempt
count and waits apply. The phone never learns whether a profile has a PIN
until the TV asks.

One PIN is enough (2026-11-15). When the profile locked after Lock After,
the TV shows its locked picker and every phone session locks too. The right
PIN on a phone's own lock screen then unlocks that session and the TV with
it, and finishes the TV's pad if someone opened it for that profile. Before,
it unlocked only the phone session, and the phone had to type the PIN again
on the TV's pad. A TV pad for another profile stays, and so does the lock.
Other phone sessions stay locked until they type the PIN.

It does not work the other way
([bug](../bugs/2026-11-15-tv-pin-unlocks-asking-phone.md)). A phone that
asks the TV to switch to a profile with a PIN keeps its session unlocked
after the switch only when it typed every digit of the right PIN on the
TV's pad itself. When the TV's remote or another phone typed any of it,
the switch happens and that phone's session is locked in the new profile
until it types the PIN. Before, the TV counted the phone's digits since its
request, so four wrong digits from the phone followed by the right PIN at
the TV unlocked the phone too.

A PIN typed at the TV opens no phone, so a switch made on the TV is typed
again on each paired phone. For one night it did: while the TV had the
profile open with its PIN, every paired phone's session was open
(`c6b49d8d`, after the first-time walkthrough's finding 9 asked for the
PIN typed once). The owner reverted it on 2026-12-17 and chose two PINs as
the safest: in that window another person's paired phone, out of sight,
could read the profile's tabs, history and bookmarks and save an
unencrypted backup of them.

Agent access (`-WBAgentAccess`) can read the picker and press its cards,
but the pad's dots carry no digit, and the probe flags never set a PIN.
A test launch takes `-WBProfile <id>` to open a profile without the
picker; like the other flags it comes only from a Mac that can launch the
app (testing.md, Launch flags).

### The pattern

Owner, 2026-11-15, from option 4 of
[`research/2026-11-15-pin-entry-and-clickpad-touch.md`](../research/2026-11-15-pin-entry-and-clickpad-touch.md).
A profile's lock can be a direction pattern instead of the PIN. Edit
Profile and Add Profile offer Set PIN and Set Pattern; a locked profile
offers Change, Use a Pattern Instead (or Use a PIN Instead) and Remove.
Each asks for the lock the profile has first. Back from the pad, focus is on the lock's first
row (Change PIN after Set PIN); it fell to the name at the top of the page
until 2026-12-17 (first-time walkthrough, finding 11). Setting a lock stays on the TV: the phone
never sets one and never learns which kind a profile has until it is
asked for it.

- **Length:** 4, 5 or 6 steps, chosen before the pattern is entered; 4
  is first (the owner's pick). The choice says that a shorter pattern is
  easier to guess. The pattern is entered twice.
- **Entering it on the TV:** a click on the ring's edge (an arrow press)
  and a swipe on the touch surface are one step each; one swipe is one
  step however long it is. A swipe shorter than 150 points, or one at
  about 45 degrees, is no step. A swipe that ends within 0.3 seconds of an
  arrow click is the same thumb and adds nothing, so one ring press never
  counts twice (`PatternInput`). A keyboard's arrow keys work as clicks.
- **The screen** shows the dots filling, never a direction. The last step
  checks at once. Back takes the last step off; with no step entered it
  leaves the pad. Back and Menu are one button on the Siri Remote, so this
  replaces "Menu cancels" on the pattern pad. Play/Pause also takes a step
  off. VoiceOver hears "2 of 4 steps entered".
- **Wrong patterns** count and wait exactly as wrong PINs do: five free,
  then 30 seconds, doubling to 15 minutes, in the Keychain item.
- **Stored** as the PIN is (`PINRecord`): the steps as the letters U, D,
  L and R, salted and hashed with PBKDF2, with the kind (`k`) and the
  length (`n`) beside them. This device only; profiles with a lock never
  sync. Lock After at launch, and the phone's lock screen opening the TV,
  work for a pattern as for a PIN.
- **The phone:** wherever a pattern is asked (the lock screen, the TV's
  pad mirrored in the PIN sheet, and the pad before an edit, delete or
  copy), the panel shows four arrows and the pattern's dots. Its state
  carries `kind: "pattern"` and `of` (the length) only while such a pad
  is up.
- **Forgotten:** as a forgotten PIN, deleting the profile is the way out.

How long guessing takes, with the PIN's waits and nothing else in the way
(computed by `PatternLock.guessingTime`, typing time left out; even odds
means trying half of them):

| Lock | Possible | Even odds after |
| --- | --- | --- |
| Pattern, 4 steps | 256 | 1.2 days |
| Pattern, 5 steps | 1,024 | 5.2 days |
| Pattern, 6 steps | 4,096 | 21 days |
| PIN, 4 digits | 10,000 | 52 days |

The first ten tries cost 930 seconds of waits together, and each try after
that 15 minutes. The waits stay the PIN's: the lock is against the
household, someone watching the screen learns nothing from the dots, and
a 4-step pattern is the owner's informed choice. A longer wait for short
patterns would also lock out the person who mistyped it.

Not checked here: swipes on the real remote. XCUIRemote has no touch
surface and the simulator gives the app no touches, so the swipe rules are
unit-tested only, until the TV run.

### Forgotten PIN

A PIN is a lock, so the way out is the one a lock has: anyone can delete
a profile whose PIN they do not know, from the picker's long press, after
a confirmation that names what goes. Its data goes with it; nothing of it
is shown. Whether the default profile should be able to clear another
profile's PIN without deleting it is question 4.

### Room for encryption later

The owner wants encryption possible later without a rewrite (2026-11-08),
so the build keeps it to one seam:

- Everything the app itself writes for a profile (history, bookmarks,
  favorites, tabs, settings, per-site choices, its UserDefaults suite, its
  Keychain items) goes through one per-profile storage object, never
  straight to `FileManager`, `UserDefaults` or SwiftData from feature
  code. Encrypting later means changing that object: a key derived from
  the PIN (PBKDF2 or HKDF over it, CryptoKit's AES-GCM) wraps what it
  writes, and the PIN check uses the same derivation.
- What WebKit writes (cookies, localStorage, IndexedDB, caches) cannot be
  encrypted while WebKit uses it: WebKit opens those files itself. The
  only options are encrypting the profile's folder while it is locked
  and decrypting it on unlock (slow for large caches, and a crash while
  unlocked leaves it plain), or none. Apple TV has no passcode, so the
  system's file protection classes do not add a key the PIN controls.
- With encryption, a forgotten PIN means the data is gone: deleting the
  profile stays the only way out, and the PIN screen has to say so.
- SwiftData has no encryption of its own; an encrypted profile would keep
  its records as encrypted blobs, or a store format the seam owns.

So encryption of the app's own data is a later step on the same seam;
encryption of site data stays a separate, harder decision.

## Allowed websites

Added 2026-12-18 (C36): Settings > Privacy > Allowed Websites Only, a
setting of the profile, keeps its tabs, private ones included, on a list
of sites ([`engine.md`](../engine.md#allowed-websites)). It reuses the
PIN: while it is on, turning it off or changing the list shows the
profile's pad with the title "Change Allowed Websites" (`PinPadModel`
purpose `confirm`), for the owner profile's PIN whenever the owner has
one, and for the profile's own only while the owner has none; the phone
asks for the same PIN, and the setting's footer names whose. A child's
profile is fenced by the owner's PIN, with or without a PIN of its own,
so a child who knows their own PIN cannot change the list. Guest is
outside the fence, and so are a new profile (Add Profile asks for no PIN),
another profile without a PIN and Play Stream Address from a paired phone.
The setting stays on the Apple TV it was made on: neither iCloud nor a
backup carries it ([`privacy.md`](../privacy.md#allowed-websites)).

## Guest

Always private: a Guest session is a set of private tabs with no profile
behind it.

- It uses the non-persistent store, as private tabs do, and every tab is
  private. Settings are the app's defaults, held in memory.
- No history, no bookmarks of its own (Favorite is dimmed, with a footer
  saying why), no Continue Watching, no userscripts or extensions, no
  phone pairing (the phone remote works if a phone is already paired).
- Settings shows only the Guest's own session choices (search engine,
  Request Websites As, Dark Pages, Reading); device-wide and other
  profiles' sections are hidden.
- Leaving Guest (the picker, or the app quitting) drops everything, as
  closing the last private tab does today. tvOS ending the app in the
  background ends the Guest session too.
- No PIN: Guest is the profile for a visitor.

## Switching

What a switch does, in order:

1. The picker comes up over the page. The page's media is suspended under
   it, as under any panel ([`engine.md`](../engine.md#page-media),
   "Suspended, not paused"), and plays on if Menu backs out.
2. On a choice (and a right PIN) a plain screen in the picker's colour covers
   everything until the next profile's browser is in place, so the page left
   does not come back between the two, a locked profile's least of all
   ([bug](../bugs/2026-12-23-locked-page-shows-during-a-switch.md)). It takes
   neither focus nor the remote's presses. Then, before anything waits, everything of the
   old profile goes silent (`ProfileLeave` in BrowserCore,
   `BrowserViewController.silenceForLeave`): every tab's media is suspended
   for a reason nothing lifts, a page's element full screen ends, Read
   Aloud stops, and the native player closes, its position saved as when
   it closes normally, without handing its video back to the page. A
   switch from the phone, iCloud or a deletion takes the same step.
3. The current profile's session is saved (`SaveSchedule`'s immediate
   save), its tab session storage read from the live tabs, its cookie
   backup written. Each wait has a limit (`ProfileLeave.Step.limit`: 2 s
   for the screens to close, 3 s for the session storage, 3 s for the
   cookies). Past it the switch goes on and the log says which wait gave
   up: a tab that did not answer keeps the session storage read before, and
   the Keychain keeps its last cookie copy, which a late answer never
   overwrites. Until 2026-12-17 a wait that never ended held the switch
   ([bug](../bugs/2026-12-01-profile-switch-old-audio.md), "The leave's
   waits").
4. Every tab closes, private ones included (`BrowserTab.close`): its web
   view goes and WebKit closes its page at once
   ([`engine.md`](../engine.md#closing-a-page)). The private store is
   dropped, Recently Closed and `PrivateSession` are emptied, and Now
   Playing is cleared. Private tabs never carry from one person to another.
   Until 2026-12-01 a page played on after the switch, for a moment after
   the picker and for seconds after a switch from the phone
   ([bug](../bugs/2026-12-01-profile-switch-old-audio.md)).
   From the moment the switch is asked for until the next browser is up, a
   phone's commands answer `busy`, and a link from outside or a Siri command
   waits for the next profile
   ([bug](../bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md)).
   A browser that was left opens and saves nothing any more, also when a
   command that waited for a screen to close comes after the switch
   ([bug](../bugs/2026-12-23-waiting-phone-command-runs-in-the-left-browser.md)).
5. Userscript and extension background pages of the old profile stop.
   Then WebKit's web content processes are told to end, and its GPU
   process after them, so its shader cache can be removed
   (`WebKitProcesses`, the leave's last step): every profile shares that
   cache, and a page could time what the previous person's pages compiled.
   The switch goes on at once; the new profile's first web view waits for
   the GPU process, at most 5 s, beside its cookie restore (step 7)
   ([bug](../bugs/2026-12-01-profile-switch-old-audio.md), "What is
   left").
6. The app's profile context is replaced: `BrowserSettings`, `LibraryStore`,
   `BrowserStore`, `UserscriptLibrary`, `ExtensionLibrary` and
   `WebsiteData`'s store all come from the new profile. The root view
   controller is rebuilt rather than every screen being told, the same
   path a launch takes.
7. The new profile's tabs come back as its On Launch setting says, and its
   cookie restore runs as at launch (`CookieBackupGate`).
8. One `storage` line in the diagnostics log: "Switched to profile 3"
   (its position), never its name.

The phone remote stays connected through a switch: its next state carries
the new profile's tabs and page, and the panel shows the profile's name
and avatar at its top. Agent access the same.

`appletvbrowser://open` links, Siri's App Shortcuts and Top Shelf open in
the active profile. While the picker is up at launch, a link waits until a
profile is chosen and opens there; a link never opens a PIN profile
without its PIN. Siri's commands wait the same way behind the locked
picker, which they never close, and run once the PIN opened the profile;
Siri learns no favourite names of a locked profile, nor of a profile with
a PIN that is not open (`SiriAccess`). Before 2026-11-15 an intent closed
the locked picker and showed the profile's pages
([bug](../bugs/2026-11-15-siri-past-profile-lock.md)). Top Shelf shows the favourites of the active profile when
it has no PIN; while Guest or a PIN profile is active it shows nothing, and
setting a PIN on the open profile clears it (owner, 2026-11-12).

## Private tabs inside a profile

They work as today, scoped to the profile: they share one non-persistent
store while the profile is active, and switching profiles ends them (step
4). Their per-site changes stay in `PrivateSession`, which is emptied at
the switch. Nothing about a private tab is written into any profile.

## Deleting a profile

From the picker's long press or Settings > Profiles, with a confirmation:
"Delete Kids? Its sign-ins, history, bookmarks, tabs and settings go. This
can't be undone." The default profile cannot be deleted; Reset Everything
covers it.

1. If it is the active one, switch to the default first. Then it leaves
   `profiles.list` and Recently Deleted, and its id goes on
   `profiles.pendingDelete`, before anything waits: the next step takes a
   second or more, and a card still there could open the profile meanwhile
   ([bug](../bugs/2026-12-23-profile-opens-while-it-is-deleted.md)). A
   switch opens only a profile that is on the list.
2. Make its store (not loaded otherwise), remove every data type, WebKit's
   private ones too, with `removeDataOfTypes:modifiedSince:distantPast`, and
   drop it.
3. Delete `Caches/WebKit/Profiles/<id>`, its cookie file, `Caches/Store/<id>.store`
   with `-wal` and `-shm`, the code of its userscripts and extensions, its
   `p.<id>.` keys and its Keychain items (cookie copy, PIN). The id stays on
   `profiles.pendingDelete` until the next launch.

Measured in the simulator: after step 2 the folder could be deleted at
once, and a store made again on the same folders read nothing. Should a
file still be in use, or the app end in between, the next launch deletes
the folders of what is on `profiles.pendingDelete`, before any store is made.
So does it with a file WebKit writes after step 3
([bug](../bugs/2026-12-24-deleted-profiles-folder-comes-back.md)).

## Limits

- Four profiles besides the default, plus Guest: six cards fit a 1920-point
  row with room for Add Profile, and the defaults budget above is sized
  for it.
- Names at most 20 characters, unique ignoring case.
- One profile active at a time; there is no "open this tab in another
  profile".

## Paired phones

Undecided by the owner. Three options:

- **A. The phone controls the TV, whoever is on it** (today's model). Any
  paired phone drives the active profile and can switch profiles, with the
  PIN like the remote. The panel shows which profile is active. Nothing
  about pairing changes.
- **B. Phones belong to a profile.** A phone is paired inside a profile
  and works only while that profile is active; on another profile the
  panel says "The TV is on Ayşe's profile" and offers Switch, with the
  PIN. Clear separation, but a shared family phone, or a visitor's, needs
  pairing more than once, and the paired-phones list (8 phones, 3 KB) has
  to be split per profile.
- **C. A, plus "this phone unlocks Emin".** Phones stay device-wide, and a
  profile with a PIN can trust one or more paired phones: from a trusted
  phone, Switch to that profile needs no PIN (the phone's credential is
  the key). Removing the phone removes the trust.

Recommendation: **A** in the first build (no protocol change beyond the
PIN pad and the profile in the state), **C** as a later step. B costs the
most and protects only against someone who already holds a paired phone,
who can also pick up the Siri Remote.

## Accessibility

- Every card has a label ("Emin, locked with a PIN", "Guest, private
  browsing", "Add Profile") and the pad's keys are buttons labelled with
  their digit.
- The PIN's progress is announced as a count, never the digits.
- Avatars are a symbol on a colour, never colour alone; the 8 colours keep
  4.5:1 against the symbol. Each colour swatch in Edit Profile is read by
  its name (`profiles.color.blue` and the others, `ProfileAvatar.colorNames`);
  they had no label until 2026-12-17 (first-time walkthrough, finding 13).
- Reduce Motion: no shake, no card zoom beyond tvOS's own focus effect.
- Bold Text and larger text sizes: names wrap to two lines under the card.

## Strings

New strings, in English and Turkish (`Localizable.xcstrings`), each with a
comment for translators:

| Key | English |
| --- | --- |
| `profiles.picker.title` | Who's browsing? |
| `profiles.guest` | Guest |
| `profiles.guest.footer` | Guest browsing is private. Nothing is saved when you leave. |
| `profiles.add` | Add Profile |
| `profiles.edit` | Edit Profile |
| `profiles.name` | Name |
| `profiles.avatar` | Picture |
| `profiles.pin.set` | Set PIN |
| `profiles.color.blue` … `profiles.color.gray` | Blue, Red, Green, Purple, Orange, Teal, Pink, Gray |
| `profiles.pin.change` | Change PIN |
| `profiles.pin.remove` | Remove PIN |
| `profiles.pin.enter` | Enter the PIN for %@ |
| `profiles.pin.again` | Enter the PIN again |
| `profiles.pin.wrong` | Wrong PIN |
| `profiles.pin.wait` | Too many tries. Try again in %@. |
| `profiles.pin.progress` | %1$d of %2$d digits entered |
| `profiles.delete.title` | Delete %@? |
| `profiles.delete.message` | Its sign-ins, history, bookmarks, tabs and settings go. This can't be undone. |
| `profiles.askAtLaunch` | Ask at Launch |
| `profiles.lockAfter` | Lock After |
| `profiles.limit` | You can have up to %d profiles. |
| `profiles.locked.badge` | Locked with a PIN |
| `profiles.lock.notSaved` | %@ was added without its lock. Set a PIN or a pattern in Settings > Profiles. |
| `profiles.phone.switch` | The TV is on %@'s profile. |
| `favorite.guest.footer` | Guest can't save favorites. |

## Effort and steps

About six agent days in all, each step merged and checked on the TV before
the next, as the roadmap asks:

0. **The two TV checks (under an hour)** from the research note: the
   cookie file across a kill and relaunch, and the per-suite defaults
   limit. They pick the cookie location and the defaults layout.
1. **Profile context, no UI (1.5 days).** `ProfileKeys` and the budget in
   BrowserCore with tests; `WebsiteData.store(for:)` with the cookie file;
   one store file per profile; the five `.shared` objects behind a
   `ProfileContext`; `-WBProfile <id>` to launch into one. Two profiles
   made by a test flag must keep cookies, storage, history, bookmarks and
   settings apart across a kill and relaunch, in the simulator and on the
   TV. This is the smallest useful step: everything after it is UI.
2. **Picker, switching and Settings > Profiles, no PIN (1.5 days).** Add,
   rename, avatar, delete, Ask at Launch, the header button; the switch
   sequence above; focus UI tests for the picker.
3. **PIN on the TV (1 day).** The pad, the Keychain verifier and attempt
   count, Lock After, the cover.
4. **Guest (0.5 day).**
5. **Per-profile cookie copy (0.5 day).** `CookieVault` per profile, the
   reinstall cleanup over every service.
6. **The phone (1 day).** The profile in the state, the PIN pad on the
   phone, the switch from the panel. Option C later, if chosen.

## Owner's answers (2026-11-08)

1. TV checks: the cookie-file run is done (research note, both locations
   work). The defaults-limit run that cuts the fallback tabs is skipped;
   measure the limit without touching the owner's data in step 1, and if
   the TV counts the whole app, move bookmarks out of UserDefaults.
2. Paired phones: A now (a phone drives whichever profile is active), C
   (a phone unlocks one profile without its PIN) later, opt-in.
3. **Input settings per profile**, not device-wide: one person wants
   Clicks Only, another Move Pointer.
4. Deleting the profile is the only way past a forgotten PIN.
5. **Block list choices per profile** ("someone wants it off"). Profiles
   with the same choices must share compiled lists: key the compiled
   groups by their content (the lists in them), compile a group only when
   no profile has it yet, and remove one when no profile uses it, so the
   common case stays one set in Caches. The per-profile on/off and
   per-site pause need no compiling at all.
6. Userscripts and extensions per profile.
7. Lock After: 30 minutes by default.
8. Ask at Launch comes back after the TV sleeps only when a profile has a
   PIN. Since 2026-11-15 a return after a sleep asks for every profile with
   a PIN or a pattern, whatever Ask at Launch says ([Coming back](#coming-back)).

Build all steps (owner, same day), with parallel agents where steps do not
touch the same files.

## Open questions for the owner (answered above)

1. May an agent run the two TV checks from the research note (the cookie
   file across a relaunch; the per-suite defaults limit, which cuts the
   fallback tabs to one for that run)? Both decide the layout before step 1.
   If the TV counts the whole app: shrink the bookmark pool (A), bookmarks
   to the Keychain (B), or a larger total (C)?
2. Paired phones: A, B or C (recommendation A now, C later)?
3. Input settings (Touch Surface, speeds, Arrow Buttons, Switch Modes With)
   device-wide, as proposed, or per profile? They describe the remote, but
   one person may want Clicks Only and another Move Pointer.
4. May the default profile clear another profile's PIN, or is deleting
   the profile the only way past a forgotten one?
5. Block list choices device-wide, as proposed, or per profile? Per
   profile would compile up to five sets of lists (77 MB each in Caches,
   and minutes of compiling on the TV).
6. Userscripts and extensions per profile, as proposed? The same script in
   two profiles is installed twice.
7. Lock After's default: 30 minutes?
8. Should Ask at Launch also come back after the TV sleeps, whatever Lock
   After says?
