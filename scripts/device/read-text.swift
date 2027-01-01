// Prints the text in a picture as this Mac's Vision reads it, one line per line of text: column by
// column (lines that start within 1% of the width of each other), each from top to bottom, so a name
// that takes two lines stays together and the value beside it does not come between them. The first
// line is the picture's height in pixels.
// tv-check.mts reads a screenshot of the Apple TV with it: what is cut off on screen is cut off here,
// while the accessibility text has the whole label.
//
//   xcrun swift scripts/device/read-text.swift <image.png> <language, such as tr-TR>

import CoreImage
import Foundation
import Vision

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: read-text <image> <language>\n".utf8))
    exit(2)
}
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = [CommandLine.arguments[2]]
// The words as they are drawn, not as a dictionary would have them.
request.usesLanguageCorrection = false
guard let image = CIImage(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])) else { exit(1) }
// Vision can fail while it loads its model, which takes up to a minute when it was not used for a while
// (2027-01-01: an uncaught error there ended a check of the TV). Once more is enough then; a second
// failure is the answer, in words.
func read() throws { try VNImageRequestHandler(ciImage: image).perform([request]) }
do {
    do { try read() } catch { try read() }
} catch {
    FileHandle.standardError.write(Data("Vision could not read the picture: \(error.localizedDescription)\n".utf8))
    exit(1)
}
print(Int(image.extent.height))
let lines = (request.results ?? []).map { (box: $0.boundingBox, text: $0.topCandidates(1).first?.string ?? "") }
    .sorted { $0.box.minX < $1.box.minX }
var columns: [[(box: CGRect, text: String)]] = []
for line in lines {
    if let last = columns.last?.last, line.box.minX - last.box.minX < 0.01 {
        columns[columns.count - 1].append(line)
    } else {
        columns.append([line])
    }
}
for column in columns {
    for line in column.sorted(by: { $0.box.maxY > $1.box.maxY }) { print(line.text) }
}
