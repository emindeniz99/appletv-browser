//
//  PageEntryViewController.swift
//  Browser
//
//  The native prompt for a page's text field or sign-in form. WebKit draws the page's own fields
//  and never gives them focus on tvOS, so the browser asks for the values here and writes them
//  into the page. The prompt names the page's site, and its fields tell AutoFill which site that
//  is (see SiteBoundTextField).
//

import BrowserCore
import UIKit
import os

final class PageEntryViewController: UIViewController {

    struct Field {
        var text = ""
        var placeholder: String
        var contentType: UITextContentType?
        var keyboardType: UIKeyboardType = .default
        var isSecure = false
        /// No capitalisation or autocorrection (addresses, user names, passwords).
        var isLiteral = false
        /// What goes into the page for the typed text, or nil when the page's field would drop
        /// it (a date field takes only its own form: `DateFieldText`). The prompt then stays open
        /// and shows `hint`.
        var check: ((String) -> String?)?
        var hint = ""
    }

    private let heading: String
    private let site: URL?
    private let fields: [Field]
    private let primaryTitle: String
    /// The values in field order, and whether the user asked to submit the form.
    private let onFinish: ([String], Bool) -> Void
    private var textFields: [SiteBoundTextField] = []
    /// Shown under the fields when a value fails its field's `check`.
    private let hintLabel = UILabel()
    /// Go, the primary button: where Down from the fields goes. The fields are as wide as the
    /// prompt, and the focus engine took the button under their middle, Done, which fills the
    /// field without submitting it (first-time walkthrough, 2026-12-16). A focus guide across the
    /// gap, and one over the buttons' row, did not win that move in the simulator, so
    /// `shouldUpdateFocus` turns it to Go.
    private weak var goButton: UIButton?
    /// Set while focus is being moved to Go, for `preferredFocusEnvironments`.
    private var focusingGo = false

