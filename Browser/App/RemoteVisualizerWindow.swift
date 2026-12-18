//
//  RemoteVisualizerWindow.swift
//  Browser
//
//  Settings > Advanced > Show Remote Presses (C52): a see-through Siri Remote in the screen's
//  bottom corner that lights up each press, for screen recordings and demos (`RemoteVisualizer`
//  in BrowserCore says what lights and for how long). Off by default.
//
//  It never takes a press or focus:
//  - two observers on each window that is key, as `PressLog` and Tap to Click have: they never
//    recognize, prevent or are prevented, so no view or recognizer loses a press or a touch. A
//    press goes to the key window only, so each press is seen once; a window that becomes key
//    later (WebKit's page full screen) gets its own pair;
//  - the drawing is a window of its own, above the app's, that cannot become key and takes no
//    touches, as the privacy cover is shown. Being a window apart keeps it out of everything the
//    app draws of a page: the tab's snapshot, Tab History's pictures and the privacy cover's
//    check all read the browser's window or the web view, never this one. The system's screen
//    recording and screenshots see it, which is what it is for.
//
//  The remote is drawn here, with plain paths: an outline of the second-generation Siri Remote's
//  layout, no Apple artwork or symbol of the remote.
//

import BrowserCore
import UIKit

@MainActor
enum RemoteVisualizerWindow {
    private static var model = RemoteVisualizer()
    private static var window: VisualizerWindow?
    private static weak var scene: UIWindowScene?
    /// Windows that already have the observers.
    private static var watched: [ObjectIdentifier: Weak] = [:]
    private static var keyWindows: NotificationObservation?
    private static var redraw: Task<Void, Never>?

    private struct Weak {
        weak var window: UIWindow?
    }

    /// Watches the app's window, and every window that becomes key from now on. Once per launch;
    /// the observers cost nothing while the setting is off.
    static func start(in appWindow: UIWindow) {
        guard keyWindows == nil else { return }
        scene = appWindow.windowScene
        watch(appWindow)
        // The scene's key window, not the note's object: a window is not Sendable.
        keyWindows = NotificationObservation(UIWindow.didBecomeKeyNotification) { _ in
            MainActor.assumeIsolated { watch(scene?.keyWindow) }
        }
        refresh()
    }

    /// Shows or hides the drawing as the open profile's setting says: after it changes, and after
    /// a profile opens.
    static func refresh() {
        let isOn = BrowserSettings.shared.showRemotePresses
        if isOn, window == nil, let scene {
            let made = VisualizerWindow(windowScene: scene)
            // Shown, never made key: the app's window keeps focus and the remote's presses.
            made.isHidden = false
            window = made
        } else if !isOn, let shown = window {
            shown.isHidden = true
            window = nil
            model = RemoteVisualizer()
        }
        window?.show(model, at: CACurrentMediaTime())
    }

    private static func watch(_ candidate: UIWindow?) {
        guard let candidate, !(candidate is VisualizerWindow) else { return }
        watched = watched.filter { $0.value.window != nil }
        let id = ObjectIdentifier(candidate)
        guard watched[id] == nil else { return }
        watched[id] = Weak(window: candidate)
        candidate.addGestureRecognizer(PressWatcher())
        candidate.addGestureRecognizer(TouchWatcher())
    }

    // MARK: Feeding the model

    fileprivate static func pressBegan(id: Int, type: Int, at time: TimeInterval) {
        guard isOn else { return }
        model.pressBegan(id: id, pressType: type, at: time)
        changed()
    }

    fileprivate static func pressEnded(id: Int, at time: TimeInterval) {
        guard isOn else { return }
        model.pressEnded(id: id, at: time)
        changed()
    }

    fileprivate static func touchBegan() {
        guard isOn else { return }
        model.touchBegan()
        changed()
    }

    fileprivate static func touchMoved(dx: Double, dy: Double) {
        guard isOn else { return }
        model.touchMoved(dx: dx, dy: dy)
        changed()
    }

    fileprivate static func touchEnded() {
        guard isOn else { return }
        model.touchEnded()
        changed()
    }

