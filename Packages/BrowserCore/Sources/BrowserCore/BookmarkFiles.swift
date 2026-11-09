//
//  BookmarkFiles.swift
//  BrowserCore
//
//  Bookmarks in and out through the phone (docs/remote.md, Bookmarks on the phone). The phone
//  sends a file the user picked; the TV reads it here, works out what it would add to the active
//  profile (`BookmarkImport`), and adds it once the phone says so. Export writes the profile's
//  bookmarks as the Netscape bookmark file every desktop browser imports.
//
//  Two formats come in:
//  - The Netscape bookmark file (`<!DOCTYPE NETSCAPE-Bookmark-file-1>`), what Safari, Chrome,
//    Firefox and Edge export: nested `<DL>` lists of `<DT><H3>` folders and `<DT><A HREF>` links.
//  - A plain list, one `URL name` per line (Samsung's TV browser exports its favourites so).
//
//  The TV keeps no folders: a bookmark either is a favourite (on the start page) or is not. The
//  links directly in the browser's bar become favourites: the folder marked
//  `PERSONAL_TOOLBAR_FOLDER="true"` (Chrome, Firefox, Edge, and this app's own export), or Safari's
//  Favorites folder, which its export does not mark: the first top-level folder of a file that
//  holds Safari's Reading List, or one named Favorites. Links in folders under the bar, and every
//  other link, become bookmarks. Every line of a plain list is a favourite. Only `http` and
//  `https` addresses come in; bookmarklets and the like are counted as skipped.
//

import Foundation

/// One bookmark as a file holds it.
public struct BookmarkEntry: Sendable, Equatable {
    public var title: String
    public var url: URL
    public var isFavorite: Bool
    /// When it was added, if the file says (`ADD_DATE`).
    public var added: Date?

    public init(title: String, url: URL, isFavorite: Bool, added: Date? = nil) {
        self.title = title
        self.url = url
        self.isFavorite = isFavorite
        self.added = added
    }
}

public enum BookmarkFile {
    /// Longest title kept, in characters; longer ones are cut. A title on a tile shows about 16.
    public static let maxTitle = 200
    /// Longest address taken, in characters (the phone remote's own limit for an address).
    public static let maxURL = 2_048
    /// Most links read from one file; the TV keeps at most 1,500 bookmarks anyway.
    public static let maxEntries = 5_000

    public struct Parsed: Sendable, Equatable {
        public var entries: [BookmarkEntry] = []
        /// Links that are not web addresses (`javascript:` bookmarklets, `file:`, `place:`), or
        /// longer than `maxURL`, and lines of a list that do not start with one.
        public var skipped = 0
        /// Links past `maxEntries`, not read.
        public var overflow = 0
    }

    /// The bookmarks in `text`: a Netscape bookmark file, else a list of `URL name` lines.
    public static func parse(_ text: String) -> Parsed {
        isNetscape(text) ? parseHTML(text) : parseList(text)
    }

    static func isNetscape(_ text: String) -> Bool {
        let head = text.prefix(4_096).lowercased()
        return head.contains("<!doctype netscape-bookmark-file") || head.contains("<dl") || head.contains("<a href")
    }

    // MARK: Plain list

