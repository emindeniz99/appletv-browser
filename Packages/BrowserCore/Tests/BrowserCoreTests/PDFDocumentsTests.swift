import BrowserCore
import Foundation
import Testing

/// WebKit on tvOS shows a PDF as a blank white page. The browser takes a main-frame PDF out of
/// WebKit and opens it in the native reader, so which responses it takes decides whether a link
/// opens a document, shows nothing, or (taken wrongly) never shows a page WebKit could have shown.
@Suite struct PDFResponseTests {
    private func verdict(
        _ type: String?, _ address: String = "https://docs.example/file", name: String? = nil, main: Bool = true,
        canShow: Bool = false
    ) -> PDFResponse.Verdict {
        PDFResponse.verdict(
            mimeType: type, url: URL(string: address), suggestedFilename: name, isMainFrame: main,
            canShowMIMEType: canShow)
    }

    @Test(
        "A type that says PDF opens the reader, whatever the address and its parameters",
        arguments: [
            "application/pdf", "Application/PDF", "application/pdf; charset=binary", "application/x-pdf",
            "application/acrobat", "applications/vnd.pdf", "text/pdf", "text/x-pdf",
        ])
    func pdfTypes(type: String) {
        #expect(verdict(type) == .open)
    }

    @Test("A file type with a .pdf name, in the address or in Content-Disposition, opens the reader")
    func namedFiles() {
        #expect(verdict("application/octet-stream", "https://docs.example/a/report.PDF") == .open)
        #expect(verdict("binary/octet-stream", "https://docs.example/get?id=4", name: "minutes.pdf") == .open)
        #expect(verdict("application/force-download", "https://docs.example/dl", name: "Minutes.Pdf") == .open)
        #expect(verdict(nil, "https://docs.example/a.pdf") == .open)
    }

    @Test("A nameless file WebKit cannot show is read first; one it can show stays WebKit's")
    func sniffing() {
        #expect(verdict("application/octet-stream", "https://docs.example/get?id=4", name: "get") == .sniff)
        #expect(verdict(nil, "https://docs.example/get") == .sniff)
        #expect(verdict("application/octet-stream", "https://docs.example/get", canShow: true) == .leave)
    }

    @Test("Pages, images and media are never taken, even under a .pdf name")
    func others() {
        #expect(verdict("text/html", "https://docs.example/report.pdf", canShow: true) == .leave)
        #expect(verdict("image/png", "https://docs.example/scan.pdf", canShow: true) == .leave)
        #expect(verdict("video/mp4", "https://docs.example/a.pdf") == .leave)
        #expect(verdict("application/zip", "https://docs.example/a.zip") == .leave)
    }

    @Test("A PDF inside a frame stays the page's: the reader would cover the whole page for it")
    func subframes() {
        #expect(verdict("application/pdf", main: false) == .leave)
        #expect(verdict("application/octet-stream", "https://docs.example/a.pdf", main: false) == .leave)
    }

    @Test("The cap: a declared length over 30 MB is refused before a byte comes; unknown waits for the bytes")
    func cap() {
        // Lowered from 100 MB with the crash marker (S4): less of a stranger's file for CoreGraphics
        // to walk in the app's process. The toast names the number, so a change must change both.
        #expect(PDFResponse.maximumBytes == 30 * 1024 * 1024)
        #expect(PDFResponse.maximumPages == 1000)
        #expect(!PDFResponse.isTooLarge(expectedLength: -1))
        #expect(!PDFResponse.isTooLarge(expectedLength: PDFResponse.maximumBytes))
        #expect(PDFResponse.isTooLarge(expectedLength: PDFResponse.maximumBytes + 1))
        #expect(!PDFResponse.isOverCap(received: PDFResponse.maximumBytes))
        #expect(PDFResponse.isOverCap(received: PDFResponse.maximumBytes + 1))
    }

    @Test("The bytes say PDF when %PDF- is in the first 1,024, after junk too")
    func sniffedBytes() {
        #expect(PDFResponse.looksLikePDF(Data("%PDF-1.7\n%âãÏÓ".utf8)))
        #expect(PDFResponse.looksLikePDF(Data(repeating: 0x20, count: 1000) + Data("%PDF-1.4".utf8)))
        #expect(!PDFResponse.looksLikePDF(Data(repeating: 0x20, count: 1020) + Data("%PDF-1.4".utf8)))
        #expect(!PDFResponse.looksLikePDF(Data("<!doctype html><title>%PDF</title>".utf8)))
        #expect(!PDFResponse.looksLikePDF(Data("PK\u{3}\u{4}".utf8)))
        #expect(!PDFResponse.looksLikePDF(Data("%PDF".utf8)))
        #expect(!PDFResponse.looksLikePDF(Data()))
    }
}

