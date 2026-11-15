//
//  PDFDocuments.swift
//  BrowserCore
//
//  PDF links. WebKit on tvOS shows a PDF as a blank white page, so a main-frame response that
//  is a PDF becomes a download in the web view's own session (the site's cookies apply) and opens
//  in the reader, a web view of its own where Mozilla's PDF.js draws the pages inside WebKit's
//  sandboxed web content process. This file holds the decisions: which responses count as a PDF,
//  the size cap, what the reader's `wbpdf:` scheme serves and the policy on every answer, what the
//  reader's page says back, the reader's title, how the remote turns pages, and where the reader
//  stood in each document during the session (docs/engine.md, PDFs).
//

import Foundation

public enum PDFResponse {
    /// What the browser does with a response.
    public enum Verdict: Equatable, Sendable {
        /// A PDF: download it and open the reader.
        case open
        /// A file WebKit cannot show and nothing names: download it, and open the reader only
        /// if its first bytes are a PDF's.
        case sniff
        /// WebKit's, as before.
        case leave
    }

    /// The largest file the reader downloads: 30 MB (100 MB until 2026-11-15). What a person reads
    /// on a TV (a menu, a ticket, a paper, a manual) is a few MB; a scanned book can pass 30 MB, and
    /// it would take a long time on the TV's network. The whole file goes to the reader's web
    /// content process, and PDF.js holds it and its pages in memory there, so the cap also bounds
    /// that process's memory on the TV.
    public static let maximumBytes: Int64 = 30 * 1024 * 1024

    /// The most pages the reader opens: 1,000. The remote turns one page per press, so a longer
    /// document is not read on a TV; a long book is 500 to 1,000 pages. PDF.js reads the count from
    /// the file's page tree as it opens it, before any page is drawn, so the check costs nothing; a
    /// count far past that is more often a broken or crafted file than a document.
    public static let maximumPages = 1000

    /// Types that say PDF, the official one and the ones servers still send.
    static let pdfTypes: Set<String> = [
        "application/pdf", "application/x-pdf", "application/acrobat", "applications/vnd.pdf", "text/pdf",
        "text/x-pdf",
    ]
    /// Types that say only "a file": the name or the bytes decide.
    static let genericTypes: Set<String> = [
        "application/octet-stream", "binary/octet-stream", "application/download", "application/force-download",
        "application/x-download", "application/unknown", "application/binary",
    ]

    /// Decides for a response. `suggestedFilename` is URLResponse's, which reads
    /// Content-Disposition's file name first. A subframe's response is always WebKit's.
    public static func verdict(
        mimeType: String?, url: URL?, suggestedFilename: String?, isMainFrame: Bool, canShowMIMEType: Bool
    ) -> Verdict {
        guard isMainFrame else { return .leave }
        let type = normalized(mimeType)
        if pdfTypes.contains(type) { return .open }
        guard type.isEmpty || genericTypes.contains(type) else { return .leave }
        if hasPDFName(url?.path) || hasPDFName(suggestedFilename) { return .open }
        return canShowMIMEType ? .leave : .sniff
    }

    /// True when a server's declared length is over the cap. Unknown (-1) is not: the download
    /// is then stopped once it passes the cap (`isOverCap(received:)`).
    public static func isTooLarge(expectedLength: Int64) -> Bool {
        expectedLength > maximumBytes
    }

    /// True once a download without a declared length has received more than the cap.
    public static func isOverCap(received: Int64) -> Bool {
        received > maximumBytes
    }

    /// How many bytes `looksLikePDF` reads.
    public static let prefixLength = 1024

    /// True when `prefix` holds `%PDF-` in its first 1,024 bytes: where PDF readers look for the
    /// header, since some files carry a few bytes of junk before it.
    public static func looksLikePDF(_ prefix: Data) -> Bool {
        let bytes = Array(prefix.prefix(prefixLength))
        let marker = Array("%PDF-".utf8)
        guard bytes.count >= marker.count else { return false }
        for start in 0...(bytes.count - marker.count) where bytes[start..<start + marker.count].elementsEqual(marker) {
            return true
        }
        return false
    }

    /// The type without parameters, in lower case.
    static func normalized(_ mimeType: String?) -> String {
        (mimeType ?? "").split(separator: ";").first.map {
            $0.trimmingCharacters(in: .whitespaces).lowercased()
        } ?? ""
    }

    static func hasPDFName(_ name: String?) -> Bool {
        guard let name else { return false }
        return name.lowercased().hasSuffix(".pdf")
    }
}

public enum PDFTitle {
    /// The reader's title: the document's own title, else the file's name, else the address's
    /// last part, else its host. URLResponse names a file it knows nothing about "Unknown".
    public static func display(documentTitle: String?, suggestedFilename: String?, url: URL) -> String {
        if let title = documentTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        if let name = suggestedFilename?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
            name != "Unknown"
        {
            return name
        }
        let last = url.lastPathComponent
        if !last.isEmpty, last != "/" { return last }
        return url.host() ?? url.absoluteString
    }
}

