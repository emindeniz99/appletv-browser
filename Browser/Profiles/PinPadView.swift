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
//  The entry state is `PinPadModel`, so the phone remote drives the same pad digit by digit
//  through `PinPadModel.active` while it is on screen, and hears of each change through
//  `PinPadModel.onChange` (the digit count, never the digits).
//

import BrowserCore
import SwiftUI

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

    let profileID: String
    var profileName: String
    let purpose: Purpose
    private(set) var step: Step
    /// How many digits are typed: all the dots, VoiceOver and the phone ever learn.
    private(set) var digitCount = 0
    private(set) var message: Message?
    /// Counts wrong entries; each change shakes the dots once.
    private(set) var rejections = 0
    private(set) var isFinished = false

    @ObservationIgnored private var digits: [UInt8] = []
    /// The first entry of a new PIN until it is typed again.
    @ObservationIgnored private var newPIN: String?
    /// Dropped once called, so a host it captures is not kept alive by the pad.
    @ObservationIgnored private var onFinish: ((Bool) -> Void)?

    init(purpose: Purpose, profileID: String, profileName: String, onFinish: @escaping (Bool) -> Void) {
        self.purpose = purpose
        self.profileID = profileID
        self.profileName = profileName
        self.onFinish = onFinish
        step = purpose == .set ? .new : .current
        if step == .current, let wait = ProfilePIN.waitRemaining(for: profileID) {
            message = .wait(until: Date().addingTimeInterval(wait))
        }
    }

    /// Whether digits are ignored now, after too many wrong PINs.
    func isWaiting(at now: Date = Date()) -> Bool {
        if case .wait(let until) = message { return now < until }
        return false
    }

    func type(_ digit: Int) {
        guard !isFinished, (0...9).contains(digit), digits.count < PINVerifier.length, !isWaiting() else { return }
        message = nil
        digits.append(UInt8(digit))
        digitCount = digits.count
        if digits.count == PINVerifier.length { submit() }
        Self.onChange?()
    }

    func deleteLast() {
        guard !isFinished, !digits.isEmpty else { return }
        digits.removeLast()
        digitCount = digits.count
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
        let pin = String(digits.map { Character(String($0)) })
        digits.removeAll()
        digitCount = 0
        switch step {
        case .current:
            switch ProfilePIN.check(pin, for: profileID) {
            case .right:
                switch purpose {
                case .unlock, .restore: finish(true)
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
            newPIN = pin
            step = .confirm
        case .confirm:
            let first = newPIN
            newPIN = nil
            if pin == first {
                finish(ProfilePIN.set(pin, for: profileID))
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
        digits.removeAll()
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

    /// `onFinish(true)`: unlocked, set or removed; `false`: cancelled.
    init(
        purpose: PinPadModel.Purpose, profileID: String, profileName: String, onFinish: @escaping (Bool) -> Void
    ) {
        _model = State(
            initialValue: PinPadModel(
                purpose: purpose, profileID: profileID, profileName: profileName, onFinish: onFinish)
        )
    }

    var body: some View {
        ZStack {
            PanelBackground()
            // At the accessibility text sizes the header grows; tighter gaps keep the bottom row of
            // keys inside the safe area (it ended 8 pt past it at XXXL).
            VStack(spacing: typeSize.isAccessibilitySize ? CGFloat(SpacingToken.sm.value) : 28) {
                header
                dots
                messageLine
                keys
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
        .onExitCommand { model.cancel() }
        .onChange(of: model.digitCount) { _, count in
            AccessibilityNotification.Announcement(Self.progress(count)).post()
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
            ForEach(0..<PINVerifier.length, id: \.self) { index in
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
        .accessibilityValue(Text(Self.progress(model.digitCount)))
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
    /// straight between them (DESIGN.md, Profiles).
    private var keys: some View {
        Grid(horizontalSpacing: 30, verticalSpacing: typeSize.isAccessibilitySize ? CGFloat(SpacingToken.md.value) : 22)
        {
            ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { digitKey($0) }
                }
            }
            GridRow {
                Color.clear.frame(
                    width: PinKeyLabel<EmptyView>.side(typeSize), height: PinKeyLabel<EmptyView>.side(typeSize))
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
        switch model.purpose {
        case .unlock: nil
        case .restore:
            String(
                localized: "profiles.restore.title", defaultValue: "Restore Profile",
                comment: "PIN pad's title: the PIN of a deleted profile, before it is restored")
        case .set:
            String(
                localized: "profiles.pin.set", defaultValue: "Set PIN",
                comment: "Profile's Edit sheet and the PIN pad's title: give the profile a PIN")
        case .change:
            String(
                localized: "profiles.pin.change", defaultValue: "Change PIN",
                comment: "Profile's Edit sheet and the PIN pad's title: replace the profile's PIN")
        case .remove:
            String(
                localized: "profiles.pin.remove", defaultValue: "Remove PIN",
                comment: "Profile's Edit sheet and the PIN pad's title: take the PIN off the profile")
        }
    }

    private var prompt: String {
        switch model.step {
        case .current:
            String(
                localized: "profiles.pin.enter", defaultValue: "Enter the PIN for \(model.profileName)",
                comment: "PIN pad: asks for the PIN of the profile named by the argument")
        case .new:
            String(
                localized: "profiles.pin.new", defaultValue: "Enter a new PIN",
                comment: "PIN pad: the first entry of a new four-digit PIN")
        case .confirm:
            String(
                localized: "profiles.pin.again", defaultValue: "Enter the PIN again",
                comment: "PIN pad: the second entry of a new PIN, to confirm it")
        }
    }

    private func messageText(at now: Date) -> String? {
        switch model.message {
        case nil: return nil
        case .wrong:
            return String(
                localized: "profiles.pin.wrong", defaultValue: "Wrong PIN",
                comment: "PIN pad: the PIN typed was not the profile's; the dots clear")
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

    /// "2 of 4 digits entered": the count, never the digits.
    static func progress(_ count: Int) -> String {
        String(
            localized: "profiles.pin.progress", defaultValue: "\(count) of \(PINVerifier.length) digits entered",
            comment: "PIN pad, VoiceOver: how many of the PIN's digits are typed; never the digits themselves")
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
