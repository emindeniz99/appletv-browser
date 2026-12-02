# Name and icon, round 3: compass dials, 2026-12-01

Status: a proposal for the owner. Nothing in the app or the repository is
renamed or redrawn. Pick an icon, or ask for another round.

Round 4, E studied one part at a time and tried on the simulator's home
screen: [`2026-12-02-name-and-icon-round4.md`](2026-12-02-name-and-icon-round4.md).

After [round 2](2026-12-01-name-and-icon-round2.md) the owner wrote: "let
it be close to Safari, we are not putting it in the App Store anyway. Think
more, let's make a beautiful design." So this round draws real compass dials,
with a bezel, a tick ring, a hub and a needle or a rose in two facets, in up
to five layers. The names are unchanged.

Recommended: **C, Brass rose**. Runner-up: **D, Moonrise**, the one to take
with Sofanaut.

Two things still hold, as advice. Every shape is drawn from scratch from
DESIGN.md's tokens and tints of them; nothing is traced from Apple's
artwork. And each concept keeps at least one clear difference from Safari's
icon, because the repository goes public on GitHub and Apple's trade dress
applies there, store or not.

## Twelve ideas

1. **Night glass**: a smoked-glass dial in the tvOS dark look, a coral needle.
2. **Clickpad**: the remote's pad is the dial; its four presses are the
   cardinal points, the select button is the hub.
3. **Brass rose**: round 2's wind rose on a paper card in a brass bezel, a
   ship's compass on a chart.
4. **Moonrise**: a compass rising behind the sofa like the moon.
5. **Ocean**: a blue dial and a classic needle, the nearest to Safari.
6. **Meridian**: a globe's meridians as the dial's face.
7. **Play needle**: a needle whose north half is a play triangle.
8. **Tilted dial**: a dial in perspective, the needle floating above it.
9. **Screen north**: a compass whose north mark is a small TV screen.
10. **Porthole**: a ship's porthole with brass bolts, the web as the sea.
11. **Pointer compass**: the app's pointer disc as the compass case.
12. **Star dial**: a night-sky dial with stars for ticks.

Not drawn: 7, because an upward triangle in a circle reads as Eject or
Upload; 8, because the tvOS parallax already floats a needle layer over a
flat dial, and an ellipse shrinks badly at the small size; 9, because the
screen is a dot at the small size; 10, because a round window with bolts
reads as a washing machine's door; 11, dropped in round 2 for reading as a
window with a dial; 12, folded into 4.

## Six drawn, three finished

Each concept is five SVG layers on the App Store canvas (1280 × 768),
written by [`draw.py`](2026-12-01-name-and-icon-round3/draw.py): the back,
the dial, the ticks (or the rose, or the sofa), the needle (or the rose) and
a glass highlight. Each layer is its own so the parallax pulls the needle off
the dial and slides the glass over both. The needle and the dial cast soft
shadows: Apple's icon guide asks for none, which matters less outside the
store.

![Six compass dials, own look and Safari-near, at rest, focused and small](2026-12-01-name-and-icon-round3/contact-sheet.png)

| Concept | Group | Difference from Safari | Small, across a room | State |
| --- | --- | --- | --- | --- |
| A, Night glass | Own look | Dark metal and smoked glass, a coral and silver needle, upright | A dark watch on a dark tile; it nearly vanishes on the Dark home screen, and it is close to Apple's own Compass app on iPhone | Drawn, not finished |
| B, Clickpad | Own look | A graphite pad on coral orange, beads for the four presses | A dark dial on orange; the remote joke needs a close look | Drawn, not finished |
| [C, Brass rose](2026-12-01-name-and-icon-round3/c-brass-rose.png) | Own look | A brass and paper ship's compass on a sea chart; a wind rose in place of a needle; no blue | A gold ring with a dark star: a ship's compass | Finished |
| [D, Moonrise](2026-12-01-name-and-icon-round3/d-moonrise.png) | Own look | A scene, not a dial alone: a gold rose rising behind a coral sofa at night | A gold compass over a red sofa | Finished |
| [E, Ocean](2026-12-01-name-and-icon-round3/e-ocean.png) | Safari-near | The tvOS dark tile in place of Safari's white one, a silver bezel, the needle upright where Safari's leans north-east | Safari. Someone glancing at the home screen would take it for Safari on a dark tile | Finished |
| F, Meridian | Safari-near | A teal globe for the face, on Nebula | A globe with a needle: a cousin of Safari. The meridians make the face busy | Drawn, not finished |

**C, Brass rose.** Reader's Sepia page with a sea chart's rhumb lines; a
brass bezel with a bevel; a paper card with a degree ring (every 5 degrees,
the eight winds longer, the cardinals longest) and a coral north mark in
place of a letter; the wind rose in two facets, north coral, the half-winds
gold; a brass pin; a faint glass. It looks made, not drawn, and no one would
take it for Safari. Fits **Kerte** best (a kerte is a point of the compass
card, and a rhumb, the lines behind it) and **Sofanaut**.

**D, Moonrise.** Night over the evening room of round 1, a few stars; a
compass with a soft gold halo, a brass bezel and a night-blue face, its rose
gold with a coral north; round 1's sofa in front, shaded, its cushions
meeting, a shadow on the floor. The coral of the needle and the sofa ties
them. Fits **Sofanaut** (your sofa, steering by its compass), and **Divan**,
**Canapé** and **Tenfoot**, the three sofa names.

**E, Ocean.** The tvOS dark tile, lighter behind the dial; a silver bezel
with a bevel; a blue face from Sky at the top to Ocean at the rim; a white
compass ring; an upright needle, coral and white, each half in two facets; a
white hub and the glass. It is the beautiful version of what the owner asked
for, and it is Safari's idea on a dark tile. Take it only knowing that.
Fits any name.

Large previews, 1280 × 768:
[C](2026-12-01-name-and-icon-round3/c-brass-rose.png),
[D](2026-12-01-name-and-icon-round3/d-moonrise.png),
[E](2026-12-01-name-and-icon-round3/e-ocean.png).

What changed while finishing them, from reading the renders at full size and
small: the tick rings went from a clock's (60 minutes, 12 hours) to a
compass's (every 5 degrees, the eight winds, the cardinals), since A, B and
E first read as clocks; C gained the north mark, the bevel and the dial's
shadow on the paper; D lost the gap between its cushions, where the bezel
showed through, gained the halo and the shading, and its rose was shortened
off the ring; E's needle was slimmed and kept clear of the ticks.

The renders come from round 1's [`render.py`](2026-11-21-name-and-icon/render.py),
extended again: a concept may have its own layers (up to five), a sheet may
have titled groups and four columns, the preview may be 1280 × 768 and for
some concepts only, and `--only <concept>` draws one preview for quick
iterations. The comparison with Safari's macOS icon ran again outside the
repository (`--compare`). The four PNGs come to 622 KB; the three large
previews keep a higher quality, since the owner judges them at full size.

## Not checked

- The icons on a TV, in Xcode's asset catalogue or in Parallax Previewer.
  The parallax in the sheet is an approximation, and the soft shadows reach
  past the 104 px line, where the system may crop them as the icon tilts.
- A side-by-side with Apple's Compass app on iPhone; A's likeness to it is
  from memory.
- A trademark opinion on E. Its differences are the tile, the bezel and the
  needle's angle; whether that is enough is not a question a drawing can
  settle.
- Colour on a TV's panel: the gold and the coral may run hot in HDR.
