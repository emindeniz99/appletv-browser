//
//  BlocklistRefreshLane.swift
//  BrowserCore
//
//  Which network lane a block list refresh uses. A refresh the app starts by itself (at launch, when
//  the app comes back to the front, when a profile opens, when the system's resource preference ends)
//  has no one waiting for it, so its downloads go in the background lane and give way to the page the
//  owner is loading. A refresh the owner starts (turning a list on in Settings or on the phone, adding
//  a list by address) keeps the default lane, so the owner is not kept waiting on it.
//

import Foundation

/// Who started a block list refresh.
public enum RefreshStarter: Sendable, Equatable {
    /// The app, by itself: at launch, back at the front, a profile opened, the resource preference ended.
    case app
    /// The owner, from Settings or the phone.
    case owner
}

/// The lane of the refresh that is running. Refreshes do not overlap: one that is asked for while one
/// runs is added to it, so an owner's request must lift the whole run into the default lane, and the
/// next run starts in the background again.
public struct RefreshLane: Sendable, Equatable {
    /// The owner asked for a refresh since the run began.
    public private(set) var ownerIsWaiting = false

    public init() {}

    /// A refresh was asked for, to start now or to join the one running.
    public mutating func requested(by starter: RefreshStarter) {
        if starter == .owner { ownerIsWaiting = true }
    }

    /// The run ended.
    public mutating func finished() { ownerIsWaiting = false }

    /// What each request of the run is sent with.
    public var networkServiceType: URLRequest.NetworkServiceType {
        ownerIsWaiting ? .default : .background
    }
}
