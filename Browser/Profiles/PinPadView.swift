//
//  PinPadView.swift
//  Browser
//
//  The PIN pad (docs/design/profiles.md, The PIN, On the TV): the profile's name, four dots and
//  the keys 1–9, 0 and ⌫, drawn by the app so nothing offers to remember or dictate the digits.
//  Focus starts on 5; Select presses a key, a keyboard's digits type directly, Play/Pause
//  deletes the last digit and Menu cancels. The fourth digit checks at once. The digits are
//  never shown, logged or read aloud: VoiceOver hears "2 of 4 digits entered".
//
//  A profile locked with a pattern (docs/design/profiles.md, The pattern) gets the same pad
//  without keys: 4 to 6 dots, filled by arrow clicks and swipes (`PatternInput`), never showing a
//  direction. Back takes a step off and leaves only with none entered.
//
//  The entry state is `PinPadModel`, so the phone remote drives the same pad digit by digit
//  through `PinPadModel.active` while it is on screen, and hears of each change through
//  `PinPadModel.onChange` (the digit count, never the digits). The pad keeps who typed each
//  symbol (`PinEntryTypists`), so a phone that asked for a switch keeps its session only when it
//  typed the right PIN itself (`rightEntryPhone`).
//

import BrowserCore
import SwiftUI
import UIKit

@Observable @MainActor
final class PinPadModel {
    enum Purpose: Hashable {
        /// Opens a profile.
        case unlock
        /// Brings a profile with a PIN back from Recently Deleted: its PIN first.
        case restore
        /// A new PIN, typed twice.
        case set
        /// The old PIN, then the new one twice.
        case change
        /// The old PIN.
        case remove
        /// The PIN before a guarded setting changes (Allowed Websites, `AllowedSitesGate`).
        case confirm
    }

    enum Step: Equatable {
        /// The PIN the profile has now.
        case current
        /// A new PIN, the first time.
        case new
        /// The new PIN again.
        case confirm
    }

    enum Message: Equatable {
        case wrong
        /// The two entries of a new PIN differed.
        case mismatch
        /// Too many wrong PINs: digits are ignored until then.
        case wait(until: Date)
    }

    /// The pad on screen, if any: what the phone remote shows and drives.
    static weak var active: PinPadModel? {
        didSet { onChange?() }
    }
    /// Called when a pad appears or goes, and after each key: the phone remote then sends its
    /// state again (`PhoneRemote`).
    static var onChange: (() -> Void)?

    /// Empty on Add Profile, whose profile has no id yet (`keep`).
    let profileID: String
    var profileName: String
    let purpose: Purpose
    private(set) var step: Step
    /// How many digits or steps are entered: all the dots, VoiceOver and the phone ever learn.
    private(set) var digitCount = 0
    private(set) var message: Message?
    /// Counts wrong entries; each change shakes the dots once.
    private(set) var rejections = 0
    private(set) var isFinished = false
    /// The profile's lock now, which the current step asks for.
    let currentLock: ProfilePIN.Lock
    /// The lock a new entry makes (Set, Change): a PIN, or a pattern of its length.
    let newLock: ProfilePIN.Lock

    /// The digits as `0`–`9`, or the pattern's steps as `U`, `D`, `L` and `R`.
    @ObservationIgnored private var entry = ""
    /// The first entry of a new PIN or pattern until it is entered again.
    @ObservationIgnored private var newPIN: String?
    /// Dropped once called, so a host it captures is not kept alive by the pad.
    @ObservationIgnored private var onFinish: ((Bool) -> Void)?
    /// Who typed each symbol of `entry`: the TV, or a phone session.
    @ObservationIgnored private var typists = PinEntryTypists()
    /// The phone session that typed every symbol of the profile's PIN when it was right, if one
    /// did; nil when the TV's remote or another phone typed any of it, or nothing was right.
    @ObservationIgnored private(set) var rightEntryPhone: Int?
    /// Where a new lock goes in place of the profile's Keychain item: Add Profile's, which keeps
    /// it until the profile is added (`NewProfileLock`). False when it was not kept.
    @ObservationIgnored private let keep: ((String, LockKind) -> Bool)?

