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

/// Floating capsule at the top of the screen: private pill, security, host, blocked count and
/// input mode. A private tab also tints the capsule purple; a normal tab takes its site's colour
/// where that is dark enough for the capsule's white text.
final class StatusHUDView: UIView {

    private let blur = UIVisualEffectView(effect: ChromeGlass.effect())
    private let privateTint = UIView()
    private let siteTint = UIView()
    private let privatePill = PrivatePillView()
    private let stack = UIStackView()
    private let lockIcon = UIImageView()
    private let hostLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let shieldIcon = UIImageView()
    private let blockedLabel = UILabel()
    private let modeLabel = UILabel()
    private var hideWorkItem: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        layer.cornerCurve = .continuous
        clipsToBounds = true

        blur.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blur)
        privateTint.translatesAutoresizingMaskIntoConstraints = false
        privateTint.backgroundColor = UIColor.systemPurple.withAlphaComponent(0.28)
        privateTint.isHidden = true
        siteTint.translatesAutoresizingMaskIntoConstraints = false
        siteTint.isHidden = true
        addSubview(siteTint)
        addSubview(privateTint)
        privatePill.isHidden = true

        let symbolConfig = UIImage.SymbolConfiguration(textStyle: .caption1)
        lockIcon.preferredSymbolConfiguration = symbolConfig
        lockIcon.tintColor = Theme.uiColor(.primary)
        shieldIcon.preferredSymbolConfiguration = symbolConfig
        shieldIcon.image = UIImage(systemName: "shield.fill")
        shieldIcon.tintColor = Theme.uiColor(.positive)

        for label in [hostLabel, blockedLabel, modeLabel] {
            label.textColor = Theme.uiColor(.primary)
            label.font = .preferredFont(forTextStyle: .caption1)
        }
        modeLabel.textColor = Theme.uiColor(.secondary)
        modeLabel.font = .preferredFont(forTextStyle: .caption2)
        spinner.color = Theme.uiColor(.primary)
        spinner.hidesWhenStopped = true

        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [privatePill, lockIcon, hostLabel, spinner, shieldIcon, blockedLabel, modeLabel] {
            stack.addArrangedSubview(view)
        }
        stack.setCustomSpacing(26, after: spinner)
        stack.setCustomSpacing(6, after: shieldIcon)
        stack.setCustomSpacing(26, after: blockedLabel)
        addSubview(stack)

        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            siteTint.leadingAnchor.constraint(equalTo: leadingAnchor),
            siteTint.trailingAnchor.constraint(equalTo: trailingAnchor),
            siteTint.topAnchor.constraint(equalTo: topAnchor),
            siteTint.bottomAnchor.constraint(equalTo: bottomAnchor),
            privateTint.leadingAnchor.constraint(equalTo: leadingAnchor),
            privateTint.trailingAnchor.constraint(equalTo: trailingAnchor),
            privateTint.topAnchor.constraint(equalTo: topAnchor),
            privateTint.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            heightAnchor.constraint(equalToConstant: 60),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// A capsule: half its height (DESIGN.md, Shapes, `full`).
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    /// `blockingOff`: the user turned blocking off for this site, shown as a crossed-out shield.
    /// `siteColor`: the page's colour (`SiteColor.tint`). The capsule's text is white, so it takes
    /// only a colour that white reads on; a private tab stays purple.
    func update(
        url: URL?, isPrivate: Bool, isLoading: Bool, blocked: Int, blockingOff: Bool, mode: String,
        siteColor: SiteColor? = nil
    ) {
        privatePill.isHidden = !isPrivate
        privateTint.isHidden = !isPrivate
        if !isPrivate, let siteColor, siteColor.foreground == .light {
            siteTint.backgroundColor = UIColor(
                red: siteColor.red, green: siteColor.green, blue: siteColor.blue, alpha: Self.siteTintAlpha)
            siteTint.isHidden = false
        } else {
            siteTint.isHidden = true
        }
        let secure = url?.scheme == "https"
        lockIcon.image = UIImage(systemName: secure ? "lock.fill" : "globe")
        lockIcon.tintColor = Theme.uiColor(secure ? .primary : .secondary)
        hostLabel.text = url.map { URLResolver.displayHost($0) } ?? AppInfo.displayName
        if isLoading { spinner.startAnimating() } else { spinner.stopAnimating() }
        shieldIcon.image = UIImage(systemName: blockingOff ? "shield.slash" : "shield.fill")
        shieldIcon.tintColor = Theme.uiColor(blockingOff ? .secondary : .positive)
        shieldIcon.isHidden = blocked == 0 && !blockingOff
        blockedLabel.isHidden = blocked == 0 || blockingOff
        blockedLabel.text = "\(blocked)"
        modeLabel.text = mode
        // Smart focus, the default, is named nowhere (DESIGN.md): an empty mode hides the label.
        modeLabel.isHidden = mode.isEmpty
        // One sentence for VoiceOver instead of separate icons and numbers.
        var parts: [String] = []
        if isPrivate { parts.append(String(localized: "Private Tab")) }
        parts.append(hostLabel.text ?? "")
        if url != nil { parts.append(secure ? String(localized: "Secure") : String(localized: "Not secure")) }
        if isLoading { parts.append(String(localized: "Loading")) }
        if blockingOff {
            parts.append(String(localized: "Blocking off on this site"))
        } else if blocked > 0 {
            parts.append(String(localized: "\(blocked) trackers blocked"))
        }
        if !mode.isEmpty { parts.append(String(localized: "\(mode) mode")) }
        accessibilityLabel = parts.joined(separator: ", ")
    }

    /// Strong enough to name the site's colour, light enough that the glass still shows.
    private static let siteTintAlpha: CGFloat = 0.6

    func flash(for duration: TimeInterval = 3.0, keepVisible: Bool = false) {
        hideWorkItem?.cancel()
        UIView.animate(withDuration: 0.25) { self.alpha = 1 }
        guard !keepVisible else { return }
        let item = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.5) { self?.alpha = 0 }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }
}

/// "Private" in white on a purple capsule, shown wherever a private tab is on screen.
final class PrivatePillView: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemPurple
        layer.cornerCurve = .continuous
        let icon = UIImageView(
            image: UIImage(
                systemName: "eye.slash.fill",
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption2))
        )
        icon.tintColor = Theme.uiColor(.primary)
        label.text = String(localized: "Private")
        label.textColor = Theme.uiColor(.primary)
        label.font = .preferredFont(forTextStyle: .caption2)
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = 8
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Private Tab")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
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

    func show(_ text: String, duration: TimeInterval = 1.6) {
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
    static func effect() -> UIVisualEffect {
        let glass = UIGlassEffect(style: .regular)
        glass.tintColor = Theme.uiColor(.chromeTint)
        return glass
    }
}
