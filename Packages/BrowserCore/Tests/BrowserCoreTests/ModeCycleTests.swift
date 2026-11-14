import BrowserCore
import Testing

/// Smart focus is what a page starts in (owner, 2026-11-13), and the pointer must be one gesture
/// away when it fails on a page (2026-11-14), not three menus away. Before, a held Select walked
/// four modes and wrote the profile's setting on the way, so one hold on one site changed every
/// site after it.
@Suite struct ModeCycleTests {
    @Test("A page follows its held Select first, then its site's Pointer Mode, then the profile")
    func resolveOrder() {
        #expect(PageMode.resolve(voiceOver: false, page: nil, site: nil, profile: .smartFocus) == .smartFocus)
        #expect(PageMode.resolve(voiceOver: false, page: nil, site: .pointer, profile: .smartFocus) == .pointer)
        // The hold on this page wins over the site's lasting choice, for this page only.
        #expect(PageMode.resolve(voiceOver: false, page: .smartFocus, site: .pointer, profile: .pointer) == .smartFocus)
        #expect(PageMode.resolve(voiceOver: false, page: .pointer, site: nil, profile: .smartFocus) == .pointer)
    }

    @Test("Under VoiceOver every page is in smart focus, whatever the site or a hold says")
    func voiceOverIsSmartFocus() {
        #expect(PageMode.resolve(voiceOver: true, page: .pointer, site: .clicksOnly, profile: .pointer) == .smartFocus)
        #expect(
            HeldSelect.action(
                mode: .smartFocus, isScrolling: false, isDragging: false, site: nil, profile: .smartFocus,
                voiceOver: true) == .nothing, "a hold must not bring a pointer nobody can see")
    }

    @Test("Held Select on a smart-focus page shows the pointer; on the pointer it grabs or goes back")
    func holdSwitchesBetweenTwo() {
        let fromFocus = HeldSelect.action(
            mode: .smartFocus, isScrolling: false, isDragging: false, site: nil, profile: .smartFocus, voiceOver: false)
        #expect(fromFocus == .showPointer(.pointer))
        let fromPointer = HeldSelect.action(
            mode: .pointer, isScrolling: false, isDragging: false, site: nil, profile: .smartFocus, voiceOver: false)
        // A slider or a map under the pointer is grabbed, as before; anywhere else, smart focus.
        #expect(fromPointer == .grabElseSmartFocus)
        let fromClicksOnly = HeldSelect.action(
            mode: .clicksOnly, isScrolling: false, isDragging: false, site: .clicksOnly, profile: .smartFocus,
            voiceOver: false)
        #expect(fromClicksOnly == .grabElseSmartFocus)
    }

    @Test("The pointer a hold brings is Clicks Only where the site or the profile chose it")
    func whichPointer() {
        #expect(PageMode.pointer(site: nil, profile: .smartFocus) == .pointer)
        #expect(PageMode.pointer(site: .clicksOnly, profile: .smartFocus) == .clicksOnly)
        #expect(PageMode.pointer(site: nil, profile: .clicksOnly) == .clicksOnly)
        // A site's own choice of the moving pointer wins over the profile's Clicks Only.
        #expect(PageMode.pointer(site: .pointer, profile: .clicksOnly) == .pointer)
        // A site in smart focus on a Clicks Only profile: the site said nothing about pointers.
        #expect(PageMode.pointer(site: .smartFocus, profile: .clicksOnly) == .pointer)
    }

    @Test("A hold leaves Scroll mode for smart focus and drops a grab, whatever the page's mode")
    func scrollAndDrag() {
        #expect(
            HeldSelect.action(
                mode: .pointer, isScrolling: true, isDragging: false, site: nil, profile: .pointer, voiceOver: false)
                == .smartFocus)
        #expect(
            HeldSelect.action(
                mode: .smartFocus, isScrolling: false, isDragging: true, site: nil, profile: .smartFocus,
                voiceOver: true) == .drop, "a grab is dropped even under VoiceOver")
    }
}
