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
        // Lowered from 100 MB on 2026-11-15: the whole file goes to the reader's web content process
        // on the TV. The toasts name both numbers, so a change must change them too.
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

/// The reader's page runs PDF.js on whatever file a site sends, so its scheme must hand out only
/// the reader's own files and the one document, and the page and its worker must reach no network.
@Suite struct PDFViewerTests {
    private func resource(_ address: String) -> PDFViewer.Resource? {
        URL(string: address).flatMap(PDFViewer.resource(for:))
    }

    @Test("The page, PDF.js's files and the document are served, each by its own route")
    func routes() {
        #expect(resource("wbpdf://viewer/pdf-viewer.html") == .page("pdf-viewer.html"))
        #expect(resource("wbpdf://viewer/pdf-layout.js") == .page("pdf-layout.js"))
        #expect(resource("WBPDF://Viewer/pdf-viewer.css") == .page("pdf-viewer.css"))
        #expect(resource("wbpdf://viewer/pdfjs/build/pdf.worker.min.mjs") == .library("build/pdf.worker.min.mjs"))
        #expect(resource("wbpdf://viewer/pdfjs/cmaps/UniJIS-UTF16-H.bcmap") == .library("cmaps/UniJIS-UTF16-H.bcmap"))
        #expect(resource("wbpdf://viewer/pdfjs/wasm/openjpeg.wasm?x=1") == .library("wasm/openjpeg.wasm"))
        #expect(resource("wbpdf://viewer/document.pdf") == .document)
        #expect(PDFViewer.resource(for: PDFViewer.pageURL) == .page("pdf-viewer.html"))
    }

    @Test(
        "Nothing outside the reader's files and PDF.js's folders: no climbing out, escaped or not, and no other host",
        arguments: [
            "wbpdf://viewer/pdfjs/../../Info.plist", "wbpdf://viewer/pdfjs/build/%2e%2e/%2e%2e/Info.plist",
            "wbpdf://viewer/pdfjs/build/..%2F..%2FInfo.plist", "wbpdf://viewer/pdfjs/build//pdf.min.mjs",
            "wbpdf://viewer/pdfjs/build/a%5Cb", "wbpdf://viewer/pdfjs/build/a%00b", "wbpdf://viewer/pdfjs/build",
            "wbpdf://viewer/pdfjs/LICENSE", "wbpdf://viewer/pdfjs/web/viewer.mjs",
            "wbpdf://viewer/pdfjs/build/./pdf.min.mjs", "wbpdf://viewer/Info.plist", "wbpdf://viewer/",
            "wbpdf://viewer", "wbpdf://other/pdf-viewer.html", "wbpdf://viewer:8080/pdf-viewer.html",
            "wbpdf://user@viewer/pdf-viewer.html", "https://viewer/pdf-viewer.html", "wbext://viewer/pdf-viewer.html",
        ])
    func refuses(address: String) {
        #expect(resource(address) == nil)
    }

    @Test("Scripts and workers get a script type, and WebAssembly its own, or WebKit refuses to run them")
    func types() {
        #expect(PDFViewer.contentType(for: "build/pdf.worker.min.mjs") == "text/javascript; charset=utf-8")
        #expect(PDFViewer.contentType(for: "pdf-layout.js") == "text/javascript; charset=utf-8")
        #expect(PDFViewer.contentType(for: "wasm/qcms_bg.wasm") == "application/wasm")
        #expect(PDFViewer.contentType(for: "pdf-viewer.html") == "text/html; charset=utf-8")
        #expect(PDFViewer.contentType(for: "pdf-viewer.css") == "text/css; charset=utf-8")
        #expect(PDFViewer.contentType(for: "document.pdf") == "application/pdf")
        #expect(PDFViewer.contentType(for: "cmaps/78-H.bcmap") == "application/octet-stream")
    }

