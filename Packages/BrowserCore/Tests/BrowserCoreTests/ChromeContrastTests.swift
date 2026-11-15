import BrowserCore
import Foundation
import Testing

/// The chrome over a web page (DESIGN.md, Colors; design stage 7 part B). A page can be any colour, so
/// each claim is checked over a white page and over a black one: the tint must carry the contrast by
/// itself. These hold the numbers DESIGN.md quotes and the fixes of the stage 7 audit (L4, L6) and the
/// design checks (the pill's progress line, three greys).
@Suite struct ChromeContrastTests {
    private static let pages = [DesignColor(hex: 0xFFFFFF), DesignColor(hex: 0x000000)]
    private static let appearances: [DesignAppearance] = [.light, .dark]

    /// `token` over a page, opaque.
    private static func glass(_ token: ColorToken, _ appearance: DesignAppearance, over page: DesignColor)
        -> DesignColor
    {
        token[appearance].composited(over: page)
    }

    @Test("The label holds 4.5:1 on the darker glass over any page, by the tint alone")
    func labelOnGlass() {
        for appearance in Self.appearances {
            for token in [ColorToken.chromeTint, .chromeTintPrivate] {
                for page in Self.pages {
                    let ratio = DesignColor.contrast(
                        ColorToken.primary[appearance], Self.glass(token, appearance, over: page))
                    #expect(ratio >= 4.5, "\(token) in \(appearance) over \(page): \(ratio)")
                }
            }
        }
    }

    @Test("Every accent's progress line holds 3:1 on its track, over any page and the glass as rendered")
    func progressLineOnTrack() {
        // The owner keeps the line in the accent (2026-11-14, 2026-11-15). The glass behind it is not
        // the tint's arithmetic: over a white page in Dark the pill rendered #777 (simulator). So the
        // line sits on `progress-track`, and this holds it over the worst backgrounds seen or computed.
        let accents = ColorToken.allCases.filter { $0.rawValue.hasPrefix("accent") }
        let rendered = [DesignColor(hex: 0x777777), DesignColor(hex: 0x3A3A3A)]
        for appearance in Self.appearances {
            // The track always sits on the glass (or `chrome-opaque` under Reduce Transparency).
            var behind = Self.pages.map { Self.glass(.chromeTint, appearance, over: $0) }
            behind += rendered + [ColorToken.chromeOpaque[appearance]]
            for under in behind {
                let track = ColorToken.progressTrack[appearance].composited(over: under)
                for accent in accents {
                    let ratio = DesignColor.contrast(accent[appearance], track)
                    #expect(ratio >= 3, "\(accent) in \(appearance) over \(under): \(ratio)")
                }
            }
        }
    }

    @Test("One tint for all the chrome over a page: the options map to the four tint tokens")
    func oneTint() {
        #expect(DesignOptions.chromeTint(isPrivate: false, glass: .darker) == .chromeTint)
        #expect(DesignOptions.chromeTint(isPrivate: true, glass: .darker) == .chromeTintPrivate)
        #expect(DesignOptions.chromeTint(isPrivate: false, glass: .lighter) == .chromeTintLighter)
        #expect(DesignOptions.chromeTint(isPrivate: true, glass: .lighter) == .chromeTintPrivateLighter)
        // Lighter means less tint, in both appearances, with the same colour underneath.
        for appearance in Self.appearances {
            for (darker, lighter) in [
                (ColorToken.chromeTint, ColorToken.chromeTintLighter),
                (.chromeTintPrivate, .chromeTintPrivateLighter),
            ] {
                #expect(lighter[appearance].alpha < darker[appearance].alpha)
                #expect(lighter[appearance].red == darker[appearance].red)
            }
        }
    }

    @Test("The focused platter is light with dark content in both appearances (focus table, L6)")
    func focusPlatter() {
        for appearance in Self.appearances {
            let platter = ColorToken.platterFocus[appearance]
            #expect(platter.luminance > 0.9, "a light platter in \(appearance)")
            #expect(DesignColor.contrast(ColorToken.labelOnFocus[appearance], platter) >= 4.5)
        }
        // What the segment switch drew in Light before: `label-on-focus` on a `primary` fill.
        #expect(DesignColor.contrast(ColorToken.labelOnFocus[.light], ColorToken.primary[.light]) < 1.5)
    }

