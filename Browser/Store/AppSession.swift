//
//  AppSession.swift
//  Browser
//
//  The URL session settings for requests the app makes itself, outside WebKit. Pages load in
//  WebKit's own data stores.
//

import Foundation

extension URLSessionConfiguration {
    /// For the app's own requests (search suggestions, icons, block lists, the update check):
    /// memory only, and no cookies, cache or stored credentials, sent or kept. They carry the app's
    /// own agent (`AppInfo.userAgent`); a request for a page's media sets the page's on itself.
    static var browserEphemeral: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpAdditionalHeaders = ["User-Agent": AppInfo.userAgent]
        return configuration
    }
}
