import BrowserStore
import Foundation

/// A store's suites of their own per test, removed afterwards.
final class TestSuites {
    let suites: BrowserStore.Suites

    init(_ name: String = "BrowserStoreTests") {
        let base = "local.appletvbrowser.tests.\(name).\(UUID().uuidString)"
        suites = BrowserStore.Suites(churn: base + ".churn", hot: base + ".hot", addOnData: base + ".addondata")
    }

    var churn: UserDefaults? { UserDefaults(suiteName: suites.churn) }
    var hot: UserDefaults? { UserDefaults(suiteName: suites.hot) }
    var addOnData: UserDefaults? { UserDefaults(suiteName: suites.addOnData) }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suites.churn)
        UserDefaults.standard.removePersistentDomain(forName: suites.hot)
        UserDefaults.standard.removePersistentDomain(forName: suites.addOnData)
    }
}
