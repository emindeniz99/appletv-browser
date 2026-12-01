# German glossary

The words the German translation uses for the app's features and for
Apple's own controls. A term marked **Apple** is the one Apple uses in German
tvOS 27.2 or Safari 27 (looked up with `mise run l10n:terms -- de "<term>"`,
which reads the strings on the Mac and in the tvOS simulator runtime). A term
marked **ours** has no Apple counterpart and was chosen for the app; keep it
everywhere it appears, in the catalogs, the phone panel and the loader.

## Address and tone

- **du**, never Sie. Apple's German tvOS and Safari say du ("Drücke die
  Tasten … auf deiner Siri Remote", TVSettings; "Möchtest du diese Tabs
  wirklich schließen?", Safari).
- Imperatives in the du form: "Wähle", "Drücke", "Tippe", "Gib … ein".
- Button and row labels: infinitive or noun, no full stop ("Tab schließen",
  "Lesezeichen hinzufügen").
- A UI name quoted inside a sentence takes German quotation marks:
  „Für später speichern“. A label that is only the name has none.
- An ellipsis after a word has a no-break space before it, as in Apple's
  German ("Verlauf löschen …", Safari): ` …`.
- **das Apple TV** for the device, where English says "the TV" or "the Apple
  TV". A television set is **der Fernseher** (Apple: "TV-Gerät").

## Apple's controls

