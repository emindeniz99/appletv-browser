//
//  CursorView.swift
//  Browser
//
//  An iPadOS-style adaptive pointer: a soft disc that grows and tints when it
//  hovers over something clickable.
//

import BrowserCore
import UIKit

final class CursorView: UIView {

    static let size = CGFloat(PointerToken.discSize.value)

    private let disc = UIView()
    private let ring = UIView()
    /// Four arrows on the disc while something is grabbed (Drag mode).
    private let grabIcon = UIImageView(
        image: UIImage(
            systemName: "arrow.up.and.down.and.arrow.left.and.right",
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: CGFloat(PointerToken.grabIconSize.value), weight: .bold)))

    /// The grab icon on the accent-filled disc: black on a light accent (`AccentTheme.labelIsDark`).
    var grabIconColor: UIColor = .white

    /// The theme's accent, used for the hover ring and tint.
    var accentColor: UIColor = .systemBlue {
        didSet {
            ring.layer.borderColor = accentColor.cgColor
            grabIcon.tintColor = grabIconColor
            applyState()
        }
    }

    /// Drag mode: the pointer holds what it grabbed.
    var isGrabbing = false {
        didSet {
            guard oldValue != isGrabbing else { return }
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.applyState()
            }
        }
    }

    var isHoveringInteractive = false {
        didSet {
            guard oldValue != isHoveringInteractive else { return }
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.applyState()
            }
        }
    }

    override init(frame: CGRect) {
        let ringSize = CGFloat(PointerToken.ringSize.value)
        super.init(frame: CGRect(x: 0, y: 0, width: ringSize, height: ringSize))
        isUserInteractionEnabled = false

        ring.frame = bounds
        ring.layer.cornerRadius = bounds.width / 2
        ring.layer.borderWidth = CGFloat(PointerToken.borderWidth.value)
        ring.layer.borderColor = accentColor.cgColor
        ring.alpha = 0
        addSubview(ring)

        disc.bounds = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        disc.center = CGPoint(x: bounds.midX, y: bounds.midY)
        disc.layer.cornerRadius = Self.size / 2
        disc.backgroundColor = Theme.uiColor(.pointerDisc)
        disc.layer.borderColor = Theme.uiColor(.pointerEdge).cgColor
        disc.layer.borderWidth = CGFloat(PointerToken.borderWidth.value)
        disc.layer.shadowColor = UIColor.black.cgColor
        disc.layer.shadowOpacity = 0.45
        disc.layer.shadowRadius = 8
        disc.layer.shadowOffset = CGSize(width: 0, height: 3)
        addSubview(disc)
        grabIcon.tintColor = .white
        grabIcon.center = CGPoint(x: disc.bounds.midX, y: disc.bounds.midY)
        grabIcon.alpha = 0
        disc.addSubview(grabIcon)
        applyState()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The point the cursor is aiming at, in its superview's coordinates.
    var hotspot: CGPoint {
        get { center }
        set { center = newValue }
    }

    func pulse() {
        UIView.animate(
            withDuration: 0.08,
            animations: {
                self.disc.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
            },
            completion: { _ in
                UIView.animate(
                    withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.5,
                    initialSpringVelocity: 0.8, options: [.allowUserInteraction]
                ) {
                    self.applyState()
                }
            })
    }

    private func applyState() {
        grabIcon.alpha = isGrabbing ? 1 : 0
        if isGrabbing {
            disc.transform = CGAffineTransform(scaleX: 1.4, y: 1.4)
            disc.backgroundColor = accentColor.withAlphaComponent(0.9)
            ring.alpha = 0.9
            ring.transform = .identity
        } else if isHoveringInteractive {
            disc.transform = CGAffineTransform(scaleX: 1.35, y: 1.35)
            disc.backgroundColor = accentColor.withAlphaComponent(0.55)
            ring.alpha = 0.9
            ring.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        } else {
            disc.transform = .identity
            disc.backgroundColor = Theme.uiColor(.pointerDisc)
            ring.alpha = 0
            ring.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        }
    }
}

