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
}

/// The video shim's full-screen entry points (`PageFunctions.fullscreenRequests`, in the page's
/// world) and the bridge's side of them (`PageFunctions.videoRequests`, in the browser's world),
/// run in JavaScriptCore against stand-in prototypes. `tell` stands for the event between the two
/// worlds. Site's Player works only if an element request still makes the element full screen in
/// WebKit and is told apart from a video's own request; and the page must never hear the event
/// (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md).
@Suite struct FullScreenRequestScriptTests {
    /// `vp`, `ep`, `dp` stand in for the video, element and document prototypes; `real` records
    /// WebKit's own requests, `posted` the messages to the browser, `heard` what reached the page.
    private func context(elementFullScreen: Bool) throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var real = [], posted = [], heard = [], listeners = {};
            var vp = {
              webkitEnterFullscreen: function() { real.push('enter'); },
              webkitEnterFullScreen: function() { real.push('enter'); },
              webkitSupportsPresentationMode: function(mode) { return mode !== 'picture-in-picture'; },
              webkitSetPresentationMode: function(mode) { real.push('mode:' + mode); }
            };
            Object.defineProperty(vp, 'webkitPresentationMode', {get: function() { return 'inline'; }, enumerable: true, configurable: true});
            var ep = {};
            if (\(elementFullScreen)) {
              ep.requestFullscreen = function() { real.push('request:' + this.name); return 'promise'; };
              ep.webkitRequestFullscreen = function() { real.push('webkit:' + this.name); };
              ep.webkitRequestFullScreen = function() { real.push('webkit:' + this.name); };
            }
            var dp = {};
            var video = Object.create(vp); video.name = 'video'; video.src = 'a.mp4'; video.tagName = 'VIDEO';
            var player = Object.create(ep); player.name = 'player';
            var empty = Object.create(ep); empty.name = 'empty';
            var win = {addEventListener: function(type, f, capture) { if (capture) { listeners[type] = f; } }};
            var native = new WeakSet();
            function post(v, via) { posted.push(JSON.stringify({id: v.name, src: v.src, via: via})); }
            function find(el) { return el === empty ? null : video; }
            (\(PageFunctions.videoRequests))(win, 'ch', post, find, native);
            // The event at `target`: the bridge's listener first, as at document start, then the page's.
            function tell(target, kind) {
              var stopped = false, cancelled = false, listener = listeners['ch' + kind];
              if (listener) {
                listener({composedPath: function() { return [target]; }, target: target,
                  stopImmediatePropagation: function() { stopped = true; }, preventDefault: function() { cancelled = true; }});
              }
              if (!stopped) { heard.push(kind); }
              return cancelled;
            }
            (\(PageFunctions.fullscreenRequests))(vp, ep, dp, tell);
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
        #expect(try value(context, "heard.length").toInt32() == 0)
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
        _ = try value(context, "video.webkitEnterFullscreen(); video.webkitEnterFullScreen();")
        // WebKit's own video full screen is never called: it fails on tvOS.
        #expect(try value(context, "real.length").toInt32() == 0)
        let requests = try posted(context).map(FullScreenRequest.of(message:))
        #expect(requests == [.video, .video])
        #expect(FullScreenPlayer.site.opensNativePlayer(for: .video))
        #expect(try value(context, "video.webkitSupportsFullscreen").toBool())
        #expect(try value(context, "heard.length").toInt32() == 0)
    }

    @Test("The page learns that its video shows in the native player from the browser's set, not from a mark on it")
    func displaying() throws {
        // `__wbNative` on the video told every page which browser it was in, until 2026-12-01.
        let context = try context(elementFullScreen: true)
        #expect(try !value(context, "video.webkitDisplayingFullscreen").toBool())
        _ = try value(context, "native.add(video);")
        #expect(try value(context, "video.webkitDisplayingFullscreen").toBool())
        #expect(try value(context, "Object.keys(video).sort().join()").toString() == "name,src,tagName")
        _ = try value(context, "native.delete(video);")
        #expect(try !value(context, "video.webkitDisplayingFullscreen").toBool())
        #expect(try value(context, "heard.length").toInt32() == 0)
    }

    @Test("The presentation mode says full screen while the native player shows the video, and WebKit's own otherwise")
    func presentationMode() throws {
        // A page that reads `webkitPresentationMode` after `webkitbeginfullscreen` (Full Screen Like an
        // iPhone) must find the two getters agreeing, as on an iPhone.
        let context = try context(elementFullScreen: true)
        #expect(try value(context, "video.webkitPresentationMode").toString() == "inline")
        _ = try value(context, "native.add(video);")
        #expect(try value(context, "video.webkitPresentationMode").toString() == "fullscreen")
        #expect(try value(context, "video.webkitDisplayingFullscreen").toBool())
        _ = try value(context, "native.delete(video);")
        #expect(try value(context, "video.webkitPresentationMode").toString() == "inline")
        #expect(try value(context, "heard.length").toInt32() == 0)
    }

    @Test("Every replacement answers as a method or attribute of WebKit's does, and shows no source")
    func shapes() throws {
        // WebKit's methods have only `length` and `name`, no prototype, cannot be called with
        // `new`, and its attributes are enumerable getters (measured in tvOS 27.2's WebKit,
        // docs/research/2026-12-01-video-bridge-names-probe). A plain `function` differed on all four.
        // Until 2026-12-18 `toString` gave each one's source; a proxy reads as native code.
        let context = try context(elementFullScreen: true)
        let native = "/^function [^(]*\\(\\) \\{\\s+\\[native code\\]\\s+\\}$/"
        for (name, length) in [
            ("vp.webkitEnterFullscreen", 0), ("vp.webkitEnterFullScreen", 0), ("ep.requestFullscreen", 0),
            ("ep.webkitRequestFullscreen", 0), ("ep.webkitRequestFullScreen", 0),
        ] {
            #expect(try value(context, "Object.getOwnPropertyNames(\(name)).sort().join()").toString() == "length,name")
            #expect(try value(context, "\(name).name").toString() == name.split(separator: ".").last.map(String.init))
            #expect(try value(context, "\(name).length").toInt32() == Int32(length))
            #expect(try value(context, "\(native).test(Function.prototype.toString.call(\(name)))").toBool(), "\(name)")
            #expect(
                try value(
                    context, "(function() { try { new \(name)(); return 'made'; } catch (e) { return 'refused'; } })()"
                ).toString() == "refused")
            #expect(
                try value(
                    context,
                    "Object.getOwnPropertyDescriptor(\(name.split(separator: ".")[0]), '\(name.split(separator: ".")[1])').enumerable"
                ).toBool())
        }
        for getter in ["webkitSupportsFullscreen", "webkitDisplayingFullscreen", "webkitPresentationMode"] {
            let descriptor = "Object.getOwnPropertyDescriptor(vp, '\(getter)')"
            #expect(
                try value(context, "\(descriptor).enumerable && \(descriptor).configurable && !\(descriptor).set")
                    .toBool())
            #expect(try value(context, "\(descriptor).get.name").toString() == "get \(getter)")
            #expect(try !value(context, "'prototype' in \(descriptor).get").toBool())
            #expect(try value(context, "\(native).test(Function.prototype.toString.call(\(descriptor).get))").toBool())
        }
    }

    @Test("WebKit's own Picture in Picture is the configuration's to refuse; only a standard API is stood in for")
    func pagePictureInPicture() throws {
        // A second AVKit layer from WebKit would escape the media suspension, the saved position,
        // the PIN lock and the private tab's end (NativePlayerSession). The web view turns it off
        // (`allowsPictureInPictureMediaPlayback`), so WebKit's own methods stay and answer.
        let context = try context(elementFullScreen: true)
        #expect(
            try value(context, "Object.getOwnPropertyDescriptor(vp, 'webkitSupportsPresentationMode').value.toString()")
                .toString()?.contains("mode !== 'picture-in-picture'") == true)
        _ = try value(context, "video.webkitSetPresentationMode('inline');")
        #expect(try value(context, "real.join()").toString() == "mode:inline")
        #expect(
            try value(context, "'requestPictureInPicture' in vp || 'pictureInPictureEnabled' in dp").toBool() == false)
        // A WebKit with the standard API: the page is told there is none.
        let standard = try #require(JSContext())
        standard.evaluateScript(
            """
            var vp = {requestPictureInPicture: function() { return 'started'; }}, dp = {pictureInPictureEnabled: true};
            var rejected = '';
            (\(PageFunctions.fullscreenRequests))(vp, null, dp, function() { return false; });
            """)
        #expect(standard.exception == nil)
        #expect(standard.evaluateScript("dp.pictureInPictureEnabled").toBool() == false)
        #expect(standard.evaluateScript("vp.requestPictureInPicture.toString().indexOf('started') < 0").toBool())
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
        #expect(try value(context, "heard.length").toInt32() == 0)
    }
}