    @Test("The policy loads only from the reader's own origin and allows no eval, inline script or frame")
    func policy() {
        let directives = Dictionary(
            uniqueKeysWithValues: PDFViewer.contentSecurityPolicy.split(separator: ";").map {
                let words = $0.split(separator: " ").map(String.init)
                return (words[0], Set(words.dropFirst()))
            })
        #expect(directives["default-src"] == ["'none'"])
        #expect(directives["connect-src"] == ["'self'"])
        #expect(directives["worker-src"] == ["'self'"])
        #expect(directives["script-src"] == ["'self'", "'wasm-unsafe-eval'"])
        #expect(directives["frame-src"] == ["'none'"])
        #expect(directives["form-action"] == ["'none'"])
        for (name, sources) in directives {
            #expect(!sources.contains("'unsafe-eval'"), "\(name) allows eval")
            #expect(!sources.contains("'unsafe-inline'"), "\(name) allows inline code")
            #expect(
                !sources.contains { $0.contains("http") || $0.contains("ws") || $0 == "*" },
                "\(name) allows the network")
        }
    }

    @Test("The rule list blocks every network scheme, whatever the page or its worker asks for")
    func ruleList() throws {
        let rules = try #require(
            try JSONSerialization.jsonObject(with: Data(PDFViewer.ruleList.utf8)) as? [[String: [String: String]]])
        #expect(rules.allSatisfy { $0["action"]?["type"] == "block" })
        let filters = try rules.map { try Regex(try #require($0["trigger"]?["url-filter"])) }
        // WebKit compiles no `|` in a url-filter: the whole list failed with one.
        #expect(rules.allSatisfy { $0["trigger"]?["url-filter"]?.contains("|") == false })
        for address in [
            "http://127.0.0.1:8200/", "https://docs.example/a.pdf", "ws://a.example", "wss://a.example/s",
            "ftp://files.example/a",
        ] {
            #expect(filters.contains { address.contains($0) }, "\(address) is not blocked")
        }
        #expect(!filters.contains { "wbpdf://viewer/document.pdf".contains($0) })
        #expect(!filters.contains { "wbpdf://viewer/pdfjs/build/https://a.example".contains($0) })
    }

    @Test("The page's messages are read field by field; anything malformed is dropped")
    func messages() {
        #expect(
            PDFViewer.Message(body: ["type": "opened", "pages": NSNumber(value: 5), "title": "Report"])
                == .opened(pageCount: 5, title: "Report"))
        #expect(
            PDFViewer.Message(body: ["type": "opened", "pages": NSNumber(value: 3), "title": NSNull()])
                == .opened(pageCount: 3, title: nil))
        #expect(
            PDFViewer.Message(body: ["type": "failed", "reason": "locked", "detail": "password"])
                == .failed(locked: true, detail: "password"))
        #expect(
            PDFViewer.Message(body: ["type": "failed", "reason": "invalid", "detail": "InvalidPDFException"])
                == .failed(locked: false, detail: "InvalidPDFException"))
        #expect(
            PDFViewer.Message(body: ["type": "shown", "page": NSNumber(value: 2)]) == .shown(page: 2, failure: nil))
        #expect(PDFViewer.Message(body: ["type": "moved", "page": NSNumber(value: 7)]) == .moved(page: 7))
        #expect(
            PDFViewer.Message(body: ["type": "reply", "id": NSNumber(value: 4), "value": "2/9"])
                == .reply(id: 4, value: "2/9"))
        #expect(PDFViewer.Message(body: ["type": "opened", "pages": NSNumber(value: 0)]) == nil)
        #expect(PDFViewer.Message(body: ["type": "opened", "pages": NSNumber(value: 2.5)]) == nil)
        #expect(PDFViewer.Message(body: ["type": "opened", "pages": NSNumber(value: true)]) == nil)
        #expect(PDFViewer.Message(body: ["type": "opened", "pages": "5"]) == nil)
        #expect(PDFViewer.Message(body: ["type": "moved", "page": NSNumber(value: -1)]) == nil)
        #expect(PDFViewer.Message(body: ["type": "navigate", "url": "https://a.example"]) == nil)
        #expect(PDFViewer.Message(body: "opened") == nil)
    }

    @Test("A search's words reach the page as one string literal, whatever they hold")
    func calls() {
        #expect(PDFViewer.show(page: 3, zoomed: true) == "viewer.show(3, true)")
        #expect(PDFViewer.findStep(id: 2, delta: -1) == "viewer.findStep(2, -1)")
        #expect(PDFViewer.scroll(byX: 10, y: -4) == "viewer.scrollBy(-10.0, 4.0)")
        let call = PDFViewer.find(id: 1, query: "a\"); alert(1); (\"\u{2028}")
        #expect(call == #"viewer.find(1, "a\"); alert(1); (\"\u2028")"#)
    }

    @Test("A page that stays silent gives up in half a minute, long after a 30 MB file would open")
    func timeout() {
        #expect(PDFViewer.openTimeout == .seconds(30))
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
