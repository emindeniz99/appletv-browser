import Foundation
import Testing

@testable import BrowserCore

/// Send Feedback hands the person a GitHub address and nothing else: the app has no server. The
/// address must open the right form with About's details already in its fields, must never put a
/// private tab's or Guest's page in a public issue, must never send a security problem to the
/// public issue tracker, and must stay short enough for GitHub and a QR code from the couch.
@Suite struct FeedbackLinkTests {
    let details = FeedbackDetails(version: "0.3.0", build: "42", tvOS: "27.2", language: "pt-BR")

    private func items(_ url: URL?) -> [String: String] {
        let components = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        return Dictionary(
            (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    @Test("A problem opens the bug form with About's details, keyed by the form's field ids")
    func problem() throws {
        let url = try #require(
            FeedbackLink.address(for: .problem, owner: "owner", repo: "web-browser", details: details))
        #expect(url.absoluteString.hasPrefix("https://github.com/owner/web-browser/issues/new?template=bug.yml&"))
        #expect(
            items(url) == [
                "template": "bug.yml", "version": "0.3.0", "build": "42", "tvos": "27.2", "language": "pt-BR",
            ])
    }

    @Test("An idea opens the idea form with the same fields")
    func idea() throws {
        let url = try #require(FeedbackLink.address(for: .idea, owner: "owner", repo: "web-browser", details: details))
        #expect(url.path() == "/owner/web-browser/issues/new")
        #expect(items(url)["template"] == "idea.yml")
        #expect(items(url)["version"] == "0.3.0")
    }

    @Test("A security problem goes to private vulnerability reporting, never to issues, and carries nothing")
    func security() throws {
        let page = URL(string: "https://example.com/a")!
        let url = try #require(
            FeedbackLink.address(for: .security, owner: "owner", repo: "web-browser", details: details, page: page))
        #expect(url.absoluteString == "https://github.com/owner/web-browser/security/advisories/new")
        #expect(!url.absoluteString.contains("issues"))
        #expect(url.query() == nil)
    }

