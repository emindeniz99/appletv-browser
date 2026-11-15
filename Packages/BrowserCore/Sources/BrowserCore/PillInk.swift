//
//  PillInk.swift
//  BrowserCore
//
//  What the reading pill writes in over a site's colour (DESIGN.md, When the toolbar shows; stage 7
//  audit, L4). The pill wears the site's colour at 60% over its glass, and the glass is a tint over
//  whatever page is under it. So the label is chosen from that mix, not from the appearance: black
//  `primary` in Light on a navy pill measured about 1.8:1.
//

public enum PillInk {
    /// The site's colour over the pill's glass: strong enough to name it, light enough that the glass
    /// still shows.
    public static let siteTintAlpha = 0.6

    /// The label on the pill wearing `site` over `glass` (a `chrome-tint` token) in `appearance`:
    /// white (`.light`) or black (`.dark`), whichever holds 4.5:1 over a white page and over a black
    /// one, the site's own better foreground first. Nil when neither does: the pill then keeps its
    /// plain glass and `primary`.
    public static func label(
        on site: SiteColor, glass: ColorToken, appearance: DesignAppearance
    ) -> SiteColor.Foreground? {
        let mixes = [DesignColor(hex: 0xFFFFFF), DesignColor(hex: 0x000000)].map { page in
            tint(site).composited(over: glass[appearance].composited(over: page))
        }
        let order: [SiteColor.Foreground] = site.foreground == .light ? [.light, .dark] : [.dark, .light]
        return order.first { ink in
            mixes.allSatisfy { DesignColor.contrast(color(ink), $0) >= 4.5 }
        }
    }

    /// White or black, as an opaque colour.
    public static func color(_ ink: SiteColor.Foreground) -> DesignColor {
        DesignColor(hex: ink == .light ? 0xFFFFFF : 0x000000)
    }

    private static func tint(_ site: SiteColor) -> DesignColor {
        func byte(_ c: Double) -> UInt8 { UInt8((c * 255).rounded()) }
        return DesignColor(
            red: byte(site.red), green: byte(site.green), blue: byte(site.blue), alpha: siteTintAlpha)
    }
}
