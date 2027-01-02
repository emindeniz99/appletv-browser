//
//  SafariListConverter.swift
//  BrowserBlocking
//
//  The block list converter on the TV: AdGuard's SafariConverterLib, vendored at v4.3.4
//  (Vendor/SafariConverterLib). The block list builder (scripts/blocklists) calls
//  this same code, so a group converted on the TV is the group the build would make from the
//  same text. Audit: docs/audits/2026-11-07-safariconverterlib.md.
//

import BrowserCore
import ContentBlockerConverter
import Foundation

public struct SafariListConverter: ListConverter {
    /// The Safari version the rules are written for: the tvOS 26 floor's WebKit. ConverterTool
    /// was run with `--safari-version 26`; the library's own default is Safari 13.
    public static let safariVersion: Double = 26

    /// Names what `convert` produces: the library's version, the Safari version, "advanced"
    /// since the advanced rules came along, "badfilter" since `Badfilter` runs first and
    /// "args" since scriptlet arguments keep their backslashes (the vendored converter's second
    /// local change), "names" since each scriptlet call is written with one name
    /// (`ScriptletNames`), "params" since the advanced rules carry the `$removeparam` rules for
    /// pages (`RemoveParamRules`), and "popups" since a `$popup` rule leaves frames alone (the fourth
    /// local change). Groups converted under another name are stale.
    public static let outputFormat =
        "\(ContentBlockerConverterVersion.library)-safari\(Int(safariVersion))-advanced-badfilter-args-names-params-popups"

    /// The scriptlet library whose names the advanced rules' scriptlet calls are written with.
    /// Without it the calls stay as the converter wrote them; no scriptlet runs without it either.
    public let library: ScriptletLibrary?

    public init(library: ScriptletLibrary?) {
        self.library = library
    }

    /// Converts on a thread with a large stack (see `LargeStack`), off the caller's.
    public func convert(_ text: String) async throws -> ConvertedRules {
        let library = library
        return try await LargeStack.run { Self.convertNow(text, library: library) }
    }

    /// What `ConverterTool convert --safari-version 26 --advanced-blocking true` does with a
    /// file of `text`, without the lines `ConverterInput` drops and with `$badfilter` applied by
    /// `Badfilter`: the JSON, and the advanced rules set aside, each scriptlet call written with
    /// `library`'s name for it (`ScriptletNames`). The `$removeparam` rules for pages, which the
    /// converter would drop as errors, go to the advanced rules as they are written. Runs on the
    /// calling thread.
    public static func convertNow(_ text: String, library: ScriptletLibrary?) -> ConvertedRules {
        let version = SafariVersion(safariVersion)
        let (parameters, lines) = RemoveParamRules.separate(ConverterInput.lines(from: text))
        let result = ContentBlockerConverter().convertArray(
            rules: Badfilter.apply(lines, version: version), safariVersion: version,
            advancedBlocking: true, maxJsonSizeBytes: nil)
        let converted = result.advancedRulesText ?? ""
        let advanced = library.map { ScriptletNames.canonical(text: converted, library: $0) } ?? converted
        return ConvertedRules(
            json: result.safariRulesJSON, rules: result.safariRulesCount, discarded: result.discardedSafariRules,
            errors: result.errorsCount,
            advanced: ((advanced.isEmpty ? [] : [advanced]) + parameters).joined(separator: "\n"),
            advancedRules: result.advancedRulesCount + parameters.count)
    }
}
