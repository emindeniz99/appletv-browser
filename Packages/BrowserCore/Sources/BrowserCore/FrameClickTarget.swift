//
//  FrameClickTarget.swift
//  BrowserCore
//
//  A click that landed on a frame from another origin. The click script cannot reach into such
//  a frame, so it answers with the frame's path in the frame tree (`PageFunctions.framePath`)
//  and the point within the frame's box; the browser then finds that frame (each subframe
//  reports its path when it loads) and runs the click script there. Players embedded from
//  another site (a JW Player on embed.example in films.example's page) got no
//  events at all before: the click went to the `<iframe>` element in the page.
//

import Foundation

public struct FrameClickTarget: Equatable, Sendable {
    /// Frames from another origin nested this deep are followed; a deeper one keeps the click.
    public static let maxDepth = 4

    /// The frame's path from the top: frame indexes joined with dots ("1", "1.0").
    public var path: String
    /// The point relative to the frame's content box, and that box's size, in the units of the
    /// document holding the frame (`PageFunctions.framePoint`).
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(path: String, x: Double, y: Double, width: Double, height: Double) {
        self.path = path
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// The target in a click script's answer (`{"kind": "frame", ...}`), or nil when the click
    /// was handled where it ran. A path must be dot-separated frame indexes, and the point must
    /// lie inside a box of positive size.
    public init?(clickResult json: String?) {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            object["kind"] as? String == "frame", let path = object["path"] as? String,
            Self.isPath(path),
            let x = (object["x"] as? NSNumber)?.doubleValue, let y = (object["y"] as? NSNumber)?.doubleValue,
            let width = (object["w"] as? NSNumber)?.doubleValue, let height = (object["h"] as? NSNumber)?.doubleValue,
            width > 0, height > 0, x >= 0, y >= 0, x <= width, y <= height
        else { return nil }
        self.init(path: path, x: x, y: y, width: width, height: height)
    }

    /// Whether a frame's click script answered that it is not the frame at the path it was given
    /// (the frame tree changed since that frame reported its path).
    public static func isWrongFrame(_ json: String?) -> Bool {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return object["kind"] as? String == "wrongFrame"
    }

    /// Whether `path` names a frame below the top: one or more non-negative integers joined with
    /// dots. It is pasted into the frame's script, so nothing else may pass.
    public static func isPath(_ path: String) -> Bool {
        let parts = path.split(separator: ".", omittingEmptySubsequences: false)
        return !parts.isEmpty && parts.count <= 16
            && parts.allSatisfy {
                !$0.isEmpty && $0.count <= 4 && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber)
            }
    }
}
