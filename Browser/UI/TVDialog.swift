//
//  TVDialog.swift
//  Browser
//
//  An alert and list to choose from drawn in SwiftUI: the fallback design, unused by default. The
//  app asks its questions with tvOS's own alert, which looks and behaves exactly like Safari's,
//  and a phone presses its buttons through `SystemAlertPress` (docs/remote.md, The screen list).
//  This one was every dialog for a day (0a3e469), while a phone's press on a system alert did
//  nothing (docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md); it stays, with
//  `DialogLayout`'s tests, for a tvOS that drops the private path: its buttons are SwiftUI
//  buttons, which a phone presses like any other.
//
//  What tvOS's alert did is kept (`DialogLayout`): where the buttons sit, which one holds focus at
//  the start, Menu as Cancel, a text field first. The action runs once the dialog has gone, as a
//  UIKit alert's handler did. The phone's Back answers Cancel (`PhoneScreen.back`).
//
//  From UIKit: `present(TVDialog(...))`. From SwiftUI: `.tvDialog(isPresented:) { TVDialog(...) }`.
//

import BrowserCore
import BrowserRemote
import SwiftUI
import UIKit

struct TVDialog {
    struct Action {
        let title: String
        let role: DialogRole
        let identifier: String?
        /// Gets the text fields' values, in order.
        let handler: ([String]) -> Void

        /// `identifier` is for the app's own words only: the phone lists a control with one even
        /// while a private tab is on screen (`RemoteScreen.listing`), so a choice whose title came
        /// from a page has none. A destructive action's ends with `.destructive`, which the phone
        /// shows in red.
        init(
            _ title: String, role: DialogRole = .plain, identifier: String? = nil, handler: @escaping () -> Void = {}
        ) {
            self.init(title, role: role, identifier: identifier, values: { _ in handler() })
        }

        init(
            _ title: String, role: DialogRole = .plain, identifier: String? = nil, values: @escaping ([String]) -> Void
        ) {
            self.title = title
            self.role = role
            self.identifier = identifier
            self.handler = values
        }

        static func cancel(_ title: String = String(localized: "Cancel"), handler: @escaping () -> Void = {})
            -> Action
        {
            Action(title, role: .cancel, handler: handler)
        }

        /// What the phone and agent access find it by.
        var accessibilityID: String? {
            switch role {
            case .cancel: return identifier ?? "dialog.cancel"
            case .destructive:
                let id = identifier ?? "dialog"
                return id.hasSuffix(AgentSnapshot.destructiveSuffix) ? id : id + AgentSnapshot.destructiveSuffix
            case .plain: return identifier
            }
        }
    }

    struct Field {
        var placeholder: String
        var text = ""
        var isSecure = false
        /// No capitalisation or autocorrection (addresses, user names, rules).
        var isLiteral = false
        var keyboard: UIKeyboardType = .default
        var contentType: UITextContentType?
        var identifier: String?
    }

    var title: String?
    var message: String?
    /// A list to choose from (an action sheet): the buttons stack whatever their number.
    var isList = false
    var fields: [Field] = []
    var actions: [Action]
    /// The action focus starts on, as `UIAlertController.preferredAction` did.
    var preferred: Int?

    var layout: DialogLayout {
        DialogLayout(
            roles: actions.map(\.role), isList: isList, preferred: preferred, hasFields: !fields.isEmpty)
    }

    /// The controller on top of the scene's window, which a dialog from SwiftUI presents over.
    static func topController() -> UIViewController? {
        var top = SceneDelegate.window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }
}

extension UIViewController {
    func present(_ dialog: TVDialog) {
        present(TVDialogHost(dialog), animated: true)
    }
}

/// Shows a dialog over everything else, the page or panel under it dimmed but visible.
final class TVDialogHost: UIHostingController<TVDialogView> {
    private let dialog: TVDialog
    private var answered = false
    /// Called once the dialog is gone, answered or not (the SwiftUI presenter's binding).
    var onGone: (() -> Void)?

    init(_ dialog: TVDialog) {
        self.dialog = dialog
        let relay = TVDialogRelay()
        super.init(rootView: TVDialogView(dialog: dialog) { relay.answer?($0, $1) })
        relay.answer = { [weak self] index, values in self?.answer(index, values: values) }
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
        view.backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The phone's Back: Cancel's answer; a dialog without Cancel just closes.
    func cancel() {
        answer(dialog.layout.menu, values: [])
    }

    private func answer(_ index: Int?, values: [String]) {
        guard !answered else { return }
        answered = true
        let handler = index.map { dialog.actions[$0].handler }
        let done = { [onGone] in
            handler?(values)
            onGone?()
        }
        guard presentingViewController != nil else { return done() }
        dismiss(animated: true, completion: done)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Closed from outside (a profile switch, Home from the phone): unanswered, as a UIKit
        // alert dismissed with its presenter was. The keyboard a text field opens covers the
        // dialog without closing it.
        guard !answered, isBeingDismissed || presentingViewController == nil || presentedViewController == nil
        else { return }
        answered = true
        onGone?()
    }
}

private final class TVDialogRelay {
    var answer: ((Int?, [String]) -> Void)?
}

struct TVDialogView: View {
    let dialog: TVDialog
    let answer: (Int?, [String]) -> Void

