//
//  ExtensionPorts.swift
//  BrowserCore
//
//  The open `runtime.connect` / `tabs.connect` ports of one extension. A port joins two ends: a
//  content script's frame, the background page or one of the extension's own pages (its popup or
//  options page). The app routes each port message to the other end, and only an end may post
//  into or close its port, so one frame cannot write into another's. When an end goes (its
//  document is replaced, its tab closes, the background stops, the panel closes) its ports close
//  and the other ends are told, as Chrome fires `onDisconnect`. Rules in docs/engine.md
//  (Extensions).
//

import Foundation

/// One end of an extension's message port.
public enum ExtensionEndpoint: Hashable, Sendable {
    /// A content script's frame: the tab's number and the frame's token (its `documentId`).
    case frame(tab: Int, document: String)
    /// The extension's background page.
    case background
    /// One of the extension's own pages shown by the browser (its popup or options page), by number.
    case page(Int)

    /// Whether this end lives in tab `tab`.
    public func isIn(tab: Int) -> Bool {
        if case .frame(let mine, _) = self { return mine == tab }
        return false
    }
}

public struct ExtensionPorts: Sendable {
    /// The most ports one extension may have open; a `connect` past it is refused, so a script
    /// that connects in a loop cannot grow the app's memory without end.
    public static let maxOpen = 500

    private struct Port: Sendable {
        var opener: ExtensionEndpoint
        var receiver: ExtensionEndpoint
    }

    private var ports: [String: Port] = [:]

    public init() {}

    public var count: Int { ports.count }

    /// Opens port `id` from `opener` to `receiver`. False when the id is taken, the id is not a
    /// short token, or the extension already has `maxOpen` ports.
    public mutating func open(_ id: String, from opener: ExtensionEndpoint, to receiver: ExtensionEndpoint) -> Bool {
        guard ports[id] == nil, ports.count < Self.maxOpen, !id.isEmpty, id.count <= 100, opener != receiver
        else { return false }
        ports[id] = Port(opener: opener, receiver: receiver)
        return true
    }

    /// The other end of port `id`, when `sender` is one of its ends; nil otherwise, so a message
    /// that names someone else's port goes nowhere.
    public func peer(of id: String, from sender: ExtensionEndpoint) -> ExtensionEndpoint? {
        guard let port = ports[id] else { return nil }
        if port.opener == sender { return port.receiver }
        if port.receiver == sender { return port.opener }
        return nil
    }

    /// `sender` closes port `id`: the other end to tell, or nil when it was not `sender`'s port.
    public mutating func close(_ id: String, from sender: ExtensionEndpoint) -> ExtensionEndpoint? {
        guard let other = peer(of: id, from: sender) else { return nil }
        ports[id] = nil
        return other
    }

    /// Closes every port with an end that `isGone` says has gone. Returns each closed port with the
    /// end still there to tell; a port whose two ends both went tells nobody.
    public mutating func remove(where isGone: (ExtensionEndpoint) -> Bool) -> [(
        port: String, notify: ExtensionEndpoint
    )] {
        var notices: [(port: String, notify: ExtensionEndpoint)] = []
        for (id, port) in ports.sorted(by: { $0.key < $1.key }) {
            let openerGone = isGone(port.opener)
            let receiverGone = isGone(port.receiver)
            guard openerGone || receiverGone else { continue }
            ports[id] = nil
            if !openerGone { notices.append((id, port.opener)) }
            if !receiverGone { notices.append((id, port.receiver)) }
        }
        return notices
    }

    /// Whether any open port has `endpoint` as an end.
    public func hasPorts(at endpoint: ExtensionEndpoint) -> Bool {
        ports.values.contains { $0.opener == endpoint || $0.receiver == endpoint }
    }
}
