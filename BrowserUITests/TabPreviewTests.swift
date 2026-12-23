//
//  TabPreviewTests.swift
//  BrowserUITests
//
//  Each normal tab's latest picture is kept in the profile's Caches (`PageSnapshots.storePreview`,
//  docs/storage.md, Tab History), so All Tabs and the sidebar show it after a relaunch: before
//  2026-11-15 every picture was gone after each restart (owner). A profile with a PIN reads none
//  before its PIN is typed. In an extension of `ProfileTests`, for its profiles and helpers.
//
//  To tell a picture read from the file from one taken again, the test paints the saved file a
//  green no page here has after the app wrote it, and looks for that green on the card. The app
//  logs `Tab pictures: <n> read` when it reads them; the test clears the log before the launch it
//  checks.
//

import UIKit
import XCTest

extension ProfileTests {
    /// A tab left for another one keeps its picture across a kill and relaunch: its card in All
    /// Tabs shows the saved file at once, while the tab itself has not loaded.
    @MainActor
    func testTabPictureSurvivesARelaunch() throws {
        // A launch first: a fresh install has its data container only from its first launch, and
        // until then the test would find the one of the install before.
        launch(profile: Self.alpha).terminate()
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        let folder = Self.pictureFolder(in: container, profile: Self.alpha)
        try? FileManager.default.removeItem(at: folder)
        let first = launch(profile: Self.alpha, page: "/find")
        let file = try XCTUnwrap(waitForPicture(in: folder), "the tab wrote no picture to its profile's Caches")
        leaveForNewTab(first)
        first.terminate()

        try Self.paintGreen(file)
        clearLog(in: container)
        let app = launchRestoring(profile: Self.alpha)
        expectFocus(app, on: "start.first", "the restored new tab's start page", timeout: 10)
        XCTAssertTrue(waitForLog(in: container, containing: "Tab pictures: 1 read"), "the picture was not read")
        openAllTabs(app)
        XCTAssertTrue(otherCardIsGreen(app), "the card did not show the saved picture after the relaunch")
        app.terminate()
    }

    /// A profile with a PIN, launched past Lock After, reads no picture before its PIN: the log has
    /// no read and the screen shows none while the picker waits, and the PIN brings the card's
    /// picture. At launch the picker comes before the profile's browser; a profile opened behind
    /// the locked picker over its pages (after deleting the open profile, a restore) waits for the
    /// PIN the same way (`ProfileActions.unlock`). The PIN is removed again however the test ends.
    @MainActor
    func testLockedProfileShowsNoTabPictureBeforeItsPIN() throws {
        // A launch first: the first launch after an install deletes the Keychain items of profiles.
        launch(profile: Self.beta).terminate()
        addTeardownBlock { @MainActor in
            self.launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        let folder = Self.pictureFolder(in: container, profile: Self.beta)
        try? FileManager.default.removeItem(at: folder)
        let first = launch(profile: Self.beta, page: "/find", arguments: ["-WBProfilePIN", "1357"])
        let file = try XCTUnwrap(waitForPicture(in: folder), "the tab wrote no picture to its profile's Caches")
        leaveForNewTab(first)
        // To the background, as before tvOS ends an app, then ended.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        first.terminate()

        try Self.paintGreen(file)
        clearLog(in: container)
        // Past Lock After: the launch opens the profile behind its picker.
        Thread.sleep(forTimeInterval: 4)
        let app = launchRestoring(profile: nil, arguments: ["-WBProfileLockSeconds", "2"])
        expectFocus(app, on: "profiles.card.\(Self.beta)", "the locked picker on the profile's card", timeout: 10)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(logText(in: container).contains("Tab pictures:"), "pictures were read before the PIN")
        XCTAssertFalse(Self.hasGreen(XCUIScreen.main.screenshot().image), "a tab's picture shows behind the picker")

        XCUIRemote.shared.press(.select)
        typePIN(app, "1357")
        expectFocus(app, on: "start.first", "the restored new tab's start page after the PIN", timeout: 10)
        XCTAssertTrue(waitForLog(in: container, containing: "Tab pictures: 1 read"), "the PIN read no picture")
        openAllTabs(app)
        XCTAssertTrue(otherCardIsGreen(app), "the card did not show the saved picture after the PIN")
        app.terminate()
    }

    // MARK: Helpers

    /// Like `launch(profile:)`, with On Launch set to restore the tabs.
    @MainActor
    private func launchRestoring(profile: String?, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "YES"] + arguments
        if let profile { app.launchArguments += ["-WBProfile", profile] }
        app.launch()
        return app
    }

    /// Opens a new tab from the toolbar, so the page's tab is left (and not loaded at the next
    /// launch), and waits for the session to be saved.
    @MainActor
    private func leaveForNewTab(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        choose(app, "toolbar.newTab")
        expectFocus(app, on: "start.first", "the start page of a new tab")
        Thread.sleep(forTimeInterval: 3)
    }

