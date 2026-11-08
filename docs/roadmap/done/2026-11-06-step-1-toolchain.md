# Step 1, toolchain

Step 1, toolchain: tvOS 26 floor, Swift 6 mode with MainActor defaults
(`5a6bbaa`), English String Catalog with `scripts/strings-sync.sh`
(`a06d94a`), swift-format config and one formatting pass (`afe5318`),
Xcode 27.2 pinned in `.xcode-version` (`711ed51`), committed Xcode project
with synchronized folders instead of XcodeGen (`1df90f9`), Top Shelf
extension building again under MainActor defaults (`f31391d`), local
package `Packages/BrowserCore` for URL and search logic (`1cf193c`) and its
first Swift Testing tests (`6556081`). The tests pass on macOS and in the
tvOS 27.2 simulator; a signed Release device build passes.
