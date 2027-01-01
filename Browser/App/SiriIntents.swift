//
//  SiriIntents.swift
//  Browser
//
//  Siri on the Apple TV: App Shortcuts that open a favourite, a website or a search, a private
//  tab or the start page, with phrases that work as soon as the app is installed. Every intent
//  ends in `SiriRouter`, which hands the browser the same open path a deep link takes. A free
//  text (a search, an address) cannot be said in the first sentence (App Intents allow only
//  entities there), so Siri asks for it; a favourite can.
//
//  Siri never gets past a profile's PIN (`SiriAccess`;
//  docs/bugs/2026-11-15-siri-past-profile-lock.md): a command waits behind the locked picker, which
//  it never closes, and runs once the PIN opened the profile, as a deep link does; Siri hears no
//  favourite of a locked profile.
//

import AppIntents
import BrowserCore
import UIKit

/// What an intent asks the browser to do.
enum SiriCommand: Equatable {
    /// A page from outside, as an `appletvbrowser://open` link opens it.
    case open(URL)
    case newPrivateTab
    case startPage
}

/// Delivers intents to the browser. An intent that launches the app can run before the scene has
/// its browser, and one can come while the profile waits for its PIN, is being left for another, or has
/// the picker over its pages; the command then waits for `profileDidOpen`, and the picker stays.
enum SiriRouter {
    private static var pending: SiriCommand?

    static func run(_ command: SiriCommand) {
        let browser = currentBrowser
        switch SiriAccess.decide(
            hasBrowser: browser != nil, isLocked: ProfileLockState.isLocked, isSwitching: ProfileSwitch.isSwitching,
            isChoosing: browser?.isChoosingProfile == true)
        {
        case .run:
            browser?.perform(command)
        case .wait:
            if browser != nil {
                let what = ProfileLockState.isLocked && !ProfileSwitch.isSwitching ? "profile's PIN" : "next profile"
                Diagnostics.log(.storage, "Siri's command waits for the \(what)")
            }
            pending = command
        }
    }

    /// A profile is open and unlocked in `browser`: a launch, a switch, or the right PIN over the
    /// locked picker.
    static func profileDidOpen(_ browser: BrowserViewController) {
        guard let command = pending, !ProfileLockState.isLocked else { return }
        pending = nil
        browser.perform(command)
    }

    /// Whether Siri may learn the active profile's favourites (`SiriAccess.mayListFavorites`).
    static var mayListFavorites: Bool {
        SiriAccess.mayListFavorites(
            hasPIN: Profiles.shared.active?.hasPIN == true, isOpen: currentBrowser != nil,
            isLocked: ProfileLockState.isLocked)
    }

    private static var currentBrowser: BrowserViewController? {
        UIApplication.shared.connectedScenes.lazy
            .compactMap { ($0.delegate as? SceneDelegate)?.browser }
            .first
    }
}

// MARK: Favourites

/// A favourite, so Siri can take its name in the first sentence ("Open YouTube in Web Browser").
nonisolated struct FavoriteEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Favorite")
    static let defaultQuery = FavoriteQuery()

    let id: UUID
    let title: String
    let url: URL

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(URLResolver.displayHost(url))")
    }
}

nonisolated struct FavoriteQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [FavoriteEntity] {
        await Self.favorites().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [FavoriteEntity] {
        SpokenInput.favorites(named: string, in: await Self.favorites(), title: \.title, url: \.url)
    }

    /// Siri learns the names it listens for from these.
    func suggestedEntities() async throws -> [FavoriteEntity] {
        await Self.favorites()
    }

    /// None of a locked profile's, nor of a profile with a PIN that is not open.
    @MainActor private static func favorites() -> [FavoriteEntity] {
        guard SiriRouter.mayListFavorites else { return [] }
        return LibraryStore.shared.favorites.map { FavoriteEntity(id: $0.id, title: $0.title, url: $0.url) }
    }
}

struct OpenFavoriteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Favorite"
    static let description = IntentDescription("Opens one of your favorites.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Favorite", requestValueDialog: "Which favorite?")
    var favorite: FavoriteEntity

    @MainActor func perform() async throws -> some IntentResult {
        SiriRouter.run(.open(favorite.url))
        return .result()
    }
}

// MARK: Websites and searches

struct OpenWebsiteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Website"
    static let description = IntentDescription("Opens a website by its address, or searches for what you say.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Address", requestValueDialog: "Which website?")
    var address: String

    @MainActor func perform() async throws -> some IntentResult {
        guard let url = SpokenInput.address(address, engine: BrowserSettings.shared.searchEngine) else {
            throw $address.needsValueError()
        }
        SiriRouter.run(.open(url))
        return .result()
    }
}

/// The system's in-app search intent, so Siri may also take "Search for … in Web Browser" in one
/// sentence where it supports that.
struct SearchWebIntent: ShowInAppSearchResultsIntent {
    static let title: LocalizedStringResource = "Search the Web"
    static let description = IntentDescription("Searches the web with your search engine.")
    static let searchScopes: [StringSearchScope] = [.general]
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Search", requestValueDialog: "What do you want to search for?")
    var criteria: StringSearchCriteria

    @MainActor func perform() async throws -> some IntentResult {
        guard let url = SpokenInput.search(criteria.term, engine: BrowserSettings.shared.searchEngine) else {
            throw $criteria.needsValueError()
        }
        SiriRouter.run(.open(url))
        return .result()
    }
}

// MARK: Tabs

struct NewPrivateTabIntent: AppIntent {
    static let title: LocalizedStringResource = "New Private Tab"
    static let description = IntentDescription("Opens a private tab, which keeps no history.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @MainActor func perform() async throws -> some IntentResult {
        SiriRouter.run(.newPrivateTab)
        return .result()
    }
}

struct StartPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Go to Start Page"
    static let description = IntentDescription("Shows the start page, or your home page if you set one.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @MainActor func perform() async throws -> some IntentResult {
        SiriRouter.run(.startPage)
        return .result()
    }
}

// MARK: Phrases

/// Every phrase names the app, as App Shortcuts require. Turkish phrases are in
/// `AppShortcuts.xcstrings`.
nonisolated struct BrowserShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenFavoriteIntent(),
            phrases: [
                "Open \(\.$favorite) in \(.applicationName)",
                "Go to \(\.$favorite) in \(.applicationName)",
                "Open a favorite in \(.applicationName)",
            ],
            shortTitle: "Open Favorite",
            systemImageName: "star"
        )
        AppShortcut(
            intent: SearchWebIntent(),
            phrases: [
                "Search in \(.applicationName)",
                "Search the web in \(.applicationName)",
                "Search \(.applicationName)",
            ],
            shortTitle: "Search the Web",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: OpenWebsiteIntent(),
            phrases: [
                "Open a website in \(.applicationName)",
                "Go to a website in \(.applicationName)",
            ],
            shortTitle: "Open Website",
            systemImageName: "globe"
        )
        AppShortcut(
            intent: NewPrivateTabIntent(),
            phrases: [
                "Open a private tab in \(.applicationName)",
                "New private tab in \(.applicationName)",
            ],
            shortTitle: "New Private Tab",
            systemImageName: "eye.slash"
        )
        AppShortcut(
            intent: StartPageIntent(),
            phrases: [
                "Go to the start page in \(.applicationName)",
                "Go home in \(.applicationName)",
            ],
            shortTitle: "Go to Start Page",
            systemImageName: "house"
        )
    }
}
