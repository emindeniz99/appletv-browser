//
//  PDFViewerEngine.swift
//  Browser
//
//  The PDF reader's web view (docs/engine.md, PDFs): Mozilla's PDF.js, bundled with the app
//  (Browser/Resources/PDFjs.bundle, from Vendor/pdfjs/bun.lock), parses and draws the document
//  inside WebKit's web content process, which is sandboxed and holds none of the app's cookies or
//  keys. The `wbpdf:` scheme serves the reader's page, PDF.js and the document's bytes from the
//  app; nothing is fetched from the site again, and the page reaches no network (its policy and a
//  content rule list, `PDFViewer` in BrowserCore). Each reader gets a store of its own in memory.
//

import BrowserCore
import Foundation
import UIKit

/// Serves `wbpdf://viewer/…` to one reader: its page and PDF.js from the app's bundle, and its one
/// document. Everything is answered at once in `start`, so a stop has nothing to cancel.
@MainActor
final class PDFViewerSchemeHandler: NSObject, WebKitURLSchemeHandler {
    /// The document; nil once the reader closes, so the file can go even while WebKit still holds
    /// the configuration.
    var file: TemporaryFile?

    /// Pieces of the document, so a 100 MB file does not cross to the web content process as one
    /// message.
    private static let chunk = 1 << 20

    init(file: TemporaryFile) {
        self.file = file
    }

    /// PDF.js's files: the folder scripts/pdfjs/bundle.mts fills, which the app bundles whole.
    private static let library = Bundle.main.url(forResource: "PDFjs", withExtension: "bundle")

    func webView(_ webView: WebKitWebView, start task: WebKitURLSchemeTask) {
        guard let url = task.request.url, let resource = PDFViewer.resource(for: url) else {
            return respond(task, status: 404, data: Data(), type: "text/plain")
        }
        switch resource {
        case .page(let name):
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            guard let file = Bundle.main.url(forResource: base, withExtension: ext),
                let data = try? Data(contentsOf: file)
            else { return respond(task, status: 404, data: Data(), type: "text/plain") }
            respond(task, status: 200, data: data, type: PDFViewer.contentType(for: name))
        case .library(let path):
            // `PDFViewer.resource` lets no `..` through; the check that the file is inside the
            // folder stays all the same.
            guard let library = Self.library?.standardizedFileURL,
                case let file = library.appending(path: path).standardizedFileURL,
                file.path.hasPrefix(library.path + "/"), let data = try? Data(contentsOf: file)
            else { return respond(task, status: 404, data: Data(), type: "text/plain") }
            respond(task, status: 200, data: data, type: PDFViewer.contentType(for: path))
        case .document:
            // Mapped, not read: up to the download's cap.
            guard let file, let data = try? Data(contentsOf: file.url, options: .alwaysMapped) else {
                return respond(task, status: 404, data: Data(), type: "text/plain")
            }
            respond(task, status: 200, data: data, type: PDFViewer.contentType(for: "document.pdf"))
        }
    }

    func webView(_ webView: WebKitWebView, stop task: WebKitURLSchemeTask) {
        // Every answer is sent at once in `start`; there is nothing to stop.
    }

    private func respond(_ task: WebKitURLSchemeTask, status: Int, data: Data, type: String) {
        guard let url = task.request.url,
            let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": type, "Content-Length": String(data.count),
                    "Content-Security-Policy": PDFViewer.contentSecurityPolicy, "X-Content-Type-Options": "nosniff",
                    "Cache-Control": "no-store",
                ])
        else { return }
        task.didReceive(response)
        var offset = 0
        while offset < data.count {
            let end = min(offset + Self.chunk, data.count)
            task.didReceive(data.subdata(in: offset..<end))
            offset = end
        }
        task.didFinish()
    }
}

/// A WebKit object handed from a completion handler back to the main actor. WebKit calls the
/// content rule list store's handlers on the main thread, so it never crosses threads.
private struct OnMain<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

/// The reader's content rule list, compiled once per run into a store of its own in Caches (the
/// block lists' store removes lists it does not know).
@MainActor
enum PDFViewerRules {
    private static var compiled: WebKitContentRuleList?
    private static var isCompiled = false

    /// The list, or nil where WebKit cannot compile one; the page's policy still applies then. Two
    /// readers opening at once may both compile it, which costs a millisecond.
    static func list() async -> WebKitContentRuleList? {
        if isCompiled { return compiled }
        let list = await compile()
        compiled = list
        isCompiled = true
        return list
    }

    private static func compile() async -> WebKitContentRuleList? {
        guard WebKitRuntime.canAttachRuleLists, let storeClass = WebKitRuntime.contentRuleListStore,
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else {
            Diagnostics.log(.engine, "PDF reader: no content rule list in this WebKit; its page policy alone applies")
            return nil
        }
        let store = storeClass.store(with: caches.appending(path: "PDFViewerRules", directoryHint: .isDirectory))
        let result: (WebKitContentRuleList?, NSError?) = await withCheckedContinuation { continuation in
            store.compileContentRuleList(forIdentifier: "pdf-viewer", encodedContentRuleList: PDFViewer.ruleList) {
                list, error in
                continuation.resume(returning: OnMain((list, error as NSError?)))
            }
        }.value
        if result.0 == nil {
            let error = result.1
            Diagnostics.log(
                .engine,
                "PDF reader: its content rule list did not compile (\(error?.domain ?? "?") \(error?.code ?? 0)); "
                    + "its page policy alone applies")
        }
        return result.0
    }
}

/// Hands the page's messages to the reader without the content controller keeping the reader
/// alive: WebKit holds a message handler strongly.
final class PDFViewerMessages: NSObject, WebKitScriptMessageHandler {
    weak var reader: PDFReaderViewController?

    func userContentController(
        _ userContentController: WebKitUserContentController, didReceive message: WebKitScriptMessage
    ) {
        // Only the reader's own page: a frame from anywhere else gets nothing here.
        let origin = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, origin.scheme == PDFViewer.scheme, origin.host == PDFViewer.host,
            let parsed = PDFViewer.Message(body: message.body)
        else { return }
        reader?.received(parsed)
    }
}
