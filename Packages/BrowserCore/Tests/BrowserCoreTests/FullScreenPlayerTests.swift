import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// The owner hits the native player every time the browser's double click lands on a player that
/// goes full screen on `dblclick`. Site's Player leaves such a site's request to the site, while a
/// video's own `webkitEnterFullscreen` must still reach the native player: WebKit's own video full
/// screen fails on tvOS, so without it that video could not go full screen at all.
@Suite struct FullScreenPlayerTests {
    @Test("Site's Player keeps an element request on the page; a video's own request opens the native player anyway")
    func decision() {
        #expect(FullScreenPlayer.native.opensNativePlayer(for: .element))
        #expect(!FullScreenPlayer.site.opensNativePlayer(for: .element))
        #expect(FullScreenPlayer.native.opensNativePlayer(for: .video))
        #expect(FullScreenPlayer.site.opensNativePlayer(for: .video))
    }

    @Test("The message names its API; one that does not opens the native player, as every request did before")
    func message() {
        #expect(FullScreenRequest.of(message: #"{"id":"1","src":"a.mp4","via":"element"}"#) == .element)
        #expect(FullScreenRequest.of(message: #"{"id":"1","via":"video"}"#) == .video)
        #expect(FullScreenRequest.of(message: #"{"id":"1"}"#) == .video)
        #expect(FullScreenRequest.of(message: #"{"via":"something else"}"#) == .video)
        #expect(FullScreenRequest.of(message: "not json") == .video)
    }

    @Test("Native Player is the default, and a site that chose nothing follows Settings")
    func resolution() {
        #expect(SitePreferences(site: "example.com").fullScreen(settings: .native) == .native)
        #expect(SitePreferences(site: "example.com").fullScreen(settings: .site) == .site)
        #expect(SitePreferences(site: "example.com", fullScreen: .native).fullScreen(settings: .site) == .native)
        #expect(SitePreferences(site: "example.com", fullScreen: .site).fullScreen(settings: .native) == .site)
    }

    @Test("A site's choice covers its subdomains, a subdomain's own choice wins, and other sites follow Settings")
    func perSite() throws {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "example.com", fullScreen: .site))
        list.set(SitePreferences(site: "news.example.com", fullScreen: .native))
        let page = { (address: String) in list.resolved(for: URL(string: address)).fullScreen(settings: .native) }
        #expect(page("https://www.example.com/watch") == .site)
        #expect(page("https://video.example.com/") == .site)
        #expect(page("https://news.example.com/") == .native)
        #expect(page("https://other.example/") == .native)
        // Default for news.example.com means its parent's choice.
        #expect(
            list.resolved(for: URL(string: "https://news.example.com/"), skipping: "news.example.com").fullScreen
                == .site)
    }

    @Test("The choice is kept, listed in Website Settings, and Default forgets the record")
    func storage() throws {
        let record = SitePreferences(site: "example.com", fullScreen: .site)
        #expect(!record.isEmpty, "a site whose only choice is Site's Player must be kept")
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(SitePreferences.self, from: data) == record)
        let items = WebsiteSettingsIndex.items(
            preferences: SitePreferenceList(entries: [record]), zooms: [], blockingOff: [], bannersOff: [],
            parametersKept: [], siteRules: [])
        #expect(items.map(\.kinds) == [[.fullScreen]])
        var list = SitePreferenceList(entries: [record])
        list.set(SitePreferences(site: "example.com", fullScreen: nil))
        #expect(list.entries.isEmpty)
    }

    @Test("A private tab's choice stays in private tabs and ends with them; a normal tab keeps the saved one")
    func privateTabs() {
        let saved = SitePreferenceList(entries: [SitePreferences(site: "example.com", fullScreen: .site)])
        let page = URL(string: "https://example.com/")
        var choices = PrivateSiteChoices()
        var record = choices.preferences(forSite: "example.com", saved: saved, isPrivate: true)
        #expect(record.fullScreen == .site, "a private tab starts from the saved choice")
        record.fullScreen = .native
        choices.set(record)
        #expect(choices.resolved(for: page, saved: saved, isPrivate: true).fullScreen == .native)
        #expect(choices.resolved(for: page, saved: saved, isPrivate: false).fullScreen == .site)
        #expect(saved.preferences(forSite: "example.com").fullScreen == .site, "nothing was written")
        choices.end()
        #expect(choices.resolved(for: page, saved: saved, isPrivate: true).fullScreen == .site)
    }

    @Test("THIS SITE's button switches to the other player, and back to Default when that is what Default gives")
    func menuToggle() {
        // Settings says Native Player.
        #expect(SiteSwitches.toggled(fullScreen: nil, fallback: .native) == .site)
        #expect(SiteSwitches.toggled(fullScreen: .site, fallback: .native) == nil)
        // Settings says Site's Player.
        #expect(SiteSwitches.toggled(fullScreen: nil, fallback: .site) == .native)
        #expect(SiteSwitches.toggled(fullScreen: .native, fallback: .site) == nil)
    }
}

