//
//  ProfilePicker.swift
//  Browser
//
//  Who's browsing? (docs/design/profiles.md, The picker). Interim: opens the focused profile.
//

import BrowserCore
import UIKit

/// Whether the picker is up over a profile's pages waiting for its PIN.
@MainActor
enum ProfileLockState {
    static var isLocked = false
}

@MainActor
final class ProfilePickerHost: UIViewController {
    private let focus: String

    private init(focus: String) {
        self.focus = focus
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    static func atLaunch(focus: String) -> ProfilePickerHost { ProfilePickerHost(focus: focus) }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let window = view.window else { return }
        Task { await ProfileSwitch.open(focus, in: window) }
    }
}
