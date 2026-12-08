# History shows only a time of day for visits from earlier weeks

Status: fixed (634fe47b)

Found in the audit of what came from Webby
([`2026-12-07-webby-audit-ui.md`](../research/2026-12-07-webby-audit-ui.md), M6).

## What happens

Every History row shows the time of the last visit, such as "14:32".
Under This Week and Older there is no day or date, so a visit from March
reads like one from this afternoon. This Week is the last seven days, not
the calendar week, so on a Monday it holds last week's visits.

## The cause

`HistoryView.row` draws `Text(entry.lastVisited, style: .time)`, as
Webby's did (`fcbffaa6`, `LibraryViews.swift` line 181), and `groups`
cuts at seven days ago.

## Evidence

Read. Writing the fix found a second slip: the cut at seven days ago, this
time, put a visit from seven days ago, later in the day than now, under
This Week, where a weekday would read as today's. `HistoryDatesTests`
holds that case.

## The fix (634fe47b)

`HistoryPeriod` in BrowserCore cuts the groups at midnight: Today,
Yesterday, Previous 7 Days (the five days before yesterday, so each
weekday stands for one day) and Older. `HistoryPeriod.stamp` picks the
row's stamp: the time under Today and Yesterday, the weekday under
Previous 7 Days, the date under Older. `HistoryStamp.text` uses the
system's formats for the locale, so the order and the 12- or 24-hour
clock follow the language and region.

Checked by `HistoryDatesTests` (the cuts, the stamps, US and German
formats, the calendar's time zone) and the UI test
`FocusTransitions.testHistoryRowsSayTheDay`, which seeds a visit in each
group with `-WBTestHistory YES`. Seen in the simulator (tvOS 27.2,
English): "7:38" under Today and Yesterday, "Saturday" and "Wednesday"
under Previous 7 Days, "Nov 8, 2026" under Older.
