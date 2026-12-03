# Name, round 6: words everyone knows, 2026-12-03

Status: a proposal for the owner. Nothing in the app or the repository is
renamed. Pick a name, or a plain name, or ask for another round.

## Where the owner stands

The owner's words, translated from Turkish:

- "It could be a word in Safari's style: close to a compass, or like
  safari."
- "What if the name is Browser? What should it be? I am undecided."
- "I did not like Kerte."

Four rounds ([1](2026-11-21-name-and-icon.md),
[2](2026-12-01-name-and-icon-round2.md),
[3](2026-12-01-name-and-icon-round3.md),
[4](2026-12-02-name-and-icon-round4.md)) ended without a pick. For the
icon the owner leans to round 4's Closest, glass: a compass dial on a navy
tile, the needle leaning north-west, a thin glass ring. Round 2's names
(Sofanaut, Canapé, Kerte, Tenfoot, Divan) and the seeds offered after
it (Portolan, Sefer, Tabi, Karayel, İbre, Paseo, Dira) drew no pick. The
reading this round starts from: coined words and words that need
explaining do not land.
"Safari" and "Browser" both work because everyone already knows them.

So this round looks only at words that all twelve of the app's languages
already have, the way they all have "safari": loanwords and near-universal
words for trips, outings, vehicles, places on a journey, the navigator's
things, famous travellers and lean-back leisure. A parallel round covers
rarer journey and compass words from single languages.

The likely frame: the tile on the TV says "Browser", as Apple names TV,
Music and Photos, and as GNOME shows "Web" for Epiphany. The name looked
for here is the project's: the repository, the README's first line and the
phone loader's address. You have to be able to type it, search for it and
say it to someone else. For each name below, the note also says whether it
would work under the tile.

