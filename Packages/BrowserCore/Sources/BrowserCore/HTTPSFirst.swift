//
//  HTTPSFirst.swift
//  BrowserCore
//
//  Which https upgrade WebKit applies to a main-frame navigation
//  (`WKWebpagePreferences.preferredHTTPSNavigationPolicy`, iOS and tvOS 18.2 API). Every http
//  navigation, a link and a redirect as much as a typed address, is tried over https first:
//  with fallback to http by default, and with an error under Settings > HTTPS-Only. Local hosts,
//  which rarely serve https, and a host the user chose to open over http once, load as asked.
//

import Foundation

public enum HTTPSFirst {
    /// `WKWebpagePreferencesUpgradeToHTTPSPolicy`, by its raw values in the header.
    public enum Policy: Int, Equatable, Sendable {
        /// Load the address as it is.
        case keepAsRequested = 0
        /// Try https; on failure load the http address.
        case automaticFallbackToHTTP = 1
        /// Try https; on failure the navigation fails (HTTPS-Only).
        case errorOnFailure = 3
    }

    /// The policy for a main-frame navigation to `url`. `httpsOnly` is the setting;
    /// `httpAllowedHost` the host the user opened over http once in this tab.
    public static func policy(for url: URL?, httpsOnly: Bool, httpAllowedHost: String?) -> Policy {
        guard let url, url.scheme?.lowercased() == "http", let host = url.host()?.lowercased(), !host.isEmpty
        else { return .keepAsRequested }
        if isLocal(host: host) { return .keepAsRequested }
        if let allowed = httpAllowedHost, allowed.lowercased() == host { return .keepAsRequested }
        return httpsOnly ? .errorOnFailure : .automaticFallbackToHTTP
    }

    /// Hosts on the local network or the device, which keep http as `URLResolver` does for typed
    /// ones: localhost, an IP address, a `.local` name, or a name without a dot (a LAN device).
    public static func isLocal(host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") { return true }
        if host.contains(":") { return true }  // IPv6
        if !host.contains(".") { return true }
        let parts = host.split(separator: ".")
        return parts.count == 4 && parts.allSatisfy { Int($0).map { (0...255).contains($0) } ?? false }
    }
}
