//
//  AppSession.swift
//  Browser
//
//  The URL session settings for requests the app makes itself, outside WebKit. Pages load in
//  WebKit's own data stores.
//

import Foundation

extension URLSessionConfiguration {
    /// For the app's own requests (search suggestions): memory only, and no cookies,
    /// cache or stored credentials, sent or kept.
    static var browserEphemeral: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return configuration
    }
}