/// CoreGraphics stops the app on tvOS 27.2 for a file it cannot make a document of, so the broken
/// files seen to do that are refused before it parses them. The check reads the file as PDF's lexer
/// does: a word in a comment, a string or a stream counts for nothing, which the first check (a
/// search of the whole file for `/Root` or `/Catalog`) got wrong.
@Suite struct PDFStructureTests {
    private func check(_ text: String) -> PDFStructure.Verdict { PDFStructure.check(Data(text.utf8)) }

    private let catalog = "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n"
    private let pages = "2 0 obj\n<< /Type /Pages /Kids [] /Count 0 >>\nendobj\n"

    @Test("A whole file passes: a trailer naming the root, the catalog, startxref")
    func whole() {
        #expect(
            check("%PDF-1.4\n\(catalog)\(pages)xref\n0 3\ntrailer\n<< /Size 3 /Root 1 0 R >>\nstartxref\n9\n%%EOF\n")
                == .ok)
        // No spaces between the names, as many writers do.
        #expect(
            check("%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\ntrailer<</Root 1 0 R>>startxref 9 %%EOF")
                == .ok)
    }

    @Test("A cross-reference stream is a trailer, and an object stream may hold the catalog unseen")
    func compressed() {
        let file =
            "%PDF-1.5\n4 0 obj\n<< /Type /ObjStm /N 2 /First 9 /Length 5 >>\nstream\nxxxxx\nendstream\nendobj\n"
            + "5 0 obj\n<< /Type /XRef /Size 6 /Root 1 0 R /Length 3 >>\nstream\nabc\nendstream\nendobj\n"
            + "startxref\n120\n%%EOF\n"
        #expect(check(file) == .ok)
    }

    @Test("The crafted samples of the scan are refused: /Root and /Catalog only in comments")
    func comments() {
        #expect(check("%PDF-1.4\n%/Root\nthis is not a usable PDF\n%%EOF\n") == .noStartXref)
        #expect(check("%PDF-1.4\ntrailer\n<< /Size 1 >>\n%/Catalog\nstartxref\n0\n%%EOF\n") == .noRoot)
        #expect(
            check("%PDF-1.4\n%1 0 obj << /Type /Catalog >>\ntrailer\n<< /Size 1 /Root 1 0 R >>\nstartxref\n0\n%%EOF\n")
                == .noCatalog)
    }

    @Test("A word inside a string or a stream's data is not structure")
    func stringsAndStreams() {
        #expect(
            check("%PDF-1.4\n1 0 obj\n(trailer /Root 1 0 R \\) /Type /Catalog)\nendobj\nstartxref\n0\n") == .noTrailer)
        let streamed =
            "%PDF-1.4\n3 0 obj\n<< /Length 40 >>\nstream\n1 0 obj << /Type /Catalog >> endobj trailer << /Root 1 0 R >>\nendstream\nendobj\n"
            + "startxref\n0\n%%EOF\n"
        #expect(check(streamed) == .noTrailer)
    }

    @Test("The root must name the catalog object, not some other object")
    func rootNamesCatalog() {
        #expect(check("%PDF-1.4\n\(catalog)\(pages)trailer\n<< /Root 2 0 R >>\nstartxref\n9\n%%EOF\n") == .noCatalog)
    }

    @Test("The files that stopped the app in CoreGraphics are refused")
    func brokenFiles() {
        #expect(check("%PDF-1.4\nthis is not a usable PDF\n%%EOF\n") == .noStartXref)
        #expect(PDFStructure.check(Data("%PDF-1.4\n".utf8) + Data(repeating: 0x30, count: 2000)) == .noStartXref)
        #expect(
            check("%PDF-1.4\n1 0 obj\n<< /Type /Page >>\nendobj\ntrailer\n<< /Size 2 >>\nstartxref\n9\n") == .noRoot)
    }

    @Test("A file cut before its cross-reference table is refused now: it is broken, and a filter for broken files")
    func truncated() {
        #expect(check("%PDF-1.4\n\(catalog)\(pages)") == .noStartXref)
    }

    @Test("A string never closed, a hex string and stray bytes end the scan without a crash")
    func malformed() {
        #expect(check("%PDF-1.4\n(never closed") == .noStartXref)
        #expect(check("%PDF-1.4\n<41 42> stream") == .noStartXref)
        #expect(PDFStructure.check(Data([0x25, 0x50, 0x44, 0x46, 0x2D, 0xFF, 0x00, 0x28, 0x5C])) == .noStartXref)
        #expect(PDFStructure.check(Data()) == .noStartXref)
    }
}

