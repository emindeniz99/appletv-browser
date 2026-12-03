# Words matched on pages, per language (2026-12-03)

The app matches words on web pages, in an imported bookmarks file and in
what Siri hands it. Until this note they were English and Turkish only,
written into Swift. They now live in one file per shipped language,
`Packages/BrowserCore/Sources/BrowserCore/PageWords/<lang>.json`, and every
list is read in all twelve languages at once. This note says where each word
comes from, what was compared before choosing, which lists stay empty, and
what nobody has checked.

The scripts that read the sources are beside this note, in
[`2026-12-03-page-words-per-language/`](2026-12-03-page-words-per-language/).

## The lists

| Key | Matched against | Read by | Rule |
| --- | --- | --- | --- |
| `skipIntro`, `skipRecap`, `skipAd`, `nextEpisode` | the name of a button or link (C23) | `PageControl` | the whole name, then at most a countdown |
| `countdownBefore`, `seconds` | the rest of that name | `PageControl` | a number, with a word before it and a unit after it |
| `playLabels`, `notPlayLabels` | the `aria-label` or `title` of an element near a video | `PageFunctions.looksLikePlayControl` | the whole label |
| `spokenDot` | Siri's text for an address | `SpokenInput.address` | only when the result is an address |
| `favoritesFolders` | a top-level folder of a bookmarks file | `BookmarkFile` | the whole name |
| `privacyWords` | the id, class and first 600 characters of a fixed bar | `ReadingScript.mustKeep` | inside the text, as before |

### Every language, always

No list follows the app's language:

- **Page controls, play labels and privacy words** follow the page. A
  German site says "Intro überspringen" whatever the app's language is.
- **The spoken dot** follows Siri's language, which tvOS sets apart from
  the app's.
- **The Favorites folder** follows the language of the Mac that exported
  the file.

Reading all languages at once keeps the matching safe: each match is a
whole name, the spoken dot counts only when it makes an address, and the
privacy words can only keep a bar that would have been hidden. A test
checks that no phrase means two kinds in any two languages.

### What changed in the matching

- **The fold.** Names and words are compared after `PageWords.fold`:
  lowercased, decomposed, with combining marks dropped, dotless ı read as i,
  apostrophes dropped, and other characters as single spaces. It replaces
  Foundation's diacritic-insensitive folding, because the page's first pass
  now folds in JavaScript (`PageWords.foldScript`) and the two must agree.
  A test runs both over every word of every list.
- **The page control scan's first pass** was a loose word test in the page
  (`/skip|next|atla|sonraki|sıradaki|geç/i`). It is now the same phrase test
  the app makes, without the countdown, so the scan's limit of 24 controls
  counts only real candidates. What the app presses is unchanged.
- **The spoken dot is stricter.** A dot word becomes "." only when the whole
  result is an address. "le point de vente" and "connect the dot to the
  line" stay as said; before, the English "dot" made the second one "connect
  the.to the line". Words in Latin or Cyrillic script need a space on each
  side; Japanese, Korean and Chinese ones may touch the Latin letters around
  them ("youtubeドットcom"). A trailing "。" counts as a full stop.
- **The Favorites folder name** is compared after folding, not lowercased,
  so "FAVORİLER" with a capital dotted İ is found.
- **The play control** takes a localized label only as the whole label or
  title. English keeps its word rule in code, because ids and class names
  (`vjs-big-play-button`) are English whatever the page's language. A
  label that is a player's word for Pause or Close never counts as Play, in
  any language.

### Left in code

A search of BrowserCore, the app's page scripts and the Top Shelf found
these other word lists. Each matches code, not a language's words, so it
stays:

- **The play overlay's English words** (`play`, `watch`, `resume`; `close`,
  `dismiss`, `cancel`, `pause`, `stop`) and its class patterns
  (`play-button`, `big-play`): they read ids and class names as well as
  labels.
- **The consent banner's platform and law names** (`onetrust`, `didomi`,
  `cookiebot`, `gdpr`, `kvkk`, the class name form `cerez` and others in
  `ReadingScript.consentWords`): sites use them in ids and classes in any
  language.
- **An ad video's class words** (`ad`, `preroll`, `vast`, `ima`;
  `PageFunctions.looksLikeAdVideo`), **an overlay's class words** (`modal`,
  `overlay`, `lightbox`; `ClearOverlays`), **a player's tag and class
  names** (`FrameProbe`) and **a player frame's address words** (`youtube`,
  `player`; `ReadingScript.mustKeep`): class names and addresses.
- **Autoconsent's own reject words** (Answer Cookie Banners'
  `heuristicMode: reject`): vendored, kept byte for byte.
- **Readability's class words**: vendored.

No "next" or "previous" pager, "load more" or sign-in word list was found.
The phone panel and the loader have none either.

## How a word gets in

A word goes in when one of these shows it:

1. **The product's own strings.** A localized interface of a well-known
   player, app or browser, read from its string files.
