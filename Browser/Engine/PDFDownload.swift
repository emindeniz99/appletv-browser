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
import CoreGraphics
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

    /// What CoreGraphics reads the document from.
    var dataProvider: CGDataProvider? {
        switch storage {
        case .file(let url): CGDataProvider(url: url as CFURL)
        case .memory(let data): CGDataProvider(data: data as CFData)
        }
    }

    deinit {
        if case .file(let url) = storage { try? FileManager.default.removeItem(at: url) }
    }
}

/// A PDF the tab shows in the reader over its page, once the user chooses Open PDF.
struct OpenDocument: Equatable {
    let id = UUID()
    /// The address the link led to.
    let address: URL
    let file: DocumentFile
    /// URLResponse's file name, from Content-Disposition or the address.
    let suggestedFilename: String?
    /// The file's size in bytes, for the Open PDF screen.
    let byteCount: Int
    /// Whether the navigation that brought it was the user's (`RedirectGuard.loadIsUserStarted`):
    /// the Open PDF screen focuses Open PDF for it, Back otherwise.
    let requestedByUser: Bool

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
        /// A PDF's header and a broken structure (`PDFStructure.check`): CoreGraphics stopped the
        /// app on such files.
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
    let requestedByUser: Bool
    private let isPrivate: Bool
    private let download: WebKitDownload
    private var destination: URL?
    private var poll: Task<Void, Never>?
    private var isFinished = false
    private let onProgress: (Double) -> Void
    private let onFinish: (Result<(DocumentFile, Int), Failure>) -> Void

    init(
        download: WebKitDownload, address: URL, suggestedFilename: String?, requestedByUser: Bool, isPrivate: Bool,
        onProgress: @escaping (Double) -> Void, onFinish: @escaping (Result<(DocumentFile, Int), Failure>) -> Void
    ) {
        self.download = download
        self.address = address
        self.suggestedFilename = suggestedFilename
        self.requestedByUser = requestedByUser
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

    private func finish(_ result: Result<(DocumentFile, Int), Failure>) {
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
        // Up to 30 MB read and scanned once, off the main thread.
        Task { [weak self] in
            let outcome = await Task.detached { Self.check(destination, isPrivate: isPrivate) }.value
            guard let self else { return }
            switch outcome {
            case .failure(let failure): self.finish(.failure(failure))
            case .success(let checked): self.finish(.success(checked))
            }
        }
    }

    /// The file's bytes, read as a PDF (`looksLikePDF`, `PDFStructure`). A normal tab's stays a file,
    /// mapped rather than read for the check; a private tab's is read into memory and its file
    /// removed here, so it is on disk only while it downloads.
    private nonisolated static func check(_ file: URL, isPrivate: Bool) -> Result<(DocumentFile, Int), Failure> {
        guard let data = try? Data(contentsOf: file, options: isPrivate ? Data.ReadingOptions() : .alwaysMapped) else {
            return .failure(.failed)
        }
        if isPrivate { try? FileManager.default.removeItem(at: file) }
        guard PDFResponse.looksLikePDF(data.prefix(PDFResponse.prefixLength)) else { return .failure(.notPDF) }
        #if DEBUG
            // `-WBPDFNoPreCheck YES` (Debug builds only): the crash marker's test hands CoreGraphics
            // a file it stops the app on.
            let skips = UserDefaults.standard.bool(forKey: "WBPDFNoPreCheck")
        #else
            let skips = false
        #endif
        let verdict = PDFStructure.check(data)
        guard verdict == .ok || skips else {
            Diagnostics.log(.navigation, "PDF refused before CoreGraphics: \(verdict)")
            return .failure(.unreadable)
        }
        return .success((DocumentFile(isPrivate ? .memory(data) : .file(file)), data.count))
    }

    func download(_ download: AnyObject, didFailWithError error: any Error, resumeData: Data?) {
        finish(.failure(.failed))
    }
}

/// The crash marker's file (`PDFOpening`): `Library/Caches/PDFReader/opening.json`, written just
/// before CoreGraphics parses a document and removed once a page has drawn or the file was refused.
/// Caches, since losing it to a purge costs only the one refusal; the Open PDF screen still stands
/// between a page and CoreGraphics.
enum PDFOpeningMarker {
    private static var file: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "PDFReader/opening.json")
    }

    /// At launch: the marker the last run left, read and removed. Logs it, without an address.
    static func takeLeftover() -> PDFOpening? {
        guard let file else { return nil }
        let left = PDFOpening.decoded(try? Data(contentsOf: file))
        try? FileManager.default.removeItem(at: file)
        if let left {
            Diagnostics.log(
                .launch,
                "The last run ended while CoreGraphics opened a PDF in a \(left.isPrivate ? "private" : "normal") tab; "
                    + "that tab will not open it again")
        }
        return left
    }

    /// Written synchronously: the next thing may be a crash.
    static func write(_ opening: PDFOpening) {
        guard let file else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? opening.encoded().write(to: file, options: .atomic)
    }

    static func clear() {
        guard let file else { return }
        try? FileManager.default.removeItem(at: file)
    }
}