    /// `newLock`: what Set PIN, Set Pattern or a change makes; a PIN unless said otherwise.
    /// `keep`: Set PIN or Set Pattern for a profile not added yet, which has no lock to read.
    init(
        purpose: Purpose, profileID: String, profileName: String, newLock: ProfilePIN.Lock = .pin,
        keep: ((String, LockKind) -> Bool)? = nil, onFinish: @escaping (Bool) -> Void
    ) {
        self.purpose = purpose
        self.profileID = profileID
        self.profileName = profileName
        self.onFinish = onFinish
        self.newLock = newLock
        self.keep = keep
        currentLock = keep == nil ? ProfilePIN.lock(of: profileID) ?? .pin : newLock
        step = purpose == .set ? .new : .current
        if step == .current, let wait = ProfilePIN.waitRemaining(for: profileID) {
            message = .wait(until: Date().addingTimeInterval(wait))
        }
    }

    /// The lock this step enters: the profile's own, or the new one.
    var lock: ProfilePIN.Lock { step == .current ? currentLock : newLock }

    /// Whether entries are ignored now, after too many wrong ones.
    func isWaiting(at now: Date = Date()) -> Bool {
        if case .wait(let until) = message { return now < until }
        return false
    }

    /// A digit, on a step that asks for a PIN: from the TV, or from phone session `phone`.
    func type(_ digit: Int, from phone: Int? = nil) {
        guard lock.kind == .pin, (0...9).contains(digit) else { return }
        add(String(digit), from: phone)
    }

    /// A pattern step, on a step that asks for a pattern.
    func type(_ patternStep: PatternStep, from phone: Int? = nil) {
        guard lock.kind == .pattern else { return }
        add(patternStep.rawValue, from: phone)
    }

    private func add(_ symbol: String, from phone: Int?) {
        guard !isFinished, entry.count < lock.length, !isWaiting() else { return }
        message = nil
        entry += symbol
        typists.typed(by: phone)
        digitCount = entry.count
        if entry.count == lock.length { submit() }
        Self.onChange?()
    }

    func deleteLast() {
        guard !isFinished, !entry.isEmpty else { return }
        entry.removeLast()
        typists.deletedLast()
        digitCount = entry.count
        Self.onChange?()
    }

    func cancel() { finish(false) }

    /// Profile `id`'s PIN was right on a paired phone's own lock screen: a pad here that waits to
    /// unlock `id` finishes as if it had been typed on it. False for any other pad, which stays.
    func unlockedElsewhere(_ id: String) -> Bool {
        guard !isFinished, purpose == .unlock, step == .current, profileID == id else { return false }
        finish(true)
        return true
    }

    private func submit() {
        let secret = entry
        let typedBy = typists.phone
        entry = ""
        typists.clear()
        digitCount = 0
        switch step {
        case .current:
            switch ProfilePIN.check(secret, for: profileID) {
            case .right:
                rightEntryPhone = typedBy
                switch purpose {
                case .unlock, .restore, .confirm: finish(true)
                case .remove:
                    ProfilePIN.remove(for: profileID)
                    finish(true)
                case .change, .set: step = .new
                }
            case .wrong(let wait):
                reject(wait.map { .wait(until: Date().addingTimeInterval($0)) } ?? .wrong)
            case .waiting(let wait):
                message = .wait(until: Date().addingTimeInterval(wait))
            }
        case .new:
            newPIN = secret
            step = .confirm
        case .confirm:
            let first = newPIN
            newPIN = nil
            if secret == first {
                finish(keep?(secret, newLock.kind) ?? ProfilePIN.set(secret, kind: newLock.kind, for: profileID))
            } else {
                step = .new
                reject(.mismatch)
            }
        }
    }

    private func reject(_ message: Message) {
        self.message = message
        rejections += 1
    }

    private func finish(_ done: Bool) {
        guard !isFinished else { return }
        isFinished = true
        entry = ""
        typists.clear()
        newPIN = nil
        digitCount = 0
        if Self.active === self { Self.active = nil } else { Self.onChange?() }
        let onFinish = onFinish
        self.onFinish = nil
        onFinish?(done)
    }
}

struct PinPadView: View {
    @State private var model: PinPadModel
    @FocusState private var focusedKey: Key?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum Key: Hashable {
        case digit(Int)
        case delete
    }

    /// Arrow clicks and swipes as pattern steps, with the guard against one thumb counting twice.
    @State private var patternInput = PatternInput()

