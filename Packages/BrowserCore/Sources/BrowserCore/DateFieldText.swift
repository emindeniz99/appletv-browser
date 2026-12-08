//
//  DateFieldText.swift
//  BrowserCore
//
//  What the text prompt writes into a page's date and time fields (`<input type=date>`, `time`,
//  `datetime-local`, `month`, `week`). tvOS has no date picker (UIDatePicker and SwiftUI's
//  DatePicker are unavailable in the tvOS 27.2 SDK) and WebKit shows none for a page there, so the
//  browser asks in its own prompt, as for a text field
//  (docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md). A field takes a value only in
//  its HTML form ("2027-03-25"); anything else it empties without a word. So the prompt shows an
//  example, reads digits in that order with any separators between them, and writes the HTML form
//  or asks again.
//

import Foundation

public enum DateFieldText {
    /// The input types the prompt handles here.
    public static let types: Set<String> = ["date", "time", "datetime-local", "month", "week"]

    /// An example in the order the prompt reads, with a day above 12 so the day and the month
    /// cannot be mistaken for each other. Not localized: it is the form the user types.
    public static func example(for type: String) -> String? {
        switch type {
        case "date": "2027-03-25"
        case "time": "14:30"
        case "datetime-local": "2027-03-25 14:30"
        case "month": "2027-03"
        case "week": "2027-W12"
        default: nil
        }
    }

    /// The field's value for what the user typed: the HTML form of `type`, "" to empty the field,
    /// or nil when the text is not a valid value of that type. Years have four digits; seconds
    /// are optional in a time.
    public static func value(_ typed: String, type: String) -> String? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "" }
        // A week's "W" is a separator like the others.
        let numbers = text.split { !$0.isNumber }.map(String.init)
        guard numbers.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.count <= 4 }) else { return nil }
        let parts = numbers.compactMap { Int($0) }
        switch type {
        case "date":
            guard numbers.count == 3, numbers[0].count == 4, let date = date(parts) else { return nil }
            return date
        case "month":
            guard numbers.count == 2, numbers[0].count == 4, parts[0] >= 1, (1...12).contains(parts[1]) else {
                return nil
            }
            return String(format: "%04d-%02d", parts[0], parts[1])
        case "week":
            guard numbers.count == 2, numbers[0].count == 4, parts[0] >= 1,
                (1...weeks(in: parts[0])).contains(parts[1])
            else { return nil }
            return String(format: "%04d-W%02d", parts[0], parts[1])
        case "time":
            return time(parts, count: numbers.count)
        case "datetime-local":
            guard numbers.count >= 5, numbers[0].count == 4, let date = date(Array(parts.prefix(3))),
                let time = time(Array(parts.dropFirst(3)), count: numbers.count - 3)
            else { return nil }
            return date + "T" + time
        default:
            return nil
        }
    }

    private static func date(_ parts: [Int]) -> String? {
        guard parts.count == 3, parts[0] >= 1, (1...12).contains(parts[1]),
            (1...days(in: parts[1], of: parts[0])).contains(parts[2])
        else { return nil }
        return String(format: "%04d-%02d-%02d", parts[0], parts[1], parts[2])
    }

    private static func time(_ parts: [Int], count: Int) -> String? {
        guard count == 2 || count == 3, parts.count == count, (0...23).contains(parts[0]),
            (0...59).contains(parts[1])
        else { return nil }
        if count == 3 {
            guard (0...59).contains(parts[2]) else { return nil }
            return String(format: "%02d:%02d:%02d", parts[0], parts[1], parts[2])
        }
        return String(format: "%02d:%02d", parts[0], parts[1])
    }

    private static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    private static func days(in month: Int, of year: Int) -> Int {
        switch month {
        case 2: isLeap(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// ISO 8601 weeks in `year`: 53 when it starts on a Thursday, or on a Wednesday in a leap
    /// year; else 52.
    private static func weeks(in year: Int) -> Int {
        // Gauss's formula for the day of the week of 1 January, 0 Sunday … 6 Saturday.
        let y = year - 1
        let jan1 = (1 + 5 * (y % 4) + 4 * (y % 100) + 6 * (y % 400)) % 7
        return jan1 == 4 || (isLeap(year) && jan1 == 3) ? 53 : 52
    }
}