    static func parseList(_ text: String) -> Parsed {
        var parsed = Parsed()
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("//") { continue }
            let parts = trimmed.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard let url = webURL(String(parts[0])) else {
                parsed.skipped += 1
                continue
            }
            guard parsed.entries.count < maxEntries else {
                parsed.overflow += 1
                continue
            }
            let title = parts.count > 1 ? String(parts[1]) : ""
            parsed.entries.append(BookmarkEntry(title: cleanTitle(title, url: url), url: url, isFavorite: true))
        }
        return parsed
    }

    // MARK: Netscape bookmark file

    private struct Folder {
        var name: String
        var isToolbar: Bool
        /// Safari marks its Reading List folder `id="com.apple.ReadingList"`.
        var isSafari: Bool
        var isTopLevel: Bool
    }

    private struct Link {
        var href: String
        var title: String
        var added: Date?
        /// The folder the link is directly in, an index into the folders; nil at the top.
        var folder: Int?
    }

    /// Names Safari gives its bar's folder in an export, in the app's two languages.
    static let favoritesFolderNames: Set<String> = ["favorites", "favourites", "favoriler", "favorites bar"]

    static func parseHTML(_ text: String) -> Parsed {
        var scanner = TagScanner(text)
        var folders: [Folder] = []
        var links: [Link] = []
        /// The open `<DL>` lists, innermost last: the folder each one belongs to, nil for a list
        /// no `<H3>` named (Chrome's outer list).
        var lists: [Int?] = []
        /// A folder whose name was read and whose `<DL>` comes next.
        var named: Int?
        var parsed = Parsed()

        while let tag = scanner.nextTag() {
            switch (tag.name, tag.isEnd) {
            case ("h3", false):
                let name = decodeEntities(scanner.text(until: "h3"))
                let isTopLevel = lists.allSatisfy { $0 == nil }
                folders.append(
                    Folder(
                        name: collapse(name),
                        isToolbar: tag.attributes["personal_toolbar_folder"]?.lowercased() == "true",
                        isSafari: tag.attributes["id"]?.hasPrefix("com.apple.") == true, isTopLevel: isTopLevel))
                named = folders.count - 1
            case ("dl", false):
                lists.append(named)
                named = nil
            case ("dl", true):
                if !lists.isEmpty { lists.removeLast() }
                named = nil
            case ("a", false):
                let title = scanner.text(until: "a")
                guard let href = tag.attributes["href"] else { continue }
                let folder = lists.last(where: { $0 != nil }) ?? nil
                links.append(
                    Link(
                        href: decodeEntities(href), title: title, added: date(tag.attributes["add_date"]),
                        folder: folder))
            default:
                break
            }
        }

        let favorites =
            folders.firstIndex(where: \.isToolbar)
            ?? folders.firstIndex { $0.isTopLevel && favoritesFolderNames.contains($0.name.lowercased()) }
            ?? (folders.contains(where: \.isSafari) ? folders.firstIndex(where: \.isTopLevel) : nil)
        for link in links {
            guard let url = webURL(link.href) else {
                parsed.skipped += 1
                continue
            }
            guard parsed.entries.count < maxEntries else {
                parsed.overflow += 1
                continue
            }
            parsed.entries.append(
                BookmarkEntry(
                    title: cleanTitle(decodeEntities(link.title), url: url), url: url,
                    isFavorite: favorites != nil && link.folder == favorites, added: link.added))
        }
        return parsed
    }

    /// `ADD_DATE`: seconds since 1970 in every browser's export; milliseconds and microseconds
    /// are read too. A time before 1990 or after 2100 is dropped.
    static func date(_ value: String?) -> Date? {
        guard let value, var seconds = Double(value), seconds > 0 else { return nil }
        if seconds > 1e14 { seconds /= 1e6 } else if seconds > 1e11 { seconds /= 1e3 }
        guard (631_152_000...4_102_444_800).contains(seconds) else { return nil }
        return Date(timeIntervalSince1970: seconds.rounded())
    }

    // MARK: Values

    /// `text` as an address the TV keeps: `http` or `https` with a host, at most `maxURL` long.
    public static func webURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxURL, let url = URL(string: trimmed),
            let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(), !host.isEmpty, url.absoluteString.count <= maxURL
        else { return nil }
        return url
    }

    /// A title as the TV keeps it: one line, no control characters, at most `maxTitle`
    /// characters; the site's name when empty.
    public static func cleanTitle(_ title: String, url: URL) -> String {
        let clean = String(collapse(title).prefix(maxTitle))
        return clean.isEmpty ? URLResolver.displayHost(url) : clean
    }

    /// Runs of white space and control characters become one space; the ends are trimmed.
    static func collapse(_ text: String) -> String {
        var out = ""
        var space = false
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) || CharacterSet.controlCharacters.contains(scalar) {
                space = !out.isEmpty
            } else {
                if space { out.append(" ") }
                space = false
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
    ]

    /// `&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`, `&nbsp;` and numeric references; anything
    /// else stays as written.
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semicolon = after.prefix(10).firstIndex(of: ";") {
                let name = String(after[..<semicolon])
                var decoded: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    decoded = UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) }
                } else if name.hasPrefix("#") {
                    decoded = UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String($0) }
                } else {
                    decoded = namedEntities[name.lowercased()]
                }
                if let decoded {
                    out += decoded
                    rest = after[after.index(after: semicolon)...]
                    continue
                }
            }
            out += "&"
            rest = after
        }
        return out + rest
    }

    // MARK: Export

    /// The Netscape bookmark file for `entries`: the favourites in a folder marked as the
    /// browser's bar (`PERSONAL_TOOLBAR_FOLDER`), named `favoritesFolder`, the other bookmarks
    /// after it. Read back by `parse`, it gives the same bookmarks.
    public static func html(_ entries: [BookmarkEntry], favoritesFolder: String) -> String {
        func link(_ entry: BookmarkEntry, indent: String) -> String {
            let date = entry.added.map { " ADD_DATE=\"\(Int($0.timeIntervalSince1970))\"" } ?? ""
            return "\(indent)<DT><A HREF=\"\(escape(entry.url.absoluteString))\"\(date)>\(escape(entry.title))</A>\n"
        }
        var out = """
            <!DOCTYPE NETSCAPE-Bookmark-file-1>
            <!-- Bookmarks exported from the Apple TV's web browser. -->
            <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
            <TITLE>Bookmarks</TITLE>
            <H1>Bookmarks</H1>
            <DL><p>

            """
        out += "    <DT><H3 PERSONAL_TOOLBAR_FOLDER=\"true\">\(escape(favoritesFolder))</H3>\n    <DL><p>\n"
        for entry in entries where entry.isFavorite { out += link(entry, indent: "        ") }
        out += "    </DL><p>\n"
        for entry in entries where !entry.isFavorite { out += link(entry, indent: "    ") }
        return out + "</DL><p>\n"
    }

    static func escape(_ text: String) -> String {
        var out = ""
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(character)
            }
        }
        return out
    }
}

