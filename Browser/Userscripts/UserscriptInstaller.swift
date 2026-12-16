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

/// A fetched `@resource` file.
struct FetchedResource {
    let name: String
    let file: FetchedFile
    let mimeType: String
}

/// A script ready for the install sheet.
struct PreparedUserscript {
    /// Where its code came from: an address, or a file or the editor on the phone.
    let origin: UserscriptOrigin
    /// The address it was fetched from, which its relative `@require` files resolve against; for
    /// code from the phone, the installed script's address when there is one, else nil.
    let sourceURL: URL?
    let source: String
    let metadata: UserscriptMetadata
    let requires: [FetchedFile]
    let resources: [FetchedResource]
    /// `@resource` names whose file could not be fetched; the script gets null for them.
    let missingResources: [String]
    /// The installed script this one would replace, for an update.
    let replaces: InstalledUserscript?
    /// It replaces a script only by name and namespace, and comes from somewhere else
    /// (`InstalledUserscript.carryOver`): the sheet says so, and the install forgets the old one's
    /// stored values, the hosts it was let reach and its private-tab switch.
    let changesSource: Bool
    /// The script's own SHA-256.
    var sha256: String { RuleListIdentifier.sha256(Data(source.utf8)) }
    var totalBytes: Int {
        source.utf8.count + requires.reduce(0) { $0 + $1.data.count } + resources.reduce(0) { $0 + $1.file.data.count }
    }
}

enum UserscriptFetchError: LocalizedError {
    case badResponse(URL, Int)
    case tooLarge(URL)
    case notText(URL)
    case metadata(UserscriptMetadata.ParseError)
    case integrity(String)
    case insecureRequire(String)
    /// The server offers only TLS 1.0 or 1.1 (`TLSFloor`).
    case oldTLS(URL)

