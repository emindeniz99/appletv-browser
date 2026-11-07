//
//  PageQRCode.swift
//  BrowserCore
//
//  A QR code of the page on screen, so a phone's camera can open it. CoreImage makes the code
//  with one pixel per module; the app scales it up with nearest-neighbour sampling, so every
//  module stays a sharp square at any size.
//

import CoreGraphics
import CoreImage
import Foundation

public enum PageQRCode {
    /// The most bytes a QR code holds at correction level M (version 40, byte mode). A longer
    /// address gets no code.
    public static let maxBytes = 2_331

    /// The text to encode for the page at `url`: its address, for http(s) pages only (a phone
    /// cannot open the start page or a local scheme). Nil when there is nothing to show.
    public static func payload(for url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        let text = url.absoluteString
        return text.utf8.count <= maxBytes ? text : nil
    }

    /// The code for `text` at correction level M, one pixel per module (with the generator's
    /// own quiet zone), or nil when CoreImage cannot make it.
    public static func image(for text: String) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(output, from: output.extent)
    }
}