/// Link mode's ring: a thick rounded frame in the accent colour around the element the arrows
/// moved to, with a dark outline and shadow so it shows on light and dark pages alike. It sits
/// over the page as a view of the browser, not in the page, so no page style can hide or restyle
/// it, and it reaches elements in frames from other origins. Its accessibility label is the
/// element's name, which UI tests read and VoiceOver can speak.
final class LinkRingView: UIView {
    /// How far the ring's outer edge lies from the element's box: the ring's own width, drawn
    /// right against the element.
    static let padding = CGFloat(PointerToken.linkRingPadding.value)
    /// The white line's distance from the ring's outer edge: the accent's share of the ring.
    private static let innerInset = CGFloat(PointerToken.linkRingWidth.value - PointerToken.linkRingInnerWidth.value)

    private let outline = UIView()
    /// A white line on the ring's inner edge, so the ring stands apart from a button in the
    /// accent colour (WebKit's default button on tvOS), where accent on accent read as a fatter
    /// button (stage 6c review).
    private let inner = UIView()

    var accentColor: UIColor = .systemBlue {
        didSet { layer.borderColor = accentColor.cgColor }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.borderWidth = CGFloat(PointerToken.linkRingWidth.value)
        layer.cornerRadius = CGFloat(PointerToken.linkRingRadius.value)
        layer.borderColor = accentColor.cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.7
        layer.shadowRadius = 6
        layer.shadowOffset = .zero
        outline.frame = bounds
        outline.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        outline.layer.borderWidth = CGFloat(PointerToken.linkRingOutlineWidth.value)
        outline.layer.cornerRadius = CGFloat(PointerToken.linkRingRadius.value)
        outline.layer.borderColor = Theme.uiColor(.linkRingOutline).cgColor
        outline.isUserInteractionEnabled = false
        addSubview(outline)
        inner.frame = bounds.insetBy(dx: Self.innerInset, dy: Self.innerInset)
        inner.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        inner.layer.borderWidth = CGFloat(PointerToken.linkRingInnerWidth.value)
        inner.layer.borderColor = Theme.uiColor(.linkRingInner).cgColor
        inner.isUserInteractionEnabled = false
        addSubview(inner)
        isAccessibilityElement = true
        accessibilityIdentifier = "browser.linkRing"
        alpha = 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows the ring around `rect` (screen points) in the element's shape: its corner follows
    /// the element's own (`corner`, a share of its shorter side; `LinkNavigation.ringCorner`).
    /// It slides from where it was and takes the new shape on the way (owner, 2026-11-14);
    /// under Reduce Motion the old ring fades out where it was while the new one fades in.
    /// `animated` false, or a ring that was hidden, appears in place, so it does not fly in from
    /// an old place.
    func show(around rect: CGRect, corner: CGFloat? = nil, name: String, animated: Bool) {
        let target = rect.insetBy(dx: -Self.padding, dy: -Self.padding)
        let radius = LinkNavigation.ringCorner(
            share: corner, size: rect.size, padding: Self.padding, fallback: CGFloat(PointerToken.linkRingRadius.value))
        accessibilityLabel = name
        let wasHidden = alpha == 0
        guard animated, !wasHidden, frame != target || layer.cornerRadius != radius else {
            place(target, radius: radius)
            UIView.animate(withDuration: 0.12) { self.alpha = 1 }
            return
        }
        if UIAccessibility.isReduceMotionEnabled, let ghost = snapshotView(afterScreenUpdates: false) {
            ghost.frame = frame
            superview?.insertSubview(ghost, aboveSubview: self)
            place(target, radius: radius)
            alpha = 0
            UIView.animate(withDuration: 0.2) {
                ghost.alpha = 0
                self.alpha = 1
            } completion: { _ in
                ghost.removeFromSuperview()
            }
            return
        }
        UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.place(target, radius: radius)
            self.alpha = 1
        }
    }

    /// The ring's box and corner, the dark outline's with it; inside an animation block both
    /// animate.
    private func place(_ target: CGRect, radius: CGFloat) {
        frame = target
        layer.cornerRadius = radius
        outline.layer.cornerRadius = radius
        inner.layer.cornerRadius = max(0, radius - Self.innerInset)
    }

