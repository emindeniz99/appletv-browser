//
//  DiagnosticsReader.swift
//  BrowserCore
//
//  The diagnostics log as a phone may read it (docs/remote.md, Diagnostics on the phone): each
//  line parsed and sorted into a kind for the phone's filter, the unexpected ends picked out with
//  the build they happened in, and every address a phone may not see replaced.
//
//  The log is device-wide, so a page line of one profile would show its sites to a phone of
//  another. Since 2026-11-10 a line that names an address carries the place of the profile that
//  wrote it (`DiagnosticsLog.line(_:_:at:profile:)`, "[profile 2]"), as the log names profiles
//  everywhere, never by name. A phone sees the addresses of its active profile's lines only:
//
//  - another profile's line: each address becomes "(another profile)";
//  - a line that tells the site without an address (`tellsSite`) carries the tag too, and becomes
//    "(another profile)" as a whole;
//  - a line from before the tags: shown when no profile has a PIN, else its addresses are hidden;
//  - Guest sees no address at all; a private tab's page is "(private tab)" already.
//
//  Places move up when a profile before them is deleted; the log says so ("Deleted profile 2"),
//  and the reader follows the viewer's place back through each deletion, so an older line of the
//  profile now at place 2 that was then at place 3 is still its own.
//

import Foundation

/// One line of the diagnostics log, read.
public struct DiagnosticsEntry: Equatable, Sendable {
    /// What the phone's filter sorts by.
    public enum Kind: String, CaseIterable, Sendable {
        case launch, page, process, video, blockLists, remote, memory, other
    }

    /// The line as the phone may have it (addresses replaced), without its newline.
    public var line: String
    /// The ISO 8601 time the line starts with.
    public var time: String
    public var category: String
    /// The place of the profile that wrote a line naming an address, when the line says.
    public var profile: Int?
    /// The message, after the category and the tag.
    public var message: String
    public var kind: Kind
    /// The run ended without leaving the front, a page's web content process ended, or memory
    /// ran short: the phone's list of unexpected ends.
    public var isUnexpectedEnd: Bool
    /// The build an unexpected end happened in: the crash marker's own, else the last launch
    /// line's before it.
    public var build: String?
}

extension DiagnosticsLog {
    /// What a page line carries after its category: the writing profile's place.
    public static func profileTag(_ place: Int) -> String { "[profile \(place)]" }

    /// `line(_:_:at:)` with the place of the active profile: a message that names an address, or
    /// tells the site without one, gets that place as its tag (`profileTag`), so a phone of another
    /// profile can be kept from it.
    public static func line(_ category: Category, _ message: String, at date: Date, profile: Int?) -> String {
        guard let profile, DiagnosticsReader.namesAddress(message) || DiagnosticsReader.tellsSite(message) else {
            return line(category, message, at: date)
        }
        return line(category, "\(profileTag(profile)) \(message)", at: date)
    }

    /// The line for a deleted profile, which moves every place after it up by one. The reader
    /// follows it (`DiagnosticsReader`); keep the wording.
    public static func deletedProfile(_ place: Int, now: Bool) -> String {
        "Deleted profile \(place) (\(now ? "now" : "at the next launch"))"
    }

    /// The same line for a profile that goes to Recently Deleted: it leaves the list, so the places
    /// after it move up just the same.
    public static func deletedProfileKept(_ place: Int) -> String {
        "Deleted profile \(place) (kept 30 days in Recently Deleted)"
    }
}

public enum DiagnosticsReader {
    /// Who reads the log: the phone's active profile, and whether any profile has a PIN.
    public struct Viewer: Equatable, Sendable {
        /// The active profile's place (`ProfileList.number(of:)`), 0 for Guest.
        public var place: Int
        public var isGuest: Bool
        public var anyPIN: Bool

        public init(place: Int, isGuest: Bool, anyPIN: Bool) {
            self.place = place
            self.isGuest = isGuest
            self.anyPIN = anyPIN
        }
    }

    /// What takes the place of another profile's address.
    public static let otherProfile = "(another profile)"
    /// What takes the place of an address the phone may not see whose profile is not known.
    public static let hidden = "(address hidden)"

    // MARK: Reading

