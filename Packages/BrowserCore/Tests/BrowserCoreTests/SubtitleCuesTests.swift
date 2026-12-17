import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// The native player shows a page video's subtitles from what WebKit already loaded whenever it
/// can (item 4b of the playback ideas): a `<track>` whose file the page made itself (a `blob:`
/// address) exists only inside the page, and before, the browser tried to fetch it and showed
/// "Subtitles could not be loaded". Reading the cues must not hold Play Video up on a heavy page,
/// so it stops after a time budget.
@Suite struct SubtitleCuesTests {
    /// Runs `PageTextTrack.collect` on a stub video. `tracks` is a JavaScript array of
    /// `{kind, label, id, mode, cues, element}` where `element` is `{src, readyState, default}` for a
    /// `<track>` element and missing for a track built in script. `tick` is how many milliseconds
    /// the stub clock moves on each read.
    private func collect(_ tracks: String, tick: Double = 0, budget: Int = PageTextTrack.cueBudget) throws
        -> [PageTextTrack]
    {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var specs = \(tracks), clock = 0;
            var textTracks = specs.map(function(s) {
              return {kind: s.kind || 'subtitles', label: s.label || '', language: '', id: s.id || '', mode: s.mode || 'hidden', cues: s.cues};
            });
            var elements = [];
            specs.forEach(function(s, i) {
              if (s.element) { var e = Object.assign({track: textTracks[i]}, s.element); elements.push(e); }
            });
            var v = {textTracks: textTracks, querySelectorAll: function() { return elements; }};
            var answer = JSON.stringify((\(PageTextTrack.collect))(v, function() { clock += \(tick); return clock; }, \(budget)));
            """)
        #expect(context.exception == nil, "collect threw: \(String(describing: context.exception))")
        let json = try #require(context.objectForKeyedSubscript("answer").toString())
        return try JSONDecoder().decode([PageTextTrack].self, from: Data(json.utf8))
    }

    private let twoCues =
        "[{startTime: 1, endTime: 6, text: 'Line one'}, {startTime: 7, endTime: 14, text: 'Line two'}]"

    @Test("A <track> whose blob: file WebKit loaded gives its cues: the browser cannot fetch a blob: address")
    func blobTrackGivesItsCues() throws {
        let tracks = try collect(
            "[{label: 'Blob', mode: 'showing', cues: \(twoCues), element: {src: 'blob:http://a.example/1', readyState: 2, default: true}}]"
        )
        let track = try #require(tracks.first)
        #expect(track.url == nil)
        #expect(track.inlineTimeline?.text(at: 2) == "Line one")
        #expect(track.showing && track.isDefault)
        let video = PageVideo(id: "1", src: "https://a.example/v.mp4", tracks: tracks)
        #expect(video.subtitleTracks.count == 1, "a blob: track with cues is offered in the player")
    }

    @Test("A track built in script gives its cues, as before")
    func scriptTrack() throws {
        let track = try #require(try collect("[{label: 'Script', cues: \(twoCues)}]").first)
        #expect(track.src == nil && track.inlineTimeline?.text(at: 8) == "Line two")
        #expect(!track.isFromMedia, "addTextTrack gives no id: the page built it")
    }

    @Test("A page track's line-break tag shows as two lines: WebKit hands over the cue's text as the file has it")
    func pageTrackLineBreak() throws {
        let cues = "[{startTime: 1, endTime: 6, text: '-Fine.<br>-Is it?'}, {startTime: 7, endTime: 9, text: 'A BR B'}]"
        let track = try #require(try collect("[{label: 'Script', cues: \(cues)}]").first)
        #expect(track.inlineTimeline?.text(at: 2) == "-Fine.\n-Is it?")
        #expect(track.inlineTimeline?.text(at: 8) == "A\nB")
    }

    @Test("A track WebKit built from the stream is marked: no <track> owns it and it has WebKit's numeric id")
    func mediaBuiltTrack() throws {
        // Measured in tvOS 27.2's simulator on /wk-fullscreen?src=hls (2026-12-14): the HLS subtitle
        // rendition shows as a `subtitles` track labelled English, language en, showing, with its cue
        // loaded, no element, `id` "0".
        let tracks = try collect(
            "[{id: '0', label: 'English', mode: 'showing', cues: \(twoCues)},"
                + " {id: '', label: 'Script', cues: \(twoCues)},"
                + " {id: 'en', label: 'Element', element: {src: 'https://a.example/en.vtt', readyState: 0}}]")
        #expect(tracks.map(\.isFromMedia) == [true, false, false], "a <track> with an id attribute is the page's")
        #expect(tracks[0].cues == nil, "its cues are not read: they would only spend the page tracks' budget")
    }

    @Test("A loaded http(s) file's cues are shown without fetching the file again; one not loaded is fetched")
    func loadedFileUsesItsCues() throws {
        let tracks = try collect(
            "[{cues: \(twoCues), element: {src: 'https://a.example/en.vtt', readyState: 2}},"
                + " {mode: 'disabled', cues: null, element: {src: 'https://a.example/de.vtt', readyState: 0}}]")
        #expect(tracks[0].inlineTimeline != nil, "the loaded file's cues are used")
        #expect(tracks[1].inlineTimeline == nil && tracks[1].url != nil, "the disabled track's file is fetched")
    }

    @Test("A <track> whose file is still loading gives no cues: a part of the file would look like all of it")
    func loadingFileGivesNoCues() throws {
        let track = try #require(
            try collect("[{cues: \(twoCues), element: {src: 'https://a.example/en.vtt', readyState: 1}}]").first)
        #expect(track.cues == nil && track.url != nil)
    }

    @Test("Reading stops at the time budget: the rest is left out and marked, so Play Video is not held up")
    func budgetStopsReading() throws {
        let many =
            "Array.from({length: 600}, function(_, i) { return {startTime: i, endTime: i + 0.5, text: 'c' + i}; })"
        // The clock is read once every 50 cues and moves 30 ms a read (a slow page): the budget
        // of 250 ms runs out within the first track.
        let tracks = try collect(
            "[{cues: \(many), element: {src: 'https://a.example/en.vtt', readyState: 2}}, {label: 'Script', cues: \(many)}]",
            tick: 30)
        #expect(tracks[0].cut && (tracks[0].cues?.count ?? 0) < 600)
        #expect(tracks[0].inlineTimeline == nil, "a cut track with a file is fetched whole instead")
        #expect(tracks[1].cut && tracks[1].cues == nil, "nothing more is read once the budget is spent")
        // With time to spare everything is read.
        let all = try collect("[{label: 'Script', cues: \(many)}]")
        #expect(all[0].cues?.count == 600 && !all[0].cut)
    }

    @Test("A track built in script that was cut keeps the cues read so far: there is no file to fetch")
    func cutScriptTrackKeepsWhatItHas() {
        let track = PageTextTrack(
            kind: "subtitles", cues: [SubtitleCue(start: 1, end: 2, text: "One")], cut: true)
        #expect(track.inlineTimeline?.text(at: 1.5) == "One")
    }
}
