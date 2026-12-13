import BrowserCore
import Foundation
import Testing

/// The native player fetches a page's video outside WebKit, so it must send what the browser would have: hosts that
/// gate media on a Referer (hotlink protection) or a session answer 404 otherwise. Sending more than a browser would
/// (cookies to another site, a page's path to another origin) would leak the session and what the user watches.
@Suite struct MediaRequestTests {
    private func url(_ string: String) throws -> URL { try #require(URL(string: string)) }

    private func cookie(_ name: String, domain: String, path: String = "/", secure: Bool = false, expires: Date? = nil)
        throws -> HTTPCookie
    {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name, .value: "1", .domain: domain, .path: path,
        ]
        if secure { properties[.secure] = "TRUE" }
        if let expires { properties[.expires] = expires }
        return try #require(HTTPCookie(properties: properties))
    }

    @Test("A video on the page's own site, a CDN subdomain included, gets the tab's cookies")
    func sameSite() throws {
        let page = try url("https://www.example.com/watch?v=1")
        #expect(MediaRequest.sendsCookies(mediaURL: try url("https://media.example.com/a.m3u8"), pageURL: page))
        #expect(MediaRequest.sendsCookies(mediaURL: try url("https://www.example.com/a.mp4"), pageURL: page))
    }

    // A page started a load of the video's site that never answers: WebKit's url names that site,
    // and the page on screen kept asking with it (docs/bugs/2026-12-03-rule-guard-names-pending-site.md).
    @Test("A page waiting for a load of another site sends that site no cookies with its own video")
    func pendingLoadLendsNoCookies() throws {
        let onScreen = try url("https://a.example/watch")
        let waiting = try url("https://b.example:81/")
        let video = try url("https://media.b.example/statement.mp4")
        let jar = [try cookie("sid", domain: ".b.example")]
        let leaving = ShownPage(committed: onScreen, loading: waiting)
        #expect(MediaRequest.cookies(jar, for: video, page: leaving).isEmpty)
        // b.example's own page still sends them, with nothing waiting.
        #expect(MediaRequest.cookies(jar, for: video, page: ShownPage(committed: waiting, loading: waiting)).count == 1)
        // And loses them while it waits for a load of another site.
        #expect(MediaRequest.cookies(jar, for: video, page: ShownPage(committed: waiting, loading: onScreen)).isEmpty)
    }

