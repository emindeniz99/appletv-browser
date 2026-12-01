# Name and icon, round 2, 2026-12-01

Status: a proposal for the owner. Nothing in the app or the repository is
renamed. Pick a name and an icon, or ask for another round.

Round 3, real compass dials drawn to a finished level:
[`2026-12-01-name-and-icon-round3.md`](2026-12-01-name-and-icon-round3.md).

The owner liked [round 1](2026-11-21-name-and-icon.md) and did not pick. On
2026-12-01 they asked for cleverer options, with a second meaning or a
visual pun, and named a compass; later that day: "make designs with a
compass, suitable ones!" This round draws six compass icons and
two others, and looks for names that carry two ideas at once. The app is
also about to be translated into ten more languages (ROADMAP Next, item 5),
so every name, round 1's included, is judged in all twelve: English,
Turkish, German, French, Spanish, Italian, Brazilian Portuguese, Japanese,
Dutch, Korean, Simplified Chinese and Russian.

Recommended: **Sofanaut**, with icon **G, Lodestar**. Runner-up:
**Canapé**, with icon **J, Sofa toolbar**.

Round 1's "What every name must meet" and "Apple's rules for a tvOS icon"
still hold. One rule matters more now. Safari's mark is a compass: a red and
white needle on a blue disc with tick marks. Guideline 5.2.5 forbids an app
confusingly similar to an Apple app, and the HIG asks for no replicas of
Apple hardware. So no icon here has a blue disc, a red and white needle or a
diagonal needle, and the remote's pad is a generic ring with dots, with no
remote body.

## Five names of both rounds, ranked

The check ran on 2026-12-01 with round 1's
[`check-names.py`](2026-11-21-name-and-icon/check-names.py), which gained two
columns for this round: the App Stores of the ten new languages, and what
English Wiktionary says each word means in the twelve. Its output for 29
names is [`names.tsv`](2026-12-01-name-and-icon-round2/names.tsv). "Stores"
below means the Apple TV search (US) and the iPhone and iPad search in the
twelve storefronts (US, Turkey and the ten new ones).

| # | Name | The second meaning | Twelve languages | Clashes found | GitHub and loader | Icon |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Sofanaut | Sofa plus "-naut", the sailor in astronaut and in internaut, the word French, Spanish, Italian and Portuguese use for a web user. Someone who sails the web from the sofa: the sofa and the navigator in one word | "Sofa" is understood in all twelve (Chinese 沙发, shāfā, is a loan of it). "-naut" reads as in astronaut in nine, Turkish as in "astronot"; Japanese and Korean would write it as sofa note (ソファノート, 소파노트). Nothing unfortunate found | Stores: no app with the word in any of the twelve. Web: a science podcast called Sofanauts and a 2022 album of that name | `sofanaut` is a user; `sofanaut-browser` is free. `sofanaut.pages.dev`: no site. 3 repositories | G, Lodestar |
| 2 | Canapé | French for a sofa. It comes from Greek kōnōpeion, a couch with a mosquito net, the word that also gave English "canopy": a couch that came with a net. It is also the party snack | Sofa or snack in eleven of twelve: Wiktionary has both senses in English, French, Spanish, Portuguese, Dutch, German (Kanapee), Turkish (kanepe) and Russian (канапе). Japanese カナッペ and Korean 카나페 know the snack. Two traps: an Italian reads "canape" without the accent as a form of canapa, hemp; a Turk reading it as Turkish says the C as "j" | Stores: no app with the word; the French store lists furniture shops and a puzzle game with the plain word | `canape` is a user; `canape-browser` is free. `canape.pages.dev` has a site. 185 repositories | J, Sofa toolbar |
| 3 | Kerte | Turkish for a compass point, one of the 32 on the card; Wiktionary also gives "rhumb", the line E, Chart draws. In everyday Turkish it means a degree or a pass ("o kerteye geldi") | A meaning in Turkish only, and many Turks know only the "degree" sense. Said KER-teh in every language. Nothing unfortunate found; German Kerze (candle) and Kerbe (notch) are near | Stores: no app with the word in any of the twelve | `kerte` is a user; `kerte-browser` is free. `kerte.pages.dev` has a site. 154 repositories | E, Chart, or D, Clickpad |
| 4 | Tenfoot (round 1) | The ten-foot UI, the trade's name for a screen read from the sofa | A meaning in English only, and eleven of the twelve do not measure a room in feet. Harmless near-words: Spanish "ten" (hold!), Turkish "ten" (skin), Russian "тень" (shadow) | Stores: no app with the word in any of the twelve. Wiktionary: in northern English dialect a tenfoot is the alley behind a row of houses | `tenfoot` is a user; `tenfoot-browser` is free. `tenfoot.pages.dev`: no site. 14 repositories | J, Sofa toolbar, or D, Clickpad |
| 5 | Divan (round 1) | A couch; in Turkish also the Ottoman council of state and a poet's collected poems | The everyday sofa in Russian (диван) and Italian (divano); the analyst's couch in French, Spanish and Portuguese (divã); an old word in German (Diwan); no meaning in Japanese, Korean or Chinese. Russian slang has "диванные войска", couch troops: people who fight on the internet from their sofa | Stores: 22 titles in the new stores, among them a Persian poetry app and Divan Stay. Koç's Divan hotels and patisseries in Turkey (round 1) | `divan` is a user; `divan-browser` is free. `divan.pages.dev`: no site. 1,729 repositories | J, Sofa toolbar |

