//
//  WebsiteLanguages.swift
//  Browser
//
//  The languages WebKit tells sites (Accept-Language, navigator.language) apart from the app's own
//  `AppleLanguages`, which picks the menus' language (docs/research/2026-11-16-language-settings.md).
//  WebKit hands every helper process it launches one list: its process-wide override when one is
//  set, else the app's `AppleLanguages`. `WKContextConfigurationSetOverrideLanguages` sets that
//  override. It is C SPI that ignores its configuration argument; WebKit's source calls it "only
//  (supposed to be) used for testing", and Playwright relies on it. A running network process
//  keeps the list it started with, so it is set once, before WebKit launches anything.
//

import BrowserCore
import Foundation

extension WebKitRuntime {
    /// Gives WebKit `languages` for every helper process it launches from now on. False when
    /// WebKit did not load or no longer exports the functions; sites then get the app's
    /// `AppleLanguages`.
    static func overrideLanguages(_ languages: [String]) -> Bool {
        typealias StringCreate = @convention(c) (UnsafePointer<CChar>) -> UnsafeRawPointer?
        typealias ArrayCreate = @convention(c) (UnsafePointer<UnsafeRawPointer?>?, Int) -> UnsafeRawPointer?
        typealias SetOverride = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?) -> Void
        guard report != nil else { return false }
        // RTLD_DEFAULT: WebKit is loaded into the process by now (`report`).
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
        guard let string = dlsym(everywhere, "WKStringCreateWithUTF8CString"),
            let array = dlsym(everywhere, "WKArrayCreate"),
            let set = dlsym(everywhere, "WKContextConfigurationSetOverrideLanguages")
        else {
            Diagnostics.log(
                .engine,
                "WKContextConfigurationSetOverrideLanguages is missing: Website Language is off, sites get the app's language"
            )
            return false
        }
        // The WebKit objects are kept for the run: WebKit copies the list, and a handful of bytes
        // once per launch is not worth a release through more SPI.
        let strings = languages.map { unsafeBitCast(string, to: StringCreate.self)($0) }
        let create = unsafeBitCast(array, to: ArrayCreate.self)
        let list = strings.withUnsafeBufferPointer { create($0.baseAddress, $0.count) }
        unsafeBitCast(set, to: SetOverride.self)(nil, list)
        return true
    }
}
