# Share: Open In, groups, notes and a larger QR code

Asked for by the owner on 2026-11-15, branch `feat/share-open-in`: Open in
Infuse and Open in YouTube belong in Share, not in the page menu's offers
area, and Share should do what Safari's share menu does where tvOS allows
it. The rules are in [`DESIGN.md`](../../../DESIGN.md) (The toolbar: Share;
The page menu) and [`engine.md`](../../engine.md) (The page menu; Share).

What tvOS allows, checked in the tvOS 27.2 SDK: SwiftUI's `ShareLink` is
`@available(tvOS, unavailable)`, `UIActivityViewController` is
`__TVOS_PROHIBITED` and `UIPasteboard` is `API_UNAVAILABLE(tvos)`. So there
is no system share sheet, no AirDrop, no Copy and no Messages from an app on
Apple TV. Share stays the app's own menu, with no row that cannot work.

- **Open In.** Open in YouTube and Open in Infuse left the page menu for
  Share's third group. They hand the page to another app rather than act on
  it. They show only while they work: YouTube on a YouTube video page with
  the app installed, Infuse when it is installed and the page's video has
  an http(s) address. Infuse's row joins a moment after the menu opens,
  with focus left where it is. Code: `ShareMenu` (BrowserCore),
  `ShareMenuModel`, `BrowserViewController.presentShareMenu`.
- **The page menu's offers area holds only actions on the page**: the
  site's Skip Intro, Skip Recap, Skip Ad and Next Episode, and the stopped
  redirect's two rows. `PageOffer` lost its two app cases; each offer now
  carries a `rank` for the list's order, so a new offer (the blocked-page
  row on `feat/blocked-page-says-so`) is one case, one rank, one row in
  `pageOfferRows` and one action in `runOffer`.
- **Groups.** This page (Add Bookmark, Add to Favorites), send (Send to
  Phone, QR Code), Open In, with a divider between groups as the page menu
  has. Safari's share sheet keeps the same three apart.
- **Remove from Share** (owner's request during the work, 2026-11-15). On
  a saved page Add Bookmark reads Remove Bookmark and Add to Favorites
  reads Remove from Favorites, in the same places, as Safari does. Remove
  from Favorites keeps the bookmark; Remove Bookmark takes the favourite
  with it and says so under its name. Code: `LibraryStore.remove` and
  `toggleFavorite`, called from `BrowserViewController.share`; the start
  page and the Library views are untouched.
- **Reasons under dimmed rows.** "Guest keeps no bookmarks", "Only for web
  pages". A dimmed row with no reason left the viewer guessing (DESIGN.md:
  an action that cannot happen says why).
- **Send to Phone names the phone** before it is pressed: "To <name>" for
  one connected phone, "To 2 phones", or "No phone connected" when it will
  open Phone Remote instead (`PhoneRemote.connectedPhoneNames`).
- **The QR code screen** is one centred column: the code up to 560 pt (was
  440 pt beside the text), the address under it, "Scan the code with your
  phone's camera to open this page.", and Done.
- **The phone remote.** The phone's panel has no copy of Share or the page
  menu; its screen list reads them from the TV's accessibility tree. Each
  Share row now has its name as its label and its note as its value, so
  the list shows them on two lines. Nothing else on the phone changed.

Turkish: Yer İmini Kaldır, Favorilerden Kaldır, Yer İmlerinden kaldırıldı,
Favorilerden de kaldırır, Misafir yer imi saklamaz,
Yalnızca web sayfaları için, Alıcı: %@, %lld telefona, Bağlı telefon yok,
Bu sayfayı açmak için kodu telefonunuzun kamerasıyla okutun.

Screenshots, before and after, English and Turkish, of Share, the QR
screen and the page menu: outside the repository, in the owner's design
references (`share-2026-11-15`).

Tests: package `ShareMenuTests` (new: which rows show, Remove on a saved
page, their notes, where focus starts) and `PageControlTests.order` (no app offers);
`SidebarTests.testShareMenuAndOpenButtons` (the groups' order, Send to
Phone's note, no Open In rows on a page without a video),
`SidebarTests.testShareAddsThenRemovesTheBookmarkAndFavorite` (add a
favourite, remove it from Favorites, remove the bookmark) and
`PlaybackHardening.testOpenInInfuseHandsOverTheVideo` (the row is in Share
with its note and not in the page menu).

Not verified: Infuse and the YouTube app themselves (the simulator has
neither; the test opener stands in), the Open in YouTube row on screen (the
test server is not a YouTube host; `ShareMenuTests` covers when it shows),
a phone's name in the row (the simulator's only connection was agent
access, which shows as "To Phone"), the QR code scanned by a phone from
across a room, and the accessibility text sizes.

Commits: `7ee6aee` (Open In, groups, notes, phone name), `eec42c2` (Remove
Bookmark and Remove from Favorites), `7bdcaf4` (the QR code screen), and
the docs commit after them.
