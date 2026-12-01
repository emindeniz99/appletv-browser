# Name and icon, 2026-11-21

Status: a proposal for the owner. Nothing in the app or the repository is
renamed. Pick a name and an icon, or ask for another round.

Round 2, with compass icons and every name judged in twelve languages:
[`2026-12-01-name-and-icon-round2.md`](2026-12-01-name-and-icon-round2.md).

Today the app is called "Web Browser". The new name also names the GitHub
repository and the phone remote's loader host: a GitHub organisation named
after the app (`<org>.github.io`, serving only the loader) or a Cloudflare
Pages project (`<name>.pages.dev`).

Recommended: **Tenfoot**, with icon **A, Sofa**. Runner-up: **Divan**, with
the same icon.

## What every name must meet

- **Length.** App Store Connect takes a name of 2 to 30 characters and a
  subtitle of up to 30
  ([App information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information));
  App Review guideline 2.3.7 says the same 30 and asks for a unique name
  ([guidelines](https://developer.apple.com/app-store/review/guidelines/)).
  On the TV the name shows under the focused icon, so one short word reads
  best.
- **No Apple marks in the name.** Apple's trademark guidelines forbid an
  Apple mark "as or as part of" a product name, and any variation of one; "for",
  "runs on" and "compatible with" are allowed only as phrases outside the name
  ([Apple](https://www.apple.com/legal/intellectual-property/guidelinesfor3rdparties.html)).
  So no "Apple", "Apple TV", "Safari" or "Siri". The page says nothing about
  "TV" alone, but Apple's own app is called TV, and guideline 5.2.5 forbids an
  app confusingly similar to an Apple app. This proposal goes no further than
  "for TV" after the name, as Galactic, an App Store browser, does.
- **Siri.** Siri opens the app by its display name (ROADMAP, Siri and the new
  name; device checklist 34). A word that English and Turkish say the same
  way is safest.
- **The App Store itself.** Whatever the name, the app cannot go to the App
  Store today. Guideline 2.5.1 reads "Apps may only use public APIs", and the
  app loads WebKit, which is not public on tvOS ([README](../../README.md)).
  The three GPL-3.0 parts in [`THIRD_PARTY_NOTICES.md`](../../THIRD_PARTY_NOTICES.md)
  would need an answer too. The checks below still cover the store, so the
  name holds if that changes.

## Five names, ranked

The check ran on 2026-11-21 with [`check-names.py`](2026-11-21-name-and-icon/check-names.py);
its output for all 42 candidates is [`names.tsv`](2026-11-21-name-and-icon/names.tsv).
"Store" means the App Store's Apple TV search on the web (US) and the iTunes
Search API for iPhone and iPad apps (US and Turkey). "Login" is `gh api
users/<login>`: a 404 means nobody has it.

| # | Name | What it says | English and Turkish | Store name (length) | Clashes found | GitHub and loader |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Tenfoot | The "ten-foot UI": the trade's name for screens you read from the sofa, about three metres away. A browser made for that distance | EN: TEN-foot. TR: said as written ("tenfut"); "ten" means skin, nothing unfortunate. One idiom to know: "wouldn't touch it with a ten-foot pole" | Tenfoot: Web Browser for TV (27) | Store: no app with the word. Web: no product of that name; Steam's client takes `-tenfoot` to start Big Picture mode ([Valve](https://developer.valvesoftware.com/wiki/Command_line_options_(Steam))), a flag, not a brand | `tenfoot` is a user; `tenfoot-browser` is free. `tenfoot.pages.dev`: no site. 14 repositories carry the word |
| 2 | Divan | A couch. In Turkish also the Ottoman council of state and a poet's collected poems: a place to sit and a collection of pages | EN: dih-VAN, some say DYE-van. TR: di-VAN, a familiar word | Divan: Web Browser for TV (25) | Store: no browser or TV app; a Persian poetry app called Divan, a Turkish game, a restaurant. Trademark: Divan is Koç's hotel and patisserie brand in Turkey, with a US filing for bakery services ([Justia](https://trademark.justia.com/owners/divan-turizm-isletmeleri-anonim-sirketidivan-turizm-isletmeleri-anonim-sirketi-3281324)). Another trade, but a Turkish user may think of the hotels first | `divan` is a user; `divan-browser` is free. `divan.pages.dev`: no site |
| 3 | Seyran | Turkish: an outing to look around. "Seyran etmek" is to stroll and watch, an old word for what a browser does | EN: SAY-rahn, easy, no meaning. TR: a known word, and a woman's name, so the app may read as named after someone | Seyran: Web Browser for TV (26) | Store: only a carpet dealer | `seyran` is a user; `seyran-browser` is free. `seyran.pages.dev`: no site |
| 4 | Sofa | The couch in English. In Turkish the hall of a traditional house where the family sits | The same word, said the same way, in both | Sofa Browser (12); plain "Sofa" is likely taken | Store: Sofa: Downtime Organizer, Sofa Time: TV Show Tracker, Sofa - TV & Movie Tracker, and Kanepe (Turkish for sofa): TV Show Tracker. Three of them track TV shows, the same corner as this app | `sofa` is an organisation; `sofa-browser` is free. `sofa.pages.dev` has a site |
| 5 | Fenestra | Latin for window: a browser as a window onto the web | EN: feh-NES-truh. TR: said as written. It also sits inside "defenestration" | Fenestra: Web Browser for TV (28) | Store: two apps, one of them for the window-frame trade | `fenestra` is a user; `fenestra-browser` is free. `fenestra.pages.dev`: no site |

**Why Tenfoot.** It is the only one with no clash in any of the checks. It
says TV in one word, English and Turkish speakers say it the same way, and
both `tenfoot-browser` and `tenfoot.pages.dev` show as free. Its cost is that the
public does not know the term; the subtitle carries that ("Web browser for
your TV"). Take **Divan** instead if you want warmth and a Turkish story and
can live with the hotel brand.

With Tenfoot the repository could be `tenfoot` under your account, and the
loader `tenfoot-browser.github.io` (an organisation that holds only the
loader) or `tenfoot.pages.dev`. Where the loader goes is still item 5 of the
roadmap's Waiting on the owner.

Checked and dropped, with the reason:

- Couch: Couch: Universal TV Remote and Couch – Read Later are in the store.
  Couchweb, a free login, reads as CouchDB, and Turkish has no easy way to
  say "couch".
- Settee: clean in the store, but a Turkish speaker cannot say it from its
  spelling.
- Kanepe, Perde, Seyir: Kanepe: TV Show Tracker, Perde: IPTV & M3U Player
  and Seyir - Turkish Series are in the store.
- Pane: sounds like "pain", and Pane: VNC Remote Desktop exists.
- Loft (Loft: Video Player on Apple TV), Lounge, Salon, Tara, Kiosk, Kite,
  Glide, Hush: crowded stores or other well-known products. Tether is also
  a stablecoin.
- Hammock (Turkish "hamak"), Kilim, Veranda, Oriel, Sedir, Gezgin, Gezin,
  Farview, Sightline, Longview, Couchtop, Sitback, Lounger, Armchair, Chaise,
  Ara, Sill, Pano, Snug, Porch, Sofaweb: weaker meaning, or harder to say in
  one of the two languages.

## The icon today

`Browser/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets`
holds three image stacks of three layers each: the home screen icon at
400 × 240 (1x) and 800 × 480 (2x), and the App Store icon at 1280 × 768.
Back is an indigo to cyan gradient with a soft glow, Middle a white wire
globe, Front an arrow pointer. The Top Shelf images (1920 × 720 and the wide
2320 × 720, 1x and 2x) flatten the same three. `scripts/icon/render.swift`
draws them all (`bash scripts/icon/build.sh`, commit `a359a87`). The globe on
blue is the generic sign for the internet and sits close to Safari's blue,
and the arrow is a Mac's pointer, not this app's disc.

## Apple's rules for a tvOS icon

From the HIG's [App icons](https://developer.apple.com/design/human-interface-guidelines/app-icons)
(change log to 2026-10-28) and [Images](https://developer.apple.com/design/human-interface-guidelines/images),
and Xcode's [Configuring your app icon](https://developer.apple.com/documentation/xcode/configuring-your-app-icon):

- A landscape rectangle, 800 × 480 px, of two to five layers; Xcode makes
  three by default. Give unmasked rectangles: the system rounds the corners.
- The back layer is opaque and full-bleed; Xcode reports an error otherwise.
- Keep a safe zone. The system crops the front layers more than the back as
  the focused icon scales and sways. The current HIG gives no number. These
  concepts keep every middle and front shape at least 104 px from each edge
  of the 1280 × 768 canvas (13.5%).
- The App Store icon comes from the separate "App Icon - App Store" stack,
  1280 × 768.
- No text unless it is the brand, no shadows, glows or highlights (the
  system adds its own), clear edges, no hairlines, and no copies of standard
  UI.

## Three icon concepts

Each is three SVG layers on the App Store canvas (1280 × 768), in
[`2026-11-21-name-and-icon/`](2026-11-21-name-and-icon/). The colours are
mostly DESIGN.md tokens or shades of them. None has a compass, a needle or a blue
disc.

![The three concepts at rest, focused and small](2026-11-21-name-and-icon/contact-sheet.png)

- **A, Sofa** ([back](2026-11-21-name-and-icon/a-sofa/back.svg),
  [middle](2026-11-21-name-and-icon/a-sofa/middle.svg),
  [front](2026-11-21-name-and-icon/a-sofa/front.svg),
  [preview](2026-11-21-name-and-icon/a-sofa.png)). An evening room in
  Nebula's indigo; a lit screen with a web page on it; a coral sofa
  (`monogram-1`) seen from behind, facing the screen. Fits Tenfoot (the sofa
  ten feet from the screen), Divan and Sofa. From across the room it still
  reads as a sofa and a screen, and none of the TV browsers in the store
  search looks like it.
- **B, Pointer** ([back](2026-11-21-name-and-icon/b-pointer/back.svg),
  [middle](2026-11-21-name-and-icon/b-pointer/middle.svg),
  [front](2026-11-21-name-and-icon/b-pointer/front.svg),
  [preview](2026-11-21-name-and-icon/b-pointer.png)). The app's Dark greys; a
  white page with one link in Ocean; the app's own pointer, the grey disc with
  its white edge, resting on the link. Works with any name. Small, it reads
  as a document; the disc is what says "TV". It draws the app's own pointer,
  close to the HIG's "don't replicate UI components".
- **C, Phone** ([back](2026-11-21-name-and-icon/c-phone/back.svg),
  [middle](2026-11-21-name-and-icon/c-phone/middle.svg),
  [front](2026-11-21-name-and-icon/c-phone/front.svg),
  [preview](2026-11-21-name-and-icon/c-phone.png)). Sunset to Rose; a dark TV
  whose pointer has just been dragged; a white phone in front with the same
  drag on it: the phone remote. Works with any name. Screen-mirroring and
  remote apps also put a phone beside a TV, so it may be taken for one.

The previews are the three layers flattened under a rounded mask at the home
screen's 400 × 240 points, drawn at 2x (800 × 480 px). The contact sheet shows
each at rest, focused with the layers pulled apart as the parallax does, and
small on a Dark and a Light backdrop. `python3 -I docs/design/2026-11-21-name-and-icon/render.py`
draws them with headless Chrome.

## Not checked

- Domains (`.com`, `.app` and the like) and a formal trademark search
  (USPTO, EUIPO, TÜRKPATENT).
- Whether App Store Connect accepts the name: it says so only when you
  reserve one. The store searches cover the US and Turkish stores, iPhone,
  iPad and Apple TV, and only the results each search returns.
- A free GitHub login can still be held back by GitHub, and "no site" on
  `pages.dev` does not prove a project name is free.
- The icons on a TV, in Xcode's asset catalogue or in Parallax Previewer.
  The corner radius (10% of the height) and the parallax shift in the contact
  sheet are approximations; Apple publishes neither.
- Siri saying the name on the TV (device checklist 34).

## After the owner picks

1. The rename: `APP_DISPLAY_NAME` in `Config/App.xcconfig`, the README, and
   DESIGN.md's "its name stays Web Browser".
2. The icon: redraw the chosen concept in `scripts/icon/render.swift` (or
   render these SVGs) for the three stacks and the Top Shelf images, and see
   it on the TV.
3. Siri on the TV, then where the loader is hosted.
