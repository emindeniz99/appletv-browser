//
//  NotificationObservation.swift
//  BrowserCore
//
//  A block observer of a notification center that ends when its owner lets go of it. The center
//  keeps the block given to `addObserver(forName:object:queue:using:)` until `removeObserver` is
//  called with the token it returns, so a token dropped on the floor keeps the block for the life
//  of the app. Each profile switch makes a new browser and a new media center: their observers
//  piled up, and one audio interruption wrote a log line for every switch since the launch
//  (docs/bugs/2026-12-01-profile-switch-old-audio.md). `scripts/lint/observer-tokens.py` fails on
//  a dropped token outside the observers made once per launch.
//

import Foundation

public final class NotificationObservation {
    private let center: NotificationCenter
    private let token: any NSObjectProtocol

    /// Runs `block` for each `name` posted to `center`, on `queue` (nil: on the posting thread),
    /// until this is released.
    public init(
        _ name: Notification.Name, object: Any? = nil, center: NotificationCenter = .default,
        queue: OperationQueue? = .main, using block: @escaping @Sendable (Notification) -> Void
    ) {
        self.center = center
        token = center.addObserver(forName: name, object: object, queue: queue, using: block)
    }

    deinit { center.removeObserver(token) }
}
