//
//  ActiveField.swift
//  BrowserCore
//
//  The page field Send Enter presses Enter in, and whether the toolbar offers it. The click
//  script remembers the field the user clicked (`window.__wbFocused`) with the address the page
//  had then (`window.__wbFocusedAt`). The record is good only while the field is in the document
//  and the page is still on that address: a single-page site that searched with the History API
//  kept the window and the search box, and the box went on winning the toolbar's offer over the
//  video playing on the next page (docs/bugs/2026-12-16-stale-field-hides-play-video.md).
//
//  It is not cleared on `blur`. WebKit sends `blur` to the focused element whenever the web view
//  loses focus, which it does each time the browser's own prompt for that field comes up; the
//  fill that follows (`PageFill`) needs the record. Whether the field still has the page's focus
//  is asked when the offer is read instead (`document.activeElement`, through shadow roots).
//

import Foundation

public enum ActiveField {

    /// Statements for the click script, with the clicked `field` in scope: remembers it and the
    /// page's address.
    public static let remember = "window.__wbFocused = field; window.__wbFocusedAt = location.href;"

    /// `function() -> {field, focused} | null`: the remembered field while the record holds,
    /// else the page's focused element, else the sign-in form's password field, whichever is
    /// first a text field (an `input`, a `textarea` or an editable element). `focused` is true
    /// when that field has the page's focus. A record that no longer holds is cleared.
    static let find = """
        function(){
          function isText(f) {
            if (!f || !f.isConnected || !f.tagName) { return false; }
            var tag = f.tagName.toLowerCase();
            return tag === 'input' || tag === 'textarea' || !!f.isContentEditable;
          }
          var focused = document.activeElement;
          while (focused && focused.shadowRoot && focused.shadowRoot.activeElement) {
            focused = focused.shadowRoot.activeElement;
          }
          var kept = window.__wbFocused;
          if (kept && (!kept.isConnected || window.__wbFocusedAt !== location.href)) {
            window.__wbFocused = null;
            window.__wbFocusedAt = null;
            kept = null;
          }
          var candidates = [kept, focused, window.__wbLogin && window.__wbLogin.pass];
          for (var i = 0; i < candidates.length; i++) {
            if (isText(candidates[i])) { return {field: candidates[i], focused: candidates[i] === focused}; }
          }
          return null;
        }
        """

    /// Presses Enter in that field. Returns "submitted", "sent", or "none" without a field.
    public static let sendEnter = """
        (function(){
          var found = (\(find))();
          return found ? (\(PageFunctions.pressEnter))(found.field) : 'none';
        })();
        """

    /// What the toolbar's offer is told (`OfferField`): "focused", "remembered", or "" for no
    /// field.
    public static let offer = """
        (function(){
          var found = (\(find))();
          return found ? (found.focused ? 'focused' : 'remembered') : '';
        })();
        """
}
