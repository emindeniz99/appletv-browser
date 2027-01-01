# What the 0.9.0 walkthrough found unclear

The [walkthrough](../../research/2026-12-23-walkthrough-0.9.0.md) listed what
was broken and what a viewer could not read. This is the second kind.

| Before | Now |
| --- | --- |
| A list of choices opened on its first row | It opens on the current choice ([bug](../../bugs/2026-12-23-choice-lists-open-on-the-first-row.md)) |
| Five texts named This Site | They name Website Settings, and the string lint knows the old name ([bug](../../bugs/2026-12-23-text-names-this-site-now-website-settings.md)) |
| Nine kinds of segment between the settings of General, with no help | A section of their own, "Segments to Skip", and a line for each, on the phone too |
| Global Privacy Control's and HTTPS-Only's text stood under Block All Cookies | Each stands beside its own row while that has the focus, on the phone too |
| "Open as App" did nothing visible | "Always Open as App", and a toast says what changed ([bug](../../bugs/2026-12-24-open-as-app-says-nothing.md)) |
| Turkish listed "İtaliano" | "Italiano" ([bug](../../bugs/2026-12-23-language-names-capitalised-by-the-apps-language.md)) |
| Pair a Phone: a centred second line, two widths, an address cut at its hyphen, "This build has no public page" | One left edge and one width, the address whole, "This version of Web Browser offers only Home (private network)." |
| RESTORE, DELETE NOW, CANCEL | Restore, Delete Now, Cancel ([bug](../../bugs/2026-12-24-restore-dialog-in-capitals.md)) |
| Another profile opened after a deletion without a word | "Kids was deleted. Me is open now." ([bug](../../bugs/2026-12-24-deleting-the-open-profile-says-nothing.md)) |
| "cooking with dot art" could not be searched | A search row under Go to ([bug](../../bugs/2026-12-24-spoken-address-offers-no-search.md)) |
| A stream from the phone took the page's title and site | Its file's name and its own host ([bug](../../bugs/2026-12-24-sent-stream-named-after-the-page.md)) |
| A typed `.mpd` address had nothing to play it | Play Video, as over an HLS address ([bug](../../bugs/2026-12-24-typed-dash-address-shows-file-names.md)) |

## Proposed, not built

**Open on the phone while "Who's browsing?" is up** closes the picker and
loads the page in the profile being left. The picker should stay and the phone
should hear "The TV is busy, try again", as it does once a card is chosen and
the switch runs
([bug](../../bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md)):
nobody has said yet whose browser the page is for. The place is
`PhoneRemote.whenFree`, which closes whatever screen is up and already leaves
the native player alone with that notice; the picker needs the same line. Every
command that goes through it then follows. The other way, keeping the page for
the profile chosen next, was turned down for phones in the same bug: with two
phones it may not be meant for that profile.

## Left

- The Turkish names of some kinds of segment could be misread. The owner chose
  five new ones on 2027-01-01: Mola veya İntro, Karşılıksız Tanıtım veya Kendi
  Reklamı, Merak Uyandıran Giriş veya Selamlama, Konudan Sapma, and Beğen ve
  Abone Ol Hatırlatması.
- The translations of the new texts have been read by no native speaker.
- After a choice in App Language the focus still comes back on another row.