    /// Moves the ring by the page's scroll, in step with the scroll's animation.
    func follow(_ rect: CGRect, duration: TimeInterval) {
        let target = rect.insetBy(dx: -Self.padding, dy: -Self.padding)
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.frame = target
        }
    }

    func hide() {
        guard alpha > 0 else { return }
        UIView.animate(withDuration: 0.12) { self.alpha = 0 }
    }

    var isShown: Bool { alpha > 0 }
}

/// The reading pill (DESIGN.md, When the toolbar shows; design stage 6a): a 48-point glass capsule,
/// top centre on the safe area, with the lock or the warning, "Private" in a private tab, and the
/// host, and a thin accent line inside it while the page loads. It is not focusable: it tells you
/// where you are, and the page's focus passes under it. A normal tab's pill takes the site's colour
/// where its text reads on it; a private one is grey, never purple. When it shows is
/// `ToolbarMachine`; this view only draws it.
final class ReadingPillView: UIView {

    private let blur = UIVisualEffectView(effect: ChromeGlass.effect())
    private let siteTint = UIView()
    private let stack = UIStackView()
    private let privateIcon = UIImageView()
    private let privateLabel = UILabel()
    private let lockIcon = UIImageView()
    private let hostLabel = UILabel()
    private let progressLine = UIView()
    private var progressWidth: NSLayoutConstraint?
    private var progress: Double = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        accessibilityIdentifier = "pill"
        layer.cornerCurve = .continuous
        clipsToBounds = true

        blur.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blur)
        siteTint.translatesAutoresizingMaskIntoConstraints = false
        siteTint.isHidden = true
        addSubview(siteTint)

        let symbol = UIImage.SymbolConfiguration(textStyle: .caption1)
        privateIcon.preferredSymbolConfiguration = symbol
        privateIcon.image = UIImage(systemName: "hand.raised.fill")
        privateIcon.tintColor = Theme.uiColor(.primary)
        privateLabel.text = String(localized: "Private")
        privateLabel.textColor = Theme.uiColor(.primary)
        privateLabel.font = .preferredFont(forTextStyle: .caption1)
        lockIcon.preferredSymbolConfiguration = symbol
        hostLabel.textColor = Theme.uiColor(.primary)
        hostLabel.font = .preferredFont(forTextStyle: .caption1)
        hostLabel.lineBreakMode = .byTruncatingMiddle

        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = CGFloat(SpacingToken.sm.value)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [privateIcon, privateLabel, lockIcon, hostLabel] { stack.addArrangedSubview(view) }
        stack.setCustomSpacing(CGFloat(SpacingToken.md.value), after: privateLabel)
        addSubview(stack)

        progressLine.translatesAutoresizingMaskIntoConstraints = false
        progressLine.isHidden = true
        addSubview(progressLine)

        let height = CGFloat(SpacingToken.readingPillHeight.value)
        let line = CGFloat(SpacingToken.readingPillProgress.value)
        let inset = CGFloat(SpacingToken.lg.value)
        let width = progressLine.widthAnchor.constraint(equalToConstant: 0)
        progressWidth = width
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            siteTint.leadingAnchor.constraint(equalTo: leadingAnchor),
            siteTint.trailingAnchor.constraint(equalTo: trailingAnchor),
            siteTint.topAnchor.constraint(equalTo: topAnchor),
            siteTint.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: height),
            progressLine.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            progressLine.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -line),
            progressLine.heightAnchor.constraint(equalToConstant: line),
            width,
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// A capsule: half its height (DESIGN.md, Shapes, `full`).
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        progressLine.layer.cornerRadius = progressLine.bounds.height / 2
        progressWidth?.constant = max(0, bounds.width - 2 * CGFloat(SpacingToken.lg.value)) * progress
    }

    var accentColor: UIColor = .systemBlue {
        didSet { progressLine.backgroundColor = accentColor }
    }

    /// `siteColor`: the page's colour (`SiteColor.tint`), taken only where white text reads on it; a
    /// private tab never gets one. `progress` is the load's share done, or nil when it is not loading.
    /// `spokenMode` is the page's mode for VoiceOver only, empty for smart focus; the pill shows none.
    func update(url: URL?, isPrivate: Bool, progress: Double?, siteColor: SiteColor?, spokenMode: String) {
        privateIcon.isHidden = !isPrivate
        privateLabel.isHidden = !isPrivate
        blur.effect = ChromeGlass.effect(isPrivate: isPrivate)
        if !isPrivate, let siteColor, siteColor.foreground == .light {
            siteTint.backgroundColor = UIColor(
                red: siteColor.red, green: siteColor.green, blue: siteColor.blue, alpha: Self.siteTintAlpha)
            siteTint.isHidden = false
        } else {
            siteTint.isHidden = true
        }
        let secure = url?.scheme == "https"
        lockIcon.image = UIImage(systemName: secure ? "lock.fill" : "exclamationmark.triangle.fill")
        lockIcon.tintColor = Theme.uiColor(secure ? .primary : .secondary)
        lockIcon.isHidden = url == nil
        hostLabel.text = url.map { URLResolver.displayHost($0) } ?? AppInfo.displayName
        progressLine.backgroundColor = accentColor
        progressLine.isHidden = progress == nil
        self.progress = min(1, max(0.05, progress ?? 0))
        setNeedsLayout()
        // One sentence for VoiceOver instead of separate icons.
        var parts: [String] = []
        if isPrivate { parts.append(String(localized: "Private Tab")) }
        parts.append(hostLabel.text ?? "")
        if url != nil { parts.append(secure ? String(localized: "Secure") : String(localized: "Not secure")) }
        if progress != nil { parts.append(String(localized: "Loading")) }
        if !spokenMode.isEmpty { parts.append(String(localized: "\(spokenMode) mode")) }
        accessibilityLabel = parts.joined(separator: ", ")
    }

    /// Strong enough to name the site's colour, light enough that the glass still shows.
    private static let siteTintAlpha: CGFloat = 0.6

    /// Fades in or out; the state machine says which.
    func setShown(_ shown: Bool) {
        UIView.animate(withDuration: shown ? 0.25 : 0.4) { self.alpha = shown ? 1 : 0 }
    }
}

