// Prints the text of every QR code in an image, one per line, so a test can read the code on the
// TV's screen from a simulator screenshot as a phone's camera would (scripts/remote/e2e-secure.mts).
//
//   swiftc -O -o <dir>/qr-read scripts/remote/qr-read.swift
//   <dir>/qr-read <image.png>

import CoreImage
import Foundation

guard CommandLine.arguments.count > 1,
    let image = CIImage(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
else {
    FileHandle.standardError.write(Data("usage: qr-read <image>\n".utf8))
    exit(2)
}
let detector = CIDetector(
    ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
for feature in detector?.features(in: image) ?? [] {
    if let text = (feature as? CIQRCodeFeature)?.messageString { print(text) }
}
