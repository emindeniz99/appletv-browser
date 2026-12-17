# The native player drew "BR" between two subtitle lines

Status: fixed (aecd282b, c66fe587)

On 2026-12-17, on the Apple TV (build 6831e53f), the film site of
[`2026-12-13-script-drawn-subtitles-not-in-native-player.md`](2026-12-13-script-drawn-subtitles-not-in-native-player.md)
played in the native player with This Site > Full Screen Like an iPhone
Off, so the player showed the file the page's script fetched
(`1 subtitle track(s) arrived after it opened (1 fetched), turned on`).
One cue read `-<line one>. BR -<line two>` (agent access,
`player.subtitle`): two speakers' lines with the letters `BR` between them
where a line break belongs.

## Cause

The site's file, not our parser. The cues WebKit read from the same file
on 2026-12-13, through the page's own `<track>` and its `cue.text` (the
cue's text as the file has it), carry the same letters: 80 of the film's
3,384 cues have a `BR` where a line break was meant. In 52 it stands
alone (`Fine. BR -Is it?`, `Fine.BR-Is it?`); in 28 it is glued to the
next word or to both (`Fine.BRIs it?`, `wordBRword`). The file's `<BR>`
tags lost their angle brackets before it was published. The site's own
player draws its cues with a script that drops tags and turns line ends
into `<br>`, so it shows "BR" too; so did our player with the setting On,
through the page's track.

Reading the code for this found a real bug of ours beside it: a
well-formed `<br>` was never a line break. SubRip kept it as text, so a
viewer read `<br>`; WebVTT dropped it like any tag and glued the two lines
together (`-Fine.-Is it?`), for fetched files and the page's own tracks
alike. SubRip also showed character references as typed (`&amp;`,
`&nbsp;`), and WebVTT showed the `{\an8}` override blocks a conversion
from SubRip leaves.

## Fix

- aecd282b: `<br>` in any spelling (`<BR>`, `<br/>`, `<br />`, `</br>`)
  is a line break in SubRip, WebVTT, SubStation and the cues WebKit hands
  over. SubRip decodes character references; WebVTT drops override blocks;
  both know the HTML names for curly quotes, dashes and the ellipsis. Each
  line is trimmed and empty lines dropped (`CueText.tidy`).
- c66fe587: the capital letters `BR` where no word has them are a line
  break too (`CueText.bareLineBreaks`): after a small letter, a space or
  punctuation, and before a small letter, a capitalised word, a space or a
  speaker's dash. Words in capitals (`COBRA`, `BRB`), dotted names
  (`SITE.COM.BR`), road numbers (`BR-116`) and codes (`BR9`) stay. A
  Python copy of the rule, run over the film's cue text (kept outside the
  repository), removed the `BR` from all 80 cues and changed no other.
  The cost: an abbreviation `BR` standing alone in a cue would break the
  line.

Tests: `WebVTTTests` (`lineBreakTag`, `overrideBlocks`, `bareBR`,
`notBareBR`, `namedPunctuation`), `SubRipTests` (`lineBreakTag`,
`entities`, `bareBR`), `SubtitleFileFormatTests.lineBreakTagInEveryFormat`
and `SubtitleCuesTests.pageTrackLineBreak`. Every one of them except the
guard `notBareBR` failed before the fix.

Not checked on the TV after the fix.
