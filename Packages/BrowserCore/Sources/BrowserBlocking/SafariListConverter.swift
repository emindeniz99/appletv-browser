//
//  SafariListConverter.swift
//  BrowserBlocking
//
//  The block list converter on the TV: AdGuard's SafariConverterLib, linked at the commit the
//  build used to run as ConverterTool (v4.3.1). The block list builder (scripts/blocklists) calls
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
    /// (`ScriptletNames`). Groups converted under another name are stale.
    public static let outputFormat =
        "\(ContentBlockerConverterVersion.library)-safari\(Int(safariVersion))-advanced-badfilter-args-names"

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
    /// `library`'s name for it (`ScriptletNames`). Runs on the calling thread.
    public static func convertNow(_ text: String, library: ScriptletLibrary?) -> ConvertedRules {
        let version = SafariVersion(safariVersion)
        let result = ContentBlockerConverter().convertArray(
            rules: Badfilter.apply(ConverterInput.lines(from: text), version: version), safariVersion: version,
            advancedBlocking: true, maxJsonSizeBytes: nil)
        let advanced = result.advancedRulesText ?? ""
        return ConvertedRules(
            json: result.safariRulesJSON, rules: result.safariRulesCount, discarded: result.discardedSafariRules,
            errors: result.errorsCount,
            advanced: library.map { ScriptletNames.canonical(text: advanced, library: $0) } ?? advanced,
            advancedRules: result.advancedRulesCount)
    }
}
