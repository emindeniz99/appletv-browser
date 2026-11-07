//
//  JavaScriptDialog.swift
//  BrowserCore
//
//  A page's `alert`, `confirm` and `prompt`. WebKit hands each one to the UI delegate with a
//  completion handler that must be called exactly once: a page waits on it, and WebKit raises
//  an exception for a handler dropped uncalled. `OnceReply` guarantees both, whether the user
//  answers, the dialog cannot be shown, or it goes away unanswered.
//

import Foundation

public enum JavaScriptDialog: Equatable, Sendable {
    case alert(message: String)
    case confirm(message: String)
    case prompt(message: String, defaultText: String?)

    public enum Answer: Equatable, Sendable {
        /// OK. A prompt's answer carries the text field's text.
        case accepted(text: String?)
        /// Cancel, or no answer: the dialog was not shown or went away.
        case dismissed
    }

    public var message: String {
        switch self {
        case .alert(let message), .confirm(let message), .prompt(let message, _): message
        }
    }

    /// What `confirm()` returns in the page.
    public static func confirmed(_ answer: Answer) -> Bool {
        if case .accepted = answer { return true }
        return false
    }

    /// What `prompt()` returns in the page: the text on OK (empty, never null, for an empty
    /// field), null on Cancel.
    public static func promptResult(_ answer: Answer) -> String? {
        if case .accepted(let text) = answer { return text ?? "" }
        return nil
    }

    /// The dialog's title: the host of the frame that opened it, so an ad in a frame cannot
    /// pass for the page. Nil for an origin without a host (a `data:` frame, a sandbox).
    public static func title(originHost: String?) -> String? {
        guard let originHost, !originHost.isEmpty else { return nil }
        return originHost
    }
}

/// Delivers one value to `handler`, exactly once. A second reply is ignored; a reply that is
/// released unanswered delivers `fallback`.
public final class OnceReply<Value> {
    private var handler: ((Value) -> Void)?
    private let fallback: Value

    public init(fallback: Value, handler: @escaping (Value) -> Void) {
        self.fallback = fallback
        self.handler = handler
    }

    public var isAnswered: Bool { handler == nil }

    public func reply(_ value: Value) {
        guard let handler else { return }
        self.handler = nil
        handler(value)
    }

    deinit {
        handler?(fallback)
    }
}