    init(title: String, site: URL?, fields: [Field], primaryTitle: String, onFinish: @escaping ([String], Bool) -> Void)
    {
        self.heading = title
        self.site = AutoFillSite.origin(of: site)
        self.fields = fields
        self.primaryTitle = primaryTitle
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // A content panel, so it is solid like Settings and the other panels (PanelBackground, which is `Theme.backdrop`):
        // the page does not show through, whatever it is or whichever accessibility setting.
        view.backgroundColor = Theme.uiColor(.neutral)

        let titleLabel = UILabel()
        titleLabel.text = heading
        titleLabel.font = .preferredFont(forTextStyle: .title3)
        titleLabel.textColor = Theme.uiColor(.primary)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2

        textFields = fields.map(makeTextField)
        let primary = makeButton(primaryTitle, id: "pageEntry.primary") { [weak self] in self?.finish(submit: true) }
        goButton = primary
        let buttons = UIStackView(arrangedSubviews: [
            primary,
            makeButton(String(localized: "Done"), id: "pageEntry.done") { [weak self] in self?.finish(submit: false) },
            makeButton(String(localized: "Cancel"), id: "pageEntry.cancel") { [weak self] in
                self?.dismiss(animated: true)
            },
        ])
        buttons.axis = .horizontal
        buttons.spacing = 40
        buttons.distribution = .fillEqually

        hintLabel.font = .preferredFont(forTextStyle: .callout)
        hintLabel.textColor = Theme.uiColor(.warning)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        hintLabel.isHidden = true
        hintLabel.accessibilityIdentifier = "pageEntry.hint"

        let stack = UIStackView(arrangedSubviews: [titleLabel, makeSiteRow()] + textFields + [hintLabel, buttons])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 30
        stack.setCustomSpacing(50, after: stack.arrangedSubviews[1])
        stack.setCustomSpacing(60, after: textFields.last ?? titleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.widthAnchor.constraint(equalToConstant: 960),
        ])
    }

    /// Down from a field onto Done or Cancel goes to Go instead. Right and Left along the buttons
    /// and Up from them move as before.
    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        guard context.previouslyFocusedView is UITextField, context.focusHeading.contains(.down),
            let next = context.nextFocusedView as? UIButton, let goButton, next !== goButton
        else { return super.shouldUpdateFocus(in: context) }
        // The engine asks again for each candidate it falls back to; one move to Go is enough.
        // A second one, run after the first had cleared the flag, put focus back on the field.
        guard !focusingGo else { return false }
        focusingGo = true
        DispatchQueue.main.async { [weak self] in
            self?.setNeedsFocusUpdate()
            self?.updateFocusIfNeeded()
            self?.focusingGo = false
        }
        return false
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if focusingGo, let goButton { return [goButton] }
        return [textFields.first { ($0.text ?? "").isEmpty } ?? textFields.first].compactMap { $0 }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) {
            dismiss(animated: true)
        } else {
            super.pressesBegan(presses, with: event)
        }
    }

    // MARK: Phone remote

    /// The field the phone's text goes into: the focused one, else the first empty one.
    private var remoteTarget: SiteBoundTextField? {
        textFields.first { $0.isFocused } ?? textFields.first { ($0.text ?? "").isEmpty } ?? textFields.first
    }

    /// What the phone is told the TV asks for: that field's label, and whether it hides its text.
    /// Never what the field holds.
    var remoteDescription: (title: String, secure: Bool) {
        let field = remoteTarget
        let label = field?.placeholder ?? ""
        return (label.isEmpty ? heading : label, field?.isSecureTextEntry ?? false)
    }

    /// Puts the phone's `text` into that field; with `submit`, finishes as the primary button does.
    func fillFromRemote(_ text: String, submit: Bool) {
        remoteTarget?.text = text
        if submit { finish(submit: true) }
    }

    private func finish(submit: Bool) {
        var values: [String] = []
        for (field, textField) in zip(fields, textFields) {
            var value = textField.text ?? ""
            if let check = field.check {
                guard let checked = check(value) else {
                    hintLabel.text = field.hint
                    hintLabel.isHidden = false
                    UIAccessibility.post(notification: .announcement, argument: field.hint)
                    return
                }
                value = checked
            }
            values.append(value)
        }
        dismiss(animated: true) { [onFinish] in onFinish(values, submit) }
    }

    /// The page's host with a lock, or a warning on plain http, so the user sees where the
    /// values go before typing a password.
    private func makeSiteRow() -> UIView {
        // A host opened with Visit This Website Anyway is not secure either.
        let secure = AutoFillSite.isSecure(site) && !CertificateSession.exceptions.covers(site, isPrivate: false)
        let icon = UIImageView(
            image: UIImage(
                systemName: secure ? "lock.fill" : "exclamationmark.triangle.fill",
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .callout)))
        icon.tintColor = secure ? Theme.uiColor(.primary) : Theme.uiColor(.warning)
        let label = UILabel()
        let host = AutoFillSite.displayHost(of: site) ?? String(localized: "Unknown site")
        label.text = secure ? host : String(localized: "\(host) — Not Secure")
        label.font = .preferredFont(forTextStyle: .callout)
        label.textColor = secure ? Theme.uiColor(.primary) : Theme.uiColor(.warning)
        label.lineBreakMode = .byTruncatingHead
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = 14
        row.alignment = .center
        let wrapper = UIStackView(arrangedSubviews: [row])
        wrapper.alignment = .center
        wrapper.axis = .vertical
        return wrapper
    }

    private func makeTextField(_ field: Field) -> SiteBoundTextField {
        let textField = SiteBoundTextField()
        // Only sign-in fields name the site; a search box should not be offered passwords.
        let credentialTypes: [UITextContentType] = [.username, .password, .newPassword, .oneTimeCode]
        textField.site = field.contentType.map(credentialTypes.contains) == true ? site : nil
        textField.text = field.text
        textField.placeholder = field.placeholder
        textField.textContentType = field.contentType
        textField.keyboardType = field.keyboardType
        textField.isSecureTextEntry = field.isSecure
        if field.isLiteral || field.isSecure {
            textField.autocapitalizationType = .none
            textField.autocorrectionType = .no
        }
        textField.font = .preferredFont(forTextStyle: .headline)
        return textField
    }

    private func makeButton(_ title: String, id: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.accessibilityIdentifier = id
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        return button
    }
}

/// A text field that tells the system keyboard which website it belongs to. UIKit's keyboard
/// asks its text input for `_autofillContext` and reads `_WebViewURL` from it to pick the saved
/// logins for that site; WebKit's own content view answers the same way on iOS. The selector and
/// keys are private API, present in tvOS 27.2's UIKitCore. If a tvOS release stops asking, the
/// field still has its text content type and AutoFill simply falls back to unmatched logins.
final class SiteBoundTextField: UITextField {
    /// The page's origin (`AutoFillSite.origin`), or nil to bind to no site.
    var site: URL?

    private static let log = Logger(subsystem: ProfileStorage.bundleID, category: "autofill")

    @objc(_autofillContext) var autofillContext: NSDictionary? {
        Self.log.debug(
            "Keyboard read the AutoFill context of a \(self.textContentType?.rawValue ?? "plain", privacy: .public) field"
        )
        guard let site else { return nil }
        // The keys WebKit's WKContentView puts in its own context (WebKit, WKContentViewInteraction.mm).
        return [
            "_WKAutofillContextVersion": 2,
            "_acceptsLoginCredentials": true,
            "_WebViewURL": site,
        ]
    }
}
