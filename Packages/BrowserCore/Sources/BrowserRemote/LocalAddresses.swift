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
        let name = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        guard !name.isEmpty, name.lowercased() != "localhost" else { return nil }
        return name.lowercased().hasSuffix(".local") ? name : name + ".local"
    }
}
