import CoreImage
import Foundation
import Testing

@testable import BrowserCore

/// Show QR Code must give a phone exactly the page on screen, in a code a camera can read from
/// across a room: one sharp pixel per module for the app to scale up.
@Suite struct PageQRCodeTests {

    @Test("A web page's address is the payload; the start page and other schemes have none")
    func payload() {
        let page = URL(string: "https://example.com/a?b=c#d")!
        #expect(PageQRCode.payload(for: page) == "https://example.com/a?b=c#d")
        #expect(PageQRCode.payload(for: nil) == nil)
        #expect(PageQRCode.payload(for: URL(string: "about:blank")) == nil)
        #expect(PageQRCode.payload(for: URL(string: "appletvbrowser://open?url=x")) == nil)
    }

    @Test("An address past what a QR code holds gets no code")
    func tooLong() {
        let fits = URL(string: "https://e.com/" + String(repeating: "a", count: PageQRCode.maxBytes - 14))!
        let tooLong = URL(string: "https://e.com/" + String(repeating: "a", count: PageQRCode.maxBytes - 13))!
        #expect(PageQRCode.payload(for: fits) != nil)
        #expect(PageQRCode.payload(for: tooLong) == nil)
    }

    @Test("The code reads back as the address, one pixel per module")
    func readsBack() throws {
        let address = "https://example.com/watch?v=42&t=1m"
        let image = try #require(PageQRCode.image(for: address))
        // Version 3 at level M holds this 35-byte address: 29 modules, plus the generator's quiet
        // zone of one module on each side, at one pixel each.
        #expect(image.width == 31)
        #expect(image.height == 31)

        let detector = try #require(
            CIDetector(
                ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        // The detector wants room around the code, as a camera would; give it a scaled copy.
        let scaled = CIImage(cgImage: image).samplingNearest().transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let features = detector.features(in: scaled).compactMap { $0 as? CIQRCodeFeature }
        #expect(features.first?.messageString == address)
    }
}
