//
//  LinkTargets.swift
//  BrowserCore
//
//  What one frame's `PageFunctions.linkTargets` answered, and how the answers of the main frame
//  and its frames from other origins become one list for `LinkNavigation`. The main frame's
//  script reaches its same-origin frames and shadow roots itself; a frame from another origin
//  answers for itself in its own client world, in its own viewport's pixels, and the main frame
//  reports where that frame's content box sits (`frames`), so its boxes can be mapped into the
//  top viewport.
//

import CoreGraphics
import Foundation

public struct LinkTargets: Equatable, Sendable {
    /// One reachable element, in the answering frame's viewport pixels.
    public struct Item: Equatable, Sendable {
        public var rect: CGRect
        /// Off screen, or on screen under a fixed or sticky bar: reachable once the page scrolls.
        public var isHidden: Bool
        /// "f" a field, "m" a player, "l" a link, "b" anything else that clicks.
        public var kind: String
        /// Not there before Select's last hover in its frame (`PageFunctions.linkHoverMarks`).
        public var appeared: Bool
        /// It has `autofocus`, or the page's focus: where the ring starts in a modal.
        public var isAutofocus: Bool
        /// It has the page's focus now (not only `autofocus`): where the ring goes after a click
        /// took the clicked element away (`LinkNavigation.focusTaken`).
        public var isFocused: Bool

        public init(
            rect: CGRect, isHidden: Bool = false, kind: String = "b", appeared: Bool = false, isAutofocus: Bool = false,
            isFocused: Bool = false
        ) {
            self.rect = rect
            self.isHidden = isHidden
            self.kind = kind
            self.appeared = appeared
            self.isAutofocus = isAutofocus
            self.isFocused = isFocused
        }

        /// A `<video>`, a box that holds one, or a play surface (`PageFunctions.linkTargets`).
        public var isPlayer: Bool { kind == "m" }
    }

    /// A frame from another origin inside the answering frame: its path (`PageFunctions.framePath`)
    /// and its content box, in the answering frame's viewport pixels.
    public struct Frame: Equatable, Sendable {
        public var path: String
        public var box: CGRect

        public init(path: String, box: CGRect) {
            self.path = path
            self.box = box
        }
    }

    /// The answering frame's viewport size and scroll position, in its CSS pixels.
    public var viewport: CGSize
    public var scroll: CGPoint
    public var items: [Item]
    /// The index of the element the ring is on, if it is still among `items`.
    public var current: Int?
    /// The index of the element Select's last hover in this frame was on, if it is among `items`.
    public var trigger: Int?
    public var frames: [Frame]
    /// Drawn surfaces on screen (canvases, images, players), in the answering frame's viewport
    /// pixels: where the Vision fallback may find text to reach (`VisionText.targets`).
    public var pictures: [CGRect]

    public init(
        viewport: CGSize, scroll: CGPoint = .zero, items: [Item], current: Int? = nil, trigger: Int? = nil,
        frames: [Frame] = [], pictures: [CGRect] = []
    ) {
        self.viewport = viewport
        self.scroll = scroll
        self.items = items
        self.current = current
        self.trigger = trigger
        self.frames = frames
        self.pictures = pictures
    }

    /// Parses `{vw, vh, sx, sy, items: [{l, t, r, b, o, k, a, af, fo}], cur, trig, frames: [{path, l, t, w, h}],
    /// pics: [{l, t, r, b}]}`.
    /// Nil for anything else, a `wrongFrame` answer included. Items of no size and frame paths
    /// that are not paths (`FrameClickTarget.isPath`) are dropped.
    public init?(json: String?) {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let width = Self.number(object["vw"]), let height = Self.number(object["vh"]),
            width > 0, height > 0, let rawItems = object["items"] as? [[String: Any]]
        else { return nil }
        viewport = CGSize(width: width, height: height)
        scroll = CGPoint(x: Self.number(object["sx"]) ?? 0, y: Self.number(object["sy"]) ?? 0)
        var items: [Item] = []
        var indexes: [Int: Int] = [:]
        for (index, raw) in rawItems.enumerated() {
            guard let rect = Self.rect(raw, right: "r", bottom: "b") else { continue }
            indexes[index] = items.count
            items.append(
                Item(
                    rect: rect, isHidden: Self.number(raw["o"]).map { $0 != 0 } ?? false,
                    kind: raw["k"] as? String ?? "b", appeared: Self.number(raw["a"]).map { $0 != 0 } ?? false,
                    isAutofocus: Self.number(raw["af"]).map { $0 != 0 } ?? false,
                    isFocused: Self.number(raw["fo"]).map { $0 != 0 } ?? false))
        }
        self.items = items
        current = Self.number(object["cur"]).flatMap { indexes[Int($0)] }
        trigger = Self.number(object["trig"]).flatMap { indexes[Int($0)] }
        frames = (object["frames"] as? [[String: Any]] ?? []).compactMap { raw in
            guard let path = raw["path"] as? String, FrameClickTarget.isPath(path),
                let left = Self.number(raw["l"]), let top = Self.number(raw["t"]),
                let width = Self.number(raw["w"]), let height = Self.number(raw["h"]), width > 0, height > 0
            else { return nil }
            return Frame(path: path, box: CGRect(x: left, y: top, width: width, height: height))
        }
        pictures = (object["pics"] as? [[String: Any]] ?? []).prefix(24).compactMap {
            Self.rect($0, right: "r", bottom: "b")
        }
    }

