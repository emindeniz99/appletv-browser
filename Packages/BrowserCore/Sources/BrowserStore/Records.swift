//
//  Records.swift
//  BrowserStore
//
//  What the store keeps. Shaped so SwiftData can mirror it to CloudKit once the app has an
//  App ID: every property has a default, nothing is `@Attribute(.unique)` and there are no
//  relationships. Uniqueness (one visit record per page, one tab record per tab) is kept by the
//  code that writes them, not by the schema. CloudKit is not set up; the container uses
//  `cloudKitDatabase: .none`.
//

import Foundation
import SwiftData

/// A visited page; one per `URL.normalizedForComparison`.
@Model final class VisitRecord {
    var id = UUID()
    /// `URL.normalizedForComparison` of `address`.
    var key = ""
    /// The URL as visited last, `absoluteString`.
    var address = ""
    var title = ""
    var lastVisited = Date.distantPast
    var visitCount = 0

    #Index<VisitRecord>([\.key], [\.lastVisited], [\.visitCount, \.lastVisited])

    init(id: UUID, key: String, address: String, title: String, lastVisited: Date, visitCount: Int) {
        self.id = id
        self.key = key
        self.address = address
        self.title = title
        self.lastVisited = lastVisited
        self.visitCount = visitCount
    }
}

/// A normal tab of the saved session; private tabs never get one.
@Model final class TabRecord {
    var id = UUID()
    /// Nil for a tab on the start page.
    var address: String?
    var title = ""
    var opened = 0
    /// The tab's place in the tab strip.
    var position = 0
    var isSelected = false

    init(id: UUID) {
        self.id = id
    }
}
