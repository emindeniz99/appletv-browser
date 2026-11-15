# Vision text recognition for smart focus (2026-11-16)

Item 3 of [`2026-11-14-tvos-26-27-apis.md`](2026-11-14-tvos-26-27-apis.md)
and the research item "Vision fallback" in DESIGN.md (Smart focus and the
pointer). The question: when a page draws its controls instead of marking
them up, can `RecognizeTextRequest` read them off a snapshot of the page on
the TV, fast enough and in little enough memory, for smart focus to reach
them?

Answer from the simulator: yes for finding and clicking them; the cost is
about a second and 65 to 130 MB per reading. Built as Settings > Siri
Remote > Text in Pictures, off by default. The TV's numbers are still
missing and decide whether it stays.

## How it was measured

- Apple TV 4K (3rd generation) simulator, tvOS 27.2, Debug build of
  `feat/vision-smart-focus` on a Mac with Apple silicon. The simulator runs
  Vision on the Mac's processor, so its timings say nothing about an A12 or
  an A15. Memory counts are the app's physical footprint as jetsam counts
  it, sampled every 5 ms while recognition runs.
- Agent access's `vision` request (`mise run wb -- vision [--fast]
  [--width N]`, [`remote.md`](../remote.md#agent-access)): takes the
  page's snapshot with `WKWebView.takeSnapshot`, the same call the tab
  thumbnails use, runs `RecognizeTextRequest`, and answers the times, the
  footprint before, at its peak and after, and each line with its box in
  screen points. It refuses a private tab. Code:
  `PageTextRecognizer` (app), `VisionText.Report` (BrowserCore).
- Four test-server pages, `/vision?kind=…` ([`test-pages.md`](../test-pages.md),
  13j). Every target is drawn and takes clicks through `addEventListener`,
  with no role, `tabindex`, `onclick` attribute or pointer cursor, so
  `PageFunctions.linkTargets` lists none of them:
  - `canvas`: a game menu on one 2D canvas: a title, a "Level 3 Score
    12 400" line, and Play, Options, High Scores and Quit as green boxes
    with 36 px labels.
  - `image`: four buttons that are pictures of text (SVG `<img>`), and a
    paragraph of plain text.
  - `webgl`: a player whose picture and control bar are one WebGL canvas;
    the bar's labels (Play, Subtitles, Audio, Skip Intro, Next Episode, 34
    px) are a texture drawn from a 2D canvas.
  - `small`: the canvas menu at a third of the size; its labels are 21 to
    25 points tall on screen.
- The snapshot of a full-screen web view is 3840 × 2160 pixels in this
  simulator (scale 2); `--width 960` asks for 1920 × 1080 and `--width 640`
  for 1280 × 720.

## What it found

Accurate recognition found every label on screen on all four pages, with
confidence 1.00, at all three snapshot sizes. Its boxes were exact: a click
at a box's middle hit that button every time it was tried (Play and High
Scores on the canvas, Options, Continue, Settings and Next Episode through
the built fallback).

| Page | Accurate | Fast |
| --- | --- | --- |
| canvas | 6 lines: the page heading, Space Garden, Level 3 Score 12 400, Play, Options, High Scores (Quit was below the screen) | 5: missed the grey score line |
| image | 8: the heading, the four buttons, the paragraph's two lines, the "All test pages" link | 8 |
| webgl | 6: the heading and all five controls | 4: missed Subtitles and Audio |
| small | 8: every label, Quit included | 3: the heading, Space Garden, the link; no button |

Fast recognition is ten times quicker but misses labels of ordinary size
on a dark bar, and every label of the small menu. Only accurate is usable.

Text that is not a control is read too: headings, the score line, a
paragraph. The fallback keeps only short lines inside drawn surfaces that
no listed target covers (rules below), which drops the paragraph and the
link but keeps "Space Garden" and the score line: nothing in a picture says
which words click.

## What it cost

Times in milliseconds for the recognition alone, after the first run of
the process; the first run of each launch took 1,181 to 1,710 ms (the
model loads). Snapshots took 3 to 52 ms.

| Page | 3840 × 2160 | 1920 × 1080 | 1280 × 720 | Fast, 3840 |
| --- | --- | --- | --- | --- |
| canvas | 736–822 | 718–869 | 669–722 | 84 |
| image | 754–899 | 857–1,155 | 830–976 | 33–103 |
| webgl | 689–924 | 667–822 | 804–1,036 | 30–56 |
| small | 703–1,153 | 680–824 | 701–730 | 31–40 |

Snapshot size does not change the time: Vision scales the image itself.

Memory: the footprint rose by 65 to 130 MB while accurate recognition ran
and fell back to within 6 MB of where it started. The rise depends on the
page, not the snapshot size (in the last run: canvas +75 to +79 MB, image
+118 to +123 MB, webgl +65 to +70 MB, small +70 to +75 MB). Fast
recognition rose 5 to 16 MB. One first reading after a fresh install, on a second
simulator, rose 211 MB (175 to 386 MB) and left 287 MB until the next
reading, which fell back to 88 MB; the TV run should note the first
reading's peak separately. Over 20 accurate runs in a row on the image
page the footprint after each run crept from 89 to 99 MB, flattening out;
no leak large enough to matter, but worth one look on the TV.

The fallback snapshots at one pixel per point (1920 × 1080): the same lines
as at 3840 × 2160, from an image a quarter of the size.

## Decision

Worth building, behind a switch, off by default: it reaches controls
nothing else reaches without the pointer, and its clicks land. It is not
clearly better everywhere: each reading costs about a second (more on the
TV, to be measured) and 65 to 130 MB, and it offers headings as stops.

## What was built

Settings > Siri Remote > Text in Pictures (`settings.pictureText`, off).

- **When a reading happens.** Only on a move smart focus could not make
  well from the page's own list, and only when it could pay off
  (`VisionText.worthReading`): an arrow or swipe, or Select with no
  highlight, where a drawn surface (`<canvas>`, `<img>`, `<svg>`,
  `<video>`, `<embed>`, `<object>`, at least 40 × 16 pixels, on screen;
  `linkTargets` now reports them as `pics`) lies that way and comes before
  the next target the page lists, or holds the highlight. A picture 80%
  inside one target (a photo inside its link) does not count, so a page of
  linked photos, or of text, never pays for a reading: on `/links?kind=gap`
  with the switch on, Down still scrolled within half a second. The
  highlight a page gets as it opens never reads: the page is still settling
  (its zoom changed under the first reading in the simulator).
- **What is kept.** One reading (`VisionText.Reading`), in memory, for the
  tab, page, scroll position and zoom it was taken at, for 10 seconds;
  moves within that use it without reading again, an empty reading
  included. A scroll, a zoom, another page or tab, or leaving smart focus
  ends it; a click on a drawn label ends it for moves (the picture may have
  changed), while the highlight stays and a second Select clicks again.
  Nothing is written to disk or the log, in any tab, and nothing leaves the
  TV.
- **Which lines become targets** (`VisionText.targets`): at most 32
  characters, at least 10 points tall, confidence 0.3 or more, the middle
  on screen, inside a drawn surface and not inside a target the page
  lists. The highlight stands 10 by 6 points off the text.
- **Moving and clicking.** The labels join the page's targets for
  `LinkNavigation.step`, in the same viewport pixels, so the arrows move
  between labels and links alike. The highlight on a label is the usual
  ring around its box, named by its text for VoiceOver; the hidden pointer
  sits at its middle, and Select clicks there with the pointer's click.
  Select while a reading runs does nothing, rather than clicking the label
  the arrow is leaving.

One early try on the image page clicked Continue after Right had moved the
highlight to Settings; it did not happen again in later tries, and the
cause was not found. Select now does nothing while a reading runs, the one
way found for it to act on the label the arrow was leaving.

Seen in the simulator: on the canvas page Up from the link below the menu
went to Quit (one reading), Up twice more to High Scores and Options with
no further reading, and Select clicked Options; on the image page Up from
the link went to Continue, Right to Settings, Select clicked Settings; on
the WebGL page Down from the middle of the screen went to Skip Intro
rather than the link under the player, Right to Next Episode, Select
clicked it. With the switch off, the same Down went to the link as before.

## Not known yet, and what needs the TV

- Recognition time and memory on the Apple TV 4K (2nd generation, A12) and
  the 3rd generation (A15): `mise run wb -- vision` on each page, five
  runs, with `--width 960`, through agent access on the TV. A reading over
  about 1.5 s would make the switch feel broken; then consider
  `regionOfInterest` limited to the pictures that way.
- The time from the arrow to the highlight on the TV (scan, snapshot,
  reading).
- The footprint creep over many readings in a long session.
- Real sites: a canvas game, a WebGL or canvas player, a page of image
  buttons. The test pages are drawn cleanly with plain fonts.
- Text that a cross-origin frame draws is read where the frame answers
  for itself (`frameLinkTargets`, up to six frames); further frames' pictures
  are not listed.
- A label next to the button it names (an icon with a caption) is clicked at
  the caption's middle, which may miss the button.
- `RecognizeDocumentsRequest` (tvOS 26) was not tried: it groups text into
  paragraphs and tables, which a control bar does not need.