2. **Two extension lists.** Two open-source skip extensions by different
   authors carry it word for word. Each extension presumably copied it from
   a site, and two of them agreeing is the evidence. One extension alone is
   not enough.

A language with no word from either gets an empty list, with the reason in
its file's `sources`. The words already in the English and Turkish lists
stay; their files say which ones a source confirms.

## Sources

| Short name | What it gives | Where | Licence | Version |
| --- | --- | --- | --- | --- |
| Apple TV app | Skip Intro (`SKIP_INTRO`), Next Episode (`TV.UpNext.NextEpisode`) | `/System/Applications/TV.app`, `VideosUI.framework` | Apple's | macOS 27.2.1 |
| Safari | Favorites, Favorites bar, Privacy, Cookies | `Safari.framework` `Localizable.strings` | Apple's | Safari 27.2 |
| Apple's dictation commands | the spoken word for "." | `support.apple.com/<lang>/guide/mac-help/mh40695/mac` | Apple's | read 2026-12-03 |
| CLDR | the second's units | Foundation's measurement formatter (ICU) | Unicode licence | macOS 27.2.1 |
| Chromium | Skip Ad, the Picture-in-Picture button (`IDS_PICTURE_IN_PICTURE_SKIP_AD_CONTROL_TEXT`) | `chrome/app/resources/generated_resources_<lang>.xtb` | BSD-3-Clause | `6637fdc048` |
| Shaka Player | `SKIP_AD`, `PLAY`, `PAUSE` | `ui/locales/<lang>.json` | Apache-2.0 | `0f69376343` |
| Video.js | Play, Play Video, Pause, Close | `lang/<lang>.json` | Apache-2.0 | `8.x` at `f81b79d8a4` |
| Jellyfin web | the skip button: `MediaSegmentSkipPrompt` ("Skip {0}") with `MediaSegmentType.Intro` or `.Recap`, as `src/components/playback/skipsegment.ts` builds it; `HeaderNextEpisode` | `src/strings/<lang>.json` | GPL-2.0 | 13.0.0, `0a3df637a8` |
| Skippy | a skip list in many languages, matched as a substring | `d4ruerk1/ChromeStore-Skippy`, `src/core.js` | Apache-2.0 | `5c9ec52e14` |
| auto-skip | one label per kind and locale | `Dixeet/auto-skip-for-netflix-prime-canal`, `src/utils/i18n.js`; the same table as `naman03malhotra/auto-skip-for-netflix-and-prime`, so the two count as one | MIT (Dixeet's), the original's own licence | `dec32f9a2c`, `b2ea3e5213` |
| Streaming Skips | per-site label lists | `n3cr0cr0w/userscripts`, `Streaming.Skips.user.js` | AGPL-3.0 | `ddbbba7fbf` |

Streaming Skips is used only to confirm a word another source gives.

### Licences

Each word is a short label, used as data to compare with a page; no code is
copied. Apache-2.0 and BSD-3-Clause allow it. Jellyfin's GPL-2.0 covers its
code and string files; what is taken from it is what its player shows on
screen, two to four words a label. Eleven labels have no other source:
Turkish "Atla: Açılış" and "Atla: Özet", French "Passer Générique" and
"Passer Récapitulatif", Spanish "Saltar Recapitulación", Dutch "Terugblik
overslaan", Russian "Пропустить В предыдущих сериях", Japanese "イントロ
スキップ" and "これまでのあらすじ スキップ", and Chinese "跳过 片头" and
"跳过 剧情回顾". `THIRD_PARTY_NOTICES.md` lists none of the sources. If the
owner wants them credited there, or the Jellyfin-only labels dropped, that
is one edit per file.

## Per language

Each cell names the source of that list's words; the words are in the
file. TV is the Apple TV app, JF Jellyfin web, CR Chromium, SH Shaka
Player, VJ Video.js, SF Safari, DI Apple's dictation commands, SK Skippy,
AS auto-skip, CLDR the units, "before" a word that was in the list before
this note.

| Language | Skip Intro | Skip Recap | Skip Ad | Next Episode | Seconds | Play, not Play | Dot | Favorites | Privacy |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| en | TV, JF, SK; before | JF, SK; before | CR, SH; before | TV, SK | CLDR; before | in code | DI | SF | before; SF |
| tr | TV, JF; before | JF; before | CR, SH; before | TV, JF; before | CLDR; before | VJ, SH | DI | SF | before; SF |
| de | TV, JF | JF, AS | CR | TV, JF, SK | CLDR | VJ, SH | DI | SF | SF |
| fr | TV, JF | JF | SH, CR | TV, JF, SK | CLDR | VJ, SH | DI | SF | SF |
| es | TV, JF | JF | CR, SH | TV; SK and AS; JF and SK | CLDR | VJ, SH | DI | SF | SF |
| it | TV, JF | JF, AS | CR, SH | TV; JF and SK | CLDR | VJ, SH | DI | SF | SF |
| pt-BR | TV, JF | JF, SK, AS | CR, SH | TV, JF, SK | CLDR | VJ, SH | DI | SF | SF |
| nl | TV, JF | JF | CR, SH | TV, JF | CLDR | VJ, SH | none | SF | SF |
| ru | TV; JF; SK and AS | JF | none | TV, SK; JF, SK | CLDR | VJ, SH | none | SF | SF, stem |
| ja | TV, JF | JF | CR, SH | TV, JF | CLDR | VJ, SH | DI | SF | SF |
| ko | TV, JF | JF, AS | CR, SH | TV, JF | CLDR | VJ, SH | DI | SF | SF |
| zh-Hans | TV; SK and AS; JF | JF | CR, SH | TV, JF | CLDR | VJ, SH | DI | SF | SF |

`countdownBefore` has only English "in": no source shows a word before the
countdown's number in another language.

### Left empty, and why

- **Russian Skip Ad.** Chromium and Shaka Player both say only
  "Пропустить", a bare Skip, which names no kind and is what an ad's fake
  button says. A Russian Skip Ad button is not offered.
- **Dutch and Russian spoken dot.** Apple's Dutch and Russian pages of
  dictation commands list the English words (period, point, dot, full
  stop), so neither language has a confirmed word. A Dutch "youtube punt
  com" becomes a search.
- **Words left out on purpose.** Apple's dictation also types "." for
  English "period", "point" and "full stop", Japanese "ピリオド", "点" and
  "フルストップ", Korean "마침표" and Portuguese "ponto final". Each names
  the full stop or a point; only "dot", "ドット" and "점" are taken, as the
  names of the dot, as in the English list before. German, French,
  Spanish, Italian, Portuguese and Turkish have one word for both, and it
  is taken. Jellyfin's "Commercial" segment ("Skip Commercial") is
  a recording's advert, not a web player's, and is not in Skip Ad.

### Words with one source only, left out

From one extension only: Spanish "Omitir introducción" and "Omitir
resumen", French "Passer le résumé" and "Passer le générique", Italian
"Salta sigla", German "Zusammenfassung überspringen", Japanese
"オープニングをスキップ", and auto-skip's Japanese and Korean rows
("紹介をスキップ", "소개 건너뛰기"), which read as "skip the introduction of
a person". Shaka Player's German "Überspringen" is a bare Skip.

### Russian privacy word

Safari's "Конфиденциальность" is cut to "конфиденциальност", the part every
case form shares ("политика конфиденциальности"). The list is matched
inside a bar's text, and the full word in the nominative would miss the
genitive that privacy policies use. Korean "개인정보 보호" is cut to
"개인정보" for the same reason ("개인정보처리방침").

## Alternatives compared

1. **Hand-kept lists, one file per language, each word from a product's
   own strings.** Chosen. Every word has a source a reader can check, each
   match stays whole, and a new language is one new file.
2. **An extension's list as it is.** Skippy has skip phrases in about 20
   languages and auto-skip one label per kind in about 20 locales. Neither
   says where its words come from. Skippy matches any name that contains a
   phrase, looser than the app's whole-name rule, and lumps credits and
   outros with intros. auto-skip's Japanese and Korean labels look machine
   translated. They are used only as the second source of rule 2.
3. **The browsers' import code for the Favorites folder.** Chromium's
   (`components/user_data_importer/content/content_bookmark_parser_utils.cc`)
   and Firefox's (`toolkit/components/places/BookmarkHTMLUtils.sys.mjs`)
   HTML importers find the bar only by `PERSONAL_TOOLBAR_FOLDER`. Safari's
   export does not write it, so they keep no names to borrow; Chromium's
   Safari importer reads Safari's own plist instead of the HTML file.
4. **The play overlay's words left in English.** Rejected: ids and class
   names are English, but a site's `aria-label` is in its language. A close
   button over a German player ("Schließen") with a play-like class counted
   as Play, and a play button labelled only "Wiedergabe" did not.

## A thirteenth language

`lint:strings` (`scripts/l10n/l10n.py`, `page_words_findings`) fails while
English or a shipped language has no `PageWords/<lang>.json`, while a file
lacks a list English's file has, or while a list has no source (or, when
empty, no reason). A file for a language not in knownRegions fails too.
`PageWordsTests` checks that every file loads, that the page's fold is the
app's, and that the page's first pass lets every phrase through.

## Not checked

No native speaker read these words. Each comes from a product's own strings
or from two extensions, but whether a given site uses that wording is not
known: Netflix, Prime Video and Disney+ were not opened in any language. A
site that words a control differently is not offered, which is the safe
way to miss. The package tests ran; the Debug build for the simulator
carries the words in `BrowserCore_BrowserCore.bundle`, in the app and in
Top Shelf. The test page `/skip-controls` has a German "Rückblick
überspringen" now, and `testPageMenuPressesTheSitesSkipIntro` expects it
offered in the English app, but that UI test has not run with it (the Mac
was overloaded on 2026-12-03). Nothing was tried on the TV.
