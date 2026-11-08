//
//  LocalAddresses.swift
//  BrowserRemote
//
//  The device's own IPv4 addresses: what the QR code points the phone at, and what the server
//  accepts in a request's Host header.
//

import Darwin
import Foundation

public enum LocalAddresses {
    public struct Address: Sendable, Equatable {
        public var interface: String
        public var address: String
    }

    /// Every IPv4 address of an interface that is up, loopback included.
    public static func ipv4() -> [Address] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return [] }
        defer { freeifaddrs(first) }
        var result: [Address] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard entry.ifa_flags & UInt32(IFF_UP) != 0, let socket = entry.ifa_addr,
                socket.pointee.sa_family == UInt8(AF_INET)
            else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard
                getnameinfo(
                    socket, socklen_t(socket.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                    == 0
            else { continue }
            let name = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            result.append(Address(interface: String(cString: entry.ifa_name), address: name))
        }
        return result
    }

    /// The address to show the phone: Ethernet or Wi-Fi (`en*`) first, then any other address
    /// that is not loopback or link-local.
    public static func preferred(from addresses: [Address]) -> String? {
        let usable = addresses.filter { !$0.address.hasPrefix("127.") && !$0.address.hasPrefix("169.254.") }
        return (usable.first { $0.interface.hasPrefix("en") } ?? usable.first)?.address
    }

    /// The device's Bonjour name with `.local`, from `gethostname`. Not `ProcessInfo.hostName`,
    /// which resolves the name and held the server's start back by 35 s in the simulator.
    public static var localName: String? {
        var buffer = [CChar](repeating: 0, count: 256)
        guard gethostname(&buffer, buffer.count) == 0 else { return nil }
        return bonjourName(String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    /// `raw` as a `.local` name: a name already ending in `.local` (or `.local.`) is kept, a bare
    /// one gets the suffix, and an empty name, `localhost` or any other domain gives nil.
    public static func bonjourName(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespaces)
        if name.hasSuffix(".") { name.removeLast() }
        let lower = name.lowercased()
        guard !lower.isEmpty, lower != "localhost", !lower.hasPrefix("localhost.") else { return nil }
        if lower.hasSuffix(".local") { return name }
        return name.contains(".") ? nil : name + ".local"
    }

    /// The names this device may carry: `gethostname`'s, and `ProcessInfo.hostName`'s. The second
    /// asks the resolver, so it can block for many seconds (35 s in the simulator): call this off
    /// the main thread and the server's queue. The TV's name may differ from the first.
    public static func candidateNames() -> [String] {
        var names: [String] = []
        for raw in [localName, ProcessInfo.processInfo.hostName] {
            if let raw, let name = bonjourName(raw), !names.contains(where: { $0.lowercased() == name.lowercased() }) {
                names.append(name)
            }
        }
        return names
    }

    /// Whether `name` resolves to one of `addresses` (IPv4), that is, whether a phone that looks it
    /// up reaches this device. Blocks while the resolver works; call it off the main thread.
    public static func resolves(_ name: String, to addresses: [String]) -> Bool {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var first: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(name, nil, &hints, &first) == 0, let first else { return false }
        defer { freeaddrinfo(first) }
        for pointer in sequence(first: first, next: { $0.pointee.ai_next }) {
            guard let socket = pointer.pointee.ai_addr else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard
                getnameinfo(
                    socket, socklen_t(socket.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                    == 0
            else { continue }
            if addresses.contains(String(cString: host)) { return true }
        }
        return false
    }
}
