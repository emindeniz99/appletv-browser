# Localization

The app and the phone remote ship in twelve languages: English, Turkish,
German, French, Spanish, Italian, Portuguese (Brazil), Dutch, Russian,
Japanese, Korean and Simplified Chinese. This page says where text lives, how
a new string gets its translations, how a language is added, and what the
lint checks. What is left to clean up is in
[`2026-12-02-localization-follow-ups.md`](research/2026-12-02-localization-follow-ups.md).

## Where text lives

| Place | File | Strings (2026-12-01) |
| --- | --- | ---: |
| The app and Top Shelf | `Browser/Resources/Localizable.xcstrings` | 1,116 (13 with plural cases) |
| Siri phrases | `Browser/Resources/AppShortcuts.xcstrings` | 12 |
| The local network prompt | `Browser/Resources/InfoPlist.xcstrings` | 1 |
| The phone remote's panel | `Packages/BrowserCore/PhonePanel/src/strings.ts` (English), `src/languages/<lang>.ts` | 705 |
| The phone remote's loader | `Packages/BrowserCore/Loader/src/loader.ts` (`EN`), `src/languages/<lang>.ts` | 35 |

That is 1,869 strings and about 11,300 English words. Alerts built in code,
Top Shelf's two titles and the Settings descriptions the TV sends the phone
all come from `Localizable.xcstrings`.

The app's name is in none of them: it is `APP_DISPLAY_NAME` in
`Config/App.xcconfig`, and strings take it as an argument. Two panel strings
name it in the text ("That file is not a Web Browser backup" and the newer
backup message), so a rename edits those two keys in every
`languages/<lang>.ts`.

