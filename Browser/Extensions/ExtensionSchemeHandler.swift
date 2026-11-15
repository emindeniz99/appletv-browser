//
//  ExtensionSchemeHandler.swift
//  Browser
//
//  Serves `wbext://<extension id>/<path>` from the installed extensions' files. A tab's web view
//  gets the shared `pages` handler, which serves only what an extension lists in
//  `web_accessible_resources` (for MV3, only to the pages its entry names); a background page,
//  popup or options page gets one for its own extension, which serves all of that extension's
//  files and nothing of any other's.
//

import BrowserCore
import Foundation
import UniformTypeIdentifiers

@MainActor
final class ExtensionSchemeHandler: NSObject, WebKitURLSchemeHandler {
    /// The page made for MV2 background scripts and MV3 service workers.
    static let generatedPage = "_generated_background_page.html"

    /// The handler every tab gets.
    static let pages = ExtensionSchemeHandler(background: nil)

    /// The extension whose background, popup or options page this serves, or nil for tabs.
    let background: String?

    init(background: String?) {
        self.background = background
    }

    func webView(_ webView: WebKitWebView, start task: WebKitURLSchemeTask) {
        guard let url = task.request.url, let host = url.host()?.lowercased() else {
            return respond(task, status: 400, data: Data(), type: "text/plain")
        }
        let path = String(url.path.drop { $0 == "/" })
        let library = ExtensionLibrary.shared
        let loaded = library.record(host).flatMap { $0.isEnabled ? library.load(host) : nil }
        if let loaded, background == host, path == Self.generatedPage {
            let page: String
            switch loaded.manifest.background {
            case .scripts(let scripts): page = ExtensionRuntime.generatedBackgroundPage(scripts: scripts)
            case .serviceWorker(let worker, let module):
                let code = loaded.files[worker].map { String(decoding: $0, as: UTF8.self) } ?? ""
                let imports =
                    module
                    ? [] : ExtensionRuntime.importedScripts(in: code, worker: worker).filter { loaded.files[$0] != nil }
                page = ExtensionRuntime.generatedBackgroundPage(
                    scripts: [worker], module: module, serviceWorker: true, imports: imports)
            default: page = ExtensionRuntime.generatedBackgroundPage(scripts: [])
            }
            return respond(task, status: 200, data: Data(page.utf8), type: "text/html")
        }
        // One 404 for every file a tab may not have, whether or not the extension is installed
        // (docs/bugs/2026-11-15-extension-wbext-fingerprint.md).
        let data = loaded?.files[path]
        let status = ExtensionResourceAccess.status(
            host: host, path: path, servingFor: background, manifest: loaded?.manifest,
            mainDocument: task.request.mainDocumentURL, hasFile: data != nil)
        guard status == 200, let data else { return respond(task, status: 404, data: Data(), type: "text/plain") }
        respond(task, status: 200, data: data, type: Self.mimeType(for: path))
    }

    func webView(_ webView: WebKitWebView, stop task: WebKitURLSchemeTask) {
        // Every answer is sent at once in `start`; there is nothing to stop.
    }

    private func respond(_ task: WebKitURLSchemeTask, status: Int, data: Data, type: String) {
        guard let url = task.request.url,
            let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": type, "Content-Length": String(data.count), "Access-Control-Allow-Origin": "*",
                    "Cache-Control": "no-cache",
                ])
        else { return }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    static func mimeType(for path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "json", "config", "drconf": return ext == "json" ? "application/json" : "text/plain; charset=utf-8"
        case "html", "htm": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        default: return UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}