    @Test("Awkward text cannot split the query: spaces, &, =, #, + and non-Latin letters are encoded")
    func encoding() throws {
        let awkward = FeedbackDetails(version: "1.0 beta&x=1", build: "7#frag", tvOS: "27+2", language: "日本語 ü")
        let url = try #require(FeedbackLink.address(for: .problem, owner: "o", repo: "r", details: awkward))
        let text = url.absoluteString
        #expect(!text.contains(" "))
        #expect(!text.contains("#"))
        #expect(text.contains("version=1.0%20beta%26x%3D1"))
        #expect(text.contains("tvos=27%2B2"))
        // Read back, each value is whole, and no extra parameter appeared.
        #expect(
            items(url) == [
                "template": "bug.yml", "version": "1.0 beta&x=1", "build": "7#frag", "tvos": "27+2",
                "language": "日本語 ü",
            ])
    }

    @Test("A normal tab's page goes in, encoded, only when asked")
    func pageIncluded() throws {
        let page = URL(string: "https://example.com/films/42/watch")!
        let url = try #require(
            FeedbackLink.address(for: .problem, owner: "o", repo: "r", details: details, page: page))
        #expect(items(url)["page"] == "https://example.com/films/42/watch")
        #expect(url.absoluteString.contains("page=https%3A%2F%2Fexample.com%2Ffilms%2F42%2Fwatch"))
        // The switch is off: no page argument, no page.
        let off = try #require(FeedbackLink.address(for: .problem, owner: "o", repo: "r", details: details))
        #expect(items(off)["page"] == nil)
    }

    @Test("A page's query and fragment never reach a public issue: they can hold a token or a reset link")
    func pageWithoutQuery() throws {
        let page = URL(string: "https://account.example/reset?token=s3cr3t-abc&user=42#session=xyz")!
        let url = try #require(
            FeedbackLink.address(for: .problem, owner: "o", repo: "r", details: details, page: page))
        #expect(items(url)["page"] == "https://account.example/reset")
        for secret in ["s3cr3t", "token", "user", "session", "xyz"] {
            #expect(!url.absoluteString.contains(secret), "\(secret) reached the address")
        }
        // The log's own cut, so the two never disagree about what of a page may leave the TV.
        #expect(items(url)["page"] == DiagnosticsLog.page(page, isPrivate: false))
    }

    @Test("A private tab's or Guest's page never goes in, and the switch is not offered there")
    func privateAndGuest() throws {
        let page = URL(string: "https://example.com/secret")!
        let inPrivate = try #require(
            FeedbackLink.address(for: .problem, owner: "o", repo: "r", details: details, page: page, isPrivate: true))
        let inGuest = try #require(
            FeedbackLink.address(for: .idea, owner: "o", repo: "r", details: details, page: page, isGuest: true))
        #expect(!inPrivate.absoluteString.contains("example.com"))
        #expect(!inGuest.absoluteString.contains("example.com"))
        #expect(!FeedbackLink.offersPage(page, isPrivate: true, isGuest: false))
        #expect(!FeedbackLink.offersPage(page, isPrivate: false, isGuest: true))
        #expect(FeedbackLink.offersPage(page, isPrivate: false, isGuest: false))
    }

    @Test("The start page and non-web schemes are never offered")
    func notAWebPage() {
        #expect(!FeedbackLink.offersPage(nil, isPrivate: false, isGuest: false))
        #expect(!FeedbackLink.offersPage(URL(string: "about:blank"), isPrivate: false, isGuest: false))
        #expect(!FeedbackLink.offersPage(URL(string: "wbpdf://x/y"), isPrivate: false, isGuest: false))
    }

    @Test("A page that would pass the length cap is dropped first; the details still go")
    func lengthCap() throws {
        let short = URL(string: "https://example.com/" + String(repeating: "a", count: 100))!
        let long = URL(string: "https://example.com/" + String(repeating: "a", count: FeedbackLink.maxBytes))!
        let withShort = try #require(
            FeedbackLink.address(for: .problem, owner: "o", repo: "r", details: details, page: short))
        let withLong = try #require(
            FeedbackLink.address(for: .problem, owner: "o", repo: "r", details: details, page: long))
        #expect(items(withShort)["page"] != nil)
        #expect(items(withLong)["page"] == nil)
        #expect(items(withLong)["version"] == "0.3.0")
        #expect(withLong.absoluteString.utf8.count <= FeedbackLink.maxBytes)
        // Well under what a QR code holds and what GitHub answered (6,800 bytes signed out).
        #expect(FeedbackLink.maxBytes * 2 < PageQRCode.maxBytes)
    }

    @Test("Details longer than About shows are cut, so the address stays under the cap")
    func longDetails() throws {
        let huge = String(repeating: "x", count: 5_000)
        let url = try #require(
            FeedbackLink.address(
                for: .problem, owner: "o", repo: "r",
                details: FeedbackDetails(version: huge, build: huge, tvOS: huge, language: huge)))
        #expect(items(url)["version"]?.count == FeedbackLink.maxDetail)
        #expect(url.absoluteString.utf8.count <= FeedbackLink.maxBytes)
    }

    @Test("A repository name GitHub would not have gives no address, so no other site is reached")
    func badRepository() {
        for (owner, repo) in [
            ("", "r"), ("o", ".."), ("a/b", "r"), ("o", "r?x=1"), ("o", "r#x"), ("evil.example@o", "r"),
        ] {
            #expect(FeedbackLink.address(for: .problem, owner: owner, repo: repo, details: details) == nil)
            #expect(FeedbackLink.address(for: .security, owner: owner, repo: repo, details: details) == nil)
        }
    }

    @Test("The update check's repository makes the address: no second repository setting")
    func fromUpdateFeed() throws {
        let feed = URL(string: "https://api.github.com/repos/owner/web-browser/releases/latest")!
        let (owner, repo) = try #require(UpdateCheck.repository(of: feed))
        let url = try #require(FeedbackLink.address(for: .idea, owner: owner, repo: repo, details: details))
        #expect(url.host() == "github.com")
        #expect(url.path() == "/owner/web-browser/issues/new")
    }

    @Test("Every pre-filled field is one of the issue forms' field ids")
    func formsHaveTheFields() throws {
        // The forms live at the repository root, outside the package.
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardized
        for kind in FeedbackKind.allCases {
            guard let template = kind.template else { continue }
            let form = try String(
                contentsOf: root.appending(path: ".github/ISSUE_TEMPLATE/\(template)"), encoding: .utf8)
            for field in [
                FeedbackLink.Field.version, FeedbackLink.Field.build, FeedbackLink.Field.tvOS,
                FeedbackLink.Field.language, FeedbackLink.Field.page,
            ] {
                #expect(form.contains("id: \(field)\n"), "\(template) lacks the field \(field)")
            }
        }
    }
}