The loader picks the language, for its own text and for the panel's, from
the phone's with `pickLanguage` (`Loader/src/language.ts`): the tag itself,
then a language with the same base (`de-AT` reads German, `pt-PT`
Brazilian Portuguese). Traditional Chinese never reads Simplified; it
reads English. The loader carries its own tables. The panel carries none:
the TV sends a phone the panel and that one language's table, which the
loader checks against its pin ([`remote.md`](remote.md#the-loader),
[`2026-12-03-panel-language-tables.md`](design/2026-12-03-panel-language-tables.md)).

App Language in Settings offers every localization the bundle has, so a new
language needs no code. Each is listed by its own name, capitalised by its
own rules (`AppLanguage.ownName`): by the menus' language, Turkish made
Italian "İtaliano". Website Language lists its 26 languages by their
names in the menus' language, after Automatic, which names the TV's; none
comes first (English and Turkish did until 2026-12-03).

### Text that stays English on purpose

- **The diagnostics log.** Its lines are for finding bugs, not for reading
  on the TV (README, Strings).
- **Words the app matches on web pages and in Siri's text.** These are not
  translations of the app's text; [Words matched on pages](#words-matched-on-pages)
  says where they live.
- **Vendored code.** AdGuard's pop-up blocker, Readability and Autoconsent
  keep their own text.
- **The README's screenshots.** `mise run screenshots` launches the app with
  `-AppleLanguages (en)`, and `BrowserUITests/ReadmeScreenshots` finds five
  controls by their English label, so it cannot run in another language as
  it is.

## Words matched on pages

Some words are not shown but matched: a site's Skip Intro, Skip Recap,
Skip Ad and Next Episode buttons and the countdown after them, a player's
Play label and its Pause and Close labels, the word for the dot in a
spoken address, Safari's name for its Favorites folder in an exported
bookmarks file, and a consent banner's words for cookies and privacy. They
live in `Packages/BrowserCore/Sources/BrowserCore/PageWords/<lang>.json`,
one file per language, read by `PageWords` in BrowserCore.

Every list is read in every language at once: a German site says "Intro
überspringen" whatever the app's language is, Siri's language is set apart
from the app's, and a bookmarks file comes in the language of the Mac that
exported it. Each match stays whole (a page control's name, a play label, a
folder's name), except the privacy words, which are found inside a bar's
text, and the spoken dot, which counts only when the result is an address.

Each word comes from a product's own localized strings (the Apple TV app,
Safari, Chromium, Shaka Player, Video.js, Jellyfin, Apple's dictation
commands) or from two skip extensions by different authors. A list with no
confirmed word is empty, and the file's `sources` says why for each list.
The sources, the empty lists and the alternatives are in
[`2026-12-03-page-words-per-language.md`](research/2026-12-03-page-words-per-language.md).
No native speaker has read them.

## The tools

`scripts/l10n/l10n.py` (`mise run l10n -- <command>`) does all of it with the
standard library. A translator works on one file, `l10n/<lang>.json`, so
translators of different languages never edit the same file.

| Command | What it does |
| --- | --- |
| `mise run l10n -- export <lang>` | writes `l10n/<lang>.json`: every string with its id, place, key, comment, English, Turkish and an empty answer of the right shape (plural cases are the language's own). Answers already in the file are kept. |
| `mise run l10n -- export <lang> --missing` | only the strings the language does not have yet |
| `mise run l10n -- todo <lang> --count 150` | the next untranslated entries, compact, to read in a batch |
| `mise run l10n -- fill <lang> <answers.json>` | writes `{"<id>": "<text>"}` answers into the work file and checks each one |
| `mise run l10n -- validate --file l10n/<lang>.json [--warnings]` | the work file's errors and warnings |
| `mise run l10n -- merge <lang>` | the work file into the three catalogs, `languages/<lang>.ts` of the panel and the loader, both `languages/index.ts`, and the project's knownRegions. It refuses a file with errors. Run twice, it changes nothing. |
| `mise run lint:strings` (`l10n.py validate`) | every shipped language in every place; part of `mise run lint` |
| `mise run l10n:terms -- <lang> "<English>" …` | how Apple translates a term, from Safari's strings on the Mac and, while a tvOS simulator is booted, tvOS's own (`scripts/l10n/apple_terms.py`) |

After a merge, `mise run loader` rebuilds the panel, writes each
language's table to `BrowserRemote/Panel/strings/<lang>.json` and
rebuilds the loader with the tables' pins; the TV serves all of them, and
`lint:loader` fails until it has run. The public copy of
the loader (`Loader/site`) changes with them and is published again with the
next release, as with any panel change.

The catalogs are written as Xcode writes them (keys sorted, two-space indent,
`" : "`), so a merge adds lines and moves none. `git diff --patience --stat`
shows only insertions for a new language; git's default diff pairs a few
closing braces differently and shows them as changed.

## What the lint checks

`lint:strings` reads the shipped languages from knownRegions (all but Base
and English) and fails on:

- a string with no translation, an empty one, or one not marked translated,
  in any catalog, the panel or the loader. `strings-sync.sh` adds new
  strings with English only, so a new string fails the lint until every
  shipped language has it.
- format specifiers that differ from English in type (`%@`, `%lld`), a
  missing or extra argument, or reordered arguments without numbers (`%2$@`
  before `%1$lld` is fine; `%@ … %lld` swapped is not). A literal `%%` must
  stay where English has one.
- `${applicationName}`, `${favorite}` and `{0}` placeholders that differ from
  English. Siri drops a phrase without `${applicationName}`.
- plural cases that are not exactly the language's CLDR categories: one and
  other for German, Dutch and Turkish; one, many and other for French,
  Spanish, Italian and Portuguese; one, few, many and other for Russian;
  only other for Japanese, Korean and Chinese. The table is in `PLURALS`,
  and a test compares it with the system's ICU.
- a language present in a catalog or a `languages/` folder but missing from
  knownRegions, or the reverse.
- a shipped language the README does not name in both its first paragraph
  and its Strings section (lines are joined first, so a wrapped name
  counts).
- a localized string in the app's code that interpolates
  `….formatted()`: a count turned into text, whose plural form the
  catalog cannot choose ([Counts](#counts)).
- a shipped language with no `PageWords/<lang>.json`, a file that lacks a
  list English's file has, a list with no source (or, when empty, no
  reason), or a file for a language not in knownRegions.
- a place on the TV that the panel, the loader or the app's own Localizable
  text names and the app does not have. A path such as "Settings > Phone
  Remote > Pair a Phone" starts at a page of `SettingsPage`
  (`Browser/UI/SettingsView.swift`), every later name is a label of the
  Localizable catalog, and each language's text holds that language's
  labels from the catalog (the word Settings itself may be inflected, as
  Russian does). A name the app fills in (`%@`) ends a path. A path in the
  same sentence as "the Apple TV's" is tvOS's own Settings app and is not
  checked. A path from Website Settings names that panel and rows the app
  shows. "The menu", which went in design stage 6d, and "This Site" used as
  the name of the panel now called Website Settings, fail outright. The
  phone's "Not paired" page sent people to it until 2026-12-17
  ([`2026-12-16-unpaired-page-names-a-removed-menu.md`](bugs/2026-12-16-unpaired-page-names-a-removed-menu.md)),
  and the TV's own text named "Settings > Userscripts" and "Settings >
  Extensions" after both became rows of General
  ([`2026-12-17-tv-text-names-moved-settings-pages.md`](bugs/2026-12-17-tv-text-names-moved-settings-pages.md)).
- a label wider than the place that draws it on one line, in English or
  any shipped language. `TIGHT` in `l10n.py` lists those places with the
  room each has; `measure.swift` measures every label in one run, in the
  system font at the weight tvOS draws (Body is SF Medium 29 pt), with
  `%lld` as "100". The rooms come from the layout code: a page menu row's
  name has 400 pt (536 less the padding, the checkmark and symbol columns
  and the gaps), 371 pt beside a chevron, 148 pt in Top and Bottom's half
  row, and each may shrink to 80%, so the check allows 500, 464 and 185.
  The address field beside the open sidebar is 442 pt on the simulator,
  which leaves 355 pt for its placeholder. German's "Werbung auf dieser
  Website blockieren" measures 502 pt and was cut on screen. A place that
  moves a long value under its name, or shows a shorter form (the tab
  switch), is not listed.

The width check needs `xcrun swift`, as `lint:swift` needs `xcrun`; the
whole `validate` takes about half a second. It warns, without failing, on
a translation that is the English text where Turkish has its own;
`-- --warnings` lists them. There is no length warning: the 1.5 times
English rule flagged 635 strings across nine languages, most of them
sentences that wrap, and the width check now covers the places that do not
wrap.

## A new string

1. Add the English in code, run `bash scripts/strings-sync.sh` (or build in
   Xcode), or add the key to the panel's `en` table or the loader's `EN`.
2. For each shipped language: `mise run l10n -- export <lang> --missing`,
   answer the few new entries (`todo`, then `fill`, or edit the file),
   `mise run l10n -- merge <lang>`, then delete `l10n/<lang>.json`.
   Turkish can also be typed into the catalog in Xcode as before.
3. `mise run loader` if the panel or the loader changed, then
   `mise run lint`.

## Counts

A string with a number in it varies by plural, in the catalogs and in the
panel, even where English says the same for one and many ("%lld blocked"):
French, Spanish, Italian and Portuguese make the participle agree, and
Russian has one form for 2 to 4 and another for 5 on.

- In a catalog, English gets one and other (Vary by Plural in Xcode), and
  each language its CLDR cases (`PLURALS`).
- Interpolate the number itself: `String(localized: "\(rules) rules")`.
  The catalog then picks the form, and `String(localized:)` still groups
  the digits by the locale ("12.345 Regeln", "12 345 правил"; measured on
  2026-12-03 against the compiled catalog). `\(rules.formatted())` hands
  the catalog text, the key `%@ rules`, with no number to choose a form
  by; `lint:strings` fails on it in the app's code.
- In the panel's `en`, a count sits on one line,
  `key: { one: '{0} page', other: '{0} pages' },`, and takes the number:
  `t(key, count)`. `plural.ts` picks the form with `Intl.PluralRules`. The
  language tables hold the same object.
- The number goes into the sentence that counts it: "{0} pages will leave
  Save for Later". A counted phrase ("3 pages") dropped into another
  sentence cannot agree with it.
- Two counts in one line need two plural strings and a pattern that joins
  them, as an extension's content script does: `%lld scripts`, `%lld style
  sheets` and `extensions.contentScript` ("%1$@, %2$@, %3$@%4$@", which
  Japanese writes with 、). A catalog string chooses its form by one
  number, and `l10n.py` reads no substitutions.
- One key per role. Where one English word has two roles that a language
  names differently, each role has its own key and a comment: the command
  Save for Later and the list (`savedPages.title`), Dark in the page menu
  (`pageMenu.dark`) and the Reader theme, Read Aloud the command and the
  Settings section, the Userscripts and Extensions rows' "%lld On".

## A new language

1. Add its plural rule and name to `PLURALS` and `NAMES` in
   `scripts/l10n/l10n.py` if missing (the ICU test then checks the rule).
2. Write `l10n/glossary/<lang>.md` from `l10n/glossary/de.md`.
3. Translate as `l10n/TRANSLATOR-BRIEF.md` says, into `l10n/<lang>.json`.
4. The coordinator merges, one language at a time:
   `mise run l10n -- merge <lang>`, `mise run loader`, `mise run lint`,
   delete `l10n/<lang>.json`, add the language to the README's first
   paragraph and Strings section, and commit. Merging one at a time keeps
   the knownRegions list and both `languages/index.ts` free of conflicts.
5. Write `PageWords/<lang>.json` from `en.json` ([Words matched on
   pages](#words-matched-on-pages)): each word from a source, an empty list
   with its reason where none is confirmed. `lint:strings` fails until it
   exists.
6. Build for a simulator and look at the screens below in the language.

## Seeing a language on screen

Launch the build with agent access in the language and read or capture the
screens:

```bash
WB_AGENT_REMOTE=<your-file> mise run wb -- launch --sim <udid> -- -AppleLanguages "(de)" -AppleLocale de_DE -settings.showHints NO
mise run wb -- ui                       # every label on screen, in the language
mise run wb -- key playpause            # the toolbar; again, the sidebar
mise run wb -- press sidebar.settings   # Settings; settings.page.<name> for a page
xcrun simctl io <udid> screenshot shot.png
```

`wb -- key menu` closes the whole Settings panel, not one page; open it again
for the next page. `wb -- press` on a destructive Settings row runs it
without the confirmation alert, so alerts cannot be captured this way.

## Known layout limits

Measured with German on 2026-12-01 and the nine others on 2026-12-02
(tvOS 27.2 simulator; the table per language is in the follow-ups note):

- **The address field beside the open sidebar** shows about 24 characters
  of its placeholder. Safari's German "Suchbegriff oder Websitenamen
  eingeben" is cut; the app says "Suchen oder Website". In a private tab
  the word "Private" goes where it would cut the host (Japanese and Korean
  cut it, and the host was cut in the middle in Russian, Japanese, Korean
  and Chinese, before 2026-12-02).
- **The page menu** is 536 pt wide. A row's name has about 400 pt and may
  shrink to 80% before it is cut, so "Werbung auf dieser Website
  blockieren" (502 pt) is "Werbung hier blockieren". A value goes under
  the name when the two do not fit on one line (2026-12-02), so Pointer
  Mode and Smart Focus keep their full names.
- **The tab switch** shows a side's count alone where its name does not
  fit: Japanese's Private side from ten tabs, Dutch's at a hundred in the
  narrow sidebar.
- **Settings rows** move a long value under the label and wrap a long label
  to two lines, as DESIGN.md (Long labels) says. Nothing was cut there.
- **The phone panel does not grow with each language** (2026-12-03). The
  TV sends a phone the panel, 807 KB, and its own language's table, 34 to
  62 KB: 0.84 to 0.87 MB per page load, where every table inside `app.js`
  made 1.30 MB. A new language adds a table to the app and a pin to the
  loader, and nothing for a phone that does not read it.

Not seen on screen in any language yet: the phone panel on an iPhone,
alerts, the profile picker and PIN pad, All Tabs, Reader, the native
player's menus, the link menu, the install sheets and the Remote Controls
Guide.
