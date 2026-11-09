//
//  PageThumbnail.swift
//  Browser
//
//  Tab History's page pictures (owner, 2026-11-09): the tab's snapshot made small (320 × 180
//  pixels, JPEG, some 15 KB) and kept per node by `PageSnapshots` in the profile's storage, on
//  disk for a normal tab and in memory for a private one. Best effort: a page without one shows
//  its site's colour and letter instead.
//

import BrowserCore
import Observation
import UIKit

@Observable
final class PageThumbnail {
    static let shared = PageThumbnail()

    /// Counts the snapshots stored, so an open Tab History shows one that arrived after it opened
    /// (the phone's held Back opens it without the menu, which takes one first).
    private(set) var revision = 0

    /// Decoded pictures, so moving focus does not decode the same file again.
    @ObservationIgnored private let images = NSCache<NSString, UIImage>()

    static let size = CGSize(width: 320, height: 180)

    func didStore() {
        images.removeAllObjects()
        revision += 1
    }

    /// Node `node`'s picture in tab `tab`, or nil.
    func image(tab: UUID, node: Int) -> UIImage? {
        _ = revision
        let key = "\(tab.uuidString)-\(node)" as NSString
        if let image = images.object(forKey: key) { return image }
        guard let data = ProfileStorage.current.pageSnapshots.snapshot(tab: tab, node: node),
            let image = UIImage(data: data)
        else { return nil }
        images.setObject(image, forKey: key)
        return image
    }

    /// `image` filled into 320 × 180 from its top, as JPEG.
    static func jpeg(from image: UIImage) -> Data? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: CGPoint(x: (size.width - drawn.width) / 2, y: 0), size: drawn))
        }
        return picture.jpegData(compressionQuality: 0.6)
    }
}
