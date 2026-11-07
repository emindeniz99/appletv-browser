//
//  PageFill.swift
//  BrowserCore
//
//  The scripts that write what the user typed in a prompt into the page. The click script
//  remembers the field (`window.__wbFocused`) or the sign-in form (`window.__wbLogin`) and
//  reports the page's `location.origin`; the prompt is titled with that origin. Each fill
//  carries it back and writes nothing unless the page is still on it, so a password typed for
//  one site never lands in a page from another, whatever the tab loaded meanwhile.
//

import Foundation

public enum PageFill {

    /// Writes `value` into the field the user last clicked and fires the events frameworks
    /// listen for; with `submit`, presses Enter there. Returns "1", or "0" when there is no
    /// field or the page is no longer on `origin`.
    public static func focusedValue(_ value: String, submit: Bool, origin: String) -> String {
        """
        (function(v, submit, origin){
          if (location.origin !== origin) { return '0'; }
          var f = window.__wbFocused;
          if (!f) { return '0'; }
          if (f.isContentEditable) { f.innerText = v; }
          else {
            var proto = f.tagName.toLowerCase() === 'textarea' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
            var setter = Object.getOwnPropertyDescriptor(proto, 'value');
            if (setter && setter.set) { setter.set.call(f, v); } else { f.value = v; }
          }
          f.dispatchEvent(new Event('input', {bubbles:true}));
          f.dispatchEvent(new Event('change', {bubbles:true}));
          if (submit) { (\(PageFunctions.pressEnter))(f); }
          return '1';
        })(\(JavaScript.stringLiteral(value)), \(submit ? "true" : "false"), \(JavaScript.stringLiteral(origin)));
        """
    }

    /// Fills the sign-in form the click found, then optionally submits it. Returns "1", or "0"
    /// when there is no form or the page is no longer on `origin`.
    public static func login(username: String?, password: String, submit: Bool, origin: String) -> String {
        """
        (function(u, p, submit, origin){
          if (location.origin !== origin) { return '0'; }
          var login = window.__wbLogin;
          if (!login) { return '0'; }
          function set(f, v) {
            var setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
            if (setter && setter.set) { setter.set.call(f, v); } else { f.value = v; }
            f.dispatchEvent(new Event('input', {bubbles:true}));
            f.dispatchEvent(new Event('change', {bubbles:true}));
          }
          if (login.user && u !== null) { set(login.user, u); }
          set(login.pass, p);
          if (submit) { (\(PageFunctions.pressEnter))(login.pass); }
          return '1';
        })(\(username.map(JavaScript.stringLiteral) ?? "null"), \(JavaScript.stringLiteral(password)), \(submit ? "true" : "false"), \(JavaScript.stringLiteral(origin)));
        """
    }
}
