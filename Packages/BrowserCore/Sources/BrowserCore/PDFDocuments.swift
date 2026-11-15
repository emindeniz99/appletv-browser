//
//  PDFDocuments.swift
//  BrowserCore
//
//  PDF links. WebKit on tvOS shows a PDF as a blank white page, so a main-frame response that
//  is a PDF becomes a download in the web view's own session (the site's cookies apply) and opens
//  in the native reader, which draws pages with CoreGraphics. This file holds the decisions: which
//  responses count as a PDF, the size cap, the reader's title, how the remote turns pages, how a
//  page fits and zooms, and where the reader stood in each document during the session
//  (docs/engine.md, PDFs).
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
    /// it would take a long time on the TV's network. CoreGraphics parses the file in the app's own
    /// process, so the less of a stranger's file it walks the better; the cap does not make a
    /// crafted file safe (a crashing file is a few hundred bytes), it bounds the memory and the time.
    public static let maximumBytes: Int64 = 30 * 1024 * 1024

    /// The most pages the reader opens: 1,000. The remote turns one page per press, so a longer
    /// document is not read on a TV; a long book is 500 to 1,000 pages. A page count far past that
    /// (CoreGraphics reads it from the file's own page tree) is more often a broken or crafted file
    /// than a document.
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

/// How the reader draws a page (CoreGraphics' `CGPDFPage`: PDFKit's `PDFView` stops the app on
/// tvOS 27.2). The page fits the screen; Select zooms it to twice that,
/// and a swipe moves around it. Each page is one picture, drawn again for each page and zoom.
public enum PDFPageLayout {
    /// The zoom Select gives.
    public static let zoom: Double = 2
    /// The longest side of a page's picture, in pixels. A fitted landscape page at 4K is 3,840
    /// pixels wide (about 33 MB); zoomed at full detail it would be 7,680 (about 130 MB), so the
    /// zoomed picture keeps the fitted one's pixels and is shown larger.
    public static let maximumPixels: Double = 4096

    /// The page's rotation (`/Rotate`) as one of 0, 90, 180 and 270.
    public static func rotation(_ angle: Int) -> Int {
        let turned = ((angle % 360) + 360) % 360
        return (turned + 45) / 90 % 4 * 90
    }

    /// The page's size as shown: its box, turned on its side for 90 and 270.
    public static func displaySize(box: CGSize, rotation angle: Int) -> CGSize {
        let turned = rotation(angle)
        return turned == 90 || turned == 270 ? CGSize(width: box.height, height: box.width) : box
    }

    /// The page's size in points to fill `bounds` without cropping, zoomed by `zoom`.
    public static func fitted(_ page: CGSize, in bounds: CGSize, zoom: Double = 1) -> CGSize {
        guard page.width > 0, page.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / page.width, bounds.height / page.height) * zoom
        return CGSize(width: page.width * scale, height: page.height * scale)
    }

    /// Pixels per point for the picture of a page `size` points large: the screen's, unless the
    /// picture would pass `maximumPixels` on its longest side.
    public static func pictureScale(for size: CGSize, screenScale: Double) -> Double {
        let longest = max(size.width, size.height)
        guard longest > 0 else { return screenScale }
        return min(screenScale, maximumPixels / longest)
    }

    /// Where a page `content` large sits in a screen `bounds` large, given where a swipe would
    /// put it: centred along a side where it fits, else kept from leaving a gap at either edge.
    public static func clampedOrigin(_ origin: CGPoint, content: CGSize, bounds: CGSize) -> CGPoint {
        func clamp(_ value: CGFloat, content: CGFloat, bounds: CGFloat) -> CGFloat {
            content <= bounds ? (bounds - content) / 2 : min(0, max(bounds - content, value))
        }
        return CGPoint(
            x: clamp(origin.x, content: content.width, bounds: bounds.width),
            y: clamp(origin.y, content: content.height, bounds: bounds.height))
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

/// The crash marker (docs/engine.md, PDFs): written just before CoreGraphics parses a file and
/// removed once the first page has drawn, or once CoreGraphics has refused the file. A marker
/// found at launch means the last run ended inside CoreGraphics, so the tab that opened it does
/// not open that document again. A private tab's marker names neither the tab nor the document:
/// private tabs do not come back after a launch, and nothing on disk may name their sites.
public struct PDFOpening: Codable, Equatable, Sendable {
    /// The tab, nil for a private one.
    public let tab: UUID?
    /// The document, as `PDFPlaces.key`; nil for a private tab.
    public let document: String?

    public init(tab: UUID, url: URL, isPrivate: Bool) {
        self.tab = isPrivate ? nil : tab
        self.document = isPrivate ? nil : PDFPlaces.key(for: url)
    }

    public var isPrivate: Bool { tab == nil }

    /// Whether this marker names `url` in `tab`: the document that stopped the app there.
    public func names(tab: UUID, url: URL) -> Bool {
        self.tab == tab && document == PDFPlaces.key(for: url)
    }

    public func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    /// The marker in `data`, nil for none or one that cannot be read.
    public static func decoded(_ data: Data?) -> PDFOpening? {
        data.flatMap { try? JSONDecoder().decode(PDFOpening.self, from: $0) }
    }
}