    /// `onFinish(true)`: unlocked, set or removed; `false`: cancelled. `newLock`: what a new entry
    /// makes (Set, Change), a PIN unless said otherwise. `keep`: where Add Profile's new lock goes
    /// (`PinPadModel.keep`).
    init(
        purpose: PinPadModel.Purpose, profileID: String, profileName: String, newLock: ProfilePIN.Lock = .pin,
        keep: ((String, LockKind) -> Bool)? = nil, onFinish: @escaping (Bool) -> Void
    ) {
        _model = State(
            initialValue: PinPadModel(
                purpose: purpose, profileID: profileID, profileName: profileName, newLock: newLock, keep: keep,
                onFinish: onFinish)
        )
    }

    /// A pad on `model`, which its maker keeps to ask who typed the PIN (`rightEntryPhone`).
    init(model: PinPadModel) {
        _model = State(initialValue: model)
    }

    private var isPattern: Bool { model.lock.kind == .pattern }

    var body: some View {
        ZStack {
            PanelBackground()
            // At the accessibility text sizes the header grows; tighter gaps keep the bottom row of
            // keys inside the safe area (it ended 8 pt past it at XXXL).
            VStack(spacing: typeSize.isAccessibilitySize ? CGFloat(SpacingToken.sm.value) : 28) {
                header
                dots
                messageLine
                if isPattern { patternArea } else { keys }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("pin.pad")
        }
        .defaultFocus($focusedKey, .digit(5))
        .onAppear {
            PinPadModel.active = model
            focusedKey = .digit(5)
        }
        .onDisappear {
            if PinPadModel.active === model { PinPadModel.active = nil }
        }
        .onKeyPress(characters: .decimalDigits, phases: .down) { press in
            // ASCII digits only; other scripts' digits are not the PIN's.
            guard let scalar = press.characters.unicodeScalars.first, press.characters.unicodeScalars.count == 1,
                scalar.isASCII, let digit = Int(String(scalar))
            else { return .ignored }
            model.type(digit)
            return .handled
        }
        .onPlayPauseCommand { model.deleteLast() }
        // Back on a pattern takes a step off, and leaves only with none entered (Back and Menu are
        // one button on the Siri Remote); on the PIN pad it cancels.
        .onExitCommand { isPattern ? pattern(.back) : model.cancel() }
        .onChange(of: model.digitCount) { _, count in
            AccessibilityNotification.Announcement(Self.progress(count, of: model.lock)).post()
        }
    }

    // MARK: Parts

    private var header: some View {
        VStack(spacing: 12) {
            if let title {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Theme.color(.secondary))
            }
            Text(verbatim: model.profileName)
                .font(.title2)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(prompt)
                .font(.callout)
                .foregroundStyle(Theme.color(.secondary))
        }
        .accessibilityElement(children: .combine)
    }

    private var dots: some View {
        HStack(spacing: 34) {
            ForEach(0..<model.lock.length, id: \.self) { index in
                // `primary`: white dots on the Light backdrop were 1.1:1 (stage 7 audit, L11).
                Circle()
                    .strokeBorder(Theme.color(.primary), lineWidth: 3)
                    .background(Circle().fill(index < model.digitCount ? Theme.color(.primary) : Color.clear))
                    .frame(width: 34, height: 34)
            }
        }
        .keyframeAnimator(initialValue: Shake(), trigger: model.rejections) { content, shake in
            content.offset(x: shake.x).opacity(shake.opacity)
        } keyframes: { _ in
            // Reduce Motion: a fade instead of the shake.
            let amplitude: CGFloat = reduceMotion ? 0 : 26
            KeyframeTrack(\.x) {
                LinearKeyframe(amplitude, duration: 0.06)
                LinearKeyframe(-amplitude, duration: 0.1)
                LinearKeyframe(amplitude * 0.6, duration: 0.1)
                LinearKeyframe(-amplitude * 0.6, duration: 0.1)
                LinearKeyframe(0, duration: 0.08)
            }
            KeyframeTrack(\.opacity) {
                LinearKeyframe(reduceMotion ? 0.15 : 1, duration: 0.2)
                LinearKeyframe(1, duration: 0.3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(
                String(
                    localized: "profiles.pin.dots", defaultValue: "PIN",
                    comment: "PIN pad: the four dots that fill as digits are typed (VoiceOver label)"))
        )
        .accessibilityValue(Text(Self.progress(model.digitCount, of: model.lock)))
        .accessibilityIdentifier("pin.dots")
    }

    private struct Shake {
        var x: CGFloat = 0
        var opacity: Double = 1
    }

    /// The wrong-PIN line, and the countdown while the pad waits. Its height is kept so the keys
    /// never move under the focus.
    private var messageLine: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Group {
                if let text = messageText(at: context.date) {
                    Text(text)
                        .font(.body)
                        .foregroundStyle(Theme.color(.destructive))
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("pin.message")
                } else {
                    Color.clear
                }
            }
            .frame(height: 76)
        }
    }