**Why Sofanaut.** It is the one name that holds the round's two ideas, the
sofa and the compass, and the web rides along in "-naut". Every one of the
twelve languages has the word sofa, and nine have the "-naut" of astronaut.
No app in the twelve stores uses it, and `sofanaut-browser` and
`sofanaut.pages.dev` show as free. Icon G draws it: your sofa, steering by
a star drawn as a compass rose. Its costs: it is a coined word, so Siri may
not know it (device checklist 34); a podcast has the plural; the
plain GitHub login is taken. "Sofanaut: Web Browser for TV" is 28
characters.

**Why Canapé second.** It is a real word in eleven of the twelve
languages, and the story behind it fits: the sofa was named after its
net.
It loses first place on its accent (the URL and the loader drop it), on
the Italian and Turkish traps above, and because the snack, not the sofa,
is what most of the twelve hear first.

**What would change my mind.**

- Siri on the TV cannot open "Sofanaut" by voice while it opens a real
  word: take Canapé.
- You want a word from a dictionary, not a coined one: Canapé.
- You want the compass alone: Kerte with E, Chart. It is clean in every
  check, at the price of a meaning only Turkish carries.
- A trademark search finds "Sofanauts" registered for software or media.

## The other names of round 2

Each went through the script. The meanings come from the Wiktionary
column of `names.tsv` where it has them.

Navigation and the compass:

- **Pusula**: Turkish for a compass, and also a slip of paper, as in "oy
  pusulası", a ballot. One letter from "pústula" (Spanish, Portuguese) and
  "pustola" (Italian), a pustule, and it starts with "pus" for an English
  reader. The stores hold Pusula Maps, MetLife Pusula and a qibla compass.
- **Rota**: route in Turkish and Portuguese, but "broken" in Spanish (the
  feminine of roto), an army company in Russian (рота) and a duty roster in
  English. 48 store titles.
- **Windrose**: the German word for a compass rose; French, Spanish,
  Italian, Portuguese, Russian and Turkish all call it a "rose of the
  winds". But Windrose is a pirate survival game in Early Access with
  about 27,000 Steam reviews, and its guide apps are in the stores. Icon F
  keeps the idea.
- **Lodestar**: the star you steer by. In Japanese katakana it is
  ロードスター, the same spelling as "roadster", the name Mazda sells the
  MX-5 under there. 24 store titles. Icon G keeps the idea.
- **Azimut**: the one navigation word nine of the twelve share (azimut,
  azimuth, азимут; Portuguese azimute). Azimut Yachts, Azimut Holding and
  apps called Azimut and Azimut Remote are in every store.
- **Bearing** and **Heading**: a compass bearing; a compass heading, and an
  HTML heading. English only, and 58 and 10 store titles use them,
  compass and machine-parts apps among them.
- **Samt**: German for velvet, the cloth of a good sofa, and the Arabic word
  for "the way" that gave azimuth and zenith (and Turkish "semt", a
  district). A qibla compass app is called Samt: Qibla Compass.
