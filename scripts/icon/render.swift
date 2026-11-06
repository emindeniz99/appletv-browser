// Draws the app icon layers with CoreGraphics; no dependencies beyond macOS.
// Usage: swift scripts/icon/render.swift <out.png> <width> <height> <layers> <opaque>
//   layers: comma list of back, middle, front
//   opaque: 1 drops the alpha channel (tvOS wants an opaque Back layer and Top Shelf image)
// The globe is the middle parallax layer and the pointer the front one.

import AppKit

let args = CommandLine.arguments
guard args.count == 6, let w = Double(args[2]), let h = Double(args[3]) else {
    FileHandle.standardError.write("usage: render.swift out.png width height layers opaque\n".data(using: .utf8)!)
    exit(2)
}
let out = URL(fileURLWithPath: args[1])
let layers = Set(args[4].split(separator: ",").map(String.init))
let opaque = args[5] == "1"

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Draw in top-left coordinates.
ctx.translateBy(x: 0, y: h)
ctx.scaleBy(x: 1, y: -1)

func rgb(_ hex: UInt32, _ a: Double = 1) -> CGColor {
    CGColor(srgbRed: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255, alpha: a)
}

// The globe sits in the middle of the canvas; Top Shelf images (wider than 5:3) keep it centred too.
let unit = min(w / 5, h / 3)          // 1 unit = 1/3 of the icon height at 5:3
let cx = w / 2, cy = h / 2
let r = unit * 1.02                   // globe radius, inside the focus-zoom safe area

if layers.contains("back") {
    let gradient = CGGradient(colorsSpace: space,
                              colors: [rgb(0x1E1B4B), rgb(0x1D4ED8), rgb(0x06B6D4)] as CFArray,
                              locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: w, y: h), options: [])
    let glow = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF, 0.18), rgb(0xFFFFFF, 0)] as CFArray,
                          locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                           endCenter: CGPoint(x: cx, y: cy), endRadius: r * 1.9, options: [])
}

if layers.contains("middle") {
    let line = r * 0.075
    let ring = CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r)
    ctx.setFillColor(rgb(0xFFFFFF, 0.10))
    ctx.fillEllipse(in: ring)
    ctx.saveGState()
    ctx.addEllipse(in: ring)
    ctx.clip()
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.78))
    ctx.setLineWidth(line * 0.8)
    // Meridians.
    ctx.strokeEllipse(in: CGRect(x: cx - r * 0.45, y: cy - r, width: r * 0.9, height: 2 * r))
    ctx.move(to: CGPoint(x: cx, y: cy - r)); ctx.addLine(to: CGPoint(x: cx, y: cy + r))
    // Equator and two parallels.
    for f in [-0.5, 0.0, 0.5] {
        let y = cy + r * f
        ctx.move(to: CGPoint(x: cx - r, y: y)); ctx.addLine(to: CGPoint(x: cx + r, y: y))
    }
    ctx.strokePath()
    ctx.restoreGState()
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.95))
    ctx.setLineWidth(line)
    ctx.strokeEllipse(in: ring.insetBy(dx: line / 2, dy: line / 2))
}

if layers.contains("front") {
    // A classic pointer whose tip rests on the globe's lower right.
    let s = r * 0.62
    let tip = CGPoint(x: cx + r * 0.30, y: cy + r * 0.12)
    let shape: [(Double, Double)] = [(0, 0), (0, 1.0), (0.26, 0.76), (0.43, 1.14), (0.6, 1.07),
                                     (0.43, 0.69), (0.76, 0.69)]
    let path = CGMutablePath()
    path.addLines(between: shape.map { CGPoint(x: tip.x + $0.0 * s, y: tip.y + $0.1 * s) })
    path.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: s * 0.05), blur: s * 0.12, color: rgb(0x0B1020, 0.55))
    ctx.addPath(path)
    ctx.setFillColor(rgb(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(s * 0.055)
    ctx.setStrokeColor(rgb(0x1E1B4B))
    ctx.strokePath()
}

var image = ctx.makeImage()!
if opaque {
    let flat = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                         space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    flat.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    image = flat.makeImage()!
}
let dest = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else { exit(1) }
