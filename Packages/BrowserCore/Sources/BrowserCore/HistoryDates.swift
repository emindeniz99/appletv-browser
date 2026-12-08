//
//  HistoryDates.swift
//  BrowserCore
//
//  History's groups and what each row says about when it was visited (2026-12-08). Until then every
//  row showed only the time, so a visit from March read like one from this afternoon
//  (docs/bugs/2026-12-07-history-rows-show-only-time.md).
//

import Foundation

/// A group of History's list, newest first.
public enum HistoryPeriod: CaseIterable, Sendable {
    case today, yesterday
    /// The five days before yesterday: with today and yesterday, the last seven calendar days, so
    /// each weekday stands for one day.
    case previousSevenDays
    case older

    /// The calendar day of `date` against `now`'s, in `calendar`'s time zone. A visit dated after
    /// `now` (the clock was set back) counts as today.
    public static func of(_ date: Date, now: Date, calendar: Calendar) -> HistoryPeriod {
        let days =
            calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day
            ?? 0
        switch days {
        case ...0: return .today
        case 1: return .yesterday
        case 2...6: return .previousSevenDays
        default: return .older
        }
    }

    /// What a row in this group shows: the group already names the day for today and yesterday, a
    /// weekday is unique within the last seven days, and older visits need the date.
    public var stamp: HistoryStamp {
        switch self {
        case .today, .yesterday: return .time
        case .previousSevenDays: return .weekday
        case .older: return .date
        }
    }
}

public enum HistoryStamp: Sendable {
    case time, weekday, date

    /// `date` in the system's format for `locale`, so each language and region gets its own order
    /// and its own 12- or 24-hour clock.
    public func text(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        func style(date: Date.FormatStyle.DateStyle?, time: Date.FormatStyle.TimeStyle?) -> Date.FormatStyle {
            Date.FormatStyle(date: date, time: time, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        }
        switch self {
        case .time: return date.formatted(style(date: .omitted, time: .shortened))
        case .weekday: return date.formatted(style(date: nil, time: nil).weekday(.wide))
        case .date: return date.formatted(style(date: .abbreviated, time: .omitted))
        }
    }
}