/// The video script's full-screen entry points (`PageFunctions.fullscreenRequests`), run in
/// JavaScriptCore against stand-in prototypes. Site's Player works only if an element request
/// still makes the element full screen in WebKit and is told apart from a video's own request.
@Suite struct FullScreenRequestScriptTests {
    /// `vp`, `ep`, `dp` stand in for the video, element and document prototypes; `real` records
    /// WebKit's own requests, `posted` the messages to the browser.
    private func context(elementFullScreen: Bool) throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var real = [], posted = [];
            var vp = {
              webkitEnterFullscreen: function() { real.push('enter'); },
              webkitSupportsPresentationMode: function(mode) { return true; },
              webkitSetPresentationMode: function(mode) { real.push('mode:' + mode); }
            };
            var ep = {};
            if (\(elementFullScreen)) {
              ep.requestFullscreen = function() { real.push('request:' + this.name); return 'promise'; };
              ep.webkitRequestFullscreen = function() { real.push('webkit:' + this.name); };
            }
            var dp = {};
            var video = Object.create(vp); video.name = 'video'; video.src = 'a.mp4';
            var player = Object.create(ep); player.name = 'player';
            var empty = Object.create(ep); empty.name = 'empty';
            function post(v, via) { posted.push(JSON.stringify({id: v.name, src: v.src, via: via})); }
            function find(el) { return el === empty ? null : video; }
            (\(PageFunctions.fullscreenRequests))(vp, ep, dp, post, find);
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return context
    }

    private func value(_ context: JSContext, _ script: String) throws -> JSValue {
        let value = try #require(context.evaluateScript(script))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value
    }

    private func posted(_ context: JSContext) throws -> [String] {
        let json = try value(context, "JSON.stringify(posted)").toString() ?? "[]"
        return try JSONDecoder().decode([String].self, from: Data(json.utf8))
    }

    @Test("requestFullscreen makes the element full screen in WebKit and posts an element request")
    func elementRequest() throws {
        let context = try context(elementFullScreen: true)
        #expect(try value(context, "player.requestFullscreen()").toString() == "promise")
        #expect(try value(context, "real.join()").toString() == "request:player")
        let messages = try posted(context)
        #expect(messages.count == 1)
        let message = try #require(messages.first)
        #expect(FullScreenRequest.of(message: message) == .element)
        // Site's Player: the page stays full screen with its own player, and nothing opens over it.
        #expect(!FullScreenPlayer.site.opensNativePlayer(for: .of(message: message)))
        #expect(FullScreenPlayer.native.opensNativePlayer(for: .of(message: message)))
    }

    @Test("The webkit spellings of the request are element requests too")
    func webkitRequest() throws {
        let context = try context(elementFullScreen: true)
        _ = try value(context, "player.webkitRequestFullscreen(); player.webkitRequestFullScreen();")
        #expect(try value(context, "real.join()").toString() == "webkit:player,webkit:player")
        #expect(try posted(context).map(FullScreenRequest.of(message:)) == [.element, .element])
    }

    @Test("A video's own webkitEnterFullscreen posts a video request, which no mode keeps on the page")
    func videoRequest() throws {
        let context = try context(elementFullScreen: true)
        _ = try value(context, "video.webkitEnterFullscreen();")
        // WebKit's own video full screen is never called: it fails on tvOS.
        #expect(try value(context, "real.length").toInt32() == 0)
        let requests = try posted(context).map(FullScreenRequest.of(message:))
        #expect(requests == [.video])
        #expect(FullScreenPlayer.site.opensNativePlayer(for: .video))
        #expect(try value(context, "video.webkitSupportsFullscreen").toBool())
    }

    @Test("WebKit's own Picture in Picture is never reached: the native player's is the only one")
    func pagePictureInPicture() throws {
        // A second AVKit layer from WebKit would escape the media suspension, the saved position,
        // the PIN lock and the private tab's end (NativePlayerSession).
        let context = try context(elementFullScreen: true)
        #expect(try !value(context, "video.webkitSupportsPresentationMode('picture-in-picture')").toBool())
        #expect(try value(context, "video.webkitSupportsPresentationMode('inline')").toBool())
        _ = try value(context, "video.webkitSetPresentationMode('picture-in-picture');")
        #expect(try value(context, "real.length").toInt32() == 0)
        // Leaving a mode still works.
        _ = try value(context, "video.webkitSetPresentationMode('inline');")
        #expect(try value(context, "real.join()").toString() == "mode:inline")
        #expect(try posted(context).isEmpty)
    }

    @Test("A request with no video still makes the element full screen, and posts nothing")
    func noVideo() throws {
        let context = try context(elementFullScreen: true)
        _ = try value(context, "empty.requestFullscreen();")
        #expect(try value(context, "real.join()").toString() == "request:empty")
        #expect(try posted(context).isEmpty)
    }

    @Test("Without element full screen, the request only posts, and the page is told full screen is possible")
    func withoutElementFullScreen() throws {
        let context = try context(elementFullScreen: false)
        #expect(try value(context, "typeof player.requestFullscreen().then").toString() == "function")
        #expect(try posted(context).map(FullScreenRequest.of(message:)) == [.element])
        #expect(try value(context, "dp.fullscreenEnabled === true && dp.fullscreenElement === null").toBool())
        // The rejection for a request with no video must not go unhandled.
        _ = try value(context, "empty.requestFullscreen().catch(function() {});")
        #expect(try posted(context).count == 1)
    }
}
