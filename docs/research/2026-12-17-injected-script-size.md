# Smaller injected scripts: measured, not worth building

Tracked-sources item 6 ([2026-12-17](2026-12-17-tracked-sources.md)):
sofa-tv-browser strips comment lines and indentation from its document-start
scripts before injecting them. We said it was worth doing only if a
measurement showed that injection time per frame matters. The owner asked
for it on 2026-12-17, on condition that no debugging is lost. This note is
the measurement. It found no difference that stripping makes, so nothing
was built.

## Summary

- Every frame gets 266,397 characters of the browser's scripts at document
  start. 206 KB of that is DuckDuckGo's autoconsent (Answer Cookie Banners).
- Stripping comments and indentation, keeping every line, brings this to
  212,897 characters (80 %). Bun's whitespace-only minifier, which puts
  everything on about 20 lines, brings it to 192,229 (72 %). Both forms
  parse to the same program as the original.
- In the simulator, all of the browser's scripts together cost about 3.5 ms
  per frame and 30 ms in the main frame. Neither shorter form changed either
  figure beyond the noise.
- The cause: WebKit compiles a script's text once per web process. JSC's code
  cache answers every later frame with the same text in 0.02 ms, so size
  costs only at the first frame of a navigation: about 2 ms on the Mac to
  parse all nine scripts, which stripping cuts by 0.1 to 0.25 ms.
