# History shows only a time of day for visits from earlier weeks

Status: open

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

Read only.

## Fix

Show the time under Today and Yesterday, the weekday for the last seven
days, and the date under Older. Name the group "Previous 7 Days".