    @Test(
        "A video on another site gets no cookies, as with third-party cookie blocking, but the page's origin as Referer",
        arguments: [
            "https://cdn.other.com/a.mp4", "https://example.com.evil.test/a.mp4", "https://other.co.uk/a.mp4",
        ])
    func crossSite(media: String) throws {
        let page = try url("https://www.example.co.uk/watch?v=secret")
        let mediaURL = try url(media)
        #expect(!MediaRequest.sendsCookies(mediaURL: mediaURL, pageURL: page))
        // A browser sends the origin cross-site (https to https): a hotlink-protected host answers 404 without it.
        // The path and query, which may hold what the user watches or a token, stay behind.
        #expect(
            MediaRequest.headers(mediaURL: mediaURL, referrerURL: page) == ["Referer": "https://www.example.co.uk/"])
        let all = [try cookie("sid", domain: ".other.com"), try cookie("sid", domain: ".example.co.uk")]
        #expect(MediaRequest.cookies(all, for: mediaURL, pageURL: page).isEmpty)
    }

    @Test(
        "Moving from an https page to an http video sends neither, so nothing about the page crosses the network in clear"
    )
    func noDowngrade() throws {
        let page = try url("https://example.com/watch")
        for media in ["http://example.com/a.mp4", "http://127.0.0.1/a.mp4"] {
            #expect(!MediaRequest.sendsCookies(mediaURL: try url(media), pageURL: page))
            #expect(MediaRequest.referrer(mediaURL: try url(media), referrerURL: page) == .none)
        }
    }

    @Test("An http page still tells an https host its origin: only a drop to http hides the Referer")
    func upgradeKeepsOrigin() throws {
        #expect(
            MediaRequest.headers(
                mediaURL: try url("https://cdn.other.com/a.mp4"), referrerURL: try url("http://e.com/v"))
                == ["Referer": "http://e.com/"])
    }

    @Test(
        "A document that is not http(s) gives no Referer", arguments: ["about:blank", "data:text/html,x", "file:///a"])
    func nonWebReferrer(document: String) throws {
        #expect(
            MediaRequest.referrer(mediaURL: try url("https://e.com/a.mp4"), referrerURL: try url(document)) == .none)
        #expect(MediaRequest.referrer(mediaURL: try url("https://e.com/a.mp4"), referrerURL: nil) == .none)
    }

    @Test("localhost and 127.0.0.1 are different sites, as they are to WebKit")
    func loopbackNames() throws {
        #expect(
            !MediaRequest.sendsCookies(
                mediaURL: try url("http://127.0.0.1:8770/a.mp4"), pageURL: try url("http://localhost:8770/v.html")))
    }

    @Test("Another origin, of the page's site or not, gets only the origin as Referer, never its path or query")
    func refererCrossOrigin() throws {
        let page = try url("https://www.example.com/account/settings?token=abc#x")
        for media in [
            "https://media.example.com/a.mp4", "https://www.example.com:8443/a.mp4", "https://s230.cdn.test/a.m3u8",
        ] {
            #expect(
                MediaRequest.headers(mediaURL: try url(media), referrerURL: page)
                    == ["Referer": "https://www.example.com/"])
        }
        // The origin keeps a port that is not the default, and leaves out one that is.
        #expect(
            MediaRequest.referrer(
                mediaURL: try url("http://localhost:8270/a"), referrerURL: try url("http://127.0.0.1:8270/p"))
                == .origin("http://127.0.0.1:8270/"))
        #expect(
            MediaRequest.referrer(mediaURL: try url("https://b.test/a"), referrerURL: try url("https://a.test:443/p"))
                == .origin("https://a.test/"))
    }

    @Test("The page's own origin gets the full page, the default port written or not")
    func refererSameOrigin() throws {
        let page = try url("https://example.com/watch?v=1")
        #expect(
            MediaRequest.headers(mediaURL: try url("https://example.com:443/a.mp4"), referrerURL: page)
                == ["Referer": "https://example.com/watch?v=1"])
    }

    @Test("The Referer is the page without fragment or credentials")
    func referer() throws {
        let headers = MediaRequest.headers(
            mediaURL: try url("https://example.com/a.mp4"),
            referrerURL: try url("https://u:p@example.com/watch?v=1#t=30"))
        #expect(headers == ["Referer": "https://example.com/watch?v=1"])
    }

    @Test("An address over 4096 characters is cut to its origin, as the Referrer Policy spec does")
    func longReferrer() throws {
        let long = try url("https://example.com/watch?q=" + String(repeating: "a", count: 4100))
        #expect(
            MediaRequest.referrer(mediaURL: try url("https://example.com/a.mp4"), referrerURL: long)
                == .origin("https://example.com/"))
    }

    @Test("A video in a frame from another site: its frame is the Referer's source, and no cookies go")
    func frameFromAnotherSite() throws {
        // a film site frames source B's player, whose file sits on s230.media-b.example and answers 404 to
        // any other Referer. The frame's own request said the frame's origin; the top page's would be wrong.
        let page = try url("https://www.film.test/movie-name/")
        let frame = try url("https://media-b.example/embed/abc?t=1")
        let media = try url("https://s230.media-b.example/hls/master.m3u8")
        #expect(MediaRequest.headers(mediaURL: media, referrerURL: frame) == ["Referer": "https://media-b.example/"])
        // The media's site differs from the page's: third-party cookies stay blocked even with a frame of their site.
        let all = [try cookie("sid", domain: ".media-b.example"), try cookie("sid", domain: ".film.test")]
        #expect(MediaRequest.cookies(all, for: media, pageURL: page, frameURL: frame).isEmpty)
        // A frame from another site gets no cookies of the page's site either: the request is not first-party.
        let pageMedia = try url("https://cdn.film.test/a.mp4")
        #expect(!MediaRequest.sendsCookies(mediaURL: pageMedia, pageURL: page, frameURL: frame))
        #expect(MediaRequest.cookies(all, for: pageMedia, pageURL: page).map(\.name) == ["sid"])
    }

    @Test("A frame of the page's own site keeps the cookies and gives its full address to its own origin")
    func frameOfTheSameSite() throws {
        let page = try url("https://www.example.com/watch")
        let frame = try url("https://player.example.com/embed/1")
        #expect(
            MediaRequest.sendsCookies(
                mediaURL: try url("https://cdn.example.com/a.mp4"), pageURL: page, frameURL: frame))
        #expect(
            MediaRequest.headers(mediaURL: try url("https://player.example.com/a.mp4"), referrerURL: frame)
                == ["Referer": "https://player.example.com/embed/1"])
        // A frame on http under an https page cannot hand a session to an http video.
        #expect(
            !MediaRequest.sendsCookies(
                mediaURL: try url("http://cdn.example.com/a.mp4"), pageURL: try url("http://www.example.com/"),
                frameURL: try url("https://player.example.com/")))
    }

    @Test("A frame's document is its request's address, else its security origin, else nothing")
    func frameDocument() throws {
        let request = try url("https://media-b.example/embed/abc")
        #expect(
            MediaRequest.frameDocumentURL(
                requestURL: request, originScheme: "https", originHost: "media-b.example", originPort: 0)
                == request)
        // about:blank and srcdoc frames run with their parent's origin.
        #expect(
            MediaRequest.frameDocumentURL(
                requestURL: try url("about:blank"), originScheme: "https", originHost: "film.test", originPort: 0)
                == (try url("https://film.test/")))
        #expect(
            MediaRequest.frameDocumentURL(
                requestURL: nil, originScheme: "http", originHost: "localhost", originPort: 8270)
                == (try url("http://localhost:8270/")))
        // A sandboxed frame's opaque origin has no address to send.
        #expect(MediaRequest.frameDocumentURL(requestURL: nil, originScheme: "", originHost: "", originPort: 0) == nil)
    }

    @Test("Only cookies that fit the video's host, path and scheme, and are still valid, go along")
    func cookieMatching() throws {
        let page = try url("https://www.example.com/")
        let media = try url("https://media.example.com/videos/a.mp4")
        let now = Date(timeIntervalSinceReferenceDate: 0)
        let all = [
            try cookie("domain", domain: ".example.com"),
            try cookie("hostOnlyPage", domain: "www.example.com"),
            try cookie("hostOnlyMedia", domain: "media.example.com"),
            try cookie("pathMatch", domain: ".example.com", path: "/videos"),
            try cookie("pathOther", domain: ".example.com", path: "/vid"),
            try cookie("secure", domain: ".example.com", secure: true),
            try cookie("expired", domain: ".example.com", expires: now.addingTimeInterval(-1)),
        ]
        let names = MediaRequest.cookies(all, for: media, pageURL: page, now: now).map(\.name)
        #expect(names == ["domain", "hostOnlyMedia", "pathMatch", "secure"])
    }

    @Test("A Secure cookie never goes over plain http, even on the same site")
    func secureNeedsHTTPS() throws {
        let page = try url("http://example.com/")
        let all = [
            try cookie("secure", domain: ".example.com", secure: true), try cookie("plain", domain: ".example.com"),
        ]
        let names = MediaRequest.cookies(all, for: try url("http://cdn.example.com/a.mp4"), pageURL: page).map(\.name)
        #expect(names == ["plain"])
    }

    @Test(
        "Sites are registrable domains under the Public Suffix List",
        arguments: [
            ("www.example.com", "example.com"), ("a.b.example.com", "example.com"),
            // Two-label public suffixes.
            ("example.co.uk", "example.co.uk"), ("www.bbc.co.uk", "bbc.co.uk"),
            ("news.example.com.au", "example.com.au"),
            ("shop.example.co.jp", "example.co.jp"), ("cdn.example.io", "example.io"),
            // Suffixes the old two-or-three-label guess got wrong.
            ("example.org.tr", "example.org.tr"), ("a.example.k12.ak.us", "example.k12.ak.us"),
            // Private suffixes: each user's pages are a site of their own.
            ("alice.github.io", "alice.github.io"), ("www.alice.github.io", "alice.github.io"),
            ("app.herokuapp.com", "app.herokuapp.com"),
            // Not under a suffix: the host itself.
            ("localhost", "localhost"), ("192.168.1.10", "192.168.1.10"), ("::1", "::1"), ("[fe80::1]", "fe80::1"),
            ("github.io", "github.io"), ("co.uk", "co.uk"),
            // Internationalised names in every spelling a caller may have.
            ("www.пример.рф", "xn--e1afmkfd.xn--p1ai"), ("www.xn--e1afmkfd.xn--p1ai", "xn--e1afmkfd.xn--p1ai"),
            ("www.%D0%BF%D1%80%D0%B8%D0%BC%D0%B5%D1%80.%D1%80%D1%84", "xn--e1afmkfd.xn--p1ai"),
            ("www.bücher.de", "xn--bcher-kva.de"),
            // A public suffix that is itself internationalised (個人.hk).
            ("shop.example.個人.hk", "example.xn--gmqw5a.hk"),
        ])
    func site(host: String, expected: String) {
        #expect(MediaRequest.site(of: host) == expected)
    }

    @Test("Two users' pages on one hosting suffix share no cookies or Referer")
    func privateSuffixesAreSeparateSites() throws {
        let page = try url("https://alice.github.io/video.html")
        #expect(MediaRequest.sendsCookies(mediaURL: try url("https://alice.github.io/a.mp4"), pageURL: page))
        #expect(!MediaRequest.sendsCookies(mediaURL: try url("https://mallory.github.io/a.mp4"), pageURL: page))
        let bbc = try url("https://www.bbc.co.uk/iplayer")
        #expect(MediaRequest.sendsCookies(mediaURL: try url("https://media.bbc.co.uk/a.m3u8"), pageURL: bbc))
        #expect(!MediaRequest.sendsCookies(mediaURL: try url("https://evil.co.uk/a.m3u8"), pageURL: bbc))
    }

    @Test("A redirect to another host drops the Referer: signed media hosts behind a redirector refuse it")
    func redirectToAnotherHost() throws {
        let headers = ["Referer": "https://www.example.com/watch?v=1", "User-Agent": "WB", "Cookie": "session=1"]
        // The cookie was matched to the first host; the other host gets none of it.
        let kept = MediaRequest.redirectHeaders(
            headers, from: try url("https://www.example.com/r/1"), to: try url("https://storage.example.net/s?sig=x"))
        #expect(kept == ["User-Agent": "WB"])
        // Another host of the same site is another host: the rule is about the host, not the site.
        let sameSite = MediaRequest.redirectHeaders(
            headers, from: try url("https://www.example.com/r/1"), to: try url("https://cdn.example.com/a.mp4"))
        #expect(sameSite["Referer"] == nil && sameSite["Cookie"] == nil)
    }

    @Test("A redirect within the host keeps the Referer, so hotlink protection there still sees the page")
    func redirectWithinTheHost() throws {
        let headers = ["Referer": "https://www.example.com/watch?v=1", "Cookie": "a=1"]
        let kept = MediaRequest.redirectHeaders(
            headers, from: try url("https://WWW.example.com/r/1"), to: try url("https://www.example.com/a.mp4"))
        #expect(kept == headers)
    }

    @Test("A same-host hop from https to plain http is another host: the Referer and the cookie would go in clear")
    func redirectDowngrade() throws {
        let headers = ["Referer": "https://www.example.com/watch?v=1", "Cookie": "session=1", "User-Agent": "WB"]
        let kept = MediaRequest.redirectHeaders(
            headers, from: try url("https://www.example.com/r/1"), to: try url("http://www.example.com/a.mp4"))
        #expect(kept == ["User-Agent": "WB"])
        // The other way, http to https, gives nothing away and stays the same host.
        let upgrade = MediaRequest.redirectHeaders(
            headers, from: try url("http://www.example.com/r/1"), to: try url("https://www.example.com/a.mp4"))
        #expect(upgrade == headers)
    }

    @Test("RedirectRule: only https to http downgrades, and a downgrade never stays on the host")
    func redirectRule() throws {
        #expect(RedirectRule.downgrades(from: try url("https://a.example/"), to: try url("http://a.example/")))
        #expect(RedirectRule.downgrades(from: try url("HTTPS://a.example/"), to: try url("HTTP://b.example/")))
        #expect(!RedirectRule.downgrades(from: try url("http://a.example/"), to: try url("http://a.example/x")))
        #expect(!RedirectRule.downgrades(from: try url("https://a.example/"), to: try url("https://b.example/")))
        #expect(!RedirectRule.downgrades(from: nil, to: try url("http://a.example/")))
        #expect(RedirectRule.staysOnHost(from: try url("https://A.example/1"), to: try url("https://a.example/2")))
        #expect(!RedirectRule.staysOnHost(from: try url("https://a.example/1"), to: try url("http://a.example/2")))
        #expect(!RedirectRule.staysOnHost(from: try url("https://a.example/1"), to: try url("https://b.example/2")))
    }

    @Test("Origin never goes with a media request, whatever the redirect and however the header is spelled")
    func originNeverGoes() throws {
        let headers = ["origin": "https://www.example.com", "ORIGIN": "x", "Referer": "https://www.example.com/"]
        let same = MediaRequest.redirectHeaders(
            headers, from: try url("https://www.example.com/r"), to: try url("https://www.example.com/a.mp4"))
        #expect(same == ["Referer": "https://www.example.com/"])
        let other = MediaRequest.redirectHeaders(
            headers, from: try url("https://www.example.com/r"), to: try url("https://media.example.net/a.mp4"))
        #expect(other.isEmpty)
        // And the headers the player starts with never hold one.
        #expect(
            MediaRequest.headers(
                mediaURL: try url("https://media.example.net/a.mp4"), referrerURL: try url("https://www.example.com/")
            ).keys.map { $0.lowercased() } == ["referer"])
    }
}

