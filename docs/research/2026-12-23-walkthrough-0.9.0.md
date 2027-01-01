# An owner's walkthrough of 0.9.0

Date: 2026-12-23. An agent used the app in the simulator with the Siri
Remote's buttons and a paired phone, went through what 0.9.0 brought, and
wrote down what was broken, confusing or ugly. Nothing in the app was
changed. The form follows the
[walkthrough of 2026-12-17](2026-12-17-new-user-walkthrough.md).

## Setup

- **Build:** Debug, main at `3bf48350`: 0.9.0 (About says so) and the two
  fixes merged after it, for Dark Pages and for deleting the open profile.
  The released build itself was not run.
- **Simulator:** one Apple TV from the pool, tvOS 27.2, slim, fresh install.
- **Remote:** `axe key` for presses, `axe type` for text.
- **Phone:** the TV's own page in a desktop browser at a phone's size, on
  the loopback address, paired with the typed code.
- **Launch flags:** only `-WBTestSponsorBlock`, for the stub server's
  skips. The Turkish and German looks opened pages by link, because `axe`
  typed wrong letters on the Turkish keyboard.

## Findings

"How often" counts tries in this run. A cause in a bug file was read in the
code, not proved with a test.

| Rank | Finding | Where | How often |
| --- | --- | --- | --- |
| broken | A DASH film that has ended cannot be played again: the player opens and closes within a second, until Reload ([bug](../bugs/2026-12-23-dash-film-ends-at-once-when-played-again.md)) | Play Video, page 58 | 3 of 3; an MP4 starts over, 1 of 1 |
| broken | A page without a title takes the last page's name in the sidebar and in History ([bug](../bugs/2026-12-23-untitled-page-keeps-the-last-pages-title.md)) | JSON answers, same site | 3 of 3 |
| broken | Leave This Site is a square with an arrow and no words once the tab has a branch ([bug](../bugs/2026-12-23-leave-this-site-button-has-no-label.md)) | Tab History | 2 of 2; without a branch the label shows, 2 of 2 |
| broken | "N blocked" starts from the last site's number after a typed address ([bug](../bugs/2026-12-23-blocked-count-carries-to-a-typed-address.md)) | page menu | 2 of 2 |
| broken | Resetting the zoom moves the focus to Latest from This Site, and a second Select opens the feed ([bug](../bugs/2026-12-23-zoom-reset-moves-focus-to-the-feed-row.md)) | page menu, sites with a feed | 2 of 2 |
| confusing | Lists of choices open on the first row, not the current choice: 25% for a zoom of 175% ([bug](../bugs/2026-12-23-choice-lists-open-on-the-first-row.md)) | Settings | 3 of 3 lists |
| confusing | Select on a page video that is paused with the system's controls hides the controls and does not play it. Play Video works | page 59 | 3 of 3 presses, one page load; not filed |
| confusing | Select on a DASH video in the page shows a crossed-out play sign. Nothing says that Play Video in the toolbar plays it ([bug](../bugs/2026-12-24-select-on-a-dash-video-does-nothing.md)) | page 58 | 1 of 1 |
| confusing | A typed `.mpd` address opens as a run of file names, with no Play Video. Only the phone's Play Stream Address plays it, and its hint names video files and HLS (the hint is [known](../roadmap/done/2026-12-22-dash-films.md#left)) | address field | 1 of 1 |
| confusing | A stream sent from the phone plays under the title and host of the page behind it | player, phone's Media tab | 1 of 1 |
| confusing | Open on the phone while the TV shows "Who's browsing?" closes the picker and opens the page in the profile being left. The Select meant for the other profile then follows a link on that page ([bug](../bugs/2026-12-24-phone-open-closes-the-profile-picker.md)) | profile picker | 2 of 2 |
| confusing | After Done in the find bar the focus is on Page Menu and the highlight starts near the top of the screen, not at the match | Find on Page, JSON and Wikipedia | 2 of 2 looks |
| confusing | Open as App reads like a command and is a switch: Select opens nothing and says nothing, and the tile looks the same | favourite's held menu | 1 of 1 |
| confusing | The nine kinds under Skip Sponsored Segments look like settings of their own and have no line of help: "Sponsor", "Hook or Greetings", "Filler Tangent" | Settings > General | always |
| confusing | "This Site can choose differently" names a screen now called Website Settings ([bug](../bugs/2026-12-23-text-names-this-site-now-website-settings.md)) | Settings > Reading | always |
| confusing | Global Privacy Control has no line beside it; its text stands under Block All Cookies and does not name it | Settings > Privacy | always |
| polish | "cooking with dot art" offers Go to cookingwith.art and no row that searches for the words | search screen | 1 of 1, typed |
| polish | In Turkish, "Ara veya Giriş" (Intermission or Intro) can be read as "Search or Sign In", "Kanca" (Hook) is a hook for fishing, and "Ücretsiz" (Unpaid) means free of charge. A native speaker should look | Settings > General | always |
| polish | Turkish lists Italian as "İtaliano" ([bug](../bugs/2026-12-23-language-names-capitalised-by-the-apps-language.md)) | App Language | seen once |
| polish | RESTORE, DELETE NOW and CANCEL are in capitals; other dialogs are not | Recently Deleted | 1 of 1 |
| polish | With a feed row, the page menu's bottom edge touches the edge of the screen | page menu | each time |
| polish | Pair a Phone: the second line of the Home choice is centred under a left-aligned one, the address breaks at its hyphen, and "This build has no public page" means nothing to a viewer | Pair a Phone | 1 of 1 |
| polish | Collapse All shows while every row is already folded | JSON viewer | 1 of 1 |
| polish | Deleting the open profile opens the other one without a word | Profiles | 1 of 1 |

