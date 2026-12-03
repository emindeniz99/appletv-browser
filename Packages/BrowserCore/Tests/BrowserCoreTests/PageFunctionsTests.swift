import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// The page functions run in WebKit, but their rules are plain JavaScript. These tests run them in
/// JavaScriptCore against stand-in elements that behave like the DOM in the ways each rule depends on.
private func context() throws -> JSContext {
    let context = try #require(JSContext())
    context.evaluateScript(
        """
        var window = this;
        function KeyboardEvent(type, init) { this.type = type; this.key = init.key; this.keyCode = init.keyCode; }
        window.getComputedStyle = function(el) { return el.style || {visibility: 'visible'}; };
        function field(tag, props) {
          var el = {tagName: tag, events: [], cancel: {}, rects: 1, style: {visibility: 'visible'},
                    getClientRects: function() { return new Array(this.rects); },
                    dispatchEvent: function(e) { this.events.push(e.type); return !this.cancel[e.type]; }};
          for (var k in props) { el[k] = props[k]; }
          return el;
        }
        function form(modern, elements) {
          var f = {submitted: 0, requested: 0, elements: elements || [], submit: function() { this.submitted++; }};
          if (modern) { f.requestSubmit = function() { this.requested++; }; }
          return f;
        }
        """)
    return context
}

private func run(_ script: String) throws -> JSValue {
    let context = try context()
    let value = try #require(context.evaluateScript(script))
    #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
    return value
}

@Suite struct UsableFieldTests {
    private func usable(_ setup: String) throws -> Bool {
        try run("(function(){ var el = \(setup); return (\(PageFunctions.isUsableField))(el); })()").toBool()
    }

    @Test("A field in a position: fixed sign-in dialog counts, although its offsetParent is null")
    func fixedPosition() throws {
        #expect(try usable("field('INPUT', {offsetParent: null})"))
    }

    @Test("A field that is not rendered (display: none, or inside a hidden parent) has no box and does not count")
    func notRendered() throws {
        #expect(try !usable("field('INPUT', {rects: 0})"))
    }

    @Test("Hidden, disabled and read-only fields do not count")
    func notUsable() throws {
        #expect(try !usable("field('INPUT', {style: {visibility: 'hidden'}})"))
        #expect(try !usable("field('INPUT', {disabled: true})"))
        #expect(try !usable("field('INPUT', {readOnly: true})"))
        #expect(try !usable("null"))
    }
}

/// Find on Page skipped text in `position: fixed` banners and dialogs because it tested `offsetParent`.
@Suite struct RenderedTextTests {
    private func rendered(_ setup: String) throws -> Bool {
        try run("(function(){ var el = \(setup); return (\(PageFunctions.isRendered))(el); })()").toBool()
    }

    @Test("Text in a position: fixed element is found, although its offsetParent is null")
    func fixedPosition() throws {
        #expect(try rendered("field('DIV', {offsetParent: null})"))
    }

    @Test("Text that is not drawn (display: none, or visibility: hidden) is not found")
    func hidden() throws {
        #expect(try !rendered("field('DIV', {rects: 0})"))
        #expect(try !rendered("field('SPAN', {style: {visibility: 'hidden'}})"))
        #expect(try !rendered("null"))
    }
}

@Suite struct PressEnterTests {
    private func press(_ setup: String, report: String) throws -> [String] {
        let value = try run(
            "(function(){ \(setup); var result = (\(PageFunctions.pressEnter))(el); return [result, \(report)]; })()")
        return (value.toArray() ?? []).map { "\($0)" }
    }

    @Test("Enter in a single-line field submits its form once, after keydown, keypress and keyup")
    func submitsForm() throws {
        let result = try press(
            "var f = form(true); var el = field('INPUT', {form: f})", report: "f.requested + ':' + el.events.join(',')")
        #expect(result == ["submitted", "1:keydown,keypress,keyup"])
    }