    @MainActor
    private func openAllTabs(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        choose(app, "toolbar.allTabs")
        let cards = app.descendants(matching: .any).matching(identifier: "tabs.card")
        let deadline = Date().addingTimeInterval(5)
        while cards.count < 2, Date() < deadline { Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertEqual(cards.count, 2, "All Tabs does not show the two tabs")
        // The cards fade in.
        Thread.sleep(forTimeInterval: 1)
    }

    /// The middle of the picture on the card of the tab that is not current is the painted green.
    @MainActor
    private func otherCardIsGreen(_ app: XCUIApplication) -> Bool {
        let cards = app.descendants(matching: .any).matching(identifier: "tabs.card").allElementsBoundByIndex
        guard let card = cards.first(where: { !$0.isSelected }) else { return false }
        let screenshot = XCUIScreen.main.screenshot()
        let shot = screenshot.image
        let screen = app.frame
        guard screen.width > 0, let pixelWidth = shot.cgImage?.width else { return false }
        // The picture is the card's top 231 of 410 points: its middle is well above the title.
        let point = CGPoint(x: card.frame.midX, y: card.frame.minY + card.frame.width * 231 / 410 / 2)
        let scale = CGFloat(pixelWidth) / screen.width
        let seen = Self.color(of: shot, at: CGPoint(x: point.x * scale, y: point.y * scale))
        guard Self.isGreen(seen) else {
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = "All Tabs, the card's picture is \(seen) at \(point) in \(card.frame)"
            attachment.lifetime = .keepAlways
            add(attachment)
            return false
        }
        return true
    }

    /// Profile `profile`'s TabSnapshots folder in the app's data container.
    private static func pictureFolder(in container: URL, profile: String) -> URL {
        container.appending(path: "Library/Caches/Profiles/\(profile)/TabSnapshots")
    }

    /// Waits up to 60 s for a tab's picture (`<tab>.jpg`, a UUID alone, beside Tab History's
    /// `<tab>-<node>.jpg`) in `folder`. A first launch after an install loads the page only once
    /// its block lists are ready, some 30 s in the simulator.
    @MainActor
    private func waitForPicture(in folder: URL) -> URL? {
        let deadline = Date().addingTimeInterval(60)
        repeat {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            if let name = names.first(where: { $0.hasSuffix(".jpg") && UUID(uuidString: String($0.dropLast(4))) != nil }
            ) {
                return folder.appending(path: name)
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    /// Writes a 640 × 360 green JPEG over `file`, as the app would have written a picture.
    private static func paintGreen(_ file: URL) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 360), format: format).image { context in
            UIColor(red: 0, green: 1, blue: 0, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
        }
        try XCTUnwrap(image.jpegData(compressionQuality: 0.6)).write(to: file, options: .atomic)
    }

    private static func isGreen(_ rgb: (r: Int, g: Int, b: Int)) -> Bool {
        rgb.g > 230 && rgb.r < 40 && rgb.b < 40
    }

    /// Any of a grid of points, every 40 pixels, is the painted green.
    static func hasGreen(_ image: UIImage) -> Bool {
        guard let pixels = rgba(of: image) else { return false }
        for y in stride(from: 20, to: pixels.height, by: 40) {
            for x in stride(from: 20, to: pixels.width, by: 40) where isGreen(pixels.color(x, y)) {
                return true
            }
        }
        return false
    }

    /// The part of the screen that is a pure green, dimmed or not: a green page under the open sidebar
    /// is as dark as (0, 139, 0).
    static func greenShare(_ image: UIImage) -> Double {
        guard let pixels = rgba(of: image) else { return 0 }
        var green = 0
        var all = 0
        for y in stride(from: 20, to: pixels.height, by: 40) {
            for x in stride(from: 20, to: pixels.width, by: 40) {
                let color = pixels.color(x, y)
                all += 1
                if color.g > 90, color.r < 40, color.b < 40 { green += 1 }
            }
        }
        return Double(green) / Double(max(all, 1))
    }

    private static func color(of image: UIImage, at point: CGPoint) -> (r: Int, g: Int, b: Int) {
        guard let pixels = rgba(of: image) else { return (0, 0, 0) }
        return pixels.color(min(max(Int(point.x), 0), pixels.width - 1), min(max(Int(point.y), 0), pixels.height - 1))
    }

    private struct Pixels {
        var width: Int
        var height: Int
        var bytes: [UInt8]

        func color(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let at = (y * width + x) * 4
            return (Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
        }
    }

    /// The screenshot's pixels as RGBA, one byte each.
    private static func rgba(of image: UIImage) -> Pixels? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? Pixels(width: width, height: height, bytes: bytes) : nil
    }

    // MARK: The app's container and log

    private func appContainer() -> URL? {
        let bundle = (Bundle(for: Self.self).bundleIdentifier ?? "").replacingOccurrences(of: ".uitests", with: "")
        let applications = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let folders =
            (try? FileManager.default.contentsOfDirectory(at: applications, includingPropertiesForKeys: nil)) ?? []
        return folders.first { folder in
            let metadata = folder.appending(path: ".com.apple.mobile_container_manager.metadata.plist")
            let plist = NSDictionary(contentsOf: metadata)
            return plist?["MCMMetadataIdentifier"] as? String == bundle
        }
    }

    private func logFiles(in container: URL) -> [URL] {
        let folder = container.appending(path: "Library/Caches/Diagnostics")
        return [folder.appending(path: "wb.1.log"), folder.appending(path: "wb.log")]
    }

    private func clearLog(in container: URL) {
        for file in logFiles(in: container) { try? FileManager.default.removeItem(at: file) }
    }

    private func logText(in container: URL) -> String {
        logFiles(in: container).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
    }

    @MainActor
    private func waitForLog(in container: URL, containing text: String) -> Bool {
        let deadline = Date().addingTimeInterval(8)
        repeat {
            if logText(in: container).contains(text) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        print("WB-LOG-BEGIN\n\(logText(in: container))\nWB-LOG-END")
        return false
    }
}
