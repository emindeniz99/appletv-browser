//
//  BrowserViewController+Keyboard.swift
//  Browser
//
//  Shortcuts for a Bluetooth or other hardware keyboard: ⌘L the address bar, ⌘T a new tab,
//  ⌘W close the tab, ⌘R reload, ⌘[ and ⌘] back and forward, ⌘F Find on Page. Arrow keys
//  are not taken: they keep moving the pointer (`pressesBegan`).
//

import BrowserCore
import UIKit

extension BrowserViewController {
    override var keyCommands: [UIKeyCommand]? {
        Self.shortcuts.map { input, _ in
            // The initializer with a title is tvOS 27 only; the floor is 26, and the TV shows no
            // list of shortcuts anyway.
            let command = UIKeyCommand(input: input, modifierFlags: .command, action: #selector(performShortcut(_:)))
            // Ahead of the text system and focus movement, so ⌘R reloads even with a field focused.
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    /// Each shortcut's key and what it does.
    private static let shortcuts: [(String, BrowserAction)] = [
        ("l", .search), ("t", .newTab), ("w", .closeTab), ("r", .reload), ("[", .back), ("]", .forward),
        ("f", .find),
    ]

    @objc private func performShortcut(_ command: UIKeyCommand) {
        guard presentedViewController == nil,
            let action = Self.shortcuts.first(where: { $0.0 == command.input })?.1
        else { return }
        Diagnostics.log(.input, "Keyboard shortcut ⌘\(command.input ?? "")")
        run(action)
    }
}