/// A redirect the app follows itself (the native player's loader, its subtitles and sniff) gets
/// URLSession's copy of every hand-set header. Setting `allHTTPHeaderFields` on it adds and
/// replaces fields but removes none, so the Referer and the cookie went on to another host until
/// 2026-12-13. A host behind a redirector that refuses a foreign Referer then refused the film.
@Suite struct RedirectRequestTests {
    private func request(_ text: String) throws -> URLRequest {
        var request = URLRequest(url: try #require(URL(string: text)))
        request.setValue("https://page.example/watch", forHTTPHeaderField: "Referer")
        request.setValue("session=1", forHTTPHeaderField: "Cookie")
        request.setValue("bytes=0-", forHTTPHeaderField: "Range")
        request.setValue("https://page.example", forHTTPHeaderField: "Origin")
        return request
    }

    @Test("A hop to another host leaves the Referer, the cookie and the Origin behind, and keeps the rest")
    func otherHost() throws {
        let next = MediaRequest.redirected(
            try request("https://cdn.example/f.mp4"), from: try #require(URL(string: "https://media.example/f.mp4")))
        #expect(next.value(forHTTPHeaderField: "Referer") == nil)
        #expect(next.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(next.value(forHTTPHeaderField: "Origin") == nil)
        #expect(next.value(forHTTPHeaderField: "Range") == "bytes=0-")
    }

    @Test("A hop within the host keeps the Referer and the cookie, and still drops the Origin")
    func sameHost() throws {
        let next = MediaRequest.redirected(
            try request("https://media.example/g.mp4"), from: try #require(URL(string: "https://media.example/f.mp4")))
        #expect(next.value(forHTTPHeaderField: "Referer") == "https://page.example/watch")
        #expect(next.value(forHTTPHeaderField: "Cookie") == "session=1")
        #expect(next.value(forHTTPHeaderField: "Origin") == nil)
    }
}