    @Test("A page that handles Enter itself (cancels keydown) is not submitted behind its back")
    func pageCancels() throws {
        let result = try press(
            "var f = form(true); var el = field('INPUT', {form: f}); el.cancel.keydown = true",
            report: "f.requested + ':' + el.events.join(',')")
        #expect(result == ["sent", "0:keydown,keyup"])
    }

    @Test("Enter in a textarea is a new line, never a submit")
    func textareaDoesNotSubmit() throws {
        let result = try press("var f = form(true); var el = field('TEXTAREA', {form: f})", report: "f.requested")
        #expect(result == ["sent", "0"])
    }

    @Test("A search box without a form still gets the key, so its own Enter handler runs")
    func noForm() throws {
        let result = try press("var el = field('INPUT', {})", report: "el.events.join(',')")
        #expect(result == ["sent", "keydown,keypress,keyup"])
    }

    @Test("A browser without requestSubmit falls back to submit()")
    func oldForm() throws {
        let result = try press("var f = form(false); var el = field('INPUT', {form: f})", report: "f.submitted")
        #expect(result == ["submitted", "1"])
    }
}

/// Send Enter and the prompts' Go button must submit exactly what a keyboard's Enter would (HTML implicit
/// submission), or a press meant to move between fields sends a half-filled form.
@Suite struct ImplicitSubmissionTests {
    private func press(_ elements: String, report: String = "f.requested") throws -> [String] {
        let value = try run(
            """
            (function(){
              function text(name) { return field('INPUT', {type: 'text', name: name}); }
              function button(props) {
                var b = field('BUTTON', {clicks: 0, click: function() { this.clicks++; }});
                for (var k in props) { b[k] = props[k]; }
                return b;
              }
              var els = \(elements);
              var f = form(true, els);
              for (var i = 0; i < els.length; i++) { els[i].form = f; }
              var el = els[0];
              var result = (\(PageFunctions.pressEnter))(el);
              return [result, \(report)];
            })()
            """)
        return (value.toArray() ?? []).map { "\($0)" }
    }

    @Test("A form of one text field and no button is submitted")
    func oneFieldSubmits() throws {
        #expect(try press("[text('q')]") == ["submitted", "1"])
    }

    @Test("A form of several text fields and no button is not submitted: Enter there does nothing")
    func severalFieldsDoNotSubmit() throws {
        #expect(try press("[text('a'), text('b')]") == ["sent", "0"])
    }

    @Test("With a submit button, Enter clicks it, so the button's own handler and name/value take part")
    func clicksTheDefaultButton() throws {
        let result = try press(
            "[text('a'), text('b'), button({type: 'submit'})]", report: "f.requested + ':' + els[2].clicks")
        #expect(result == ["submitted", "0:1"])
    }

    @Test("A disabled default button blocks the submission, even with another enabled button after it")
    func disabledDefaultButton() throws {
        let result = try press(
            "[text('a'), button({type: 'submit', disabled: true}), button({type: 'submit'})]",
            report: "f.requested + ':' + els[2].clicks")
        #expect(result == ["sent", "0:0"])
    }

    @Test("Plain buttons are not submit buttons, and hidden fields and checkboxes do not count as text fields")
    func onlyTextFieldsAndSubmitButtonsCount() throws {
        let result = try press(
            "[text('q'), field('INPUT', {type: 'hidden'}), field('INPUT', {type: 'checkbox'}), button({type: 'button'})]",
            report: "f.requested + ':' + els[3].clicks")
        #expect(result == ["submitted", "1:0"])
    }

    @Test("An image input is a submit button too")
    func imageButton() throws {
        let result = try press(
            "[text('a'), text('b'), button({tagName: 'INPUT', type: 'image'})]", report: "els[2].clicks")
        #expect(result == ["submitted", "1"])
    }
}

