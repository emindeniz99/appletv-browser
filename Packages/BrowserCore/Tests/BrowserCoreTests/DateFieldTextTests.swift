import BrowserCore
import Testing

/// A date or time field takes a value only in its HTML form and empties itself for anything else,
/// without a word to the user. The prompt reads what the user typed in the example's order and
/// writes that form, or asks again (docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md).
@Suite struct DateFieldTextTests {
    @Test("Every type the prompt takes has an example it reads back unchanged")
    func examplesRoundTrip() throws {
        for type in DateFieldText.types {
            let example = try #require(DateFieldText.example(for: type))
            #expect(DateFieldText.value(example, type: type) != nil, "\(type): \(example)")
        }
        #expect(DateFieldText.example(for: "text") == nil)
    }

    @Test("Digits in the example's order with any separators give the field's own form")
    func lenientSeparators() {
        #expect(DateFieldText.value("2027-03-25", type: "date") == "2027-03-25")
        #expect(DateFieldText.value("2027 3 5", type: "date") == "2027-03-05")
        #expect(DateFieldText.value(" 2027/03/25 ", type: "date") == "2027-03-25")
        #expect(DateFieldText.value("9:5", type: "time") == "09:05")
        #expect(DateFieldText.value("14.30.15", type: "time") == "14:30:15")
        #expect(DateFieldText.value("2027-03-25 14:30", type: "datetime-local") == "2027-03-25T14:30")
        #expect(DateFieldText.value("2027-03-25T14:30:05", type: "datetime-local") == "2027-03-25T14:30:05")
        #expect(DateFieldText.value("2027 3", type: "month") == "2027-03")
        #expect(DateFieldText.value("2027-W12", type: "week") == "2027-W12")
        #expect(DateFieldText.value("2027 w 7", type: "week") == "2027-W07")
    }

    @Test("An empty prompt empties the field")
    func emptyClears() {
        #expect(DateFieldText.value("  ", type: "date") == "")
    }

    @Test("A value the field would drop is refused, so the prompt asks again")
    func invalidRefused() {
        // The day-month order of many countries: the field would read a 25th month.
        #expect(DateFieldText.value("25-03-2027", type: "date") == nil)
        #expect(DateFieldText.value("27-03-25", type: "date") == nil)
        #expect(DateFieldText.value("2027-02-29", type: "date") == nil)
        #expect(DateFieldText.value("2028-02-29", type: "date") == "2028-02-29")
        #expect(DateFieldText.value("2027-04-31", type: "date") == nil)
        #expect(DateFieldText.value("2027-13-01", type: "date") == nil)
        #expect(DateFieldText.value("March 25", type: "date") == nil)
        #expect(DateFieldText.value("24:00", type: "time") == nil)
        #expect(DateFieldText.value("12:60", type: "time") == nil)
        #expect(DateFieldText.value("1430", type: "time") == nil)
        #expect(DateFieldText.value("2027-03-25", type: "datetime-local") == nil)
        #expect(DateFieldText.value("2027-00", type: "month") == nil)
        #expect(DateFieldText.value("2027-03-25", type: "month") == nil)
        #expect(DateFieldText.value("2027-١٢", type: "month") == nil)
    }

    @Test("Week 53 exists only in the years ISO 8601 gives one")
    func week53() {
        // 2026 starts on a Thursday, 2020 on a Wednesday in a leap year; 2027 on a Friday.
        #expect(DateFieldText.value("2026-W53", type: "week") == "2026-W53")
        #expect(DateFieldText.value("2020-W53", type: "week") == "2020-W53")
        #expect(DateFieldText.value("2027-W53", type: "week") == nil)
        #expect(DateFieldText.value("2027-W00", type: "week") == nil)
    }
}