/// The media session chain (`PageFunctions.mediaSessionChain`), in the page's world, run in
/// JavaScriptCore against a stand-in `MediaSession.prototype`. A Play/Pause press must reach the app
/// only through a function of the browser's world that WebKit called, so the chain never puts a
/// handler of the page's world in WebKit's slot for play or pause and never tells of a press: a page
/// that read the channel in a frame it prepared before its first document sent the old tell itself,
/// and the app took it for the user's press
/// (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md). The page's own handler still runs on
/// a press, when the browser's world asks, and a handler the page removes brings the browser's back,
/// told through `tell`, never through a name or event the page can hear.
@Suite struct MediaSessionChainScriptTests {
    /// `set` is WebKit's slot per action, with the browser's handlers in it as the client world
    /// leaves them; `told` what reached the browser's world; `listening` the kinds the chain asked to
    /// hear from it; `queued` what it put off to a microtask (`flush` runs it).
    private func context() throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var set = {play: 'browser', pause: 'browser'}, told = [], listening = {}, queued = [];
            var proto = {setActionHandler: function(action, handler) {
              if (arguments.length < 2 || (handler !== null && handler !== undefined && typeof handler !== 'function')) {
                throw new TypeError('WebKit refuses it');
              }
              set[action] = handler;
            }};
            var session = Object.create(proto), other = Object.create(proto);
            var win = {navigator: {mediaSession: session}, toString: function() { return 'win'; }};
            (\(PageFunctions.mediaSessionChain))(proto, win, function(target, kind) { told.push(target + ' ' + kind); return true; },
              function(kind, then) { listening[kind] = then; }, function(then) { queued.push(then); });
            function flush() { var q = queued; queued = []; q.forEach(function(f) { f(); }); }
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return context
    }

    private func value(_ context: JSContext, _ script: String) throws -> JSValue {
        let value = try #require(context.evaluateScript(script))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value
    }

    @Test("A page's play handler stays in the page's world: WebKit's slot keeps the browser's, which is told")
    func keepsThePagesHandler() throws {
        let context = try context()
        _ = try value(context, "var ran = []; session.setActionHandler('play', function(d) { ran.push(d.action); });")
        #expect(try value(context, "set.play").toString() == "browser", "the page's handler went into WebKit's slot")
        #expect(try value(context, "told.join()").toString() == "win session.set.play")
    }

    @Test("A press runs the page's handler when the browser's world asks, after the event is over")
    func runsWhenAsked() throws {
        let context = try context()
        _ = try value(context, "var ran = []; session.setActionHandler('play', function(d) { ran.push(d.action); });")
        _ = try value(context, "listening['session.run.play']();")
        // Not during the event: there the page's handler read the channel from `window.event`
        // (measured in tvOS 27.2, docs/research/2026-12-03-prepared-frame-fix).
        #expect(try value(context, "ran.length").toInt32() == 0)
        _ = try value(context, "flush();")
        #expect(try value(context, "ran.join()").toString() == "play")
        // The pause handler was never set: asking for it runs nothing.
        _ = try value(context, "listening['session.run.pause'](); flush();")
        #expect(try value(context, "ran.join()").toString() == "play")
    }

    @Test("Nothing the page's world sends tells the browser of a press")
    func tellsNoPress() throws {
        // Whatever the page does with the chain, every tell is about its own handlers, none is a
        // press. Before 2026-12-04 a page's handler sent 'session.play' when it ran.
        let context = try context()
        _ = try value(
            context,
            """
            session.setActionHandler('play', function() {}); session.setActionHandler('pause', function() {});
            listening['session.run.play'](); listening['session.run.pause'](); flush();
            session.setActionHandler('play', null); session.setActionHandler('pause', undefined);
            """)
        let told = try value(context, "told.join()").toString() ?? ""
        #expect(
            told == "win session.set.play,win session.set.pause,win session.unset.play,win session.unset.pause",
            "\(told)")
        #expect(try value(context, "set.play + ' ' + set.pause").toString() == "browser browser")
    }

    @Test("A removed play handler runs no more; a removed seek handler brings the browser's back")
    func resets() throws {
        let context = try context()
        _ = try value(
            context,
            """
            var ran = 0; session.setActionHandler('play', function() { ran++; });
            session.setActionHandler('play', null);
            listening['session.run.play'](); flush();
            var seek = function() {}; session.setActionHandler('seekto', seek);
            session.setActionHandler('seekto', null);
            session.setActionHandler('nexttrack', null);
            """)
        #expect(try value(context, "ran").toInt32() == 0)
        #expect(
            try value(context, "told.join()").toString()
                == "win session.set.play,win session.unset.play,win session.reset.seekto")
        #expect(try value(context, "'seekto' in set && set.seekto === null && set.nexttrack === null").toBool())
    }

    @Test("What WebKit would refuse, and another frame's session, go to WebKit's own as they are")
    func passesThrough() throws {
        let context = try context()
        for call in ["session.setActionHandler('play')", "session.setActionHandler('play', 5)"] {
            #expect(
                try value(context, "(function() { try { \(call); return 'set'; } catch (e) { return e.name; } })()")
                    .toString() == "TypeError", "\(call)")
        }
        _ = try value(context, "var theirs = function() {}; other.setActionHandler('play', theirs);")
        #expect(try value(context, "set.play === theirs && told.length === 0").toBool())
    }

    @Test("The wrapper answers as WebKit's setActionHandler does, and shows no source")
    func shape() throws {
        let context = try context()
        #expect(
            try value(context, "Function.prototype.toString.call(proto.setActionHandler).indexOf('[native code]') > 0")
                .toBool())
        #expect(
            try value(context, "proto.setActionHandler.name + ' ' + proto.setActionHandler.length").toString()
                == "setActionHandler 2")
        #expect(
            try value(context, "Object.getOwnPropertyNames(proto.setActionHandler).sort().join()").toString()
                == "length,name")
        let descriptor = "Object.getOwnPropertyDescriptor(proto, 'setActionHandler')"
        #expect(
            try value(context, "\(descriptor).enumerable && \(descriptor).writable && \(descriptor).configurable")
                .toBool())
    }
}
