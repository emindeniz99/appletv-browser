# Localization follow-ups (2026-12-02)

German shipped as the pilot on 2026-12-01. French, Spanish, Italian,
Portuguese (Brazil), Dutch, Russian, Japanese, Korean and Simplified
Chinese shipped on `feat/l10n-nine`, each translated by its own agent from
[`l10n/TRANSLATOR-BRIEF.md`](../../l10n/TRANSLATOR-BRIEF.md). This note
keeps what the ten translators reported and what a pass over five screens
in each language found, for the clean-up branch that follows. Nothing below
is fixed yet unless it says so.

The translators' measuring scripts are beside this note, in
[`2026-12-02-localization-follow-ups/`](2026-12-02-localization-follow-ups/):
`width.py` (Spanish: SF Pro widths from the font file),
`where.py` (Spanish: where a string's English appears in the code) and
`ja-style-check.py` (Japanese: the glossary's punctuation and word rules).
The Brazilian Portuguese width check became
[`scripts/l10n/measure.swift`](../../scripts/l10n/measure.swift), which
measures with Core Text, CJK fallback included, and has tests.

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

## Layout: fix the row, then restore the labels

1. **Page menu, Pointer Mode row.** Label and value did not fit in German,
   Portuguese, Italian, Japanese, Russian, Spanish and French, and Dutch is
   borderline at 26 characters. The translators bent the label to make it
   fit: Italian "Navigazione", Russian "Навигация", Japanese "操作方法",
   Spanish "Modo", Portuguese "Ponteiro" and French "Pointeur" (the value
   then repeats the label), German "Smart-Fokus" for the value. Fix the row
   (the value under the label, or a smaller value), then ask for the literal
   label back in each language.
2. **Sidebar tab switch.** "Private %lld" overflows in Japanese with ten or
   more private tabs (about 250 pt per segment at Callout size), in other
   languages with high counts, and in the Narrow sidebar design option.
3. **Toolbar's "Private" beside the host.** Long in Korean and Japanese
   (above).
4. **Phone panel round keys.** "Toolbar" wraps in Portuguese, Italian and
   French, "Select" in French.
5. **Address field beside the open sidebar.** About 24 characters for the
   placeholder, fewer for a private tab's label and host together.

## A width check in the lint

Three translators measured label widths before any build: Spanish from the
font file (`width.py`), Portuguese with Core Text (now `measure.swift`),
Russian and French in similar ways. Make it part of `l10n.py validate`: a
list of the tight keys with their available width in points, failing when
a translation is wider. The length warning at 1.5 times English does not do
this. It flags ordinary Japanese sentences (91 warnings) and missed the
real overflows above.

## Tooling

- **Done here:** `apple_terms.py` found no Brazilian Portuguese, because
  macOS keeps Safari's in `pt.lproj`; it now reads it, with a test.
- `l10n:terms` cannot see iOS-only strings: Shortcuts action names, Add to
  Home Screen, Open as Web App, the Shortcuts frameworks. Every language
  has those terms from memory, not checked.
- The brief's `cd <worktree>` does not hold for a subagent, whose working
  directory resets; it should say `mise -C <worktree> run l10n …`.
- `%lld%%` equal to English is a false "is the English text" warning.
- The no-break space inside "Apple TV": Chinese used it in 221 strings;
  Korean, Russian and French did not. Decide once.
- A shell that reads `~/.zshenv` puts Homebrew's older Bun first, and
  `mise run loader` then fails with "lockfile had changes". Scripts that
  run `merge` and `loader` in a loop need `zsh -f` or Bun first on `PATH`
  (`docs/testing.md`, Toolchain, says the same of `lint:ts`).

## English source

- **Counts with no plural variants:** `%lld On`, `%lld Changed`,
  `%lld blocked`, `%@ rules`, `%lld days left`, `%lld Steps`,
  `Sent to %lld phones`, `You can have up to %lld profiles`,
  `Pages matching %lld patterns`; in the panel `{0} bookmarks`, `{0} pages`,
  `{0} sites`, `{0} lines`, `{0} engines`, `{0} selected`, `Adds {0}`,
  `Skips {0}`, `Keeps {0} already here`, `{0} cues`, `{0} steps entered`.
  Translators wrote "Label: N" to avoid a wrong form. Make them plural
  entries.
- **Counts dropped into sentences:** the panel's `counted()` puts "3
  bookmarks" into "{0} will leave Save for Later" and "{0} will be
  deleted…", which cannot agree in gender or number.
- **The old remote's Menu button:** "Menu closes" and "Click to hide it,
  Menu to stop"; everywhere else it is Back.
- **Swapped texts:** "Its file is missing…" (in the extensions screen) and
  "Its files are missing…" (userscripts), and the two "Deleting it also
  deletes…", look swapped.
- "…choose Block Ads in the page menu": the row is "Block Ads on This Site".
- "%@ wants to use this browser as a remote" reads backwards.
- "Lock After applies to profiles with a PIN" leaves out pattern locks.
- **Bare keys used once** that would mistranslate if reused: "Earlier",
  "Later" (only the subtitle delay). They need comments.
- **Unclear without the code:** "This page can't be cleared" (overlays),
  "Does nothing on a TV" (Apple TV), "Sends the release page", "the run
  unfolds in place" (Tab History), "%@ answered %lld." (an HTTP status),
  "Back then goes to %@", "Address with %@", "Off until you turn them on",
  and the panel's home network text, "…someone who can change traffic on
  it could." (could what?).
- **Near duplicates:** "Cookie banners not answered" and "…left alone";
  "Block Ads & Trackers" and "Block Ads and Trackers"; "Reset Site" and
  "Reset Sites"; "Check for Update" (phone) and "Check for Updates" (TV);
  the Siri phrases "Search ${applicationName}" and "Search in
  ${applicationName}".
- **One key, two roles:** "Save for Later" (action and list), "Read Aloud"
  (command and Settings header), "Dark" and "Light" (a page menu row and a
  Reader theme, which gendered languages agree differently), "%lld On"
  (userscripts and extensions).
- "Hold play/pause" is lowercase; "Couldn't save Save for Later" reads
  oddly.
- The panel's import text names Safari ("exported from Safari, Chrome or
  Firefox"), while DESIGN.md says the app never says Safari. Decide, and
  make the rule and the text agree.
- "Yandex" stays Latin in Russian by the brief; a Russian reader expects
  "Яндекс".

## Carried over from the pilot

- Words matched on web pages or in Siri's text are hard-coded for English
  and Turkish: `PageOffers.phrases`, the "dot" and "nokta" of
  `SpokenInput`, `BookmarkFiles.favoritesFolderNames`. Move them to data
  per language.
- **The phone panel carries every language** in `Panel/app.js`: 1,247,656
  bytes (365,369 gzipped) with the eleven tables, against 846,850 with
  Turkish alone. Each language adds 34 to 55 KB (11 to 14 KB gzipped). Send
  a phone only its own table.
- `Loader/site` changed again: publish the public loader with the next
  release.
- "Web Browser" appears literally in two panel strings.
- Website Language still lists en-GB, en-US and tr-TR first.
- `mise run screenshots` forces English and finds five controls by label.

## Not seen on screen in any language

Alerts, the phone panel on an iPhone, the profile picker and PIN pad, All
Tabs, Reader, the player, the link menu and the install sheets. German had
a wider pass (Settings pages, Share, Website Settings); the nine had the
five screens above.
