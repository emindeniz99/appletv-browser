import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// The link menu (C5): a held Select over a link offers Open in New Tab and the rest. These hold the
/// rules for which link the hold is over and which rows the menu gets. The page functions run in
/// JavaScriptCore against stand-in elements that behave like the DOM in the ways the walk uses.
@Suite struct LinkActionsTests {
    /// A context with `node(tag, attributes, parent)`: an element whose `href` property is what
    /// WebKit would resolve it to (`resolved`), and `shadow(host)`: a shadow root under `host`.
    private func context() throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            function node(tag, attrs, parent, resolved) {
              var el = {nodeType: 1, localName: tag, tagName: tag.toUpperCase(), attrs: attrs || {},
                        parentElement: null, parentNode: parent || null, innerText: (attrs || {}).text || ''};
              if (parent && parent.nodeType === 1) { el.parentElement = parent; }
              el.hasAttribute = function(n) { return Object.prototype.hasOwnProperty.call(this.attrs, n); };
              el.getAttribute = function(n) { return this.hasAttribute(n) ? this.attrs[n] : null; };
              if (resolved !== undefined) { el.href = resolved; }
              return el;
            }
            function shadow(host) { return {nodeType: 11, host: host, parentNode: null}; }
            """)
        return context
    }

    /// The name of the element `linkAround` finds from the element the script's last line makes, or
    /// "none".
    private func linkFound(_ setup: String) throws -> String {
        let context = try context()
        let value = context.evaluateScript(
            """
            (function(){ \(setup)
              var a = (\(PageFunctions.linkAround))(start);
              return a ? a.attrs.id : 'none'; })()
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value?.toString() ?? "none"
    }

    @Test("The element inside a link finds the link, through any depth of wrappers")
    func walksUpToTheLink() throws {
        let found = try linkFound(
            """
            var a = node('a', {id: 'story', href: '/story'});
            var div = node('div', {}, a), span = node('span', {}, div), start = node('img', {}, span);
            """)
        #expect(found == "story")
    }

    @Test("A named anchor (an <a> without href) is not a link: the walk passes it for the link around it")
    func namedAnchorIsNotALink() throws {
        let found = try linkFound(
            """
            var outer = node('a', {id: 'outer', href: '/next'});
            var named = node('a', {id: 'named', name: 'top'}, outer), start = node('span', {}, named);
            """)
        #expect(found == "outer")
        #expect(try linkFound("var start = node('a', {id: 'named', name: 'top'});") == "none")
    }

    @Test("Text in a custom element's shadow root inside a link reaches the link through the host")
    func crossesShadowRoots() throws {
        // Without the host step the walk stops at the shadow root, and a card drawn by a web
        // component inside a link gets no menu.
        let found = try linkFound(
            """
            var a = node('a', {id: 'card', href: '/film'});
            var host = node('film-card', {}, a), root = shadow(host);
            var start = node('span', {}, root);
            """)
        #expect(found == "card")
    }

    @Test("An image map's area with an href is a link; a button is not, and nothing above it is")
    func areaAndNonLinks() throws {
        #expect(try linkFound("var start = node('area', {id: 'region', href: '/region'});") == "region")
        #expect(try linkFound("var start = node('button', {id: 'play'}, node('div', {}));") == "none")
    }

    @Test("An SVG link counts by its xlink:href too")
    func svgLink() throws {
        let found = try linkFound(
            """
            var a = node('a', {id: 'marker'});
            a.hasAttributeNS = function(ns, n) { return ns === 'http://www.w3.org/1999/xlink' && n === 'href'; };
            var start = node('path', {}, a);
            """)
        #expect(found == "marker")
    }

    @Test("The address is the href property WebKit resolved, not the attribute as the page wrote it")
    func addressIsWebKits() throws {
        let context = try context()
        let value = context.evaluateScript(
            """
            (function(){
              var a = node('a', {href: '../next?a=1'}, null, 'https://example.com/docs/next?a=1');
              return (\(PageFunctions.linkAddress))(a);
            })()
            """)
        #expect(value?.toString() == "https://example.com/docs/next?a=1")
    }

    @Test("Only an http or https link gets the menu: javascript:, mailto:, data: and blob: do not")
    func onlyWebLinks() {
        #expect(
            LinkActions.Link(json: #"{"u":"https://example.com/a","n":"A"}"#)?.url.absoluteString
                == "https://example.com/a")
        #expect(LinkActions.Link(json: #"{"u":"http://example.com/","n":""}"#) != nil)
        // A javascript: link runs the page's code; opened elsewhere it would do nothing, or worse.
        #expect(LinkActions.Link(json: #"{"u":"javascript:void(0)","n":"Menu"}"#) == nil)
        #expect(LinkActions.Link(json: #"{"u":"JavaScript:openMenu()","n":"Menu"}"#) == nil)
        #expect(LinkActions.Link(json: #"{"u":"mailto:someone@example.com","n":"Mail"}"#) == nil)
        #expect(LinkActions.Link(json: #"{"u":"data:text/html,hi","n":""}"#) == nil)
        #expect(LinkActions.Link(json: #"{"u":"blob:https://example.com/1234","n":""}"#) == nil)
        #expect(LinkActions.Link(json: "") == nil)
        #expect(LinkActions.Link(json: nil) == nil)
    }

    @Test("The link's name is one line of at most 80 characters")
    func nameIsOneShortLine() throws {
        let long = String(repeating: "word ", count: 40)
        let json = #"{"u":"https://example.com/","n":"  Two\n lines  "}"#
        #expect(LinkActions.Link(json: json)?.name == "Two lines")
        let link = try #require(LinkActions.Link(json: #"{"u":"https://example.com/","n":"\#(long)"}"#))
        #expect(link.name.count == LinkActions.maxName)
    }

    @Test("A normal tab offers both tabs; a private tab and Guest only a private one")
    func privateLinksStayPrivate() {
        let hold = HeldSelect.showPointer(.pointer)
        let normal = LinkActions.rows(isPrivate: false, isGuest: false, isBookmarked: false, isSaved: false, hold: hold)
        #expect(normal.prefix(2) == [.openInNewTab, .openInNewPrivateTab])
        // A normal tab from a private one would put the link in History.
        let fromPrivate = LinkActions.rows(
            isPrivate: true, isGuest: false, isBookmarked: false, isSaved: false, hold: hold)
        #expect(!fromPrivate.contains(.openInNewTab))
        #expect(fromPrivate.first == .openInNewPrivateTab)
        let guest = LinkActions.rows(isPrivate: true, isGuest: true, isBookmarked: false, isSaved: false, hold: hold)
        #expect(!guest.contains(.openInNewTab))
    }

    @Test("Add Bookmark is left out for Guest and for a link saved already, kept for a private tab")
    func addBookmark() {
        let hold = HeldSelect.grabElseSmartFocus
        #expect(
            !LinkActions.rows(isPrivate: true, isGuest: true, isBookmarked: false, isSaved: false, hold: hold).contains(
                .addBookmark))
        #expect(
            !LinkActions.rows(isPrivate: false, isGuest: false, isBookmarked: true, isSaved: false, hold: hold)
                .contains(.addBookmark))
        // Bookmarking from a private tab is the viewer's explicit choice (docs/privacy.md).
        #expect(
            LinkActions.rows(isPrivate: true, isGuest: false, isBookmarked: false, isSaved: false, hold: hold).contains(
                .addBookmark))
    }

    @Test("Save for Later follows Share's rule: after Add Bookmark, Remove when saved, a private tab too, never Guest")
    func saveForLater() {
        let hold = HeldSelect.grabElseSmartFocus
        let normal = LinkActions.rows(isPrivate: false, isGuest: false, isBookmarked: false, isSaved: false, hold: hold)
        #expect(normal.firstIndex(of: .saveForLater) == normal.firstIndex(of: .addBookmark).map { $0 + 1 })
        // Bookmarked already: no Add Bookmark, and Save for Later still follows the open rows.
        let bookmarked = LinkActions.rows(
            isPrivate: false, isGuest: false, isBookmarked: true, isSaved: false, hold: hold)
        #expect(bookmarked.prefix(3) == [.openInNewTab, .openInNewPrivateTab, .saveForLater])
        let saved = LinkActions.rows(isPrivate: false, isGuest: false, isBookmarked: false, isSaved: true, hold: hold)
        #expect(saved.contains(.removeFromSaveForLater))
        #expect(!saved.contains(.saveForLater))
        // Saving from a private tab is the viewer's explicit choice, as its Share's row is.
        #expect(
            LinkActions.rows(isPrivate: true, isGuest: false, isBookmarked: false, isSaved: false, hold: hold)
                .contains(.saveForLater))
        // Guest keeps no pages: Share dims the row, the sheet leaves it out.
        let guest = LinkActions.rows(isPrivate: true, isGuest: true, isBookmarked: false, isSaved: false, hold: hold)
        #expect(!guest.contains(.saveForLater))
        #expect(!guest.contains(.removeFromSaveForLater))
    }

    @Test("The menu is short: Send to Phone and QR Code are under one Share row, after Save for Later")
    func shareHoldsTheSendRows() {
        // The owner's order (2026-11-16): an action sheet of seven actions was too long, and the
        // HIG prefers short ones. Share opens the toolbar's Share menu for the link.
        let normal = LinkActions.rows(
            isPrivate: false, isGuest: false, isBookmarked: false, isSaved: false, hold: .showPointer(.pointer))
        let expected: [LinkActions.Row] = [
            .openInNewTab, .openInNewPrivateTab, .addBookmark, .saveForLater, .share, .usePointerMode(.pointer),
        ]
        #expect(normal == expected)
        // Guest cannot keep the link, but can still send it or show its code: Share stays.
        let guest = LinkActions.rows(
            isPrivate: true, isGuest: true, isBookmarked: false, isSaved: false, hold: .grabElseSmartFocus)
        #expect(guest == [.openInNewPrivateTab, .share, .usePointerMode(.smartFocus)])
    }

    @Test("The last row is what the hold does off a link, so the pointer stays one hold and one press away")
    func switchRowFollowsTheHold() {
        let fromFocus = LinkActions.rows(
            isPrivate: false, isGuest: false, isBookmarked: false, isSaved: false, hold: .showPointer(.clicksOnly))
        #expect(fromFocus.last == .usePointerMode(.clicksOnly))
        let fromPointer = LinkActions.rows(
            isPrivate: false, isGuest: false, isBookmarked: false, isSaved: false, hold: .grabElseSmartFocus)
        #expect(fromPointer.last == .usePointerMode(.smartFocus))
        // The row is built from the same rule the hold uses, so the two cannot drift apart.
        let hold = HeldSelect.action(
            mode: .smartFocus, isDragging: false, site: nil, profile: .smartFocus, voiceOver: false)
        #expect(LinkActions.switchTarget(of: hold) == .pointer)
    }

    @Test("Drag mode's hold and VoiceOver's open no menu")
    func noMenuWhenTheHoldDoesSomethingElse() {
        #expect(!LinkActions.looksForLink(.drop))
        #expect(!LinkActions.looksForLink(.nothing))
        #expect(LinkActions.looksForLink(.showPointer(.pointer)))
        #expect(LinkActions.looksForLink(.grabElseSmartFocus))
    }

    @Test("With the pointer, a move past the grab distance while held grabs; a thumb's drift does not")
    func pointerMoveTurnsTheHoldIntoAGrab() {
        // Hold and move: the carousel of linked cards is dragged, as before the link menu.
        #expect(LinkActions.holdBecomesGrab(.grabElseSmartFocus, dx: LinkActions.grabDistance, dy: 0))
        #expect(LinkActions.holdBecomesGrab(.grabElseSmartFocus, dx: -20, dy: 20))
        // Hold and let go without moving (a resting thumb drifts a few points): the link menu.
        #expect(!LinkActions.holdBecomesGrab(.grabElseSmartFocus, dx: 0, dy: 0))
        #expect(!LinkActions.holdBecomesGrab(.grabElseSmartFocus, dx: 10, dy: -12))
        // Small enough that a deliberate drag passes it at once.
        #expect(LinkActions.grabDistance <= 40)
    }

    @Test("Smart focus, Drag mode and VoiceOver never turn the hold into a grab")
    func onlyThePointerGrabs() {
        for hold in [HeldSelect.showPointer(.pointer), .showPointer(.clicksOnly), .drop, .nothing] {
            #expect(!LinkActions.holdBecomesGrab(hold, dx: 300, dy: 0))
        }
    }
}
