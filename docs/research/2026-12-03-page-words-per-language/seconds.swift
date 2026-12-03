// The units a countdown may follow its number with, in each language, as Foundation formats a
// second on this Mac (CLDR through ICU): wide, abbreviated and narrow, for 1, 2, 5 and 21 so
// every plural form shows. `xcrun swift seconds.swift`
import Foundation

for id in ["en", "tr", "de", "fr", "es", "it", "pt_BR", "nl", "ru", "ja", "ko", "zh_Hans"] {
    let locale = Locale(identifier: id)
    var units = Set<String>()
    for count in [1.0, 2.0, 5.0, 21.0] {
        for width in [Measurement<UnitDuration>.FormatStyle.UnitWidth.wide, .abbreviated, .narrow] {
            let text = Measurement(value: count, unit: UnitDuration.seconds)
                .formatted(.measurement(width: width, usage: .asProvided, numberFormatStyle: .number.locale(locale)).locale(locale))
            let unit = text.unicodeScalars.filter { !CharacterSet.decimalDigits.contains($0) }.map(String.init).joined()
            units.insert(unit.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{00a0}\u{202f}"))))
        }
    }
    print(id, units.sorted())
}
