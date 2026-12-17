# A new user's walkthrough, second run

Date: 2026-12-17. The roadmap item "A first-time user's walkthrough"
(Later > After the 2026-12-05 batch), run again on main after the fixes
from the first run
([`2026-12-16-first-time-walkthrough.md`](2026-12-16-first-time-walkthrough.md)).
An agent installed the app fresh on a pool simulator and used it as a new
person would. Every place it had to guess, read a document, or press more
than it expected is below with its steps and a screenshot. Nothing in the
app was changed; the owner picks what to fix.

## Setup

- **Build:** Debug, `mise run build:sim`, main at `037feb4a` (About says
  0.6.0).
- **Simulator:** `WB-Pool-tv1` (Apple TV 4K (2nd generation), tvOS 27.2,
  slim), claimed from the pool, so the app had no data. The app was
  uninstalled and installed again before a plain `simctl launch` with no
  launch arguments, so search suggestions were on, as for a real user.
  Every later launch was the same; agent access was not used.
- **Remote:** `axe key` for every press, `axe type` for text (see
  [What the simulator could not show](#what-the-simulator-could-not-show)).
- **Phone:** `WB-Pool-ios1` (iPhone 17 Pro, iOS 27.2), Safari, the TV's
  own page on the loopback address. No camera, so pairing used the typed
  code.
- **Video:** YouTube's mobile site, and Apple's public HLS examples page
  (`developer.apple.com/streaming/examples/`).
- **Screenshots:** `xcrun simctl io <udid> screenshot`, shrunk to 960
  wide (phone: 800 high), JPEG. The QR codes and the TV's address are
  covered. Screenshots of Google's results are left out: Google answered
  in the Mac's region.

## Findings, most likely to trip a new user first

| # | What | Kind | Presses or cost |
| --- | --- | --- | --- |
| 1 | Nothing on the first launch says what the remote's buttons do; the Remote Controls Guide is the last row of Settings > Siri Remote | candidate, [`c58-remote-guide-on-first-launch.md`](../roadmap/candidates/c58-remote-guide-on-first-launch.md) | the guide is about 25 presses from a page |
| 2 | After Select on YouTube's search box the ring is gone; two more Selects reach the text prompt | bug, [`2026-12-17-youtube-search-ring-lost-after-click.md`](../bugs/2026-12-17-youtube-search-ring-lost-after-click.md) | 3 Selects for one field |
| 3 | On YouTube's home page Right from Explore skips the search box and rings the microphone, whose page is a dead end | bug, [`2026-12-17-youtube-right-skips-search-box.md`](../bugs/2026-12-17-youtube-right-skips-search-box.md) | Back and Left to recover |
| 4 | The typed pairing code changed before it was typed; the TV does not say where to type it | candidate, [`c59-typed-pairing-code-for-new-users.md`](../roadmap/candidates/c59-typed-pairing-code-for-new-users.md) | a second try |
| 5 | The native player stays black when the video ends | candidate, [`c60-close-player-at-video-end.md`](../roadmap/candidates/c60-close-player-at-video-end.md) | a press to see where you are, then Back |
| 6 | The search screen stayed black for over 2 s during the first launch's block list compile (possible; loaded Mac) | bug, [`2026-12-17-search-screen-blank-at-first-launch.md`](../bugs/2026-12-17-search-screen-blank-at-first-launch.md) | waiting |
| 7 | The phone's Type tab does not type into the TV's open search screen, though the screen says to type on the phone | candidate, [`c61-phone-types-into-tv-search.md`](../roadmap/candidates/c61-phone-types-into-tv-search.md) | none; it surprises |
| 8 | Forget All Phones shows, red, with no phone paired | bug, [`2026-12-17-forget-all-phones-with-none-paired.md`](../bugs/2026-12-17-forget-all-phones-with-none-paired.md) | none; it alarms |
| 9 | The sidebar left open behind Settings has no profile row after a second profile is added | bug, [`2026-12-17-open-sidebar-misses-new-profile.md`](../bugs/2026-12-17-open-sidebar-misses-new-profile.md) | close and open the sidebar |
| 10 | Add Profile has no PIN; you reopen the profile to set one | candidate, [`c62-pin-in-add-profile.md`](../roadmap/candidates/c62-pin-in-add-profile.md) | about 6 presses |

Fixes from the first run that held: the toolbar offered Play Video, not
Send Enter, after a YouTube search (its 1); the phone's "Not paired" page
names Settings > Phone Remote > Pair a Phone (2); Down from a prompt's
field lands on Go (5); iCloud says Not Signed In (10); Ad Blocking is the
first row of General (12); after Set PIN focus stays on Change PIN (11).
Its finding 6 did not hold on YouTube (finding 2 here).

## The walkthrough

### First launch and the start page

The app opens on the start page with the toolbar up and the ring on
YouTube, the first of eight favourites. No welcome screen and no hint
about the remote (finding 1). Suggested Sites sits half off the bottom
edge with its line "To add a favorite, open a site and choose Share > Add
to Favorites."

![The start page on the first launch](2026-12-17-new-user-walkthrough/01-start-page.jpg)
![Suggested Sites, two Downs later](2026-12-17-new-user-walkthrough/02-suggested-sites.jpg)

In the background the first launch downloads and compiles every block
list, about 90 s on this simulator (the diagnostics log), with the app's
footprint up to 398 MB.

### Search with the Siri Remote

Up to the address field and Select. Two seconds later the screen was
still black (finding 6); at five seconds the search screen was up, with
"Hold the microphone to dictate in English" and "To type on your phone,
choose Pair a Phone in Settings > Phone Remote."

![Two seconds after Select](2026-12-17-new-user-walkthrough/03-search-blank-at-first-launch.jpg)
![The search screen](2026-12-17-new-user-walkthrough/04-search-screen.jpg)

Typing with arrow presses and Select did not work in the simulator (see
below), so the text went in with `axe type`. Google's suggestions came at
once. Down to "Search Google for …" and Select opened Google's results.
On the real remote, "news" from the "a" key is 13 Rights, 9 Lefts, 18
Rights and 4 Lefts with four Selects: 48 presses for four letters, which
is why the dictation and phone hints matter.

**Dictation** could not be tried: the simulator has no Siri Remote
microphone, and `axe` has no Siri button.

### YouTube

YouTube from the favourites opens the mobile site with "Try searching to
get started" and nothing else without an account.

1. Down: the ring on Explore.
2. Right: the ring on the microphone, past the search box (finding 3).
3. Select on it, by mistake: YouTube's "Search with your voice" page,
   which asks to allow the microphone in the browser's settings. There
   is no such setting. Back closes it.
4. Left: the search box.
5. Select: YouTube's search bar at the top; no ring (finding 2).
6. Select: the ring on the search bar.
7. Select: the text prompt. Select on its field, `axe type`, done, Down
   to Go, Select: results.

![Down rings Explore](2026-12-17-new-user-walkthrough/05-youtube-down-explore.jpg)
![Right rings the microphone](2026-12-17-new-user-walkthrough/06-youtube-right-skips-field.jpg)
![Left from the microphone rings the box](2026-12-17-new-user-walkthrough/07-youtube-left-reaches-field.jpg)
![After the first Select: no ring](2026-12-17-new-user-walkthrough/08-youtube-search-mode-no-highlight.jpg)
![After the second Select: the ring is back](2026-12-17-new-user-walkthrough/09-youtube-highlight-after-second-select.jpg)
![The text prompt](2026-12-17-new-user-walkthrough/10-youtube-text-prompt.jpg)

Down and Select on the first result (Blender's Big Buck Bunny) played it
in the page, the default. Play/Pause raised the toolbar with a small ▶
beside the address; Right showed its label, Play Video, and Select opened
the native player at the page's position. Back closed it and the video
played on in the page. Three presses once you know the ▶; the label shows
only on focus.

![Play Video in the toolbar](2026-12-17-new-user-walkthrough/11-play-video-button.jpg)

### A site through the native player

Typed `developer.apple.com/streaming/examples/` on the search screen;
its first row was "Go to …". Four Downs over-scrolled past the first
example, one Up rang its View example. That opened the stream's page in
a new tab with Apple's player, which started by itself. Play/Pause,
Right, Select opened the native player; after a spinner of about 8 s on
this loaded Mac it played. The player's info panel named the site,
"developer.apple.com", where the page has a title.

![Apple's example page](2026-12-17-new-user-walkthrough/12-hls-demo-page.jpg)

The trailer ran to its end at 1 min 38 s while the phone was being set
up. The screen then stayed black. Two earlier Back presses, sent while the
Mac's load average was over 300, had not closed it. A press showed the transport bar at 01:38, and one Back
returned to the page (finding 5).

![The player at the end of the video](2026-12-17-new-user-walkthrough/13-player-black-at-end.jpg)

### Pairing a phone and typing from it

Settings: Play/Pause twice, four Downs to the sidebar's last row,
Select. Phone Remote is the eighth row. On a fresh install its page
already shows a red Forget All Phones under "Paired Phones" (finding 8).

![Settings > Phone Remote on a fresh install](2026-12-17-new-user-walkthrough/14-forget-all-with-no-phones.jpg)

Pair a Phone shows the QR code, "Or type EBS-465V", the TV's address and
the network choice. With no camera, the address is the way in, but
nothing says to open it on the phone. A few seconds in, the address
changed from the IP address to the TV's `.local` name.

![Pair a Phone, the QR code and address covered](2026-12-17-new-user-walkthrough/15-pair-a-phone.jpg)

On the phone, the address opened "Not paired" with a code field. The
first code, typed a little over a minute after it was read, failed: "That
code is not right or no longer valid. Check the code on the TV." (finding
4). The TV had moved to a new code with no countdown. The new code, typed
within seconds, gave "Check that the TV shows 78, then choose Allow on
the TV"; the TV asked "Allow a new phone?" with 78 and Deny focused.
Right and Select allowed it, and the TV showed "1 phone connected".

![The phone before pairing](2026-12-17-new-user-walkthrough/16-phone-not-paired.jpg)
![The first code refused](2026-12-17-new-user-walkthrough/17-phone-code-expired.jpg)
![The phone waiting for the TV](2026-12-17-new-user-walkthrough/18-phone-waiting.jpg)
![Allow a new phone? on the TV](2026-12-17-new-user-walkthrough/19-tv-allow-phone.jpg)

The panel opened with three things at once: the yellow "Not protected
against others on this network", "Name this phone" with Save and Not
now, and the TV's screen as a list.

![The phone panel after pairing](2026-12-17-new-user-walkthrough/20-phone-panel.jpg)

Typing from the phone:

- **The TV's search screen open:** the phone's Type tab showed its own
  address box, and the TV's field stayed empty while the phone typed.
  Open ran the search on the TV (finding 7).
- **A page field:** Select on Google's search field on the TV opened the
  prompt, and the phone's Type tab showed "The TV asks for …" with Fill
  and Fill and Go. Fill and Go searched with the phone's text. This
  worked first time.

![The phone's Type tab](2026-12-17-new-user-walkthrough/21-phone-type-tab.jpg)
![The TV's search screen while the phone types](2026-12-17-new-user-walkthrough/22-tv-search-while-phone-types.jpg)

### Settings

Twelve rows, each with its value. General opens on Ad Blocking. Siri
Remote has ten rows of switches and choices, and its last row is the
Remote Controls Guide, below the fold; the guide is the clearest page in
the app about the remote (finding 1).

![Settings > Siri Remote](2026-12-17-new-user-walkthrough/28-siri-remote-settings.jpg)
![The Remote Controls Guide](2026-12-17-new-user-walkthrough/29-remote-controls-guide.jpg)

### A second profile with a PIN

Settings > Profiles > Add Profile: a name, a picture, a colour, Add
Profile. No PIN there (finding 10). Opening the new profile again gave
Set PIN; the pad took four digits twice and focus stayed on Change PIN.

![Add Profile](2026-12-17-new-user-walkthrough/23-add-profile-no-pin.jpg)
![The profile page with Set PIN](2026-12-17-new-user-walkthrough/24-edit-profile-set-pin.jpg)

Back out of Settings: the sidebar was still open and had no profile row
(finding 9). Closed and opened again, it had "Me" on top; Select opened
"Who's browsing?" with Kids marked by a lock. Kids asked for its PIN and
opened on its own start page, which looks the same as Me's; only the
sidebar's top row says which profile is in use.

![The sidebar after closing Settings](2026-12-17-new-user-walkthrough/25-sidebar-without-profile-row.jpg)
![The same sidebar opened again](2026-12-17-new-user-walkthrough/26-sidebar-with-profile-row.jpg)

### A private tab

Sidebar, Up twice to the tabs switch, Right to Private, Select, then New
Private Tab. The private start page says what it keeps and when its data
goes, and the address field says "Private". No guessing.

![A private tab](2026-12-17-new-user-walkthrough/27-private-tab.jpg)

## What the simulator could not show

- **Dictation**: no Siri Remote microphone in the simulator.
- **The on-screen keyboard with Select.** `axe` sends Select as the Mac's
  Return key. In a text field the simulator treats it as the hardware
  keyboard's Return: nothing is typed, the search screen moves focus to
  its first result, and the next Return opens that favourite. The first
  run saw the same and blamed the arrows. Text went in with `axe type`;
  on the Apple TV the remote's Select types the key.
- **The phone on the TV's LAN address.** macOS held a firewall prompt for
  the simulator's app ("Browser") that nobody could answer, so the
  iPhone simulator could not open the TV's LAN address and used the
  loopback address instead. A real phone does not meet this.
- **Scanning the QR code**: no camera.
- **Timing.** The Mac's load average was 30 to 385 during the run
  (another session's tests, Spotlight, media analysis), so the delays in
  findings 5 and 6 and the player's 8 s start need the Apple TV.

## How it was run

```bash
export DEVLOCK_TOKEN=<your-task>
udid=$(mise run sim -- claim tv "<task>: walkthrough")
app=$(mise run build:sim -- "$udid")
xcrun simctl uninstall "$udid" "$(scripts/bundle-id.sh)"
xcrun simctl install "$udid" "$app"
xcrun simctl launch "$udid" "$(scripts/bundle-id.sh)"   # the real first launch
axe key 40 --udid "$udid"                               # Select; 41 Back, 44 Play/Pause, 79-82 arrows
axe type "big buck bunny" --udid "$udid"                # text, see above
xcrun simctl io "$udid" screenshot shot.png && sips -Z 960 -s format jpeg shot.png --out shot.jpg
phone=$(mise run sim -- claim ios "<task>: phone")
xcrun simctl openurl "$phone" "http://127.0.0.1:<the TV simulator's port>/"
```

The TV simulator's phone-remote port is its pool base
([`testing.md`](../testing.md#the-simulator-pool)).
