# A first-time user's walkthrough

Date: 2026-12-16 and the night after. The roadmap item "A first-time
user's walkthrough" (Later > After the 2026-12-05 batch). An agent
installed the app fresh and used it as a new person would, writing down
every place it had to guess, read a document, or press more than it
expected. Nothing in the app was changed; the owner picks what to fix.

## Setup

- **Build:** Debug, `mise run build:sim`, main at `0fe82ec9` (About says
  0.6.0).
- **Simulator:** a new Apple TV 4K (2nd generation), tvOS 27.2, slimmed
  with `scripts/sim/slim-tv.json` before its first boot, deleted
  afterwards. No pool simulator, so the app's first launch and the
  simulator's own first state were both fresh. The simulator takes the
  Mac's region and keyboard languages, so Google answered in that
  region's language and the keyboard's globe key offered a second
  keyboard; neither is the app's doing.
- **First launch:** a plain `simctl launch`, no test arguments, so search
  suggestions were on, as for a real user. From the second launch on,
  `mise run wb -- launch` with `-settings.searchSuggestions YES`, so the
  screen could be read as text.
- **Remote:** `axe key` for every press (Select, Menu, Play/Pause,
  arrows), `axe type` where the simulator's keyboard would not take arrow
  presses (below). `wb -- press` only where noted.
- **Phone:** the TV's own page, opened in Claude's built-in browser at
  phone size (375 × 812) on the simulator's loopback address. It reports
  itself as "Android · Chrome". No camera, so pairing used the typed code.
- **Video:** YouTube's mobile site, and the test server's `/video`
  (`mise run test-server`, [`test-pages.md`](../test-pages.md) row 1).
- **Screenshots:** `xcrun simctl io <udid> screenshot`, shrunk to 960
  wide, WebP. The Mac's name and the QR codes are blacked out, and one
  search term is hidden.

## Findings, most important first