    @Test("A selected segment's `primary` label reads on its wash, for every accent (L6)")
    func selectedWash() {
        let accents = ColorToken.allCases.filter { $0.rawValue.hasPrefix("accent") }
        let wash = FocusToken.selectedWash.value
        for appearance in Self.appearances {
            let track = ColorToken.surfaceRaised[appearance]
            for accent in accents {
                let a = accent[appearance]
                let fill = DesignColor(red: a.red, green: a.green, blue: a.blue, alpha: wash).composited(over: track)
                let ratio = DesignColor.contrast(ColorToken.primary[appearance], fill)
                #expect(ratio >= 4.5, "\(accent) in \(appearance): \(ratio)")
            }
        }
    }
}

/// The reading pill over a site's colour (stage 7 audit, L4): its label comes from the colour the pill
/// shows, not from the appearance.
@Suite struct PillInkTests {
    private static let navy = SiteColor(hex: "#123456")!
    private static let yellow = SiteColor(hex: "#ffcc00")!

    @Test("A dark site's pill in Dark writes in white, where Light's black `primary` measured 1.8:1")
    func darkSiteInDark() {
        #expect(PillInk.label(on: Self.navy, glass: .chromeTint, appearance: .dark) == .light)
    }

    @Test("A light site's pill writes in black in both appearances")
    func lightSite() {
        #expect(PillInk.label(on: Self.yellow, glass: .chromeTint, appearance: .dark) == .dark)
        #expect(PillInk.label(on: Self.yellow, glass: .chromeTint, appearance: .light) == .dark)
    }

    @Test("Navy at 60% over Light's white glass reads neither way on every page, so the pill stays plain")
    func noInkKeepsPlainGlass() {
        #expect(PillInk.label(on: Self.navy, glass: .chromeTint, appearance: .light) == nil)
    }

    @Test("Whatever ink is chosen holds 4.5:1 over a white page and a black one", arguments: [false, true])
    func chosenInkReads(lighter: Bool) {
        let glass: ColorToken = lighter ? .chromeTintLighter : .chromeTint
        let steps = stride(from: 0.0, through: 1.0, by: 0.125)
        for appearance in [DesignAppearance.light, .dark] {
            for r in steps {
                for g in steps {
                    for b in steps {
                        let site = SiteColor(red: r, green: g, blue: b)!
                        guard let ink = PillInk.label(on: site, glass: glass, appearance: appearance) else { continue }
                        for page in [DesignColor(hex: 0xFFFFFF), DesignColor(hex: 0)] {
                            let under = glass[appearance].composited(over: page)
                            let byte = { (c: Double) in UInt8((c * 255).rounded()) }
                            let mix = DesignColor(
                                red: byte(r), green: byte(g), blue: byte(b), alpha: PillInk.siteTintAlpha
                            ).composited(over: under)
                            #expect(DesignColor.contrast(PillInk.color(ink), mix) >= 4.5)
                        }
                    }
                }
            }
        }
    }
}

/// Where the toolbar's menus hang, and its three groups (DESIGN.md, The toolbar; design stage 7 part B).
@Suite struct ToolbarDrawingTests {
    private static let alone = (
        leading: (SpacingToken.canvasWidth.value - ToolbarLayout.width) / 2,
        width: ToolbarLayout.width, address: SpacingToken.addressWidth.value
    )