    /// `rect`, given in the viewport pixels of a frame whose viewport is `frameViewport` wide, in
    /// the pixels of the frame holding it, where its content box is `box`. The browser's page zoom
    /// can make the box larger than the frame's own pixels, so the frame's width over the box's
    /// is the scale, as for clicks (`PageFunctions.framePoint`).
    public static func map(_ rect: CGRect, fromFrameOf width: CGFloat, into box: CGRect) -> CGRect {
        let scale = width > 0 && box.width > 0 ? box.width / width : 1
        return CGRect(
            x: box.minX + rect.minX * scale, y: box.minY + rect.minY * scale,
            width: rect.width * scale, height: rect.height * scale)
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }

    private static func rect(_ raw: [String: Any], right: String, bottom: String) -> CGRect? {
        guard let left = number(raw["l"]), let top = number(raw["t"]), let r = number(raw[right]),
            let b = number(raw[bottom]), r > left, b > top
        else { return nil }
        return CGRect(x: left, y: top, width: r - left, height: b - top)
    }
}

/// What the page answered after the ring moved onto an element (`linkReveal`) or was checked
/// again (`linkRect`): the element's box in the answering frame's viewport pixels after any
/// scrolling inside the page, that frame's scroll position and width, and a short name for
/// VoiceOver.
public struct LinkReveal: Equatable, Sendable {
    public var rect: CGRect
    public var scroll: CGPoint
    public var viewportWidth: CGFloat
    public var name: String
    /// The element's corner as a share of its box's shorter side (`PageFunctions.linkCorner`),
    /// nil when the answer had none.
    public var cornerShare: CGFloat?
    /// The element is a player (`LinkTargets.Item.isPlayer`): with no name it reads "Video".
    public var isPlayer: Bool
    /// A modal is on screen and the element lies outside it (`PageFunctions.linkOutsideModal`).
    public var isOutsideModal: Bool

    public init(
        rect: CGRect, scroll: CGPoint = .zero, viewportWidth: CGFloat = 0, name: String = "",
        cornerShare: CGFloat? = nil, isPlayer: Bool = false, isOutsideModal: Bool = false
    ) {
        self.rect = rect
        self.scroll = scroll
        self.viewportWidth = viewportWidth
        self.name = name
        self.cornerShare = cornerShare
        self.isPlayer = isPlayer
        self.isOutsideModal = isOutsideModal
    }

    /// Parses `{l, t, r, b, sx, sy, vw, n, rr, m, out}`; nil for an empty answer (the element is gone).
    public init?(json: String?) {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let left = (object["l"] as? NSNumber)?.doubleValue, let top = (object["t"] as? NSNumber)?.doubleValue,
            let right = (object["r"] as? NSNumber)?.doubleValue, let bottom = (object["b"] as? NSNumber)?.doubleValue,
            right > left, bottom > top, [left, top, right, bottom].allSatisfy(\.isFinite)
        else { return nil }
        rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        scroll = CGPoint(
            x: (object["sx"] as? NSNumber)?.doubleValue ?? 0, y: (object["sy"] as? NSNumber)?.doubleValue ?? 0)
        viewportWidth = CGFloat((object["vw"] as? NSNumber)?.doubleValue ?? 0)
        name = String((object["n"] as? String ?? "").prefix(120))
        cornerShare = (object["rr"] as? NSNumber).map { CGFloat($0.doubleValue) }.flatMap {
            $0.isFinite && $0 >= 0 ? min($0, 0.5) : nil
        }
        isPlayer = (object["m"] as? NSNumber)?.boolValue ?? false
        isOutsideModal = (object["out"] as? NSNumber)?.boolValue ?? false
    }
}
