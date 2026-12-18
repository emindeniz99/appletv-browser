//
//  MagnifierView.swift
//  Browser
//
//  The page menu's Magnifier (C6, `Magnifier` in BrowserCore): a lens beside the pointer that
//  shows the page around it at 2×, for small targets, while the page keeps its zoom. A ring in its
//  middle marks the point Select clicks: the pointer's.
//
//  It draws a snapshot of that part of the web view (`resizableSnapshotView`), taken again as the
//  pointer moves and a few times a second while it rests. The render server makes the snapshot from
//  what is already on screen, so the page is neither drawn twice nor asked anything; the other ways
//  are weighed in docs/roadmap/candidates/c06-magnifier.md.
//

import BrowserCore
import QuartzCore
import UIKit

final class MagnifierView: UIView {
    /// Clips the snapshot to the lens's rounded shape; its colour shows past the page's edge.
    private let content = UIView()
    private var snapshot: UIView?
    /// A dark line round the accent edge, so the lens stands apart on light and dark pages alike, as
    /// smart focus's ring does.
    private let outline = UIView()
    /// The ring in the middle: what Select clicks.
    private let mark = UIView()

    /// The theme's accent, for the edge and the ring. Resolved again on each change of appearance.
    var accentColor: UIColor = Theme.uiColor(.tertiary) {
        didSet { applyColors() }
    }

    /// How long the snapshots took, for the diagnostics log when the lens closes: the TV's figure.
    private var refreshes = 0
    private var refreshSeconds: Double = 0
    private var slowestRefresh: Double = 0

    init() {
        super.init(frame: CGRect(origin: .zero, size: Magnifier.lensSize))
        isUserInteractionEnabled = false
        isHidden = true
        let radius = CGFloat(RadiusToken.md.value)
        layer.cornerRadius = radius
        layer.cornerCurve = .continuous
        layer.borderWidth = CGFloat(PointerToken.linkRingWidth.value)
        layer.shadowColor = Theme.cgColor(.linkRingOutline, for: traitCollection)
        layer.shadowOpacity = 1
        layer.shadowRadius = 12
        layer.shadowOffset = .zero

        content.frame = bounds
        content.clipsToBounds = true
        content.layer.cornerRadius = radius
        content.layer.cornerCurve = .continuous
        content.backgroundColor = Theme.uiColor(.chromeOpaque)
        addSubview(content)

        outline.frame = bounds
        outline.isUserInteractionEnabled = false
        outline.layer.cornerRadius = radius
        outline.layer.cornerCurve = .continuous
        outline.layer.borderWidth = CGFloat(PointerToken.linkRingOutlineWidth.value)
        addSubview(outline)

        let size = CGFloat(PointerToken.discSize.value)
        mark.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        mark.center = CGPoint(x: bounds.midX, y: bounds.midY)
        mark.layer.cornerRadius = size / 2
        mark.layer.borderWidth = CGFloat(PointerToken.borderWidth.value)
        mark.layer.shadowColor = layer.shadowColor
        mark.layer.shadowOpacity = 1
        mark.layer.shadowRadius = 3
        mark.layer.shadowOffset = .zero
        mark.isUserInteractionEnabled = false
        addSubview(mark)

        isAccessibilityElement = true
        accessibilityIdentifier = "browser.magnifier"
        accessibilityLabel = String(
            localized: "Magnifier", comment: "The lens that enlarges the page beside the pointer")
        applyColors()
        registerForTraitChanges(Theme.colorTraits) { (view: MagnifierView, _) in view.applyColors() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func applyColors() {
        let accent = accentColor.resolvedColor(with: traitCollection).cgColor
        layer.borderColor = accent
        mark.layer.borderColor = accent
        outline.layer.borderColor = Theme.cgColor(.linkRingOutline, for: traitCollection)
    }

    /// Puts the lens at `lens` (its superview's points) showing `area` of `page`, in `page`'s own
    /// points, enlarged `Magnifier.zoom` times. The part of `area` past the page's edge stays the
    /// lens's colour.
    func show(_ area: CGRect, of page: UIView, at lens: CGRect) {
        frame = lens
        isHidden = false
        let visible = area.intersection(page.bounds)
        let start = CACurrentMediaTime()
        let copy =
            visible.isNull || visible.isEmpty
            ? nil : page.resizableSnapshotView(from: visible, afterScreenUpdates: false, withCapInsets: .zero)
        let took = CACurrentMediaTime() - start
        refreshes += 1
        refreshSeconds += took
        slowestRefresh = max(slowestRefresh, took)
        snapshot?.removeFromSuperview()
        snapshot = copy
        guard let copy else { return }
        let zoom = CGFloat(Magnifier.zoom)
        copy.isUserInteractionEnabled = false
        copy.transform = CGAffineTransform(scaleX: zoom, y: zoom)
        copy.center = CGPoint(
            x: (visible.midX - area.minX) * zoom, y: (visible.midY - area.minY) * zoom)
        content.addSubview(copy)
    }

    /// Hides the lens and lets go of its snapshot.
    func hide() {
        isHidden = true
        snapshot?.removeFromSuperview()
        snapshot = nil
    }

    /// "312 snapshots, 0.4 ms each on average, 2.1 ms at most", and the count starts again.
    func takeSummary() -> String {
        let average = refreshes > 0 ? refreshSeconds / Double(refreshes) * 1000 : 0
        // `String(format:)` writes a point in every language, so the log reads the same everywhere.
        let line =
            "\(refreshes) snapshots, \(String(format: "%.1f", average)) ms each on average, "
            + "\(String(format: "%.1f", slowestRefresh * 1000)) ms at most"
        refreshes = 0
        refreshSeconds = 0
        slowestRefresh = 0
        return line
    }
}
