//
//  DashXML.swift
//  BrowserCore
//
//  Reads a DASH manifest (`.mpd`) into a small tree of the elements the converter knows
//  (`DashManifest`). The manifest is a stranger's file: a document type or an entity declaration is
//  refused (no external entities, no entity expansion), and the bytes, the elements, their depth and
//  the time to read them are bounded, so a manifest can neither make the browser open another
//  address nor fill its memory.
//

import Foundation

/// Why a DASH manifest does not play in the TV's player.
public enum DashRefusal: String, Error, Equatable, Sendable, CaseIterable {
    /// A live stream (`type="dynamic"`).
    case live
    /// More than one period: the ladder and the initialization sections change midway.
    case severalPeriods
    /// Every picture, or every sound, is encrypted (`ContentProtection`).
    case protected
    /// No picture or sound left that Apple TV can decode.
    case format
    /// More segments, elements or bytes than any film has.
    case tooLarge
    /// Not a manifest, or one that breaks its own rules.
    case unreadable

    /// The sentence the viewer reads.
    public var videoReason: VideoReason {
        switch self {
        case .live: .liveDash
        case .severalPeriods: .severalParts
        case .protected: .protected
        case .format, .tooLarge, .unreadable: .format
        }
    }
}

/// One `S` of a `SegmentTimeline`.
struct DashTimelineEntry: Equatable, Sendable {
    var time: Int64?
    var duration: Int64
    /// How many more segments of the same length follow; negative: up to the next entry's time,
    /// or the period's end.
    var repeats: Int64
}

/// An element of the manifest with the children the converter knows.
final class DashElement {
    let name: String
    let attributes: [String: String]
    var text = ""
    var children: [DashElement] = []
    /// A `SegmentTimeline`'s entries, kept without an element each: a film has thousands.
    var timeline: [DashTimelineEntry] = []

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    func all(_ name: String) -> [DashElement] { children.filter { $0.name == name } }
    func first(_ name: String) -> DashElement? { children.first { $0.name == name } }

    /// The attribute, trimmed; nil when missing or empty.
    func string(_ name: String) -> String? {
        guard let value = attributes[name]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    /// A whole number of zero or more. One that is there and cannot be read refuses the manifest:
    /// a default in its place would play the wrong segments.
    func integer(_ name: String) throws(DashRefusal) -> Int64? {
        guard let string = string(name) else { return nil }
        guard let value = Int64(string), value >= 0 else { throw .unreadable }
        return value
    }
}

enum DashXML {
    struct Limits {
        /// A three-hour film's timelines, written out for each representation, stay well under it.
        var bytes = PlaybackLoading.maxPlaylistBytes
        /// `S` entries, which are the most numerous.
        var timelineEntries = 200_000
        /// Every other element, known or not.
        var elements = 100_000
        /// The children of one element, a `SegmentList`'s segments aside: a set's roles and
        /// properties are read again for each of its representations.
        var children = 2000
        var depth = 32
        /// The text of one element, or one attribute (an address, a label). A template names its
        /// representation's id as often as it likes.
        var text = 8192
        var time: Duration = .seconds(8)
    }

    /// The elements read; anything else is passed over with all it holds.
    private static let known: Set<String> = [
        "MPD", "Period", "AdaptationSet", "Representation", "BaseURL", "SegmentTemplate", "SegmentTimeline", "S",
        "SegmentList", "SegmentURL", "SegmentBase", "Initialization", "ContentProtection", "ContentComponent", "Role",
        "Accessibility", "Label", "AudioChannelConfiguration", "EssentialProperty", "SupplementalProperty",
    ]