/// The crash marker: what the launch after a crash inside CoreGraphics reads to keep the tab from
/// opening the same document again. A private tab's must name nothing.
@Suite struct PDFOpeningTests {
    private let tab = UUID()
    private let document = URL(string: "https://docs.example/a.pdf#page=3")!

    @Test("A normal tab's marker names the tab and the document, without its fragment")
    func normal() {
        let marker = PDFOpening(tab: tab, url: document, isPrivate: false)
        #expect(marker.names(tab: tab, url: URL(string: "https://docs.example/a.pdf")!))
        #expect(!marker.names(tab: UUID(), url: document))
        #expect(!marker.names(tab: tab, url: URL(string: "https://docs.example/b.pdf")!))
        #expect(PDFOpening.decoded(marker.encoded()) == marker)
    }

    @Test("A private tab's marker names neither tab nor site, on disk or after reading")
    func privateTab() {
        let marker = PDFOpening(tab: tab, url: document, isPrivate: true)
        #expect(marker.isPrivate)
        #expect(!marker.names(tab: tab, url: document))
        let text = String(decoding: marker.encoded(), as: UTF8.self)
        #expect(!text.contains("docs.example"))
        #expect(!text.contains(tab.uuidString))
    }

    @Test("No file, or a damaged one, is no marker")
    func unreadable() {
        #expect(PDFOpening.decoded(nil) == nil)
        #expect(PDFOpening.decoded(Data("{".utf8)) == nil)
    }
}

/// The reader's header names the document the way a person would recognise it.
@Suite struct PDFTitleTests {
    let address = URL(string: "https://docs.example/papers/q3-report.pdf?v=2")!

    @Test("The document's own title comes first, trimmed")
    func ownTitle() {
        #expect(
            PDFTitle.display(documentTitle: "  Quarterly Report \n", suggestedFilename: "x.pdf", url: address)
                == "Quarterly Report")
    }

    @Test("Without one: the file's name, then the address's last part, then the host")
    func fallbacks() {
        #expect(PDFTitle.display(documentTitle: " ", suggestedFilename: "minutes.pdf", url: address) == "minutes.pdf")
        #expect(PDFTitle.display(documentTitle: nil, suggestedFilename: "Unknown", url: address) == "q3-report.pdf")
        #expect(
            PDFTitle.display(documentTitle: nil, suggestedFilename: nil, url: URL(string: "https://docs.example/")!)
                == "docs.example")
    }
}

/// The remote reads a document page by page; the edges hand over to the toolbar and the sidebar
/// as a page's top and leading edge do, so the reader never traps the user.
@Suite struct PDFPageTurnTests {
    @Test("Right and Down go forward, Left and Up go back, one page each")
    func turns() {
        #expect(PDFPageTurn.action(for: .right, page: 1, pageCount: 5) == .page(2))
        #expect(PDFPageTurn.action(for: .down, page: 1, pageCount: 5) == .page(2))
        #expect(PDFPageTurn.action(for: .left, page: 1, pageCount: 5) == .page(0))
        #expect(PDFPageTurn.action(for: .up, page: 4, pageCount: 5) == .page(3))
    }

    @Test("At the first page Up raises the toolbar and Left opens the sidebar; at the last nothing happens")
    func edges() {
        #expect(PDFPageTurn.action(for: .up, page: 0, pageCount: 5) == .raiseToolbar)
        #expect(PDFPageTurn.action(for: .left, page: 0, pageCount: 5) == .openSidebar)
        #expect(PDFPageTurn.action(for: .right, page: 4, pageCount: 5) == .nothing)
        #expect(PDFPageTurn.action(for: .down, page: 0, pageCount: 1) == .nothing)
    }
}

/// The reader draws each page itself (PDFKit's view stops the app on tvOS 27.2): a page must fill
/// the screen without cropping, turned pages must stand the right way, and zoom must stay cheap
/// enough for the TV's memory.
@Suite struct PDFPageLayoutTests {
    let screen = CGSize(width: 1920, height: 1080)