/// Reads the tags of a Netscape bookmark file in order. Comments and `<!DOCTYPE>` are skipped;
/// attribute names come lowercased, values quoted with `"` or `'` or unquoted, as written (the
/// caller decodes entities).
struct TagScanner {
    struct Tag {
        var name: String
        var isEnd: Bool
        var attributes: [String: String]
    }

    private let bytes: [UInt8]
    private var index = 0

    init(_ text: String) {
        bytes = Array(text.utf8)
    }

    private static let lt = UInt8(ascii: "<")
    private static let gt = UInt8(ascii: ">")

    mutating func nextTag() -> Tag? {
        while index < bytes.count {
            guard bytes[index] == Self.lt else {
                index += 1
                continue
            }
            if starts(with: "<!--") {
                index = find("-->").map { $0 + 3 } ?? bytes.count
                continue
            }
            if starts(with: "<!") || starts(with: "<?") {
                index = find(">").map { $0 + 1 } ?? bytes.count
                continue
            }
            var cursor = index + 1
            let isEnd = cursor < bytes.count && bytes[cursor] == UInt8(ascii: "/")
            if isEnd { cursor += 1 }
            let nameStart = cursor
            while cursor < bytes.count, Self.isNameByte(bytes[cursor]) { cursor += 1 }
            guard cursor > nameStart else {
                index += 1  // a lone "<" in text
                continue
            }
            let name = String(decoding: bytes[nameStart..<cursor], as: UTF8.self).lowercased()
            var attributes: [String: String] = [:]
            while cursor < bytes.count, bytes[cursor] != Self.gt {
                if Self.isSpace(bytes[cursor]) || bytes[cursor] == UInt8(ascii: "/") {
                    cursor += 1
                    continue
                }
                let keyStart = cursor
                while cursor < bytes.count, !Self.isSpace(bytes[cursor]), bytes[cursor] != UInt8(ascii: "="),
                    bytes[cursor] != Self.gt
                {
                    cursor += 1
                }
                let key = String(decoding: bytes[keyStart..<cursor], as: UTF8.self).lowercased()
                while cursor < bytes.count, Self.isSpace(bytes[cursor]) { cursor += 1 }
                var value = ""
                if cursor < bytes.count, bytes[cursor] == UInt8(ascii: "=") {
                    cursor += 1
                    while cursor < bytes.count, Self.isSpace(bytes[cursor]) { cursor += 1 }
                    if cursor < bytes.count, bytes[cursor] == UInt8(ascii: "\"") || bytes[cursor] == UInt8(ascii: "'") {
                        let quote = bytes[cursor]
                        let valueStart = cursor + 1
                        cursor = valueStart
                        while cursor < bytes.count, bytes[cursor] != quote { cursor += 1 }
                        value = String(decoding: bytes[valueStart..<min(cursor, bytes.count)], as: UTF8.self)
                        cursor += 1
                    } else {
                        let valueStart = cursor
                        while cursor < bytes.count, !Self.isSpace(bytes[cursor]), bytes[cursor] != Self.gt {
                            cursor += 1
                        }
                        value = String(decoding: bytes[valueStart..<cursor], as: UTF8.self)
                    }
                }
                if !key.isEmpty, attributes[key] == nil { attributes[key] = value }
            }
            index = min(cursor + 1, bytes.count)
            return Tag(name: name, isEnd: isEnd, attributes: attributes)
        }
        return nil
    }