    /// The keys on one grid, the bottom row included: 0 under 8 and ⌫ under 9, so Up and Down go
    /// straight between them (DESIGN.md, Profiles). The bottom row is one focus section the grid's
    /// width, with a hidden key in the empty place under 7: Down from 7 reaches 0, the nearest key
    /// below. With nothing under it, Down from 7 did nothing (focus audit, 2026-11-16).
    private var keys: some View {
        Grid(horizontalSpacing: 30, verticalSpacing: typeSize.isAccessibilitySize ? CGFloat(SpacingToken.md.value) : 22)
        {
            ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { digitKey($0) }
                }
            }
            // Outside a GridRow a view spans the grid; the row's spacing is the grid's, so each key
            // stays under its column.
            HStack(spacing: 30) {
                // The same size as a key, so 0 and ⌫ stay under 8 and 9; never drawn or focused.
                Button {
                } label: {
                    PinKeyLabel(content: Text(verbatim: "0"))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .disabled(true)
                .hidden()
                .accessibilityHidden(true)
                digitKey(0)
                Button {
                    model.deleteLast()
                } label: {
                    PinKeyLabel(content: Image(systemName: "delete.left"))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .focused($focusedKey, equals: .delete)
                .accessibilityLabel(
                    Text(
                        String(
                            localized: "profiles.pin.delete", defaultValue: "Delete Last Digit",
                            comment: "PIN pad: the key that deletes the last digit typed (VoiceOver label)"))
                )
                .accessibilityIdentifier("pin.key.delete")
            }
            .focusSection()
        }
        .disabled(model.isFinished)
    }