    /// The manifest's `MPD` element.
    static func parse(_ data: Data, limits: Limits = Limits()) throws(DashRefusal) -> DashElement {
        guard data.count <= limits.bytes else { throw .tooLarge }
        // Decoded here and read again as UTF-8 without its declaration, so the search below sees
        // what the parser sees: another encoding could write "<!DOCTYPE" in bytes it does not match.
        guard var text = decode(data) else { throw .unreadable }
        if text.hasPrefix("<?xml"), let end = text.range(of: "?>") { text.removeSubrange(..<end.upperBound) }
        guard text.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil,
            text.range(of: "<!ENTITY", options: .caseInsensitive) == nil
        else { throw .unreadable }
        let builder = Builder(limits: limits, known: known)
        let parser = XMLParser(data: Data(text.utf8))
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = builder
        let finished = parser.parse()
        if let refusal = builder.refusal { throw refusal }
        guard finished, let root = builder.root, root.name == "MPD" else { throw .unreadable }
        return root
    }

    /// The text of `data`, UTF-8 unless a byte-order mark says UTF-16; leading blank space dropped.
    private static func decode(_ data: Data) -> String? {
        let isUTF16 = data.starts(with: [0xFE, 0xFF]) || data.starts(with: [0xFF, 0xFE])
        guard var text = String(data: data, encoding: isUTF16 ? .utf16 : .utf8) else { return nil }
        if text.unicodeScalars.first == "\u{FEFF}" { text.unicodeScalars.removeFirst() }
        return String(text.drop(while: \.isWhitespace))
    }

    private final class Builder: NSObject, XMLParserDelegate {
        let limits: Limits
        let known: Set<String>
        var root: DashElement?
        var refusal: DashRefusal?
        private var open: [DashElement] = []
        /// How deep the parser is inside an element the converter does not know.
        private var skipped = 0
        private var elements = 0
        private var entries = 0
        private let started = ContinuousClock.now

        init(limits: Limits, known: Set<String>) {
            self.limits = limits
            self.known = known
        }

        private func stop(_ parser: XMLParser, _ reason: DashRefusal) {
            refusal = refusal ?? reason
            parser.abortParsing()
        }

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String]
        ) {
            guard refusal == nil else { return }
            if name == "S" { entries += 1 } else { elements += 1 }
            guard entries <= limits.timelineEntries, elements <= limits.elements,
                open.count + skipped < limits.depth,
                (entries + elements) % 512 != 0 || ContinuousClock.now - started < limits.time
            else { return stop(parser, .tooLarge) }
            guard skipped == 0, known.contains(name) else {
                skipped += 1
                return
            }
            guard attributes.values.allSatisfy({ $0.utf8.count <= limits.text }) else {
                return stop(parser, .tooLarge)
            }
            let element = DashElement(name: name, attributes: attributes)
            if name == "S" {
                do {
                    guard let timeline = open.last, timeline.name == "SegmentTimeline",
                        let duration = try element.integer("d"), duration > 0
                    else { return stop(parser, .unreadable) }
                    let repeats = element.string("r").map { Int64($0) } ?? 0
                    guard let repeats else { return stop(parser, .unreadable) }
                    timeline.timeline.append(
                        DashTimelineEntry(time: try element.integer("t"), duration: duration, repeats: repeats))
                } catch {
                    return stop(parser, error)
                }
            } else if let parent = open.last {
                guard parent.name == "SegmentList" || parent.children.count < limits.children else {
                    return stop(parser, .tooLarge)
                }
                parent.children.append(element)
            } else {
                root = element
            }
            open.append(element)
        }

        func parser(
            _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
        ) {
            if skipped > 0 { skipped -= 1 } else { _ = open.popLast() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard skipped == 0, let element = open.last, element.name == "BaseURL" || element.name == "Label" else {
                return
            }
            element.text += string
            if element.text.utf8.count > limits.text { stop(parser, .tooLarge) }
        }

        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            self.parser(parser, foundCharacters: String(decoding: block, as: UTF8.self))
        }

        // A second lock behind the search for a document type.
        func parser(
            _ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?
        ) { stop(parser, .unreadable) }

        func parser(
            _ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?,
            systemID: String?
        ) { stop(parser, .unreadable) }

        func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? {
            stop(parser, .unreadable)
            return nil
        }
    }
}
