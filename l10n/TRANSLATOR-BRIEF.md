# Translator brief

You translate Web Browser for Apple TV into **one** language, `<lang>`: one
of `fr`, `es`, `it`, `pt-BR`, `ja`, `nl`, `ko`, `zh-Hans`, `ru` (the codes
the String Catalogs use). Other agents translate the other languages at the
same time, so you write two files and nothing else:

- `l10n/<lang>.json`: the work file with your answers.
- `l10n/glossary/<lang>.md`: your glossary.

You do not run `merge`, and you do not edit the catalogs, the panel's or the
loader's `languages/` folders, the Xcode project, the README or any code.
The coordinator merges the languages one at a time after you hand back.

## Read first

1. `docs/localization.md`: where text lives, the commands, what the lint
   checks, the layout limits.
2. `l10n/glossary/de.md`: the German glossary. Yours has the same sections
   and terms.
3. `DESIGN.md`, "Long labels" (under Panels and Settings), and the
   overview at the top: the app follows Apple's design language and never
   says "Safari".
4. `AGENTS.md`: commit rules and the privacy rules (no site names beyond
   well-known ones, no personal data).

## Set up

Work in your own worktree of `main` (after `feat/l10n-languages` is merged):

```bash
git -C <repo> worktree add <your-worktree> -b feat/l10n-<lang> main
mise -C <your-worktree> trust
mise -C <your-worktree> install
mise -C <your-worktree> run l10n -- export <lang>
```

A subagent's working directory goes back to where it started after each
call, so a `cd` does not hold: name the worktree in every command with
`mise -C <your-worktree>` (and `git -C`). The commands below leave it out
for short.

No build, simulator or lock is needed. `mise run l10n:terms` reads tvOS's
own strings only while some tvOS simulator is booted (the pool usually keeps
one); without one it still reads Safari's. Do not claim or boot a simulator
for it.

## Steps

1. **Glossary first.** For every term in `l10n/glossary/de.md`, look up
   Apple's word:

   ```bash
   mise run l10n:terms -- <lang> "Find on Page" "Reader" "Siri Remote" "Top Shelf" "Clickpad" "Home Screen"
   mise run l10n:terms -- <lang> --contains "Are you sure"    # how Apple addresses the user
   ```

   Take Apple's term where it has one, and write where it came from. Decide
   the form of address as Apple's tvOS does in your language (German uses
   du; check yours with the `--contains "Are you sure"` lookup) and keep it
   throughout. For a term Apple does not use, choose one and mark it "ours".
   Save the glossary as `l10n/glossary/<lang>.md` before translating, and
   add to it as you decide new words.

2. **Translate in batches.** The work file is about 480 KB; do not read it
   whole.

   ```bash
   mise run l10n -- todo <lang> --count 150      # the next 150, with English, Turkish and the comment
   ```

   Write the answers to a JSON file in your scratchpad, keyed by the id in
   brackets, then fill them in:

   ```json
   {
     "766a01e7": "…",
     "46baf1d8": {"plural": {"one": "%lld …", "other": "%lld …"}}
   }
   ```

   ```bash
   mise run l10n -- fill <lang> <scratchpad>/answers-01.json
   ```

   `fill` prints each problem at once (a lost placeholder, a wrong plural
   case). Fix it in the next batch file; a later answer for the same id
   replaces the earlier one. Repeat until `todo` says `0 of 1869 left`.

3. **Validate.**

   ```bash
   mise run l10n -- validate --file l10n/<lang>.json --warnings
   ```

   It must say 0 errors. Read every warning: "is the English text" is fine
   for a name or a word your language borrows (German kept "Tabs", "Name",
   "Pop-ups"); a length warning on a short label is worth shortening (see
   the limits below); on a sentence it is usually fine.

4. **Commit** the two files only, then hand back:

   ```bash
   git add l10n/<lang>.json l10n/glossary/<lang>.md
   git commit -m "feat(l10n): translate the app into <Language>" -m "…" -m "Co-Authored-By: <your model> <attribution email>"
   ```

## Rules for the text

