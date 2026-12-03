# The icon in the app: Closest, glass, 2026-12-03

Status: built on the branch `feat/icon-closest-glass`, not merged. The
merge waits for the owner's yes.

The owner leaned to [round 4](2026-12-02-name-and-icon-round4.md)'s
Closest, glass: a blue compass dial with a thin glass ring on a navy tile,
the needle leaning north-west. This note says how it went into the app and
what the app looks like on the simulator's home screen, beside round 4's
stub app of the same icon.

## What was built

- **Both image stacks are Closest, glass.** App Icon (the home screen's
  400 × 240, at 1x and 2x) and App Icon - App Store (1280 × 768) each have
  five layers, back first: Back, Dial, Ticks, Needle, Glass. These are the
  five SVG layers round 4's `draw.py` draws for this icon, and the five
  that round 4's stub carried on the home screen. The globe's stack had
  three.
- **The Top Shelf images** (1920 × 720 and the wide 2320 × 720, 1x and 2x)
  are the navy back stretched to the width with the dial in the middle, as
  the globe's were. `docs/icon.png` is the icon flat at 800 × 480.
- **One command draws them all:** `mise run icon`
  (`scripts/icon/build.py`). It takes the parts `draw.py` lists for
  `closest-glass`, so nothing is drawn or exported by hand. The globe's
  generator, `scripts/icon/render.swift` and `build.sh`, is gone; the
  globe can be drawn again from commit `a359a87`.
- **The safe zone is checked when the icon is drawn.** At 400 × 240 no
  layer above the back has a pixel in the corners the home screen rounds
  off (a radius of 43 px, 18% of the height, as round 4 measured). Solid
  shapes stay inside `draw.py`'s margin of 104 px of 1280 × 768 (32.5 px
  here): the dial 36 px from the nearest edge, the ticks 43, the needle 75.
  The dial's soft shadow and the glass highlight are never solid, so only
  the corner rule holds them. Round 4's "about 62%" is the scale of a tile
  at rest, not a crop: the whole asset is drawn smaller.
