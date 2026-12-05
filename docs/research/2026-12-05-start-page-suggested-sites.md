# Suggested sites for an empty start page

Date: 2026-12-05. Research only: nothing was built or run in a simulator.
Owner's request (2026-12-05): a new profile has no favourites, so its start
page is empty. Show a shelf of well-known sites worth opening on a TV, and
one line on how to add a favourite. Weight the sites that have no Apple TV
app, since that is where a browser earns its place. YouTube goes in.

The App Store figures come from `tvos_apps.py` in
[`2026-12-05-start-page-suggested-sites/`](2026-12-05-start-page-suggested-sites/),
with its output beside it (`tvos-apps-<storefront>.json`; the two `-fix`
files rerun ESPN, RainViewer and ARD Mediathek with corrected seller names,
and RainViewer still matched nothing, so it left the list).

## Summary

The owner's decisions of 2026-12-06 and the simulator results are at the
end; where they differ from the proposal below, they stand.

- **Pick:** a "Suggested Sites" shelf of 12 sites, drawn in Favorites'
  place while the profile has fewer than six favourites, with a hint line
  and a Hide action. Its tiles show the monogram, and a site's cached icon
  only after you have visited that site. The app contacts no suggested site
  until you open one.
- **Eight of the twelve have no Apple TV app** (checked on the App Store,
  2026-12-05): Google Photos, Wikipedia, the Internet Archive, Radio Garden,
  Windy, TikTok, Lichess and Google Arts & Culture.
- **A finding first:** the code does not give a new profile an empty start
  page. `LibraryStore` writes ten starter favourites inherited from Webby
  into every new profile's suite (`starterFavorites`: Google, YouTube,
  Wikipedia, Reddit, Hacker News, GitHub, BBC News, The Verge, Apple,
  weather.com), and the start page and Top Shelf then fetch those ten sites'
  icons from the sites themselves (`FaviconView` with `allowsNetwork` true
  in a normal tab, `TopShelfPublisher.siteIcon`). So a fresh profile
  contacts ten sites before you open anything. The owner sees an empty page;
  which case that is (a profile whose starters were removed, a restored or
  synced profile, or Guest, which keeps no bookmarks) is an open question
  below. The proposal replaces the seeding.

## How a site was judged

1. **Apple TV app.** Apple's Search API finds the site's apps by seller in
   one storefront. Each app's App Store page then gives its devices
   (`availableOnDevice`, "Apple TV, iPhone, iPad") and its "Requires tvOS"
   line. The Search and Lookup APIs do not answer this: their
   `appletvScreenshotUrls` came back empty for YouTube, Netflix and Twitch,
   which all run on Apple TV. Storefronts: US for every site, GB, DE and JP
   for the regional ones.
