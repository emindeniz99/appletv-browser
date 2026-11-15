//
//  PDFReaderViewController.swift
//  Browser
//
//  The PDF reader: a PDF link's document, one page at a time, over the page the link was on
//  (docs/engine.md, PDFs). CoreGraphics draws each page (`CGPDFDocument`), as C47 planned:
//  PDFKit's `PDFDocument` reads a file on tvOS 27.2, but its `PDFView` stops the app as it is
//  made (it sends `-[UIEditMenuInteraction initWithDelegate:]`, which tvOS lacks), and Apple's
//  documentation lists no tvOS for PDFKit. There is no text selection or find.
//
//  The remote (docs/remote-controls.md): Right and Down the next page, Left and Up the previous
//  one; Up at the first page raises the toolbar and Left there opens the sidebar (`PDFPageTurn`).
//  Select zooms the page to twice its fitted size and back; while zoomed, a swipe moves around
//  the page. Back closes the reader onto the page and Play/Pause raises the toolbar, both through
//  the browser, as on any page.
//

import BrowserCore
import UIKit

/// Where the reader stood in normal tabs' documents (`PDFPlaces`): memory only, for the app's run,
/// emptied when another profile opens. Private tabs keep theirs in `PrivateSession`.
enum PDFReaderSession {
    static var places = PDFPlaces()
    /// The crash marker the last run left (`PDFOpeningMarker`): the document that stopped the app
    /// in its tab, which that tab does not open again in this run.
    static var crashed: PDFOpening?
}

final class PDFReaderViewController: UIViewController {
    /// What the reader asks of the browser.
    struct Actions {
        /// The page shown, from 0, to keep as the document's place.
        var pageChanged: (Int) -> Void
        var raiseToolbar: () -> Void
        var openSidebar: () -> Void
        /// CoreGraphics could not open the file, or it is one the reader does not open.
        var failed: (Failure) -> Void
    }

    enum Failure {
        /// Locked with a password.
        case locked
        /// CoreGraphics made no document of it, or found no pages.
        case unreadable
        /// More than `PDFResponse.maximumPages`.
        case tooManyPages
    }

