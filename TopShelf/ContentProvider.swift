import BrowserCore
import TVServices

/// Apple TV's Top Shelf: when the app is in the top row of the Home Screen, the videos to keep
/// watching (with how much was watched) and your favourite sites appear above it, and selecting
/// one opens its page in the app. Built from what the app last saved in the App Group
/// (`ShelfStore.sections`); empty (tvOS's default) when the app cleared it for Guest or a profile
/// with a PIN.
nonisolated final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        completionHandler(content())
    }

    private func content() -> TVTopShelfContent? {
        guard let store = ShelfStore.group() else { return nil }
        let sections = store.sections()
        guard !sections.isEmpty else { return nil }
        let folder = store.folder
        let collections = sections.map { section -> TVTopShelfItemCollection<TVTopShelfSectionedItem> in
            let items = section.items.map { shelfItem -> TVTopShelfSectionedItem in
                let item = TVTopShelfSectionedItem(identifier: shelfItem.identifier)
                item.title = shelfItem.title
                item.imageShape = .hdtv
                if let name = shelfItem.image {
                    let file = folder.appendingPathComponent(name)
                    item.setImageURL(file, for: .screenScale1x)
                    item.setImageURL(file, for: .screenScale2x)
                }
                if let progress = shelfItem.progress { item.playbackProgress = progress }
                if let link = shelfItem.link {
                    item.displayAction = TVTopShelfAction(url: link)
                    item.playAction = TVTopShelfAction(url: link)
                }
                return item
            }
            let collection = TVTopShelfItemCollection(items: items)
            switch section.kind {
            case .continueWatching: collection.title = String(localized: "Continue Watching")
            case .favorites: collection.title = String(localized: "Favorites")
            }
            return collection
        }
        return TVTopShelfSectionedContent(sections: collections)
    }
}
