// Makes the trial's pictures: photo-like JPEGs (soft shapes and grain, so they neither compress to nothing
// nor repeat), each at 1920 x 1280 and at 480 and 960 wide for the grid's two choices.
//   xcrun swift pictures.swift <folder> <how many>
import CoreGraphics
import Foundation
import ImageIO

let folder = URL(filePath: CommandLine.arguments[1])
let count = Int(CommandLine.arguments[2])!
try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return (state ^ (state >> 29)) &* 0xbf58_476d_1ce4_e5b9
    }
}

func context(_ width: Int, _ height: Int) -> CGContext {
    CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
}
func write(_ image: CGImage, _ name: String) {
    let to = CGImageDestinationCreateWithURL(folder.appending(path: name) as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    CGImageDestinationFinalize(to)
}

for n in 0..<count {
    var random = Seeded(state: UInt64(n + 1) &* 977)
    let big = context(1920, 1280)
    for _ in 0..<400 {
        big.setFillColor(
            red: .random(in: 0...1, using: &random), green: .random(in: 0...1, using: &random),
            blue: .random(in: 0...1, using: &random), alpha: .random(in: 0.1...0.6, using: &random))
        let size = CGFloat.random(in: 10...500, using: &random)
        big.fillEllipse(
            in: CGRect(
                x: .random(in: -200...1920, using: &random), y: .random(in: -200...1280, using: &random), width: size,
                height: size * .random(in: 0.3...1.5, using: &random)))
    }
    let pixels = big.data!.assumingMemoryBound(to: UInt8.self)
    for i in 0..<(big.bytesPerRow * 1280) { pixels[i] = UInt8(clamping: Int(pixels[i]) + Int(random.next() % 17) - 8) }
    let image = big.makeImage()!
    write(image, "\(n)-1920.jpg")
    for width in [480, 960] {
        let small = context(width, width * 2 / 3)
        small.interpolationQuality = .high
        small.draw(image, in: CGRect(x: 0, y: 0, width: width, height: width * 2 / 3))
        write(small.makeImage()!, "\(n)-\(width).jpg")
    }
}
