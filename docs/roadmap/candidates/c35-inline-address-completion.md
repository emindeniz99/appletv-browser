# C35: inline address completion

Area: Library. Row C35 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18, with Edit Address from finding 15 of the first
walkthrough
([`2026-12-16-first-time-walkthrough.md`](../../research/2026-12-16-first-time-walkthrough.md);
[`2026-12-18-address-completion.md`](../done/2026-12-18-address-completion.md)).
Ranked eighth on 2026-12-17
([`2026-12-17-candidate-ranking.md`](../../research/2026-12-17-candidate-ranking.md)).

## A row, not text in the field

Safari and Firefox write the completion into the field after the cursor,
selected, so Return opens it and the next letter replaces it. The search
field here is tvOS's own (`UISearchController`), and nothing writes it
while it is edited: a write pushed older text to the iPhone's keyboard and
lost what was typed there
([`2026-11-07-iphone-typing-loses-characters.md`](../../bugs/2026-11-07-iphone-typing-loses-characters.md)).
So the completion is the first row of the results, above the row that
searches for or opens what was typed. Return keeps acting on the text
the field shows; a hidden completion that Return opened would surprise
someone who meant to search. Down from the keyboard lands on the
completion, so it costs one press more than Return does in Safari.

## What completes

The typed text, without `https://` and `www.` and in any case, has to be
the start of a host the person visited or saved. The row then opens that
host's front page, https when any of its pages was. This is Firefox's
origin autofill; Safari completes to the host as well. With a "/" in the
text it completes a whole page's address, as Firefox autofills a URL once
the text has a path. Text with a space is words to search for and never
completes. Text that is already the whole address gives no row: Go to
opens it.

## Which site wins: four rules compared

Typing "new" when the person reads news.example most days and opened
newsletter.example once today shows the difference.

| Rule | Who does it | "new" | Weakness |
| --- | --- | --- | --- |
| Most recent visit | nobody, as the only rule | newsletter.example | one stray visit takes over a host used every day |
| Most visits | a raw count | news.example | a site used heavily a year ago keeps beating this week's |
| Shortest host, then alphabetical | a tie-break | news.example | ignores what the person uses |
| Frecency: visits weighed by age | Firefox | news.example | needs a decay constant |

Firefox's frecency scores each visit by its kind and lets it decay with a
30-day half-life, then takes the mean visit score times the visit count
([Firefox's ranking notes](https://source.firefox.dev/docs/browser/urlbar/ranking.html)).
Its autofill adds a threshold: a host whose frecency is under it does not
autofill at all, since a wrong inline completion is easy to send by
accident. Safari also completes hosts the person uses, from its history's
visit counts; Apple does not publish how it weighs them.

**Chosen: frecency, with the shorter host winning a tie.** A page weighs
its visits times 0.5 to the power of (days since the last visit / 30); a
host weighs the sum of its pages; a bookmark adds one visit today, so a
saved site completes before it is ever visited but loses to one used
often. The history store keeps one row per page with its count and last
visit, not every visit, so the decay uses the last visit only. That
favours a page visited many times long ago and once today. It needs no
new stored field, and history holds at most 5,000 pages. The runner-up is
the raw count: simpler, but an abandoned site never loses its place. The
tie-break is the shorter host, then alphabetical order, so the row does
not change between two keystrokes that leave the weights as they were.

No threshold: the row is visible and Return does not open it, so a weak
match costs nothing. Firefox needs its threshold because its completion
is inline.

## Private tabs and profiles

The completion only reads. It comes from the profile's own bookmarks and
history (`LibraryStore`), so each profile completes from its own. A
private tab gets it as it already got Bookmarks and History while typing
(DESIGN.md, The search screen). A private tab's visits are never written,
so it completes nothing it visited itself.
