# Top Shelf layouts: rows and carousel

Asked for by the owner on 2026-11-12, after seeing the first Top Shelf on
the TV: the 16:9 favourites read as "huge buttons"; sites should be small
and Continue Watching big, with both layouts kept and chosen from the state.
Branch `feat/top-shelf-layouts`. Described in
[`storage.md`](../../storage.md#icloud-and-top-shelf).

- **One decision.** `ShelfContent.make` (BrowserCore) takes Settings > Top
  Shelf (Automatic, Rows, Carousel), the PIN and Guest rule and whether there
  are videos and favourites, and returns empty, rows or a carousel. The app
  calls it to know which pictures to draw; the extension calls it with the
  same saved data to build the shelf. Automatic: the carousel while
  something is to continue, the rows otherwise. Carousel with nothing to
  continue shows the favourites as the carousel.
- **Rows.** Continue Watching in `.hdtv` tiles with `playbackProgress`,
  favourites in `.square` tiles, the icon at 150 of 400 points.
- **Carousel.** `TVTopShelfCarouselContent`, actions style. Play opens the
  page and plays its video from where it stopped (`resume=1` on the shelf
  link, the start page's Continue Watching path, also after a cold launch
  and behind the profile picker); More Info opens the page only. In the rows,
  Play/Pause on a video tile resumes it the same way.
- **Pictures.** A video's is its page's snapshot when an open normal tab has
  the page (`ShelfSnapshot`), else its site's tile; the carousel's are
  1920 × 1080 JPEGs with the title, site, progress bar and minutes left drawn
  in. Only what the layout shows is drawn.
- **Setting.** `settings.topShelf` in the profile's keep suite, on the TV's
  Settings > Appearance and on the phone, in backups; English and Turkish.

## What tvOS did, seen in the tvOS 27.2 simulator

- **Mixed shapes work.** One `TVTopShelfSectionedContent` with a `.hdtv`
  section and a `.square` section draws each in its own shape
  (`01-rows-with-continue-watching.png`). But every shape is drawn at the
  shelf's full height, about 480 of 1,080 points: a square tile is narrower
  than a 16:9 one, not lower, and a square-only shelf has the same height
  (`02-rows-without-continue-watching-automatic.png`). `.poster` is narrower
  still (`08-alternative-rows-poster-favorites.png`). No shape makes a site
  smaller in height; the square keeps the shape of an app icon, with the
  icon small in the middle. Poster is the alternative if square still reads
  too big.
- **The actions carousel draws no text.** Over the picture it shows only
  Play, More Info, the page dots and the arrows at the middle of both edges
  (`04-carousel-favorites-full-screen.png`,
  `06-carousel-continue-watching-full-screen.png`). Title, `contextTitle`,
  `namedAttributes` and `duration` never showed, and the carousel item has
  no `playbackProgress`; so the picture carries the caption, centred in the
  upper part, away from the buttons and arrows.
- **The details style showed the picture alone**, no buttons and no
  details, even after swiping up and moving down
  (`07-alternative-carousel-details-style-full-screen.png`); it is not used.
- **tvOS keeps a picture by its file name.** A picture drawn again under the
  same name kept showing the old one, so names carry a drawing version and
  what the picture shows.
- **A white page hid the row's progress bar** (tvOS draws it in white): the
  bottom of a snapshot tile is darkened.
- **Play resumes.** Play in the carousel opened the page and the native
  player started at the saved position.
- Guest showed the app's default picture (`09-guest-or-pin-empty.png`).

Screenshots (simulator, 3840 × 2160) are not in the repository.

Not checked: the TV itself (device checklist item 63); a profile with a PIN
(it takes the same `clear()` path as Guest, tested in the package); Play from
a cold launch or behind the profile picker (the app was running in the
background when Play was pressed); Play/Pause on a video tile of the rows;
and the phone's Settings page showing the new row.

Commits: `9803dfe` (the docs), `3e1e48e` (the layouts, the setting and
Play), and the docs commit that adds this file.
