//
//  HTTPErrorPage.swift
//  BrowserCore
//
//  A main-frame answer with an HTTP error status (400 or more) whose page shows nothing gets the
//  error screen (`PageFailure.Reason.httpError`) in place of a blank tab. A site's own error page,
//  anything that shows (text, an image, a video, a canvas, a frame, a form field), stays as it is.
//  This decides from the answer and from what the page showed at each look; the app runs the
//  look (`contentCheck`) in WebKit's client world, never the page's.
//
//  The idea comes from mrowser (MIT, https://github.com/m-salehi-v/mrowser), commits 879ddb7,
//  5ea3c69 and 8fb7c84: an empty-page check after load, two looks a second apart, and a body
//  declared empty by `Content-Length: 0` decided without looking. Adapted, not copied: the
//  look here also asks that an element has a box, and counts a CSS background image
//  (docs/engine.md, The error screen, compares the ways to tell).
//

import Foundation

public struct HTTPErrorPage: Equatable, Sendable {
    /// The status the server answered with, 400 or more.
    public let status: Int
    /// The answer said its body is empty (`Content-Length: 0`), so the page cannot show anything
    /// of its own and nothing needs to look.
    public let declaredEmpty: Bool

    /// The error answer of a main-frame load, or nil when there is nothing to decide: no HTTP
    /// status, a status under 400, or a subframe's answer. `expectedLength` is
    /// `URLResponse.expectedContentLength`: -1 when the server gave no length, as a chunked or
    /// compressed answer may.
    public init?(status: Int?, expectedLength: Int64, isMainFrame: Bool) {
        guard isMainFrame, let status, status >= 400 else { return nil }
        self.status = status
        self.declaredEmpty = expectedLength == 0
    }

    /// What one look at the page found (`contentCheck`'s answer).
    public enum Look: String, Sendable {
        case shows
        case empty

        /// The script's answer; anything else (no client world, a page that went away, an error)
        /// is no answer, and no answer never covers a page.
        public init?(answer: String?) {
            guard let answer, let look = Look(rawValue: answer) else { return nil }
            self = look
        }
    }

    /// The waits before each look, the first from the load's end. A page that fills its body by
    /// script just after load (a few hundred milliseconds) shows by the first look; an app shell
    /// still empty at the first may fill by the second. The screen comes only when every look
    /// found the page empty.
    public static let looks: [Duration] = [.seconds(1), .seconds(1)]

    public enum Step: Equatable, Sendable {
        /// Look at the page after this wait.
        case look(after: Duration)
        /// The page shows nothing: the error screen covers it.
        case showScreen
        /// The page shows something, or the look got no answer: leave it.
        case leave
    }

    /// What to do once `looksDone` looks have been made, the last of which found `last` (nil for
    /// none yet, or no answer).
    public func next(looksDone: Int, last: Look?) -> Step {
        if looksDone == 0 { return declaredEmpty ? .showScreen : .look(after: Self.looks[0]) }
        guard last == .empty else { return .leave }
        return looksDone < Self.looks.count ? .look(after: Self.looks[looksDone]) : .showScreen
    }

    /// Answers `shows` when the main frame's document draws anything a person could see, else
    /// `empty`. Run in WebKit's client world: it shares the page's DOM but none of its
    /// JavaScript, so the page cannot change what it calls, and it leaves nothing in the page.
    ///
    /// - Rendered text: the body's `innerText`, which leaves out what CSS hides.
    /// - An element that shows without text and has a box: an image, picture, SVG, video, audio
    ///   with controls, canvas (drawn or not), frame, embed, object, form field or button.
    /// - An element with a box and a CSS background image.
    /// - A document that is not HTML (an SVG or XML document): it shows itself.
    ///
    /// It fails toward `shows`: an error, or a page with more elements than it reads, is left
    /// alone, so a page is never covered by mistake.
    public static let contentCheck = #"""
        (function(){
          try {
            var root = document.documentElement;
            if (!root) { return 'empty'; }
            if (root.namespaceURI !== 'http://www.w3.org/1999/xhtml') { return 'shows'; }
            var body = document.body || root;
            if (/\S/.test(body.innerText || '')) { return 'shows'; }
            var drawn = 'img,picture,svg,video,audio,canvas,iframe,frame,embed,object,input,textarea,select,button';
            var all = body.getElementsByTagName('*');
            if (all.length > 3000) { return 'shows'; }
            for (var i = 0; i < all.length; i++) {
              var el = all[i];
              var box = el.getBoundingClientRect();
              if (box.width <= 0 || box.height <= 0) { continue; }
              if (el.matches(drawn)) { return 'shows'; }
              var style = getComputedStyle(el);
              if (style.backgroundImage && style.backgroundImage !== 'none') { return 'shows'; }
            }
            var own = getComputedStyle(body).backgroundImage;
            return own && own !== 'none' ? 'shows' : 'empty';
          } catch (err) {
            return 'shows';
          }
        })()
        """#
}