/// Transient centered message ("Scroll mode", "Bookmarked", …).
final class ToastView: UIView {
    private let label = UILabel()
    private let blur = UIVisualEffectView(effect: ChromeGlass.effect())
    private var hideWorkItem: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        alpha = 0
        layer.cornerCurve = .continuous
        clipsToBounds = true
        blur.translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textColor = Theme.uiColor(.primary)
        label.font = .preferredFont(forTextStyle: .callout)
        label.textAlignment = .center
        label.numberOfLines = 0
        addSubview(blur)
        addSubview(label)
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 40),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -40),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 22),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -22),
            widthAnchor.constraint(lessThanOrEqualToConstant: 1100),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    /// One at a time, for `MotionToken.toastVisible` (DESIGN.md, Dialogs, toasts, errors); a
    /// one-time hint asks for `MotionToken.hintVisible`.
    func show(_ text: String, for duration: Double = MotionToken.toastVisible.value) {
        label.text = text
        // The toast never takes focus, so VoiceOver hears it as an announcement.
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
        hideWorkItem?.cancel()
        transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.5) {
            self.alpha = 1
            self.transform = .identity
        }
        let item = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.4) { self?.alpha = 0 }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }
}

/// The system's Liquid Glass for chrome that floats over the page (the status capsule and
/// toasts). Tinted dark, so their white text stays readable over a bright page; with Reduce
/// Transparency on, the system draws it opaque.
enum ChromeGlass {
    /// A private tab's chrome takes the private grey (DESIGN.md, Private browsing).
    static func effect(isPrivate: Bool = false) -> UIVisualEffect {
        let glass = UIGlassEffect(style: .regular)
        glass.tintColor = Theme.uiColor(isPrivate ? .chromeTintPrivate : .chromeTint)
        return glass
    }
}