- **Never translate**: placeholders (`%@`, `%lld`, `%1$@`, `%s`, `%%`,
  `{0}`, `${applicationName}`, `${favorite}`), the app's name "Web
  Browser", "Open on TV" (a Shortcut's name), "Apple TV", "iCloud",
  product and site names (YouTube, Infuse, GitHub, AdGuard, uBlock Origin,
  Google, Wikipedia), URLs and example hosts (`example.com`,
  `https://www.example.com/search?q=%@`), file names and extensions
  (`manifest.json`, `.user.js`), and code (`||ads.example^`,
  `example.com##.banner`, `@@`, `// ==UserScript==`, `@name`,
  `.banner { display: none }`). In the panel, `%s` in the search engine
  strings is text the user types: keep it exactly once.
- **Reordering**: give the arguments numbers when your order differs from
  English (`%2$@ … %1$lld`). The validator fails plain specifiers whose
  types end up in another order.
- **Plurals**: answer exactly the cases the work file shows for your
  language (Russian one, few, many, other; Japanese, Korean and Chinese
  other only; French, Spanish, Italian and Portuguese one, many, other).
  Every case keeps the number's specifier, "one" included: in Russian it
  also covers 21, 31 and so on. A one-form language may answer a plain
  string instead.
- **"The TV"** in the panel and the loader means the Apple TV. German says
  "das Apple TV" throughout.
- **Short labels**: the page menu is 536 pt wide with one line per row, a
  label and its value together; the address field beside the open sidebar
  shows about 24 characters. Settings rows may wrap.
- **Punctuation**: your language's quotation marks around a UI name inside
  a sentence; Apple's convention for the ellipsis (German puts a no-break
  space before "…"; check `mise run l10n:terms -- <lang> "Clear History…"`).
  A value inside parentheses keeps the capitals it has as a choice
  ("Standard (Nach einem Klick)").
- **One key, two places**: an English key can label two things. "Save for
  Later" is both the Share menu's action and the sidebar's list. Pick a word
  that reads right in both; when the comment does not say where a string
  shows, `git grep -n -F '"<English>"' Browser Packages` finds it.
- **Keep the plain style** of the English: short, specific, no marketing.

## What the German pilot taught

German took 11 minutes by the session clock to fill all 1,869 strings, in
ten batches of 130 to 250 read with `todo`, and about 15 minutes more to
check it on screen, change 14 strings and fix the ellipsis in 47. Budget more for a language far
from English and Turkish, and for building the glossary first (German's was
written alongside).

What went wrong, so you need not repeat it:

1. **Words cut off on screen.** "Suchbegriff oder Website eingeben" (the
   address field), "Werbung auf dieser Website blockieren" and "Intelligenter
   Fokus" (page menu rows) did not fit. They became "Suchen oder Website",
   "Werbung hier blockieren" and "Smart-Fokus". Keep those three short in
   your language from the start.
2. **One term, two spellings.** The phone's Library was "Mediathek" in one
   string and "Bibliothek" in others until a later batch caught it. Write
   each new term into your glossary the moment you choose it, and search
   your earlier answers before you choose.
3. **A key with two roles.** "Für später speichern" read as an action in the
   sidebar's list of places; "Für später" works for both.
4. **Ellipsis spacing.** 47 strings used a plain space before "…", where
   Apple's German has a no-break space.
5. **Noisy warnings.** At 1.3 times English the length warning flagged 256
   strings; it now flags above 1.5 times. German ends with 75 of them, none cut
   off on the screens checked, and 53 "English text" warnings
   for words German shares with English. Look at each warning on a short
   label; a sentence that wraps is fine.

## Hand back

Report: the strings answered (1,869), errors (must be 0) and warnings left,
with the ones you kept on purpose; the form of address you chose and where
Apple uses it; terms you were unsure of; the time it took. The coordinator
then runs, for your language only:

```bash
mise run l10n -- merge <lang>
mise run loader
mise run lint
git rm l10n/<lang>.json      # the catalogs and languages/ now hold it
```

and builds and looks at the screens in `docs/localization.md`.
