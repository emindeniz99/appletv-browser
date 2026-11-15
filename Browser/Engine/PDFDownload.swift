//
//  PDFDownload.swift
//  Browser
//
//  A PDF link's file, fetched by WebKit itself: the response that would have shown as a blank
//  page becomes a `WKDownload` in the web view's own network session, so the site's cookies and
//  sign-in apply and nothing is requested twice. The file goes to a folder of temporary files that
//  holds nothing else; it is removed when the reader no longer needs it, and the folder is emptied
//  at every launch, so a private tab's document never outlives the app (docs/engine.md, PDFs).
//

import BrowserCore
import Foundation

/// A downloaded file that removes itself when the last owner lets go of it: the tab's document
/// and the reader on screen both hold it.
nonisolated final class TemporaryFile: Sendable {
    let url: URL

    init(url: URL) { self.url = url }

    deinit { try? FileManager.default.removeItem(at: url) }
}

/// A PDF the tab shows in the reader over its page.
struct OpenDocument: Equatable {
    let id = UUID()
    /// The address the link led to.
    let address: URL
    let file: TemporaryFile
    /// URLResponse's file name, from Content-Disposition or the address.
    let suggestedFilename: String?

    static func == (lhs: OpenDocument, rhs: OpenDocument) -> Bool { lhs.id == rhs.id }
}

final class PDFDownload: NSObject, WebKitDownloadDelegate {
    enum Failure: Error, Equatable {
        /// Over `PDFResponse.maximumBytes`, declared or received.
        case tooLarge
        /// The bytes are not a PDF's (a nameless file read first, or a file named .pdf that is not one).
        case notPDF
        /// The network or the server failed.
        case failed
        /// A PDF's header and no document catalog: CoreGraphics would stop the app on it
        /// (`PDFResponse.namesCatalog`).
        case unreadable
    }

    /// The folder every reader file goes to, and nothing else.
    static var folder: URL {
        FileManager.default.temporaryDirectory.appending(path: "PDFs", directoryHint: .isDirectory)
    }

    /// Empties the folder: what a crash or a kill left behind, a private tab's file included.
    static func removeLeftovers() {
        try? FileManager.default.removeItem(at: folder)
    }

    let address: URL
    let suggestedFilename: String?
    private let download: WebKitDownload
    private var destination: URL?
    private var poll: Task<Void, Never>?
    private var isFinished = false
    private let onProgress: (Double) -> Void
    private let onFinish: (Result<TemporaryFile, Failure>) -> Void

    init(
        download: WebKitDownload, address: URL, suggestedFilename: String?,
        onProgress: @escaping (Double) -> Void, onFinish: @escaping (Result<TemporaryFile, Failure>) -> Void
    ) {
        self.download = download
        self.address = address
        self.suggestedFilename = suggestedFilename
        self.onProgress = onProgress
        self.onFinish = onFinish
        super.init()
        download.delegate = self
        // A server that gave no length is stopped once it passes the cap. WebKit's progress has no
        // documented queue for its observers, so it is read here, on the main actor, four times a
        // second.
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                self.checkProgress()
            }
        }
    }

    /// Stops the download (the tab went somewhere else); nothing is reported.
    func cancel() {
        guard !isFinished else { return }
        isFinished = true
        poll?.cancel()
        download.cancel(nil)
        removeFile()
    }

    private func checkProgress() {
        guard !isFinished else { return }
        let progress = download.progress
        if PDFResponse.isOverCap(received: progress.completedUnitCount) {
            download.cancel(nil)
            finish(.failure(.tooLarge))
            return
        }
        if progress.totalUnitCount > 0 { onProgress(progress.fractionCompleted) }
    }

    private func finish(_ result: Result<TemporaryFile, Failure>) {
        guard !isFinished else { return }
        isFinished = true
        poll?.cancel()
        if case .failure = result { removeFile() }
        onFinish(result)
    }

    private func removeFile() {
        if let destination { try? FileManager.default.removeItem(at: destination) }
    }

    // MARK: WKDownloadDelegate

    func download(
        _ download: AnyObject, decideDestinationUsing response: URLResponse, suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        guard !isFinished else { return completionHandler(nil) }
        if PDFResponse.isTooLarge(expectedLength: response.expectedContentLength) {
            completionHandler(nil)
            finish(.failure(.tooLarge))
            return
        }
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        } catch {
            completionHandler(nil)
            finish(.failure(.failed))
            return
        }
        // WebKit refuses a destination that exists; a new name each time.
        let file = Self.folder.appending(path: "\(UUID().uuidString).pdf")
        destination = file
        completionHandler(file)
    }

    func downloadDidFinish(_ download: AnyObject) {
        guard let destination, !isFinished else { return }
        // Mapped, not read: up to the 100 MB cap.
        guard let data = try? Data(contentsOf: destination, options: .alwaysMapped),
            PDFResponse.looksLikePDF(data.prefix(PDFResponse.prefixLength))
        else {
            finish(.failure(.notPDF))
            return
        }
        guard PDFResponse.namesCatalog(data) else {
            finish(.failure(.unreadable))
            return
        }
        finish(.success(TemporaryFile(url: destination)))
    }

    func download(_ download: AnyObject, didFailWithError error: any Error, resumeData: Data?) {
        finish(.failure(.failed))
    }
}