| English | German | Source |
| --- | --- | --- |
| Siri Remote | Siri Remote (die) | Apple, TVSettings |
| clickpad | Klickpad | Apple, TVSettings |
| touch surface | Berührungsoberfläche | Apple, TVSettings |
| Select (the clickpad's press) | „Auswählen“ | ours; Apple names no button for it |
| Back | Zurück | Apple |
| Play/Pause | Wiedergabe/Pause | ours, after the TV app's player |
| TV button | TV-Taste | Apple, TVSettings |
| Home Screen | Home-Bildschirm | Apple, TVSettings |
| Top Shelf | Top Shelf | Apple, TVSettings |
| Click Only | Nur Klicken | Apple, TVSettings |
| Tap to Click | Klicken durch Tippen | Apple, macOS trackpad |
| Settings | Einstellungen | Apple |
| General | Allgemein | Apple |
| Appearance | Erscheinungsbild | Apple, TVSettings |
| About | Info | Apple, TVSettings |
| Accessibility | Bedienungshilfen | Apple, TVSettings |
| Privacy | Datenschutz | Apple |
| Advanced | Erweitert | Apple, Safari |
| Dark, Light | Dunkel, Hell | Apple, TVSettings |
| Automatic | Automatisch | Apple, TVSettings |
| On, Off | Ein, Aus | Apple, TVSettings |
| Turn On, Turn Off | Einschalten, Ausschalten | ours (Apple uses Aktivieren/Deaktivieren for buttons that enable a feature) |
| Cancel, Done, OK | Abbrechen, Fertig, OK | Apple |
| Allow, Don't Allow | Erlauben, Nicht erlauben | Apple, Safari |
| Not Now | Später | Apple |
| Save | Sichern | Apple, Safari |
| Delete, Remove | Löschen, Entfernen | Apple |
| Reset | Zurücksetzen | Apple, TVSettings |
| Default | Standard | Apple, TVSettings |
| Rename | Umbenennen | Apple |
| Sign In | Anmelden | Apple |
| Password | Passwort | Apple, TVSettings |
| Picture in Picture | Bild-in-Bild | Apple, PineBoard |
| Keyboard, Dictation | Tastatur, Diktierfunktion | Apple, TVSettings |

## Safari's words

| English | German | Source |
| --- | --- | --- |
| Tab, Tabs, New Tab, Close Tab | Tab, Tabs, Neuer Tab, Tab schließen | Apple, Safari |
| Private tab, Private Browsing | Privater Tab, Privates Surfen | Apple, Safari |
| Bookmarks, Favorites, History | Lesezeichen, Favoriten, Verlauf | Apple, Safari |
| Start Page | Startseite | Apple, Safari |
| Home Page | Homepage | Apple, Safari |
| Reader, Show Reader, Hide Reader | Reader, Reader einblenden, Reader ausblenden | Apple, Safari |
| Sidebar | Seitenleiste | Apple, Safari |
| Toolbar | Symbolleiste | Apple, macOS |
| Share | Teilen | Apple |
| Website Settings | Website-Einstellungen | Apple, Safari |
| Content Blockers | Inhaltsblocker | Apple, Safari |
| Extensions | Erweiterungen | Apple, Safari |
| Profiles, Profile | Profile, Profil | Apple, Safari |
| Pop-ups | Pop-ups | ours (Safari's "Pop-Up-Fenster" is too long for a row) |
| Clear History | Verlauf löschen | Apple, Safari |
| Find on Page | Auf der Seite suchen | Apple, Safari for iOS (not in the Mac's strings) |
| Request Desktop Website | Desktop-Website anfordern | Apple, Safari for iOS |
| Hide Distracting Items | Ablenkende Objekte ausblenden | Safari 18 for iOS, unsure: not in the Mac's strings |
| Untitled | Ohne Titel | Apple, Safari |

## The app's own features

| English | German | Note |
| --- | --- | --- |
| Web Browser | Web Browser | the app's name: never translated |
| Smart Focus | Intelligenter Fokus | ours; Apple keeps "Smart" in some German names (Smart-Stapel) and says "intelligent" in others. "Smart-Fokus" (2026-12-01) was short only to fit the page menu's row beside its value; the row now puts a value that does not fit under the name (2026-12-02) |
| Pointer, Pointer Mode | Zeiger, Zeigermodus | ours |
| Read Aloud | Vorlesen | ours |
| Read Aloud (the Settings section of the voice) | Vorlesen | ours; its own key (`settings.readAloud.header`) since 2026-12-02, so it can be the feature's name, not the command |
| Save for Later (the command: Share, the held menus) | Für später speichern | ours; since 2026-12-02 the list has its own key (`savedPages.title`), so the command can read as one |
| Save for Later (the list: the sidebar, the start page, its panel) | Für später | ours |
| Saved for Later | Für später gespeichert | ours |
| Dark Pages | Dunkle Seiten | ours |
| Ad Blocking | Werbeblocker | ours |
| Block Ads and Trackers | Werbung und Tracker blockieren | ours |
| Block Ads on This Site (page menu) | Werbung hier blockieren | ours; the longer phrase was cut off in the page menu |
| Allow Redirects on This Site (page menu) | Weiterleitungen hier erlauben | ours; "Weiterleitungen auf dieser Website erlauben" measures 566 pt, where the row holds 500, and was cut (the lint's width check, 2026-12-02) |
| Search or enter website (address field) | Suchen oder Website | ours; Safari's "Suchbegriff oder Websitenamen eingeben" is cut off beside the sidebar |
| block lists | Filterlisten | ours, as uBlock Origin's German says |
| My Filters | Meine Filter | ours |
| Userscripts | Userscripts | ours; the word German users of Tampermonkey and Greasemonkey know |
| Add-ons | Add-ons | ours |
| Phone Remote | Telefon-Fernbedienung | ours |
| Pair, paired | koppeln, gekoppelt | Apple's word for Bluetooth pairing |
| This Site | Diese Website | ours |
| Native Player | Integrierter Player | ours |
| Site's Player | Player der Website | ours |
| Hide Sticky Bars | Fixierte Leisten ausblenden | ours |
| Hide an Element | Element ausblenden | ours |
| Answer Cookie Banners | Cookie-Banner beantworten | ours |
| Continue Watching | Weiterschauen | ours |
| Recently Closed | Zuletzt geschlossen | ours, after Apple's "Zuletzt gelöscht" |
| Recently Deleted | Zuletzt gelöscht | Apple, Photos |
| Guest | Gast | ours |
| Library (on the phone) | Bibliothek | ours, as Firefox's German says |
| Diagnostics Log | Diagnoseprotokoll | ours |
| Remote Controls Guide | Bedienungsanleitung | ours |
| Open on TV | Open on TV | the Shortcut's name: not translated |
| Shortcut, Shortcuts | Kurzbefehl, Kurzbefehle | Apple, iOS |
| Skip Intro, Skip Recap, Skip Ad, Next Episode | Intro überspringen, Rückblick überspringen, Werbung überspringen, Nächste Folge | ours |
| Strict Security | Strenge Sicherheit | ours |
| HTTPS-Only | Nur HTTPS | ours |
| Referrer, Origin Only | Referrer, Nur Ursprung | ours |
| website, site | Website (die) | Apple |
| page | Seite; web page: Webseite | Apple |
