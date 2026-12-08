import BrowserCore
import Foundation
import Testing

/// tvOS shows a Top Shelf picture by its address and never reads the file again, and the app draws a
/// picture only when no file has its name. So every change to what a tile shows must change its
/// name: a tile named by its host alone kept its monogram after the site's icon arrived
/// (docs/bugs/2026-12-07-top-shelf-tile-keeps-monogram.md).
@Suite struct ShelfPictureNameTests {
    private func name(_ icon: ShelfTileIcon?, seed: String = "square:example.com", version: Int = 5) -> String {
        ShelfPictureName.make(seed: seed, icon: icon, version: version, jpeg: false)
    }

    @Test("A tile's name changes when its icon arrives, and again when its large icon does")
    func iconChangesTheName() {
        let monogram = name(.monogram)
        let small = name(.siteIcon(png: Data([1, 2, 3])))
        let large = name(.large(file: "0123456789abcdef", color: "#336699"))
        #expect(Set([monogram, small, large]).count == 3)
        // Another site icon, another large icon or another colour is another picture.
        #expect(name(.siteIcon(png: Data([1, 2, 4]))) != small)
        #expect(name(.large(file: "fedcba9876543210", color: "#336699")) != large)
        #expect(name(.large(file: "0123456789abcdef", color: nil)) != large)
    }

    @Test("The same tile keeps its name, so it is drawn once")
    func stable() {
        #expect(name(.monogram) == name(.monogram))
        #expect(name(.siteIcon(png: Data([1, 2, 3]))) == name(.siteIcon(png: Data([1, 2, 3]))))
        #expect(name(.monogram).hasSuffix(".png"))
        #expect(
            ShelfPictureName.make(seed: "carousel:x", icon: nil, version: 5, jpeg: true).hasSuffix(".jpg"))
    }

    @Test("The host, the kind and the drawing version still tell pictures apart")
    func seedAndVersion() {
        #expect(name(.monogram, seed: "square:example.com") != name(.monogram, seed: "square:example.org"))
        #expect(name(.monogram, seed: "square:example.com") != name(.monogram, seed: "wide:example.com"))
        #expect(name(.monogram, version: 5) != name(.monogram, version: 6))
    }
}