    var errorDescription: String? {
        switch self {
        case .badResponse(let url, let status):
            String(
                localized: "\(url.host() ?? url.absoluteString) answered \(status).",
                comment:
                    "A userscript download failed: the server, by its host name, answered with this HTTP status, such as 404"
            )
        case .tooLarge(let url): String(localized: "\(url.lastPathComponent) is larger than 5 MB.")
        case .notText(let url): String(localized: "\(url.lastPathComponent) is not a text file.")
        case .metadata(.noMetadataBlock): String(localized: "This file has no userscript header.")
        case .metadata(.noName): String(localized: "This userscript has no name.")
        case .integrity(let address): String(localized: "\(address) does not match the checksum the script names.")
        case .insecureRequire(let address): String(localized: "\(address) is not an https address.")
        case .oldTLS(let url):
            String(
                localized:
                    "\(url.host() ?? url.absoluteString) offers only TLS 1.0 or 1.1, an old security protocol. The app needs TLS 1.2 or later."
            )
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
        // The whole fetch, redirects and body: an extension's 32 MB on a slow network fits.
        configuration.timeoutIntervalForResource = 120
        // The app's own agent for downloads; an extension's fetch sets the browser's on itself.
        configuration.httpAdditionalHeaders = ["User-Agent": AppAgent.running]
        return URLSession(configuration: configuration)
    }()

    /// A fresh copy of `url` from `session`, stopped past `maxBytes` (`CappedFetch`), with a server
    /// that offers only TLS 1.0 or 1.1 named as such (`TLSFloor`): URLSession's own text says only
    /// that a TLS error happened. With `onlyTo`, every address, the first and each redirect's,
    /// must pass it; without, a redirect from https to plain http is refused all the same. A
    /// refused address is named as not https (`insecureRequire`).
    static func data(
        from url: URL, maxBytes: Int, onlyTo allows: (@Sendable (URL) -> Bool)? = nil
    ) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            if let allows {
                return try await CappedFetch.data(for: request, session: session, maxBytes: maxBytes, onlyTo: allows)
            }
            return try await CappedFetch.data(for: request, session: session, maxBytes: maxBytes)
        } catch CappedFetch.Failure.tooLarge {
            throw UserscriptFetchError.tooLarge(url)
        } catch CappedFetch.Failure.refused(let address) {
            throw UserscriptFetchError.insecureRequire((address ?? url).absoluteString)
        } catch {
            throw TLSFloor.isServerTooOld(error) ? UserscriptFetchError.oldTLS(url) : error
        }
    }

    /// Fetches the text at `url`.
    static func fetch(_ url: URL, onlyTo allows: (@Sendable (URL) -> Bool)? = nil) async throws -> Data {
        try await fetchTyped(url, onlyTo: allows).data
    }

    /// Fetches `url`, with the type its server gave.
    static func fetchTyped(
        _ url: URL, onlyTo allows: (@Sendable (URL) -> Bool)? = nil
    ) async throws -> (data: Data, mimeType: String?) {
        let (data, response) = try await data(from: url, maxBytes: maxBytes, onlyTo: allows)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UserscriptFetchError.badResponse(url, http.statusCode)
        }
        return (data, response.mimeType)
    }

    /// A `@require` or `@resource` file at `address` (`UserscriptDependency`): its redirects are
    /// held to the same rule as its address.
    private static func fetchDependency(_ address: String, of script: URL?) async throws -> (Data, String?) {
        guard let url = UserscriptDependency.url(address, of: script) else {
            throw UserscriptFetchError.insecureRequire(address)
        }
        let file = try await fetchTyped(url, onlyTo: { UserscriptDependency.allows($0, script: script) })
        return (file.data, file.mimeType)
    }

    /// Fetches the script at `url` and its `@require` files, and checks what it can before the
    /// sheet shows it. A `@require` must be https (or http on the same host as an http script,
    /// for a local test server) and must match an integrity fragment when it names one.
    static func prepare(from url: URL, replacing: InstalledUserscript? = nil) async throws -> PreparedUserscript {
        let data = try await fetch(url)
        guard let source = String(data: data, encoding: .utf8) else { throw UserscriptFetchError.notText(url) }
        return try await prepare(
            source: source, origin: .address(url.absoluteString), base: url, replacing: replacing)
    }

    /// Code from the phone (a file, New Userscript, an edit that changed what the script may do):
    /// its `@require` and `@resource` files are fetched as for an address, relative ones against
    /// `base` (the installed script's address), and the sheet shows it the same way.
    static func prepare(
        source: String, origin: UserscriptOrigin, base: URL?, replacing: InstalledUserscript?
    ) async throws -> PreparedUserscript {
        let metadata: UserscriptMetadata
        switch UserscriptMetadata.parse(source) {
        case .success(let parsed): metadata = parsed
        case .failure(let error): throw UserscriptFetchError.metadata(error)
        }
        var requires: [FetchedFile] = []
        for address in metadata.requires {
            let file = try await fetchDependency(address, of: base).0
            guard RequireIntegrity.check(file, from: address) else { throw UserscriptFetchError.integrity(address) }
            requires.append(
                FetchedFile(
                    pin: PinnedFile(url: address, sha256: RuleListIdentifier.sha256(file), bytes: file.count),
                    data: file))
        }
        // `@resource` files are fetched and pinned like `@require` files; the script reads them
        // with GM_getResourceText and GM_getResourceURL.
        // A resource that cannot be fetched (a dead address is common in old scripts) does not stop
        // the install: the sheet names it and the script gets null for it, as for any missing one.
        var resources: [FetchedResource] = []
        var missing: [String] = []
        for name in metadata.resources.keys.sorted() {
            guard let address = metadata.resources[name] else { continue }
            guard UserscriptDependency.url(address, of: base) != nil else {
                throw UserscriptFetchError.insecureRequire(address)
            }
            guard let (data, type) = try? await fetchDependency(address, of: base) else {
                missing.append(name)
                continue
            }
            guard RequireIntegrity.check(data, from: address) else { throw UserscriptFetchError.integrity(address) }
            resources.append(
                FetchedResource(
                    name: name,
                    file: FetchedFile(
                        pin: PinnedFile(url: address, sha256: RuleListIdentifier.sha256(data), bytes: data.count),
                        data: data),
                    mimeType: type ?? "application/octet-stream"))
        }
        let sameName = UserscriptLibrary.shared.scripts.first { !$0.isBuiltIn && $0.isSameScript(as: metadata) }
        return PreparedUserscript(
            origin: origin, sourceURL: base, source: source, metadata: metadata, requires: requires,
            resources: resources, missingResources: missing, replaces: replacing ?? sameName,
            changesSource: InstalledUserscript.carryOver(from: sameName, to: origin, isItsUpdate: replacing != nil)
                == .nothing)
    }

    enum UpdateCheck {
        case upToDate(String)
        case available(PreparedUserscript)
        case noAddress
    }

    enum VersionCheck {
        case upToDate(String)
        case available(String)
        case noAddress
    }

    /// Reads `@updateURL` (or the address the script came from) and compares its version.
    /// Fetches nothing else.
    static func checkVersion(_ record: InstalledUserscript) async throws -> VersionCheck {
        guard let remote = try await remoteMetadata(record) else { return .noAddress }
        return UserscriptVersion.isNewer(remote.version, than: record.version)
            ? .available(remote.version) : .upToDate(remote.version)
    }

    private static func remoteMetadata(_ record: InstalledUserscript) async throws -> UserscriptMetadata? {
        guard let source = UserscriptLibrary.shared.source(of: record),
            case .success(let metadata) = UserscriptMetadata.parse(source),
            let checkURL = UserscriptAddress.updateCheckURL(metadata: metadata, installedFrom: record.sourceURL)
        else { return nil }
        let data = try await fetch(checkURL)
        guard let text = String(data: data, encoding: .utf8) else { throw UserscriptFetchError.notText(checkURL) }
        switch UserscriptMetadata.parse(text) {
        case .success(let parsed): return parsed
        case .failure(let error): throw UserscriptFetchError.metadata(error)
        }
    }

    /// Check for Updates: reads `@updateURL` (or the address the script came from), and when its
    /// version is newer, fetches the new code for the sheet. Nothing is installed here.
    static func checkForUpdate(_ record: InstalledUserscript) async throws -> UpdateCheck {
        guard let remote = try await remoteMetadata(record) else { return .noAddress }
        guard UserscriptVersion.isNewer(remote.version, than: record.version) else {
            return .upToDate(remote.version)
        }
        guard let download = UserscriptAddress.downloadURL(metadata: remote, installedFrom: record.sourceURL) else {
            return .noAddress
        }
        return .available(try await prepare(from: download, replacing: record))
    }
}