/// Play Video and a held Play/Pause run in the main frame, but the video can sit in a same-origin frame.
/// Its id says which frame, so pausing it and handing the time back reach that frame's video and no other.
@Suite struct VideoFrameRouteTests {
    private func route(_ id: String) throws -> String {
        try run(
            """
            (function(){
              function win(name, frames) { return {name: name, frames: frames || [], __wbVideo: {}}; }
              var top = win('top', [win('a'), win('b', [win('b0')])]);
              var r = (\(PageFunctions.videoRoute))(top, \(JavaScript.stringLiteral(id)));
              return r ? r.win.name + '/' + r.id : 'none';
            })()
            """
        ).toString()
    }

    @Test("A main-frame id stays in the main frame")
    func mainFrame() throws {
        #expect(try route("7") == "top/7")
    }

    @Test("A framed video's id leads to its own frame, nested frames included")
    func framed() throws {
        #expect(try route("1:3") == "b/3")
        #expect(try route("1.0:12") == "b0/12")
    }

    @Test("A frame that is gone, or an id that does not parse, reaches nothing rather than another video")
    func missing() throws {
        #expect(try route("2:1") == "none")
        #expect(try route("0.4:1") == "none")
        #expect(try route("x:1") == "none")
    }

    @Test("Ids made for a frame path route back to the same frame")
    func roundTrip() throws {
        let id = try run("(\(PageFunctions.videoID))([1, 0], '5')").toString()
        #expect(id == "1.0:5")
        #expect(try route(id ?? "") == "b0/5")
        #expect(try run("(\(PageFunctions.videoID))([], '5')").toString() == "5")
    }
}

/// Back from a `blob:` video enlarged in the page. In tvOS 27.2 a fired `webkitendfullscreen` left the video
/// blank, and a video left playing took the next held Play/Pause, so the second round did nothing.
@Suite struct RestoreEnlargedTests {
    /// Enlarges a video (style attribute before: none) inside a frame element (before: 'width:50%'), restores
    /// both, and reports the video's paused state, both style attributes, every event fired and what is left.
    private func restore() throws -> String {
        try run(
            """
            (function(){
              var events = [];
              function Event(type) { this.type = type; }
              function element(tag) {
                return {tagName: tag, style: 'enlarged', paused: false,
                        removeAttribute: function(name) { if (name === 'style') { this.style = null; } },
                        setAttribute: function(name, value) { if (name === 'style') { this.style = value; } },
                        pause: function() { this.paused = true; },
                        dispatchEvent: function(e) { events.push(e.type); return true; }};
              }
              var frame = element('IFRAME'), video = element('VIDEO');
              var enlarged = [[frame, 'width:50%'], [video, null]];
              (\(PageFunctions.restoreEnlarged))(enlarged);
              return [video.paused, String(video.style), frame.paused, frame.style, events.join('+'), enlarged.length].join('|');
            })()
            """
        ).toString()
    }

    @Test("Back leaves the video paused, so the remote's next Play/Pause reaches the browser and not the video")
    func pausesTheVideo() throws {
        #expect(try restore().hasPrefix("true|"))
    }

    @Test("Back fires no fullscreen event: in tvOS 27.2 one fired from script stops WebKit drawing the video")
    func firesNoEvent() throws {
        #expect(try restore().split(separator: "|", omittingEmptySubsequences: false)[4] == "")
    }

    @Test("Every enlarged element gets its own style attribute back, and only the video is paused")
    func restoresStyles() throws {
        #expect(try restore() == "true|null|false|width:50%||0")
    }
}

