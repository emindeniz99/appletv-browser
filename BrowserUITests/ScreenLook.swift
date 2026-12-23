//
//  ScreenLook.swift
//  BrowserUITests
//
//  What only the pixels tell: WebKit's find overlay over a page has no element.
//

import UIKit

nonisolated enum ScreenLook {
    /// The brightest colour channel in `area`, in points of a 1920-point screen.
    static func brightest(in area: CGRect, of image: UIImage) -> UInt8 {
        guard let whole = image.cgImage else { return 0 }
        let scale = CGFloat(whole.width) / 1920
        let pixels = CGRect(
            x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)
        guard let part = whole.cropping(to: pixels) else { return 0 }
        var bytes = [UInt8](repeating: 0, count: part.width * part.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: part.width, height: part.height, bitsPerComponent: 8,
                bytesPerRow: part.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )?.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        }
        // The fourth byte of each pixel is no colour.
        return bytes.enumerated().lazy.filter { $0.offset % 4 != 3 }.map(\.element).max() ?? 0
    }
}