    private func digitKey(_ digit: Int) -> some View {
        Button {
            model.type(digit)
        } label: {
            PinKeyLabel(content: Text(verbatim: String(digit)))
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .focused($focusedKey, equals: .digit(digit))
        .accessibilityLabel(Text(verbatim: String(digit)))
        .accessibilityIdentifier("pin.key.\(digit)")
    }

    // MARK: Text

    private var title: String? {
        let pattern = model.newLock.kind == .pattern
        switch model.purpose {
        case .unlock: return nil
        case .confirm:
            return String(
                localized: "Change Allowed Websites",
                comment: "PIN pad's title: the PIN asked before Allowed Websites Only changes or turns off")
        case .restore:
            return String(
                localized: "profiles.restore.title", defaultValue: "Restore Profile",
                comment: "PIN pad's title: the PIN of a deleted profile, before it is restored")
        case .set where pattern:
            return String(
                localized: "profiles.pattern.set", defaultValue: "Set Pattern",
                comment: "Profile's Edit sheet and the pattern pad's title: give the profile a direction pattern")
        case .set:
            return String(
                localized: "profiles.pin.set", defaultValue: "Set PIN",
                comment: "Profile's Edit sheet and the PIN pad's title: give the profile a PIN")
        case .change where model.currentLock.kind != model.newLock.kind:
            return pattern
                ? String(
                    localized: "profiles.pattern.instead", defaultValue: "Use a Pattern Instead",
                    comment: "Profile's Edit sheet and the pad's title: replace the profile's PIN with a pattern")
                : String(
                    localized: "profiles.pin.instead", defaultValue: "Use a PIN Instead",
                    comment: "Profile's Edit sheet and the pad's title: replace the profile's pattern with a PIN")
        case .change where pattern:
            return String(
                localized: "profiles.pattern.change", defaultValue: "Change Pattern",
                comment: "Profile's Edit sheet and the pattern pad's title: replace the profile's pattern")
        case .change:
            return String(
                localized: "profiles.pin.change", defaultValue: "Change PIN",
                comment: "Profile's Edit sheet and the PIN pad's title: replace the profile's PIN")
        case .remove where model.currentLock.kind == .pattern:
            return String(
                localized: "profiles.pattern.remove", defaultValue: "Remove Pattern",
                comment: "Profile's Edit sheet and the pattern pad's title: take the pattern off the profile")
        case .remove:
            return String(
                localized: "profiles.pin.remove", defaultValue: "Remove PIN",
                comment: "Profile's Edit sheet and the PIN pad's title: take the PIN off the profile")
        }
    }

    private var prompt: String {
        switch (model.step, isPattern) {
        case (.current, false):
            String(
                localized: "profiles.pin.enter", defaultValue: "Enter the PIN for \(model.profileName)",
                comment: "PIN pad: asks for the PIN of the profile named by the argument")
        case (.current, true):
            String(
                localized: "profiles.pattern.enter", defaultValue: "Enter the pattern for \(model.profileName)",
                comment: "Pattern pad: asks for the direction pattern of the profile named by the argument")
        case (.new, false):
            String(
                localized: "profiles.pin.new", defaultValue: "Enter a new PIN",
                comment: "PIN pad: the first entry of a new four-digit PIN")
        case (.new, true):
            String(
                localized: "profiles.pattern.new", defaultValue: "Enter a new pattern",
                comment: "Pattern pad: the first entry of a new direction pattern")
        case (.confirm, false):
            String(
                localized: "profiles.pin.again", defaultValue: "Enter the PIN again",
                comment: "PIN pad: the second entry of a new PIN, to confirm it")
        case (.confirm, true):
            String(
                localized: "profiles.pattern.again", defaultValue: "Enter the pattern again",
                comment: "Pattern pad: the second entry of a new pattern, to confirm it")
        }
    }

    private func messageText(at now: Date) -> String? {
        switch model.message {
        case nil: return nil
        case .wrong where isPattern:
            return String(
                localized: "profiles.pattern.wrong", defaultValue: "Wrong pattern",
                comment: "Pattern pad: the pattern entered was not the profile's; the dots clear")
        case .wrong:
            return String(
                localized: "profiles.pin.wrong", defaultValue: "Wrong PIN",
                comment: "PIN pad: the PIN typed was not the profile's; the dots clear")
        case .mismatch where isPattern:
            return String(
                localized: "profiles.pattern.mismatch",
                defaultValue: "The patterns didn't match. Enter a new pattern.",
                comment: "Pattern pad: the two entries of a new pattern differed; the pad asks for it again")
        case .mismatch:
            return String(
                localized: "profiles.pin.mismatch", defaultValue: "The PINs didn't match. Enter a new PIN.",
                comment: "PIN pad: the two entries of a new PIN differed; the pad asks for it again")
        case .wait(let until):
            let seconds = Int(until.timeIntervalSince(now).rounded(.up))
            guard seconds > 0 else { return nil }
            let duration = Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
            return String(
                localized: "profiles.pin.wait", defaultValue: "Too many tries. Try again in \(duration).",
                comment: "PIN pad after too many wrong PINs; the argument is a duration such as “30 seconds”")
        }
    }

    /// "2 of 4 digits entered" or "2 of 5 steps entered": the count, never the digits or steps.
    static func progress(_ count: Int, of lock: ProfilePIN.Lock = .pin) -> String {
        switch lock.kind {
        case .pin:
            String(
                localized: "profiles.pin.progress", defaultValue: "\(count) of \(lock.length) digits entered",
                comment: "PIN pad, VoiceOver: how many of the PIN's digits are typed; never the digits themselves")
        case .pattern:
            String(
                localized: "profiles.pattern.progress", defaultValue: "\(count) of \(lock.length) steps entered",
                comment: "Pattern pad, VoiceOver: how many of the pattern's steps are entered; never which")
        }
    }

    // MARK: The pattern

    /// The pattern's area: one focusable surface that takes the ring's clicks and the touch
    /// surface's swipes, and a line that says how. Nothing on it shows a direction.
    private var patternArea: some View {
        VStack(spacing: 24) {
            PatternCapture { event in pattern(event) }
                .frame(width: 560, height: 120)
                .accessibilityElement()
                .accessibilityLabel(
                    Text(
                        String(
                            localized: "profiles.pattern.area", defaultValue: "Pattern",
                            comment: "Pattern pad, VoiceOver: the area that takes the directions"))
                )
                .accessibilityIdentifier("pattern.area")
            Text(
                String(
                    localized: "profiles.pattern.hint",
                    defaultValue: "Click or swipe up, down, left or right. Back removes a step.",
                    comment: "Pattern pad: how to enter a pattern with the Siri Remote")
            )
            .font(.callout)
            .foregroundStyle(Theme.color(.secondary))
            .multilineTextAlignment(.center)
        }
        .disabled(model.isFinished)
    }

    private func pattern(_ event: PatternInput.Event) {
        switch patternInput.handle(event, at: ProcessInfo.processInfo.systemUptime, entered: model.digitCount) {
        case .step(let step): model.type(step)
        case .removeLast: model.deleteLast()
        case .cancel: model.cancel()
        case .none: break
        }
    }
}

/// The pattern pad's surface (`PatternInput`): a UIKit view that can take focus, so the Siri
/// Remote's arrow clicks and touch-surface swipes reach it as presses and a pan, with nothing else
/// on screen to move focus to. Each arrow press type has its own tap recognizer; a pan reports its
/// whole travel once, when it ends, so one swipe is one step.
private struct PatternCapture: UIViewRepresentable {
    let onEvent: (PatternInput.Event) -> Void