| # | What | Kind | Suggested fix | Size |
| --- | --- | --- | --- | --- |
| 1 | After a search on YouTube the toolbar offers Send Enter, not Play Video, so the native player is out of reach while the video plays | bug, [`2026-12-16-stale-field-hides-play-video.md`](../bugs/2026-12-16-stale-field-hides-play-video.md), fixed in `9524bc14` | Count the remembered field only while it still has focus; clear it on blur and History API navigation | S |
| 2 | The phone's "Not paired" page says to open a menu with Phone Remote in it; the TV has none | bug, [`2026-12-16-unpaired-page-names-a-removed-menu.md`](../bugs/2026-12-16-unpaired-page-names-a-removed-menu.md); fixed in `080bf1ef` | Name Settings > Phone Remote > Pair a Phone, in all eleven languages | S |
| 3 | A page's `default` subtitle track starts Off in the native player on a fresh TV | candidate, fixed in `b69ea315` | Start a `default` track when the page marks one, or change test page 1's expectation | S |
| 4 | Nothing on a page says how to get the toolbar back | already there, see below | A one-time hint on the first page a profile opens: "Press Play/Pause for the toolbar" | S |
| 5 | A page field's prompt: Down from the field lands on Done, not Go | candidate, fixed in `c5038dda` | Make Go the preferred focus below the field, or drop Done | S |
| 6 | After a click changes the page, the highlight is gone and the next Select only shows it again | candidate, fixed in `b66ed3dc` | Put the highlight on the nearest element after a click that changed the page | M |
| 7 | Opening a page from the phone leaves the TV's sidebar open over it | candidate, fixed in `a40f797f` | Close the sidebar and the toolbar when the phone opens an address | S |
| 8 | All Tabs' held menu starts with red Close This Tab focused | candidate, fixed in `43ae8472` | Focus New Private Tab first, or put the destructive rows last | S |
| 9 | After switching to a profile with a PIN on the TV, the paired phone asks for the same PIN again | candidate; done in `c6b49d8d`, reverted on 2026-12-17: the owner keeps two PINs, the safest | Let the TV's pad unlock the phones watching it, as the phone's pad unlocks the TV | M |
| 10 | Settings shows "iCloud, On" with no iCloud account signed in | candidate, fixed in `3fbe2551` | Show "Not Signed In" as the row's value | XS |
| 11 | After Set PIN, focus jumps to the Name field at the top | candidate, fixed in `3e9331bd` | Keep focus on the PIN row (now Change PIN) | XS |
| 12 | Ad Blocking is row 17 of General's 21, 16 Downs past the video options | candidate, fixed in `87819137` | A top-level Settings page for blocking, userscripts and extensions | S |
| 13 | The profile colour swatches have no labels for VoiceOver | candidate, fixed in `1a6a52d7` | Name each colour | XS |
| 14 | The phone's favourites show other letters and colours than the TV's tiles | candidate; fixed in `7c6a7ff0` | Use the TV's tile colour and letter on the phone | S |
| 15 | The address search starts empty, so fixing one character of the current address means typing it all | candidate | A first row "Edit current address" that fills the field | S |
| 16 | axe 2.2 refuses screenshots and `describe-ui` on a tvOS simulator (agents' tooling, not the app) | bug, [`2026-12-16-axe-refuses-tvos-screenshots.md`](../bugs/2026-12-16-axe-refuses-tvos-screenshots.md); fixed in `beba6e1f` | `simctl io` screenshots in `testing.md`; another reader for the pool's key check | S |

Fixed on 2026-12-17, one commit each, with the owner's choices: 1, 3, 5,
6, 7, 8, 10, 11, 12 (General's blocking rows moved to the top of the page,
not a page of their own) and 13. Finding 4's hint already exists: "Press
Play/Pause for the toolbar" is a 6 s toast on the first web page a profile
loads (`TeachingHint.playPauseForToolbar`, stage 6d). On a fresh install
on 2026-12-17 it showed over the first favourite's page. It is small and
sits at the bottom of the screen for 6 s, so the walkthrough most likely
missed it; nothing was changed.

## The walkthrough

### First launch and the start page

The app opens on the start page with the toolbar up and focus on the first
favourite. Eight favourites are already there (YouTube, Google, Wikipedia,
the Internet Archive, Radio Garden, Windy, Flightradar24, Lichess TV),
then Suggested Sites with one line on how to add a favourite. No welcome
screen, no question to answer. This part needed no guessing.

![The start page on the first launch](2026-12-16-first-time-walkthrough/01-start-page.webp)

Up from the favourites focuses the address field. Its label under the
toolbar repeats the placeholder ("Search or enter website" twice); too
small to list.

### Search with the Siri Remote

Select on the address field opens the search screen: the linear keyboard,
"Hold the microphone to dictate in English", and a line "To type on your
phone, choose Pair a Phone in Settings > Phone Remote." Both ways out of
the keyboard are named on screen, which is the right answer to finding 4's
question for this screen.

![The search screen](2026-12-16-first-time-walkthrough/02-search-screen.webp)

On the linear keyboard, focus starts on "a". "tvos" costs 19 Rights, a
Select, 2 Rights, a Select, 7 Lefts, a Select, 4 Rights and a Select: 36
presses for four letters. That is tvOS's own keyboard, and the reason the
two hints above matter.

The simulator could not do this part. Arrow keys sent by `axe` do not move
focus along the keyboard reliably: twice, after 19 Rights and a Select,
focus had left the keyboard and the Select opened a favourite or a link on
the page behind. This looks like the simulator treating the Mac's arrow
keys as a hardware keyboard, not like the app; it needs the real Apple TV
to check. The text was typed with `axe type` instead. Suggestions from
Google came at once, under "Google Suggestions", with "Find on This Page"
last. Down to the first row and Select opened Google's results.

**Dictation** could not be tried: the simulator has no Siri Remote
microphone. Check on the TV: hold the microphone on the search screen and
in a page field's prompt.

### YouTube

YouTube from the favourites opens the mobile site. Its home page is empty
("Try searching to get started") without an account.

Getting to YouTube's search took more presses than expected:

1. Down: shows the highlight (on the Explore button).
2. Right: the search box.
3. Select: YouTube turns its box into its real search bar; the highlight
   is gone.
4. Select: only shows the highlight again, on the search bar
   (finding 6).
5. Select: the app's text prompt opens.
6. Select on the prompt's field: the keyboard.

![The text prompt for a page field](2026-12-16-first-time-walkthrough/04-page-field-prompt.webp)

After typing and Done, focus is back on the prompt's field. Down lands on
Done, the middle button, not Go (finding 5); Done fills the field without
submitting, so YouTube showed its own suggestion list and two more presses
picked a result. Nothing on the prompt says what Done does that Go does
not.

The video plays in the page, which is the default (When You Start a
Video: Play in the Page). Play/Pause raised the toolbar, and the offer
beside the address was Send Enter, not Play Video (finding 1). The page
menu has no Play Video row, and holding Play/Pause while the video plays
only raises the toolbar. The README's "Choose Play Video in the toolbar"
was not there to choose. After a reload the toolbar offered Play Video and
the native player opened at the page's position, 360p as
[`engine.md`](../engine.md#video) says.

![Send Enter offered over a YouTube video](2026-12-16-first-time-walkthrough/05-youtube-send-enter.webp)

Continue Watching on the start page then had the video, "10 min left".

### A site through the native player

Typed address `127.0.0.1:8650/video` (the test server; the search screen
offered "Go to 127.0.0.1:8650/video" as its first row). Play Video
appeared in the toolbar a moment after it came up, and opened the native
player with the Subtitles, delay, speed and audio buttons.

The page's track is English with the `default` attribute. The player
started with Subtitles Off; English was in the menu (finding 3). In the
page, Web Inspector read the track as `disabled` with no cues, so WebKit
did not show the `default` track on this fresh system, and the app's rule
(start where the page shows subtitles, then the remembered choice, then
the system's caption setting) found nothing to start. Test page 1 in
[`test-pages.md`](../test-pages.md) expects "First subtitle line" from
1 s, so either the rule or that expectation should change. Someone who
turned on captions in tvOS Settings may see it differently; that was not
tried.

![The player's Subtitles menu with Off chosen](2026-12-16-first-time-walkthrough/06-subtitles-off.webp)

### Pairing a phone and typing from it

The search screen's hint led to Settings > Phone Remote (Settings is the
sidebar's last row: Play/Pause twice, four Downs, Select; Phone Remote is
the eighth row) > Pair a Phone. The screen shows the QR code, a typed code
under it, the network choice and what a paired phone can see. It reads
well. The QR code and the typed code changed after a minute, as
[`remote.md`](../remote.md#the-one-time-code) says.

![Pair a Phone, the QR code and the Mac's name blacked out](2026-12-16-first-time-walkthrough/07-pair-a-phone.webp)

The phone opened the TV's address without a fragment, as a person would
who typed it, and got "Not paired" with its "open the menu" text
(finding 2). The typed code worked: the TV asked "Allow a new phone?"
with the same number the phone showed, Deny focused first. Right and
Select allowed it.

![The phone before pairing](2026-12-16-first-time-walkthrough/p1-phone-not-paired.webp)
![Allow a new phone? on the TV](2026-12-16-first-time-walkthrough/08-allow-phone.webp)

The panel then asked to name the phone, showed the TV's screen as a list
("On the TV now. Tap one to press it.") and the five tabs. Settings >
Phone Remote listed the phone as Connected.

Typing from the phone:

- **Type > Open** with a search loaded Google's results on the TV in the
  current tab. The TV's sidebar, open from before, stayed open over the
  new page (finding 7).
- **A page field:** with the TV's prompt open for a field of `/forms`,
  the phone's Type tab showed "The TV asks for a" with Fill and Fill and
  Go. Fill and Go submitted the form with the phone's text.
- The phone's Type tab does not fill the TV's own search screen while it
  is open; its address field opens a page instead. That worked, but the
  TV's hint ("To type on your phone…") suggests typing into that screen.

![The phone filling a TV field](2026-12-16-first-time-walkthrough/p2-phone-tv-asks.webp)
![The sidebar left open after the phone opened a page](2026-12-16-first-time-walkthrough/09-sidebar-stays-open.webp)

### Settings

Twelve rows, each with its value. Things a new person would trip on:

- **iCloud, On** while no account is signed in (finding 10). The iCloud
  page itself explains it ("iCloud isn't available: no iCloud account is
  signed in…").
- **General has 21 rows**: languages and page display, six about video,
  two about clicks and redirects, then Ad Blocking (row 17, as the README says: Settings > General >
  Ad Blocking), Answer Cookie Banners, Website Settings, Userscripts and
  Extensions (finding 12).
- **Siri Remote** has ten switches and choices, several of whose names do not say
  what they do without the Remote Controls Guide (Snap to Links, Trusted
  Clicks, Hover). The guide is the last row; it is the place to read.
- **Advanced** opens on Design Options (toolbar, sidebar, glass) above
  Diagnostics: fine for the owner, odd for anyone else.

![iCloud with no account](2026-12-16-first-time-walkthrough/11-icloud-no-account.webp)

### A second profile with a PIN

Settings > Profiles > Add Profile: a name, a picture and a colour, then
Add Profile. There is no PIN on that screen; it is in the profile's own
page afterwards (Set PIN, Set Pattern). That took one look, no guessing.
The PIN pad takes four digits twice. After it, focus went back to the Name
field at the top of the page (finding 11).

![The profile page after Set PIN](2026-12-16-first-time-walkthrough/12-after-set-pin.webp)

With two profiles the sidebar's top row is the profile; it opens the
picker with Me, Kids ("Locked with a PIN"), Guest and Add Profile. Kids
asked for its PIN and opened on its own start page. The paired phone then
showed "This phone is locked" and asked for the same PIN again
(finding 9). This is the per-session lock
([`remote.md`](../remote.md#profiles)), so it is by design; the cost is
entering the PIN twice within a few seconds. For a moment the "Switched
to Kids" toast sat over the phone pad's Clear button.

![The phone locked after the switch](2026-12-16-first-time-walkthrough/p3-phone-locked.webp)

Ask at Launch stays off after a second profile is added, and a relaunch
within Lock After opened Kids without its PIN. Both are as
[`design/profiles.md`](../design/profiles.md) describes.

### A private tab

Holding Select on All Tabs (where four Rights from the address field
landed on the start page, since Reload and Share are dimmed there) opened
its menu with Close This Tab focused, in red (finding 8). New Private Tab,
two Downs below it, opened a private start page that says what it keeps
and when its data goes. The address field says "Private". This needed no
document.

![All Tabs' held menu](2026-12-16-first-time-walkthrough/10-close-tab-first.webp)

The more obvious way, New Tab's own held menu (New Private Tab, Reopen
Closed Tab), was not the one reached by counting presses; the sidebar's
Private switch is the third.

## What only the Apple TV can answer

- Typing on the linear keyboard with real Siri Remote swipes and clicks,
  and how many presses a search takes there.
- Dictation on the search screen and in a page field's prompt.
- Scanning the QR code with a phone's camera, and the panel in Safari on
  an iPhone (this run's "phone" was a Chromium-based browser).
- Whether a `default` subtitle track starts on a TV with captions turned
  on in tvOS Settings (finding 3).

## How it was run

Each finding above came from the steps under its heading. To repeat the
run:

```bash
export DEVLOCK_TOKEN=<your-task> WB_AGENT_REMOTE=<your-file>
udid=$(xcrun simctl create walkthrough "Apple TV 4K (2nd generation)" \
  com.apple.CoreSimulator.SimRuntime.tvOS-27-2)
simslim on "$udid" --profile scripts/sim/slim-tv.json --preserve-boot-state
xcrun simctl boot "$udid"
xcrun simctl install "$udid" "$(mise run build:sim -- "$udid")"
xcrun simctl launch "$udid" "$(scripts/bundle-id.sh)"      # the real first launch
mise run wb -- launch --sim "$udid" -- -settings.searchSuggestions YES
xcrun simctl io "$udid" screenshot shot.png                 # axe 2.2 cannot (finding 16)
```

The phone used the address and port `wb -- launch` printed, at phone
size. Web Inspector reads (`mise run inspect -- <udid> <host> eval <file>`)
gave the YouTube page's focused element and the test video's track state.