/// What a remote arrow does in the reader (docs/remote-controls.md). Right and Down go to the
/// next page, Left and Up to the previous one, as the arrows move through a page's links. At the
/// first page Up raises the toolbar and Left opens the sidebar, as they do at a page's top and
/// leading edge; at the last page Right and Down do nothing.
public enum PDFPageTurn {
    public enum Arrow: Sendable { case up, down, left, right }

    public enum Action: Equatable, Sendable {
        case page(Int)
        case raiseToolbar
        case openSidebar
        case nothing
    }

    /// `page` counts from 0.
    public static func action(for arrow: Arrow, page: Int, pageCount: Int) -> Action {
        switch arrow {
        case .right, .down:
            return page + 1 < pageCount ? .page(page + 1) : .nothing
        case .left, .up:
            if page > 0 { return .page(page - 1) }
            return arrow == .up ? .raiseToolbar : .openSidebar
        }
    }
}

/// The reader's page: the app's own `pdf-viewer.html` with PDF.js, in a web view of its own
/// (`PDFReaderViewController`), served from the `wbpdf:` scheme. The page asks the scheme for its
/// files and for the document; nothing else answers it.
public enum PDFViewer {
    public static let scheme = "wbpdf"
    public static let host = "viewer"
    /// The page the reader loads.
    public static let pageURL = URL(string: "wbpdf://viewer/pdf-viewer.html")!
    /// The script message handler the page posts to (`Message`).
    public static let handlerName = "pdf"
    /// How long the page may take to open the document before the reader gives up: PDF.js reads a
    /// 30 MB file in a few seconds, so a page still silent after this is stuck in a damaged file.
    public static let openTimeout: Duration = .seconds(30)

    /// What a `wbpdf:` address asks for.
    public enum Resource: Equatable, Sendable {
        /// One of the reader's own files, at the top of the app's bundle.
        case page(String)
        /// A file of PDF.js, by its path inside `PDFjs.bundle` (scripts/pdfjs/bundle.mts).
        case library(String)
        /// The document the reader shows.
        case document
    }

    /// The reader's own files (Browser/Resources/PDFViewer).
    static let pageFiles: Set<String> = ["pdf-viewer.html", "pdf-viewer.js", "pdf-viewer.css", "pdf-layout.js"]
    /// The folders of `PDFjs.bundle` the page may load from.
    static let libraryFolders: Set<String> = ["build", "cmaps", "standard_fonts", "wasm", "iccs"]
    static let documentName = "document.pdf"

    /// What `url` asks for, or nil: another scheme, host, port or user, an unknown file, or a path
    /// with an empty, `.` or `..` part (escaped or not), a backslash or a control character, which
    /// could reach outside PDF.js's folder.
    public static func resource(for url: URL) -> Resource? {
        guard url.scheme?.lowercased() == scheme, url.host(percentEncoded: false)?.lowercased() == host,
            url.port == nil, url.user == nil, url.password == nil
        else { return nil }
        let path = url.path(percentEncoded: false)
        guard path.hasPrefix("/") else { return nil }
        let parts = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for part in parts {
            guard !part.isEmpty, part != ".", part != "..", !part.contains("\\"),
                !part.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
            else { return nil }
        }
        if parts.count == 1 {
            if parts[0] == documentName { return .document }
            return pageFiles.contains(parts[0]) ? .page(parts[0]) : nil
        }
        guard parts.count >= 3, parts[0] == "pdfjs", libraryFolders.contains(parts[1]) else { return nil }
        return .library(parts.dropFirst().joined(separator: "/"))
    }