2. **Does it work in this browser?** tvOS WebKit has no Media Source
   ([`engine.md`](../engine.md#video): `MediaSource`, `ManagedMediaSource`
   and `WebKitMediaSource` are undefined on the TV). A player that needs it
   (hls.js, dash.js, Shaka) cannot play in the page. Two ways remain:
   - The page plays HLS or an MP4 itself. WebKit on tvOS plays both inline
     (`canPlayType` answers "maybe" for HLS, "probably" for MP4). Players
     built to run on iPhones before iOS 17.1, which had no Media Source,
     fall back to this; Amazon's IVS player, Twitch's, documents native HLS
     on iOS ([AWS](https://docs.aws.amazon.com/ivs/latest/LowLatencyUserGuide/web-issues.html)).
   - The stream capture catches the `.m3u8` or `.mp4` the page fetched and
     the native player plays it (`StreamCapture`). DRM streams (Netflix,
     Disney+, Prime Video, Spotify's web player) fail both ways.
   - YouTube plays from its mobile site at 360p. A YouTube embed and a Vimeo
     embed both played on the Apple TV in the `/embeds` test
     ([`test-pages.md`](../test-pages.md), row 4a), so a site that embeds
     YouTube (Khan Academy, explore.org's cams) should get the same embed;
     each is on the check list.
   - Marks: **works** (measured here), **likely** (the reason is given),
     **check** (needs a simulator or the TV before it ships), **no**.
3. **Sign-in.** The browser asks for a field's value in its own prompt;
   tvOS can offer a saved login from the iPhone, and the phone remote's
   keyboard types into it. Web passkeys are unavailable on tvOS, and a
   field inside a frame from another origin cannot be filled
   ([`privacy.md`](../privacy.md#sign-in-prompts-and-autofill)).
4. **Region.** Where a service says it is limited, or is known to be
   blocked.

## Candidates by category

App column: "TV" means the App Store page lists Apple TV, "none" means it
does not (US storefront unless named). Sources: the JSON files.

### Video

| Site | Apple TV app | In this browser | Sign-in | Region |
| --- | --- | --- | --- | --- |
| YouTube | TV (tvOS 13+) | Works: mobile site, 360p, native player ([`engine.md`](../engine.md#video)) | Optional; Google sign-in, see Google Photos | Global except mainland China |
| Internet Archive (archive.org films) | none (its apps are Wayback Machine and Donate Books) | Likely: its player plays H.264/AAC MP4 files ([help.archive.org](https://help.archive.org/help/movies-and-videos-a-basic-guide/)) | No | Global |
| Twitch | TV (tvOS 10+) | Check: IVS player without Media Source; native HLS on iPhone suggests yes | Optional | Global |
| Kick | TV (tvOS 26+) | Check: also IVS | Optional | Global |
| Vimeo | TV (tvOS 18+) | Likely: its embed played on the TV (row 4a) | Optional | Global |
| Dailymotion | TV (tvOS 18+) | Check | Optional | Global |
| TED | TV (tvOS 11+) | Check; talks are on YouTube too | No | Global |
| Nebula | TV (tvOS 18+) | Check | Subscription | Global |
| Pluto TV, Tubi | TV (17+, 18+) | Check; the apps are the better way | No | US and some others |
| Rumble | TV (tvOS 16+) | Check | Optional | Global |
| bilibili | none (iPhone only) | Check: its desktop player wants Media Source; the iPhone agent may help | Optional | China and global sites |
| Niconico | none (JP storefront) | Check: HLS | Often needed | Japan |
| Netflix, Disney+, Prime Video | TV | No: DRM | Yes | Leave out |

### Social video

| Site | Apple TV app | In this browser | Sign-in | Region |
| --- | --- | --- | --- | --- |
| TikTok | none | Check: clips are MP4; sign-in prompts and app nags | Optional, nags | Not in some countries (India) |
| Reddit | none | Check: its videos are HLS | Optional | Blocked in mainland China |
| Instagram | TV (tvOS 26+, new) | Check; the app exists | Yes | Global |
| Facebook | TV (tvOS 13+) | Check | Yes | Global |
| X | TV (tvOS 10+) | Check | Yes for most | Global |

### Photos and art

| Site | Apple TV app | In this browser | Sign-in | Region |
| --- | --- | --- | --- | --- |
| Google Photos | none | Check: the site supports Safari; Google may refuse to sign in an embedded browser (below) | Yes, Google account | Global except mainland China |
| Google Arts & Culture | none | Likely: images and deep zoom; check the zoom on the TV | No | Global |
| Flickr | TV (tvOS 9+) | Likely | Optional | Global |
| Amazon Photos | none (its own listing is iPhone and iPad) | Check | Yes | Where Amazon sells Prime |
| OneDrive | none | Check | Yes | Global |

Apple TV's own Photos app shows iCloud Photos, so Google Photos is the gap
for anyone whose pictures are in Google's cloud.

### Music and radio

| Site | Apple TV app | In this browser | Sign-in | Region |
| --- | --- | --- | --- | --- |
| Radio Garden | none | Likely: radio stations stream MP3 or AAC, which an audio element plays; check, and check the globe with smart focus | No | Global |
| TuneIn | none (iPhone, iPad, Watch only) | Check | Optional | Global |
| SoundCloud | none | Check: HLS audio | Optional | Global |
| Bandcamp | none | Likely: MP3 in an audio element | No | Global |
| Mixcloud | TV (tvOS 9+) | Check | Optional | Global |
| Spotify, Deezer | TV | No: DRM in the web player | Yes | Leave out |
| YouTube Music | none of its own (music is in the YouTube app) | Check: probably wants Media Source | Optional | Global |

### Live, webcams, maps and weather

| Site | Apple TV app | In this browser | Sign-in | Region |
| --- | --- | --- | --- | --- |
| Windy | none | Likely: WebGL maps; check frame rate and memory on the TV | No | Global |
| Flightradar24 | none | Likely: map; the free web version ends idle sessions | Optional | Global |
| EarthCam | none | Check: HLS cams | No | Global |
| explore.org | TV (tvOS 18+) | Check: its cams look like YouTube embeds, which played on the TV | No | Global |
| Google Earth | none | Check: WebAssembly and WebGL, heavy; TV memory | Optional | Global except mainland China |
| Google Maps | none | Check: works with the pointer, little use from a couch | Optional | Global |
| The Weather Channel, AccuWeather | TV | Likely | No | Global |

tvOS has no Weather app: Apple's Apple TV User Guide has sections for TV,
FaceTime, Music, Sing, Fitness, Photos, Arcade and Podcasts, and none for
Weather ([support.apple.com](https://support.apple.com/guide/tv/toc),
read 2026-12-05). Windy fills that gap and shows animated wind, rain and
webcams on a large screen.

### Sports

| Site | Apple TV app | In this browser | Sign-in | Region |
| --- | --- | --- | --- | --- |
| FlashScore | none | Likely: live scores; ads, which the blocker trims | No | Global |
| Sofascore | none | Likely | No | Global |
| FotMob | none | Likely | No | Global |
| ESPN | TV | Check; video needs a subscription | For video | US |
| F1 live timing | F1 TV app: TV | Check; the timing needs an F1 TV subscription | Yes | Global |

### News

| Site | Apple TV app | In this browser | Sign-in | Region |
| --- | --- | --- | --- | --- |
| Google News | none | Works as text; Reader helps | No | Global; picks the edition itself |
| BBC News | none (GB storefront: iPhone, iPad) | Likely as text | No | Global |
| BBC iPlayer | TV (GB) | Check; UK only and a TV licence | Yes | UK |
| CNN, Al Jazeera English, DW, France 24, Euronews, NHK World | TV (all six) | Check; their live streams are HLS | No | Global |
| ARD Mediathek, ZDF, Arte | TV (DE storefront) | Check | No | Germany, Arte also France |

### Knowledge, games and the rest

| Site | Apple TV app | In this browser | Sign-in | Region |
| --- | --- | --- | --- | --- |
| Wikipedia | none | Works: text, Reader, and a language subdomain per TV language | No | Blocked in mainland China |
| Khan Academy | none | Likely: its lesson videos are hosted on YouTube; check | Optional | Global, several languages |
| NASA | TV (tvOS 17.6+) | Check | No | Global |
| Lichess (lichess.org/tv) | none | Likely: a live board over a WebSocket, no video | No | Global |
| Chess.com | none | Check; its TV page is a Twitch stream | Optional | Global |
| Home Assistant | none | Works for a dashboard, but it lives at your own address, so it cannot be a fixed tile | Yes | Leave out |

### Google sign-in

Google blocks its OAuth sign-in in embedded web views, WKWebView included
([Google, 2021](https://developers.googleblog.com/upcoming-security-changes-to-googles-oauth-20-authorization-endpoint-in-embedded-webviews/)).
Signing in to Google Photos goes through accounts.google.com in the page,
which is not the OAuth flow for another app, and every iOS browser is a
WKWebView with Google sign-in working. Whether Google lets this browser
in, with the Desktop agent or the iPhone agent, and whether its
second-step prompt on the phone then works, is the first thing to check
on the TV. If Google refuses, Google Photos leaves the list.

## What others do

Collected 2026-12-05; sources after each line.

- **Safari.** No Apple page lists its default Favorites. A 2019 first-run
  capture lists Apple, Bing, Yahoo, Google, Wikipedia, Facebook, Twitter,
  LinkedIn, Weather, Yelp and TripAdvisor, and found Safari fetching each
  favicon from the site on the first run
  ([thread](https://threadreaderapp.com/thread/1166462700794388481)).
  Safari 26's start page has Favorites, Privacy Report, Reading List,
  Recently Closed, iCloud Tabs, Suggestions and a background
  ([Apple](https://support.apple.com/en-ie/guide/safari/customise-a-start-page-ibrw01514823/26.0/mac/26)).
  A new Safari profile can start with an empty Favorites folder
  ([Apple](https://support.apple.com/guide/safari/ibrwf3a9e7d6/mac)).
  Nothing found for visionOS.
- **Firefox desktop.** Four default shortcuts, by region, from Remote
  Settings (`top-sites`), with a built-in fallback in
  `browser/extensions/newtab/lib/DefaultSites.sys.mjs` (commit 362530a2,
  2025-03-17): Wikipedia, YouTube, Reddit, and one regional slot (AP News
  in the US, BBC in GB, Tagesschau in DE, Le Monde in FR, NDTV in IN;
  addons.mozilla.org elsewhere); six Chinese sites in CN. The same commit
  dropped Facebook and Twitter. **Firefox ships the icons for these tiles
  inside the browser** (`tippytop/` images), so they cost no request.
  Sponsored shortcuts are on by default.
  ([source](https://github.com/mozilla-firefox/firefox/blob/main/browser/extensions/newtab/lib/DefaultSites.sys.mjs),
  [records](https://firefox.settings.services.mozilla.com/v1/buckets/main/collections/top-sites/records))
- **Chrome.** Desktop shows only the Web Store tile before history. Android
  and iOS get a per-country "popular sites" list from gstatic.com (US
  today: Facebook, YouTube, Amazon, Wikipedia, ESPN, Yahoo, eBay,
  Instagram) and download each icon from the site, a fetch its own
  annotation says cannot be turned off
  ([popular sites](https://chromium.googlesource.com/chromium/src/+/main/components/ntp_tiles/popular_sites_impl.cc),
  [icons](https://chromium.googlesource.com/chromium/src/+/main/components/ntp_tiles/icon_cacher_impl.cc)).
- **Firefox for Fire TV** (archived). Ten bundled tiles, images in the app:
  YouTube, Google video search, IMDb, Rotten Tomatoes, Metacritic,
  Fandango, Hollywood Reporter, Flickr, Instagram, Pinterest
  ([`bundled_tiles.json`](https://github.com/mozilla-mobile/firefox-tv/blob/master/app/src/main/assets/bundled/bundled_tiles.json)).
- **TV Bro** (Android TV). Opens its developer's hosted home page; its
  page script lists Wikipedia, Reddit, a radio site, Instagram, IMDb,
  eBay, a web-games site and BBC News, shown only outside the app; inside,
  empty slots show "+"
  ([`index.js`](https://github.com/truefedex/tv-bro/blob/master/app/src/main/assets/pages/home/index.js)).
- **Smart-TV browsers.** LG's manuals describe Recommended Sites that can
  be switched off and vary by country, without a list
  ([LG](https://www.lg.com/lk/support/product-help/CT30012353-1437135223372)).
  Samsung's "Featured" tab gave Google, YouTube and Facebook in a 2022
  review ([Digital Trends](https://www.digitaltrends.com/home-theater/what-is-the-samsung-smart-tv-web-browser/)).
  No primary source for Silk on Fire TV or Edge on Xbox. The 2026-11-08
  comparison found HiBrowser's "home page of popular sites" and Vewd's
  favourites home ([`2026-11-08-comparison.md`](2026-11-08-comparison.md)).
- **tvOS browsers we track** ([`SOURCES.md`](../SOURCES.md)). Webby seeds
  the ten starter favourites this app still has. No App Store browser
  documents its defaults.
- **Paid tiles.** Vivaldi and Opera say their default speed dials earn
  partner revenue ([Vivaldi](https://vivaldi.com/blog/vivaldi-business-model/));
  Firefox sold "Directory Tiles" in 2014 and dropped them in 2015
  ([Computerworld](https://www.computerworld.com/article/3012198/web-browsers/mozilla-scraps-in-firefox-ads.html)).
  This list takes no money and names no partner.

Two lessons carry over. Firefox picks a short global core plus one regional
slot, and it never contacts a default site for that tile's icon. Safari's and
Chrome's first-run icon fetches drew criticism, and this app's starter
favourites do the same today.

## Answer to the owner: where else people watch video

Apart from YouTube, the big places, app or not:

- **Live streaming:** Twitch, then Kick. Both have Apple TV apps.
- **Social video:** TikTok, Instagram Reels, Facebook video, X and Reddit.
  TikTok and Reddit have no Apple TV app; Instagram got one in tvOS 26.
- **Other video hosts:** Vimeo, Dailymotion, Rumble; bilibili in China and
  Niconico in Japan, neither with an Apple TV app.
- **Free TV with ads:** Pluto TV and Tubi, both with apps.
- **Public broadcasters:** BBC iPlayer, ARD and ZDF, Arte, PBS, NHK. They
  all have apps; their sites add nothing on a TV.
- **Talks and learning:** TED and Nebula (apps), Khan Academy (no app).
- **Archives:** the Internet Archive's public-domain films, with no app.
- **Paid services** (Netflix, Disney+, Prime Video and the rest) all have
  apps, and their web players need DRM this browser cannot give.

For the browser, the useful ones are those with no Apple TV app that play
here: the Internet Archive, TikTok and Reddit (each to check), bilibili
and Niconico for their regions. Twitch, Vimeo and Dailymotion have apps,
so they sit in the runner-up list until a simulator shows they play.

## Recommendation

### The list

Twelve, two rows of six, in this order. "No app" means no Apple TV app on
the App Store, 2026-12-05.

| # | Site | Address | Category | Apple TV app | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | YouTube | `https://www.youtube.com` | Video | Yes | Works |
| 2 | Google Photos | `https://photos.google.com` | Photos | No | Check sign-in |
| 3 | Wikipedia | `https://<lang>.wikipedia.org` | Knowledge | No | Works |
| 4 | Internet Archive | `https://archive.org/details/movies` | Films | No | Likely |
| 5 | Radio Garden | `https://radio.garden` | Radio | No | Likely |
| 6 | Windy | `https://www.windy.com` | Weather maps | No | Likely |
| 7 | TikTok | `https://www.tiktok.com` | Social video | No | Check |
| 8 | Lichess TV | `https://lichess.org/tv` | Games | No | Likely |
| 9 | Google Arts & Culture | `https://artsandculture.google.com` | Art | No | Likely |
| 10 | Reddit | `https://www.reddit.com` | Social | No | Check |
| 11 | Flightradar24 | `https://www.flightradar24.com` | Live map | No | Likely |
| 12 | Khan Academy | `https://www.khanacademy.org` | Learning | No | Likely |

YouTube leads because the owner asked for it and because most people
looking at an empty start page want it. Rows two to twelve all lack an
Apple TV app. Any site that fails its check drops out, and the next
runner-up takes its place.

**Runners-up, in order:** Google News (no app; news as text), EarthCam (no
app; webcams), FlashScore or Sofascore (no app; live scores; pick one),
SoundCloud (no app), Google Earth (no app; heavy), TuneIn (no app),
Bandcamp (no app), Twitch, Vimeo, Dailymotion, TED, NASA, explore.org
(apps exist).

**Left out on purpose:** DRM services (they cannot play), sites that need
your own server (Home Assistant), sites whose apps do better (public
broadcasters), and anything that streams without the rights holder's
permission.

### Region and language

| Option | For | Against |
| --- | --- | --- |
| A. One global list, with language-aware addresses (pick) | No region table to keep; every site on it is global | Mainland China loses most of it (Google, YouTube, Wikipedia, Reddit are blocked) |
| B. Global core plus one regional slot, as Firefox does (runner-up) | A local news or broadcaster tile | A table to keep for every region; most broadcasters have apps, so the slot adds little on a TV |
| C. A list per language | Fits non-English households | Twelve lists to curate and check |

- **Pick A.** Wikipedia opens in the TV's language among the app's twelve
  (`de.wikipedia.org`; `pt` for Brazilian Portuguese, `zh` for Simplified
  Chinese). Google News and Khan Academy choose their language from the
  request, so their addresses stay as they are.
- **B later, if the owner wants mainland China covered**: a CN row of
  well-known sites (bilibili and others Firefox names) would be the one
  region table. It waits for the owner's decision.

## Design proposal

### The shelf as a whole

| Option | For | Against |
| --- | --- | --- |
| 1. A Suggested Sites shelf the app draws, never stored (pick) | Writes nothing; no icon requests; ends by itself; a list update reaches every profile | A new shelf and its rules |
| 2. A one-time chooser at a profile's first start page: tick the sites you want (runner-up) | You choose what becomes yours | A screen and its strings; DESIGN.md has "No tutorial screen" (owner, 2026-11-14) |
| 3. Seed favourites, as today | No new UI | Writes data you did not choose, syncs it and backs it up; fetches icons from every seeded site; a later list change cannot reach existing profiles |
| 4. A list from a server, as Chrome on phones does | Update without a release | A request at first launch; a server to run |

Pick 1, and remove `starterFavorites`, its `library.seeded` key and the
`-library.seeded YES` launch arguments in the UI tests with it, as one
change (a stored-format step per [`storage.md`](../storage.md#migrations):
existing starters stay as the profile's own favourites).

### When it shows

| Option | For | Against |
| --- | --- | --- |
| A. While the profile has no favourites | The owner's words; simplest | Adding one suggestion makes the other eleven vanish at once |
| B. Until you hide it | You decide | It stays forever for anyone who never hides it |
| C. While the profile has fewer than six favourites (one row), and until hidden (pick) | You can add several from it; it ends by itself once a row of favourites exists | One more number in the rule |

Pick C, runner-up A. A suggestion that is already a favourite is left out
of the shelf. Hide Suggested Sites keeps a per-profile flag (Guest: in
memory). The rule lives in `StartPageShelf` with its tests, beside the
existing shelf rules.

### Where it sits

Continue Watching, Favorites, **Suggested Sites**, Frequently Visited,
Save for Later, Recently Closed. With no favourites it stands where
Favorites would, so a new profile's focus starts on its first tile
(`start.first`), YouTube. Runner-up: last on the page, which would bury it
under Frequently Visited once you browse.

### Tiles, Select and held Select

- The site tile, six to a row (`SiteTile`), two rows at most: the shelf's
  limit is the Favorites' (12). The title is the site's name; the second
  line is its host, as on every tile, so you can see where it goes.
- **Select** opens the site in this tab, as a favourite does.
- **Held Select:** Add to Favorites (dimmed in Guest with "Guest keeps no
  bookmarks", as Share dims it), then Hide Suggested Sites. No Move or
  Remove: the list is the app's, and Hide covers "I don't want these".
- Added this way, the favourite appears in Favorites at once and leaves
  the suggestions.

### The hint line

Under the shelf title, in Caption 1, `secondary`:

> To add a favorite, open a site and choose Share > Add to Favorites.

The code adds a favourite from Share's row (`ShareMenu`, the toolbar's
Share), from Share… in a link's held menu, from Bookmarks' held menu
("Show on Start Page"), and from the phone's Library (Add the Page on the
TV, Make Favorite). The line names the first, the one a person finds
without the guide. It is built from the existing strings for "Share" and
"Add to Favorites" (`%1$@ > %2$@` inside the sentence), so it can never
name a menu that changed. Runner-up wording: "Open a site, then choose
Share > Add to Favorites to keep it here."

### Icons without a request

| Option | For | Against |
| --- | --- | --- |
| a. Monogram until you visit the site, then the icon the visit cached (pick) | No request before you open a site; real icons arrive on their own | Twelve letters on a fresh page |
| b. Monogram only (runner-up) | Simplest; no state | Never looks like the site |
| c. A category symbol (SF Symbols: play, photo, radio, wind…) | Says what each site is for | A second tile look; "one object, one cell" in DESIGN.md wants the monogram a site already gets |
| d. Fetch icons at first show (today's starter favourites, Safari 2019, Chrome on phones) | Real logos at once | Contacts twelve sites unasked |
| e. Bundle the logos, as Firefox does | Real logos, no request | Other companies' marks in the repo, against this task's rule |

Pick a: the shelf's `FaviconView` uses `allowsNetwork: false` in every
tab, so it shows `FaviconStore`'s cached icon or the monogram. A normal
tab's visit already caches the site's icon
([`privacy.md`](../privacy.md#requests-the-app-makes-itself), Site icons),
so a site you opened shows its icon next time. Suggestions never reach the
Top Shelf, which fetches icons for favourites. A test holds the shelf to
`allowsNetwork: false`; a UI test on the test server can count icon
requests on a fresh profile (it must be zero).

### The phone remote

- The screen list already shows the start page's shelves with their
  headers. The suggestion tiles get accessibility identifiers
  (`start.suggested.<host>`), so they list in a private tab too; the app
  sets them, not a page.
- Add to Favorites and Hide Suggested Sites become the tiles' custom
  accessibility actions, as Move Left and Move Right are, so the phone can
  run them.
- The phone's Library keeps showing only real favourites. Its empty
  Favorites page gets the same hint sentence. Runner-up: list the
  suggestions there with an Add button each; the phone has a keyboard and
  Add… already, so it adds little.

### Private tabs and Guest

- **Shown, under the same rule.** A Guest tab is a private tab, and Guest
  keeps no favourites, so without the shelf Guest's start page stays
  empty for good. The shelf names only the app's own list, nothing you
  visited, and private tabs never fetch icons.
- Select opens the site in the private tab. Add to Favorites is offered in
  a private tab of a normal profile (the private start page already shows
  Favorites) and dimmed in Guest.
- DESIGN.md's "a private tab has Favorites only" becomes "Favorites, and
  Suggested Sites under their rule".

### Twelve languages

- New strings: the shelf title, the hint sentence pattern, Hide Suggested
  Sites, and the tile's accessibility hint. Four keys, eleven translations,
  through `mise run l10n` as [`localization.md`](../localization.md#a-new-string)
  says.
- Site names stay as the sites write them. The host line needs no
  translation.
- The hint is one line at Caption 1 in English (about 70 characters in
  1760 pt). German and Russian will be longer; it may wrap to two lines,
  which the shelf allows.

### What it costs to keep

- The list is a constant in BrowserCore (`SuggestedSites`) with its
  categories and the date each entry was checked. Tests hold it to https
  addresses, unique hosts, twelve entries and the Wikipedia language map.
- Every six months, or before a release: run `tvos_apps.py` again (about
  ten minutes) to see whether a site gained an Apple TV app, and open each
  site once in the simulator. Expect about an hour each time.
- A site that gains an app stays if it still plays well here (YouTube
  has one); one that stops playing leaves for the next runner-up.

## Checks before building

In the simulator unless named:

1. What a new profile and Guest show today (the starter favourites,
   against the owner's empty page).
2. Google Photos: sign-in with both agents, the phone's second step, an
   album slideshow, a video.
3. TikTok and Reddit: a video plays (inline or native), and the sign-in
   prompts can be closed with the remote.
4. Internet Archive: a film plays in the native player.
5. Radio Garden: a station plays; smart focus reaches the station list.
6. Windy, Google Arts & Culture, Flightradar24: frame rate and memory, on
   the TV.
7. Lichess TV: the board updates; Khan Academy: a lesson video plays.
8. Runners-up before they move up: Twitch and Kick (IVS without Media
   Source), SoundCloud (HLS audio), EarthCam, Google Earth (on the TV).

## Results in the simulator (2026-12-06)

tvOS 27.2 simulator, a Debug build of this branch merged with main, a new
profile (`-WBProfile <id>`) and Guest (`-WBProfile guest`), driven with
`mise run wb` and `axe`, Desktop agent unless named. Nothing was signed in
and no account was made.

| Check | Result |
| --- | --- |
| A new profile's start page | Not empty: the ten starter favourites, with icons fetched from the sites |
| Guest's start page | The same ten favourites, in memory, under "Private Browsing" |
| Google sign-in, Desktop agent | The address page loads; a made-up address gets "Couldn't find this account", so Google evaluated it and did not refuse the browser. Twice. The password step was not reached: that needs a real account |
| Google sign-in, iPhone agent | Refused at once after the address: "Couldn't sign you in. This browser or app may not be secure" (`/v3/signin/rejected`) |
| TikTok | Explore loads with no sign-in wall; a video page plays inline (frames change); no pop-up blocked it |
| Reddit | Passes its own script check and loads; Google's one-tap sign-in box appeared and closed with a pointer click on its ×; a video post plays inline, muted |
| Internet Archive | A feature film plays in the page after a click on its play button. Holding Play/Pause logged "Play Video found no video on the page", and no Play Video offer appeared, so the native player did not open. A donation banner closes with its × |
| Radio Garden | The globe loads; Play starts a station: WebKit reported one audio session "Playing", live, for 30 s. The station panel's buttons work with the pointer; held Select over the globe drags it. Smart focus did not take over this page in the run, so the station list was reached with the pointer only |
| Lichess TV | A live game; the clocks ran between two screenshots |
| Khan Academy | A donation pop-up closes with its ×; the lesson video plays ("Page media playing") |
| Windy | Loads and animates the wind map |
| Google Arts & Culture | Loads; a newsletter banner with "No, thanks" |
| Flightradar24 | Loads with live aircraft; an ad-blocker notice in its side panel, closable |

**Google Photos.** Google does not refuse this browser with its default
Desktop agent at the address step, and refuses it with the iPhone agent.
How far a real sign-in gets (password, the phone's second step, Photos
itself) is untested; the owner can try it with his own account on the TV.
Photos stays on the shelf. Anyone who sets Request Websites As to iPhone
cannot sign in to Google here.

**Is the browser safe for a Google sign-in?** The address and password go
through the app's own prompt, which names the page's real origin and
writes the value only while that page is still on screen
([`privacy.md`](../privacy.md#sign-in-prompts-and-autofill)). The app
keeps neither. Google's own reason for refusing embedded browsers is that
an app could read what is typed; that holds for this app as for any
browser that is an app.

## The owner's decisions (2026-12-06)

- New profiles get eight favourites from the verified list in place of
  Webby's ten: YouTube, Google, Wikipedia, Internet Archive, Radio Garden,
  Windy, Flightradar24, Lichess TV. All eight passed. Existing profiles
  keep what they have.
- The rest show as the Suggested Sites shelf until hidden; a site that is
  a favourite drops out of it. Guest keeps no favourites, so Guest gets
  the whole list as the shelf.
- TikTok stays (it plays without a sign-in wall).
- One global list; no China row.
- Real icons from the start. Private tabs, Guest's included, still fetch
  no icons. That replaces "Icons without a request" above.
