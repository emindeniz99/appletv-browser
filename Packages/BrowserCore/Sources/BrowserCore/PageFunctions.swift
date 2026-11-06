//
//  PageFunctions.swift
//  BrowserCore
//
//  JavaScript functions the app's page scripts are built from, kept here so tests can run them
//  in JavaScriptCore against stand-in elements. Each is the source of one function expression.
//

import Foundation

public enum PageFunctions {

    /// `function(element) -> bool`: whether a form field can take input. A field counts when
    /// it is enabled, writable and rendered: it has a layout box (`getClientRects`) and is not
    /// `visibility: hidden`. `offsetParent` is not used, because it is null for every
    /// `position: fixed` element, which is where sign-in dialogs usually sit.
    public static let isUsableField = """
        function(el) {
          if (!el || el.disabled || el.readOnly) { return false; }
          if (!el.getClientRects || el.getClientRects().length === 0) { return false; }
          var style = window.getComputedStyle ? window.getComputedStyle(el) : null;
          return !style || style.visibility !== 'hidden';
        }
        """

    /// `function(element) -> bool`: whether an element is drawn, so text in it can be seen. It
    /// has a layout box (`getClientRects`) and is not `visibility: hidden`. Like `isUsableField`
    /// it does not test `offsetParent`, which is null for `position: fixed` banners and dialogs
    /// whose text Find on Page must still reach.
    public static let isRendered = """
        function(el) {
          if (!el || !el.getClientRects || el.getClientRects().length === 0) { return false; }
          var style = window.getComputedStyle ? window.getComputedStyle(el) : null;
          return !style || style.visibility !== 'hidden';
        }
        """

    /// `function(field) -> string`: presses Enter in `field` the way a keyboard does. It sends
    /// keydown, keypress and keyup; if the page lets keydown and keypress through and the
    /// field is a single-line `<input>` in a form, the form is submitted (with its validation
    /// and submit event, through `requestSubmit`). Returns "submitted", or "sent" when only the
    /// key events went out: the page cancelled them, the field is multi-line, or it has no form
    /// (search boxes that listen for Enter themselves).
    public static let pressEnter = """
        function(field) {
          var init = {bubbles: true, cancelable: true, key: 'Enter', code: 'Enter', keyCode: 13, which: 13};
          var proceed = field.dispatchEvent(new KeyboardEvent('keydown', init));
          if (proceed) { proceed = field.dispatchEvent(new KeyboardEvent('keypress', init)); }
          field.dispatchEvent(new KeyboardEvent('keyup', init));
          var tag = (field.tagName || '').toLowerCase();
          if (!proceed || tag !== 'input' || !field.form) { return 'sent'; }
          if (field.form.requestSubmit) { field.form.requestSubmit(); } else { field.form.submit(); }
          return 'submitted';
        }
        """
}