    private let document: OpenDocument
    private let tabID: UUID
    private let isPrivate: Bool
    private let startPage: (Int) -> Int
    private let actions: Actions
    private let surface = ReaderSurface()
    private let pageView = UIImageView()
    private let badge = ChromeBackdropView()
    private let badgeLabel = UILabel()
    private var hideBadge: DispatchWorkItem?
    private var pdf: CGPDFDocument?
    private var documentTitle = ""
    private var pageCount = 0
    private var page = 0
    private var isZoomed = false
    /// The bounds the page was last drawn for, so a new size draws it again.
    private var drawnFor = CGSize.zero
    /// The crash marker is on disk: CoreGraphics has the file and has not drawn a page yet.
    private var isMarked = false
    private lazy var pan: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        pan.isEnabled = false
        return pan
    }()

    /// `startPage` gets the page count and answers the page to open at, from 0.
    init(
        document: OpenDocument, tabID: UUID, isPrivate: Bool, startPage: @escaping (Int) -> Int, actions: Actions
    ) {
        self.document = document
        self.tabID = tabID
        self.isPrivate = isPrivate
        self.startPage = startPage
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        view = surface
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        surface.backgroundColor = Theme.uiColor(.neutral)
        surface.clipsToBounds = true
        surface.isAccessibilityElement = true
        surface.accessibilityIdentifier = "pdf.reader"
        surface.addGestureRecognizer(pan)
        pageView.contentMode = .scaleToFill
        // A sheet on the backdrop: in Light the white page would otherwise melt into `neutral`.
        pageView.layer.shadowOpacity = 1
        pageView.layer.shadowRadius = 10
        pageView.layer.shadowOffset = CGSize(width: 0, height: 6)
        surface.addSubview(pageView)
        registerForTraitChanges(Theme.colorTraits) { (reader: PDFReaderViewController, _) in reader.restyle() }
        restyle()

        badge.isPrivate = isPrivate
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.alpha = 0
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.font = .preferredFont(forTextStyle: .callout)
        badgeLabel.adjustsFontForContentSizeCategory = true
        badgeLabel.textColor = Theme.uiColor(.primary)
        badgeLabel.textAlignment = .center
        badgeLabel.lineBreakMode = .byTruncatingMiddle
        badge.addSubview(badgeLabel)
        surface.addSubview(badge)
        let side = CGFloat(SpacingToken.gutter.value)
        let edge = CGFloat(SpacingToken.md.value)
        NSLayoutConstraint.activate([
            badge.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
            badge.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -side),
            badge.widthAnchor.constraint(lessThanOrEqualTo: surface.widthAnchor, multiplier: 0.7),
            badgeLabel.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: side),
            badgeLabel.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -side),
            badgeLabel.topAnchor.constraint(equalTo: badge.topAnchor, constant: edge),
            badgeLabel.bottomAnchor.constraint(equalTo: badge.bottomAnchor, constant: -edge),
        ])

        // CoreGraphics parses the file in the app's own process, and a broken or crafted file can stop
        // the app in there (docs/engine.md, PDFs). The marker goes to disk first, so the next launch
        // knows which document did it.
        PDFOpeningMarker.write(PDFOpening(tab: tabID, url: document.address, isPrivate: isPrivate))
        isMarked = true
        guard let provider = document.file.dataProvider, let pdf = CGPDFDocument(provider) else {
            return fail(.unreadable)
        }
        // A file encrypted only against changes opens with the empty password.
        if !pdf.isUnlocked, !pdf.unlockWithPassword("") { return fail(.locked) }
        guard pdf.numberOfPages > 0 else { return fail(.unreadable) }
        guard pdf.numberOfPages <= PDFResponse.maximumPages else { return fail(.tooManyPages) }
        self.pdf = pdf
        pageCount = pdf.numberOfPages
        documentTitle = PDFTitle.display(
            documentTitle: Self.title(of: pdf), suggestedFilename: document.suggestedFilename, url: document.address)
        page = startPage(pageCount)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard pdf != nil, surface.bounds.size != drawnFor else { return }
        let first = drawnFor == .zero
        drawnFor = surface.bounds.size
        show(page: page, announce: false, keepZoom: !first)
    }

    /// The page's shadow, a layer colour, follows the appearance by hand (`Theme.cgColor`).
    private func restyle() {
        pageView.layer.shadowColor = Theme.cgColor(.shadowChrome, for: traitCollection)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        unmark()
    }

    /// CoreGraphics is done with the file without stopping the app: it drew a page or refused it.
    private func unmark() {
        guard isMarked else { return }
        isMarked = false
        PDFOpeningMarker.clear()
    }

    private func fail(_ failure: Failure) {
        unmark()
        // After this pass: the browser takes the reader away in answer.
        DispatchQueue.main.async { [actions] in actions.failed(failure) }
    }

    /// The document's own title, from its information dictionary.
    private static func title(of pdf: CGPDFDocument) -> String? {
        guard let info = pdf.info else { return nil }
        var value: CGPDFStringRef?
        guard CGPDFDictionaryGetString(info, "Title", &value), let value,
            let text = CGPDFStringCopyTextString(value)
        else { return nil }
        return text as String
    }

    // MARK: Pages

    private func show(page target: Int, announce: Bool, keepZoom: Bool = false) {
        guard pdf != nil, target >= 0, target < pageCount else { return }
        page = target
        if !keepZoom { isZoomed = false }
        pan.isEnabled = isZoomed
        draw()
        actions.pageChanged(target)
        let position = String(localized: "Page \(target + 1) of \(pageCount)")
        badgeLabel.text = "\(documentTitle) · \(position)"
        surface.accessibilityLabel = "\(documentTitle), \(position)"
        if announce, UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: position)
        }
        showBadge()
    }

    /// Draws the page fitted to the screen, or zoomed with its top in view.
    private func draw() {
        guard let pdfPage = pdf?.page(at: page + 1) else { return }
        let box = pdfPage.getBoxRect(.cropBox)
        let rotation = PDFPageLayout.rotation(Int(pdfPage.rotationAngle))
        let shown = PDFPageLayout.displaySize(box: box.size, rotation: rotation)
        let size = PDFPageLayout.fitted(shown, in: surface.bounds.size, zoom: isZoomed ? PDFPageLayout.zoom : 1)
        guard size.width > 0 else { return }
        let format = UIGraphicsImageRendererFormat()
        format.scale = PDFPageLayout.pictureScale(for: size, screenScale: traitCollection.displayScale)
        format.opaque = true
        pageView.image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            // A page is paper: white under whatever it draws, as other readers show it.
            cg.setFillColor(CGColor(gray: 1, alpha: 1))
            cg.fill(CGRect(origin: .zero, size: size))
            // PDF space has its origin at the bottom left.
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: size.width / shown.width, y: -size.height / shown.height)
            switch rotation {
            case 90:
                cg.translateBy(x: 0, y: box.width)
                cg.rotate(by: -.pi / 2)
            case 180:
                cg.translateBy(x: box.width, y: box.height)
                cg.rotate(by: .pi)
            case 270:
                cg.translateBy(x: box.height, y: 0)
                cg.rotate(by: .pi / 2)
            default:
                break
            }
            cg.translateBy(x: -box.minX, y: -box.minY)
            cg.clip(to: box)
            cg.drawPDFPage(pdfPage)
        }
        let start = CGPoint(x: (surface.bounds.width - size.width) / 2, y: 0)
        let origin = PDFPageLayout.clampedOrigin(start, content: size, bounds: surface.bounds.size)
        pageView.frame = CGRect(origin: origin, size: size)
        unmark()
    }

    /// The title and page show on opening and after each turn, then fade, so the page is the hero.
    private func showBadge() {
        hideBadge?.cancel()
        UIView.animate(withDuration: 0.2) { self.badge.alpha = 1 }
        let item = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.4) { self?.badge.alpha = 0 }
        }
        hideBadge = item
        DispatchQueue.main.asyncAfter(deadline: .now() + MotionToken.hintVisible.value, execute: item)
    }

    // MARK: Remote

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses where !handle(press) { unhandled.insert(press) }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    private func handle(_ press: UIPress) -> Bool {
        guard pageCount > 0 else { return false }
        let arrow: PDFPageTurn.Arrow
        switch press.type {
        case .upArrow: arrow = .up
        case .downArrow: arrow = .down
        case .leftArrow, .pageUp: arrow = .left
        case .rightArrow, .pageDown: arrow = .right
        case .select:
            isZoomed.toggle()
            show(page: page, announce: false, keepZoom: true)
            return true
        default: return false
        }
        switch PDFPageTurn.action(for: arrow, page: page, pageCount: pageCount) {
        case .page(let target): show(page: target, announce: true)
        case .raiseToolbar: actions.raiseToolbar()
        case .openSidebar: actions.openSidebar()
        case .nothing: break
        }
        return true
    }

    /// The touch surface moves the zoomed page as a finger moves paper: the page follows the swipe.
    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard isZoomed else { return }
        let moved = gesture.translation(in: surface)
        gesture.setTranslation(.zero, in: surface)
        let wanted = CGPoint(x: pageView.frame.minX + moved.x, y: pageView.frame.minY + moved.y)
        pageView.frame.origin = PDFPageLayout.clampedOrigin(
            wanted, content: pageView.frame.size, bounds: surface.bounds.size)
    }
}

/// The reader's own focusable view, so the remote's presses reach the reader.
private final class ReaderSurface: UIView {
    override var canBecomeFocused: Bool { true }
}