    @Test("Both menus hang from their own button: the page menu under its leading edge, Share under its trailing")
    func menusHangFromTheirButtons() {
        // Share hung from the toolbar's end while the page menu hung from its button (stage 6b check).
        let toolbars: [(leading: Double, width: Double)] = [
            (Self.alone.leading, Self.alone.width),
            (SidebarWidth.wide.toolbarBeside.leading, SidebarWidth.wide.toolbarBeside.width),
            (SidebarWidth.narrow.toolbarBeside.leading, SidebarWidth.narrow.toolbarBeside.width),
        ]
        for (leading, width) in toolbars {
            let pageButton = ToolbarLayout.pageMenuLeading(toolbarLeading: leading)
            // The field starts after the padding, three buttons, their two gaps and the group gap; the
            // page menu's button sits 6 points inside it.
            let buttons = 3 * SpacingToken.control.value + 3 * SpacingToken.md.value
            let field = leading + buttons + SpacingToken.groupGap.value
            #expect(pageButton == field + 6)
            // Share is the first of the last three buttons.
            let shareTrailing = ToolbarLayout.shareTrailing(toolbarLeading: leading, width: width)
            let allTabsTrailing = leading + width - SpacingToken.md.value
            #expect(allTabsTrailing - shareTrailing == 2 * SpacingToken.control.value + 2 * SpacingToken.md.value)
            #expect(shareTrailing - SpacingToken.menuWidth.value >= SpacingToken.safeSide.value)
        }
    }

    @Test("Three groups keep every control where the one capsule has it, 4 points apart, alone and beside the sidebar")
    func threeGroupsKeepThePlaces() {
        let toolbars: [(width: Double, address: Double)] = [
            (Self.alone.width, Self.alone.address),
            (SidebarWidth.wide.toolbarBeside.width, SidebarWidth.wide.toolbarBeside.addressWidth),
            (SidebarWidth.narrow.toolbarBeside.width, SidebarWidth.narrow.toolbarBeside.addressWidth),
        ]
        for (width, address) in toolbars {
            let groups = ToolbarLayout.groups(width: width, addressWidth: address)
            #expect(groups.count == 3)
            #expect(groups[0].start == 0)
            #expect(groups[2].start + groups[2].width == width)
            #expect(groups[1].start - (groups[0].start + groups[0].width) == 4)
            #expect(groups[2].start - (groups[1].start + groups[1].width) == 4)
            // The field inside the middle group starts where the capsule's field does.
            #expect(groups[1].start + SpacingToken.md.value == ToolbarLayout.pageMenuLeading(toolbarLeading: 0) - 6)
        }
    }
}

/// The page menu at the accessibility text sizes (stage 7 audit, T3).
@Suite struct PageMenuSizeTests {
    @Test("At the accessibility sizes the menu is 860 wide and still ends inside the safe area beside the sidebar")
    func wideMenuFits() {
        #expect(PageMenu.width(accessibilitySize: false) == SpacingToken.menuWidth.value)
        let wide = PageMenu.width(accessibilitySize: true)
        #expect(wide > SpacingToken.menuWidth.value)
        let limit = SpacingToken.canvasWidth.value - SpacingToken.safeSide.value
        for toolbarLeading in [
            (SpacingToken.canvasWidth.value - ToolbarLayout.width) / 2,
            SidebarWidth.wide.toolbarBeside.leading, SidebarWidth.narrow.toolbarBeside.leading,
        ] {
            #expect(ToolbarLayout.pageMenuLeading(toolbarLeading: toolbarLeading) + wide <= limit)
        }
    }

    @Test("Pointer Mode's choices open beside the trailing edge, or the leading one where the screen ends first")
    func submenuStaysOnScreen() {
        let limit = SpacingToken.canvasWidth.value - SpacingToken.safeSide.value
        let sub = SpacingToken.col4.value
        let normal = ToolbarLayout.pageMenuLeading(
            toolbarLeading: (SpacingToken.canvasWidth.value - ToolbarLayout.width) / 2)
        #expect(PageMenu.submenuLeading(menuLeading: normal, menuWidth: 560, submenuWidth: sub) == normal + 568)
        let beside = ToolbarLayout.pageMenuLeading(toolbarLeading: SidebarWidth.wide.toolbarBeside.leading)
        let left = PageMenu.submenuLeading(menuLeading: beside, menuWidth: 860, submenuWidth: sub)
        #expect(left + sub <= beside)
        #expect(left >= SpacingToken.safeSide.value)
        #expect(
            PageMenu.submenuLeading(menuLeading: normal, menuWidth: 860, submenuWidth: sub) + sub <= limit
                || PageMenu.submenuLeading(menuLeading: normal, menuWidth: 860, submenuWidth: sub) < normal)
    }
}