/// A text field's prompt is titled with its `<label for=...>`. Building a `label[for="..."]` selector from the
/// id threw on ids holding a quote or a backslash, which broke the whole click on such a field.
@Suite struct LabelTextTests {
    private func label(id: String) throws -> String? {
        let id = JavaScript.stringLiteral(id)
        return try run(
            #"""
            (function(){
              var labels = [{htmlFor: 'other', innerText: 'Other'}, {htmlFor: \#(id), innerText: 'Name'}];
              var doc = {
                getElementsByTagName: function(tag) { return tag === 'label' ? labels : []; },
                // Throws on a selector whose id breaks it, as WebKit's does.
                querySelector: function(sel) {
                  var inner = sel.slice('label[for="'.length, sel.length - 2);
                  if (inner.indexOf('"') >= 0 || inner.indexOf('\\') >= 0) { throw new SyntaxError('bad selector'); }
                  for (var i = 0; i < labels.length; i++) { if (labels[i].htmlFor === inner) { return labels[i]; } }
                  return null;
                }
              };
              return (\#(PageFunctions.labelText))(doc, {id: \#(id)});
            })()
            """#
        ).toString()
    }

    @Test("A plain id finds its label")
    func plainID() throws {
        #expect(try label(id: "email") == "Name")
    }

    @Test(
        "Ids with a quote or a backslash find their label instead of throwing", arguments: [#"a"b"#, #"a\b"#, #"x"]"#])
    func awkwardIDs(id: String) throws {
        #expect(try label(id: id) == "Name")
    }

    @Test("A field without an id, or with no label for it, gets no label")
    func noLabel() throws {
        let doc = "{getElementsByTagName: function() { return []; }}"
        #expect(try run("(\(PageFunctions.labelText))(\(doc), {id: ''})").toString() == "")
        #expect(try run("(\(PageFunctions.labelText))(\(doc), {id: 'x'})").toString() == "")
    }
}

/// Players ask for full screen on a container, not on the video, and the browser must open the
/// native player with the video the user meant: in a grid of players sharing one container, the
/// one whose control was pressed.
@Suite struct FullscreenVideoTests {
    /// Stand-in elements: `tagName`, `parentElement`, and `querySelectorAll('video')` over the
    /// descendants in document order. `name` identifies each in the result.
    private let setup = """
        function node(tag, name, children) {
          var el = {tagName: tag, name: name, parentElement: null, children: children || []};
          el.children.forEach(function(c) { c.parentElement = el; });
          el.querySelectorAll = function(sel) {
            var out = [];
            (function walk(n) { n.children.forEach(function(c) { if (c.tagName === 'VIDEO') { out.push(c); } walk(c); }); })(el);
            return out;
          };
          el.querySelector = function(sel) { return el.querySelectorAll(sel)[0] || null; };
          return el;
        }
        var v1 = node('VIDEO', 'v1'), v2 = node('VIDEO', 'v2');
        var button1 = node('BUTTON', 'button1'), button2 = node('BUTTON', 'button2');
        var bar2 = node('DIV', 'bar2', [button2]);
        var tile1 = node('DIV', 'tile1', [v1, node('DIV', 'bar1', [button1])]);
        var tile2 = node('DIV', 'tile2', [v2, bar2]);
        var grid = node('DIV', 'grid', [tile1, tile2]);
        var empty = node('DIV', 'empty');
        var doc = node('#document', 'doc', [node('HTML', 'html', [grid, empty])]);
        """

    private func video(_ call: String) throws -> String {
        try run(
            "(function(){ \(setup) var v = (\(PageFunctions.fullscreenVideo))(\(call)); return v ? v.name : 'none'; })()"
        )
        .toString()
    }

    @Test("A video asking for itself, or a container with one video, means that video")
    func ownVideo() throws {
        #expect(try video("v2, null, doc") == "v2")
        #expect(try video("tile2, null, doc") == "v2")
    }

    @Test("A container of several players means the one whose control the last pointerdown hit")
    func gridTile() throws {
        #expect(try video("grid, button2, doc") == "v2")
        #expect(try video("grid, button1, doc") == "v1")
    }

    @Test("Without a pointerdown inside one player, the container's first video; with none, the page's first")
    func fallbacks() throws {
        #expect(try video("grid, null, doc") == "v1")
        #expect(try video("empty, null, doc") == "v1")
        #expect(try video("null, null, doc") == "none")
    }
}

/// Play Video and a held Play/Pause must play the video the user is watching or pointing at, not
/// the largest element or a muted preview loop that happens to play.
@Suite struct ChooseVideoTests {
    private func choose(_ videos: String, x: String = "null", y: String = "null") throws -> Int32 {
        try run("(\(PageFunctions.chooseVideo))(\(videos), \(x), \(y))").toInt32()
    }

    /// A large paused video, a smaller playing one, and a playing muted loop (a hover preview).
    private let page = """
        [{l: 0, t: 0, r: 1200, b: 675, paused: true},
         {l: 0, t: 800, r: 640, b: 1160, paused: false},
         {l: 700, t: 800, r: 1020, b: 980, paused: false, muted: true, loop: true}]
        """

    @Test("A playing video comes before a paused one, even a larger one")
    func playingFirst() throws {
        #expect(try choose(page) == 1)
    }

    @Test("Muted loops and videos under 200 by 112 are skipped, however they play")
    func skipsPreviews() throws {
        let videos = """
            [{l: 0, t: 0, r: 1200, b: 675, paused: true},
             {l: 0, t: 800, r: 640, b: 1160, paused: false, muted: true, loop: true},
             {l: 700, t: 800, r: 880, b: 900, paused: false}]
            """
        #expect(try choose(videos) == 0)
    }

    @Test("Among paused videos the one nearest the pointer wins: a control bar under a video counts as it")
    func nearestPointer() throws {
        let videos = """
            [{l: 0, t: 0, r: 1200, b: 500, paused: true},
             {l: 0, t: 600, r: 800, b: 1050, paused: true}]
            """
        // Just below the second video, where its own control bar sits.
        #expect(try choose(videos, x: "400", y: "1080") == 1)
        #expect(try choose(videos, x: "400", y: "520") == 0)
        // Without a pointer, the largest.
        #expect(try choose(videos) == 0)
    }

    @Test("When only small or looping videos exist, one of them still plays; none gives -1")
    func fallbacks() throws {
        #expect(try choose("[{l: 0, t: 0, r: 160, b: 90, paused: false, muted: true, loop: true}]") == 0)
        #expect(try choose("[]") == -1)
    }
}

/// Play Video clicks a player's play overlay to make it load its source, so it must find play
/// controls and must not click a close button or a link to a playlist.
@Suite struct PlayControlTests {
    private func looksLikePlay(id: String = "", className: String = "", label: String = "", title: String = "") throws
        -> Bool
    {
        let element = """
            {id: \(JavaScript.stringLiteral(id)), className: \(JavaScript.stringLiteral(className)),
             getAttribute: function(name) {
               return {'aria-label': \(JavaScript.stringLiteral(label)), title: \(JavaScript.stringLiteral(title))}[name] || null; }}
            """
        return try run("(\(PageFunctions.looksLikePlayControl))(\(element))").toBool()
    }

    @Test("Play overlays by class, label or title count")
    func playControls() throws {
        #expect(try looksLikePlay(className: "vjs-big-play-button"))
        #expect(try looksLikePlay(className: "ytp-large-play-button ytp-button"))
        #expect(try looksLikePlay(className: "playbutton"))
        #expect(try looksLikePlay(label: "Play video"))
        #expect(try looksLikePlay(title: "Watch now"))
        #expect(try looksLikePlay(id: "resume"))
    }

    @Test("Players, playlists, autoplay switches, close and pause buttons do not")
    func notPlayControls() throws {
        #expect(try !looksLikePlay(className: "player-container"))
        #expect(try !looksLikePlay(className: "playlist-item"))
        #expect(try !looksLikePlay(className: "autoplay-toggle"))
        #expect(try !looksLikePlay(className: "display-row"))
        #expect(try !looksLikePlay(className: "play-overlay", label: "Close"))
        #expect(try !looksLikePlay(label: "Pause"))
        #expect(try !looksLikePlay())
    }

    @Test(
        "A player's word for Play counts as the whole label or title, in every language",
        arguments: [
            "Oynat", "Videoyu Oynat", "Wiedergabe", "Video abspielen", "Lecture", "Lire la vidéo", "Reproducir",
            "Riproduci il video", "Tocar Vídeo", "Afspelen", "Воспроизвести", "再生", "ビデオを再生する", "재생", "播放视频",
        ])
    func playInOtherLanguages(label: String) throws {
        #expect(try looksLikePlay(label: label))
        #expect(try looksLikePlay(title: label))
    }

    @Test(
        "Only the whole label: a playlist, playback speed or play-next control in another language does not count",
        arguments: [
            "Wiedergabeliste", "Wiedergabegeschwindigkeit", "Lecture automatique", "Reproducir siguiente",
            "Afspeellijst", "Воспроизвести позже", "再生リスト", "재생 목록", "播放列表",
        ])
    func notPlayInOtherLanguages(label: String) throws {
        #expect(try !looksLikePlay(label: label))
    }

    @Test(
        "A close or pause control over the player is never pressed, whatever the page's language",
        arguments: [
            "Kapat", "Duraklat", "Schließen", "Fermer", "Cerrar", "Chiudi", "Fechar", "Sluiten", "Закрыть",
            "Пауза", "閉じる", "一時停止", "닫기", "关闭", "暂停",
        ])
    func closeInOtherLanguages(label: String) throws {
        #expect(try !looksLikePlay(className: "play-overlay", label: label))
        #expect(try !looksLikePlay(className: "vjs-big-play-button", title: label))
    }
}

/// Without WebKit's pauseAllMediaPlayback, a background tab's YouTube or Vimeo embed would keep
/// playing; the fallback sends each its own pause command, to that player's origin only, and
/// pauses the media it can reach directly.
@Suite struct PauseEverythingTests {
    private let setup = """
        var sent = [];
        function media() { return {paused: false, pause: function() { this.paused = true; }}; }
        function frame(src, doc) {
          return {src: src, contentWindow: {postMessage: function(m, o) { sent.push(o + ' ' + m); }},
                  get contentDocument() { if (doc === 'throw') { throw new Error('cross-origin'); } return doc || null; }};
        }
        function documentOf(mediaList, frames) {
          return {querySelectorAll: function(sel) { return sel === 'iframe' ? frames : mediaList; }};
        }
        var inner = media(), top = media();
        var sameOrigin = documentOf([inner], []);
        var doc = documentOf([top], [
          frame('https://www.youtube.com/embed/aqz-KE-bpKQ?enablejsapi=1', 'throw'),
          frame('https://player.vimeo.com/video/76979871?autoplay=1', 'throw'),
          frame('https://www.youtube.com/watch?v=aqz-KE-bpKQ', 'throw'),
          frame('https://ads.example.net/embed/x', 'throw'),
          frame('/same-origin', sameOrigin)
        ]);
        """

    private func pause() throws -> (result: String, sent: [String], paused: Bool) {
        let script = """
            (function(){ \(setup)
              var result = (\(PageFunctions.pauseEverything))(doc, \(PageFunctions.embedPauseRules));
              return JSON.stringify({result: result, sent: sent, paused: top.paused && inner.paused});
            })()
            """
        let json = try run(script).toString() ?? ""
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return (
            object["result"] as? String ?? "", object["sent"] as? [String] ?? [], object["paused"] as? Bool ?? false
        )
    }

    @Test("YouTube and Vimeo embeds get their own pause command, sent to their origin only")
    func embeds() throws {
        let sent = try pause().sent
        #expect(
            sent == [
                #"https://www.youtube.com {"event":"command","func":"pauseVideo","args":""}"#,
                #"https://player.vimeo.com {"method":"pause"}"#,
            ])
    }

    @Test("Media in the page and its same-origin frames is paused; other frames get nothing")
    func directMedia() throws {
        let outcome = try pause()
        #expect(outcome.paused)
        #expect(outcome.result == "2,2")
    }
}
