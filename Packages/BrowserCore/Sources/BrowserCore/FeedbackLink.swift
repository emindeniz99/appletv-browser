//
//  FeedbackLink.swift
//  BrowserCore
//
//  Settings > About > Send Feedback (docs/privacy.md, Send Feedback): the GitHub address a phone
//  opens to report a problem, suggest an idea or report a security problem. The app has no server
//  and sends nothing: the address is shown as a QR code (or sent to a paired phone), and the person
//  reads and sends the form on GitHub with their own account.
//
//  A problem and an idea open the repository's issue forms (`.github/ISSUE_TEMPLATE/bug.yml`,
//  `idea.yml`) with the version, build, tvOS and app language filled in: GitHub fills an issue
//  form's field from the query parameter named by the field's `id`. A security problem opens
//  GitHub's private vulnerability reporting, never a public issue, and carries nothing.
//

import Foundation

public enum FeedbackKind: String, CaseIterable, Identifiable, Sendable {
    case problem, idea, security

    public var id: String { rawValue }

    /// The issue form's file in `.github/ISSUE_TEMPLATE`; nil for a security problem, which never
    /// becomes an issue.
    public var template: String? {
        switch self {
        case .problem: "bug.yml"
        case .idea: "idea.yml"
        case .security: nil
        }
    }
}

/// What the forms are pre-filled with: what Settings > About shows, nothing about the person.
public struct FeedbackDetails: Sendable, Equatable {
    public var version: String
    public var build: String
    public var tvOS: String
    public var language: String

    public init(version: String, build: String, tvOS: String, language: String) {
        self.version = version
        self.build = build
        self.tvOS = tvOS
        self.language = language
    }
}

public enum FeedbackLink {
    /// The longest address made. GitHub answered a signed-out `issues/new` address of 6,800 bytes
    /// with its sign-in page, 7,000 with a 500 and 8,200 with a 414 (measured 2026-12-05), and a
    /// QR code at level M holds 2,331 bytes (`PageQRCode.maxBytes`). At 1,000 bytes the code is
    /// version 26 at most, 4 points a module on the 560 point sheet; most are far shorter.
    public static let maxBytes = 1_000
    /// Each detail is cut to this many characters: they are short (`0.1.0`, `27.2`, `pt-BR`), and
    /// a longer one is not what About shows.
    public static let maxDetail = 80

    /// The issue form field ids, which the forms in `.github/ISSUE_TEMPLATE` must use.
    public enum Field {
        public static let version = "version"
        public static let build = "build"
        public static let tvOS = "tvos"
        public static let language = "language"
        public static let page = "page"
    }

    /// Whether Include This Page's Address is offered for `page`: a web page in a normal tab, never
    /// a private tab, never Guest (whose every tab is private), never the start page.
    public static func offersPage(_ page: URL?, isPrivate: Bool, isGuest: Bool) -> Bool {
        guard !isPrivate, !isGuest, let page, let scheme = page.scheme?.lowercased(),
            scheme == "http" || scheme == "https", page.host() != nil
        else { return false }
        return true
    }

    /// The address for `kind` in the repository `owner`/`repo` (the update check's, from
    /// `UpdateCheck.repository(of:)`), or nil for a repository name GitHub would not have.
    /// `page` goes in as scheme, host and path (`DiagnosticsLog.page`, the log's own cut), never its
    /// query or fragment: they can carry a session token or a reset link, and an issue is public.
    /// The person can paste the whole address into the form. It goes in only when offered
    /// (`offersPage`) and the whole address stays within
    /// `maxBytes`; otherwise it is left out, and the rest still goes.
    public static func address(
        for kind: FeedbackKind, owner: String, repo: String, details: FeedbackDetails,
        page: URL? = nil, isPrivate: Bool = false, isGuest: Bool = false
    ) -> URL? {
        guard isRepositoryName(owner), isRepositoryName(repo) else { return nil }
        let base = "https://github.com/\(owner)/\(repo)"
        guard let template = kind.template else {
            // GitHub's private report form takes no pre-filled fields; the person types them.
            return URL(string: base + "/security/advisories/new")
        }
        var items: [(String, String)] = [
            ("template", template),
            (Field.version, details.version),
            (Field.build, details.build),
            (Field.tvOS, details.tvOS),
            (Field.language, details.language),
        ]
        .map { ($0.0, String($0.1.prefix(maxDetail))) }
        let withoutPage = base + "/issues/new?" + query(items)
        if let page, offersPage(page, isPrivate: isPrivate, isGuest: isGuest) {
            items.append((Field.page, DiagnosticsLog.page(page, isPrivate: false)))
            let withPage = base + "/issues/new?" + query(items)
            if withPage.utf8.count <= maxBytes { return URL(string: withPage) }
        }
        guard withoutPage.utf8.count <= maxBytes else { return nil }
        return URL(string: withoutPage)
    }

    /// `name=value` pairs joined by `&`, each part percent-encoded but for RFC 3986's unreserved
    /// characters, so `&`, `=`, `#`, `+` and spaces in a value cannot split or end the query
    /// (GitHub reads `+` as a space).
    static func query(_ items: [(String, String)]) -> String {
        items.map { encode($0.0) + "=" + encode($0.1) }.joined(separator: "&")
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    /// A GitHub owner or repository name: letters, digits, `-`, `_` and `.`, not `.` or `..`.
    static func isRepositoryName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 100, name != ".", name != ".." else { return false }
        return name.unicodeScalars.allSatisfy {
            ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || "-_.".unicodeScalars.contains($0)
        }
    }
}
