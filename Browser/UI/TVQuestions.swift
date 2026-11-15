//
//  TVQuestions.swift
//  Browser
//
//  Asks the TV's questions about code from elsewhere (TVQuestionViews.swift), one at a time, over
//  whatever is on screen: when a profile's browser appears, when a locked profile opens, when the
//  block lists find a list added by address with trusted rules nobody was asked about, and when
//  My Filters from the phone bring such rules. Nothing is asked behind the locked picker; the
//  question waits for the profile to open. Every one is the TV's alone, and so are the install
//  sheets (`tvOnlyQuestion`): while any is up the phones' commands answer `busy`.
//

import BrowserCore
import SwiftUI
import UIKit

@MainActor
final class TVQuestions {
    static let shared = TVQuestions()

    private weak var browser: BrowserViewController?
    private weak var shown: UIViewController?
    private var shownIsTVOnly = false
    /// A question on screen is the TV's alone (one of these, or an install sheet): the phones'
    /// commands answer `busy` meanwhile (`PhoneRemote.perform`). Read from what is on screen, so a
    /// question something else closed (a profile switch, a deep link) never leaves the phones
    /// refused; it is asked again at the next chance.
    var isAskingTVOnly: Bool {
        (shownIsTVOnly && shown?.presentingViewController != nil) || sheets.contains { $0.view?.window != nil }
    }
    /// A view inside each install sheet made so far (`tvOnlyQuestion`): a sheet is up while its
    /// view is in a window.
    private var sheets: [WeakView] = []

    private struct WeakView {
        weak var view: UIView?
    }

    /// An install sheet's marker view was made.
    fileprivate func track(_ view: UIView) {
        sheets.removeAll { $0.view == nil }
        sheets.append(WeakView(view: view))
    }
    private var observing = false
    /// The browser the restored add-ons were answered Not Now in. A profile's browser is made anew
    /// each time the profile opens, so they are asked about again then, and not before: the ask
    /// that follows every answer showed the question again at once.
    private weak var laterIn: BrowserViewController?

    private init() {}

    /// Asks what waits, if nothing is asked now. True when a question was presented; call it
    /// before presenting anything else of one's own (the Remote Controls Guide), so the two do not
    /// race.
    @discardableResult
    func ask(in browser: BrowserViewController) -> Bool {
        self.browser = browser
        observe()
        guard shown?.presentingViewController == nil, !ProfileLockState.isLocked, browser.viewIfLoaded?.window != nil
        else { return false }
        let library = BlocklistLibrary.shared
        if let question = library.trustedRulesQuestion {
            let profile = ProfileContext.current.id
            let id = question.list.id
            present(
                TrustedRulesQuestionView(source: .list(question.list), rules: question.rules) { [weak self] allowed in
                    self?.close {
                        guard ProfileContext.current.id == profile else { return }
                        BlocklistLibrary.shared.answerTrustedRules(allowed, for: id)
                    }
                }, in: browser, tvOnly: true)
            Diagnostics.log(.storage, "Block list \(id): the TV asks about its \(question.rules) trusted rules")
            return true
        }
        if let rules = library.myFiltersQuestion {
            let profile = ProfileContext.current.id
            present(
                TrustedRulesQuestionView(source: .myFilters, rules: rules.count) { [weak self] allowed in
                    self?.close {
                        guard ProfileContext.current.id == profile else { return }
                        BlocklistLibrary.shared.answerMyFiltersTrustedRules(allowed, rules: rules)
                    }
                }, in: browser, tvOnly: true)
            Diagnostics.log(.storage, "My Filters: the TV asks about \(rules.count) trusted rules from the phone")
            return true
        }
        let scripts = UserscriptLibrary.shared.heldScripts
        let extensions = ExtensionLibrary.shared.heldExtensions
        guard !scripts.isEmpty || !extensions.isEmpty, laterIn !== browser else { return false }
        let rows =
            scripts.map { record in
                let metadata = UserscriptLibrary.shared.load(record)?.metadata
                return RestoredAddOnRow(
                    id: record.id, name: record.name, version: record.version, isExtension: false,
                    patterns: (metadata?.matches ?? []) + (metadata?.includes ?? []))
            }
            + extensions.map { record in
                RestoredAddOnRow(
                    id: record.id, name: record.name, version: record.version, isExtension: true,
                    patterns: ExtensionLibrary.shared.load(record.id)?.manifest.hostPermissions ?? [])
            }
        let profile = ProfileContext.current.id
        let shown = Set(scripts.map(\.id)).union(extensions.map(\.id))
        present(
            RestoredAddOnsQuestionView(addOns: rows) { [weak self, weak browser] answer in
                if answer == .later { self?.laterIn = browser }
                self?.close {
                    guard ProfileContext.current.id == profile else { return }
                    Self.answerRestored(answer, shown)
                }
            }, in: browser, tvOnly: true)
        Diagnostics.log(
            .storage, "The TV asks about \(scripts.count) restored userscripts and \(extensions.count) extensions")
        return true
    }

    /// Install switches each held add-on the question listed (`shown`) on as the backup or the
    /// other TV had it; Don't Install removes them as Delete does; Not Now leaves them waiting for
    /// the next time the profile opens.
    private static func answerRestored(_ answer: RestoredAddOnsAnswer, _ shown: Set<String>) {
        let scripts = UserscriptLibrary.shared
        let extensions = ExtensionLibrary.shared
        switch answer {
        case .install:
            Diagnostics.log(.storage, "Restored add-ons installed on the TV")
            scripts.releaseHeld(shown)
            extensions.releaseHeld(shown)
        case .discard:
            Diagnostics.log(.storage, "Restored add-ons removed on the TV")
            for record in scripts.heldScripts where shown.contains(record.id) { scripts.remove(record.id) }
            for record in extensions.heldExtensions where shown.contains(record.id) { extensions.remove(record.id) }
        case .later:
            Diagnostics.log(.storage, "Restored add-ons left waiting")
        }
    }

    private func present<Content: View>(_ view: Content, in browser: BrowserViewController, tvOnly: Bool) {
        let host = UIHostingController(rootView: view)
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        host.view.backgroundColor = .clear
        shown = host
        shownIsTVOnly = tvOnly
        PhoneScreen.top(of: browser).present(host, animated: true)
    }

    private func close(then: @escaping () -> Void) {
        shownIsTVOnly = false
        guard let shown, shown.presentingViewController != nil else {
            self.shown = nil
            return then()
        }
        shown.dismiss(animated: true) { [weak self] in
            self?.shown = nil
            then()
            // A second list may be waiting.
            if let browser = self?.browser { self?.ask(in: browser) }
        }
    }

    /// The block lists post when a list's trusted rules are found or answered.
    private func observe() {
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(
            forName: BlocklistLibrary.trustedRulesDidChange, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                guard let browser = TVQuestions.shared.browser else { return }
                TVQuestions.shared.ask(in: browser)
            }
        }
    }
}

/// Marks a question that is the TV's alone but not presented by `TVQuestions` (the userscript and
/// extension install sheets): while the view is in a window the phones' commands answer `busy`,
/// and with `tvOnly.` button identifiers no phone lists or presses its buttons.
private struct TVOnlyQuestionMarker: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        TVQuestions.shared.track(view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

extension View {
    /// This view is a question only the Siri Remote answers (`TVOnlyQuestionMarker`).
    func tvOnlyQuestion() -> some View {
        background(TVOnlyQuestionMarker())
    }
}
