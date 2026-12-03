# Localization follow-ups (2026-12-02)

German shipped as the pilot on 2026-12-01. French, Spanish, Italian,
Portuguese (Brazil), Dutch, Russian, Japanese, Korean and Simplified
Chinese shipped on `feat/l10n-nine`, each translated by its own agent from
[`l10n/TRANSLATOR-BRIEF.md`](../../l10n/TRANSLATOR-BRIEF.md). This note
keeps what the ten translators reported and what a pass over five screens
in each language found, for the clean-up branch that follows.
`feat/l10n-cleanup` worked through it the same day: [The clean-up](#the-clean-up-feat-l10n-cleanup)
says what it did and what it learned, and each item below says Done or Open.

The translators' measuring scripts are beside this note, in
[`2026-12-02-localization-follow-ups/`](2026-12-02-localization-follow-ups/):
`width.py` (Spanish: SF Pro widths from the font file),
`where.py` (Spanish: where a string's English appears in the code) and
`ja-style-check.py` (Japanese: the glossary's punctuation and word rules).
The Brazilian Portuguese width check became
[`scripts/l10n/measure.swift`](../../scripts/l10n/measure.swift), which
measures with Core Text, CJK fallback included, and has tests. The
clean-up's screens came from `capture.sh` in the same folder.

## On screen

One Debug build in a tvOS 27.2 simulator, each language launched with
`-AppleLanguages` as [`localization.md`](../localization.md) says. For
each: the start page with the sidebar open (the tab switch and the address
field's placeholder beside it), Settings' first page, App Language, and a
Wikipedia page in a private tab with the toolbar, the page menu and the
sidebar's tab switch. Text was read with `wb -- ui`, cuts in the captures.

| Language | Screen | String | What happens |
| --- | --- | --- | --- |
| ru | Sidebar tab switch, no private tab open | Private: "Частный доступ" | Cut to "Частный дос…". Shortened to "Частный" (`fix(l10n): shorten Russian "Private"…`); it fits now |
| ru | Toolbar beside the open sidebar, private tab | Private: "Частный доступ" | The label was cut to "Частный…" and the host to "en.wi…ia.org". With "Частный" the label fits; the host still reads "en.wiki…ia.org" |
| ja | Toolbar beside the open sidebar, private tab | Private: "プライベート" | Cut to "プライベ…", host "en.wi…dia.org". It is Apple's word and has no shorter form: a layout limit |
| ko | Toolbar beside the open sidebar, private tab | Private: "개인정보 보호" | Cut to "개인정보…", host "en.wik…ia.org". Apple's word, the same as Privacy's: a layout limit |
| zh-Hans | Toolbar beside the open sidebar, private tab | Private: "无痕浏览" | The label fits; the host is cut to "en.wiki…dia.org" |
| all nine | Page menu, Pointer Mode row | label and value | Fits, because the translators bent the label (below). Not shortened: the row gets a layout fix |
| fr, es, it, pt-BR, nl | all five screens | | Nothing cut |
| ja | Sidebar tab switch, one private tab | Private %lld: "プライベート1" | Fits with one private tab; the overflow the translator measured needs ten or more |
| es, it | Page menu, Block Ads row | "%lld blocked": "1 bloqueados", "1 bloccati" | Fits, but reads as a plural: the English has no plural variant (English source, below) |

Settings' first page and App Language fit in every language. App Language
lists the languages in the order of the screen's own language: Cyrillic
first in Russian, CJK first in Korean and Chinese.

## The clean-up (feat/l10n-cleanup)

### Three layout choices

Each was tried on the simulator before it was chosen. English and Turkish
look as before except where a word was cut.

1. **The page menu's label-plus-value rows** (Pointer Mode, Dark, Theme).
   A value that does not fit beside its name now goes under it, in its
   own Caption 1 (`PageMenuView.rowLabel`, a `ViewThatFits`). That is where
   a system menu shows a submenu's current choice, where this menu already
   shows Block Ads' count, and where DESIGN.md's Long labels puts a long
   Settings value. The row keeps its 66 pt. Seen in iOS and iPadOS menus;
   no tvOS system menu with a value that long was found to compare.
   Rejected: letting the name wrap to two lines (German's value still had
   no room, and Japanese split "ポインタ/モード"); a wider menu, 680 pt
   (every language's menu moves, English included, and beside the open
   sidebar it nears the safe edge); shrinking the row's text to fit (one
   row drawn smaller than its neighbours, and DESIGN.md never scales a
   label). The names already shrink to 80% before they are cut, as since
   the menu was built; that disagrees with Long labels and is the owner's
   call (DESIGN.md, The page menu).
2. **The toolbar's "Private" beside the host.** In a private tab the
   address field now drops the word before it cuts anything: the hand
   stays and VoiceOver still reads "Private". Rejected: shorter words for
   Private (Japanese and Korean use Apple's own, which have none), cutting
   the host in the middle as before (the host is what says where you are),
   and a smaller font. English drops the word only in an empty private tab
   beside the open sidebar, where "Private" with "Search or enter website"
   needs about 475 pt and the 442 pt field holds about 395 inside its
   padding, so the placeholder would be cut (measured).
3. **The tab switch's count.** A side whose name does not fit its half
   shows the count, after the hand on the Private side, and keeps the whole
   name for VoiceOver (`SwitchSegment.shortTitle`; `SidebarTests`
   checks the name). Rejected: two lines (the switch is one row high),
   per-language abbreviations, and wider segments (the sidebar's width sets
   them). English "Private 12" needs about 232 pt of the narrow sidebar's
   215 (measured); it now reads "✋ 12" in that design option only.

### Before and after

Before is `main` as the nine-language pass saw it (above), or measured
where no capture of `main` showed it; after is this branch's Debug build in
the tvOS 27.2 simulator: the page menu in all twelve languages, the toolbar
and the tab switch (one and twelve private tabs, wide and narrow sidebar)
in English, Turkish, German, Russian, Japanese and Korean, and the toolbar
beside the wide sidebar in the other six. "/" marks a second line.

| Screen | Language | Before | After |
| --- | --- | --- | --- |
| Page menu, Pointer Mode | de | Zeigermodus · Smart-Fokus | Zeigermodus / Intelligenter Fokus |
| Page menu, Pointer Mode | fr | Pointeur · Focus intelligent | Mode pointeur / Focus intelligent |
| Page menu, Pointer Mode | es | Modo · Foco inteligente | Modo de puntero / Foco inteligente |
| Page menu, Pointer Mode | it | Navigazione · Focus smart | Modalità puntatore / Focus smart |
| Page menu, Pointer Mode | pt-BR | Ponteiro · Foco Inteligente | Modo do Ponteiro / Foco Inteligente |
| Page menu, Pointer Mode | ru | Навигация · Смарт-фокус | Режим указателя / Смарт-фокус |
| Page menu, Pointer Mode | ja | 操作方法 · スマートフォーカス | ポインタモード / スマートフォーカス |
| Page menu, Pointer Mode | nl | Aanwijzermodus · Slimme focus, fitting only with the name shrunk (measured: 395 pt of 371) | Aanwijzermodus / Slimme focus, full size |
| Page menu, Pointer Mode | en, tr, ko, zh-Hans | one line | the same |
| Page menu, Dark | ru | Темная · Выкл. | Темные страницы · Выкл. |
| Page menu, Block Ads count | es, it, fr, pt-BR, ru | 1 bloqueados, 1 bloccati, Bloqués : 1, Bloqueados: 1, Заблокировано: 1 | 1 bloqueado, 1 bloccato, 1 bloqué, 1 bloqueado, Заблокирован 1 запрос |
| Page menu, Block Ads | ko | 이 사이트 광고 차단 | 이 사이트에서 광고 차단 |
| Toolbar beside the open sidebar, private page | ru | Частный · en.wiki…ia.org | ✋ 🔒 en.wikipedia.org |
| Toolbar beside the open sidebar, private page | ja | プライベ… · en.wi…dia.org | ✋ 🔒 en.wikipedia.org |
| Toolbar beside the open sidebar, private page | ko | 개인정보… · en.wik…ia.org | ✋ 🔒 en.wikipedia.org |
| Toolbar beside the open sidebar, private page | zh-Hans | 无痕浏览 · en.wiki…dia.org | ✋ 🔒 en.wikipedia.org |
| Toolbar beside the open sidebar, private page | en, tr, de, fr, es, it, pt-BR, nl | ✋ Private 🔒 en.wikipedia.org, in each language's word | the same |
| Toolbar beside the wide sidebar, empty private tab | en, tr | the word, with a line of about 475 and 425 pt in a field of about 395 (measured) | ✋ 🔍 Search or enter website; beside the narrow sidebar's wider field the word stays |
| Tab switch, twelve private tabs, wide sidebar | ja | プライベート12 needing about 306 pt of 290 (measured; the translator found it) | ✋ 12 |
| Tab switch, twelve private tabs, narrow sidebar | en, ru, ja, ko | needing 232 to 306 pt of the segment's 215 (measured) | ✋ 12 |
| Tab switch, twelve private tabs, narrow sidebar | tr, de | Özel 12, Privat 12 | the same |

### Labels given back

| Language | Key | Before | After | Why |
| --- | --- | --- | --- | --- |
| es | Pointer Mode (row, toast, phone) | Modo | Modo de puntero | Apple's "puntero"; the value goes under it now |
| fr | Pointer Mode | Pointeur | Mode pointeur | the literal name |
| it | Pointer Mode | Navigazione | Modalità puntatore | the literal name, Apple's "modalità" |
| pt-BR | Pointer Mode | Ponteiro | Modo do Ponteiro | the literal name |
| ru | Pointer Mode | Навигация | Режим указателя | Apple's "указатель" |
| ja | Pointer Mode | 操作方法 | ポインタモード | Apple's "ポインタ" |
| de | Smart Focus (value, link menu, two Settings footers, phone) | Smart-Fokus | Intelligenter Fokus | Apple says "intelligent" in German names |
| ko | Block Ads on This Site (and the footer that quotes it) | 이 사이트 광고 차단 | 이 사이트에서 광고 차단 | 270 pt, never needed the cut |
| de | Allow Redirects on This Site | Weiterleitungen auf dieser Website erlauben | Weiterleitungen hier erlauben | 566 pt where the row holds 500: it shipped cut |
| it | Allow Redirects on This Site | Consenti reindirizzamenti su questo sito | Consenti reindirizzamenti qui | 511 pt, shipped cut |
| nl | Allow Redirects on This Site | Sta doorverwijzingen toe op deze website | Sta doorverwijzingen hier toe | 532 pt, shipped cut |
| ru | Allow Redirects on This Site | Разрешить переадресацию на этом сайте | Разрешить переадресацию здесь | 569 pt, shipped cut |

The four redirect rows are shortenings, not restorations: the width check
found them cut. The short Block Ads rows ("Werbung hier blockieren",
"Blocca pubblicità qui", "Bloquear anuncios aquí", "Blokkeer reclame hier",
"Блокировать рекламу здесь") stay: they read well, and the longer wording
would be cut (German, 502 pt) or shrunk (Italian 406, Dutch 435, Russian
494 of the row's 400). Spanish "Bloquear anuncios en este sitio" would fit
with 2 pt to spare; "aquí" reads as well and leaves room. Dutch's Pointer
Mode was never shortened.

### The width check

`lint:strings` fails when English or a shipped language is wider than the
place that draws it on one line. `TIGHT` in `scripts/l10n/l10n.py` lists
24 keys: the page menu's rows (Show Reader, Hide Reader, Read Aloud, Pause
Reading, Resume Reading, Show Hidden Items, Hide Distracting Items, Clear
Overlays, Find on Page, Block Ads on This Site, Request Desktop Website,
Skip Intro, Skip Recap, Skip Ad, Next Episode, Allow Redirects on This
Site, Allow This Website) at 400 pt; the rows with a chevron (`pageMenu.dark`,
Theme, Pointer Mode, Website Settings) at 371; Top and Bottom at 148; and
the address placeholder at 355. The page menu's rooms come from the layout
code (536 pt rows less padding, the checkmark and symbol columns and the
gaps) and allow the 80% the names may shrink, so the limits are 500, 464
and 185. The address field's 442 pt was read on the simulator. German's
"Werbung auf dieser Website blockieren" measures 502 pt and was cut on
screen; "Ablenkende Objekte ausblenden" (418) shrinks and fits. Labels are
measured in SF Medium, the weight tvOS draws Body in, by one run of
`measure.swift`. `validate` takes about 0.5 s and `lint:strings` 0.6 s;
CI's runner has `xcrun`, as `lint:swift` needs it. Precomputed font metrics
were not needed. A place that moves a long value under its name, or shows
a shorter form, is not listed.

The 1.5 times English warning is gone. It raised 635 warnings in nine
languages on `main` (French 128, Japanese 91), almost all sentences that
wrap, and missed the cut rows. `validate` now warns only on English left
in a translation: 175 warnings, down from 814.

Still near the limit, shrunk below 100%: Portuguese "Permitir
Redirecionamentos Neste Site" (493 pt), Spanish "Permitir redirecciones
en este sitio" (439), Turkish "Bu Sitede Yönlendirmelere İzin Ver" (437),
Russian "Показать режим «Для чтения»" (424).

### The English source

Each change came with all eleven translations in one commit.

- **Plural forms, catalogs:** `%lld blocked`, `%lld Changed`, the
  Recently Deleted days (`profiles.daysLeft`), the pattern lengths
  (`profiles.pattern.steps`), `Sent to %lld phones`, `To %lld phones`, the
  profile limit (`profiles.limit`), `Pages matching %lld patterns` and
  `%lld rules`. English has one and other; each language its CLDR forms.
- **Plural forms, phone panel:** a table value may be a count's forms,
  `t(key, count)` picks one with `Intl.PluralRules` (`PhonePanel/src/plural.ts`,
  tested in `scripts/remote/plural.test.mts`), and `l10n.py` reads and
  writes them. 33 keys: the four counted sentences below, every line,
  engine, cue, step, byte, rule and hidden element count, the selection,
  the export, the history a backup leaves out, and all of Restore's lines.
  `counted()` is gone: its four sentences are one plural sentence each
  ("{0} bookmarks will be deleted from the TV, favorites included."), so
  the verb agrees. `libOneBookmark`, `libBookmarkCount`, `libOnePage`,
  `libPageCount`, `libOneSite`, `libSiteCount`, `addOnOneLine`,
  `addOnOneHidden` and `filtersInUseOne` went with it. The panel grew by
  21 KB (3 KB gzipped).
- **Back, not Menu:** "Menu closes" is "Back closes"; "Click to hide it,
  Menu to stop" is "…, Back to stop". Both are the `.menu` press, which the
  Siri Remote labels Back.
- "…choose Block Ads in the page menu" names the row: "…choose Block Ads
  on This Site in the page menu". Each language quotes its own row name.
- "%@ wants to use this browser as a remote" is "%@ wants to control this
  browser".
- Lock After's footer says "with a PIN or a pattern": `ProfilePIN` locks
  both, and Lock After treats them the same.
- The phone's "Hold play/pause" is "Hold Play/Pause".
- **Merged:** Website Settings' "Block Ads and Trackers" is Settings'
  "Block Ads & Trackers" (the same setting for one site), and so is the
  phone's `blocking`; the phone's "Check for Update" is the TV's "Check
  for Updates"; the backup part "Cookie banners left alone" is the
  Library's "Cookie banners not answered". Not merged: "Reset Site" and
  "Reset Sites" (one site and several), and Siri's "Search
  ${applicationName}" and "Search in ${applicationName}" (two phrasings of
  one shortcut, on purpose).
- **Split, one key per role:** the page menu's Dark (`pageMenu.dark`;
  Russian "Темные страницы", where the Reader theme stays "Темная"), the
  list Save for Later (`savedPages.title`; the command reads as one now:
  "Für später speichern", "Enregistrer pour plus tard", "Сохранить на
  потом"), Read Aloud's Settings section (`settings.readAloud.header`:
  "Sesli Okuma", "Lecture à voix haute", "Чтение вслух"), and the
  Userscripts and Extensions rows' `%lld On` (`settings.userscripts.on`,
  `settings.extensions.on`: French "activés" and "activées"). Light had
  one role; it and the theme's Dark got comments.
- **Comments:** Earlier, Later, "This page can't be cleared", "Does
  nothing on a TV", "Sends the release page…", "the run unfolds in place",
  "Back then goes to %@", "%@ answered %lld.", "Address with %@" and "Off
  until you turn them on". The panel's home network text now ends "could
  read it".
- **Not swapped after all:** an extension is one archive file ("Its file
  is missing"), a userscript its script and its `@require` files ("Its
  files are missing"), so the two texts were right. The two "Deleting it
  also deletes…" were right too.

Translations to check with a native reader: Russian "Заблокирован %lld
запрос" for the blocked count (it names requests, not loads), Russian
"Темные страницы" for the page menu's Dark row, Korean and Japanese for the
command Save for Later ("나중에 보기에 추가", "あとで見るに追加"), and the
Italian "Focus smart" kept as Smart Focus.

### The phone's own table only: done

**Done** on `feat/panel-language-tables` (2026-12-03); the options
compared and the choice are in
[`2026-12-03-panel-language-tables.md`](../design/2026-12-03-panel-language-tables.md).
The panel is one pinned bundle, so this was a redesign, not a build
change. The four parts, as built:

1. `scripts/remote/loader.mts` builds the panel without any table and
   writes each language's, English's included, to
   `BrowserRemote/Panel/strings/<lang>.json`. The build fails when a
   sentence of a table is in `app.js`.
2. The loader names its language in the request
   (`{"t":"bundle","lang":"de"}`, `pickLanguage` over the languages it
   holds pins for) and the TV adds that table to the bundle (`lang`,
   `strings`): bundle v2. There is no version 1 beside it: in Home mode
   the TV serves the loader itself, so the two always match.
3. The loader holds a SHA-512 per table (`TABLE_SHA512`) and, on the
   secure transport, uses a table only when it matches the pin of the
   language it asked for, as it does the panel. On either transport the
   table must read as one (`tableOf`). The public loader changed, so it is
   published again with the next release.
4. The panel reads its table from `tvRemote.strings`. `RemoteLoaderTests`,
   `PanelStringsTests` (with a new check that strings reach the page only
   as text), `RemoteServerTests`, `loader-pairing.test.mts`, `lint:loader`,
   `e2e` and `e2e-secure` follow.

A phone now gets 840,945 to 868,945 bytes (240,509 to 244,337 gzipped),
where it got 1,295,870 (375,215 gzipped): the panel, 807,177 bytes, and
its table, 33,768 (English) to 61,768 (Russian). The loader grew from
61,437 to 63,390 bytes. Per language: the design note's Sizes table.

### Tooling

- **Done:** the brief says `mise -C <worktree>` instead of a `cd` that a
  subagent's next call forgets.
- **Done:** `%lld%%` and other values made only of specifiers no longer
  warn as English left over.
- **Done:** `scripts/bun-pinned.sh` runs first in `loader` and
  `deps:scripts` and stops with the cause when the Bun first on `PATH` is
  not the pinned one (a zsh script that read `~/.zshenv` ran Bun 1.3.14:
  "lockfile had changes", or no message).
- **Done:** `lint:strings` fails when the README does not name a shipped
  language in its first paragraph and its Strings section, counting after
  joining lines, so a rewrap cannot hide a missing name.

### Tests

`mise run lint` passed at each commit. `scripts/l10n` (43 unittest tests),
`bun test scripts/remote` and `scripts/bun-pinned.test.mts` (24 tests)
passed. `test:only` ran PanelStringsTests, RemoteLoaderTests,
RemoteServerTests and LanguagesTests (62 tests). `ui:only` ran
LanguageTests (2), SidebarTests (24, with the new
`testShortPrivateCountKeepsItsName`), AllTabsTests (2), SaveForLaterTests
(1), ReaderTests (8) and 16 FocusTransitions tests on the page menu, the
toolbar, the address field and Website Settings; all passed. Not run here:
the rest of FocusTransitions and the full gate with e2e. The page menu's
value placement and the toolbar's dropped word cannot be seen through the
accessibility tree, which keeps the row's label and the field's label as
they were, so the width check and the captures are their guard.

## Layout: fix the row, then restore the labels

1. **Page menu, Pointer Mode row.** Label and value did not fit in German,
   Portuguese, Italian, Japanese, Russian, Spanish and French, and Dutch is
   borderline at 26 characters. The translators bent the label to make it
   fit: Italian "Navigazione", Russian "Навигация", Japanese "操作方法",
   Spanish "Modo", Portuguese "Ponteiro" and French "Pointeur" (the value
   then repeats the label), German "Smart-Fokus" for the value. Fix the row
   (the value under the label, or a smaller value), then ask for the literal
   label back in each language. **Done:** the value goes under the name, and
   the names are back.
2. **Sidebar tab switch.** "Private %lld" overflows in Japanese with ten or
   more private tabs (about 250 pt per segment at Callout size), in other
   languages with high counts, and in the Narrow sidebar design option.
   **Done:** the count alone, after the hand.
3. **Toolbar's "Private" beside the host.** Long in Korean and Japanese
   (above). **Done:** the word goes before the host is cut.
4. **Phone panel round keys.** "Toolbar" wraps in Portuguese, Italian and
   French, "Select" in French. **Done** on `feat/panel-language-tables`:
   the four columns stay equal (a long word widened its column and moved
   the keys: Spanish "Herramientas", Dutch "Knoppenbalk", German
   "Symbolleiste", French "Sélectionner"), a label may use 8 pt of the
   gaps beside its column, then wraps into two balanced lines, and a word
   still too long breaks with a hyphen in the page's language, which the
   loader now sets on `<html lang>`. Laid out in WebKit on the Mac at the
   iPhone's default text size (17 pt body) and 375 and 393 pt wide: French
   and Turkish "Toolbar" now fit on one line; Italian "Barra strumenti"
   and Portuguese "Barra de Ferramentas" take two balanced lines, as long
   names do under Control Center's buttons. One line for those two needs
   a shorter word, which is the translators' call. At a large text size
   (23 pt body) Spanish reads "Herra-/mientas" and "Seleccio-/nar" with the
   keys evenly spaced, where the columns were 110 and 95 pt against 64.
   Not seen on an iPhone.
5. **Address field beside the open sidebar.** About 24 characters for the
   placeholder, fewer for a private tab's label and host together. **Done**
   for the private tab; the placeholder's 355 pt is now in the width check.

## A width check in the lint

Three translators measured label widths before any build: Spanish from the
font file (`width.py`), Portuguese with Core Text (now `measure.swift`),
Russian and French in similar ways. Make it part of `l10n.py validate`: a
list of the tight keys with their available width in points, failing when
a translation is wider. The length warning at 1.5 times English does not do
this. It flags ordinary Japanese sentences (91 warnings) and missed the
real overflows above. **Done** (The width check, above).

## Tooling

- **Done here:** `apple_terms.py` found no Brazilian Portuguese, because
  macOS keeps Safari's in `pt.lproj`; it now reads it, with a test.
- `l10n:terms` cannot see iOS-only strings: Shortcuts action names, Add to
  Home Screen, Open as Web App, the Shortcuts frameworks. Every language
  has those terms from memory, not checked.
- **Done:** the brief's `cd <worktree>` does not hold for a subagent, whose
  working directory resets; it says `mise -C <worktree> run l10n …` now.
- **Done:** `%lld%%` equal to English was a false "is the English text"
  warning.
- **Open:** the no-break space inside "Apple TV": Chinese used it in 221
  strings; Korean, Russian and French did not. Decide once.
- A shell that reads `~/.zshenv` puts Homebrew's older Bun first, and
  `mise run loader` then fails with "lockfile had changes". Scripts that
  run `merge` and `loader` in a loop need `zsh -f` or Bun first on `PATH`
  (`docs/testing.md`, Toolchain, says the same of `lint:ts`). **Done:**
  `scripts/bun-pinned.sh` says so when it happens.
- **Open:** `l10n:terms` still cannot see iOS-only strings (above).

## English source

- **Counts with no plural variants:** `%lld On`, `%lld Changed`,
  `%lld blocked`, `%@ rules`, `%lld days left`, `%lld Steps`,
  `Sent to %lld phones`, `You can have up to %lld profiles`,
  `Pages matching %lld patterns`; in the panel `{0} bookmarks`, `{0} pages`,
  `{0} sites`, `{0} lines`, `{0} engines`, `{0} selected`, `Adds {0}`,
  `Skips {0}`, `Keeps {0} already here`, `{0} cues`, `{0} steps entered`.
  Translators wrote "Label: N" to avoid a wrong form. Make them plural
  entries. **Done,** except `%@ rules`, whose number arrives already
  formatted ("12,345 rules"), so the catalog has no number to choose a form
  by; passing the count instead loses the grouping. **Done** for `%@
  rules` on `feat/panel-language-tables`: passing the count does not lose
  the grouping. `String(localized:)` formats `%lld` with the locale, so
  against the compiled catalog `\(rules) rules` reads "12.345 Regeln",
  "12 345 правил" and "1 правило". Both places now pass the count to the
  existing `%lld rules`, the `%@ rules` key is gone, and `lint:strings`
  fails on a `.formatted()` count in a localized string. Found on the way:
  "%lld scripts, %lld style sheets" in an extension's details has two
  counts in one string, which needs substitutions that `l10n.py` does not
  read yet. **Done** on the same branch without them: one plural string
  per count (`%lld scripts`, `%lld style sheets`) and a keyed pattern that
  joins them with the place and the world
  (`extensions.contentScript`), in all twelve languages. Russian now reads
  "2 скрипта, 5 таблиц стилей" where it read "Скриптов: 2, таблиц стилей:
  5".
- **Counts dropped into sentences:** the panel's `counted()` puts "3
  bookmarks" into "{0} will leave Save for Later" and "{0} will be
  deleted…", which cannot agree in gender or number. **Done.**
- **Done.** The old remote's Menu button: "Menu closes" and "Click to hide
  it, Menu to stop"; everywhere else it is Back.
- **Swapped texts:** "Its file is missing…" (in the extensions screen) and
  "Its files are missing…" (userscripts), and the two "Deleting it also
  deletes…", look swapped. **Not swapped:** the code says each is right.
- **Done.** "…choose Block Ads in the page menu": the row is "Block Ads on
  This Site".
- **Done.** "%@ wants to use this browser as a remote" reads backwards.
- **Done.** "Lock After applies to profiles with a PIN" leaves out pattern
  locks.
- **Bare keys used once** that would mistranslate if reused: "Earlier",
  "Later" (only the subtitle delay). They need comments. **Done.**
- **Unclear without the code:** "This page can't be cleared" (overlays),
  "Does nothing on a TV" (Apple TV), "Sends the release page", "the run
  unfolds in place" (Tab History), "%@ answered %lld." (an HTTP status),
  "Back then goes to %@", "Address with %@", "Off until you turn them on",
  and the panel's home network text, "…someone who can change traffic on
  it could." (could what?). **Done.**
- **Near duplicates:** "Cookie banners not answered" and "…left alone";
  "Block Ads & Trackers" and "Block Ads and Trackers"; "Reset Site" and
  "Reset Sites"; "Check for Update" (phone) and "Check for Updates" (TV);
  the Siri phrases "Search ${applicationName}" and "Search in
  ${applicationName}". **Done** where they mean the same; the Reset and
  Siri pairs differ on purpose.
- **One key, two roles:** "Save for Later" (action and list), "Read Aloud"
  (command and Settings header), "Dark" and "Light" (a page menu row and a
  Reader theme, which gendered languages agree differently), "%lld On"
  (userscripts and extensions). **Done;** Light had only the theme's role.
- "Hold play/pause" is lowercase (**Done**); "Couldn't save Save for
  Later" reads oddly (**Open**).
- The panel's import text names Safari ("exported from Safari, Chrome or
  Firefox"), while DESIGN.md says the app never says Safari. Decide, and
  make the rule and the text agree.
- "Yandex" stays Latin in Russian by the brief; a Russian reader expects
  "Яндекс".

## Carried over from the pilot

- Words matched on web pages or in Siri's text are hard-coded for English
  and Turkish: `PageOffers.phrases`, the "dot" and "nokta" of
  `SpokenInput`, `BookmarkFiles.favoritesFolderNames`. Move them to data
  per language. **Done** (`feat/l10n-page-words`): one file per language
  in `BrowserCore/PageWords/`, read in every language at once, with the
  play overlay's labels and the consent banner's words that Reading keeps;
  sources, empty lists and what was left in code in
  [`2026-12-03-page-words-per-language.md`](2026-12-03-page-words-per-language.md).
- **The phone panel carries every language** in `Panel/app.js`: 1,247,656
  bytes (365,369 gzipped) with the eleven tables, against 846,850 with
  Turkish alone. Each language adds 34 to 55 KB (11 to 14 KB gzipped). Send
  a phone only its own table. **Done** (The phone's own table only,
  above): 0.84 to 0.87 MB per phone.
- `Loader/site` changed again: publish the public loader with the next
  release.
- "Web Browser" appears literally in two panel strings.
- Website Language still lists en-GB, en-US and tr-TR first. **Done**
  (`feat/l10n-page-words`): all 26 by name in the menus' language, after
  Automatic, which already names the TV's language
  (`WebsiteLanguage.ordered`).
- `mise run screenshots` forces English and finds five controls by label.

## Not seen on screen in any language

Alerts, the phone panel on an iPhone, the profile picker and PIN pad, All
Tabs, Reader, the player, the link menu and the install sheets. German had
a wider pass (Settings pages, Share, Website Settings); the nine had the
five screens above. The clean-up looked again at the page menu in all
twelve languages and at the toolbar and the tab switch (Before and after);
the strings it changed elsewhere (Settings rows, Share, the phone panel's
counts) were checked by the lint and the tests, not on screen.