Known and seen again: a dark logo stays dark under Dark Pages (test page
13l), and a wide page draws at 175% before the automatic fit takes it to
110% ([`engine.md`](../engine.md)). Once, about half a minute after a load
and just after Done in the find bar, the article showed at the large size
for a moment; three more tries did not show it.

After a start page tile's held menu closed, holding Select on a tile did
nothing or acted wrongly. That comes from `axe`'s key presses, not from the
app: with the simulator's remote the menu opened four times of four
(`HeldMenuTests/testATilesMenuOpensAgainAfterItClosed`, 2026-12-24;
[the same effect before](../bugs/2026-11-14-select-lost-after-held-menu.md)).

Not seen: a film that stands still before its end, and a page left dimmed
after Find. Both are fixed on main (`ab215352`, `39f530a7`).

![Tab History with Leave This Site in focus](2026-12-23-walkthrough-0.9.0/leave-this-site.jpg)
![Default Page Zoom as it opens](2026-12-23-walkthrough-0.9.0/zoom-list-first-row.jpg)

## What worked well

- **DASH:** page 58 played, showed its WebVTT subtitles, closed at its end
  and resumed at 0:16 after leaving at about 0:13. A public 12-minute film
  from the phone had its picture after about a second. Live, several parts
  and protected each said why in German.
- **Undo Skip:** in the page and in the native player, in the middle and at
  the very end, one of one each. The notice says where the button is.
- **JSON viewer:** folding, Collapse All, and Find opening row 183. The
  switch in Settings turned the viewer off and on.
- **Find on Page:** matches and counts on a long article were easy to see.
- **Open as App:** the site filled the screen, and Back raised the toolbar.
- **Typed "lichess dot org"** opened the site.
- **Dark Pages:** on and off at once on 5,000 rows, a long article lit up
  correctly, and a dark site was left alone.
- **Profiles:** PIN while adding, the lock on the phone after a switch,
  delete and restore with the PIN. A page sent from the phone at the moment
  of the switch opened in the new profile (one of one; the log does not
  prove that it arrived inside the switch).
- **First launch guide:** short, and closed with one press.
- **Turkish and German:** nothing untranslated and nothing cut by the app
  on the screens looked at.

## What was not tried

- Dictation (no microphone), swipes, and so the magnifier's movement: the
  lens opened, showed its hint and closed.
- Seeking a DASH film with the remote or the phone's slider.
- Undo Skip in the native player in Turkish and German, and the find bar's
  results in German.
- Settings pages Search, Appearance, iCloud and About, and each list inside
  Ad Blocking, Userscripts and Extensions.
- Real YouTube videos with real SponsorBlock data; speed, sound, and
  anything on an Apple TV. The Mac was busy, so slowness was not judged.
