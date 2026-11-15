//
//  PDFDownload.swift
//  Browser
//
//  A PDF link's file, fetched by WebKit itself: the response that would have shown as a blank
//  page becomes a `WKDownload` in the web view's own network session, so the site's cookies and
//  sign-in apply and nothing is requested twice. The file goes to a folder of temporary files that
//  holds nothing else; it is removed when the reader no longer needs it, and the folder is emptied
//  at every launch. A private tab's file is read into memory and removed as soon as it is checked,
//  so it is on disk only while it downloads (docs/engine.md, PDFs).
//

import BrowserCore
import Foundation

/// A downloaded document, held by the tab's document and the reader on screen. A normal tab's stays
/// a file in `tmp/PDFs/`, removed when the last owner lets go of it; a private tab's is in memory
/// only, its file already gone.
nonisolated final class DocumentFile: Sendable {
    enum Storage {
        case file(URL)
        case memory(Data)
    }

    let storage: Storage

    init(_ storage: Storage) { self.storage = storage }

    /// The document's bytes, for the reader's scheme handler: a file mapped, not read.
    var data: Data? {
        switch storage {
        case .file(let url): try? Data(contentsOf: url, options: .alwaysMapped)
        case .memory(let data): data
        }
    }

    deinit {
        if case .file(let url) = storage { try? FileManager.default.removeItem(at: url) }
    }
}

/// A PDF the tab shows in the reader over its page.
struct OpenDocument: Equatable {
    let id = UUID()
    /// The address the link led to.
    let address: URL
    let file: DocumentFile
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
    private let isPrivate: Bool
    private let download: WebKitDownload
    private var destination: URL?
    private var poll: Task<Void, Never>?
    private var isFinished = false
    private let onProgress: (Double) -> Void
    private let onFinish: (Result<DocumentFile, Failure>) -> Void

    init(
        download: WebKitDownload, address: URL, suggestedFilename: String?, isPrivate: Bool,
        onProgress: @escaping (Double) -> Void, onFinish: @escaping (Result<DocumentFile, Failure>) -> Void
    ) {
        self.download = download
        self.address = address
        self.suggestedFilename = suggestedFilename
        self.isPrivate = isPrivate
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

    private func finish(_ result: Result<DocumentFile, Failure>) {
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
        let isPrivate = isPrivate
        // Up to 30 MB read once, off the main thread.
        Task { [weak self] in
            let outcome = await Task.detached { Self.check(destination, isPrivate: isPrivate) }.value
            guard let self else { return }
            switch outcome {
            case .failure(let failure): self.finish(.failure(failure))
            case .success(let checked): self.finish(.success(checked))
            }
        }
    }

    /// The file's bytes, which must start as a PDF's (`looksLikePDF`); whether they make a usable
    /// document is PDF.js's question, in the reader's web content process. A normal tab's stays a
    /// file, mapped rather than read for the check; a private tab's is read into memory and its
    /// file removed here, so it is on disk only while it downloads.
    private nonisolated static func check(_ file: URL, isPrivate: Bool) -> Result<DocumentFile, Failure> {
        guard let data = try? Data(contentsOf: file, options: isPrivate ? Data.ReadingOptions() : .alwaysMapped) else {
            return .failure(.failed)
        }
        if isPrivate { try? FileManager.default.removeItem(at: file) }
        guard PDFResponse.looksLikePDF(data.prefix(PDFResponse.prefixLength)) else { return .failure(.notPDF) }
        return .success(DocumentFile(isPrivate ? .memory(data) : .file(file)))
    }

    func download(_ download: AnyObject, didFailWithError error: any Error, resumeData: Data?) {
        finish(.failure(.failed))
    }
}