    @Test("A page fills the screen along its tighter side, and zoom doubles it")
    func fits() {
        let landscape = PDFPageLayout.fitted(CGSize(width: 792, height: 612), in: screen)
        #expect(landscape.height == 1080)
        #expect(abs(landscape.width - 1397.65) < 0.01)
        #expect(PDFPageLayout.fitted(CGSize(width: 612, height: 792), in: screen).height == 1080)
        #expect(PDFPageLayout.fitted(CGSize(width: 1600, height: 400), in: screen) == CGSize(width: 1920, height: 480))
        #expect(PDFPageLayout.fitted(CGSize(width: 612, height: 792), in: screen, zoom: 2).height == 2160)
        #expect(PDFPageLayout.fitted(.zero, in: screen) == .zero)
    }

    @Test("A page turned by /Rotate shows on its side; odd angles round to a quarter turn")
    func rotation() {
        let letter = CGSize(width: 612, height: 792)
        #expect(PDFPageLayout.displaySize(box: letter, rotation: 90) == CGSize(width: 792, height: 612))
        #expect(PDFPageLayout.displaySize(box: letter, rotation: -90) == CGSize(width: 792, height: 612))
        #expect(PDFPageLayout.displaySize(box: letter, rotation: 180) == letter)
        #expect(PDFPageLayout.rotation(450) == 90)
        #expect(PDFPageLayout.rotation(-180) == 180)
        #expect(PDFPageLayout.rotation(359) == 0)
    }

    @Test("A picture keeps the screen's detail up to 4,096 pixels, so a zoomed page costs what a fitted one does")
    func pictureCost() {
        #expect(PDFPageLayout.pictureScale(for: CGSize(width: 1920, height: 1080), screenScale: 2) == 2)
        #expect(PDFPageLayout.pictureScale(for: CGSize(width: 3840, height: 2160), screenScale: 2) == 4096.0 / 3840)
        #expect(PDFPageLayout.pictureScale(for: CGSize(width: 3840, height: 2160), screenScale: 1) == 1)
    }

    @Test("A swipe moves a zoomed page no further than its edges; a side that fits stays centred")
    func panning() {
        let page = CGSize(width: 2795, height: 2160)
        #expect(PDFPageLayout.clampedOrigin(CGPoint(x: 50, y: 50), content: page, bounds: screen) == .zero)
        #expect(
            PDFPageLayout.clampedOrigin(CGPoint(x: -5000, y: -5000), content: page, bounds: screen)
                == CGPoint(x: -875, y: -1080))
        #expect(
            PDFPageLayout.clampedOrigin(
                CGPoint(x: -300, y: -10), content: CGSize(width: 1000, height: 2160), bounds: screen)
                == CGPoint(x: 460, y: -10))
    }
}

/// Going back to a page and following its link again must bring the reader back where it was;
/// nothing of it may outlive the session.
@Suite struct PDFPlacesTests {
    let report = URL(string: "https://docs.example/report.pdf")!

    @Test("A document opens where the reader left it, its fragment ignored")
    func remembers() {
        var places = PDFPlaces()
        #expect(places.page(for: report, pageCount: 9) == 0)
        places.set(page: 6, for: report)
        #expect(places.page(for: report, pageCount: 9) == 6)
        #expect(places.page(for: URL(string: "https://docs.example/report.pdf#page=2")!, pageCount: 9) == 6)
        #expect(places.page(for: URL(string: "https://docs.example/report.pdf?v=2")!, pageCount: 9) == 0)
    }

    @Test("A document that now has fewer pages opens at its last one")
    func clamps() {
        var places = PDFPlaces()
        places.set(page: 6, for: report)
        #expect(places.page(for: report, pageCount: 3) == 2)
        #expect(places.page(for: report, pageCount: 0) == 0)
    }

    @Test("Past the cap the document not read for longest goes")
    func cap() {
        var places = PDFPlaces()
        for n in 0...PDFPlaces.maxEntries { places.set(page: 1, for: URL(string: "https://docs.example/\(n).pdf")!) }
        #expect(places.count == PDFPlaces.maxEntries)
        #expect(places.page(for: URL(string: "https://docs.example/0.pdf")!, pageCount: 5) == 0)
        #expect(places.page(for: URL(string: "https://docs.example/1.pdf")!, pageCount: 5) == 1)
    }
}
