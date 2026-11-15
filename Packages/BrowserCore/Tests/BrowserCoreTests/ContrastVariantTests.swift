import BrowserCore
import Testing

/// What the tokens draw under Increase Contrast, and the one glyph that keeps its Dark value in Light.
/// The app resolves every token through `ColorToken.value(in:increasedContrast:)`, so a mistake here
/// shows on every screen (stage 7 audit, I1 and L7).
@Suite struct ContrastVariantTests {
    private static let appearances: [DesignAppearance] = [.light, .dark]

    @Test func increaseContrastMakesSecondaryEightyPercentOfPrimary() {
        for appearance in Self.appearances {
            let strong = ColorToken.secondary.value(in: appearance, increasedContrast: true)
            let primary = ColorToken.primary[appearance]
            #expect(strong == DesignColor(red: primary.red, green: primary.green, blue: primary.blue, alpha: 0.8))
            // It must read better than the plain `secondary` on the backdrop, or the setting did nothing.
            let backdrop = ColorToken.neutral[appearance]
            let plain = DesignColor.contrast(ColorToken.secondary[appearance].composited(over: backdrop), backdrop)
            let raised = DesignColor.contrast(strong.composited(over: backdrop), backdrop)
            #expect(raised > plain)
            #expect(raised >= 7, "\(appearance): \(raised)")
        }
    }

    @Test func increaseContrastDrawsEdgesInHairlineContrast() {
        for appearance in Self.appearances {
            #expect(
                ColorToken.hairline.value(in: appearance, increasedContrast: true)
                    == ColorToken.hairlineContrast[appearance])
        }
    }

    @Test func everyOtherTokenKeepsItsValue() {
        for token in ColorToken.allCases where token != .secondary && token != .hairline {
            for appearance in Self.appearances {
                #expect(token.value(in: appearance, increasedContrast: true) == token[appearance], "\(token)")
            }
        }
        for token in ColorToken.allCases {
            for appearance in Self.appearances {
                #expect(token.value(in: appearance, increasedContrast: false) == token[appearance], "\(token)")
            }
        }
    }

    /// A destructive button's label (History's Clear History) sits on the system's grey button fill,
    /// `surface-raised-2` in Light. `#D70015` measured 4.3:1 there; Body text needs 4.5:1.
    @Test func destructiveTextReadsOnARestingButtonInLight() {
        let fill = ColorToken.surfaceRaised2[.light]
        #expect(DesignColor.contrast(ColorToken.destructive[.light], fill) >= 4.5)
        #expect(DesignColor.contrast(ColorToken.destructive[.light], ColorToken.neutral[.light]) >= 4.5)
    }

    /// The favourite star sits on `badge-disc` (black 60%) over a site's icon, in both appearances.
    /// The Light star measured 1.1:1 there, so the app draws the Dark star always (L7). Checked over a
    /// white icon plate, the lightest thing the disc can sit on.
    @Test func theFavouriteStarReadsOnItsDiscOnlyInItsDarkValue() {
        let disc = ColorToken.badgeDisc[.dark].composited(over: DesignColor(hex: 0xFFFFFF))
        #expect(DesignColor.contrast(ColorToken.favorite[.dark], disc) >= 3)
        #expect(DesignColor.contrast(ColorToken.favorite[.light], disc) < 3)
    }
}