    private static var isOn: Bool {
        let on = BrowserSettings.shared.showRemotePresses
        if on != (window != nil) { refresh() }
        return on
    }

    /// Draws the model now, and again when a hold starts or a glow ends by itself.
    private static func changed() {
        let now = CACurrentMediaTime()
        window?.show(model, at: now)
        redraw?.cancel()
        guard let next = model.nextChange(after: now) else { return }
        redraw = Task {
            try? await Task.sleep(for: .seconds(next - now + 0.01))
            guard !Task.isCancelled else { return }
            changed()
        }
    }
}

// MARK: The window

/// Above the app's windows, never key, no touches.
private final class VisualizerWindow: UIWindow {
    private let drawing = RemoteDrawing()

    override init(windowScene: UIWindowScene) {
        super.init(windowScene: windowScene)
        windowLevel = UIWindow.Level(UIWindow.Level.alert.rawValue + 1)
        isUserInteractionEnabled = false
        backgroundColor = nil
        let content = UIViewController()
        content.view.isUserInteractionEnabled = false
        content.view.backgroundColor = nil
        content.view.addSubview(drawing)
        drawing.translatesAutoresizingMaskIntoConstraints = false
        let safe = content.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            drawing.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            drawing.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            drawing.widthAnchor.constraint(equalToConstant: RemoteDrawing.size.width),
            drawing.heightAnchor.constraint(equalToConstant: RemoteDrawing.size.height),
        ])
        rootViewController = content
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var canBecomeKey: Bool { false }

    func show(_ model: RemoteVisualizer, at time: TimeInterval) {
        drawing.lights = model.lights(at: time)
        drawing.touch = model.touch.map { CGPoint(x: $0.x, y: $0.y) }
        drawing.accessibilityValue = model.lastPress
    }
}

/// The remote, drawn: the clickpad's ring split into four directions around Select, then Back and
/// TV, Play/Pause and the volume rocker, mute; the power button at the top and Siri on the side.
private final class RemoteDrawing: UIView {
    static let size = CGSize(width: 120, height: 340)

