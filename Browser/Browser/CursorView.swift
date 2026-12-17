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

    /// Holds the disc and the ring, so the idle fade (`isResting`) and smart focus, which fades
    /// the whole view, never undo each other.
    private let body = UIView()
    private let disc = UIView()
    private let ring = UIView()
    /// Four arrows on the disc while something is grabbed (Drag mode).
    private let grabIcon = UIImageView(
        image: UIImage(
            systemName: "arrow.up.and.down.and.arrow.left.and.right",
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: CGFloat(PointerToken.grabIconSize.value), weight: .bold)))

    /// The grab icon on the accent-filled disc: black on a light accent (`AccentTheme.labelUIColor`).
    var grabIconColor: UIColor = AccentTheme.ocean.labelUIColor

    /// The theme's accent, used for the hover ring and tint. A dynamic colour: the ring's layer takes
    /// it resolved, again on each change of appearance or contrast (`applyColors`).
    var accentColor: UIColor = Theme.uiColor(.tertiary) {
        didSet {
            applyColors()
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

    /// Hide Pointer When Idle (C3): faded after a few still seconds; a move or Select brings it
    /// back at once.
    var isResting = false {
        didSet {
            guard oldValue != isResting else { return }
            let resting = isResting
            UIView.animate(
                withDuration: resting ? 0.6 : 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.body.alpha = resting ? 0 : 1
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
        body.frame = bounds
        body.isUserInteractionEnabled = false
        addSubview(body)

        ring.frame = bounds
        ring.layer.cornerRadius = bounds.width / 2
        ring.layer.borderWidth = CGFloat(PointerToken.borderWidth.value)
        ring.alpha = 0
        body.addSubview(ring)

        disc.bounds = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        disc.center = CGPoint(x: bounds.midX, y: bounds.midY)
        disc.layer.cornerRadius = Self.size / 2
        disc.backgroundColor = Theme.uiColor(.pointerDisc)
        disc.layer.borderWidth = CGFloat(PointerToken.borderWidth.value)
        disc.layer.shadowColor = UIColor.black.cgColor
        disc.layer.shadowOpacity = 0.45
        disc.layer.shadowRadius = 8
        disc.layer.shadowOffset = CGSize(width: 0, height: 3)
        body.addSubview(disc)
        grabIcon.center = CGPoint(x: disc.bounds.midX, y: disc.bounds.midY)
        grabIcon.alpha = 0
        disc.addSubview(grabIcon)
        applyColors()
        applyState()
        // Layers take a `CGColor` once; they are set again when the appearance or contrast changes
        // (stage 7 audit, L1: the chrome's UIKit views read their colours once, at init).
        registerForTraitChanges(Theme.colorTraits) { (view: CursorView, _) in view.applyColors() }
    }

    private func applyColors() {
        ring.layer.borderColor = accentColor.resolvedColor(with: traitCollection).cgColor
        disc.layer.borderColor = Theme.cgColor(.pointerEdge, for: traitCollection)
        grabIcon.tintColor = grabIconColor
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

/// Smart focus's ring: a thick rounded frame in the accent colour around the element the arrows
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

    var accentColor: UIColor = Theme.uiColor(.tertiary) {
        didSet { applyColors() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.borderWidth = CGFloat(PointerToken.linkRingWidth.value)
        layer.cornerRadius = CGFloat(PointerToken.linkRingRadius.value)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.7
        layer.shadowRadius = 6
        layer.shadowOffset = .zero
        outline.frame = bounds
        outline.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        outline.layer.borderWidth = CGFloat(PointerToken.linkRingOutlineWidth.value)
        outline.layer.cornerRadius = CGFloat(PointerToken.linkRingRadius.value)
        outline.isUserInteractionEnabled = false
        addSubview(outline)
        inner.frame = bounds.insetBy(dx: Self.innerInset, dy: Self.innerInset)
        inner.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        inner.layer.borderWidth = CGFloat(PointerToken.linkRingInnerWidth.value)
        inner.isUserInteractionEnabled = false
        addSubview(inner)
        isAccessibilityElement = true
        accessibilityIdentifier = "browser.linkRing"
        alpha = 0
        applyColors()
        registerForTraitChanges(Theme.colorTraits) { (view: LinkRingView, _) in view.applyColors() }
    }

    /// The layers' colours, resolved for the view's appearance and contrast.
    private func applyColors() {
        layer.borderColor = accentColor.resolvedColor(with: traitCollection).cgColor
        outline.layer.borderColor = Theme.cgColor(.linkRingOutline, for: traitCollection)
        inner.layer.borderColor = Theme.cgColor(.linkRingInner, for: traitCollection)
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
/// where its text reads on it, and its text is then white or black by that colour (`PillInk`), not by
/// the appearance (stage 7 audit, L4); a private one is grey, never purple. Its glass is the chrome's
/// (`ChromeBackdropView`): the one tint, an edge, opaque under Reduce Transparency. When it shows is
/// `ToolbarMachine`; this view only draws it.
final class ReadingPillView: UIView {

    private let backdrop = ChromeBackdropView()
    private let siteTint = UIView()
    private let stack = UIStackView()
    private let privateIcon = UIImageView()
    private let privateLabel = UILabel()
    private let lockIcon = UIImageView()
    private let hostLabel = UILabel()
    /// "Still loading", after 15 s of a load without progress (`StalledLoad`).
    private let stalledLabel = UILabel()
    private let progressLine = UIView()
    /// Under the line, the whole width: the accent on the glass as it renders over a white page in Dark
    /// (#777) measured 1.6:1; on the track it holds 3:1 (`progress-track`).
    private let progressTrack = UIView()
    private var progressWidth: NSLayoutConstraint?
    private var progress: Double = 0
    private var isPrivate = false
    private var isSecure = false
    private var siteColor: SiteColor?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        accessibilityIdentifier = "pill"
        layer.cornerCurve = .continuous
        // Not clipped: the surface's shadow in Light falls outside it.
        clipsToBounds = false

        backdrop.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backdrop)
        siteTint.translatesAutoresizingMaskIntoConstraints = false
        siteTint.isHidden = true
        siteTint.layer.cornerCurve = .continuous
        addSubview(siteTint)

        let symbol = UIImage.SymbolConfiguration(textStyle: .caption1)
        privateIcon.preferredSymbolConfiguration = symbol
        privateIcon.image = UIImage(systemName: "hand.raised.fill")
        privateLabel.text = String(localized: "Private")
        privateLabel.font = .preferredFont(forTextStyle: .caption1)
        lockIcon.preferredSymbolConfiguration = symbol
        hostLabel.font = .preferredFont(forTextStyle: .caption1)
        hostLabel.lineBreakMode = .byTruncatingMiddle
        stalledLabel.text = String(
            localized: "Still loading. Press Play/Pause for Stop.",
            comment: "The reading pill's note after a page made no progress for 15 seconds")
        stalledLabel.font = .preferredFont(forTextStyle: .caption1)
        stalledLabel.isHidden = true
        stalledLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = CGFloat(SpacingToken.sm.value)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [privateIcon, privateLabel, lockIcon, hostLabel, stalledLabel] { stack.addArrangedSubview(view) }
        stack.setCustomSpacing(CGFloat(SpacingToken.md.value), after: privateLabel)
        stack.setCustomSpacing(CGFloat(SpacingToken.md.value), after: hostLabel)
        addSubview(stack)

        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.isHidden = true
        progressTrack.backgroundColor = Theme.uiColor(.progressTrack)
        addSubview(progressTrack)
        progressLine.translatesAutoresizingMaskIntoConstraints = false
        progressLine.isHidden = true
        addSubview(progressLine)

        // 48 points, or the label's line and 16 more where Larger Text makes that taller: at XXXL the
        // glyphs touched both edges and the progress line crossed the hand (design check, stage 7 B).
        let height = max(
            CGFloat(SpacingToken.readingPillHeight.value),
            ceil(UIFont.preferredFont(forTextStyle: .caption1).lineHeight) + 2 * CGFloat(SpacingToken.sm.value))
        let line = CGFloat(SpacingToken.readingPillProgress.value)
        let inset = CGFloat(SpacingToken.lg.value)
        let width = progressLine.widthAnchor.constraint(equalToConstant: 0)
        progressWidth = width
        NSLayoutConstraint.activate([
            backdrop.leadingAnchor.constraint(equalTo: leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: trailingAnchor),
            backdrop.topAnchor.constraint(equalTo: topAnchor),
            backdrop.bottomAnchor.constraint(equalTo: bottomAnchor),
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
            progressTrack.leadingAnchor.constraint(equalTo: progressLine.leadingAnchor),
            progressTrack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            progressTrack.bottomAnchor.constraint(equalTo: progressLine.bottomAnchor),
            progressTrack.heightAnchor.constraint(equalToConstant: line),
        ])
        restyle()
        registerForTraitChanges(Theme.colorTraits) { (view: ReadingPillView, _) in view.restyle() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The site's colour and the label's colour, for the appearance, the contrast and the glass the
    /// Design Options chose; called again when any of them changes. The glass follows by itself.
    func restyle() {
        backdrop.isPrivate = isPrivate
        let glass = Theme.chromeTint(isPrivate: isPrivate, followsGlassOption: false)
        let site = isPrivate ? nil : siteColor
        let ink = site.flatMap { PillInk.label(on: $0, glass: glass, appearance: traitCollection.designAppearance) }
        if let site, ink != nil {
            siteTint.backgroundColor = UIColor(
                red: site.red, green: site.green, blue: site.blue, alpha: PillInk.siteTintAlpha)
            siteTint.isHidden = false
        } else {
            siteTint.isHidden = true
        }
        let label = ink.map { PillInk.color($0).uiColor } ?? Theme.uiColor(.primary)
        for view in [privateIcon, lockIcon] { view.tintColor = label }
        privateLabel.textColor = label
        hostLabel.textColor = label
        stalledLabel.textColor = label
        // The progress line stays the accent (owner, 2026-11-14 and 2026-11-15); on a site's colour,
        // where the accent may vanish, the label's colour.
        progressLine.backgroundColor = ink == nil ? accentColor : label
        progressTrack.isHidden = progressLine.isHidden || ink != nil
    }

    /// The theme's accent, for the progress line.
    var accentColor: UIColor = Theme.uiColor(.tertiary) {
        didSet { restyle() }
    }

    /// A capsule: half its height (DESIGN.md, Shapes, `full`).
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        siteTint.layer.cornerRadius = bounds.height / 2
        progressLine.layer.cornerRadius = progressLine.bounds.height / 2
        progressTrack.layer.cornerRadius = progressTrack.bounds.height / 2
        progressWidth?.constant = max(0, bounds.width - 2 * CGFloat(SpacingToken.lg.value)) * progress
    }

    /// `secure`: an https page opened without a certificate exception (the toolbar's own test).
    /// `siteColor`: the page's colour (`SiteColor.tint`), worn only where a label reads on it
    /// (`PillInk`); a private tab never gets one. `progress` is the load's share done, or nil when it
    /// is not loading. `stalled`: the load made no progress for 15 s, and the pill says so. `spokenMode`
    /// is the page's mode for VoiceOver only, empty for smart focus; the pill shows none.
    func update(
        url: URL?, isSecure secure: Bool, isPrivate: Bool, progress: Double?, stalled: Bool = false,
        siteColor: SiteColor?, spokenMode: String
    ) {
        privateIcon.isHidden = !isPrivate
        privateLabel.isHidden = !isPrivate
        self.isPrivate = isPrivate
        self.siteColor = siteColor
        isSecure = secure
        lockIcon.image = UIImage(systemName: secure ? "lock.fill" : "exclamationmark.triangle.fill")
        lockIcon.isHidden = url == nil
        hostLabel.text = url.map { URLResolver.displayHost($0) } ?? AppInfo.displayName
        restyle()
        stalledLabel.isHidden = !stalled || progress == nil
        progressLine.isHidden = progress == nil
        progressTrack.isHidden = progress == nil || !siteTint.isHidden
        self.progress = min(1, max(0.05, progress ?? 0))
        setNeedsLayout()
        // One sentence for VoiceOver instead of separate icons.
        var parts: [String] = []
        if isPrivate { parts.append(String(localized: "Private Tab")) }
        parts.append(hostLabel.text ?? "")
        if url != nil { parts.append(secure ? String(localized: "Secure") : String(localized: "Not secure")) }
        if progress != nil {
            parts.append(stalledLabel.isHidden ? String(localized: "Loading") : stalledLabel.text ?? "")
        }
        if !spokenMode.isEmpty { parts.append(String(localized: "\(spokenMode) mode")) }
        accessibilityLabel = parts.joined(separator: ", ")
    }

    /// The "Still loading" note is on.
    var isShowingStalledNote: Bool { !stalledLabel.isHidden }

    /// Fades in or out; the state machine says which.
    func setShown(_ shown: Bool) {
        UIView.animate(withDuration: shown ? 0.25 : 0.4) { self.alpha = shown ? 1 : 0 }
    }
}

/// Transient centered message ("Dragging — click to drop", "Bookmarked", …), on the chrome's glass with its edge
/// (`ChromeBackdropView`): over a white page in Light it had lost its capsule (stage 7 audit, L5).
final class ToastView: UIView {
    private let label = UILabel()
    private let backdrop = ChromeBackdropView()
    private var hideWorkItem: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        alpha = 0
        layer.cornerCurve = .continuous
        // Not clipped: the surface's shadow in Light falls outside it.
        clipsToBounds = false
        backdrop.translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textColor = Theme.uiColor(.primary)
        label.font = .preferredFont(forTextStyle: .callout)
        label.textAlignment = .center
        label.numberOfLines = 0
        addSubview(backdrop)
        addSubview(label)
        NSLayoutConstraint.activate([
            backdrop.leadingAnchor.constraint(equalTo: leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: trailingAnchor),
            backdrop.topAnchor.constraint(equalTo: topAnchor),
            backdrop.bottomAnchor.constraint(equalTo: bottomAnchor),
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
        if UIAccessibility.isReduceMotionEnabled {
            // A fade only, as DESIGN.md asks under Reduce Motion (stage 7 audit, M2).
            transform = .identity
            UIView.animate(withDuration: 0.25) { self.alpha = 1 }
        } else {
            transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.5) {
                self.alpha = 1
                self.transform = .identity
            }
        }
        let item = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.4) { self?.alpha = 0 }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }
}

/// The chrome's surface for the UIKit chrome that floats over the page (the reading pill and toasts),
/// a capsule: the UIKit side of `chromeSurface`. The system's glass with the chrome's tint (never the
/// Design Options' lighter one: here the tint alone carries the text), a `hairline` edge
/// (`hairline-contrast`, 2 pt, under Increase Contrast), `chrome-opaque` or `surface-private` under
/// Reduce Transparency, and in Light the `shadow-chrome` shadow.
///
/// It is UIKit, not SwiftUI's surface in a hosting controller outside the view controller tree: that
/// rendered the same grey and is the less usual setup. Over a white page in Dark the pill and the toast
/// read lighter than the toolbar (#757575 against #3A3A3A), with the scheme pinned or not (DESIGN.md,
/// Colors).
final class ChromeBackdropView: UIView {
    private let glass = UIVisualEffectView(effect: nil)

    /// A private tab's chrome takes the private grey (DESIGN.md, Private browsing).
    var isPrivate = false {
        didSet { if oldValue != isPrivate { restyle() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        glass.frame = bounds
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glass.clipsToBounds = true
        glass.layer.cornerCurve = .continuous
        addSubview(glass)
        layer.cornerCurve = .continuous
        restyle()
        registerForTraitChanges(Theme.colorTraits) { (view: ChromeBackdropView, _) in view.restyle() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(restyle), name: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
            object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = bounds.height / 2
        layer.cornerRadius = radius
        glass.layer.cornerRadius = radius
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
    }

    @objc private func restyle() {
        let traits = traitCollection
        if UIAccessibility.isReduceTransparencyEnabled {
            glass.effect = nil
            glass.backgroundColor = Theme.uiColor(isPrivate ? .surfacePrivate : .chromeOpaque)
        } else {
            let effect = UIGlassEffect(style: .regular)
            effect.tintColor = Theme.uiColor(Theme.chromeTint(isPrivate: isPrivate, followsGlassOption: false))
            glass.effect = effect
            glass.backgroundColor = .clear
        }
        layer.borderColor = Theme.cgColor(.hairline, for: traits)
        layer.borderWidth = traits.increasedContrast ? 2 : 1
        let light = traits.designAppearance == .light
        layer.shadowColor = Theme.cgColor(.shadowChrome, for: traits)
        layer.shadowOpacity = light ? 1 : 0
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 6)
    }
}
