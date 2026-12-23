import BrowserCore
import Foundation
import Testing

/// Tracking parameters come out of an address before the page loads. The point is privacy without breakage:
/// what tracks goes, what the page needs (a video id, a search, a route in the fragment) stays exactly as it
/// was written, and a known redirector is skipped for the page it leads to.
@Suite struct TrackingParametersTests {
    /// ClearURLs' rule set as the app ships it.
    private static let shipped: TrackingParameters? = {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Browser/Resources/ClearURLs/data.min.json")
        return (try? Data(contentsOf: file)).flatMap(TrackingParameters.init(json:))
    }()

    private func clean(_ address: String) throws -> String {
        try #require(Self.shipped).cleaned(try #require(URL(string: address))).absoluteString
    }

    @Test("utm_, fbclid and gclid go; the page's own parameters and fragment stay in order")
    func commonTrackers() throws {
        #expect(
            try clean("https://example.com/page?utm_source=news&id=5&fbclid=IwAR0x&utm_medium=email#top")
                == "https://example.com/page?id=5#top")
        #expect(try clean("https://shop.example/item?gclid=abc") == "https://shop.example/item")
        #expect(try clean("https://example.com/?q=a%20b+c&utm_campaign=x") == "https://example.com/?q=a%20b+c")
    }

    @Test("An address with nothing to remove comes back untouched, byte for byte")
    func untouched() throws {
        let address = "https://example.com/search?q=%C3%A7ay&page=2&ref=main#/route?x=1"
        #expect(try clean(address) == address)
    }

    @Test("A YouTube link keeps its video and time and loses the share tracker")
    func youtube() throws {
        let cleaned = try clean(
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42&si=AbCdEf&is=AbCdEf&feature=share&list=PL1")
        #expect(cleaned.contains("v=dQw4w9WgXcQ"))
        #expect(cleaned.contains("t=42"))
        #expect(cleaned.contains("list=PL1"))
        #expect(!cleaned.contains("feature="))
        #expect(!cleaned.contains("&si=") && !cleaned.contains("&is="))
    }

    @Test("Google's /url redirect opens the page it points to, itself cleaned")
    func googleRedirect() throws {
        #expect(
            try clean("https://www.google.com/url?sa=t&q=https://example.com/a%3Fb%3D1%26utm_source%3Dg&usg=AOv")
                == "https://example.com/a?b=1")
    }

    /// The list before `7c30a16` had this redirection, but Reddit's `urlPattern` did not match the mail host, so the
    /// tracker loaded first. A list update that drops the host again fails here.
    @Test("A link in a Reddit email skips Reddit's click tracker and opens the linked page")
    func redditMailRedirect() throws {
        #expect(
            try clean("https://click.redditmail.com/CL0/x?url=https%3A%2F%2Fexample.com%2Fpost%3Fid%3D7&lipi=1")
                == "https://example.com/post?id=7")
    }

    @Test("Sign-in and other excepted addresses are never touched")
    func exceptions() throws {
        let signIn = "https://accounts.google.com/o/oauth2/auth?client_id=1&utm_source=x"
        #expect(try clean(signIn) == signIn)
    }

    @Test("Only http and https addresses are cleaned")
    func schemes() throws {
        let data = "ftp://example.com/file?utm_source=x"
        #expect(try clean(data) == data)
    }

    @Test("A chain of redirects, each encoded once more, opens its end; a complete provider never blocks a navigation")
    func fixtureRules() throws {
        let json = Data(
            #"""
            {"providers": {
              "hop": {"urlPattern": "^https?://hop\\.test", "completeProvider": false, "rules": [], "rawRules": [],
                      "exceptions": [], "redirections": ["^https?://hop\\.test/\\?to=([^&]+)"], "referralMarketing": []},
              "tracker": {"urlPattern": "^https?://tracker\\.test", "completeProvider": true, "rules": [],
                          "rawRules": [], "exceptions": [], "redirections": [], "referralMarketing": []},
              "globalRules": {"urlPattern": ".*", "completeProvider": false, "rules": ["utm(?:_[a-z_]*)?"],
                              "rawRules": [], "exceptions": [], "redirections": [], "referralMarketing": ["ref"]}
            }}
            """#.utf8)
        let rules = try #require(TrackingParameters(json: json))
        let chain =
            "https://hop.test/?to=https%3A%2F%2Fhop.test%2F%3Fto%3Dhttps%253A%252F%252Fhop.test%252F%253Fto%253Dhttps%25253A%25252F%25252Fend.test"
        let result = rules.cleaned(try #require(URL(string: chain)))
        #expect(result.absoluteString == "https://end.test")
        let tracker = try #require(URL(string: "https://tracker.test/pixel?utm_source=x&ref=y"))
        #expect(rules.cleaned(tracker).absoluteString == "https://tracker.test/pixel?ref=y")
    }
}
