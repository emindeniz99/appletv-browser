//
//  UserscriptInstaller.swift
//  Browser
//
//  Fetches a userscript and its `@require` files for the install sheet. Nothing runs and
//  nothing is kept until the user confirms; Check for Updates goes through the same sheet. The
//  requests go out from an ephemeral session with no cookies, as the app's other requests do
//  (docs/privacy.md).
//

import BrowserCore
import Foundation

/// A fetched `@require` file.
struct FetchedFile {
    let pin: PinnedFile
    let data: Data
}

/// A script ready for the install sheet.
struct PreparedUserscript {
    let sourceURL: URL
    let source: String
    let metadata: UserscriptMetadata
    let requires: [FetchedFile]
    /// The installed script this one would replace, for an update.
    let replaces: InstalledUserscript?
    /// The script's own SHA-256.
    var sha256: String { RuleListIdentifier.sha256(Data(source.utf8)) }
    var totalBytes: Int { source.utf8.count + requires.reduce(0) { $0 + $1.data.count } }
}

enum UserscriptFetchError: LocalizedError {
    case badResponse(URL, Int)
    case tooLarge(URL)
    case notText(URL)
    case metadata(UserscriptMetadata.ParseError)
    case integrity(String)
    case insecureRequire(String)

    var errorDescription: String? {
        switch self {
        case .badResponse(let url, let status):
            String(localized: "\(url.host() ?? url.absoluteString) answered \(status).")
        case .tooLarge(let url): String(localized: "\(url.lastPathComponent) is larger than 5 MB.")
        case .notText(let url): String(localized: "\(url.lastPathComponent) is not a text file.")
        case .metadata(.noMetadataBlock): String(localized: "This file has no userscript header.")
        case .metadata(.noName): String(localized: "This userscript has no name.")
        case .integrity(let address): String(localized: "\(address) does not match the checksum the script names.")
        case .insecureRequire(let address): String(localized: "\(address) is not an https address.")
        }
    }
}

enum UserscriptInstaller {
    /// The most one file may weigh.
    static let maxBytes = 5 * 1024 * 1024

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }()

    /// Fetches the text at `url`.
    static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UserscriptFetchError.badResponse(url, http.statusCode)
        }
        guard data.count <= maxBytes else { throw UserscriptFetchError.tooLarge(url) }
        return data
    }

    /// Fetches the script at `url` and its `@require` files, and checks what it can before the
    /// sheet shows it. A `@require` must be https (or http on the same host as an http script,
    /// for a local test server) and must match an integrity fragment when it names one.
    static func prepare(from url: URL, replacing: InstalledUserscript? = nil) async throws -> PreparedUserscript {
        let data = try await fetch(url)
        guard let source = String(data: data, encoding: .utf8) else { throw UserscriptFetchError.notText(url) }
        let metadata: UserscriptMetadata
        switch UserscriptMetadata.parse(source) {
        case .success(let parsed): metadata = parsed
        case .failure(let error): throw UserscriptFetchError.metadata(error)
        }
        var requires: [FetchedFile] = []
        for address in metadata.requires {
            guard let requireURL = URL(string: address, relativeTo: url)?.absoluteURL,
                requireURL.scheme == "https" || (requireURL.scheme == "http" && requireURL.host() == url.host())
            else { throw UserscriptFetchError.insecureRequire(address) }
            let file = try await fetch(requireURL)
            guard RequireIntegrity.check(file, from: address) else { throw UserscriptFetchError.integrity(address) }
            requires.append(
                FetchedFile(
                    pin: PinnedFile(url: address, sha256: RuleListIdentifier.sha256(file), bytes: file.count),
                    data: file))
        }
        let replaces =
            replacing
            ?? UserscriptLibrary.shared.scripts.first { !$0.isBuiltIn && $0.isSameScript(as: metadata) }
        return PreparedUserscript(
            sourceURL: url, source: source, metadata: metadata, requires: requires, replaces: replaces)
    }

    enum UpdateCheck {
        case upToDate(String)
        case available(PreparedUserscript)
        case noAddress
    }

    /// Check for Updates: reads `@updateURL` (or the address the script came from), and when its
    /// version is newer, fetches the new code for the sheet. Nothing is installed here.
    static func checkForUpdate(_ record: InstalledUserscript) async throws -> UpdateCheck {
        guard let source = UserscriptLibrary.shared.source(of: record),
            case .success(let metadata) = UserscriptMetadata.parse(source),
            let checkURL = UserscriptAddress.updateCheckURL(metadata: metadata, installedFrom: record.sourceURL)
        else { return .noAddress }
        let data = try await fetch(checkURL)
        guard let text = String(data: data, encoding: .utf8) else { throw UserscriptFetchError.notText(checkURL) }
        let remote: UserscriptMetadata
        switch UserscriptMetadata.parse(text) {
        case .success(let parsed): remote = parsed
        case .failure(let error): throw UserscriptFetchError.metadata(error)
        }
        guard UserscriptVersion.isNewer(remote.version, than: record.version) else {
            return .upToDate(remote.version)
        }
        guard let download = UserscriptAddress.downloadURL(metadata: remote, installedFrom: record.sourceURL) else {
            return .noAddress
        }
        return .available(try await prepare(from: download, replacing: record))
    }
}
