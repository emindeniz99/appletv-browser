// Not an upstream file. Upstream's GenerateVersion build plugin writes this at build time from
// CHANGELOG.md and Extension/package.json; Xcode will not run a package's build plugin until
// someone trusts it, and a vendored copy needs no plugin. The values are what the plugin
// generated at 1cfdcaf (v4.3.1); scripts/vendor/update-safariconverter.sh rewrites them from
// upstream's CHANGELOG.md and Extension/package.json, as the plugin would.

/// Version information for the SafariConverterLib and its components. It can be
/// used in the apps that are using this library.
public enum ContentBlockerConverterVersion {
    /// Version of SafariConverterLib and @adguard/safari-extension.
    public static let library = "4.3.1"

    /// Version of @adguard/scriptlets (component of the JS library).
    public static let scriptlets = "2.3.1"

    /// Version of @adguard/extended-css (component of the JS library).
    public static let extendedCSS = "2.1.1"
}