    func makeUIView(context: Context) -> CaptureView {
        let view = CaptureView()
        view.onEvent = onEvent
        return view
    }

    func updateUIView(_ view: CaptureView, context: Context) {
        view.onEvent = onEvent
    }

    final class CaptureView: UIView {
        var onEvent: ((PatternInput.Event) -> Void)?

        override var canBecomeFocused: Bool { true }

        override init(frame: CGRect) {
            super.init(frame: frame)
            let arrows: [(UIPress.PressType, PatternStep)] = [
                (.upArrow, .up), (.downArrow, .down), (.leftArrow, .left), (.rightArrow, .right),
            ]
            for (type, step) in arrows {
                let tap = ArrowTap(target: self, action: #selector(arrow(_:)))
                tap.step = step
                tap.allowedPressTypes = [NSNumber(value: type.rawValue)]
                tap.allowedTouchTypes = []
                addGestureRecognizer(tap)
            }

            let pan = UIPanGestureRecognizer(target: self, action: #selector(swipe(_:)))
            pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
            addGestureRecognizer(pan)
        }

        required init?(coder: NSCoder) { nil }

        @objc private func arrow(_ tap: ArrowTap) {
            guard tap.state == .ended, let step = tap.step else { return }
            onEvent?(.click(step))
        }

        // Back and Play/Pause stop here, not further up the responder chain: there Back closed the
        // full-screen cover the pad sits in, steps and all, instead of taking a step off (seen in
        // the simulator, with a tap recognizer for Back as well).
        private static func own(_ presses: Set<UIPress>) -> Bool {
            presses.contains { $0.type == .menu || $0.type == .playPause }
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            if !Self.own(presses) { super.pressesBegan(presses, with: event) }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            guard Self.own(presses) else { return super.pressesEnded(presses, with: event) }
            for press in presses {
                if press.type == .menu { onEvent?(.back) }
                if press.type == .playPause { onEvent?(.playPause) }
            }
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            if !Self.own(presses) { super.pressesCancelled(presses, with: event) }
        }

        @objc private func swipe(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .ended else { return }
            let travel = pan.translation(in: self)
            onEvent?(.swipe(dx: Double(travel.x), dy: Double(travel.y)))
        }
    }

    final class ArrowTap: UITapGestureRecognizer {
        var step: PatternStep?
    }
}

/// A key's face. The keys are the system's bordered buttons, as the error screen's: a grey fill at
/// rest and a white platter when focused (the glass keys were white on white in Light, 1.12:1). The
/// label turns dark with the platter at once and back over 0.35 s as it fades; at rest it is
/// `primary` (stage 7 audit, L11, and its review).
private struct PinKeyLabel<Content: View>: View {
    let content: Content
    @Environment(\.isFocused) private var isFocused
    @Environment(\.dynamicTypeSize) private var typeSize

    /// A key's face, points: smaller at the accessibility text sizes, where the header grows and the
    /// pad must still fit the safe area with its bottom row (design stage 7 review).
    static func side(_ typeSize: DynamicTypeSize) -> CGFloat { typeSize.isAccessibilitySize ? 104 : 120 }

    var body: some View {
        content
            .font(.title3.monospacedDigit())
            .foregroundStyle(Theme.color(isFocused ? .labelOnFocus : .primary))
            .frame(width: Self.side(typeSize), height: Self.side(typeSize))
            .animation(isFocused ? nil : .easeInOut(duration: 0.35), value: isFocused)
    }
}