    /// The type each answer declares. WebKit runs a module script or worker only with a script
    /// type, and compiles WebAssembly from a stream only with `application/wasm`.
    public static func contentType(for name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "html": "text/html; charset=utf-8"
        case "js", "mjs": "text/javascript; charset=utf-8"
        case "css": "text/css; charset=utf-8"
        case "wasm": "application/wasm"
        case "pdf": "application/pdf"
        case "ttf": "font/ttf"
        default: "application/octet-stream"
        }
    }

    /// Sent with every answer, so the page and PDF.js's worker (whose policy comes from its own
    /// answer, not the page's) load only from the reader's scheme and reach no network:
    /// `'self'` is `wbpdf://viewer`. WebAssembly may compile (the image decoders); no `eval`,
    /// no inline script, no frames, no forms.
    public static let contentSecurityPolicy = [
        "default-src 'none'",
        "script-src 'self' 'wasm-unsafe-eval'",
        "worker-src 'self'",
        "connect-src 'self'",
        "img-src 'self' blob: data:",
        "font-src 'self' blob: data:",
        "style-src 'self'",
        "base-uri 'none'",
        "form-action 'none'",
        "frame-src 'none'",
        "object-src 'none'",
    ].joined(separator: "; ")

    /// The reader's content rule list, a second wall under the policy: WebKit blocks every
    /// address of the network schemes before it is requested, whatever the page or the worker
    /// asks for. One rule per scheme: a content rule's `url-filter` takes no `|` (WebKit refused
    /// to compile `^(https?|wss?)://`, WKErrorDomain 6, tvOS 27.2 simulator).
    public static let ruleList =
        "["
        + ["^https?://", "^wss?://", "^ftps?://"].map {
            #"{"trigger":{"url-filter":"\#($0)"},"action":{"type":"block"}}"#
        }.joined(separator: ",") + "]"

    /// What the page posts to the `pdf` handler.
    public enum Message: Equatable, Sendable {
        /// The document opened: its pages and its own title, if it has one.
        case opened(pageCount: Int, title: String?)
        /// PDF.js could not open it; `locked` when it needs a password. `detail` is PDF.js's error,
        /// for the diagnostics log.
        case failed(locked: Bool, detail: String)
        /// A page is on screen, or `failure` says why it could not be drawn.
        case shown(page: Int, failure: String?)
        /// Find on Page moved to a match on another page.
        case moved(page: Int)
        /// The answer to the app's call numbered `id`.
        case reply(id: Int, value: String?)

        /// The message in a body WebKit made of a JavaScript object, or nil for anything else.
        public init?(body: Any) {
            guard let body = body as? [String: Any], let type = body["type"] as? String else { return nil }
            func number(_ key: String) -> Int? {
                guard let value = body[key] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
                    value.doubleValue == value.doubleValue.rounded(), let int = Int(exactly: value.doubleValue)
                else { return nil }
                return int
            }
            switch type {
            case "opened":
                guard let pages = number("pages"), pages > 0 else { return nil }
                self = .opened(pageCount: pages, title: body["title"] as? String)
            case "failed":
                self = .failed(locked: body["reason"] as? String == "locked", detail: body["detail"] as? String ?? "")
            case "shown":
                guard let page = number("page"), page >= 0 else { return nil }
                self = .shown(page: page, failure: body["failed"] as? String)
            case "moved":
                guard let page = number("page"), page >= 0 else { return nil }
                self = .moved(page: page)
            case "reply":
                guard let id = number("id") else { return nil }
                self = .reply(id: id, value: body["value"] as? String)
            default:
                return nil
            }
        }
    }

    /// The call that draws `page` (from 0), fitted or zoomed.
    public static func show(page: Int, zoomed: Bool) -> String {
        "viewer.show(\(page), \(zoomed))"
    }

    /// The call that moves the zoomed page by a swipe's points; the page scrolls the other way so
    /// it follows the finger.
    public static func scroll(byX dx: Double, y dy: Double) -> String {
        "viewer.scrollBy(\(-dx), \(-dy))"
    }

    /// The call that counts `query`'s matches in the document, answered as reply `id`.
    public static func find(id: Int, query: String) -> String {
        "viewer.find(\(id), \(jsonString(query)))"
    }

    /// The call that goes to the next (1) or previous (-1) match, answered as reply `id` with
    /// "current/total".
    public static func findStep(id: Int, delta: Int) -> String {
        "viewer.findStep(\(id), \(delta))"
    }

    /// `text` as a JavaScript string literal.
    static func jsonString(_ text: String) -> String {
        guard let data = try? JSONEncoder().encode(text), let literal = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        // JSON allows U+2028 and U+2029 in strings; older JavaScript does not.
        return literal.replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}

/// Where the reader stood in each document, for the session: memory only, never written. Normal
/// tabs keep one for the app's run, private tabs one that ends with the last private tab.
public struct PDFPlaces: Equatable, Sendable {
    /// The most documents remembered; the oldest goes first.
    public static let maxEntries = 100

    private var pages: [String: Int] = [:]
    /// Keys oldest first, for the cap.
    private var order: [String] = []

    public init() {}

    public var count: Int { pages.count }

    /// The key for a document: its address without the fragment, so `#page=2` and the plain
    /// link are one document.
    public static func key(for url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        parts.fragment = nil
        return parts.string ?? url.absoluteString
    }

    /// The page to open at, from 0: the one remembered, kept inside the document's pages (a file
    /// that changed may have fewer), else the first.
    public func page(for url: URL, pageCount: Int) -> Int {
        guard pageCount > 0, let page = pages[Self.key(for: url)] else { return 0 }
        return min(max(page, 0), pageCount - 1)
    }

    /// Keeps `page` for the document as the newest; past `maxEntries` the oldest goes.
    public mutating func set(page: Int, for url: URL) {
        let key = Self.key(for: url)
        order.removeAll { $0 == key }
        pages[key] = max(page, 0)
        order.append(key)
        while order.count > Self.maxEntries { pages[order.removeFirst()] = nil }
    }
}