- **Zenith**: Zenith made the first wireless TV remote, the Flash-Matic of
  1955. The brand is alive (LG's TVs, the Swiss watches, a bank): 70 store
  titles.
- **Seyir**: Turkish for watching ("iyi seyirler", enjoy the show) and for a
  voyage ("seyir defteri", a ship's log). Dropped in round 1 for "Seyir:
  Turkish Series & Dramas" in the store, which is still there.

The sofa and the distance:

- **Ottoman**: a footstool, and a kind of sofa in Russian (оттоманка),
  German and French. It also names an empire.
- **Yonder**: "over there", the screen across the room; Turkish "yön" is a
  direction. Yonder Offline Reader, Blue Yonder and 32 more titles.
- **Dürbün**: Turkish for binoculars, from Persian dūrbīn, "far-seeing",
  the same idea as tele-vision. Clean in every check, but the ü drops in a
  URL and other languages read "Durbun" as Durban.
- **Spyglass**: a small telescope, and Spyglass Mosaic was the browser
  Internet Explorer grew from. "Spy" is the wrong word for a private
  browser.
- **Couchsurf**: Couchsurfing is a hospitality network's trademark.
- **Puf**: a pouffe in Turkish, Spanish and Italian, but Dutch "puf" is a
  fart (Wiktionary) and German "Puff" is slang for a brothel.

The TV and the web:

- **Zap**: zapping is channel hopping in French, German, Spanish,
  Portuguese and Dutch. In Brazil "zap" is the everyday name for WhatsApp,
  and the Apple TV store has Zap: IPTV Player.
- **Lupa**: a magnifying glass in Spanish, Portuguese and Russian (лупа),
  close to German Lupe and Japanese ルーペ, for a browser that opens pages at
  175%; a she-wolf in Italian. 69 store titles, and a magnifier is the
  system's sign for search.
- **Beacon**: a web beacon is a tracking pixel. **Lighthouse**: Google's
  page auditor in Chrome. **Fener**: Turkish for a lantern, and to most
  Turks the football club Fenerbahçe.

Round 1's other three, in the twelve languages:

- **Seyran**: an outing in Turkish, and since 2022 the heroine of the TV
  drama Yalı Çapkını. A TV app named after a TV character. The stores hold
  only a carpet dealer.
- **Sofa**: the one word all twelve have (沙发 in Chinese, ソファ, 소파,
  софа); in Turkish it is the hall of an old house. But 46 store titles
  use it, three of them TV trackers, and `sofa` is a GitHub organisation.
- **Fenestra**: Latin for window; the everyday window in Italian
  (finestra), close to French fenêtre, German Fenster and Dutch venster,
  and a rare word in Spanish and Portuguese. No meaning in Japanese, Korean,
  Chinese or Russian. Six store titles, all from the window-frame trade.

## Icons

Eight concepts, each three SVG layers on the App Store canvas (1280 ×
768), written by [`draw.py`](2026-12-01-name-and-icon-round2/draw.py) into
[`2026-12-01-name-and-icon-round2/`](2026-12-01-name-and-icon-round2/). The
colours are DESIGN.md tokens or shades of them, and each file's comment
names them. Every middle and front shape stays 104 px inside the edges, as
in round 1; no text, no glows, no lines under 6 px.

![Compass concepts at rest, focused and small](2026-12-01-name-and-icon-round2/contact-sheet-compass.png)

| Concept | What it shows | Why it is not Safari | Small, across a room | Names it fits |
| --- | --- | --- | --- | --- |
| [D, Clickpad](2026-12-01-name-and-icon-round2/d-clickpad.png) | A remote's direction pad as a compass rose: a ring, a centre button, three dots, and the Up press turned into a white and grey north point | No needle through the centre and no disc on blue: a dark pad on coral orange. A generic ring and dots, with no remote body | Reads as a pad with an arrow; the compass needs a closer look | Kerte, Tenfoot |
| [E, Chart](2026-12-01-name-and-icon-round2/e-chart.png) | A wind rose on Reader's Sepia paper, over the rhumb lines old sea charts drew from each rose. The lines are a web drawn by sailors | A star, not a disc; upright; sepia and ink. A red north point is a chart's convention, not a needle | The star reads; the lines turn into texture | Kerte (a kerte is a rhumb), Sofanaut |
| [F, Rose](2026-12-01-name-and-icon-round2/f-rose.png) | A wind rose whose heart is a rose in bloom, with leaves for half-winds, on garden green. Nine of the twelve languages, English included, call the compass card a rose | Pink on green, no disc, no needle | A pink star on green | Any; it was drawn for Windrose |
| [G, Lodestar](2026-12-01-name-and-icon-round2/g-lodestar.png) | Round 1's coral sofa at night under a guiding star drawn as an eight-point compass rose | No disc and no needle; gold on indigo | Star and sofa both read | Sofanaut, Tenfoot, Divan, Canapé |
| [H, Globe](2026-12-01-name-and-icon-round2/h-globe.png) | The web's globe in Sepia lines on sunset orange, with the compass points coming out of it | Orange and ink, with the points outside the globe. The globe itself is the generic internet sign round 1 warned about | The globe reads, the points less | Any |
| [I, Pocket](2026-12-01-name-and-icon-round2/i-pocket.png) | A pocket compass in thick line art: the case, the bow it hangs from, an upright coral and ink needle, on yellow | Far in colour (yellow and ink, no blue, no white tile). Nearest of the six in shape: a ring with a needle | Reads as a compass | Kerte, any compass name |

![Other concepts at rest, focused and small](2026-12-01-name-and-icon-round2/contact-sheet-others.png)

| Concept | What it shows | Small, across a room | Names it fits |
| --- | --- | --- | --- |
| [J, Sofa toolbar](2026-12-01-name-and-icon-round2/j-sofa-toolbar.png) | Round 1's A, Sofa, made cleverer: the sofa is the browser's toolbar. Its back is the address field's capsule with the darker well, and its arms are the round Back and Forward buttons with their chevrons | Reads as a sofa; the chevrons show at the small size | Canapé, Divan, Tenfoot, Sofa, Sofanaut |
| [K, Paper boat](2026-12-01-name-and-icon-round2/k-paper-boat.png) | A web page folded into a boat, its text and one coral link on the sail, on an evening sea. Navigation without a compass | Reads as a paper boat | Sofanaut, Seyir, Pusula (a slip of paper) |

Dropped: **a pointer compass**, the app's pointer disc as the compass
housing over a dark page. Small, it read as a window with a dial, and a disc
holding a needle is the shape closest to Safari's.

**The comparison with Safari.** `render.py <folder> --compare <icon.png>
<out.png>` draws every concept beside another icon at 120 × 72 and 60 × 36,
on Dark and on Light. The comparison ran with Safari's macOS icon (from
`/Applications/Safari.app`) into a temporary folder, so Apple's icon is not
in the repository. At both sizes Safari is a blue disc on a white tile. None of
the eight is blue or white: they read as a dark pad, a star on paper, a pink
star, a star over a sofa, a globe, a ring on yellow, a sofa and a boat. I,
Pocket is the nearest, by shape only.

The previews and sheets come from round 1's
[`render.py`](2026-11-21-name-and-icon/render.py), extended for this round:
`python3 -I docs/design/2026-11-21-name-and-icon/render.py docs/design/2026-12-01-name-and-icon-round2`
reads [`concepts.json`](2026-12-01-name-and-icon-round2/concepts.json),
draws two sheets, and shrinks each PNG with pngquant and oxipng. Round 2's
ten PNGs come to 293 KB.

## Not checked

- The twelve-language readings come from Wiktionary and from the agent's own
  knowledge, not from people who speak the languages. The Japanese, Korean
  and Chinese readings need a native speaker most.
- Domains and a formal trademark search (USPTO, EUIPO, TÜRKPATENT, and now
  the offices of the new languages' countries).
- Whether App Store Connect accepts a name: it says so only when you reserve
  one. The store searches return at most 50 results each.
- A free GitHub login can still be held back by GitHub, and "no site" on
  `pages.dev` does not prove a project name is free.
- The icons on a TV, in Xcode's asset catalogue or in Parallax Previewer.
  The corner radius and the parallax shift are approximations.
- Siri saying any of the names on the TV (device checklist 34).

## After the owner picks

The steps of [round 1's note](2026-11-21-name-and-icon.md#after-the-owner-picks)
stand: the rename, the icon in `scripts/icon/render.swift` for the three
stacks and the Top Shelf, then Siri on the TV and where the loader is
hosted. A chosen name also goes into the ten new languages' strings, so the
rename comes before the translation, as the roadmap already says.
