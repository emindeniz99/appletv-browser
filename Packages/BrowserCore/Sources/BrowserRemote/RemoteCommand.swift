//
//  RemoteCommand.swift
//  BrowserRemote
//
//  What the phone can ask for, read from an opened message. Everything is checked here: numbers
//  must be finite and are clamped, text has a length limit, ids must be UUIDs. A message that is
//  not one of these is ignored.
//
//  The agent commands (`ui`, `press`, `key`) are read only when the server was started with agent
//  access (`-WBAgentAccess YES` with a test secret, docs/remote.md); otherwise they are unknown.
//

import Foundation

public enum RemoteCommand: Sendable, Equatable {
    /// Moves the pointer by (dx, dy) screen points.
    case move(dx: Double, dy: Double)
    /// Scrolls the page by (dx, dy) points.
    case scroll(dx: Double, dy: Double)
    case click
    /// The second click of a double click (the page gets `detail` 2).
    case doubleClick
    /// Opens `text` (an address, or words to search for) in the tab on screen or a new tab.
    case open(text: String, newTab: Bool)
    /// Fills the prompt on the TV with `text`, and submits it when `submit` is true.
    case type(text: String, submit: Bool)
    case selectTab(UUID)
    case closeTab(UUID)
    case newTab
    case openFavorite(UUID)
    case media(Media)
    /// Keeps the connection open; does nothing.
    case keepAlive
    /// A test agent's request (`AgentRequest`); only with agent access.
    case agent(AgentRequest)

    public enum Media: Sendable, Equatable {
        case toggle
        /// Seconds forward (or back, when negative).
        case skip(Double)
        /// Seconds from the start.
        case seek(Double)
    }

    public static let maxDelta = 500.0
    public static let maxText = 2_048
    public static let maxSkip = 600.0

    /// The message's command. Agent commands need `agentAccess`; without it they are unknown.
    public init?(_ message: [String: Any], agentAccess: Bool = false) {
        guard let kind = message["t"] as? String else { return nil }
        if AgentRequest.kinds.contains(kind) {
            guard agentAccess, let request = AgentRequest(message) else { return nil }
            self = .agent(request)
            return
        }
        switch kind {
        case "m", "s":
            guard let dx = Self.number(message["dx"]), let dy = Self.number(message["dy"]) else { return nil }
            let clamped = (Self.clamp(dx, Self.maxDelta), Self.clamp(dy, Self.maxDelta))
            self = kind == "m" ? .move(dx: clamped.0, dy: clamped.1) : .scroll(dx: clamped.0, dy: clamped.1)
        case "c": self = .click
        case "d": self = .doubleClick
        case "k": self = .keepAlive
        case "open":
            guard let text = Self.text(message["text"]), !text.isEmpty else { return nil }
            self = .open(text: text, newTab: message["newTab"] as? Bool ?? false)
        case "type":
            guard let text = Self.text(message["text"]) else { return nil }
            self = .type(text: text, submit: message["submit"] as? Bool ?? false)
        case "tab":
            switch message["op"] as? String {
            case "new": self = .newTab
            case "select":
                guard let id = Self.uuid(message["id"]) else { return nil }
                self = .selectTab(id)
            case "close":
                guard let id = Self.uuid(message["id"]) else { return nil }
                self = .closeTab(id)
            default: return nil
            }
        case "fav":
            guard let id = Self.uuid(message["id"]) else { return nil }
            self = .openFavorite(id)
        case "media":
            switch message["op"] as? String {
            case "toggle": self = .media(.toggle)
            case "skip":
                guard let seconds = Self.number(message["by"]) else { return nil }
                self = .media(.skip(Self.clamp(seconds, Self.maxSkip)))
            case "seek":
                guard let seconds = Self.number(message["to"]), seconds >= 0 else { return nil }
                self = .media(.seek(seconds))
            default: return nil
            }
        default:
            return nil
        }
    }

    /// Moves and scrolls arrive dozens of times a second; the server adds them up between hops to
    /// the main thread.
    public var isCoalescable: Bool {
        switch self {
        case .move, .scroll: true
        default: false
        }
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }

    private static func clamp(_ value: Double, _ limit: Double) -> Double { max(-limit, min(limit, value)) }

    static func text(_ value: Any?) -> String? {
        guard let text = value as? String, text.count <= maxText else { return nil }
        // Control characters other than tab have no business in a typed line.
        return String(text.unicodeScalars.filter { $0 == "\t" || !CharacterSet.controlCharacters.contains($0) })
    }

    private static func uuid(_ value: Any?) -> UUID? { (value as? String).flatMap(UUID.init(uuidString:)) }
}