    /// The text from here to the next tag, which should be `</name>`; that end tag is consumed.
    /// Any other tag ends the text and is left for `nextTag`.
    mutating func text(until name: String) -> String {
        let start = index
        while index < bytes.count, bytes[index] != Self.lt { index += 1 }
        let text = String(decoding: bytes[start..<index], as: UTF8.self)
        if starts(with: "</\(name)") {
            index = find(">").map { $0 + 1 } ?? bytes.count
        }
        return text
    }

    private func starts(with prefix: String) -> Bool {
        let prefix = Array(prefix.utf8)
        guard index + prefix.count <= bytes.count else { return false }
        for (offset, byte) in prefix.enumerated() where Self.lower(bytes[index + offset]) != Self.lower(byte) {
            return false
        }
        return true
    }

    private func find(_ needle: String) -> Int? {
        let needle = Array(needle.utf8)
        guard needle.count <= bytes.count else { return nil }
        var position = index
        while position + needle.count <= bytes.count {
            if bytes[position] == needle[0], Array(bytes[position..<position + needle.count]) == needle {
                return position
            }
            position += 1
        }
        return nil
    }

    private static func lower(_ byte: UInt8) -> UInt8 {
        byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z") ? byte + 32 : byte
    }

    private static func isNameByte(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
            || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
            || (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C
    }
}

/// What an import adds to a profile's bookmarks, within their share of the defaults budget
/// (`DefaultsBudget.bookmarks`). The TV works it out twice: for the phone's preview, and again
/// when the phone says Add, against the bookmarks as they are then.
public enum BookmarkImport {
    public struct Report: Sendable, Equatable {
        /// Added, and on the start page.
        public var favorites = 0
        /// Added as bookmarks only.
        public var bookmarks = 0
        /// Already among the profile's bookmarks, or earlier in the same file.
        public var duplicates = 0
        /// Not web addresses (`BookmarkFile.Parsed.skipped`).
        public var skipped = 0
        /// Left out for lack of room: the share is full, or the file held more than the TV reads.
        public var full = 0

        public var added: Int { favorites + bookmarks }

        public init() {}
    }

    /// `existing` with the new entries of `parsed` after them, in the file's order. An address
    /// already there (by `URL.normalizedForComparison`, as the TV's own Favorite does) is not
    /// added again, nor is one that comes twice in the file. Entries are added while the
    /// bookmarks still fit `share` (`DefaultsBudget.canAdd`'s rule); one that does not fit is
    /// counted in `full`, and a smaller one after it may still fit. Nothing already saved is
    /// changed or dropped.
    public static func merge<Record: Encodable>(
        _ parsed: BookmarkFile.Parsed, into existing: [Record], url: (Record) -> URL,
        make: (BookmarkEntry) -> Record, share: DefaultsBudget.Share = DefaultsBudget.bookmarks
    ) -> (records: [Record], report: Report) {
        var report = Report()
        report.skipped = parsed.skipped
        report.full = parsed.overflow
        let encoder = JSONEncoder()
        var seen = Set(existing.map { url($0).normalizedForComparison })
        var records = existing
        var bytes = (try? encoder.encode(existing).count) ?? 2
        for entry in parsed.entries {
            guard seen.insert(entry.url.normalizedForComparison).inserted else {
                report.duplicates += 1
                continue
            }
            let record = make(entry)
            let size = (try? encoder.encode(record).count) ?? Int.max
            let added = size + (records.isEmpty ? 0 : 1)  // the comma before every item but the first
            guard records.count < share.maxItems, size <= share.maxItemBytes, bytes + added <= share.maxBytes else {
                report.full += 1
                continue
            }
            records.append(record)
            bytes += added
            if entry.isFavorite { report.favorites += 1 } else { report.bookmarks += 1 }
        }
        return (records, report)
    }
}

/// The favourites' order, which the phone changes: favourites are the bookmarks marked so, in
/// the bookmarks' own order, so a move permutes them among their own places and every other
/// bookmark keeps its place.
public enum FavoriteOrder {
    /// `records` with favourite `id` moved to place `to` among the favourites (clamped to the
    /// first and last); nil when no favourite has that id.
    public static func moved<Record: Identifiable>(
        _ records: [Record], isFavorite: (Record) -> Bool, id: Record.ID, to: Int
    ) -> [Record]? {
        let slots = records.indices.filter { isFavorite(records[$0]) }
        var favorites = slots.map { records[$0] }
        guard let from = favorites.firstIndex(where: { $0.id == id }) else { return nil }
        let target = max(0, min(favorites.count - 1, to))
        favorites.insert(favorites.remove(at: from), at: target)
        var result = records
        for (slot, favorite) in zip(slots, favorites) { result[slot] = favorite }
        return result
    }
}
