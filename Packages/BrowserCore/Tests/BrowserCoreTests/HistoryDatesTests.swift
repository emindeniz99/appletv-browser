import BrowserCore
import Foundation
import Testing

/// History's groups and the stamp on each row. Every row used to show only the time, so a visit
/// from March read like one from this afternoon (docs/bugs/2026-12-07-history-rows-show-only-time.md):
/// a row must say the day whenever its group does not.
@Suite struct HistoryDatesTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    /// Monday 7 December 2026, 10:00 in the calendar's time zone.
    private static let now = date(2026, 12, 7, 10, 0)

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func period(_ date: Date) -> HistoryPeriod {
        HistoryPeriod.of(date, now: Self.now, calendar: Self.calendar)
    }

    @Test("Groups are cut at midnight, so the last seven days hold each weekday once")
    func groups() {
        #expect(period(Self.date(2026, 12, 7, 0, 1)) == .today)
        #expect(period(Self.date(2026, 12, 6, 23, 59)) == .yesterday)
        #expect(period(Self.date(2026, 12, 6, 0, 0)) == .yesterday)
        #expect(period(Self.date(2026, 12, 5, 23, 59)) == .previousSevenDays)
        // Tuesday 1 December, six days back: the last day whose weekday no newer day shares.
        #expect(period(Self.date(2026, 12, 1, 0, 0)) == .previousSevenDays)
        // Monday 30 November, later in the day than now. The cut at "seven days ago, this time"
        // put it with the week, where its weekday would read as today's.
        #expect(period(Self.date(2026, 11, 30, 23, 59)) == .older)
        #expect(period(Self.date(2025, 3, 4, 12, 0)) == .older)
        // A visit stamped after now (the clock was set back) is not lost in the future.
        #expect(period(Self.date(2026, 12, 8, 9, 0)) == .today)
    }

    @Test("Only Today and Yesterday rows show just the time")
    func stamps() {
        #expect(HistoryPeriod.today.stamp == .time)
        #expect(HistoryPeriod.yesterday.stamp == .time)
        #expect(HistoryPeriod.previousSevenDays.stamp == .weekday)
        #expect(HistoryPeriod.older.stamp == .date)
    }

    @Test("Stamps use the system's formats, so each language and region orders them its own way")
    func text() {
        let us = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")
        let friday = Self.date(2026, 12, 4, 18, 5)
        let march = Self.date(2025, 3, 4, 12, 0)
        // The time follows the region's clock: 12 hours in the US, 24 in Germany.
        #expect(HistoryStamp.time.text(friday, calendar: Self.calendar, locale: us).contains("PM"))
        #expect(HistoryStamp.time.text(friday, calendar: Self.calendar, locale: de) == "18:05")
        #expect(HistoryStamp.weekday.text(friday, calendar: Self.calendar, locale: us) == "Friday")
        #expect(HistoryStamp.weekday.text(friday, calendar: Self.calendar, locale: de) == "Freitag")
        // An older visit names its year, the month before the day in the US, after it in Germany.
        #expect(HistoryStamp.date.text(march, calendar: Self.calendar, locale: us) == "Mar 4, 2025")
        #expect(HistoryStamp.date.text(march, calendar: Self.calendar, locale: de) == "4. März 2025")
        // In the calendar's time zone, not the machine's: 23:30 in Los Angeles is still the 4th,
        // though the 5th in UTC.
        let lateEvening = Self.date(2025, 3, 4, 23, 30)
        #expect(HistoryStamp.date.text(lateEvening, calendar: Self.calendar, locale: us) == "Mar 4, 2025")
    }
}
