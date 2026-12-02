# Dutch glossary

The words the Dutch translation uses for the app's features and for Apple's
own controls. A term marked **Apple** is the one Apple uses in Dutch tvOS
27.2 or Safari 27 (looked up with `mise run l10n:terms -- nl "<term>"`, which
reads the strings on the Mac and in the tvOS simulator runtime). A term
marked **ours** has no Apple counterpart and was chosen for the app; keep it
everywhere it appears, in the catalogs, the phone panel and the loader.

## Address and tone

- **je**, never u. Apple's Dutch tvOS and Safari say je ("Druk op de
  TV-knop van je afstandsbediening", TVSettings; "Weet je zeker dat je dit
  tabblad wilt sluiten?", Safari).
- Buttons, menu commands and switch rows are imperatives in the je form, as
  Apple's Dutch writes them: "Annuleer", "Bewaar", "Verwijder", "Sluit
  tabblad", "Voeg bladwijzer toe", "Voorkom cross-sitetracking" (Safari,
  TVSettings). Page titles, list names and sections are nouns
  ("Geschiedenis", "Weergave").
- An alert title that asks puts the infinitive last: "Nieuwe telefoon
  toestaan?" (Apple: "Wachtwoord bewaren?", "VPN verwijderen?").
- Sentence case: only the first word and names take a capital ("Nieuw
  tabblad", "Sluit andere tabbladen").
- A UI name quoted inside a sentence takes straight single quotes, as
  Apple's Dutch does in 1,023 strings: 'Voor later'. A label that is only
  the name has none; a label that names another control quotes it, as
  Apple's "Zet in 'Volgende'" does: "Verwijder uit 'Voor later'". A
  Settings path quotes every step: 'Instellingen' >
  'Algemeen' > 'Extensies' (Apple: "'Instellingen' > 'Toegankelijkheid' >
  'Weergave'", TVSettings).
- The apostrophe in a plural or a genitive is the straight one too:
  "pagina's", "video's" (Apple: "tv-programma's").
- An ellipsis follows the word with no space, as in all 203 of Apple's
  Dutch strings that end in one ("Wis geschiedenis…", Safari).
- **de Apple TV** for the device, where English says "the TV" or "the Apple
  TV" (Apple: "Start de Apple TV opnieuw op", TVSettings). A television set
  is **de tv** (Apple: "je tv").
- Numbers keep what the code formats; a number written in the text takes
  the Dutch separator ("1.000 pagina's"). Units as in English ("5 MB",
  "%lld px"), with "s" for seconds and "min" for minutes.

## Apple's controls

| English | Dutch | Source |
| --- | --- | --- |
| Siri Remote | Siri Remote (de) | Apple, TVSettings |
| remote | afstandsbediening | Apple, TVSettings |
| clickpad | clickpad (het) | Apple, TVSettings |
| touch surface | aanraakoppervlak (het) | Apple, TVSettings |
| Select (the clickpad's press) | het clickpad indrukken; Hold Select: houd het clickpad ingedrukt | ours; Apple names no button for it and says "houd het aanraakoppervlak ingedrukt" |
| Back | terugknop; the button's name: Terug | ours, after Apple's Dutch Apple TV guide |
| Play/Pause | afspeelknop | Apple, TVSettings ("Druk op de afspeelknop") |
| TV button | TV-knop | Apple, TVSettings |
| Home Screen | beginscherm | Apple, TVSettings |
| Top Shelf | Uitgelicht | Apple, TVSettings ("Pas 'Uitgelicht' op je beginscherm aan") |
| Control Center | bedieningspaneel | Apple, TVSettings |
| Click Only | Alleen klikken | Apple, TVSettings |
| Tap to Click | Tik om te klikken | Apple, macOS trackpad |
| Settings | Instellingen | Apple |
| General | Algemeen | Apple |
| Appearance | Weergave | Apple, TVSettings and Safari |
| About | Info | Apple, TVSettings |
| Accessibility | Toegankelijkheid | Apple, TVSettings |
| Privacy | Privacy | Apple |
| Advanced | Geavanceerd | Apple, Safari |
| Dark, Light | Donker, Licht | Apple, TVSettings |
| Automatic | Automatisch | Apple, TVSettings |
| On, Off | Aan, Uit | Apple, TVSettings |
| Turn On, Turn Off | Schakel in, Schakel uit; in a sentence: inschakelen, uitschakelen | Apple, Safari and TVSettings |
| Cancel, Done, OK | Annuleer, Gereed, OK | Apple |
| Continue | Ga door | Apple, TVSettings |
| Allow, Don't Allow | Sta toe, Sta niet toe | Apple, Safari |
| Not Now | Niet nu | Apple |
| Save | Bewaar | Apple, Safari |
| Delete, Remove | Verwijder (both) | Apple, Safari and TVSettings |
| Clear | Wis | Apple, Safari |
| Edit | Wijzig | Apple |
| Show, Hide | Toon, Verberg | Apple, TVSettings |
| Reset | Herstel; in a sentence: opnieuw instellen | Apple, TVSettings |
| Restart | Herstart | Apple, TVSettings |
| Default | Standaard | Apple, TVSettings |
| Rename | Wijzig naam | Apple |
| Sign In | Log in; inloggen | Apple |
| Password | Wachtwoord | Apple, TVSettings |
| Picture in Picture | Beeld in beeld | Apple, PineBoard |
| Full Screen | Schermvullend | Apple, TVSettings |
| Keyboard, Dictation | Toetsenbord, Dicteerfunctie | Apple, TVSettings |
| Connected, Connect | Verbonden, Verbind | Apple, TVSettings |
| Learn More | Meer info | Apple |

## Safari's words

| English | Dutch | Source |
| --- | --- | --- |
| Tab, Tabs, New Tab, Close Tab | tabblad, tabbladen, Nieuw tabblad, Sluit tabblad | Apple, Safari |
| Close Other Tabs | Sluit andere tabbladen | Apple, Safari |
| Private tab, Private Browsing | privétabblad, Privémodus | Apple, Safari |
| Bookmarks, Favorites, History | Bladwijzers, Favorieten, Geschiedenis | Apple, Safari |
| Add Bookmark, Edit Bookmark | Voeg bladwijzer toe, Wijzig bladwijzer | Apple, Safari |
| Add to Favorites | Zet in favorieten | Apple, Safari |
| Folder, New Folder | map, Nieuwe map | Apple, Safari |
| Start Page | Startpagina | Apple, Safari |
| Home Page | Homepage | Apple, Safari |
| Reader, Show Reader, Hide Reader | Reader, Toon Reader, Verberg Reader | Apple, Safari |
| Reading List | Leeslijst | Apple, Safari; a different feature from Voor later |
| Sidebar | navigatiekolom | Apple, Safari |
| Toolbar | knoppenbalk | Apple, Safari |
| Share | Deel | Apple |
| Website Settings | Website-instellingen | Apple, Safari |
| Content Blockers | Contentblokkeringen | Apple, Safari |
| Extensions | Extensies | Apple, Safari |
| Profiles, Profile | Profielen, Profiel | Apple, Safari and TVSettings |
| Pop-ups | pop-ups | ours (Safari's "Pop-upvensters" is too long for a row) |
| Clear History | Wis geschiedenis | Apple, Safari |
| Recently Closed | Onlangs gesloten | Apple, Safari |
| Find on Page | Zoek op pagina | Apple, Safari for iOS (not in the Mac's strings) |
| Request Desktop Website | Vraag desktopwebsite aan | Apple, Safari for iOS (not in the Mac's strings) |
| Hide Distracting Items | Verberg afleidende onderdelen | Apple, Safari |
| Reload | Laad opnieuw | Apple, Safari |
| Mark as Read, Mark as Unread | Markeer als gelezen, Markeer als ongelezen | Apple, Safari |
| Untitled | Naamloos | Apple, Safari |
| Search engine | zoekmachine | Apple, Safari |
| Cookies, website data | cookies, websitedata | Apple, Safari |
| Downloads | Downloads | Apple, Safari |
| Address | adres | Apple, Safari |
| Copy, Copy Link | Kopieer, Kopieer link | Apple, Safari |
| Zoom In, Zoom Out | Zoom in, Zoom uit | Apple, Safari |
| Page Zoom, Default Page Zoom | Zoomniveau, Standaardzoomniveau | Apple, Safari ("Zoomniveau") |
| Page Menu | paginamenu | Apple, Safari |
| Share menu (Share Sheet) | deelmenu | Apple, iOS |
| Keyword (of a search engine) | trefwoord | Apple, Safari |
| Not Secure | Niet veilig | Apple, Safari |
| %lld matches, No matches (Find on Page) | %lld gevonden, Niets gevonden | Apple, Safari ("1 gevonden", "Niet gevonden") |
| Check for Updates; Update (verb) | Zoek naar updates; Werk bij | Apple, macOS and Safari |
| Add to Home Screen (iPhone) | Zet op beginscherm | Apple, Safari for iOS |
| Open as Web App (iPhone) | Open als webapp | Apple, iOS 26; unsure, not in the Mac's strings |
| browse, private browsing (in a sentence) | surfen, privé surfen | ours; the feature's name stays Privémodus |

## The app's own features

| English | Dutch | Note |
| --- | --- | --- |
| Web Browser | Web Browser | the app's name: never translated |
| Smart Focus | Slimme focus | ours; Apple says "slim" ("slim zoekveld", Safari) |
| Pointer, Pointer Mode | aanwijzer, Aanwijzermodus | ours; aanwijzer is Apple's macOS word |
| Read Aloud | Lees voor (the command); voorlezen | ours |
| Read Aloud (the Settings section of the voice) | Voorlezen | ours; its own key (`settings.readAloud.header`) since 2026-12-02, so it can be the feature's name, not the command |
| Save for Later (the command: Share, the held menus) | Bewaar voor later | ours; since 2026-12-02 the list has its own key (`savedPages.title`), so the command can read as one |
| Save for Later (the list: the sidebar, the start page, its panel) | Voor later | ours |
| Saved for Later | Bewaard voor later | ours |
| Dark Pages | Donkere pagina's | ours |
| ads | reclame | ours; shorter than "advertenties", which the page menu's row cannot fit |
| Ad Blocking | Reclameblokkering | ours |
| Block Ads and Trackers | Blokkeer reclame en trackers | ours |
| Block Ads on This Site (page menu) | Blokkeer reclame hier | ours; short for the page menu |
| Allow Redirects on This Site (page menu) | Sta doorverwijzingen hier toe | ours; "… toe op deze website" measures 532 pt, where the row holds 500 (the lint's width check, 2026-12-02) |
| Search or enter website (address field) | Zoek of typ een adres | ours, 21 characters; Safari's "Zoek of typ een websitenaam" (27) would be cut beside the sidebar |
| block lists | filterlijsten | ours, as uBlock Origin's Dutch says |
| My Filters | Mijn filters | ours |
| Userscripts | Userscripts; a userscript | ours; the word Dutch users of Tampermonkey and Greasemonkey know |
| Add-ons | Add-ons | ours |
| Phone Remote | Telefoonbediening | ours |
| Pair, paired, unpair | koppelen, gekoppeld, ontkoppelen | Apple's words for Bluetooth pairing ("Koppel los", Safari) |
| This Site | Deze website | ours |
| Native Player | Ingebouwde speler | ours |
| Site's Player | Speler van de website | ours |
| Hide Sticky Bars | Verberg vaste balken | ours |
| Hide an Element | Verberg een element | ours |
| Answer Cookie Banners | Beantwoord cookiebanners | ours |
| Continue Watching | Kijk verder | ours |
| Recently Deleted | Recent verwijderd | Apple, Passwords |
| Guest | Gast | ours |
| Library (on the phone) | Bibliotheek | Apple, TVSettings |
| Diagnostics Log | Diagnoselogboek | ours |
| Remote Controls Guide | Bedieningsgids | ours |
| Open on TV | Open on TV | the Shortcut's name: not translated |
| Shortcut, Shortcuts | opdracht, Opdrachten | Apple, iOS (the Shortcuts app is "Opdrachten") |
| Strict Security | Strikte beveiliging | ours |
| HTTPS-Only | Alleen HTTPS | ours |
| Referrer, Origin Only | Referrer, Alleen oorsprong | ours |
| Snap to Links | Magnetische links | ours; "links" alone also means left in Dutch, so no verb with "naar links" |
| Tab History | Tabbladgeschiedenis | ours |
| Back Up, backup, Restore | Maak reservekopie, reservekopie, Zet terug | Apple: "reservekopie" (iOS), "Zet terug" (PreBoard) |
| install sheet | installatievenster | ours |
| log, Diagnostics | logboek, Diagnose | ours |
| address bar | adresbalk | ours |
| redirect | doorverwijzing | ours |
| PIN, PIN pad | pincode, pincodescherm | ours |
| pattern (a profile's lock) | patroon | ours; the same Dutch word as a URL pattern, as in English |
| Sync with iCloud | Synchroniseer met iCloud | ours |
| sign-ins (being signed in to sites) | inlogsessies; signed in: ingelogd | ours, after Apple's "Log in" |
| stored data, website data | opgeslagen data, websitedata | Apple: "websitedata" (Safari) |
| Subtitles, Captions | Ondertiteling, Bijschriften | Apple: "Bijschriften spraak/geluid" (PineBoard) |
| Fit to Width, Fitted | Maak schermbreed, Schermbreed | ours |
| setup text (of the Shortcut) | configuratietekst | ours |
| TV player (the native player, from the phone) | Apple TV-speler | ours, written as Apple writes "Apple TV-app" |
| Remote Controls Guide inputs | Terug, Afspeelknop, Houd de afspeelknop ingedrukt, Clickpad, Houd het clickpad ingedrukt, Vegen of pijlen | ours, after Apple's button words |
| Guest in a sentence | 'Gast' | the profile's name, quoted |
| Block list kinds | Reclame, Privacy, Ergernissen, Sociale widgets, Malware en oplichting, Regionaal, Overig | ours; Ergernissen as uBlock Origin's Dutch says |
| Accent colors | Klassiek, Karmijn, Smaragd, Goud, Lavendel, Nevel, Oceaan, Roze, Hemel, Zonsondergang | ours |
| web engine | engine, webengine; a search engine is a zoekmachine | ours |
| website, site | website (de) | Apple |
| page | pagina; web page: webpagina | Apple |

## Known risks

- The Shortcuts actions named in the Open on TV recipe ("Haal URL's op uit
  invoer", "Codeer met Base64", "Formatteer datum", "Open URL's") are not in
  the Mac's strings; check them against the Dutch Opdrachten app.
