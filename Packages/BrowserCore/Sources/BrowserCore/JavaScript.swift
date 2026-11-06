//
//  JavaScript.swift
//  BrowserCore
//
//  Values the app writes into scripts it runs in web pages.
//

import Foundation

public enum JavaScript {
    /// A JavaScript string literal (with its quotes) that evaluates to exactly `value`.
    /// Text typed by the user goes into page scripts this way, so it can never end the
    /// literal early and run as code.
    public static func stringLiteral(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
            let literal = String(data: data, encoding: .utf8)
        else { return "''" }
        // JSON leaves the line and paragraph separators raw; engines before ES2019 end a
        // string literal there, so escape them too.
        return
            literal
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