- **`mise run lint:icon`** fails on a wrong pixel size, a missing or stale
  layer, a missing scale, or alpha in the back layer or a Top Shelf image
  ([`testing.md`](../testing.md#the-app-icon)). Measured on 2026-12-03:
  `actool` compiled a 2x layer drawn at 400 × 240 without a word.
- **Smaller:** the brand asset folder went from 13 MB to 3.9 MB, as
  `oxipng` recompresses every PNG losslessly.
- **DESIGN.md** says what is ours and what is close to Safari's
  ([The app icon](../../DESIGN.md#the-app-icon)), and "What we do not copy"
  no longer lists the compass.

### How the SVG layers become PNGs

| Way | For | Against |
| --- | --- | --- |
| Headless Chrome (chosen) | It drew round 4's stubs and pictures, so the app carries the pixels the owner judged. Full SVG: gradients, blur, clipping | Needs Google Chrome. About 15 s an image on a busy Mac, so four run at once: 4 minutes for the 20 images |
| WebKit in a Swift script (runner-up) | Ships with macOS | Another engine than the one the owner judged; a run loop and snapshot code to write and keep |
| librsvg (`rsvg-convert`) | A fast command | A new Homebrew tool; not installed here |
| Drawing again in CoreGraphics, as `render.swift` did | Needs only Xcode | A second copy of `draw.py`'s shapes, which would drift from it |

The PNGs are committed, so a build needs none of these tools.

## On the home screen

Built in Debug (`mise run build:sim`) and installed on a pool simulator,
Apple TV 4K (2nd generation), tvOS 27.2, slim, Xcode 27.2. Round 4's
`stubs.py` built its Closest, glass stub again from the committed SVGs
(Chrome 158), so the two sit side by side on one screen.

The dock's row: Settings, the app and the stub. With Settings focused, the
app is at rest; with the app focused, just installed, its static Top Shelf
image fills the screen:

![Settings focused, then Web Browser focused with its Top Shelf image](2026-12-03-icon-in-the-app/home-dock.png)

The row below the dock, on the home screen's own background: Settings and
five copies of the stub fill the dock (tvOS 27 puts six there), the app
and a second copy of the stub sit below. The app focused, Dark:

![Dark: the dock's row of Settings and stubs; below it Web Browser focused and the stub at rest](2026-12-03-icon-in-the-app/home-dark.png)

Light, the same:

![The same two rows on Light](2026-12-03-icon-in-the-app/home-light.png)

The comparison, Dark above Light, at the scale of round 4's
[`home-focused.png`](2026-12-02-name-and-icon-round4/home-focused.png):
round 4's own picture of the stub, then today's stub and the app focused,
then the stub and the app at rest:

![Round 4's stub, today's stub and the app, focused and at rest, on Dark and Light](2026-12-03-icon-in-the-app/compare.png)

What the pictures show:

1. **The app looks the same as round 4's stub.** Cropped to the middle of
   the tile from the full screenshots (`ffmpeg`'s `psnr` and `ssim`), the
   app and the stub match to a PSNR of 91 dB (Dark) and 96 dB (Light)
   focused, SSIM 1.000, and 55 dB, SSIM 0.9997, at rest, where the two
   tiles sit at different places on the background. Beside round 4's
   picture there is no difference to see.
2. **In the dock's row, Dark and Light look the same.** The background
   there is the focused app's Top Shelf; only the rows below show the home
   screen's own Dark or Light grey, as round 4 found.
3. **The app's Top Shelf image fills the screen; the stub's did not.**
   Focused in the dock, the app's navy image with the dial fills the
   screen behind the dock. The stub shows its back in a panel in the
   middle, most likely because `stubs.py` draws the 5:3 back into the
   wide image without stretching it, leaving the sides transparent. That
   would explain round 4's sixth finding.
4. Focused in the row below, the app's name shows under the tile, with
   the blue dot tvOS puts on a new app. In the dock's row no name shows.

## How these were made

    mise run icon
    mise run build:sim -- <sim-udid>
    python3 -I docs/design/2026-12-02-name-and-icon-round4/stubs.py <out-dir> closestglass
    python3 -I docs/design/2026-12-03-icon-in-the-app/screens.py <shots-dir>

The simulator came from the pool. The stub went in after the app, and for
the second layout four copies of it, with their own IDs, went in before the
app was installed again, so the app landed in the row below. Light was set
in the simulator's Settings > General > Appearance and set back to Dark.
[`screens.py`](2026-12-03-icon-in-the-app/screens.py) crops the full
screenshots (it lists the ones it needs) into the four pictures through
round 1's `render.py`. Afterwards the app and every stub were uninstalled
and the simulator released.

Remote presses went through `axe`. Several times the first press after a
pause was dropped, so every step was checked on a screenshot before the
next.

## Where the globe still is

- [`webby-guide.md`](../webby-guide.md), Webby's original README kept as
  its guide: it shows `docs/icon.png` (from a path that does not resolve in
  `docs/`) and describes Webby's own generator. Left as it is.
- Round 4's `draw.py` reads the globe's layers from the app's stack for its
  "Current" column, and `stubs.py`'s "Current" stub copies the app's brand
  assets. Drawing round 4's sheets again now fails on the missing Middle
  and Front layers, and a "Current" stub would carry the compass. Round
  4's committed pictures are unchanged.
- The notes of rounds 1 to 3 and the done item for the rename describe the
  globe as the current icon. They are dated records; left as they are.
- Settings' first page shows the SF Symbol `globe` as the app's picture
  (`Browser/UI/SettingsView.swift`). It is not the app icon, but it echoes
  the globe. Unchanged: a compass symbol there is the owner's choice, and
  the `safari` symbol is Safari's own.
- The phone panel and the loader (`Packages/BrowserCore/PhonePanel`,
  `Packages/BrowserCore/Sources/BrowserRemote/Panel`,
  `Packages/BrowserCore/Loader`) carry no copy of the app icon on main: no
  favicon, touch icon, manifest icon or inline picture. Not touched; if
  one is added, it should come from `scripts/icon/build.py`.
- The README shows no icon, and `mise run screenshots` takes no picture
  of the home screen.

## Not checked

- The parallax under a tilt. `axe` sends key presses, not touches on the
  remote's surface, so the five layers were never seen moving apart.
- A real TV: the panel's colour, HDR, and the icon from across a room.
- The App Store stack (1280 × 768) on any screen. Only `actool` and the
  lint read it.
- The Top Shelf extension's own rows over the static image, with
  favourites saved.