    private enum Target: Hashable {
        case field(Int)
        case button(Int)
    }

    @State private var values: [String]
    @FocusState private var focus: Target?

    init(dialog: TVDialog, answer: @escaping (Int?, [String]) -> Void) {
        self.dialog = dialog
        self.answer = answer
        _values = State(initialValue: dialog.fields.map(\.text))
    }

    private var layout: DialogLayout { dialog.layout }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 24) {
                if let title = dialog.title, !title.isEmpty {
                    Text(verbatim: title)
                        .font(.system(size: 38, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                if let message = dialog.message, !message.isEmpty {
                    Text(verbatim: message)
                        .font(.system(size: 29))
                        .foregroundStyle(.secondary)
                        .lineLimit(12)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(dialog.fields.indices, id: \.self) { index in
                    field(index)
                }
                buttons
                    .padding(.top, dialog.fields.isEmpty ? 6 : 30)
            }
            .padding(44)
            .frame(width: 600)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 56, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("dialog")
        }
        .defaultFocus($focus, layout.focus.map(Target.button) ?? .field(0))
        // Always taken, so Menu never reaches what is under the dialog.
        .onExitCommand {
            if let menu = layout.menu { answer(menu, values) }
        }
    }

    @ViewBuilder
    private func field(_ index: Int) -> some View {
        let spec = dialog.fields[index]
        Group {
            if spec.isSecure {
                SecureField(spec.placeholder, text: $values[index])
            } else {
                TextField(spec.placeholder, text: $values[index])
                    .keyboardType(spec.keyboard)
            }
        }
        .textContentType(spec.contentType)
        .autocorrectionDisabled(spec.isLiteral)
        .textInputAutocapitalization(spec.isLiteral ? .never : nil)
        // The keyboard's Next goes on to the next field, as a UIKit alert's fields did.
        .submitLabel(index < dialog.fields.count - 1 ? .next : .done)
        .onSubmit {
            if index < dialog.fields.count - 1 { focus = .field(index + 1) }
        }
        .focused($focus, equals: .field(index))
        // The phone lists a field by its label, never its value (`RemoteScreen.listing`).
        .accessibilityLabel(spec.placeholder)
        .accessibilityIdentifier(spec.identifier ?? "dialog.field")
    }

    @ViewBuilder
    private var buttons: some View {
        if layout.isHorizontal {
            // Side by side buttons keep one height when a title wraps.
            HStack(spacing: 24) {
                ForEach(layout.order, id: \.self, content: button)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else if dialog.isList, dialog.actions.count > 6 {
            // A page's long <select>: focus scrolls the list.
            ScrollView {
                VStack(spacing: 16) { ForEach(layout.order, id: \.self, content: button) }
                    .padding(.vertical, 20)
            }
            .frame(maxHeight: 640)
        } else {
            VStack(spacing: 16) {
                ForEach(layout.order, id: \.self, content: button)
            }
        }
    }

    private func button(_ index: Int) -> some View {
        let action = dialog.actions[index]
        let role: ButtonRole? =
            switch action.role {
            case .plain: nil
            case .cancel: .cancel
            case .destructive: .destructive
            }
        return Button(role: role) {
            answer(index, values)
        } label: {
            Text(verbatim: action.title)
                .font(.system(size: 29, weight: index == dialog.preferred ? .semibold : .medium))
                .lineLimit(2)
                .frame(maxWidth: .infinity, maxHeight: layout.isHorizontal ? .infinity : nil)
        }
        .focused($focus, equals: .button(index))
        .accessibilityIdentifier(action.accessibilityID ?? "")
    }
}

extension View {
    /// A `TVDialog` while `isPresented` is true; `make` is asked when it is shown, and a nil
    /// answer shows nothing. `isPresented` turns false once the dialog has gone, after the
    /// action ran, as with SwiftUI's own `.alert`.
    func tvDialog(isPresented: Binding<Bool>, _ make: @escaping () -> TVDialog?) -> some View {
        modifier(TVDialogPresenter(isPresented: isPresented, make: make))
    }
}

private struct TVDialogPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let make: () -> TVDialog?
    @State private var shown = WeakDialog()

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented, initial: true) { _, presented in
                presented ? present() : shown.host?.closeUnanswered()
            }
    }

    private func present() {
        guard shown.host == nil, let dialog = make(), let top = TVDialog.topController() else {
            if shown.host == nil { isPresented = false }
            return
        }
        let host = TVDialogHost(dialog)
        let binding = $isPresented
        let box = shown
        host.onGone = {
            box.host = nil
            binding.wrappedValue = false
        }
        shown.host = host
        top.present(host, animated: true)
    }
}

private final class WeakDialog {
    weak var host: TVDialogHost?
}

extension TVDialogHost {
    /// The presenter's binding turned false: close without an answer.
    fileprivate func closeUnanswered() {
        guard presentingViewController != nil, !isBeingDismissed else { return }
        dismiss(animated: true)
    }
}
