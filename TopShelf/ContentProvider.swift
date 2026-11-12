import BrowserCore
import TVServices

/// Apple TV's Top Shelf: when the app is in the top row of the Home Screen, the videos to keep
/// watching and your favourite sites appear above it, as rows or as a carousel (`ShelfLayout`;
/// `ShelfContent.make` decides which). Built from what the app last saved in the App Group; empty
/// (tvOS's default) when the app cleared it for Guest or a profile with a PIN.
nonisolated final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        completionHandler(content())
    }

    private func content() -> TVTopShelfContent? {
        guard let store = ShelfStore.group() else { return nil }
        let folder = store.folder
        switch store.content() {
        case .empty:
            return nil
        case .rows(let sections):
            return TVTopShelfSectionedContent(sections: sections.map { collection(for: $0, folder: folder) })
        case .carousel(let items):
            return TVTopShelfCarouselContent(
                style: .actions, items: items.map { carouselItem(for: $0, folder: folder) })
        }
    }

    private func collection(for section: ShelfSection, folder: URL) -> TVTopShelfItemCollection<TVTopShelfSectionedItem>
    {
        let items = section.items.map { shelfItem -> TVTopShelfSectionedItem in
            let item = TVTopShelfSectionedItem(identifier: shelfItem.identifier)
            item.title = shelfItem.title
            item.imageShape = Self.shape(section.kind.shape)
            setImage(shelfItem.image, on: item, folder: folder)
            if let progress = shelfItem.progress { item.playbackProgress = progress }
            if let link = shelfItem.link { item.displayAction = TVTopShelfAction(url: link) }
            if let link = shelfItem.playLink { item.playAction = TVTopShelfAction(url: link) }
            return item
        }
        let collection = TVTopShelfItemCollection(items: items)
        switch section.kind {
        case .continueWatching: collection.title = String(localized: "Continue Watching")
        case .favorites: collection.title = String(localized: "Favorites")
        }
        return collection
    }

    private func carouselItem(for shelfItem: ShelfCarouselItem, folder: URL) -> TVTopShelfCarouselItem {
        let item = TVTopShelfCarouselItem(identifier: shelfItem.identifier)
        // The actions style draws only Play and More Info over the picture (seen in the tvOS 27.2
        // simulator), so the picture carries the title, site and progress (`TopShelfPublisher`);
        // the title here is for VoiceOver.
        item.title = shelfItem.title
        setImage(shelfItem.artwork, on: item, folder: folder)
        if let link = shelfItem.playLink { item.playAction = TVTopShelfAction(url: link) }
        if let link = shelfItem.openLink { item.displayAction = TVTopShelfAction(url: link) }
        return item
    }

    private func setImage(_ name: String?, on item: TVTopShelfItem, folder: URL) {
        guard let name else { return }
        let file = folder.appendingPathComponent(name)
        item.setImageURL(file, for: .screenScale1x)
        item.setImageURL(file, for: .screenScale2x)
    }

    private static func shape(_ shape: ShelfSection.Shape) -> TVTopShelfSectionedItem.ImageShape {
        switch shape {
        case .square: .square
        case .poster: .poster
        case .hdtv: .hdtv
        }
    }
}
