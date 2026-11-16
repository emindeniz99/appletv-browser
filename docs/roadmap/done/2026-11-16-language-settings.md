# Website Language and App Language, apart

The owner's Apple TV runs in English with region UK, and websites open in
English because the browser tells them the TV's language. Both what sites
are told and the menus' language followed the app's `AppleLanguages`, so one
could not change without the other
([research](../../research/2026-11-16-language-settings.md)). Built on
2026-11-16, branch `feat/languages`, as the owner decided after the
research: WebKit's override SPI for websites, one website language, both
applied at the next launch with a Quit Now button. The rules are in
[`engine.md`](../../engine.md#languages).

- **Settings > General > Website Language:** Automatic (the TV's language,
  named in the row) or one of 26 languages with their region, the app's own
  two first. Sites get it in every request and in `navigator.language` and
  `navigator.languages` of pages, frames and workers, private tabs
  included. WebKit sends only one language, so the setting is one, not the
  ordered list first asked for.
- **App Language:** Automatic, English or Türkçe, each named in itself. It
  writes the app's `AppleLanguages`, which the system reads at launch.
- **Quit Web Browser Now** shows while either differs from what the
  running app uses, under a note on each row that it takes effect the next
  time the app opens. It goes to the Home screen the way the TV button
  does, so everything the background path saves is saved, then ends the
  process: the tabs come back and the next launch logs no crash.
- Extensions' `i18n.getAcceptLanguages` answers the website language.
- Both are the TV's settings, not a profile's: in the device's suite, not
  on the phone's Settings list and not in backups, like the phone remote's
  switches ([`storage.md`](../../storage.md#what-lives-where)).

Checked by `LanguagesTests` and `ExtensionTests` in BrowserCore and the UI
tests `LanguageTests`. The TV checks are
[`device-checklist.md`](../../device-checklist.md) item 75.

Commits: `e8800735` (BrowserCore), `d08793f7` (the settings and Quit Now),
`a0cb03af` (extensions), and the docs commit after them.
