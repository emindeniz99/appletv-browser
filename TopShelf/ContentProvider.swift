import BrowserCore
import TVServices

/// Apple TV's Top Shelf: when the app is in the top row of the Home Screen, your favourite sites
/// appear above it, and selecting one opens it in the app. Built from what the app last saved in
/// the App Group; empty (tvOS's default) when the app cleared it for Guest or a profile with a PIN.
nonisolated final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        completionHandler(content())
    }

    private func content() -> TVTopShelfContent? {
        guard let store = ShelfStore.group(), let favorites = store.load(), !favorites.items.isEmpty else { return nil }
        let folder = store.folder
        let items = favorites.items.enumerated().map { index, favorite -> TVTopShelfSectionedItem in
            let item = TVTopShelfSectionedItem(identifier: "\(index)-\(favorite.url.absoluteString)")
            item.title = favorite.title
            item.imageShape = .hdtv
            if let name = favorite.image {
                let file = folder.appendingPathComponent(name)
                item.setImageURL(file, for: .screenScale1x)
                item.setImageURL(file, for: .screenScale2x)
            }
            if let link = ShelfLink.openLink(for: favorite.url) {
                item.displayAction = TVTopShelfAction(url: link)
                item.playAction = TVTopShelfAction(url: link)
            }
            return item
        }
        let section = TVTopShelfItemCollection(items: items)
        section.title = String(localized: "Favorites")
        return TVTopShelfSectionedContent(sections: [section])
    }
}
