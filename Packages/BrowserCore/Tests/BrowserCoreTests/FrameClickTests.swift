import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Players are often embedded from another site (films.example shows a JW Player from
/// embed.example). The click script cannot enter such a frame, so the click used to land on
/// the `<iframe>` element and the player never got an event. Now the script answers with the frame's
/// path and the point inside it, and the browser runs the click in that frame. A wrong path or point
/// clicks the wrong frame or the wrong spot.
@Suite struct FrameClickTests {
    // MARK: framePath

    /// Builds a frame tree of plain objects: each window has `top`, `parent`, `length` and indexes,
    /// as WindowProxy exposes them across origins.
    private let tree = """
        function win(parent) {
          var w = {length: 0};
          w.parent = parent || w;
          w.top = parent ? parent.top : w;
          if (parent) { parent[parent.length] = w; parent.length++; }
          return w;
        }
        var top = win(), a = win(top), b = win(top), b0 = win(b), b1 = win(b);
        """

    @Test("The top frame has an empty path and each frame lists its indexes from the top down")
    func paths() throws {
        let value = try runPointerScript(
            """
            (function(){
              \(tree)
              var path = \(PageFunctions.framePath);
              return [path(top), path(a), path(b), path(b0), path(b1)].join('|');
            })()
            """
        ).toString()
        #expect(value == "|0|1|1.0|1.1")
    }

    // MARK: framePoint

    /// A frame element in the top document at (100, 50), 640 by 360 in the page's units, with a
    /// 6-pixel border and 10 of padding; `zoom` is how much larger its box is than its layout size
    /// (the browser's page zoom).
    private func point(x: Double, y: Double, zoom: Double = 1) throws -> String {
        try runPointerScript(
            """
            (function(){
              \(tree)
              var z = \(zoom);
              top.getComputedStyle = function() {
                return {borderLeftWidth: '6px', borderTopWidth: '6px', borderRightWidth: '6px', borderBottomWidth: '6px',
                        paddingLeft: '10px', paddingTop: '10px', paddingRight: '10px', paddingBottom: '10px'};
              };
              var frame = {tagName: 'IFRAME', contentWindow: b, ownerDocument: {defaultView: top},
                           offsetWidth: 672, getBoundingClientRect: function() {
                             return {left: 100, top: 50, width: 672 * z, height: 392 * z};
                           }};
              var t = (\(PageFunctions.framePoint))(\(PageFunctions.framePath), frame, \(x), \(y));
              return t ? [t.path, t.x, t.y, t.w, t.h].join(',') : 'null';
            })()
            """
        ).toString()
    }

    @Test("A point inside the content box comes back relative to it, with the box's size")
    func insideContentBox() throws {
        // 100 + 16 = 116 is the content box's left edge, 50 + 16 = 66 its top.
        #expect(try point(x: 126, y: 86) == "1,10,20,640,360")
    }

    @Test("Under page zoom the border and padding scale with the box, so the point stays on target")
    func zoomedFrame() throws {
        // At 200% the content box starts at 100 + 32 and is 1280 wide.
        #expect(try point(x: 152, y: 112, zoom: 2) == "1,20,30,1280,720")
    }

    @Test("A point on the border or padding keeps the click on the frame element", arguments: [105.0, 115.0])
    func onBorder(x: Double) throws {
        #expect(try point(x: x, y: 100) == "null")
    }

    // MARK: The answer

    @Test("The click script's frame answer becomes a target")
    func parsesTarget() throws {
        let target = try #require(
            FrameClickTarget(clickResult: #"{"kind":"frame","path":"1.0","x":10,"y":20.5,"w":640,"h":360}"#))
        #expect(target == FrameClickTarget(path: "1.0", x: 10, y: 20.5, width: 640, height: 360))
    }

    @Test(
        "Anything else is not a target: other kinds, a path that is not frame indexes, a point outside the box",
        arguments: [
            #"{"kind":"click"}"#, #"{"kind":"frame","path":"1');alert(1);('","x":1,"y":1,"w":2,"h":2}"#,
            #"{"kind":"frame","path":"","x":1,"y":1,"w":2,"h":2}"#,
            #"{"kind":"frame","path":"-1","x":1,"y":1,"w":2,"h":2}"#,
            #"{"kind":"frame","path":"0","x":5,"y":1,"w":2,"h":2}"#,
            #"{"kind":"frame","path":"0","x":1,"y":1,"w":0,"h":2}"#, "not json",
        ])
    func rejects(json: String) {
        #expect(FrameClickTarget(clickResult: json) == nil)
    }

    @Test("A frame that is not at the path says so, and the browser tries the next one")
    func wrongFrame() {
        #expect(FrameClickTarget.isWrongFrame(#"{"kind":"wrongFrame"}"#))
        #expect(!FrameClickTarget.isWrongFrame(#"{"kind":"click"}"#))
        #expect(!FrameClickTarget.isWrongFrame(nil))
    }
}