Recommended: **Caravan** as the project's name, with **"Browser" under
the tile** in each language's own word ([Question 1](#question-1-translate-browser-under-the-tile)).
Runner-up: **Gondola**. If no word wins: **Living Room Browser**
([Question 2](#question-2-a-plain-name-if-no-word-wins)).

**Why Caravan.** It is Safari's own idea, a journey through far country to
see it, in a word eleven of the twelve languages already own, so nobody
needs it explained. It is warm twice over: a party travelling together,
and, in most of Europe and in Turkey (*karavan*), a home on wheels: the
sofa that goes places. Caravans crossed deserts by the stars and the
compass, so it tells the Closest, glass icon's story without borrowing
Safari's name. No browser has it, and `caravan-browser` is free on GitHub
and on `pages.dev`. "Caravan, a web browser for Apple TV" reads well. Its
costs: a company's group-trip tracker, *Caravan: Travel with Friends*, is
in the Apple TV store; the GitHub login `caravan` is an organisation's;
and each language spells it its own way (karavan, Karawane, caravane,
caravana, carovana), so the README uses the English one.

**Why Gondola second.** All twelve have it, Chinese included, and it is
the most lean-back of the five: you sit and someone else steers. It loses
to Caravan on the icon (a gondola needs no compass) and on a clash in
every store: a hotel-booking app named Gondola.

**What would change this.**

- The owner hears "caravan" as a camper van and nothing more: Gondola.
- One spelling in every language matters most, for search and for Siri:
  Panorama, as the project's name only.
- The word for browsing itself matters most: Surf, if a namesake WebKit
  browser on Linux is acceptable.

## What a word had to meet

1. **Every one of the twelve already has it**, as a loanword or a shared
   word, and says it nearly the same way.
2. **It is about going somewhere to look**: a trip, a vehicle, a view, a
   traveller, or the sofa you do it from.
3. **One real word, short and warm.** No coined words, nothing that needs a
   story.
4. **No browser or well-known software uses it**, and as little as
   possible in the Apple TV store does.
5. **Not a near-spelling of Safari** (see [Too close](#too-close)).

A second meaning that fits a remote, tabs or a pointer counted as a bonus.

## How the words were found and checked

173 raw words were written down first, by family, before any was checked:
[`raw-list.tsv`](2026-12-03-name-round6-familiar-words/raw-list.tsv) has
each one with its verdict and the reason it was cut. Most fell to one of
three things: a browser or a well-known product already has the word, the
word splits into different spellings across the twelve, or it says nothing
about looking around.

The 15 that survived, and Karavan as a second spelling of Caravan, went
through
[`check-familiar.py`](2026-12-03-name-round6-familiar-words/check-familiar.py).
It runs round 1's
[`check-names.py`](2026-11-21-name-and-icon/check-names.py) unchanged (the
Apple TV store in the US; the iPhone and iPad stores of the twelve
storefronts; GitHub logins and repositories; `pages.dev`; English
Wiktionary in the twelve languages) and adds two columns: the three
most-starred GitHub repositories with the word in their name, and what each
language's own Wiktionary (tr.wiktionary.org, de.wiktionary.org and so on)
says the word means under that language's spelling, from
[`forms.json`](2026-12-03-name-round6-familiar-words/forms.json). The
output for all 17 rows (the 16 and "browser" itself) is
[`names.tsv`](2026-12-03-name-round6-familiar-words/names.tsv). Store
results are the titles that contain the word; the stores return at most 50
results a search.

## Five, ranked

| # | Name | What it says | Known in | Worst risk | Under the tile |
| --- | --- | --- | --- | --- | --- |
| 1 | Caravan | A journey across far country; a home on wheels | 11 of 12 (no Chinese loan) | A group-trip app called Caravan is in the Apple TV store; the GitHub login is an organisation's | Yes |
| 2 | Gondola | A ride where you sit and someone else steers | 12 of 12 | A hotel-booking app called Gondola in all twelve stores; an old Dutch cant sense | Yes |
| 3 | Panorama | The wide view all round | 11 of 12, one spelling in eight | Generic: photo and 360° apps fill every search, the Apple TV store included | No |
| 4 | Surf | Browsing the web, in all twelve | 12 of 12 (Chinese translates it) | suckless's surf is already a WebKit browser | Yes |
| 5 | Gulliver | Swift's traveller: the small made large | 12 of 12, as a name | In Japan, Gulliver is a national used-car chain of about 420 shops | No |

`<name>-browser.pages.dev` has no site for any of the five, and the
GitHub login `<name>-browser` is free for all but Surf.

### 1. Caravan

- **Meaning.** A party travelling together across far country, with its
  animals and goods; and, in most of Europe today, a home on wheels. The
  word comes from Persian *kârvân*, through French.
- **Why everyone knows it.** Eleven of the twelve have it as their own
  word. Wiktionary, in English and in each language's own edition: Turkish
  *karavan* is a camper or trailer and *kervan* the camel train; German
  *Karawane* a group of travellers, traders or pilgrims, and figuratively
  any long line; French *caravane* both the convoy and the trailer;
  Spanish and Portuguese *caravana* a convoy, a group trip, a trailer;
  Italian *carovana* a line of wagons or a travelling party; Dutch *caravan*
  the camping trailer; Russian *караван* a pack train, a line of anything
  moving; Japanese キャラバン (kyaraban) a merchant caravan and a promotional
  tour. Korean says 캐러밴 or 카라반, mostly for the camping trailer (no
  Wiktionary entry; from the agent's own knowledge). Chinese has no loan
  (商队, a merchant caravan; 房车, a camper).
- **How it is said.** KA-ra-van in English and Dutch, ka-ra-VAN in Turkish
  and Russian, ka-ra-VA-na in Spanish, Portuguese and Italian, ka-ra-VAN in
  French; German says Karawane for the convoy and "Caravan" for the
  trailer.
- **Second meanings.** A home that travels: the comfort of the sofa,
  going places. And a proverb Turkish, French, German, Russian and
  Portuguese share ("İt ürür, kervan yürür"; "les chiens aboient, la
  caravane passe"): the dogs bark, the caravan moves on. For an app that
  blocks ads, the ads are the dogs.
- **Nothing unfortunate found.** Minor senses: in Spain a caravana is also
  a traffic queue; Spanish Wiktionary adds a bird trap and an excess of
  formality; French Wiktionary adds a love affair.
- **Clashes.** Apple TV store (US): *Caravan: Travel with Friends*, a
  company's group-trip tracker on every Apple platform including Apple TV,
  and *Cozy Caravan*, a game. iPhone and iPad: games, a family ride
  planner; in the other ten stores 65 titles, led by Düsseldorf's
  *CARAVAN SALON* fair and a British caravan club. No browser is called
  Caravan; *Caravel*, an iOS browser, is a near-name. Software:
  Unchained's *Caravan*, open-source Bitcoin multisig software, and Apache
  Camel *Karavan*, an Apache project.
- **GitHub and loader.** `caravan` is an organisation; `caravan-browser` is
  free. `caravan.pages.dev` has a site. 5,876 repositories have the word.
  The check also ran on the Turkish spelling, Karavan, which every
  language reads right: `karavan` is a user, `karavan-browser` is free,
  `karavan.pages.dev` has no site, and its store titles are Turkish camping
  apps, a taxi, a radio and project software; Apache's Camel Karavan has
  the word on GitHub.
- **Siri.** A dictionary word in every language that has it; a TV in
  Turkish or German would hear *karavan* or *Karawane*, so a tile name
  spelt Caravan may not match there. Under the frame, Siri matches the
  tile's "Browser" instead.
- **The icon.** The best fit of the five: caravans crossed deserts by the
  stars and the compass. Caravan is Safari's idea in another word, so with
  this icon the pair reads as a cousin of Safari, though the word looks
  and sounds nothing like it.
- **Tile or project.** Both. It works under the tile as Safari does, and
  each language could even show its own spelling there.

### 2. Gondola

- **Meaning.** The long Venetian boat one oarsman steers while you sit;
  the cabin of a cable car; the basket of a balloon.
- **Why everyone knows it.** All twelve have it, Chinese too (贡多拉,
  gòngduōlā, a loan). Each language's own Wiktionary: Turkish *gondol* the
  Venetian boat, and a boat-shaped dish for sweets at engagements; German
  *Gondel* the boat, the cabin under a balloon or cable, and a low chair
  with arms; French *gondole* the boat, a shop's shelf unit, a cable car;
  Spanish *góndola* the boat, a shop shelf, and in some countries a bus;
  Portuguese *gôndola* the boat and, in Brazil, an old small bus; Italian
  *gondola* the Venetian boat; Dutch *gondel* the boat, a cable car's
  cabin, a balloon's basket; Russian *гондола* the boat, an airship's car,
  a cable car; Japanese ゴンドラ (gondora) the boat, a hanging cabin, an
  airship's car; Korean 곤돌라 (gondolla) the boat.
- **How it is said.** GON-do-la in English, Italian, Spanish and
  Portuguese, GON-del in German and Dutch, gon-DOL in Turkish and French,
  GON-do-la in Russian, gondora in Japanese.
- **Second meaning.** You sit and someone else steers: here, the remote.
  German *Gondel* is also a low armchair.
- **One unfortunate sense.** Dutch Wiktionary gives *gondel*, in old
  thieves' cant, as a woman and as a prostitute. The name would be
  Gondola, not Gondel, and the cant is old.
- **Clashes.** Apple TV store (US): none. iPhone and iPad, in all twelve
  stores: *Gondola: Smarter Hotel Booking* and *Gondola: Social Credits*,
  then cable cars and pizzerias. No browser is called Gondola. Software:
  Yahoo's archived *gondola*; an internet meme of a quiet figure who only
  watches.
- **GitHub and loader.** `gondola` is a user; `gondola-browser` is free.
  `gondola.pages.dev` has a site. 503 repositories.
- **Siri.** As Caravan: each language spells it its own way.
- **The icon.** Weak: a gondola needs no compass, so the icon speaks of
  Safari alone.
- **Tile or project.** Both.

### 3. Panorama

- **Meaning.** A wide view all round; a picture that shows it; in many of
  the languages also a broad overview ("the political panorama").
- **Why everyone knows it.** The one word in this round that is written
  the same in all eight Latin-script languages (panorama, German
  Panorama) and said pa-no-RA-ma in eleven: Russian панорама, Japanese
  パノラマ, Korean 파노라마. Chinese has no loan (全景, quánjǐng).
  Each language's own Wiktionary gives the wide view and the overview;
  Turkish adds past events called up in the mind, Russian an artillery
  sight, Japanese a film format of 3:1.
- **Second meanings.** The TV's screen is the wide view. And Firefox
  called its tab groups view Panorama, from Firefox 4 (2011) until it was
  removed in Firefox 45 (2016): a browser's own word for seeing all your
  tabs at once.
- **Nothing unfortunate found.**
- **Clashes.** Apple TV store (US): nine results, among them *Panorama:
  360 Video & Photo* and *Panorama TV: Landscapes 4K*. iPhone and iPad:
  photo stitchers and 360° cameras, and 91 titles in the other ten
  stores. No browser is called Panorama today.
  Software: Palo Alto Networks' Panorama, a well-known security management
  product; BBC's Panorama on television; a panorama mode in every camera
  app, Apple's included ("Pano").
- **GitHub and loader.** `panorama` is an organisation;
  `panorama-browser` is free. `panorama.pages.dev` has a site. 7,450
  repositories, led by photo viewers.
- **Siri.** The best of the five: Siri in any of the eight Latin-script
  languages spells it the way the tile does.
- **The icon.** Fair: the dial's ring is the full circle a panorama shows.
- **Tile or project.** Project only. Under a tile it reads as a photo or
  360° viewer, and as a project name it is hard to search for.

### 4. Surf

- **Meaning.** Riding waves; and since the early 1990s, moving from page
  to page on the web. In English, channel surfing is also flicking through
  TV channels.
- **Why everyone knows it.** It is the browsing word itself in all twelve:
  German "im Internet surfen", Turkish "internette sörf", French "surfer
  sur le web", Spanish "surfear", Italian "surfare", Portuguese "surfar na
  internet", Dutch "surfen", Russian "интернет-сёрфинг", Japanese
  ネットサーフィン, Korean 웹서핑, and Chinese 网上冲浪 ("surfing online", a
  translation, not a loan).
  Each language's own Wiktionary lists the web sense beside the sport in
  German (surfen), Dutch (surfen), Russian (сёрфинг) and Chinese (衝浪,
  "to browse online").
- **How it is said.** Close to "surf" or "sörf" everywhere; Turkish spells
  it sörf, Brazilian Portuguese surfe, Russian сёрф.
- **Nothing unfortunate found.** It sounds a little 1990s.
- **Clashes.** The worst of the five: **surf** is already a web browser,
  suckless.org's minimal WebKit browser for Linux (MIT licence, in the
  usual Linux distributions). Also http-rs's *surf*, a Rust HTTP client
  with 1,504 stars; Surfshark, a VPN with a TV app; Unilever's Surf, a
  washing powder; in the Netherlands, SURF is the national IT cooperative
  for education and research. Apple TV store (US): ten results, among them
  *World Surf League*; iPhone and iPad: surf reports and games, and 70
  titles in the other ten stores.
- **GitHub and loader.** `surf` is an organisation, and so is
  `surf-browser`, made in May 2026 with nothing public in it.
  `surf.pages.dev` and `surf-browser.pages.dev` have no site. 58,410
  repositories have the letters in their name.
- **Siri.** A dictionary word in English; a Turkish TV writes *sörf*.
- **The icon.** Weak: waves, not bearings.
- **Tile or project.** The tile, if anything. As a project name, "surf
  browser" finds suckless's first.

### 5. Gulliver

- **Meaning.** Lemuel Gulliver, Jonathan Swift's traveller (1726), a giant
  among the tiny people of Lilliput and a tiny man among the giants of
  Brobdingnag.
- **Why everyone knows it.** *Gulliver's Travels* is children's reading in
  all twelve: Gulliver in the Latin-script languages but Turkish (Güliver),
  Гулливер, ガリバー, 걸리버, 格列佛. A name from a book, not a word, so
  Wiktionary has little. Japanese Wiktionary gives the hero, and
  figuratively "an overwhelmingly large presence in a field".
- **Second meaning.** A web page made for a hand, shown on a wall: the
  small made large.
- **Nothing unfortunate found.**
- **Clashes.** In Japan ガリバー (Gulliver) is IDOM's used-car chain, about
  420 shops; to many Japanese it means used cars first. Google Chrome
  Labs' *gulliver*, a directory of progressive web apps, archived (550
  stars), sits in the browser world. Apple TV store (US): none. iPhone and
  iPad: *Gulliver Family*, *Gulliver Market*, *Gulliver Sanntid* and
  *Gulliver's Travels!*; ten titles across the twelve stores.
- **GitHub and loader.** `gulliver` is a user; `gulliver-browser` is
  free. `gulliver.pages.dev` has a site. 536 repositories.
- **Siri.** A name every Siri language knows, spelt its own way.
- **The icon.** Good: a ship's surgeon on four voyages.
- **Tile or project.** Project only: under a tile it reads as a children's
  game.

## Worth a look

Ten more passed the first cut. Their rows are in `names.tsv`.

- **Picnic.** An outing to sit down and enjoy: piknik, Picknick,
  pique-nique, pícnic, piquenique, picknick, пикник, ピクニック, 피크닉 (Chinese
  野餐). Warm and everyday in Turkish. But in IT slang PICNIC is "problem
  in chair, not in computer", and Picnic is a grocery-delivery service
  with an app in the Netherlands, Germany and France (*Picnic:
  Supermarket & Recipes* came up in most store searches). The Turkish and
  Russian dictionaries add a stout, jolly kind of person, the "pyknic"
  build. `picnic-browser` is free.
- **Bazaar.** The market you wander through: bazar in French, Spanish,
  Italian, Portuguese and Russian (базар), Basar in German, バザー in
  Japanese. Open-source readers know "The Cathedral and the Bazaar". But
  GNU Bazaar is a version control system, French "bazar" also means a mess,
  and Turkish says "pazar", which is also Sunday. Russian *базар* is also
  a racket of shouting. Harper's Bazaar is in every store; `bazaar` is a
  GitHub organisation, `bazaar-browser` is free.
- **Promenade.** A stroll to look and be seen: the same word in English,
  German, French and Dutch, променад in Russian. Spanish, Italian,
  Portuguese, Japanese, Korean and Chinese use their own words. French
  Wiktionary has a fitting sense, a route travelled in the imagination,
  and a grim one, a prison's exercise yard. *Promenade: Daily Planner* is in
  the stores; `promenade-browser` is free.
- **Vitrine.** A shop window: browsing as window-shopping (Turkish "vitrin
  gezmek", French "lèche-vitrine"). The same word in German, French, Dutch
  and Portuguese, close in Turkish, Spanish, Italian and Russian; Japanese,
  Korean and Chinese use their own. *Vitrine: collect & share lists* is in
  every store, and 8,800 GitHub repositories use the word, which is
  Brazilian Portuguese for a shop window.
- **Balcony.** Watching the street from above: Balkon in Turkish, German,
  Dutch and Russian. Brazilian Portuguese says varanda or sacada, and
  "balcão" is a counter. German *Balkon* and French *balcon* are also
  slang for a woman's bust (both languages' Wiktionaries). *Balcony: Stay
  Safe & Informed* is in every store; `balcony-browser` is free.
- **Terrace.** A café terrace to watch people pass: teras, Terrasse,
  terrasse, terraza, terrazza, terraço, terras, терраса, テラス, 테라스. The
  spellings split, and in English the terraces are also where football
  fans stand: the stores have *Terrace: Football Fans* and a cannabis
  shop. `terrace` is a GitHub organisation.
- **Canoe.** A small boat you paddle yourself: kano, Kanu, canoë, canoa,
  каноэ, カヌー, 카누. The spelling splits five ways, English says ka-NOO, and
  Kano is a coding kit for children. In Dutch a *kano* is also an
  almond-paste pastry. The store titles are paddling games;
  `canoe-browser` is free.
- **Pilot.** Steering from your seat: pilot, Pilot, pilote, piloto,
  pilota, piloot, пилот, パイロット, 파일럿. Microsoft's and GitHub's Copilot
  make it read as an AI product, and the most-starred repositories with
  the word are AI agents (*gpt-pilot*, 33,630 stars). Pilot is also a pen
  maker and a TV pilot; the Apple TV store has eleven results, flight
  games and *Sporty's Pilot Training* among them.
- **Sindbad.** The sailor of the Thousand and One Nights tells his seven
  voyages to a porter who never left home: travel from a seat. Known in
  all twelve, but spelt Sindbad, Sinbad or Simbad. The stores have shops
  and services of that name; `sindbad-browser` is free.
- **Mercator.** The map maker whose projection most web maps use (Web
  Mercator). A name from the school atlas, not a warm word. Stiftung
  Mercator, a German foundation, is in the stores; `mercator-browser` is
  free.

## Dropped

Every word with its reason is in
[`raw-list.tsv`](2026-12-03-name-round6-familiar-words/raw-list.tsv). Grouped
by what stopped them:

- **A browser already has the name.** Atlas (ChatGPT Atlas, OpenAI's
  browser, 2025), Comet (Perplexity's browser, 2025), Orion (Kagi's WebKit
  browser for Apple platforms), Zen (Zen Browser), Aloha (Aloha Browser),
  Navigator (Netscape), Explorer (Internet Explorer), Camino (Mozilla's old
  Mac browser), Mosaic (NCSA Mosaic), Odyssey (Odyssey Web Browser, for
  MorphOS), Voyager (an Amiga browser), NetSurf, Wave (Wave Browser, known
  as unwanted software), Sputnik (a Russian browser and search engine from
  Rostelecom), Luna (Lunascape), Aurora (Firefox's former channel), Caravel
  (an iOS browser).
- **An Apple name is in the way.** Compass (Apple ships an app called
  Compass; with this icon the pair would be Apple's), Radar (Apple's bug
  tracker), Piri Reis ("Piri" is one letter from Siri, and Siri could hear
  one for the other).
- **A well-known product has it.** Tour (one vowel from Tor, and Turkish
  "tur" sounds like it), Kayak (KAYAK, the travel search; in Turkish
  "kayak" is skiing), Marco Polo (the video messaging app), Magellan (GPS
  devices, and a 1990s search engine), Ulysses (the writing app), Nemo and
  Nautilus (Linux file managers), Argonaut (Argo CD), Aladdin (BlackRock's
  platform), Nomad (a maker of Apple accessories; HashiCorp Nomad), Quest
  (Meta Quest), Pioneer (the TV and audio brand), Discovery (the channel),
  Portal (Facebook's TV device; Valve's game), Horizon (Meta Horizon OS),
  Vista (Windows Vista), Metro (Windows' design language), Zeppelin (Zeplin,
  the design tool), Tandem (the language-exchange app), Piazza (the student
  forum), Agora (Agora.io), Periscope (Twitter's), Polaris (Shopify's design
  system), Popcorn (Popcorn Time), Boomerang (a cartoon channel's app),
  Origami (Facebook's prototyping tool), Gazebo (the robot simulator),
  Harbour (Harbor, the container registry), Lido (Lido DAO), Globe (the
  generic internet sign; Globus, a research data service), Savanna (GNU
  Savannah), Expedition (reads as Expedia), Cruise (GM's robotaxi
  venture), Rocket (Rocket.Chat), Fiesta (Ford), Belvedere (the vodka),
  Trekking (Star Trek, Trek bikes), Globetrotter (the Harlem Globetrotters),
  Tintin (the author's estate guards the character).
- **A meaning goes wrong in one of the twelve.** Trip (Turkish "trip
  atmak", to sulk), Pavilion (Turkish "pavyon", a hostess club), Plaza (in
  Turkish, an office tower), Limousine ("limo" is mud in Spanish and
  Italian), Tourist (Mexican Spanish "la turista", traveller's diarrhoea),
  Buoy (Turkish "boya" is paint), Sextant and Cockpit (their English first
  syllables), Atlantis (it sank), Eldorado (never found), Jungle (getting
  lost), Vagabond (a tramp), Futon (bedding, in Japanese), Sherpa (the name
  of a people).
- **The spelling splits across the twelve.** Captain, Yacht, Ferry,
  Balloon, Wagon, Anchor, Ptolemy, Pyjama, Chaise longue, Boulevard,
  Rickshaw, Camping.
- **Known in only some of the twelve.** Voyage,
  Excursion, Journey, Funicular, Catamaran, Telescope, Meridian, Astrolabe,
  Wanderlust, Flâneur, Patio, Raft, Ranger, Pathfinder, Oasis (Turkish
  says "vaha"), Sampan, Ibn Battuta, Zheng He, Evliya Çelebi, Kâtip Çelebi
  (his atlas Cihannüma, "the world-shower", is round 5's kind of word), Nils
  Holgersson, Phileas Fogg, Vasco da Gama (three words), Columbus (and the
  colonial history).
- **It says nothing about looking around.** Siesta, Weekend, Holiday,
  Hotel, Hobby, Karaoke, Matinee, Hamam, Taxi, Tram, Shuttle, Sedan,
  Scooter, Jeep, Submarine, Ark, Rally, Autostop, Pilgrimage, Riviera,
  Sahara, Serengeti (also next door to Safari in theme), Port, Marina, Map,
  Sonar, Turne, Typhoon, Robinson, Scout, Amundsen, Navi (also AMD's
  chips and the esports team), Pointer (needs the hunting dog explained),
  Cafe (an "internet café" fits, but the word cannot be searched for).
- **Earlier rounds.** Sofa, Divan, Canapé, Ottoman, Pouf, Hammock, Veranda,
  Kiosk, Lounge, Lantern (Fener), Lighthouse and Zap; and the seed Paseo.

## Question 1: translate "Browser" under the tile?

Recommended: **translate it**, with the word Apple itself uses for a web
browser in each language. Runner-up: "Browser" in every language.

- **Apple translates the apps it names with a common word, and keeps
  names as they are.** On this Mac (macOS 27) Photos is Fotoğraflar,
  Fotos, Photos, Fotos, Foto, Fotos, Foto's, Фото, 写真, 사진 and 照片; TV and
  Safari stay as they are. tvOS 27.2's own Settings is Ayarlar,
  Einstellungen, Réglages, Ajustes, Impostazioni, Ajustes, Instellingen,
  Настройки, 設定, 설정 and 设置. Where a language has taken the English
  word, Apple keeps it: tvOS's Fitness stays Fitness in Turkish, German,
  French, Spanish, Italian and Portuguese, and macOS's Games stays Games in
  Italian, Dutch and Korean. (Read from the apps' own name tables on this Mac and in the tvOS
  27.2 simulator runtime.)
- **What each language calls a browser.** Apple's own label for "Default
  web browser" in macOS 27's Desktop & Dock settings, and the short form
  for the tile:

  | Language | Apple's label | Under the tile |
  | --- | --- | --- |
  | English | Default web browser | Browser |
  | Turkish | Saptanmış web tarayıcı | Tarayıcı |
  | German | Standard-Webbrowser | Browser |
  | French | Navigateur web par défaut | Navigateur |
  | Spanish | Navegador web por omisión | Navegador |
  | Italian | Browser web di default | Browser |
  | Portuguese (Brazil) | Navegador padrão | Navegador |
  | Dutch | Standaardwebbrowser | Browser |
  | Russian | Веб‑браузер по умолчанию | Браузер |
  | Japanese | デフォルトのウェブブラウザ | ブラウザ |
  | Korean | 기본 웹 브라우저 | 브라우저 |
  | Chinese (Simplified) | 默认网页浏览器 | 浏览器 |

  So the tile says "Browser" in English, German, Italian and Dutch, a
  transliteration of it in Russian, Japanese and Korean, and the
  language's own word in Turkish, French, Spanish, Portuguese and Chinese.
  French, Spanish, Portuguese and Turkish speakers do not call it a browser
  at all. In French, Spanish and Portuguese the word is the sailor's:
  their own Wiktionaries give *navigateur* and *navegador* first as a
  seafarer or navigator, then as the program. Next to a compass icon, the
  tile in those languages reads as "navigator".
- **It fits.** The longest, Navigateur, has 10 letters; tvOS already shows
  Einstellungen (13) and Impostazioni (12) under its Settings tile.
- **Siri** opens an app when you say its name (Apple's examples: "Open
  Peacock", "Go to Photos"), and it listens in the TV's language. A French
  TV is more likely to match "Navigateur" than an English word said by a
  French speaker. Not tried (device checklist 34).
- **GNOME Web**, the frame's model, keeps "Web" in eight of these languages
  and translates it in Russian (Веб-браузер), Korean (웹) and Chinese
  (浏览器), per its translation files on 2026-12-03.
- **One trap.** In Turkish "tarayıcı" is also a scanner, and Turkish
  Wiktionary gives that sense first; Apple's Turkish names Printers &
  Scanners "Yazıcılar ve Tarayıcılar". A TV has no scanner to confuse it
  with.
- **Cost.** The app's display name gets one entry per language, and the
  "Web Browser" row in each glossary under `l10n/glossary/` ("the app's
  name: never translated") changes. The project's name stays one word in
  every language.

The runner-up, "Browser" everywhere, gives one word for everyone to say,
as GNOME does in most of these languages. Either way the bare word can
only be a tile, not a store name: the US Apple TV store already lists
*Browser: Web Search via Google*. It reads as a foreign word in
French, Spanish, Portuguese and Turkish, and Siri in those languages has to
hear an English word.

## Question 2: a plain name if no word wins

Apple's [trademark guidelines](https://www.apple.com/legal/intellectual-property/guidelinesfor3rdparties.html)
(read 2026-12-03): an Apple mark may appear only in a referential phrase
such as "for", outside the product name and less prominent than it; "Do
not make up names that contain Apple trademarks"; and no "identical or
virtually identical Apple trademark as a second level domain name", with
"imac-apple.com" and "ipodmart.com" given as wrong. So the repository and
the loader's address carry neither "tvos" nor "appletv". "For Apple TV"
goes in the repository's description and the README's first line:
"Living Room Browser, a web browser for Apple TV."

It must not be confused with **tvOSBrowser** (two GitHub projects, 1,223
and 472 stars, both a tvOS web browser on the private API) or with
**TV-Browser** (the open-source TV guide, with its Android app on GitHub).
So no "TV" next to "Browser".

Recommended: **Living Room Browser**. Under the tile all three show
"Browser".

1. **Living Room Browser**: `livingroom-browser`. The login is free, no
   GitHub repository has the name, `livingroom-browser.pages.dev` has no
   site, and no app title in the US or Turkish store has the phrase. The
   hyphenated `living-room-browser.pages.dev` is someone's site called
   "The Living Room", so the address drops the hyphen. It says where the
   browser is used, in words anyone can say. Its cost is length: 18
   letters.
2. **Couch Browser**: `couch-browser`. The login is free, there is no
   `pages.dev` site and no store title. Two small GitHub repositories have
   the name, with no description. Short; to a developer "couch" means
   CouchDB first, and round 1 found Couch: Universal TV Remote and Couch –
   Read Later in the store.
3. **Ten-Foot Browser**: `tenfoot-browser`. The login is free and there is
   no `pages.dev` site (checked again today). Round 1's Tenfoot as a plain
   description: the trade's word for a screen read from the sofa. A
   developer gets it; a friend told about it may not.

The loader would sit at `<name>.pages.dev`, or at `<name>.github.io` from
an organisation of that name; which one is still the roadmap's open
question about the loader.

Not these:

- **Sofa Browser.** An open-source "Sofa" TV browser already exists for
  Android TV and Google TV (88 stars, updated 2026-11-23: "a Free and Open
  Source private web browser for Android TV and Google TV, built to be used
  with a remote"), with ports to Linux and to Samsung's Tizen. This also
  weighs on round 1's Sofa and round 2's Sofanaut.
- **Big Screen Browser.** KDE's Plasma Bigscreen is a TV interface, and
  Bigscreen is a VR company.
- **Leanback Browser.** Leanback is Android TV's UI library.
- **Remote Browser.** The name of a class of security products (remote
  browser isolation).

## Too close

This round does not rank or check near-spellings of Safari: **Sofari,
Safar, Safary, Safiri, Sefari, Savari** and the like. Apple's trademark
guidelines bar "a variation, phonetic equivalent, foreign language
equivalent" of its marks, and this is a browser on Apple's own platform.
The Closest, glass icon is near Safari's on purpose; a Safari-like name
beside it would make the pair look intended, so with this icon the name
has to stand on its own. **Sefer**, a seed from earlier, belongs here too: it
is the Turkish form of Arabic *safar*, "journey", the word Safari comes
from.

## After the owner picks

The steps of [round 1's note](2026-11-21-name-and-icon.md#after-the-owner-picks)
stand, with two changes if the tile says "Browser":

1. `APP_DISPLAY_NAME` in `Config/App.xcconfig` becomes "Browser", with
   one display name per language (Question 1), and the "Web Browser" row
   in each `l10n/glossary/` file changes to match.
2. The project's name goes into the README's first line ("Caravan, a web
   browser for Apple TV"), the repository's name and description, and the
   loader's address. The rename comes before the translations ship, as
   the roadmap already says.

## Not checked

- The readings in twelve languages come from Wiktionary (English and each
  language's own) and the agent's own knowledge, not from people who speak
  them. The pronunciations are the agent's. Korean and Chinese Wiktionary
  had no entry for most of the forms, so those readings rest on the agent
  most, and need a native speaker most.
- A formal trademark search (USPTO, EUIPO, TÜRKPATENT and the offices of
  the other countries). The marks named here are what a web search showed.
- Domains such as `.com` and `.app`.
- Siri on the TV with any of these words (device checklist 34). Siri on
  Apple TV is offered only in some countries and languages; whether it
  takes Turkish on the owner's TV was not looked at.
- Whether a free GitHub login can be had: GitHub can hold names back. "No
  site" on `pages.dev` does not prove the project name is free.
- The App Store's own name check, which runs only when a name is reserved.
