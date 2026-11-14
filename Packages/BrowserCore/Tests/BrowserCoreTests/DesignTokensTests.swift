import BrowserCore
import Foundation
import Testing

/// DESIGN.md's front matter is the contract and `DesignTokens.swift` transcribes it. A token that
/// changed in one place only would paint the app with a colour the design never agreed to, or leave
/// the design describing a colour the app does not draw. So these parse the front matter and hold it
/// to the module in both directions: every token in the document is in code with the same value, and
/// every token in code is in the document.
@Suite struct DesignTokensTests {
    private static let designFile = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../DESIGN.md").standardizedFileURL

    /// The front matter as flat paths to values: `colors.primary`, `typography.title-1.fontSize`.
    /// DESIGN.md uses a small YAML subset (nested maps of scalars, two spaces per level).
    private static func frontMatter() throws -> [String: String] {
        let text = try String(contentsOf: designFile, encoding: .utf8)
        let lines = text.components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else {
            throw ParseError.noFrontMatter
        }
        var values: [String: String] = [:]
        var path: [String] = []
        for line in lines[1..<end] where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            let indent = line.prefix { $0 == " " }.count / 2
            let body = line.trimmingCharacters(in: .whitespaces)
            guard let colon = body.firstIndex(of: ":") else { throw ParseError.badLine(line) }
            let key = String(body[..<colon])
            var value = body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            path = Array(path.prefix(indent))
            if value.isEmpty {
                path.append(key)
            } else {
                if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                    value = String(value.dropFirst().dropLast())
                }
                values[(path + [key]).joined(separator: ".")] = value
            }
        }
        return values
    }

    private enum ParseError: Error {
        case noFrontMatter
        case badLine(String)
        case badValue(String)
    }

    /// The keys directly under `group` (a flat group: `colors`, `spacing`, …).
    private static func keys(_ values: [String: String], in group: String) -> Set<String> {
        let prefix = group + "."
        return Set(values.keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) })
    }

    /// "#0A85FF" or "rgba(60, 60, 67, 0.78)".
    private static func color(_ text: String) throws -> DesignColor {
        if text.hasPrefix("#"), text.count == 7, let hex = UInt32(text.dropFirst(), radix: 16) {
            return DesignColor(hex: hex)
        }
        if text.hasPrefix("rgba("), text.hasSuffix(")") {
            let parts = text.dropFirst(5).dropLast().split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            if parts.count == 4, let r = UInt8(parts[0]), let g = UInt8(parts[1]), let b = UInt8(parts[2]),
                let a = Double(parts[3])
            {
                return DesignColor(red: r, green: g, blue: b, alpha: a)
            }
        }
        throw ParseError.badValue(text)
    }

    /// "76px", "4s" or "1.09".
    private static func number(_ text: String) throws -> Double {
        let digits =
            text.hasSuffix("px") ? String(text.dropLast(2)) : text.hasSuffix("s") ? String(text.dropLast()) : text
        guard let value = Double(digits) else { throw ParseError.badValue(text) }
        return value
    }

    // MARK: - Colours

    @Test("Every colour in DESIGN.md is in code with its Light and Dark value")
    func colorsInDocumentAreInCode() throws {
        let doc = try Self.frontMatter()
        let named = Dictionary(uniqueKeysWithValues: ColorToken.allCases.map { ($0.designName, $0) })
        let docNames = Self.keys(doc, in: "colors")
        #expect(docNames.count > 60, "The parser found only \(docNames.count) colours")
        for name in docNames {
            let isDark = name.hasSuffix("-dark")
            let base = isDark ? String(name.dropLast(5)) : name
            let token = try #require(named[base], "DESIGN.md has colour \(name) and the code has no token \(base)")
            let expected = isDark ? token.pair.dark : token.pair.light
            #expect(try Self.color(try #require(doc["colors." + name])) == expected, "colour \(name)")
        }
    }

    @Test("Every colour in code is in DESIGN.md, Light and Dark")
    func colorsInCodeAreInDocument() throws {
        let docNames = Self.keys(try Self.frontMatter(), in: "colors")
        for token in ColorToken.allCases {
            #expect(docNames.contains(token.designName), "DESIGN.md has no colour \(token.designName)")
            #expect(docNames.contains(token.designName + "-dark"), "DESIGN.md has no colour \(token.designName)-dark")
        }
    }

    // MARK: - Typography

    @Test("The text styles match DESIGN.md in both directions: size, line height and weight")
    func typography() throws {
        let doc = try Self.frontMatter()
        let styles = Self.keys(doc, in: "typography").compactMap { $0.split(separator: ".").first.map(String.init) }
        #expect(Set(styles) == Set(TextStyleToken.allCases.map(\.designName)))
        for style in TextStyleToken.allCases {
            let path = "typography.\(style.designName)."
            #expect(try Self.number(try #require(doc[path + "fontSize"])) == style.size, "\(style) size")
            #expect(try Self.number(try #require(doc[path + "lineHeight"])) == style.lineHeight, "\(style) line")
            #expect(Double(try #require(doc[path + "fontWeight"])) == Double(style.weight), "\(style) weight")
            #expect(doc[path + "fontFamily"] == TextStyleToken.fontFamily, "\(style) family")
        }
    }

    @Test("Nothing is smaller than Caption 2, the smallest style: 23 pt, Apple's floor for a TV")
    func smallestText() {
        #expect(TextStyleToken.allCases.map(\.size).min() == TextStyleToken.smallestSize)
        #expect(TextStyleToken.smallestSize == 23)
    }

    // MARK: - Numbers

    private func check(_ group: String, _ tokens: [(name: String, value: Double)]) throws {
        let doc = try Self.frontMatter()
        let docNames = Self.keys(doc, in: group)
        #expect(docNames == Set(tokens.map(\.name)), "\(group): the names differ")
        for token in tokens {
            let text = try #require(doc["\(group).\(token.name)"], "\(group).\(token.name) is not in DESIGN.md")
            #expect(try Self.number(text) == token.value, "\(group).\(token.name)")
        }
    }

    @Test("Radii match DESIGN.md in both directions")
    func radii() throws {
        try check("rounded", RadiusToken.allCases.map { ($0.designName, $0.value) })
    }

    @Test("Spacing matches DESIGN.md in both directions")
    func spacing() throws {
        try check("spacing", SpacingToken.allCases.map { ($0.designName, $0.value) })
    }

    @Test("Focus values match DESIGN.md in both directions")
    func focus() throws {
        try check("focus", FocusToken.allCases.map { ($0.designName, $0.value) })
    }

    @Test("Motion times match DESIGN.md in both directions")
    func motion() throws {
        try check("motion", MotionToken.allCases.map { ($0.designName, $0.value) })
    }

    @Test("The pointer's sizes match DESIGN.md in both directions")
    func pointer() throws {
        try check("pointer", PointerToken.allCases.map { ($0.designName, $0.value) })
    }

    @Test("A new group in DESIGN.md's front matter needs code, or an owner listed here")
    func noUncheckedGroups() throws {
        let doc = try Self.frontMatter()
        let groups = Set(doc.keys.compactMap { $0.split(separator: ".").first.map(String.init) })
        // `zoom` is `ZoomSteps.defaultPageZoom`; `components` only combine the tokens above, and
        // `componentsReferenceTokens` checks their references.
        let known: Set<String> = [
            "version", "name", "description", "colors", "typography", "rounded", "spacing", "focus", "motion",
            "pointer", "zoom", "components",
        ]
        #expect(groups.subtracting(known).isEmpty, "unchecked groups: \(groups.subtracting(known).sorted())")
    }

    @Test("Every token a component names exists: a reference to a missing token is a typo")
    func componentsReferenceTokens() throws {
        let doc = try Self.frontMatter()
        let reference = try Regex(#"^\{([a-z]+)\.([a-z0-9-]+)\}$"#)
        var checked = 0
        for (path, value) in doc where path.hasPrefix("components.") {
            guard let match = value.wholeMatch(of: reference) else { continue }
            let group = String(match.output[1].substring ?? "")
            let name = String(match.output[2].substring ?? "")
            let target = group == "typography" ? doc["typography.\(name).fontSize"] : doc["\(group).\(name)"]
            #expect(target != nil, "\(path) names \(value), which is not defined")
            checked += 1
        }
        #expect(checked > 50)
    }

    // MARK: - What DESIGN.md claims about its colours

    private var neutral: (light: DesignColor, dark: DesignColor) {
        (ColorToken.neutral.pair.light, ColorToken.neutral.pair.dark)
    }

    @Test("Every accent reads on the backdrop: 4.5:1 in Light, 4.6:1 in Dark (DESIGN.md, Text contrast)")
    func accentsRead() {
        let accents = ColorToken.allCases.filter { $0.rawValue.hasPrefix("accent") }
        #expect(accents.count == 10)
        for accent in accents {
            let light = DesignColor.contrast(accent.pair.light, neutral.light)
            let dark = DesignColor.contrast(accent.pair.dark, neutral.dark)
            #expect(light >= 4.5, "\(accent) in Light: \(light)")
            #expect(dark >= 4.6, "\(accent) in Dark: \(dark)")
        }
    }

    @Test("Secondary text reads on the surfaces it sits on, in both appearances")
    func secondaryReads() {
        for (surface, minimum) in [(ColorToken.neutral, 4.5), (.surfaceRaised, 4.5), (.surfacePrivate, 4.5)] {
            for appearance in [DesignAppearance.light, .dark] {
                let background = surface.pair[appearance]
                let text = ColorToken.secondary.pair[appearance].composited(over: background)
                let ratio = DesignColor.contrast(text, background)
                // DESIGN.md: Light on a private backdrop is not claimed.
                if surface == .surfacePrivate, appearance == .light { continue }
                #expect(ratio >= minimum, "secondary on \(surface) in \(appearance): \(ratio)")
            }
        }
    }
}