    /// The lines of `text` (the old file, then the current one), oldest first, as `viewer` may
    /// read them. Lines that are not the log's own (a cut file's first half line) are left out.
    public static func entries(_ text: String, for viewer: Viewer) -> [DiagnosticsEntry] {
        var parsed = text.split(whereSeparator: \.isNewline).compactMap { parse(String($0)) }
        // Newest first: the viewer's place as it was when each line was written.
        var place = viewer.place
        for index in parsed.indices.reversed() {
            let entry = parsed[index]
            if !viewer.isGuest, let deleted = deletedPlace(entry) {
                // Lines before this one were written while the deleted profile still held `deleted`.
                if place >= deleted { place += 1 }
            }
            parsed[index] = redacted(entry, viewerPlace: place, viewer: viewer)
        }
        var build: String?
        for index in parsed.indices {
            if parsed[index].category == DiagnosticsLog.Category.launch.rawValue,
                let launched = launchBuild(parsed[index].message)
            {
                build = launched
            }
            if parsed[index].isUnexpectedEnd {
                parsed[index].build = crashBuild(parsed[index].message) ?? build
            }
        }
        return parsed
    }

    /// One line, read; nil for a line that is not the log's (no time and category).
    public static func parse(_ line: String) -> DiagnosticsEntry? {
        let fields = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false)
        guard fields.count == 3, fields[0].count >= 20, fields[0].contains("T"),
            DiagnosticsLog.Category(rawValue: String(fields[1])) != nil
        else { return nil }
        var message = String(fields[2])
        var profile: Int?
        if message.hasPrefix("[profile "), let end = message.firstIndex(of: "]"),
            let place = Int(message[message.index(message.startIndex, offsetBy: 9)..<end])
        {
            profile = place
            message = String(message[message.index(after: end)...]).trimmingCharacters(in: .whitespaces)
        }
        let category = String(fields[1])
        let kind = kind(category: category, message: message)
        return DiagnosticsEntry(
            line: line, time: String(fields[0]), category: category, profile: profile, message: message, kind: kind,
            isUnexpectedEnd: isUnexpectedEnd(kind: kind, message: message), build: nil)
    }

    /// The kind the phone filters by, from the category and, for the engine's and the store's
    /// lines, the message.
    static func kind(category: String, message: String) -> DiagnosticsEntry.Kind {
        if message.hasPrefix("Web content process ended") { return .process }
        switch DiagnosticsLog.Category(rawValue: category) {
        case .launch: return .launch
        case .memory: return .memory
        case .video: return .video
        case .remote: return .remote
        default: break
        }
        let lower = message.lowercased()
        if lower.contains("block list") || lower.contains("content rule list") || lower.hasPrefix("advanced rule") {
            return .blockLists
        }
        return category == DiagnosticsLog.Category.navigation.rawValue ? .page : .other
    }

    static func isUnexpectedEnd(kind: DiagnosticsEntry.Kind, message: String) -> Bool {
        switch kind {
        case .launch: message.hasPrefix("Previous run ended unexpectedly")
        case .process: true
        case .memory: message.hasPrefix("Memory warning")
        default: false
        }
    }

    /// "Launch 1.0 (12), 4f2a9c1, tvOS 27.2, …": the build, everything before ", tvOS ".
    static func launchBuild(_ message: String) -> String? {
        guard message.hasPrefix("Launch "), let end = message.range(of: ", tvOS ") else { return nil }
        return String(message[message.index(message.startIndex, offsetBy: 7)..<end.lowerBound])
    }

    /// The crash marker's own build (`RunMarker.previousRunLine`): "(in front since <time>,
    /// <build>); crash reports: …".
    static func crashBuild(_ message: String) -> String? {
        guard let since = message.range(of: "(in front since "), let end = message.range(of: "); crash reports"),
            since.upperBound < end.lowerBound
        else { return nil }
        let inside = message[since.upperBound..<end.lowerBound]
        guard let comma = inside.range(of: ", ") else { return nil }
        return String(inside[comma.upperBound...])
    }

    /// The place a "Deleted profile N" line names.
    static func deletedPlace(_ entry: DiagnosticsEntry) -> Int? {
        guard entry.category == DiagnosticsLog.Category.storage.rawValue, entry.message.hasPrefix("Deleted profile ")
        else { return nil }
        return Int(entry.message.dropFirst(16).prefix { $0.isNumber })
    }

    // MARK: Redaction

    private static func redacted(_ entry: DiagnosticsEntry, viewerPlace: Int, viewer: Viewer) -> DiagnosticsEntry {
        let replacement: String?
        if viewer.isGuest {
            replacement = entry.profile.map { $0 == 0 ? hidden : otherProfile } ?? hidden
        } else if let profile = entry.profile {
            replacement = profile == viewerPlace ? nil : otherProfile
        } else {
            replacement = viewer.anyPIN ? hidden : nil
        }
        guard let replacement else { return entry }
        let isTold = tellsSite(entry.message)
        guard isTold || namesAddress(entry.message) else { return entry }
        var entry = entry
        let message = isTold ? replacement : replacingAddresses(in: entry.message, with: replacement)
        // The message ends the line; the time, the category and the tag stay as they were.
        if entry.line.hasSuffix(entry.message) {
            entry.line = String(entry.line.dropLast(entry.message.count)) + message
        }
        entry.message = message
        return entry
    }

    /// Whether `message` tells the site with no address in it. Only YouTube has SponsorBlock's
    /// segments, and their times name the video, since that database is public; the app's other lines
    /// about YouTube name it (docs/bugs/2026-12-24-log-tells-another-profiles-video.md). A line about a
    /// userscript or an extension begins with its name (`DiagnosticsLog.addOn`), which names the site of
    /// one made for a site, and can quote the page in an error
    /// (docs/bugs/2027-01-02-log-names-another-profiles-add-ons.md).
    public static func tellsSite(_ message: String) -> Bool {
        ["Userscript ", "Extension "].contains(where: message.hasPrefix)
            || ["SponsorBlock", "YouTube"].contains { message.range(of: $0, options: .caseInsensitive) != nil }
    }

    /// Whether `message` names an address: a URL (`scheme://…`), a host name (two or more labels,
    /// the last of letters) or an IPv4 address. Generous on purpose: a file name such as
    /// `sample.user.js` counts too, and is then only hidden when it need not be.
    public static func namesAddress(_ message: String) -> Bool {
        !addressRanges(in: message).isEmpty
    }

    /// `message` with each address `namesAddress` finds replaced by `replacement`.
    public static func replacingAddresses(in message: String, with replacement: String) -> String {
        var result = message
        for range in addressRanges(in: message).reversed() {
            result.replaceSubrange(range, with: replacement)
        }
        return result
    }

    /// Where the addresses are: whole words, with the punctuation that follows one (":" before an
    /// error, ")" or "," in a list) left outside.
    static func addressRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start = text.startIndex
        while start < text.endIndex {
            guard !text[start].isWhitespace else {
                start = text.index(after: start)
                continue
            }
            let end = text[start...].firstIndex(where: \.isWhitespace) ?? text.endIndex
            var word = start..<end
            // Opening punctuation stays outside the address too: "(https://…".
            while word.lowerBound < word.upperBound, "(\"'[<".contains(text[word.lowerBound]) {
                word = text.index(after: word.lowerBound)..<word.upperBound
            }
            while word.lowerBound < word.upperBound, ".,;:)]\"'>".contains(text[text.index(before: word.upperBound)]) {
                word = word.lowerBound..<text.index(before: word.upperBound)
            }
            if !word.isEmpty, isAddress(text[word]) { ranges.append(word) }
            start = end
        }
        return ranges
    }

    private static func isAddress(_ word: Substring) -> Bool {
        // Any URL with an authority, `blob:https://…` too.
        if let scheme = word.range(of: "://"), scheme.lowerBound > word.startIndex { return true }
        // A host, with a port and a path at most: "www.example.com", "10.0.0.2:8000/x".
        let host = word.prefix { $0 != "/" && $0 != ":" }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2,
            labels.allSatisfy({
                !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            })
        else { return false }
        if labels.count == 4, labels.allSatisfy({ $0.count <= 3 && $0.allSatisfy(\.isNumber) }) { return true }
        guard let last = labels.last, last.count >= 2, last.allSatisfy(\.isLetter) else { return false }
        // A host name has letters: "1.0.x" is not one, nor is a version.
        return host.contains { $0.isLetter }
    }
}