- The cost per frame is running the scripts, not reading them. Two thirds of
  it is autoconsent, which every frame ran even when Answer Cookie Banners
  was Off. Since 2026-12-17 a page gets it only where it answers: with the
  setting Off every frame gets 60,615 characters, and the cost is close to
  nothing injected ([After](#after-autoconsent-only-where-it-answers)).

**Recommendation:** don't build it. If the owner wants it anyway, the
runner-up is under [If it is built anyway](#if-it-is-built-anyway).

## What is injected

Sizes in characters (JavaScript string length), as the app built from
`69fdd60a` injected them, read with [`measure-hook.patch`](2026-12-17-injected-script-size/measure-hook.patch).
All run at document start.

| Script | World | Frames | Characters |
| --- | --- | --- | ---: |
| `PageScripts.videoShim` | page | all | 9,661 |
| `PageScripts.videoBridge` | video bridge's | all | 40,529 |
| `PageScripts.mediaState` | client | all | 6,889 |
| `PageScripts.pageChanges` | client | all (returns in a subframe) | 982 |
| `PageScripts.streamCapture` | client | all | 1,757 |
| `PageScripts.frameRegistry` | client | all | 713 |
| The two handler placeholders | client | all | 69 |
| `CookieBanners.script` (autoconsent and its sender) | client | all | 205,797 |
| **Every frame** | | | **266,397** |

The first three carry the navigation's channel, so their text is new at each
main-frame navigation that leaves the document. The others never change.

The scripts added per page (`PageAddOns`) depend on settings and sites:
Full Screen Like an iPhone (433 characters, every frame, on in this run),
the block lists' advanced rules (main frame; with extended CSS, its 54 KB
library, already minified), Dark Pages, Reading, Let Clicks Through
(document end), the Now Playing title (every frame), and the user's own
userscripts and extensions. The one large script we ship among those is
AdGuard Popup Blocker (356,804 characters, document start), off until the
user turns it on.

## The two shorter forms

Both were made from the injected text and checked: Bun's minifier printed
the same text for the original and for each shorter form, which it does only
when their syntax trees match. The check catches a changed space inside a
string, a changed template literal or regular expression, and a lost line
break that changes semicolon insertion (tried in each case).

| Form | Every frame | Of the original | Lines |
| --- | ---: | ---: | --- |
| As written | 266,397 | 100 % | as written (autoconsent 4,684) |
| Comments and indentation gone, lines kept ([`strip-keeping-lines.mts`](2026-12-17-injected-script-size/strip-keeping-lines.mts), a prototype) | 212,897 | 79.9 % | the same, so line N is still line N |
| Bun 1.4.5, `minifyWhitespace` only, names kept | 192,229 | 72.2 % | about 20 for autoconsent |

Popup Blocker alone: 356,804, then 313,551 (87.9 %) and 312,851 (87.7 %).

## Per-frame cost in the simulator

WB-Pool-tv1 (Apple TV 4K, 2nd generation, tvOS 27.2), the Debug app, on an
M2 Pro with a load average of 33 to 57 from other agents' builds. The page
([`frames-server.py`](2026-12-17-injected-script-size/frames-server.py))
has 30 same-origin frames; each frame's first inline script, in its `head`,
runs right after the browser's document-start scripts and reports how long
after the first byte of its response it ran. Every response is `no-store`.
The variants were interleaved, three rounds of four runs each (12 runs, 360
frames). `measure-hook.patch` let one build inject the original, a shorter
form, or nothing, chosen by a launch argument
([`run-variant.sh`](2026-12-17-injected-script-size/run-variant.sh)). Medians,
with quartiles for the load time;
[`summarize.py`](2026-12-17-injected-script-size/summarize.py) prints them
from [`results.jsonl`](2026-12-17-injected-script-size/results.jsonl).

Frames loaded one after another, so no two load at once:

| Injected | Frame's first script | 30 frames loaded | Main frame's first script |
| --- | ---: | ---: | ---: |
| As written | 10.0 ms | 762 ms (737 to 782) | 70.0 ms |
| Lines kept | 10.0 ms | 758 ms (739 to 778) | 69.0 ms |
| Bun | 10.0 ms | 766 ms (743 to 778) | 68.5 ms |
| Nothing | 9.0 ms | 658 ms (640 to 684) | 39.0 ms |

All 30 frames at once:

| Injected | Frame's first script | 30 frames loaded | Main frame's first script |
| --- | ---: | ---: | ---: |
| As written | 117.5 ms | 566 ms (541 to 661) | 68.0 ms |
| Lines kept | 115.0 ms | 527 ms (516 to 555) | 73.5 ms |
| Bun | 116.5 ms | 542 ms (526 to 579) | 70.0 ms |
| Nothing | 93.0 ms | 444 ms (438 to 451) | 40.0 ms |

The browser's scripts cost about 3.5 ms per frame (104 ms over 30 frames)
and 30 ms in the main frame. The shorter forms land inside the original's
quartiles, and the longer of the two beat the shorter in one table and lost
in the other, so the differences are noise. An earlier round of five
runs, all frames at once, read 716, 691 and 667 ms for the three forms and
485 ms for nothing (same order, wider spread). One run of the Bun form, one
frame after another, took 52 s while other builds held the Mac; it is in
`results.jsonl` but not in the tables.

Autoconsent's share, the same way (one round = all three variants, three
rounds):

| Injected | 30 frames, one after another | 30 frames at once | Main frame |
| --- | ---: | ---: | ---: |
| All | 758 ms | 513 ms | 65.5 ms |
| All but autoconsent | 671 ms | 450 ms | 47.5 ms |
| Nothing | 628 ms | 440 ms | 44.0 ms |

Autoconsent costs about 3 ms per frame one after another, 2 ms at once and
18 ms in the main frame: about two thirds of the browser's injection cost.

## Why size hardly matters here

[`parse-bench.js`](2026-12-17-injected-script-size/parse-bench.js) evaluates
the nine scripts in macOS's `jsc` shell. Without a page the scripts return
or throw within their first lines, so what is timed is almost all parse. Median of 40, two runs
on the M2 Pro under the same load:

| Form | New text each time | The same text again |
| --- | ---: | ---: |
| As written | 2.26 / 1.99 ms | 0.020 / 0.019 ms |
| Lines kept | 2.14 / 1.91 ms | 0.019 / 0.019 ms |
| Bun | 2.02 / 1.74 ms | 0.021 / 0.017 ms |

JSC keeps compiled code per source text in the VM (its code cache), and one
web process has one VM for all its frames. The second frame with the same
text skips the parse. The simulator agrees: with 266,397 characters per frame
the frames' first scripts ran about 1 ms later than with nothing injected,
less than one fresh parse takes. So the size counts once per web process for
autoconsent and the three small unchanging scripts, and once per navigation
for the three that carry the channel (57,079 characters). Stripping saves
0.1 to 0.25 ms of that on the Mac.

**On the TV.** Not measured there. The owner's Apple TV 4K (2nd generation)
has an A12, slower per core than the M2 Pro; at two to three times slower,
a fresh parse of all nine would take 4 to 7 ms and stripping would save
0.2 to 0.8 ms per navigation, against a page load of seconds. Running the
scripts, about 3.5 ms per frame here and maybe 7 to 10 ms there, stays as it
is: stripping does not change what runs.

## If it is built anyway

Compared on the owner's two conditions, Release only and no debugging lost:

| | Lines kept (hand-written tokenizer) | Bun `minifyWhitespace` |
| --- | --- | --- |
| Saving per frame | 53,500 characters (20 %) | 74,200 characters (28 %) |
| A Release error's position | the same line as the source; the column moves by the indentation removed | line 1 to 20; needs a source map and a tool to read it |
| Correctness | needs the Bun check above to trust it (strings, templates, regular expressions) | Bun's own parser |
| New code | about 150 lines plus the check | a build step |
| sofa's choice | this one (comment lines and indentation) | |

A regular-expression stripper is out: strings, templates and regular
expressions can hold `//` and `/*`.

The runner-up, if the owner wants it: lines kept, Release only, applied by
a build phase to the vendored autoconsent file alone (80 % of the bytes and
already a file), with the Bun check failing the build on any difference, and
a `//# sourceURL=` name added after the check so Web Inspector and error
messages name the script. The scripts written in Swift string literals would
stay as written: stripping them at build time would mean moving them into
`.js` files with placeholders for the channel and the BrowserCore functions
they interpolate, which is a larger change than the 0.1 ms is worth.

## What would help instead

Answer Cookie Banners' script runs in every frame even when the setting is
Off or the site is switched off; it then waits for an `init` answer that
never comes. Leaving it out of the base scripts when the setting is Off
(they are made again at every main-frame navigation) would save its 3 ms per
frame and 18 ms per page for those users. With Reject, the default, the cost
is the feature's.

## After: autoconsent only where it answers

Built on 2026-12-17: the script is now a page add-on, decided at each
main-frame load by the rule that answers its `init` (setting not Off, site
not switched off), and its handler stays a base one
([`engine.md`](../engine.md#cookie-banners)). Measured the same way, on
WB-Pool-tv1 with the same Debug build and `measure-hook.patch`, launched with
`-settings.cookieBanners reject` (On) or `off` (Off), and the hook's `none`
with the setting Off (Nothing). Three interleaved rounds of four runs each,
load average 8 to 34. What the hook logged:

| Injected per frame | Characters |
| --- | ---: |
| Base scripts (the media bridge is 19 characters shorter than on `69fdd60a`; three handler placeholders now) | 60,615 |
| With the setting On, the add-on `CookieBanners.script` | 205,797 more |
| With the setting Off | none more |

Frames loaded one after another:

| Injected | Frame's first script | 30 frames loaded | Main frame's first script |
| --- | ---: | ---: | ---: |
| On | 11.0 ms | 823 ms (742 to 1012) | 65.5 ms |
| Off | 10.0 ms | 692 ms (644 to 777) | 42.0 ms |
| Nothing | 9.0 ms | 638 ms (623 to 670) | 40.5 ms |

All 30 frames at once:

| Injected | Frame's first script | 30 frames loaded | Main frame's first script |
| --- | ---: | ---: | ---: |
| On | 125.5 ms | 562 ms (544 to 622) | 69.5 ms |
| Off | 107.0 ms | 504 ms (472 to 529) | 44.5 ms |
| Nothing | 95.0 ms | 466 ms (439 to 499) | 42.5 ms |

With the setting Off a page now saves about 4 ms a frame one after another
(131 ms over 30 frames), 2 ms at once (58 ms), and 24 ms in the main frame,
against On. What is left costs about 2 ms a frame one after another, 1 ms at
once and 2 ms in the main frame over nothing at all. The On rows are the cost every page paid before, Off or
not. The all-at-once rows have a fourth round (16 runs for Off and Nothing):
the first launch after installing the build ran far faster than any other
(30 frames in 206 to 293 ms, the main frame's script at 9.5 ms); a guess,
not checked, is that the block lists were not compiled yet. It is in `results.jsonl` as
`cbon-s0-1st` and not in the table, and one more round of all three replaced
it.

## How to repeat it

From the repository root, with a simulator claimed from the pool and the
`measure-hook.patch` applied to a Debug build of your own (never committed):

```bash
/usr/bin/python3 -I docs/research/2026-12-17-injected-script-size/frames-server.py 8417 results.jsonl &
SEQ=1 docs/research/2026-12-17-injected-script-size/run-variant.sh <sim-udid> 8417 original-s1 original "" results.jsonl 30 4
# the dump of the injected scripts is in the app's Library/Caches/inject-dump; make the forms:
mise exec -- bun docs/research/2026-12-17-injected-script-size/compare-forms.mts dump/8.js v-strip/8.js v-bun/8.js
SEQ=1 docs/research/2026-12-17-injected-script-size/run-variant.sh <sim-udid> 8417 bun-s1 strip v-bun results.jsonl 30 4
# the setting Off (the "After" tables): the same build, the setting as a launch argument
SEQ=1 EXTRA="-settings.cookieBanners off" docs/research/2026-12-17-injected-script-size/run-variant.sh <sim-udid> 8417 cboff-s1 original "" results.jsonl 30 4
/usr/bin/python3 -I docs/research/2026-12-17-injected-script-size/summarize.py results.jsonl
```