    var lights: [RemoteButton: RemoteVisualizer.Light] = [:] {
        didSet { if lights != oldValue { setNeedsDisplay() } }
    }
    /// The clickpad's touch, (0, 0) its middle and 1 its edge.
    var touch: CGPoint? {
        didSet { if touch != oldValue { setNeedsDisplay() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = nil
        isUserInteractionEnabled = false
        contentMode = .redraw
        // For UI tests: the value is the last press ("select", "down held").
        isAccessibilityElement = true
        accessibilityIdentifier = "remoteVisualizer"
        accessibilityLabel = String(
            localized: "Remote Presses",
            comment: "Accessibility name of the drawn Siri Remote that Show Remote Presses puts in the corner")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // The same over a light page and a dark one: a dark see-through body, a white outline.
    private var ink: UIColor { ColorToken.primary[.dark].uiColor }
    private var body: UIColor { ColorToken.scrimModal[.dark].uiColor }
    private var accent: UIColor { BrowserSettings.shared.accentTheme.color(in: .dark).uiColor }

    override func draw(_ rect: CGRect) {
        let w = bounds.width
        let h = bounds.height
        let line = max(2, w / 60)

        // The body.
        let shell = UIBezierPath(roundedRect: bounds.insetBy(dx: line, dy: line), cornerRadius: w * 0.42)
        body.setFill()
        shell.fill()
        ink.withAlphaComponent(0.7).setStroke()
        shell.lineWidth = line
        shell.stroke()

        // Power, top right; Siri, a pill on the right side.
        button(.power, circle(CGPoint(x: w * 0.72, y: h * 0.07), w * 0.06), line: line)
        let siri = UIBezierPath(
            roundedRect: CGRect(x: w - line * 2.5, y: h * 0.16, width: line * 1.5, height: h * 0.07),
            cornerRadius: line)
        button(.siri, siri, line: line)

        // The clickpad: four arcs of the ring, Select in the middle.
        let pad = CGPoint(x: w / 2, y: h * 0.27)
        let outer = w * 0.38
        let inner = w * 0.17
        let directions: [(RemoteButton, CGFloat)] = [(.right, 0), (.down, .pi / 2), (.left, .pi), (.up, -.pi / 2)]
        for (direction, middle) in directions {
            let arc = UIBezierPath(
                arcCenter: pad, radius: outer, startAngle: middle - .pi / 4, endAngle: middle + .pi / 4,
                clockwise: true)
            arc.addArc(
                withCenter: pad, radius: inner + line, startAngle: middle + .pi / 4, endAngle: middle - .pi / 4,
                clockwise: false)
            arc.close()
            button(direction, arc, line: line, outlined: false)
        }
        ink.withAlphaComponent(0.7).setStroke()
        let ring = circle(pad, outer)
        ring.lineWidth = line
        ring.stroke()
        button(.select, circle(pad, inner), line: line)
        if let touch {
            let dot = circle(CGPoint(x: pad.x + touch.x * outer * 0.85, y: pad.y + touch.y * outer * 0.85), w * 0.07)
            accent.setFill()
            dot.fill()
            ink.setStroke()
            dot.lineWidth = line
            dot.stroke()
        }

        // Back and TV; Play/Pause and mute under them; the volume rocker on the right.
        let left = w * 0.3
        let right = w * 0.7
        let radius = w * 0.13
        let rows = [h * 0.56, h * 0.70, h * 0.84]
        button(.menu, circle(CGPoint(x: left, y: rows[0]), radius), line: line) { center in
            let chevron = UIBezierPath()
            chevron.move(to: CGPoint(x: center.x + radius * 0.2, y: center.y - radius * 0.4))
            chevron.addLine(to: CGPoint(x: center.x - radius * 0.25, y: center.y))
            chevron.addLine(to: CGPoint(x: center.x + radius * 0.2, y: center.y + radius * 0.4))
            return chevron
        }
        button(.tv, circle(CGPoint(x: right, y: rows[0]), radius), line: line) { center in
            UIBezierPath(
                roundedRect: CGRect(
                    x: center.x - radius * 0.45, y: center.y - radius * 0.3, width: radius * 0.9, height: radius * 0.6),
                cornerRadius: radius * 0.1)
        }
        button(.playPause, circle(CGPoint(x: left, y: rows[1]), radius), line: line) { center in
            let glyph = UIBezierPath()
            glyph.move(to: CGPoint(x: center.x - radius * 0.45, y: center.y - radius * 0.35))
            glyph.addLine(to: CGPoint(x: center.x - radius * 0.05, y: center.y))
            glyph.addLine(to: CGPoint(x: center.x - radius * 0.45, y: center.y + radius * 0.35))
            glyph.close()
            for x in [0.15, 0.4] {
                glyph.move(to: CGPoint(x: center.x + radius * x, y: center.y - radius * 0.35))
                glyph.addLine(to: CGPoint(x: center.x + radius * x, y: center.y + radius * 0.35))
            }
            return glyph
        }
        button(.mute, circle(CGPoint(x: left, y: rows[2]), radius), line: line) { center in
            let glyph = UIBezierPath()
            glyph.move(to: CGPoint(x: center.x - radius * 0.45, y: center.y - radius * 0.15))
            glyph.addLine(to: CGPoint(x: center.x - radius * 0.2, y: center.y - radius * 0.15))
            glyph.addLine(to: CGPoint(x: center.x + radius * 0.1, y: center.y - radius * 0.4))
            glyph.addLine(to: CGPoint(x: center.x + radius * 0.1, y: center.y + radius * 0.4))
            glyph.addLine(to: CGPoint(x: center.x - radius * 0.2, y: center.y + radius * 0.15))
            glyph.addLine(to: CGPoint(x: center.x - radius * 0.45, y: center.y + radius * 0.15))
            glyph.close()
            glyph.move(to: CGPoint(x: center.x - radius * 0.5, y: center.y + radius * 0.5))
            glyph.addLine(to: CGPoint(x: center.x + radius * 0.5, y: center.y - radius * 0.5))
            return glyph
        }
        // The rocker: one pill, its halves volume up and down.
        let rocker = CGRect(
            x: right - radius, y: rows[1] - radius, width: radius * 2, height: rows[2] - rows[1] + radius * 2)
        let halves: [(RemoteButton, CGRect)] = [
            (.volumeUp, CGRect(x: rocker.minX, y: rocker.minY, width: rocker.width, height: rocker.height / 2)),
            (.volumeDown, CGRect(x: rocker.minX, y: rocker.midY, width: rocker.width, height: rocker.height / 2)),
        ]
        for (half, frame) in halves {
            let corners: UIRectCorner = half == .volumeUp ? [.topLeft, .topRight] : [.bottomLeft, .bottomRight]
            let shape = UIBezierPath(
                roundedRect: frame, byRoundingCorners: corners, cornerRadii: CGSize(width: radius, height: radius))
            button(half, shape, line: line) { _ in
                let center = CGPoint(x: frame.midX, y: frame.midY)
                let sign = UIBezierPath()
                sign.move(to: CGPoint(x: center.x - radius * 0.35, y: center.y))
                sign.addLine(to: CGPoint(x: center.x + radius * 0.35, y: center.y))
                if half == .volumeUp {
                    sign.move(to: CGPoint(x: center.x, y: center.y - radius * 0.35))
                    sign.addLine(to: CGPoint(x: center.x, y: center.y + radius * 0.35))
                }
                return sign
            }
        }
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> UIBezierPath {
        UIBezierPath(arcCenter: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
    }

    /// One button: filled with the accent while lit, its outline thicker while held, then its glyph.
    private func button(
        _ name: RemoteButton, _ shape: UIBezierPath, line: CGFloat, outlined: Bool = true,
        glyph: ((CGPoint) -> UIBezierPath)? = nil
    ) {
        let light = lights[name]
        if light != nil {
            accent.setFill()
            shape.fill()
        }
        if outlined || light == .held {
            ink.withAlphaComponent(light == nil ? 0.7 : 1).setStroke()
            shape.lineWidth = light == .held ? line * 2.5 : line
            shape.stroke()
        }
        guard let glyph else { return }
        let mark = glyph(CGPoint(x: shape.bounds.midX, y: shape.bounds.midY))
        ink.setStroke()
        mark.lineWidth = line
        mark.lineCapStyle = .round
        mark.lineJoinStyle = .round
        mark.stroke()
    }
}

// MARK: The observers

/// Every remote press in its window, no touches. Never recognizes, as `PressLog`'s observer.
private final class PressWatcher: UIGestureRecognizer {
    private var down = 0

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = []
        let types: [UIPress.PressType] = [.upArrow, .downArrow, .leftArrow, .rightArrow, .select, .menu, .playPause]
        allowedPressTypes = types.map { NSNumber(value: $0.rawValue) }
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        for press in presses {
            down += 1
            RemoteVisualizerWindow.pressBegan(
                id: ObjectIdentifier(press).hashValue, type: press.type.rawValue, at: press.timestamp)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) { finish(presses) }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { finish(presses) }

    private func finish(_ presses: Set<UIPress>) {
        for press in presses {
            down = max(0, down - 1)
            RemoteVisualizerWindow.pressEnded(id: ObjectIdentifier(press).hashValue, at: press.timestamp)
        }
        // Back to `.possible` for the next press once none is down.
        if down == 0 { state = .failed }
    }

    override func reset() {
        super.reset()
        down = 0
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

/// The clickpad's touches in its window, no presses. Never recognizes, as Tap to Click's observer.
private final class TouchWatcher: UIGestureRecognizer {
    private var last: CGPoint?

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        allowedPressTypes = []
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        last = touch.location(in: view)
        RemoteVisualizerWindow.touchBegan()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let last else { return }
        let point = touch.location(in: view)
        self.last = point
        RemoteVisualizerWindow.touchMoved(dx: Double(point.x - last.x), dy: Double(point.y - last.y))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish() }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish() }

    private func finish() {
        last = nil
        RemoteVisualizerWindow.touchEnded()
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
