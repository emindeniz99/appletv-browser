//
//  PrivateSession.swift
//  Browser
//
//  Private tabs' per-site choices (This Site, the menu's switches, the phone's Page tab), in
//  memory only (`PrivateSiteChoices` in BrowserCore). Nothing here is written to UserDefaults,
//  the store or the log. It ends with the last private tab (`TabManager`) or the app.
//

import BrowserCore
import Foundation

@MainActor
enum PrivateSession {
    static var choices = PrivateSiteChoices()
    /// Subtitle delays chosen in the native player for private tabs' videos.
    static var subtitleDelays = SubtitleDelay.Memory()
    /// Subtitle files sent from the phone for private tabs' videos.
    static var subtitleFiles = SubtitleFile.Memory()
    /// Where the PDF reader stood in each document private tabs opened.
    static var pdfPlaces = PDFPlaces()
    /// Reader's look and text size as private tabs changed it; nil until they do.
    static var readerAppearance: ReaderAppearance?

    /// The last private tab closed: its choices go with its cookies and storage.
    static func end() {
        choices.end()
        subtitleDelays = SubtitleDelay.Memory()
        subtitleFiles = SubtitleFile.Memory()
        pdfPlaces = PDFPlaces()
        readerAppearance = nil
        AdvancedBlocker.privateDisabled = DisabledAdvancedRules()
        AdvancedBlocker.privateDeclined = AdvancedRuleGuard.Declines()
        ThirdPartyBlocker.endPrivateSession()
        UserscriptHost.endPrivateSession()
        ExtensionHost.endPrivateSession()
    }
}
