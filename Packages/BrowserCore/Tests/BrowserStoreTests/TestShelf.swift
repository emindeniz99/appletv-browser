import BrowserStore
import Foundation

/// Store suites of their own per test, removed afterwards.
final class TestShelf {
    let store: StoreShelf

    init(_ name: String = "BrowserStoreTests") {
        let base = "local.appletvbrowser.tests.\(name).\(UUID().uuidString)"
        store = StoreShelf(suiteNames: (0..<StoreShelf.suiteCount).map { "\(base).store\($0)" })
    }

    deinit { store.removeAll() }
}
