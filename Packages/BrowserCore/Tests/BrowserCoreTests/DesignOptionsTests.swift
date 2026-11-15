import BrowserCore
import Testing

/// TEMPORARY (Design Options, design stage 7 part B; leaves with `DesignOptions`).
@Suite struct DesignOptionsTests {
    @Test("Nothing stored gives the owner's lean: three groups, the wide sidebar, the darker glass")
    func defaultsAreTheOwnersLean() {
        let options = DesignOptions(toolbar: nil, sidebar: nil, glass: nil)
        #expect(options == .ownersLean)
        #expect(options.toolbar == .threeGroups && options.sidebar == .wide && options.glass == .darker)
    }

    @Test("A stored choice comes back; an unknown one falls back to the lean")
    func storedChoices() {
        let stored = DesignOptions(toolbar: "oneBar", sidebar: "narrow", glass: "lighter")
        #expect(stored == DesignOptions(toolbar: .oneBar, sidebar: .narrow, glass: .lighter))
        #expect(DesignOptions(toolbar: "two", sidebar: "huge", glass: "clear") == .ownersLean)
        for drawing in ToolbarDrawing.allCases {
            #expect(DesignOptions(toolbar: drawing.rawValue, sidebar: nil, glass: nil).toolbar == drawing)
        }
    }
}
