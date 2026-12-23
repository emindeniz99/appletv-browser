# App Language in Turkish lists "İtaliano"

Status: fixed (f58ac994)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2
simulator, Debug build of main `3bf48350`. Seen once.

With the app in Turkish, Settings > General > App Language lists Italian as
"İtaliano", with a dotted capital. In English the same row reads
"Italiano". A language's own name should follow its own spelling.

**Cause (read in the code).** `LanguageSettings` asks each language for its
own name and then calls `localizedCapitalized`, which capitalises by the
app's language. In Turkish "i" becomes "İ". `ReadAloudVoices` calls it on
names that are already in the app's language, which is right.

**Fix.** `AppLanguage.ownName` capitalises with the language's own rules, so
Turkish and Azerbaijani keep their dotted capital and Italian gets none.

`LanguagesTests` has the names;
`LanguageTests/testLanguagesKeepTheirOwnNamesUnderTurkishMenus` reads the list
under Turkish menus.
